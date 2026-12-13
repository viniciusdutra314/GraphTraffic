import Distributed
import Base.Threads
import ProgressMeter

struct GroupID
    value::Int
end

struct SimulationID
    value::Int
end

struct NextJob
    group_id::GroupID
    simulation_id::SimulationID
end

struct SchedulerResponse
    next_job::Union{Nothing,NextJob}
    caches_to_kill_ids::Vector{GroupID}
end

struct SchedulerState
    cursors_jobs_taken::Vector{Int}
    num_simulations_per_group::Vector{Int}
    lock::ReentrantLock
    function SchedulerState(groups::Vector{Vector{T}})::SchedulerState where {T}
        return new(zeros(Int, length(groups)), length.(groups), ReentrantLock())
    end
end

function scheduler_update!(state::SchedulerState, caches_alive_ids::Vector{GroupID})::SchedulerResponse
    return lock(state.lock) do
        taken = state.cursors_jobs_taken
        total = state.num_simulations_per_group
        is_pending(group::Int)::Bool = total[group] > taken[group]
        caches_to_kill = filter(id -> !is_pending(id.value), caches_alive_ids)
        groups = eachindex(taken)

        cache_pos = findfirst(id -> is_pending(id.value), caches_alive_ids)
        group = cache_pos === nothing ? nothing : caches_alive_ids[cache_pos].value
        if group === nothing
            group = findfirst(g -> iszero(taken[g]) && is_pending(g), groups)
        end
        if group === nothing
            group = findfirst(is_pending, groups)
        end
        if group === nothing
            return SchedulerResponse(nothing, caches_to_kill)
        end

        taken[group] += 1
        next_job = NextJob(GroupID(group), SimulationID(taken[group]))
        return SchedulerResponse(next_job, caches_to_kill)
    end
end

function scheduler_update!(scheduler_ref::Distributed.RemoteChannel,
                           caches_alive::Vector{GroupID})::SchedulerResponse
    Distributed.myid() == 1 || error("Scheduler belongs to process 1")
    return scheduler_update!(fetch(scheduler_ref), caches_alive)
end

function find_and_shuffle_identity_groups(items::AbstractVector{T}, projection::F=identity,
                                         rng::AbstractRNG=Random.default_rng())::Vector{Vector{T}} where {T,F}
    identity_dict = IdDict{Any,Vector{T}}()
    groups = Vector{T}[]
    for item in items
        equivalent_items = get!(identity_dict, projection(item)) do
            group = T[]
            push!(groups, group)
            group
        end
        push!(equivalent_items, item)
    end
    shuffle!(rng, groups)
    foreach(group -> shuffle!(rng, group), groups)
    return groups
end

const SIMULATION_JLD2_LOCK = ReentrantLock()

function append_simulation_jld2(sim::Simulation, output_file::AbstractString,
                                progress_ref::Distributed.RemoteChannel)::Nothing
    Distributed.myid() == 1 || error("Simulation output belongs to process 1")
    lock(SIMULATION_JLD2_LOCK) do
        JLD2.jldopen(output_file, "a+") do file
            file["jobs/$(UUIDs.uuid4())"] = sim
        end
        ProgressMeter.next!(fetch(progress_ref))
    end
    return nothing
end

function process_simulations(groups::Vector{Vector{T}}, scheduler_ref::Distributed.RemoteChannel,
                             output_file::AbstractString, num_tasks::Int,
                             progress_ref::Distributed.RemoteChannel)::Nothing where {T}
    caches_alive = Dict{GroupID,GraphWithCaches}()
    caches_alive_lock = ReentrantLock()
    group_locks = [ReentrantLock() for _ in groups]
    @sync for _ in 1:num_tasks
        Threads.@spawn begin
            futures_write_to_disk = Distributed.Future[]
            while true
                cache_ids = lock(caches_alive_lock) do
                    collect(keys(caches_alive))
                end
                response = Distributed.remotecall_fetch(scheduler_update!, 1, scheduler_ref, cache_ids)
                lock(caches_alive_lock) do
                    for id in response.caches_to_kill_ids
                        delete!(caches_alive, id)
                    end
                end
                next_job = response.next_job
                if next_job === nothing
                    break
                end
                group_id = next_job.group_id
                group_jobs = groups[group_id.value]
                graph_with_cache = lock(group_locks[group_id.value]) do
                    cached = lock(caches_alive_lock) do
                        get(caches_alive, group_id, nothing)
                    end
                    if cached === nothing
                        cached = GraphWithCaches(first(first(group_jobs)), last.(group_jobs))
                        lock(caches_alive_lock) do
                            caches_alive[group_id] = cached
                        end
                    end
                    cached
                end
                config = last(group_jobs[next_job.simulation_id.value])
                simulation = simulate_on_graph(graph_with_cache, config)
                if Distributed.myid() == 1
                    append_simulation_jld2(simulation, output_file, progress_ref)
                    yield()
                else
                    push!(futures_write_to_disk,
                        Distributed.remotecall(append_simulation_jld2, 1, simulation, output_file, progress_ref))
                end
            end
            foreach(fetch, futures_write_to_disk)
        end
    end
    return nothing
end

function run_simulations(jobs::AbstractVector{<:Tuple{AbstractSimpleGraph,Config}},
                         output_file::AbstractString;
                         pids::Vector{Int}=Distributed.procs(),
                         ntasks_per_process::Union{AbstractDict{Int,Int},Nothing}=nothing,
                         show_progress::Bool=true)::Nothing
    Distributed.myid() == 1 || throw(ArgumentError("run_simulations must be called on process 1"))
    !isempty(pids) || throw(ArgumentError("pids must not be empty"))
    allunique(pids) || throw(ArgumentError("pids must not contain duplicates"))
    all(pid -> pid ∈ Distributed.procs(), pids) || throw(ArgumentError("pids should always be in procs"))
    isnothing(ntasks_per_process) || issetequal(keys(ntasks_per_process), pids) ||
        throw(ArgumentError("ntasks_per_process must have exactly one entry per selected PID"))
    isnothing(ntasks_per_process) || all(x -> x > 0, values(ntasks_per_process)) ||
        throw(ArgumentError("Each process should receive at least one worker"))

    groups = find_and_shuffle_identity_groups(jobs, first)
    scheduler_ref = Distributed.RemoteChannel()
    put!(scheduler_ref, SchedulerState(groups))
    progress_ref = Distributed.RemoteChannel()
    progress = ProgressMeter.Progress(length(jobs); output=stdout,
        desc="Simulations: ", enabled=show_progress)
    if !isempty(jobs)
        ProgressMeter.update!(progress, 0; force=true)
    end
    put!(progress_ref, progress)
    futures_processes = Distributed.Future[]
    for pid in pids
        num_tasks = isnothing(ntasks_per_process) ?
            Distributed.remotecall_fetch(Threads.threadpoolsize, pid) : ntasks_per_process[pid]
        push!(futures_processes, Distributed.remotecall(
            process_simulations, pid, groups, scheduler_ref, abspath(output_file), num_tasks, progress_ref))
    end
    foreach(fetch, futures_processes)
    close(scheduler_ref)
    finalize(scheduler_ref)
    close(progress_ref)
    finalize(progress_ref)
    return nothing
end

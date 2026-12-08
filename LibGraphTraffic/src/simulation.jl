import ProgressMeter
import JLD2
import UUIDs

struct Config{R<:Routing,C<:AbstractDict{<:AbstractEdge,<:Unsigned},
              S<:Tuple{Vararg{Observer}},M<:Union{Nothing,Modifier},G<:AbstractRNG}
    routing::R
    message_rate::Float64
    initial_capacity::C
    iterations::UInt32
    rng::G
    observers::S
    modifier::M
    metadata::Dict{String,Any}

    function Config(; routing::Routing, message_rate::Real,
                    initial_capacity::AbstractDict{<:AbstractEdge,<:Unsigned},
                    iterations::Integer, rng::AbstractRNG=Random.default_rng(),
                    observers::Tuple{Vararg{Observer}}=(),
                    modifier::Union{Nothing,Modifier}=nothing,
                    metadata::AbstractDict{<:AbstractString}=Dict{String,Any}())::Config
        rate = Float64(message_rate)
        0 < rate <= 1 || throw(ArgumentError("message_rate must be in (0, 1]"))
        count = validate_time(iterations,"iterations must be between 0 and 2^31 - 1")
        allunique(map(typeof,observers)) || throw(ArgumentError("observer types must be unique"))
        annotations = deepcopy(convert(Dict{String,Any},metadata))
        return new{typeof(routing),typeof(initial_capacity),typeof(observers),typeof(modifier),typeof(rng)}(
            routing,rate,initial_capacity,count,rng,observers,modifier,annotations)
    end
end

struct Simulation{T<:Topology,C<:Config}
    topology::T
    config::C
    edge_states::Vector{EdgeState}
end

struct SimulationResult{G<:AbstractSimpleGraph,C<:Config}
    graph::G
    config::C
    edge_states::Vector{EdgeState}
    function SimulationResult(s::Simulation)::SimulationResult
        return new{typeof(s.topology.graph),typeof(s.config)}(s.topology.graph,s.config,s.edge_states)
    end
end

simulate(graph::AbstractSimpleGraph, config::Config)::SimulationResult = simulate_on_topology(Topology(graph), config)

function simulate_on_topology(topology::Topology, config::Config)::SimulationResult
    initial_capacity = deepcopy(config.initial_capacity)
    capacities = validate_initial_capacity(topology.graph,initial_capacity)
    prepared_observers = map(o -> prepare_observer(deepcopy(o),topology),config.observers)
    prepared_observers isa Tuple{Vararg{Observer}} ||
        throw(ArgumentError("prepare_observer must return an Observer instance"))
    edge_states = [EdgeState(canonical_edge(edge),UInt64(capacities[canonical_edge(edge)]))
                   for edge in edges(topology.graph)]
    prepared_modifier = prepare_modifier(deepcopy(config.modifier),topology)
    prepared_config = Config(; routing=deepcopy(config.routing), message_rate=config.message_rate,
        initial_capacity, config.iterations, config.rng, observers=prepared_observers, modifier=prepared_modifier,
        metadata=config.metadata)
    routing_table = prepare_routing(prepared_config.routing,topology)
    run_ticks!(topology,prepared_config,edge_states,routing_table)
    return SimulationResult(Simulation(topology,prepared_config,edge_states))
end

function Base.getproperty(sim::SimulationResult, name::Symbol)::Any
    if name === :observers
        return getfield(sim,:config).observers
    end
    return getfield(sim,name)
end

Base.propertynames(sim::SimulationResult, private::Bool=false)::Tuple{Vararg{Symbol}} =
    (fieldnames(typeof(sim))...,:observers)

function observer(sim::SimulationResult, ::Type{O})::O where {O<:Observer}
    index = findfirst(o -> typeof(o) === O,sim.observers)
    index !== nothing || throw(ArgumentError("simulation does not have an observer of type $O"))
    return sim.observers[index]
end

function total_edge_capacity(sim::SimulationResult)::UInt
    total = sum((BigInt(edge.capacity) for edge in sim.edge_states); init=big(0))
    total <= typemax(UInt) || throw(ArgumentError("total edge capacity does not fit UInt"))
    return UInt(total)
end

average_edge_capacity(sim::SimulationResult)::Float64 = mean(Float64(edge.capacity) for edge in sim.edge_states)

function generate_messages!(topology::Topology, config::Config, edge_states::Vector{EdgeState},
                            rng::AbstractRNG, routing_table::T,
                            generation_trial::Bernoulli{Float64}, time::UInt64)::Nothing where {T}
    vertex_count = nv(topology.graph)
    creation = UInt32(time)
    for vertex in vertices(topology.graph)
        if !rand(rng,generation_trial)
            continue
        end
        source = UInt16(vertex)
        dest = UInt16(rand(rng,1:vertex_count))
        while dest == source
            dest = UInt16(rand(rng,1:vertex_count))
        end
        next = next_vertex(rng,config.routing,routing_table,topology,source,dest)
        first_edge = Edge(source,next)
        edge_id = canonical_edge_id(topology,first_edge)
        msg = Message(first_edge,dest,creation)
        add_message!(edge_states[edge_id],msg)
        foreach(o -> observer_hook_generated!(o,msg,time),config.observers)
        foreach(o -> observer_hook_edge_entered!(o,edge_id,msg,time),config.observers)
    end
    return nothing
end

function run_ticks!(topology::Topology, config::Config, edge_states::Vector{EdgeState},
                    routing_table::T)::Nothing where {T}
    rng = config.rng
    get_distances = () -> distances(topology)
    generation_trial = Bernoulli(config.message_rate)
    staged = Vector{@NamedTuple{edge_id::Int,message::Message}}()
    edge_indices = collect(eachindex(edge_states))
    for time in UInt64(1):UInt64(config.iterations)
        generate_messages!(topology,config,edge_states,rng,routing_table,generation_trial,time)
        foreach(o -> observer_hook_before_service!(o,time,edge_states),config.observers)
        modifier_hook_before_service!(config.modifier,time,edge_states)
        shuffle!(rng,edge_indices)
        for edge_state in (edge_states[edge_id] for edge_id in edge_indices)
            serve_messages!(edge_state) do msg
                exit_vertex = message_exit_vertex(msg,edge_state)
                if exit_vertex == destination(msg)
                    foreach(o -> observer_hook_arrived!(o,msg,time,get_distances),config.observers)
                else
                    next = next_vertex(rng,config.routing,routing_table,topology,exit_vertex,destination(msg))
                    next_edge = Edge(exit_vertex,next)
                    next_edge_id = canonical_edge_id(topology,next_edge)
                    forwarded = forward_message(msg,next_edge)
                    push!(staged,(edge_id=next_edge_id,message=forwarded))
                    foreach(o -> observer_hook_forwarded!(o,forwarded,exit_vertex,time),config.observers)
                end
            end
        end
        for (; edge_id,message) in staged
            add_message!(edge_states[edge_id],message)
            foreach(o -> observer_hook_edge_entered!(o,edge_id,message,time),config.observers)
        end
        empty!(staged)
    end
    return nothing
end


function shuffle_identity_groups(items::AbstractVector{T},projection::F=identity,rng::AbstractRNG=Random.default_rng())::Vector{T} where {T,F}
    identity_dict = IdDict{Any, Vector{T}}()
    groups = Vector{T}[]
    for item in items
        equivalent_items = get!(identity_dict, projection(item)) do
            group = T[]
            push!(groups, group)
            group
        end
        push!(equivalent_items, item)
    end
    shuffle!(rng,groups)
    foreach(group -> shuffle!(rng,group),groups)
    return collect(Iterators.flatten(groups))
end

function simulate_with(jobs::AbstractVector{<:Tuple{AbstractSimpleGraph,Config}},
                  on_result::F;
                  ntasks::Integer=Threads.threadpoolsize())::Nothing where {F}
    ntasks > 0 || throw(ArgumentError("ntasks must be positive"))
    shuffled_jobs=shuffle_identity_groups(jobs,first)

    total_num_jobs = length(shuffled_jobs)
    if total_num_jobs == 0
        return nothing
    end
    topology_lock = ReentrantLock()
    current_graph,_ = first(shuffled_jobs)
    current_topology = Topology(current_graph)
    current_index=1
    p=ProgressMeter.Progress(total_num_jobs)

    @sync for _ in 1:ntasks
        Threads.@spawn begin
            while true
                work = lock(topology_lock) do
                    i = current_index
                    if i > total_num_jobs
                        return nothing
                    end
                    graph, config = shuffled_jobs[i]
                    if graph !== current_graph
                        current_topology = Topology(graph)
                        current_graph = graph
                    end
                    current_index += 1
                    return (current_topology, config)
                end
                if work === nothing
                    break
                end
                topology, config = work
                on_result(simulate_on_topology(topology, config))
                ProgressMeter.next!(p)
            end
        end
    end
    return nothing
end

function simulate(jobs::AbstractVector{<:Tuple{AbstractSimpleGraph,Config}},
    output_path::AbstractString;
    ntasks::Integer=Threads.threadpoolsize(), append::Bool=false)::Nothing
    ntasks > 0 || throw(ArgumentError("ntasks must be positive"))
    write_lock = ReentrantLock()
    JLD2.jldopen(output_path, append ? "a+" : "w") do f
        on_result = sim -> lock(write_lock) do
            f["jobs/$(UUIDs.uuid4())"] = sim
        end
        simulate_with(jobs, on_result; ntasks=ntasks)
    end
    return nothing
end

import JLD2
import CSV
using DataFrames: DataFrame

function experiment_directory(experiment::Module)::String
    project = Base.active_project()
    project !== nothing || throw(ArgumentError("no active Julia project; pass directory explicitly"))
    return joinpath(dirname(project), "results", string(nameof(experiment)))
end

function run_experiment(experiment_module::Module,start_from::Symbol;
                        directory::AbstractString=experiment_directory(experiment_module),
                        overwrite::Bool=false, ntasks::Integer=Threads.threadpoolsize())::Nothing
    ntasks > 0 || throw(ArgumentError("ntasks must be positive"))
    stages = (:prepare_graphs, :generate_data, :analyze, :visualize)
    stage = findfirst(==(start_from), stages)
    stage !== nothing || throw(ArgumentError("invalid pipeline stage"))
    artefacts_dir = joinpath(directory, "artefacts")
    graphs_file = joinpath(artefacts_dir, "graphs.jld2")
    simulations_file = joinpath(artefacts_dir, "simulations-results.jld2")
    csv_path = joinpath(artefacts_dir, "analysis.csv")

    if stage > 1
        input_path = (graphs_file, simulations_file, csv_path)[stage - 1]
        isfile(input_path) || throw(ArgumentError("required input does not exist: $input_path"))
    end
    if !overwrite
        for path in [graphs_file, simulations_file, csv_path][stage:end]
            !isfile(path) || throw(ArgumentError("output already exists: $path; pass overwrite=true to overwrite"))
        end
    end
    mkpath(artefacts_dir)

    if start_from === :generate_data
        @goto generate_data
    elseif start_from === :analyze
        @goto analyze
    elseif start_from === :visualize
        @goto visualize
    end

    graphs::Dict{String,SimpleGraph} = experiment_module.prepare_graphs(ntasks)
    JLD2.jldsave(graphs_file; graphs)

    @label generate_data
    graphs = JLD2.load(graphs_file, "graphs")
    experiment_module.generate_data(graphs, simulations_file, ntasks)::Nothing

    @label analyze
    rows = JLD2.jldopen(simulations_file, "r") do file
        jobs = file["jobs"]
        return map(collect(keys(jobs))) do job_uuid
            experiment_module.analyze(jobs[job_uuid])
        end
    end
    CSV.write(csv_path, DataFrame(rows))

    @label visualize
    table = CSV.read(csv_path, DataFrame)
    experiment_module.visualize(table, directory)::Nothing
    return nothing
end

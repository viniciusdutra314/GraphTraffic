
function experiment_directory(experiment::Module)::String
    project = Base.active_project()
    project !== nothing || throw(ArgumentError("no active Julia project; pass directory explicitly"))
    return joinpath(dirname(project), "results", string(nameof(experiment)))
end

function run_experiment(experiment::Module;
                        directory::AbstractString=experiment_directory(experiment),
                        overwrite::Bool=false, ntasks::Integer=Threads.threadpoolsize())::DataFrame
    ntasks > 0 || throw(ArgumentError("ntasks must be positive"))
    simulation_func = getfield(experiment, :simulation)
    visualization_func = getfield(experiment, :visualization)
    csv_path = joinpath(directory, "analysis.csv")
    figures = joinpath(directory, "figures")
    if !overwrite
        !isfile(csv_path) ||
            throw(ArgumentError("output already exists: $csv_path; pass overwrite=true to overwrite"))
        isempty(readdir(figures)) ||
            throw(ArgumentError("output already exists: $figures; pass overwrite=true to overwrite"))
    end

    table::DataFrame = simulation_func(; ntasks)
    mkpath(directory)
    CSV.write(csv_path, table)

    mkpath(figures)
    visualization_func(table; directory=figures)
    return table
end

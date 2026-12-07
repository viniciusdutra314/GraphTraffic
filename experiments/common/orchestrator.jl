
function experiment_directory(experiment::Module)::String
    project = Base.active_project()
    project !== nothing || throw(ArgumentError("no active Julia project; pass directory explicitly"))
    return joinpath(dirname(project), "results", string(nameof(experiment)))
end

function run_experiment(experiment_module::Module,start_from::Symbol;
                        directory::AbstractString=experiment_directory(experiment_module),
                        overwrite::Bool=false, ntasks::Integer=Threads.threadpoolsize())::DataFrame
    ntasks > 0 || throw(ArgumentError("ntasks must be positive"))
    start_from in (:generate_data, :visualize) || throw(ArgumentError("invalid pipeline stage"))
    generate_data_func = getfield(experiment_module, :generate_data)
    visualize_func = getfield(experiment_module, :visualize)
    
    csv_path = joinpath(directory, "analysis.csv")
    figures = joinpath(directory, "figures")
    mkpath(figures)
    mkpath(directory)
    if !overwrite
        !isfile(csv_path) ||
            throw(ArgumentError("output already exists: $csv_path; pass overwrite=true to overwrite"))
         isempty(readdir(figures)) ||
            throw(ArgumentError("output already exists: $figures; pass overwrite=true to overwrite"))
    end
    table::DataFrame = if start_from === :generate_data
        data = generate_data_func(ntasks)
        CSV.write(csv_path, data)
        data
    else
        CSV.read(csv_path, DataFrame)
    end
   
    visualize_func(table, figures)
    return table
end

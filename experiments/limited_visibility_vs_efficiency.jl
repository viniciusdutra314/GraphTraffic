include("common/common.jl")
module VisibilityVsEfficiency
using Graphs: barabasi_albert, erdos_renyi, diameter
using Graphs.SimpleGraphs: AbstractSimpleGraph
using Graphs
using DataFrames
using StatsBase: mean, std
using LibGraphTraffic
import ..random_geometric_graph, ..watts_strogatz_given_m, ..distance_histogram, ..graphs_are_comparable
using CairoMakie
import JLD2

const NUM_REPETION = 40

function prepare_graphs(ntasks::Integer)::Dict{String,SimpleGraph}
    N = 1_000
    E = 2_000
    β = 0.1
    graph_barabasi=make_graph_connected!(barabasi_albert(N, E ÷ N, complete=true))
    graph_erdos_reny=make_graph_connected!(erdos_renyi(N, E))
    graph_watts_strogatz=make_graph_connected!(watts_strogatz_given_m(N, E, β))
    graph_random_geometric=make_graph_connected!(random_geometric_graph(N, E))
    @assert graphs_are_comparable([graph_barabasi,graph_erdos_reny,graph_watts_strogatz,graph_random_geometric])


    return Dict("barabasi"=>graph_barabasi,"erdos"=>graph_erdos_reny,
    "watts_strogatz"=>graph_watts_strogatz,"random_geometric"=>graph_random_geometric)
end



function generate_data(graphs::AbstractDict{<:AbstractString,<:AbstractSimpleGraph},
                       output_file::AbstractString, ntasks::Integer)::Nothing
    iterations = 25_000
    free_flow_rate = 0.95
    free_flow_sampling_time = 1_000
    message_rate = 5e-2
    modifier = ModifierEdgeCapacity(; free_flow_rate, free_flow_sampling_time)
    observers = (ObserverVertexStats(),)
    adapted_capacity_jobs = Tuple{AbstractSimpleGraph,Config}[]
    for (graph_name, graph) in graphs
        initial_capacity = assign_capacity_per_edge(graph, 1)
        visibilities=graph_name=="random_geometric" ? (0:5:diameter(graph)) :  0:diameter(graph)
        for visibility in visibilities, repetition in 1:NUM_REPETION
            config = Config(; routing=LimitedVisibility(visibility), observers,
                message_rate, initial_capacity, iterations, modifier,
                metadata=Dict("graph_name" => graph_name, "capacity_strategy" => "adapted",
                              "repetition" => repetition,
                              "job_id" => length(adapted_capacity_jobs)+1))
            push!(adapted_capacity_jobs, (graph, config))
        end
    end

    run_simulations(adapted_capacity_jobs, output_file)

    fixed_capacity_jobs = JLD2.jldopen(output_file, "r") do file
        jobs = file["jobs"]
        return map(collect(keys(jobs))) do job_id
            sim = jobs[job_id]
            graph, original = adapted_capacity_jobs[sim.config.metadata["job_id"]]
            config = Config(; original.routing, original.message_rate,
                original.iterations, original.observers,
                initial_capacity=distribute_total_capacity(graph, total_edge_capacity(sim)),
                metadata=merge(original.metadata, Dict("capacity_strategy" => "fixed")))
            return (graph, config)
        end
    end
    run_simulations(fixed_capacity_jobs, output_file)
    return nothing
end


function analyze(sim::Simulation)::NamedTuple
    conf=sim.config
    metadata=conf.metadata
    visibility_radius=conf.routing.radius
    expected_avg_time=average_expected_limited_visibility_route_length(sim.graph;
    visibility_radius=visibility_radius)
    real_avg_time=average_traveling_time(observer(sim,ObserverVertexStats))
    return (graph_type=metadata["graph_name"],
        capacity_strategy=metadata["capacity_strategy"],
        visibility=visibility_radius,
        real_avg_time=real_avg_time,
        expected_avg_time=expected_avg_time,
        repetition=metadata["repetition"],
        job_id=metadata["job_id"],
        total_capacity=total_edge_capacity(sim),
        average_capacity=average_edge_capacity(sim)
        )
end

function summarize_results(table::DataFrame)::DataFrame
    groups = groupby(table, [:graph_type, :visibility, :capacity_strategy]; sort=true)
    return combine(groups) do group
        travel_time = group.real_avg_time ./ group.expected_avg_time
        capacity = group.average_capacity
        return (travel_time=mean(travel_time), travel_time_sd=std(travel_time),
                capacity=mean(capacity), capacity_sd=std(capacity))
    end
end

function visualize(table::DataFrame, directory::AbstractString)::Nothing
    graph_titles = Dict(
        "barabasi" => "Barabási–Albert",
        "erdos" => "Erdős–Rényi",
        "random_geometric" => "Random Geometric",
        "watts_strogatz" => "Watts–Strogatz",
    )
    graphs = JLD2.load(joinpath(directory, "artefacts", "graphs.jld2"), "graphs")
    graph_names = sort(collect(keys(graphs)))
    points = summarize_results(table)

    function make_figure(ylabel; height=11, yscale=identity)
        fig = Figure(size=(16, height) .* 50)
        axes = [Axis(fig[i, j]; yscale) for i in 1:2 for j in 1:2]
        for (ax, name) in zip(axes, graph_names)
            ax.title = graph_titles[name]
            radii = sort(unique(Int.(table.visibility[table.graph_type .== name])))
            diameter = maximum(radii)
            ticks = range(0, diameter; step=max(1, diameter ÷ 5))
            ax.xticks = (ticks, string.(ticks))
        end
        Label(fig[1:2, 0], ylabel; rotation=π/2)
        Label(fig[3, 1:2], "Visibility radius")
        return fig, axes
    end

    fig_distance, axes_distance = make_figure("Fraction of pairs beyond radius"; yscale=log10)
    fig_travel_time, axes_travel_time = make_figure("Mean travel time / theoretical free-flow mean")
    capacity_scale = all(points.capacity .> points.capacity_sd) ? log10 : identity
    fig_capacity, axes_capacity = make_figure("Average edge capacity"; height=9, yscale=capacity_scale)
    linkyaxes!(axes_distance...)
    linkyaxes!(axes_capacity...)

    for (ax, name) in zip(axes_distance, graph_names)
        histogram = distance_histogram(graphs[name])
        distances = sort(collect(keys(histogram)))
        counts = [histogram[d] for d in distances]
        total = sum(counts)
        survival = (total .- cumsum(counts[begin:end-1])) ./ total
        barplot!(ax, distances[begin:end-1], survival; fillto=1e-6, color=:green)
    end

    for (ax_travel, ax_capacity, graph_points) in zip(
        axes_travel_time, axes_capacity, groupby(points, :graph_type; sort=true)
    )
        hlines!(ax_travel,1.0,color=:gray,alpha=0.9,linestyle=:dashdot,label="Free-flow reference")
        for df in groupby(graph_points, :capacity_strategy)
            fixed = first(df.capacity_strategy) == "fixed"
            color = fixed ? :blue : :red
            errorbars!(ax_travel, df.visibility, df.travel_time, df.travel_time_sd; color, whiskerwidth=5)
            scatter!(ax_travel, df.visibility, df.travel_time; color, alpha=0.5,
                label=fixed ? "Uniform edge capacity" : "Non-uniform edge capacity")
            if !fixed
                errorbars!(ax_capacity, df.visibility, df.capacity, df.capacity_sd; color=:darkorange, whiskerwidth=5)
                scatter!(ax_capacity, df.visibility, df.capacity; color=:darkorange)
            end
        end
    end
    Legend(fig_travel_time[0, 1:2], axes_travel_time;
        orientation=:horizontal, unique=true, framevisible=false)


    for (filename, fig) in (
        ("distance_survival.pdf", fig_distance),
        ("normalized_mean_travel_time.pdf", fig_travel_time),
        ("avg_capacity.pdf", fig_capacity),
    )
        save(joinpath(directory, filename), fig)
    end
    display(fig_travel_time)
    return nothing
end


end

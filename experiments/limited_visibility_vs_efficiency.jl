include("common/common.jl")
module VisibilityVsEfficiency
using Graphs: barabasi_albert, erdos_renyi, diameter
using Graphs.SimpleGraphs: AbstractSimpleGraph
using Graphs
using DataFrames
using LibGraphTraffic
import ..random_geometric_graph, ..watts_strogatz_given_m
using CairoMakie
import JLD2


function prepare_graphs(ntasks::Integer)::Dict{String,SimpleGraph}
    N = 1_000
    E = 2_000
    β = 0.1
    graph_barabasi=make_graph_connected!(barabasi_albert(N, E ÷ N, complete=true))
    graph_erdos_reny=make_graph_connected!(erdos_renyi(N, E))
    graph_watts_strogatz=make_graph_connected!(watts_strogatz_given_m(N, E, β))
    graph_random_geometric=make_graph_connected!(random_geometric_graph(N, E))
    return Dict("barabasi"=>graph_barabasi,"erdos"=>graph_erdos_reny,
    "watts_strogatz"=>graph_watts_strogatz,"random_geometric"=>graph_random_geometric)
end



function generate_data(graphs::AbstractDict{<:AbstractString,<:AbstractSimpleGraph},
                       output_file::AbstractString, ntasks::Integer)::Nothing
    iterations = 20_000
    free_flow_rate = 0.99
    free_flow_sampling_time = 1_000
    message_rate = 0.1
    modifier = ModifierEdgeCapacity(; free_flow_rate, free_flow_sampling_time)
    observers = (ObserverVertexStats(),)
    adapted_capacity_jobs = Tuple{AbstractSimpleGraph,Config}[]
    for (graph_name, graph) in graphs
        initial_capacity = assign_capacity_per_edge(graph, 1)
        for visibility in 0:diameter(graph)
            config = Config(; routing=LimitedVisibility(visibility), observers,
                message_rate, initial_capacity, iterations, modifier,
                metadata=Dict("graph_name" => graph_name, "capacity_strategy" => "adapted",
                              "job_id" => length(adapted_capacity_jobs)+1))
            push!(adapted_capacity_jobs, (graph, config))
        end
    end

    simulate(adapted_capacity_jobs, output_file; ntasks)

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
    simulate(fixed_capacity_jobs, output_file; ntasks, append=true)
    return nothing
end


function analyze(sim::SimulationResult)::NamedTuple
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
        job_id=metadata["job_id"],
        total_capacity=total_edge_capacity(sim),
        average_capacity=average_edge_capacity(sim)
        )
end



function visualize(table::DataFrame, directory::AbstractString)::Nothing
    sort!(table, [:graph_type, :visibility])
    scale=50
    fig_travel_time=Figure(size=(16,11) .* scale )
    fig_avg_capacity=Figure(size=(16,9) .* scale)
    axes_travel_time=[Axis(fig_travel_time[i, j]) for i in 1:2, j in 1:2]
    axes_capacity=[Axis(fig_avg_capacity[i, j],yscale=log10) for i in 1:2, j in 1:2]
    linkyaxes!(axes_capacity...)
    graph_type_to_pretty_name=Dict(
        "barabasi" =>"Barabási–Albert",
        "erdos" => "Erdős–Rényi",
        "watts_strogatz" => "Watts–Strogatz",
        "random_geometric" => "Random geometric",
    )


    for (ax_travel,ax_capacity, graph_df) in zip(axes_travel_time,axes_capacity, groupby(table, :graph_type))
        graph_type=first(graph_df.graph_type)
        title=graph_type_to_pretty_name[graph_type]
        ax_travel.title=title
        ax_capacity.title=title
        radii= sort(unique(Int.(graph_df.visibility)))
        diameter=maximum(radii)
        ticks=range(0,diameter,step=max(1,diameter ÷ 5))
        ax_travel.xticks=(ticks,string.(ticks))
        ax_capacity.xticks=(ticks,string.(ticks))
        scatter!(ax_capacity,graph_df.visibility,graph_df.average_capacity)
        for df in groupby(graph_df, :capacity_strategy)
            strategy = first(df.capacity_strategy)
            strategy_label= strategy == "adapted" ? "Adaptive edge capacity " : "Fixed edge capacity"
            color = strategy == "fixed" ? :blue : :red
            scatter!(ax_travel, df.visibility, df.real_avg_time ./ df.expected_avg_time;
                    color, label=strategy_label)
        end
    end
    Label(fig_travel_time[1:2, 0], "Normalized mean travel time"; rotation=π/2)
    Label(fig_travel_time[3,1:2],   "Visibility radius")
    Legend(fig_travel_time[0, 1:2], axes_travel_time;
        orientation = :horizontal,
        unique = true,
        framevisible = false,
    )
    Label(fig_avg_capacity[1:2, 0], "Average edge capacity"; rotation=π/2)
    Label(fig_avg_capacity[3,1:2],   "Visibility radius")

    save(joinpath(directory,"normalized_mean_travel_time.pdf"), fig_travel_time)
    save(joinpath(directory,"avg_capacity.pdf"), fig_avg_capacity)

    return nothing
end


end

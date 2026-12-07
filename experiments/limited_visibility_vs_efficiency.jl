include("common/common.jl")
module LimitedVisibilityVsEfficiency
using Graphs: barabasi_albert, erdos_renyi, diameter
using Graphs.SimpleGraphs: AbstractSimpleGraph
using DataFrames
using LibGraphTraffic: Config, LimitedVisibility, ModifierEdgeCapacity,
    assign_capacity_per_edge, make_graph_connected!, simulate
import ..random_geometric_graph, ..watts_strogatz_given_m

function generate_data(ntasks::Integer)::DataFrame
    N=1_000
    E=2_000
    iterations=10_000
    free_flow_rate=0.99
    free_flow_sampling_time=1_000
    message_rate=1e-2
    modifier=ModifierEdgeCapacity(; free_flow_rate, free_flow_sampling_time)
    watts_rewiring_probability=0.1
    graphs = [
        barabasi_albert(N, E ÷ N, complete=true),
        erdos_renyi(N, E),
        watts_strogatz_given_m(N, E, watts_rewiring_probability),
        random_geometric_graph(N, E),
    ]
    jobs = Tuple{AbstractSimpleGraph,Config}[]
    for graph in graphs
        make_graph_connected!(graph)
        initial_capacity = assign_capacity_per_edge(graph, 1)
        for visibility in 0:diameter(graph)
            config = Config(; routing=LimitedVisibility(visibility),
                            message_rate, initial_capacity, iterations, modifier)
            push!(jobs, (graph, config))
        end
    end
    simulate(jobs, s -> (e=2, f=2); ntasks)

end


function visualize(table::DataFrame, directory::AbstractString)::Nothing
    return nothing
end
end

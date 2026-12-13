using Graphs
using Random
using CairoMakie
using IGraphs
using Colors
using LibGraphTraffic
using DataFrames
using StatsBase: countmap
import CSV

include("orchestrator.jl")

const graph_type_to_colors=Dict{String,RGB}(
    "barabasi" => RGB(1.0,0.0,0.0),
    "erdos" => RGB(0.0,0.0,1.0),
    "geometrico" => RGB(0.0,1.0,0.0),
    "watts" => RGB(0.569, 0.255, 0.675)
)

function graphs_are_comparable(graphs::AbstractVector{<:AbstractGraph}; tolerance::Real=0.01)::Bool
    isfinite(tolerance) && tolerance >= 0 || throw(ArgumentError("tolerance must be finite and nonnegative"))
    isempty(graphs) && return true

    min_nodes, max_nodes = extrema(nv, graphs)
    min_edges, max_edges = extrema(ne, graphs)
    return max_nodes - min_nodes <= tolerance * min_nodes &&
           max_edges - min_edges <= tolerance * min_edges
end

function distance_histogram(graph::Graphs.AbstractSimpleGraph)::Dict{UInt,UInt}
    dist_histogram=Dict{UInt,UInt}() 
    for source in vertices(graph)
        partial_histogram=countmap(gdistances(graph,source))
        for (distance,occurrences) in partial_histogram
            dist_histogram[distance] = get(dist_histogram, distance, 0) + occurrences
        end
    end    
    delete!(dist_histogram,0)
    for d in keys(dist_histogram)
        dist_histogram[d] ÷= 2
    end
    return dist_histogram
end


function random_geometric_graph(n::Integer, m_expected::Integer;
    r::AbstractFloat=sqrt(2 * m_expected / (pi * n * (n - 1)))
)::SimpleGraph
    g, _ = Graphs.euclidean_graph(n, 2, cutoff=r)
    return g
end

function watts_strogatz_given_m(n::Integer, m::Integer, β::AbstractFloat)::SimpleGraph
    k = div(2m, n)
    if !iseven(k)
        k += 1
    end
    return Graphs.watts_strogatz(n, k, β)
end


function avg_distance(g::SimpleGraph)::Float64
    n = nv(g)
    n < 2 && return NaN
    is_connected(g) || return Inf

    distances = Vector{Int}(undef, n)
    total = 0.0
    for source in vertices(g)
        gdistances!(g, source, distances)
        # Each unordered pair contributes once.
        for target in (Int(source) + 1):n
            total += distances[target]
        end
    end
    return total / (Float64(n) * (n - 1) / 2)
end

function edge_betweeness_normalized(g::SimpleGraph)::Vector{Float64}
    result = Ref{IGraphs.LibIGraph.igraph_vector_t}()
    IGraphs.LibIGraph.igraph_vector_init(result, Graphs.ne(g))
    converted_graph::IGraphs.IGraph = IGraphs.IGraph(g)
    IGraphs.LibIGraph.igraph_edge_betweenness(converted_graph.objref, C_NULL, result,
        IGraphs.LibIGraph.igraph_ess_all(IGraphs.LibIGraph.IGRAPH_EDGEORDER_ID),
        false, true)
    result_vec = Vector{Float64}(undef, Graphs.ne(g))
    for i in 1:Graphs.ne(g)
        result_vec[i] = IGraphs.LibIGraph.igraph_vector_get(result, i - 1)
    end
    return result_vec
end 

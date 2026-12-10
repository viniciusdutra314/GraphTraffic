const UNREACHABLE = typemax(UInt16)

const NextVertexDistribution = DiscreteNonParametric{UInt16,Float64,Vector{UInt16},Vector{Float64}}
const TransitionMatrix = Matrix{NextVertexDistribution}

function build_distance_matrix(g::AbstractSimpleGraph)::Matrix{UInt16}
    D = fill(UNREACHABLE,nv(g),nv(g))
    # Symmetry lets us fill the matrix by contiguous columns.
    for source in vertices(g)
        gdistances!(g,source,view(D,:,source))
    end
    D
end

function build_transitions(g::AbstractSimpleGraph, D::AbstractMatrix{UInt16})::TransitionMatrix
    n = nv(g)
    transitions = TransitionMatrix(undef,n,n)
    for dest in 1:n
        sigmas = dijkstra_shortest_paths(g,dest;allpaths=false).pathcounts
        all(isfinite,sigmas) || throw(ArgumentError("shortest-path counts must be finite"))
        transitions[dest,dest] = DiscreteNonParametric(UInt16[dest],[1.0])
        for source in 1:n
            if source == dest
                continue
            end
            next_vertices = UInt16[w for w in neighbors(g,source) if D[w,dest] == D[source,dest] -1]
            probabilities = [sigmas[w] / sigmas[source] for w in next_vertices]
            transitions[source,dest] = DiscreteNonParametric(next_vertices,probabilities)
        end
    end
    transitions
end

struct GraphWithCaches
    graph::StaticGraph{Int,Int}
    edge2id::Dict{Edge{Int},Int}
    distance_cache::Union{Nothing,Matrix{UInt16}}
    transition_cache::Union{Nothing,TransitionMatrix}
end

function distances(t::GraphWithCaches)::Matrix{UInt16}
    t.distance_cache !== nothing || throw(ArgumentError("distance cache was not requested by the configurations"))
    return t.distance_cache
end

function transitions(t::GraphWithCaches)::TransitionMatrix
    t.transition_cache !== nothing || throw(ArgumentError("transition cache was not requested by the configurations"))
    return t.transition_cache
end

neighbors_slice(t::GraphWithCaches, v::UInt16)::AbstractVector{Int} = neighbors(t.graph,v)
canonical_edge_id(t::GraphWithCaches, edge::AbstractEdge)::Int = t.edge2id[canonical_edge(edge)]
canonical_edge_id(t::GraphWithCaches, source::UInt16, target::UInt16)::Int = canonical_edge_id(t,Edge(source,target))

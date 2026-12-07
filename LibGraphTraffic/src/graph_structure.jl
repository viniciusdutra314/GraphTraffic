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
const DistanceCache = Base.OncePerProcess{Matrix{UInt16}}

function build_transitions(g::AbstractSimpleGraph, D::Union{Nothing,AbstractMatrix{UInt16}})::TransitionMatrix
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
const TransitionCache = Base.OncePerProcess{TransitionMatrix}

struct Topology{D<:DistanceCache,T<:TransitionCache}
    graph::StaticGraph{Int,Int}
    edge2id::Dict{Edge{Int},Int}
    distance_cache::D
    transition_cache::T
end

function Topology(g::AbstractSimpleGraph)::Topology
    !is_directed(g) || throw(ArgumentError("the simulator requires an undirected graph"))
    2 <= nv(g) <= typemax(UInt16) || throw(ArgumentError("vertex count must be in 2:65535"))
    simple_graph = SimpleGraph{Int}(g)
    ne(simple_graph) == ne(g) || throw(ArgumentError("parallel edges are unsupported"))
    is_connected(simple_graph) || throw(ArgumentError("the simulator requires a connected graph"))
    !has_self_loops(simple_graph) || throw(ArgumentError("self loops are unsupported"))
    graph = StaticGraph{Int,Int}(StaticGraph(simple_graph))
    edge2id = Dict(canonical_edge(edge) => id for (id,edge) in enumerate(edges(graph)))
    dc = DistanceCache(() -> build_distance_matrix(graph))
    tc = TransitionCache(() -> build_transitions(graph,dc()))
    Topology(graph,edge2id,dc,tc)
end

distances(t::Topology)::Matrix{UInt16} = t.distance_cache()
transitions(t::Topology)::TransitionMatrix = t.transition_cache()
neighbors_slice(t::Topology, v::UInt16)::AbstractVector{Int} = neighbors(t.graph,v)
canonical_edge_id(t::Topology, edge::AbstractEdge)::Int = t.edge2id[canonical_edge(edge)]
canonical_edge_id(t::Topology, source::UInt16, target::UInt16)::Int = canonical_edge_id(t,Edge(source,target))

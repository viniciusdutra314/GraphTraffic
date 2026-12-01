abstract type Routing end
struct MinimalPaths <: Routing end
struct RandomWalk <: Routing end
struct LimitedVisibility <: Routing
    radius::UInt16
    function LimitedVisibility(radius::Integer)::LimitedVisibility
        0 <= radius <= typemax(UInt16) ||
            throw(ArgumentError("visibility must fit UInt16"))
        new(UInt16(radius))
    end
end

function assert_validate_graph(graph::AbstractSimpleGraph)::Nothing
    !is_directed(graph) || throw(ArgumentError("the simulator requires an undirected graph"))
    2 <= nv(graph) <= typemax(UInt16) || throw(ArgumentError("vertex count must be in 2:65535"))
    is_connected(graph) || throw(ArgumentError("the simulator requires a connected graph"))
    #even though the type is called AbstractSIMPLEGraph, it can be non simple
    !has_self_loops(graph) || throw(ArgumentError("self loops are unsupported"))
    nothing
end

function canonical_edge(edge::AbstractEdge)::Edge{Int}
    source, target = src(edge), dst(edge)
    return is_canonical_edge(edge) ? Edge(Int(source),Int(target)) : Edge(Int(target),Int(source))
end

function validate_initial_capacity(graph::AbstractSimpleGraph,
                                   capacities::AbstractDict{<:AbstractEdge,<:Unsigned})::Dict{Edge{Int},UInt}
    graph_edges = Set(canonical_edge(edge) for edge in edges(graph))
    capacity_edges = Set(canonical_edge(edge) for edge in keys(capacities))
    length(capacity_edges) == length(capacities) ||
        throw(ArgumentError("initial_capacity contains duplicate undirected edges"))
    capacity_edges == graph_edges ||
        throw(ArgumentError("initial_capacity edges must match graph edges"))
    all(value -> 0 < value <= typemax(UInt), values(capacities)) ||
        throw(ArgumentError("initial_capacity values must be positive and fit UInt"))
    Dict{Edge{Int},UInt}(canonical_edge(edge) => UInt(value) for (edge, value) in capacities)
end


function assign_capacity_per_edge(graph::AbstractSimpleGraph, capacity_per_edge::Integer)::Dict{Edge{Int},UInt}
    0 < capacity_per_edge <= typemax(UInt) ||
        throw(ArgumentError("capacity_per_edge must be positive and fit UInt"))
    Dict{Edge{Int},UInt}(canonical_edge(edge) => UInt(capacity_per_edge) for edge in edges(graph))
end

function distribute_total_capacity(graph::AbstractSimpleGraph, total_capacity::Integer;
                                   rng::Random.AbstractRNG=Random.default_rng())::Dict{<:AbstractEdge,UInt}
    0 < total_capacity <= typemax(UInt) ||
        throw(ArgumentError("total_capacity must be positive and fit UInt"))
    m::Integer = ne(graph)
    m > 0 || throw(ArgumentError("graph must contain an edge"))
    total_capacity >= m || throw(ArgumentError("total_capacity must be at least the number of edges"))
    q, r = divrem(UInt(total_capacity), UInt(m))
    capacities = fill(q, m)
    for i in 1:Int(r)
        capacities[i] += 1
    end
    Random.shuffle!(rng, capacities)
    Dict(zip(edges(graph), capacities))
end

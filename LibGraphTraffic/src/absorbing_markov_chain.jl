function validate_visibility_graph(g::AbstractSimpleGraph)::Nothing
    !is_directed(g) || throw(ArgumentError("graph must be undirected"))
    is_connected(g) || throw(ArgumentError("graph must be connected"))
    nothing
end

function limited_visibility_transition_matrix(
    g::AbstractSimpleGraph;
    target::Integer,
    visibility_radius::Integer,
)::SparseMatrixCSC{Float64}
    visibility_radius >= 0 || throw(ArgumentError("visibility_radius must be nonnegative"))
    1 <= target <= nv(g) || throw(ArgumentError("target must be a graph vertex"))
    validate_visibility_graph(g)
    shortest_path_region = Set(neighborhood(g, target, visibility_radius))
    random_walk_region = [v for v in vertices(g) if v ∉ shortest_path_region]
    limited_visibility_transition_matrix(g, shortest_path_region, random_walk_region)
end

function limited_visibility_transition_matrix(g::AbstractSimpleGraph, shortest_path_region::Set{<:Integer},
                                              random_walk_region::Vector{<:Integer})::SparseMatrixCSC{Float64}
    id_old_to_new = Dict(v => i for (i, v) in enumerate(random_walk_region))
    supernode = length(random_walk_region) + 1
    P = spzeros(Float64, supernode, supernode)
    for u in random_walk_region
        for v in neighbors(g, u)
            j = v ∈ shortest_path_region ? supernode : id_old_to_new[v]
            P[id_old_to_new[u], j] += 1.0 / degree(g, u)
        end
    end
    P[supernode, supernode] = 1.0
    return P
end

function expected_visibility_region_hitting_time(
    g::AbstractSimpleGraph;
    target::Integer,
    visibility_radius::Integer,
)::Vector{Float64}
    P = limited_visibility_transition_matrix(g; target, visibility_radius)
    expected_hitting_time(P)
end

"""Compute hitting times with the last state of `P` as the absorbing state."""
function expected_hitting_time(P::SparseMatrixCSC{Float64})::Vector{Float64}
    Q = P[1:end-1, 1:end-1]
    (I - Q) \ ones(size(Q, 1))
end


function expected_limited_visibility_route_length(
    g::AbstractSimpleGraph; target::Integer, visibility_radius::Integer,
)::Vector{Float64}
    visibility_radius >= 0 || throw(ArgumentError("visibility_radius must be nonnegative"))
    1 <= target <= nv(g) || throw(ArgumentError("target must be a graph vertex"))
    validate_visibility_graph(g)
    expected_route_length(g, target, visibility_radius)
end

function expected_route_length(g::AbstractSimpleGraph, target::Integer, visibility_radius::Integer)::Vector{Float64}
    distances = gdistances(g, target)
    shortest_path_region = Set(v for v in vertices(g) if distances[v] <= visibility_radius)
    random_walk_region = [v for v in vertices(g) if v ∉ shortest_path_region]
    route_lengths = Float64.(distances)
    if !isempty(random_walk_region)
        P = limited_visibility_transition_matrix(g, shortest_path_region, random_walk_region)
        hitting_times = expected_hitting_time(P)
        for (v, hitting_time) in zip(random_walk_region, hitting_times)
            route_lengths[v] = hitting_time + visibility_radius
        end
    end
    route_lengths
end


function average_expected_limited_visibility_route_length(
    g::AbstractSimpleGraph; visibility_radius::Integer,
    ntasks::Integer=Threads.threadpoolsize(),
)::Float64
    vertex_count = nv(g)
    vertex_count > 1 || throw(ArgumentError("graph must have at least two vertices"))
    visibility_radius >= 0 || throw(ArgumentError("visibility_radius must be nonnegative"))
    ntasks > 0 || throw(ArgumentError("ntasks must be positive"))
    validate_visibility_graph(g)
    workers = Int(min(ntasks,vertex_count))
    tasks = @sync map(1:workers) do worker
        Threads.@spawn sum(worker:workers:vertex_count) do target
            sum(expected_route_length(g,target,visibility_radius))
        end
    end
    sum(fetch,tasks) / (vertex_count * (vertex_count - 1))
end

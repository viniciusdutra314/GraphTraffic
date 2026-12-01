mutable struct EdgeState
    const edge::Edge{Int}
    const queue::Vector{Message}
    capacity::UInt64
end
EdgeState(edge::Edge{Int}, capacity::UInt64)::EdgeState = EdgeState(edge,Message[],capacity)

function message_exit_vertex(message::Message, edge_state::EdgeState)::UInt16
    edge = canonical_edge(edge_state.edge)
    return iszero(message.packed & REVERSE_DIRECTION_BIT) ? dst(edge) : src(edge)
end

function add_message!(edge::EdgeState, message::Message)::Nothing
    push!(edge.queue,message)
    return nothing
end

function serve_messages!(process::F, edge::EdgeState)::Nothing where {F}
    indices = 1:Int(min(edge.capacity,length(edge.queue)))
    try
        foreach(process,view(edge.queue,indices))
    finally
        deleteat!(edge.queue,indices)
    end
    return nothing
end

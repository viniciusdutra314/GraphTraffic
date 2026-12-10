abstract type Observer end

observer_hook_generated!(observer::Observer, message::Message, time::UInt64)::Nothing = nothing
observer_hook_forwarded!(observer::Observer, message::Message, vertex::UInt16, time::UInt64)::Nothing = nothing
observer_hook_arrived!(observer::Observer, message::Message, time::UInt64)::Nothing = nothing
observer_hook_arrived!(observer::Observer, message::Message, time::UInt64, ::GraphWithCaches)::Nothing =
    observer_hook_arrived!(observer,message,time)
observer_hook_edge_entered!(observer::Observer, edge_id::Int, message::Message, time::UInt64)::Nothing = nothing
observer_hook_before_service!(observer::Observer, time::UInt64, edges::Vector{EdgeState})::Nothing = nothing
observer_needs_distance_matrix(observer::Observer)::Bool=false
observer_needs_transition_matrix(observer::Observer)::Bool=false


function prepare_observer(observer::O, ::GraphWithCaches)::O where {O<:Observer}
    observer
end

function validate_warmup(warmup::Integer)::UInt64
    return UInt64(validate_time(warmup,"warmup must be between 0 and 2^31 - 1"))
end

include("observers/edge_queue.jl")
include("observers/edge_received_messages.jl")
include("observers/edge_capacity.jl")
include("observers/free_flow.jl")
include("observers/total_messages.jl")
include("observers/vertex_stats.jl")

# Bit 31 is clear for the canonical direction (lower vertex ID to higher)
# and set for the reverse direction. The lower 31 bits store the creation time.
const REVERSE_DIRECTION_BIT = UInt32(1) << 31
const MAX_MESSAGE_TIME = ~REVERSE_DIRECTION_BIT

function validate_time(time::Integer, error_message::String)::UInt32
    0 <= time <= MAX_MESSAGE_TIME || throw(ArgumentError(error_message))
    return UInt32(time)
end

is_canonical_edge(edge::AbstractEdge)::Bool = src(edge) <= dst(edge)

struct Message
    source::UInt16
    destination::UInt16
    packed::UInt32
    function Message(source::Integer, destination::UInt16, created_time::UInt32,
                     hop::AbstractEdge)::Message
        0 < source <= typemax(UInt16) && destination > 0 ||
            throw(ArgumentError("message vertices must be in 1:65535"))
        source != destination || throw(ArgumentError("message source needs to be different than destination"))
        validate_time(created_time,"message creation time must fit 31 bits")
        hop_start, hop_end = src(hop), dst(hop)
        0 < hop_start <= typemax(UInt16) && 0 < hop_end <= typemax(UInt16) ||
            throw(ArgumentError("message hop vertices must be in 1:65535"))
        hop_start != hop_end || throw(ArgumentError("message hop vertices must be different"))
        packed = is_canonical_edge(hop) ? created_time : created_time | REVERSE_DIRECTION_BIT
        new(source,destination,packed)
    end
end

"""Create a message with its original source at `src(first_edge)`."""
Message(first_edge::AbstractEdge, destination::UInt16, created_time::UInt32)::Message =
    Message(src(first_edge),destination,created_time,first_edge)

source(m::Message)::UInt16 = m.source
destination(m::Message)::UInt16 = m.destination
created_time(m::Message)::UInt32 = m.packed & MAX_MESSAGE_TIME


forward_message(m::Message, next_edge::AbstractEdge)::Message =
    Message(source(m),destination(m),created_time(m),next_edge)

routing_needs_matrices(::RandomWalk)::Bool = false
routing_needs_matrices(::MinimalPaths)::Bool = true
routing_needs_matrices(routing::LimitedVisibility)::Bool = routing.radius > 0

next_vertex(rng::AbstractRNG, ::RandomWalk, t::GraphWithCaches,
            current::UInt16, target::UInt16)::UInt16 = UInt16(rand(rng,neighbors_slice(t,current)))
next_vertex(rng::AbstractRNG, ::MinimalPaths, t::GraphWithCaches,
            current::UInt16, target::UInt16)::UInt16 = rand(rng,transitions(t)[current,target])
function next_vertex(rng::AbstractRNG, routing::LimitedVisibility, t::GraphWithCaches,
                     current::UInt16, target::UInt16)::UInt16
    if iszero(routing.radius) || distances(t)[current,target] > routing.radius
        return next_vertex(rng,RandomWalk(),t,current,target)
    end
    return next_vertex(rng,MinimalPaths(),t,current,target)
end

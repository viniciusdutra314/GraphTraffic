using Supposition: @check, Data

const QUEUE_DIRECTIONS = Data.Vectors(Data.Booleans(); max_size=24)
const QUEUE_CAPACITIES = Data.SampledFrom([UInt64.(0:24); typemax(UInt64)])

function edge_queue_messages(directions::Vector{Bool}, time_offset::Int=0)::Vector{Message}
    return [reverse ? Message(Edge(2,1),UInt16(1),UInt32(time_offset+i)) :
                      Message(Edge(1,2),UInt16(2),UInt32(time_offset+i))
            for (i,reverse) in enumerate(directions)]
end

@testset "EdgeState" begin
    @check max_examples=200 function both_directions_share_one_fifo(directions=QUEUE_DIRECTIONS)
        messages = edge_queue_messages([false,true,directions...])
        sim = new_sim(path_graph(2);routing=MinimalPaths(),capacity=1,observers=())
        for message in messages
            edge_id = GT.canonical_edge_id(Topology(sim.graph),Edge(source(message),destination(message)))
            GT.add_message!(sim.edge_states[edge_id],message)
        end
        return only(sim.edge_states).queue == messages
    end

    max_vertex_id = Int(typemax(UInt16))
    @check max_examples=200 function message_exit_matches_the_oriented_destination(
        lower_vertex=Data.Integers(1,max_vertex_id-1),
        gap=Data.Integers(1,max_vertex_id-1),
        reverse_direction=Data.Booleans(),
        time=Data.Integers(UInt32(0),UInt32(typemax(Int32))),
    )
        upper_vertex = min(lower_vertex+gap,max_vertex_id)
        canonical_edge = Edge(lower_vertex,upper_vertex)
        oriented_edge = reverse_direction ? reverse(canonical_edge) : canonical_edge
        message = Message(oriented_edge,UInt16(dst(oriented_edge)),time)
        edge = EdgeState(canonical_edge,UInt64(1))
        return message_exit_vertex(message,edge) == dst(oriented_edge)
    end

    @check max_examples=200 function service_consumes_the_fifo_prefix(
        directions=QUEUE_DIRECTIONS, capacity=QUEUE_CAPACITIES,
    )
        messages = edge_queue_messages(directions)
        edge = EdgeState(Edge(1,2),copy(messages),capacity)
        served = Message[]
        GT.serve_messages!(message -> push!(served,message),edge)

        served_count = min(capacity,length(messages))
        return served == collect(Iterators.take(messages,served_count)) &&
               edge.queue == collect(Iterators.drop(messages,served_count))
    end

    @check max_examples=200 function later_arrivals_join_the_tail(
        initial_directions=QUEUE_DIRECTIONS, later_directions=QUEUE_DIRECTIONS,
        capacity=QUEUE_CAPACITIES,
    )
        initial_messages = edge_queue_messages(initial_directions)
        later_messages = edge_queue_messages(later_directions,length(initial_messages))
        edge = EdgeState(Edge(1,2),copy(initial_messages),capacity)
        served = Message[]
        GT.serve_messages!(message -> push!(served,message),edge)
        for message in later_messages
            GT.add_message!(edge,message)
        end
        GT.serve_messages!(message -> push!(served,message),edge)

        return vcat(served,edge.queue) == vcat(initial_messages,later_messages)
    end
end

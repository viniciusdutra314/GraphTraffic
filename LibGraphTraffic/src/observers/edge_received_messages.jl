struct ObserverEdgeReceivedMessages <: Observer
    warmup::UInt64
    counts::Vector{UInt64}
end
ObserverEdgeReceivedMessages(; warmup::Integer=0)::ObserverEdgeReceivedMessages =
    ObserverEdgeReceivedMessages(validate_warmup(warmup),UInt64[])

function prepare_observer(o::ObserverEdgeReceivedMessages, graph_with_caches::GraphWithCaches)::ObserverEdgeReceivedMessages
    return ObserverEdgeReceivedMessages(o.warmup,zeros(UInt64,ne(graph_with_caches.graph)))
end

function observer_hook_edge_entered!(stats::ObserverEdgeReceivedMessages, edge_id::Int, ::Message, time::UInt64)::Nothing
    if time > stats.warmup
        stats.counts[edge_id] += 1
    end
    return nothing
end

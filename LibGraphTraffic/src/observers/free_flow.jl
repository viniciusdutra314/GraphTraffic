mutable struct ObserverFreeFlowRate <: Observer
    const warmup::UInt64
    num_samples::UInt64
    const counts::Vector{UInt64}
end
ObserverFreeFlowRate(; warmup::Integer=0)::ObserverFreeFlowRate =
    ObserverFreeFlowRate(validate_warmup(warmup),0,UInt64[])

function prepare_observer(o::ObserverFreeFlowRate, graph_with_caches::GraphWithCaches)::ObserverFreeFlowRate
    ObserverFreeFlowRate(o.warmup,0,zeros(UInt64,ne(graph_with_caches.graph)))
end

function observer_hook_before_service!(o::ObserverFreeFlowRate, time::UInt64, edges::Vector{EdgeState})::Nothing
    if time <= o.warmup
        return
    end
    o.num_samples += 1
    for (i,edge) in enumerate(edges)
        o.counts[i] += length(edge.queue) <= edge.capacity
    end
    return nothing
end

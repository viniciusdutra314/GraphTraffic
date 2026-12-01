struct ObserverEdgeQueue <: Observer
    warmup::UInt64
    histograms::Vector{Dict{UInt64,UInt64}}
end
ObserverEdgeQueue(; warmup::Integer=0)::ObserverEdgeQueue =
    ObserverEdgeQueue(validate_warmup(warmup),Dict{UInt64,UInt64}[])

function prepare_observer(o::ObserverEdgeQueue, topology::Topology)::ObserverEdgeQueue
    ObserverEdgeQueue(o.warmup,[Dict{UInt64,UInt64}() for _ in 1:ne(topology.graph)])
end

function observer_hook_before_service!(stats::ObserverEdgeQueue, time::UInt64, edges::Vector{EdgeState})::Nothing
    if time <= stats.warmup
        return
    end
    for (histogram,edge) in zip(stats.histograms,edges)
        size = length(edge.queue)
        histogram[size] = get(histogram,size,UInt64(0)) + 1
    end
    return nothing
end

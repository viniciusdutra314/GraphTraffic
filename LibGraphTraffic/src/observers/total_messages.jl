struct ObserverTotalMessages <: Observer
    warmup::UInt64
    totals::Vector{UInt64}
end
ObserverTotalMessages(; warmup::Integer=0)::ObserverTotalMessages =
    ObserverTotalMessages(validate_warmup(warmup),UInt64[])

function observer_hook_before_service!(stats::ObserverTotalMessages, time::UInt64, edges::Vector{EdgeState})::Nothing
    if time <= stats.warmup
        return
    end
    push!(stats.totals,sum(length(edge.queue) for edge in edges))
    return nothing
end

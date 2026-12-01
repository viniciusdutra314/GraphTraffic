const CapacitySample = @NamedTuple{iteration::UInt64,capacities::Vector{UInt64}}

struct ObserverEdgeCapacity <: Observer
    update_interval::UInt64
    warmup::UInt64
    samples::Vector{CapacitySample}
end

function ObserverEdgeCapacity(; update_interval::Integer=1, warmup::Integer=0)::ObserverEdgeCapacity
    0 < update_interval <= typemax(UInt64) ||
        throw(ArgumentError("update_interval must be positive and fit UInt64"))
    ObserverEdgeCapacity(UInt64(update_interval),validate_warmup(warmup),CapacitySample[])
end

function observer_hook_before_service!(observer::ObserverEdgeCapacity, time::UInt64, edges::Vector{EdgeState})::Nothing
    if time <= observer.warmup || time % observer.update_interval != 0
        return
    end
    push!(observer.samples,(iteration=time,capacities=[edge.capacity for edge in edges]))
    return nothing
end

function average_edge_capacity(observer::ObserverEdgeCapacity)::Float64
    !isempty(observer.samples) || throw(ArgumentError("no capacity samples after warmup"))
    return mean(mean(Float64.(sample.capacities)) for sample in observer.samples)
end

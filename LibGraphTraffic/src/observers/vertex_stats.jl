struct ObserverVertexStats <: Observer
    warmup::UInt64
    arrived::Vector{UInt64}
    forwarded::Vector{UInt64}
    distance::Vector{UInt64}
    travel_time::Vector{UInt64}
    generated::Vector{UInt64}
end

function ObserverVertexStats(warmup::UInt64,n::Integer)::ObserverVertexStats
    return ObserverVertexStats(warmup,zeros(UInt64,n),zeros(UInt64,n),zeros(UInt64,n),zeros(UInt64,n),zeros(UInt64,n))
end

function ObserverVertexStats(; warmup::Integer=0)::ObserverVertexStats
    return ObserverVertexStats(validate_warmup(warmup),0)
end

function prepare_observer(o::ObserverVertexStats,t::Topology)::ObserverVertexStats
    return ObserverVertexStats(o.warmup,nv(t.graph))
end

function observer_hook_generated!(s::ObserverVertexStats,m::Message,time::UInt64)::Nothing
    if time <= s.warmup
        return
    end
    s.generated[source(m)] += 1
    return nothing
end
function observer_hook_forwarded!(s::ObserverVertexStats,m::Message,v::UInt16,time::UInt64)::Nothing
    if time <= s.warmup
        return
    end
    s.forwarded[v] += 1
    return nothing
end
function observer_hook_arrived!(s::ObserverVertexStats,m::Message,time::UInt64,get_distances::F)::Nothing where {F<:Function}
    creation = created_time(m)
    if creation <= s.warmup
        return
    end
    v = destination(m)
    distance = get_distances()[source(m),v]
    s.arrived[v] += 1
    s.travel_time[v] += time-creation+1
    s.distance[v] += distance
    return nothing
end

function average_delay(observer::ObserverVertexStats)::Float64
    distances = observer.distance
    ratios = [Float64(observer.travel_time[v])/distances[v] for v in eachindex(distances) if !iszero(distances[v])]
    !isempty(ratios) || throw(ArgumentError("no arrived packets to average"))
    return mean(ratios) - 1
end

function average_traveling_time(observer::ObserverVertexStats)::Float64
    arrived = sum(Float64,observer.arrived)
    arrived > 0 || throw(ArgumentError("no arrived packets to average"))
    return sum(Float64,observer.travel_time) / arrived
end

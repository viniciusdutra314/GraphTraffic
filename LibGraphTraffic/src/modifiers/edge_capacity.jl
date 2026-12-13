struct ModifierEdgeCapacity <: Modifier
    free_flow_rate::Float64
    free_flow_sampling_time::UInt64
    momentum::Float64
    warmup::UInt64
    past_histograms::Vector{Vector{Float64}}
    current_histograms::Vector{Vector{Float64}}
end

function ModifierEdgeCapacity(; free_flow_rate::Real,
                              free_flow_sampling_time::Integer,
                              momentum::Real=0.0, warmup::Integer=0)::ModifierEdgeCapacity
    rate = Float64(free_flow_rate)
    smoothing = Float64(momentum)
    0 < rate <= 1 || throw(ArgumentError("free_flow_rate must be in (0, 1]"))
    0 <= smoothing < 1 || throw(ArgumentError("momentum must be in [0, 1)"))
    0 < free_flow_sampling_time <= typemax(UInt64) ||
        throw(ArgumentError("free_flow_sampling_time must be positive and fit UInt64"))
    ModifierEdgeCapacity(rate,UInt64(free_flow_sampling_time),smoothing,validate_warmup(warmup),
                         Vector{Float64}[],Vector{Float64}[])
end

function prepare_modifier(m::ModifierEdgeCapacity, graph_with_caches::GraphWithCaches)::ModifierEdgeCapacity
    edge_count = ne(graph_with_caches.graph)
    append!(m.past_histograms, (Float64[] for _ in 1:edge_count))
    append!(m.current_histograms, (Float64[] for _ in 1:edge_count))
    return m
end

function may_resize_histogram_with_zeros!(histogram::Vector{Float64}, bins::Int)::Vector{Float64}
    missing_bins = bins - length(histogram)
    if missing_bins > 0
        append!(histogram,Iterators.repeated(0.0,missing_bins))
    end
    return histogram
end

function modifier_hook_before_service!(m::ModifierEdgeCapacity, time::UInt64, edges::Vector{EdgeState})::Nothing
    if time <= m.warmup
        return nothing
    end
    for (edge, current_hist) in zip(edges, m.current_histograms)
        bin = length(edge.queue) + 1
        may_resize_histogram_with_zeros!(current_hist, bin)
        current_hist[bin] += 1.0 / m.free_flow_sampling_time
    end
    if (time - m.warmup) % m.free_flow_sampling_time != 0
        return nothing
    end

    for (edge, current_hist, past_hist) in zip(edges, m.current_histograms, m.past_histograms)
        if isempty(past_hist)
            append!(past_hist, current_hist)
        end
        may_resize_histogram_with_zeros!(past_hist, length(current_hist))
        estimate = 0
        cumulative = 0.0
        for bin in eachindex(past_hist)
            past_hist[bin] = (1-m.momentum)*get(current_hist,bin,0.0) + m.momentum*past_hist[bin]
            cumulative += past_hist[bin]
            if cumulative < m.free_flow_rate
                estimate += 1
            end
        end
        edge.capacity = round(UInt64,sqrt(Float64(edge.capacity)*max(1,estimate)))
        empty!(current_hist)
    end
    return nothing
end

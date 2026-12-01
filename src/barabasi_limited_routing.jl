module BarabasiLimitedRouting

using LibGraphTraffic
using Graphs
using DataFrames
using CairoMakie
using Random: default_rng

function simulation(; ntasks::Integer=Threads.threadpoolsize())::DataFrame
    n = 500
    m = 1
    message_rate = 0.01
    iterations = 300_000
    warmup = 30_000
    initial_capacity_per_edge = 1
    free_flow_rate = 0.999
    free_flow_sampling_time = 100
    graph = barabasi_albert(n, m; complete=true)
    topology = Topology(graph)
    visibilities = 0:diameter(graph)
    expected_by_visibility = Dict(visibility => average_expected_limited_visibility_route_length(
        graph; visibility_radius=visibility, ntasks) for visibility in visibilities)

    capacity_modifier = ModifierEdgeCapacity(; free_flow_rate, free_flow_sampling_time)
    config_options = (; message_rate, iterations, rng=default_rng(), observers=(ObserverVertexStats(; warmup),))
    initial_capacity = assign_capacity_per_edge(graph, initial_capacity_per_edge)

    function summarize(result::Simulation)::NamedTuple
        visibility = Int(result.config.routing.radius)
        capacity_strategy = isnothing(result.config.modifier) ? "fixed" : "adaptive"
        expected = expected_by_visibility[visibility]
        travel_time = average_traveling_time(observer(result, ObserverVertexStats))
        return (; visibility, capacity_strategy, travel_time_ratio=travel_time / expected,
                average_edge_capacity=average_edge_capacity(result),
                total_edge_capacity=total_edge_capacity(result))
    end

    adaptive_experiments = (
        (; topology, config=Config(; config_options..., routing=LimitedVisibility(visibility),
                                   initial_capacity, modifier=capacity_modifier))
        for visibility in visibilities
    )
    adaptive = simulate_batch(adaptive_experiments, summarize; ntasks)

    fixed_experiments = (
        begin
            capacity = distribute_total_capacity(graph, row.total_edge_capacity)
            (; topology, config=Config(; config_options..., routing=LimitedVisibility(row.visibility),
                                       initial_capacity=capacity))
        end
        for row in eachrow(adaptive)
    )
    fixed = simulate_batch(fixed_experiments, summarize; ntasks)
    return sort!(vcat(adaptive, fixed), [:visibility, :capacity_strategy])
end

function visualization(table::AbstractDataFrame;
                       directory::AbstractString)::Nothing
    adaptive = sort(table[table.capacity_strategy .== "adaptive", :], :visibility)
    fixed = sort(table[table.capacity_strategy .== "fixed", :], :visibility)
    figure = Figure(size=(1000, 400))
    xtics = sort(unique(vcat(adaptive.visibility, fixed.visibility)))

    time_axis = Axis(figure[1, 1]; xlabel="Visibilidade",
                     ylabel="Tempo médio / tempo teórico", yscale=log10, xticks=xtics)
    scatterlines!(time_axis, adaptive.visibility, adaptive.travel_time_ratio;
                  color=:blue, label="Adaptada")
    scatterlines!(time_axis, fixed.visibility, fixed.travel_time_ratio;
                  color=:orange, label="Fixa")
    hlines!(time_axis, [1]; color=:gray, linestyle=:dash, label="Sem atraso = 1")
    axislegend(time_axis; position=:lt)

    capacity_axis = Axis(figure[1, 2]; xlabel="Visibilidade",
                         ylabel="Capacidade média final por aresta",
                         title="Capacidade adaptada", yscale=log10, xticks=xtics)
    scatterlines!(capacity_axis, adaptive.visibility, adaptive.average_edge_capacity;
                  color=:green)
    save(joinpath(directory, "barabasi-limited-routing.svg"), figure)
    nothing
end

end

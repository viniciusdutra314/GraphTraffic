@testset "Graph validation requires connectivity" begin
    graph = path_graph(4)
    @test nv(Topology(graph).graph) == 4
    # Removing the middle edge splits the path into {1, 2} and {3, 4}.
    rem_edge!(graph, 2, 3)
    @test_throws ArgumentError("the simulator requires a connected graph") Topology(graph)
end

@testset "Simulator graph input errors" begin
    @test_throws ArgumentError("the simulator requires an undirected graph") Topology(complete_digraph(2))
    @test_throws ArgumentError("vertex count must be in 2:65535") Topology(SimpleGraph(1))
    @test_throws ArgumentError("vertex count must be in 2:65535") Topology(SimpleGraph(65536))
    graph = path_graph(2)
    add_edge!(graph, 1, 1)
    @test_throws ArgumentError("self loops are unsupported") Topology(graph)
end

@testset "Limited visibility radius fits UInt16" begin
    for radius in (0, 1, typemax(UInt16), big(typemax(UInt16)))
        @test LimitedVisibility(radius).radius == radius
    end
    for radius in (-1, -(big(1) << 100), big(1) << 100)
        @test_throws ArgumentError("visibility must fit UInt16") LimitedVisibility(radius)
    end
end

@testset "Initial capacity errors" begin
    graph = path_graph(3)
    first_edge, second_edge = Edge(1, 2), Edge(2, 3)
    valid = Dict(first_edge => UInt(7), second_edge => UInt(2))
    @test_throws ArgumentError("initial_capacity contains duplicate undirected edges") simulate(
        graph, Config(; routing=MinimalPaths(), message_rate=0.5, iterations=0, rng=Xoshiro(1),
                         initial_capacity=merge(valid, Dict(Edge(2, 1) => UInt(3)))),
    )
    @test_throws ArgumentError("initial_capacity edges must match graph edges") simulate(
        graph, Config(; routing=MinimalPaths(), message_rate=0.5, iterations=0, rng=Xoshiro(1),
                         initial_capacity=Dict(first_edge => UInt(7))),
    )
    @test_throws ArgumentError("initial_capacity values must be positive and fit UInt") simulate(
        graph, Config(; routing=MinimalPaths(), message_rate=0.5, iterations=0, rng=Xoshiro(1),
                         initial_capacity=merge(valid, Dict(second_edge => UInt(0)))),
    )
    @test_throws ArgumentError("initial_capacity values must be positive and fit UInt") simulate(
        graph, Config(; routing=MinimalPaths(), message_rate=0.5, iterations=0, rng=Xoshiro(1),
                         initial_capacity=Dict(first_edge => UInt128(7), second_edge => UInt128(typemax(UInt)) + 1)),
    )
end

@testset "Uniform and balanced capacity assignment" begin
    graph = path_graph(3)
    @test assign_capacity_per_edge(graph, 3) == Dict(Edge(1, 2) => UInt(3), Edge(2, 3) => UInt(3))
    cases = (
        (2, UInt[1, 1]),    # One unit per edge, the minimum total.
        (3, UInt[1, 2]),    # The extra unit goes to one edge.
        (8, UInt[4, 4]),    # Eight splits evenly across two edges.
        (20, UInt[10, 10]), # Twenty splits evenly across two edges.
    )
    for (total, expected) in cases
        @testset "total=$total" begin
            capacities = distribute_total_capacity(graph, total; rng=MersenneTwister(42))
            @test Set(keys(capacities)) == Set(edges(graph))
            @test sort!(collect(values(capacities))) == expected
            @test capacities == distribute_total_capacity(graph, total; rng=MersenneTwister(42))
        end
    end
    too_large = big(typemax(UInt)) + 1
    invalid_capacities = (
        0,         # Every edge needs capacity to serve at least one message.
        -1,        # Capacity cannot be negative.
        too_large, # The capacity cannot be stored in UInt.
    )
    for capacity in invalid_capacities
        @test_throws ArgumentError("capacity_per_edge must be positive and fit UInt") assign_capacity_per_edge(graph, capacity)
        @test_throws ArgumentError("total_capacity must be positive and fit UInt") distribute_total_capacity(graph, capacity)
    end
    @test_throws ArgumentError("graph must contain an edge") distribute_total_capacity(SimpleGraph(2), 2)
    @test_throws ArgumentError("total_capacity must be at least the number of edges") distribute_total_capacity(graph, 1)
end

@testset "Capacity observer and modifier input errors" begin
    too_large = big(typemax(UInt64)) + 1
    @test_throws ArgumentError("update_interval must be positive and fit UInt64") ObserverEdgeCapacity(update_interval=0)
    @test_throws ArgumentError("update_interval must be positive and fit UInt64") ObserverEdgeCapacity(update_interval=too_large)
    @test_throws ArgumentError("free_flow_rate must be in (0, 1]") ModifierEdgeCapacity(
        free_flow_rate=0, free_flow_sampling_time=1,
    )
    @test_throws ArgumentError("momentum must be in [0, 1)") ModifierEdgeCapacity(
        free_flow_rate=1, free_flow_sampling_time=1, momentum=1,
    )
    @test_throws ArgumentError("free_flow_sampling_time must be positive and fit UInt64") ModifierEdgeCapacity(
        free_flow_rate=1, free_flow_sampling_time=0,
    )
    @test_throws ArgumentError("free_flow_sampling_time must be positive and fit UInt64") ModifierEdgeCapacity(
        free_flow_rate=1, free_flow_sampling_time=too_large,
    )
end

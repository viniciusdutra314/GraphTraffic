@testset "Capacity observer input errors" begin
    too_large = big(typemax(UInt64)) + 1
    @test_throws ArgumentError("update_interval must be positive and fit UInt64") ObserverEdgeCapacity(update_interval=0)
    @test_throws ArgumentError("update_interval must be positive and fit UInt64") ObserverEdgeCapacity(update_interval=too_large)
end

@testset "Observer warmup fits the simulation clock" begin
    @test ObserverEdgeCapacity(warmup=0).warmup === UInt64(0)
    @test ObserverEdgeCapacity(warmup=big(2)^31 - 1).warmup === UInt64(2)^31 - 1
    invalid_warmups = (
        -1,                    # Warmup cannot skip a negative number of ticks.
        UInt64(2)^31,    # Tick 2^31 would require the direction bit.
    )
    for warmup in invalid_warmups
        @test_throws ArgumentError("warmup must be between 0 and 2^31 - 1") ObserverEdgeCapacity(; warmup)
    end
end

@testset "Capacity samples preserve past edge state" begin
    simulation=new_sim(path_graph(3);routing=MinimalPaths(),capacity=2)
    simulation.edge_states[1].capacity=UInt64(7)
    simulation.edge_states[2].capacity=UInt64(9)
    observer=ObserverEdgeCapacity()
    observer_hook_before_service!(observer,UInt64(1),simulation.edge_states)
    simulation.edge_states[1].capacity=UInt64(3)
    @test only(observer.samples).capacities == UInt64[7,9]
    @test getproperty.(simulation.edge_states,:capacity) == UInt64[3,9]
    @test average_edge_capacity(observer) == (7 + 9) / 2
    @test average_edge_capacity(simulation) == (3 + 9) / 2
    @test total_edge_capacity(simulation) == 3 + 9
end

@testset "Capacity observers sample at their configured intervals" begin
    @check max_examples=100 function capacity_samples_follow_interval_and_warmup(
        iterations=Data.Integers(0, 30), update_interval=Data.Integers(1, 10), warmup=Data.Integers(0, 35),
    )
        sim = new_sim(; routing=MinimalPaths(), iterations,
                      observers=(ObserverEdgeCapacity(; update_interval, warmup),))
        expected = [(iteration=tick, capacities=[2])
                    for tick in update_interval:update_interval:iterations if tick > warmup]
        return only(sim.observers).samples == expected
    end
end

@testset "Unavailable or invalid capacity measurements" begin
    empty=new_sim(;routing=MinimalPaths(),iterations=5,observers=(ObserverEdgeCapacity(warmup=10),))
    capacity = only(empty.observers)
    @test isempty(capacity.samples)
    @test_throws ArgumentError("no capacity samples after warmup") average_edge_capacity(capacity)
    huge=new_sim(path_graph(3);routing=MinimalPaths(),capacity=typemax(UInt),observers=())
    @test_throws ArgumentError("total edge capacity does not fit UInt") total_edge_capacity(huge)
end

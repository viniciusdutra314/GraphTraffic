using Test, GraphTraffic, Graphs, Random, HDF5, UUIDs, Serialization
using StableRNGs: StableRNG
using Graphs.SimpleGraphs: AbstractSimpleGraph
using DataFrames: AbstractDataFrame, DataFrame
using CSV
using GraphTraffic.orchestrator: Experiment, run_simulation, run_analysis, run_visualization
import GraphTraffic.orchestrator: simulation, analysis, visualization
const GT=GraphTraffic.Engine


function new_sim(graph_or_topology::Union{AbstractSimpleGraph,CachedTopology}=path_graph(2);
                 routing::GT.Routing,capacity::Integer=2,rate::Real=1.0,
                 observer_warmup::Integer=0,
                 observers::Tuple{Vararg{Observer}}=(ObserverVertexStats(warmup=observer_warmup),
                            ObserverTotalMessages(warmup=observer_warmup),ObserverFreeFlowRate(warmup=observer_warmup),
                            ObserverEdgeQueue(warmup=observer_warmup),ObserverEdgeReceivedMessages(warmup=observer_warmup),
                            ObserverEdgeCapacity(update_interval=2,warmup=observer_warmup)),kwargs...)::Simulation
    graph = graph_or_topology isa CachedTopology ? graph_or_topology.graph : graph_or_topology
    initial_capacity = assign_capacity_per_edge(graph, capacity)
    return Simulation(graph_or_topology; routing, message_rate=rate, initial_capacity, observers, kwargs...)
end

include("topology.jl")
include("expected_routes.jl")
include("parameters.jl")
include("edge_state.jl")
include("engine.jl")
include("observers/edge_capacity.jl")
include("modifiers/edge_capacity.jl")
include("shared_topology.jl")
include("graph_dynamics.jl")
include("free_flow.jl")
include("metadata.jl")
include("orchestrator.jl")



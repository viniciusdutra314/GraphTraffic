module LibGraphTraffic

import CSV
using DataFrames: DataFrame
using Distributions: Bernoulli, DiscreteNonParametric
using Graphs
using Graphs.SimpleGraphs: AbstractSimpleGraph
using LinearAlgebra: I
using Random
using SparseArrays: SparseMatrixCSC, spzeros
using StaticGraphs: StaticGraph
using Statistics: mean

export Config, Simulation, GraphWithCaches, MinimalPaths, RandomWalk, LimitedVisibility,
       run_simulations, assign_capacity_per_edge, distribute_total_capacity
export make_graph_connected!, TransitionMatrix, distances, transitions,
       expected_limited_visibility_route_length, average_expected_limited_visibility_route_length
export Observer, ObserverEdgeQueue, ObserverEdgeReceivedMessages, ObserverEdgeCapacity,
       ObserverTotalMessages, ObserverFreeFlowRate, ObserverVertexStats,
       observer, average_edge_capacity, total_edge_capacity, average_delay, average_traveling_time
export Message, EdgeState, source, destination, created_time, message_exit_vertex, forward_message
export Modifier, ModifierEdgeCapacity, prepare_observer
export observer_hook_generated!, observer_hook_forwarded!, observer_hook_arrived!,
       observer_hook_edge_entered!, observer_hook_before_service!, modifier_hook_before_service!

public prepare_modifier, observer_needs_distance_matrix, observer_needs_transition_matrix,
       modifier_needs_distance_matrix, modifier_needs_transition_matrix

include("parameters.jl")
include("connectivity.jl")
include("graph_structure.jl")
include("graph_dynamics.jl")
include("edge_state.jl")
include("observers.jl")
include("modifiers.jl")
include("simulation.jl")
include("scheduler.jl")
include("absorbing_markov_chain.jl")
end


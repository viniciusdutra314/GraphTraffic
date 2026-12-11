import ProgressMeter
import JLD2
import UUIDs

struct Config{R<:Routing,C<:AbstractDict{<:AbstractEdge,<:Unsigned},
              S<:Tuple{Vararg{Observer}},M<:Union{Nothing,Modifier},G<:AbstractRNG}
    routing::R
    message_rate::Float64
    initial_capacity::C
    iterations::UInt32
    rng::G
    observers::S
    modifier::M
    metadata::Dict{String,Any}

    function Config(; routing::Routing, message_rate::Real,
                    initial_capacity::AbstractDict{<:AbstractEdge,<:Unsigned},
                    iterations::Integer, rng::AbstractRNG=Random.default_rng(),
                    observers::Tuple{Vararg{Observer}}=(),
                    modifier::Union{Nothing,Modifier}=nothing,
                    metadata::AbstractDict{<:AbstractString}=Dict{String,Any}())::Config
        rate = Float64(message_rate)
        0 < rate <= 1 || throw(ArgumentError("message_rate must be in (0, 1]"))
        count = validate_time(iterations,"iterations must be between 0 and 2^31 - 1")
        allunique(map(typeof,observers)) || throw(ArgumentError("observer types must be unique"))
        annotations = deepcopy(convert(Dict{String,Any},metadata))
        return new{typeof(routing),typeof(initial_capacity),typeof(observers),typeof(modifier),typeof(rng)}(
            routing,rate,initial_capacity,count,rng,observers,modifier,annotations)
    end
end

function GraphWithCaches(g::AbstractSimpleGraph, configs::AbstractVector{<:Config};ntasks=Threads.threadpoolsize())::GraphWithCaches
    !is_directed(g) || throw(ArgumentError("the simulator requires an undirected graph"))
    2 <= nv(g) <= typemax(UInt16) || throw(ArgumentError("vertex count must be in 2:65535"))
    simple_graph = SimpleGraph{Int}(g)
    ne(simple_graph) == ne(g) || throw(ArgumentError("parallel edges are unsupported"))
    is_connected(simple_graph) || throw(ArgumentError("the simulator requires a connected graph"))
    !has_self_loops(simple_graph) || throw(ArgumentError("self loops are unsupported"))
    graph = StaticGraph{Int,Int}(StaticGraph(simple_graph))
    edge2id = Dict(canonical_edge(edge) => id for (id,edge) in enumerate(edges(graph)))
    routing_needs_caches = any(config -> routing_needs_matrices(config.routing),configs)
    needs_transitions = routing_needs_caches || any(config ->
        any(observer_needs_transition_matrix,config.observers) ||
        modifier_needs_transition_matrix(config.modifier),configs)
    needs_distances = needs_transitions || any(config ->
        any(observer_needs_distance_matrix,config.observers) ||
        modifier_needs_distance_matrix(config.modifier),configs)
    distance_cache = needs_distances ? build_distance_matrix(graph) : nothing
    transition_cache = needs_transitions ? build_transitions(graph,distance_cache) : nothing
    return GraphWithCaches(graph,edge2id,distance_cache,transition_cache)
end

struct Simulation{G<:AbstractSimpleGraph,C<:Config}
    graph::G
    config::C
    edge_states::Vector{EdgeState}
end

function simulate_on_graph(graph_with_caches::GraphWithCaches, config::Config)::Simulation
    initial_capacity = deepcopy(config.initial_capacity)
    capacities = validate_initial_capacity(graph_with_caches.graph,initial_capacity)
    prepared_observers = map(o -> prepare_observer(deepcopy(o),graph_with_caches),config.observers)
    prepared_observers isa Tuple{Vararg{Observer}} ||
        throw(ArgumentError("prepare_observer must return an Observer instance"))
    edge_states = [EdgeState(canonical_edge(edge),UInt64(capacities[canonical_edge(edge)]))
                   for edge in edges(graph_with_caches.graph)]
    prepared_modifier = prepare_modifier(deepcopy(config.modifier),graph_with_caches)
    prepared_config = Config(; routing=deepcopy(config.routing), message_rate=config.message_rate,
        initial_capacity, config.iterations, config.rng, observers=prepared_observers, modifier=prepared_modifier,
        metadata=config.metadata)
    run_ticks!(graph_with_caches,prepared_config,edge_states)
    return Simulation(graph_with_caches.graph,prepared_config,edge_states)
end

function Base.getproperty(sim::Simulation, name::Symbol)::Any
    if name === :observers
        return getfield(sim,:config).observers
    end
    return getfield(sim,name)
end

Base.propertynames(sim::Simulation, private::Bool=false)::Tuple{Vararg{Symbol}} =
    (fieldnames(typeof(sim))...,:observers)

function observer(sim::Simulation, ::Type{O})::O where {O<:Observer}
    index = findfirst(o -> typeof(o) === O,sim.observers)
    index !== nothing || throw(ArgumentError("simulation does not have an observer of type $O"))
    return sim.observers[index]
end

function total_edge_capacity(sim::Simulation)::UInt
    total = sum((BigInt(edge.capacity) for edge in sim.edge_states); init=big(0))
    total <= typemax(UInt) || throw(ArgumentError("total edge capacity does not fit UInt"))
    return UInt(total)
end

average_edge_capacity(sim::Simulation)::Float64 = mean(Float64(edge.capacity) for edge in sim.edge_states)

function generate_messages!(graph_with_caches::GraphWithCaches, config::Config, edge_states::Vector{EdgeState},
                            rng::AbstractRNG,
                            generation_trial::Bernoulli{Float64}, time::UInt64)::Nothing
    vertex_count = nv(graph_with_caches.graph)
    creation = UInt32(time)
    for vertex in vertices(graph_with_caches.graph)
        if !rand(rng,generation_trial)
            continue
        end
        source = UInt16(vertex)
        dest = UInt16(rand(rng,1:vertex_count))
        while dest == source
            dest = UInt16(rand(rng,1:vertex_count))
        end
        next = next_vertex(rng,config.routing,graph_with_caches,source,dest)
        first_edge = Edge(source,next)
        edge_id = canonical_edge_id(graph_with_caches,first_edge)
        msg = Message(first_edge,dest,creation)
        add_message!(edge_states[edge_id],msg)
        foreach(o -> observer_hook_generated!(o,msg,time),config.observers)
        foreach(o -> observer_hook_edge_entered!(o,edge_id,msg,time),config.observers)
    end
    return nothing
end

function run_ticks!(graph_with_caches::GraphWithCaches, config::Config, edge_states::Vector{EdgeState})::Nothing
    rng = config.rng
    generation_trial = Bernoulli(config.message_rate)
    staged = Vector{@NamedTuple{edge_id::Int,message::Message}}()
    edge_indices = collect(eachindex(edge_states))
    for time in UInt64(1):UInt64(config.iterations)
        generate_messages!(graph_with_caches,config,edge_states,rng,generation_trial,time)
        foreach(o -> observer_hook_before_service!(o,time,edge_states),config.observers)
        modifier_hook_before_service!(config.modifier,time,edge_states)
        shuffle!(rng,edge_indices)
        for edge_state in (edge_states[edge_id] for edge_id in edge_indices)
            serve_messages!(edge_state) do msg
                exit_vertex = message_exit_vertex(msg,edge_state)
                if exit_vertex == destination(msg)
                    foreach(o -> observer_hook_arrived!(o,msg,time,graph_with_caches),config.observers)
                else
                    next = next_vertex(rng,config.routing,graph_with_caches,exit_vertex,destination(msg))
                    next_edge = Edge(exit_vertex,next)
                    next_edge_id = canonical_edge_id(graph_with_caches,next_edge)
                    forwarded = forward_message(msg,next_edge)
                    push!(staged,(edge_id=next_edge_id,message=forwarded))
                    foreach(o -> observer_hook_forwarded!(o,forwarded,exit_vertex,time),config.observers)
                end
            end
        end
        for (; edge_id,message) in staged
            add_message!(edge_states[edge_id],message)
            foreach(o -> observer_hook_edge_entered!(o,edge_id,message,time),config.observers)
        end
        empty!(staged)
    end
    return nothing
end




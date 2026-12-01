abstract type Modifier end

function prepare_modifier(modifier::M, ::Topology)::M where {M<:Union{Nothing,Modifier}}
    modifier
end

modifier_hook_before_service!(::Union{Nothing,Modifier}, ::UInt64, ::Vector{EdgeState})::Nothing = nothing

include("modifiers/edge_capacity.jl")

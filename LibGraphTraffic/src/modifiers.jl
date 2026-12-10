abstract type Modifier end

function prepare_modifier(modifier::M, ::GraphWithCaches)::M where {M<:Union{Nothing,Modifier}}
    modifier
end


modifier_needs_distance_matrix(modifier::Union{Nothing,Modifier})::Bool=false
modifier_needs_transition_matrix(modifier::Union{Nothing,Modifier})::Bool=false
modifier_hook_before_service!(::Union{Nothing,Modifier}, ::UInt64, ::Vector{EdgeState})::Nothing = nothing

include("modifiers/edge_capacity.jl")

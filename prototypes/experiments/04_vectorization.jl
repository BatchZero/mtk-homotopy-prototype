# 04_vectorization.jl — Q4: should vectorized homotopy go through @register_symbolic + broadcast, or @register_array_symbolic?
#
# Two paths under test:
# Path A: use the existing scalar @register_symbolic homotopy via broadcast (`homotopy.(actuals, simplifieds)`)
# Path B: also register an @register_array_symbolic variant
#
# Expectation: in array scenarios Path A produces correct per-element homotopy nodes, and rewrite_trivial eliminates them element-wise.
# If Path A works, Phase 1a does not need @register_array_symbolic.

include(joinpath(@__DIR__, "..", "rewrite_trivial.jl"))
using Test
using Symbolics

@variables x[1:3] p[1:3]

@testset "Q4 vectorized homotopy via broadcast (Path A)" begin
    actuals = [x[i]^2 - p[i] for i in 1:3]
    simplifieds = [x[i] - p[i] for i in 1:3]

    # broadcast the scalar homotopy
    vec_expr = homotopy.(actuals, simplifieds)
    @test length(vec_expr) == 3

    # every element should be a homotopy node
    for i in 1:3
        @test occursin("homotopy", string(vec_expr[i]))
    end

    # element-wise rewrite
    rewritten = rewrite_trivial.(vec_expr)
    @test length(rewritten) == 3
    for i in 1:3
        diff = Symbolics.simplify(Symbolics.unwrap(rewritten[i]) - Symbolics.unwrap(actuals[i]))
        @test isequal(diff, 0)
        @test !occursin("homotopy", string(rewritten[i]))
    end
end

println("Q4 OK (Path A — broadcast works)")

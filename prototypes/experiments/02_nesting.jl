# 02_nesting.jl — Q2: under L0 trivial, does a nested homotopy(homotopy(a1, s1), s2) fully collapse to a1?
#
# Design intent: L0 trivial does not introduce λ, so nesting just picks the innermost actual.
# At L1+ the nesting semantics (shared vs independent λ) is an open question, but at L0 there is no ambiguity.

include(joinpath(@__DIR__, "..", "rewrite_trivial.jl"))
using Test
using Symbolics

@variables x p

@testset "Q2 nested homotopy" begin
    # two levels of nesting
    inner = homotopy(x^2 - p, x - sqrt(p))
    outer = homotopy(inner, x - 1)
    rewritten = rewrite_trivial(outer)

    # expected: both homotopy layers eliminated, leaving the innermost actual = x^2 - p
    expected = x^2 - p
    diff = Symbolics.simplify(Symbolics.unwrap(rewritten) - Symbolics.unwrap(expected))
    @test isequal(diff, 0)

    # three levels of nesting must also be wiped clean
    triple = homotopy(homotopy(homotopy(x, x + 1), x + 2), x + 3)
    @test isequal(Symbolics.unwrap(rewrite_trivial(triple)), Symbolics.unwrap(x))

    # no "homotopy" substring should remain
    @test !occursin("homotopy", string(rewrite_trivial(outer)))
    @test !occursin("homotopy", string(rewrite_trivial(triple)))
end

println("Q2 OK")

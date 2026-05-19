# 01_basic_register.jl — Q1: can SymbolicUtils.Postwalk recognize and rewrite a homotopy(a, s) node?
#
# Expectation: a single-level homotopy(a, s), after rewrite_trivial, becomes a (both in type and in equivalence).

include(joinpath(@__DIR__, "..", "rewrite_trivial.jl"))
using Test
using Symbolics

@variables x p

@testset "Q1 basic register + Postwalk rewrite" begin
    # 1. operator registered successfully: building homotopy(a, s) yields a symbolic expression (it does not immediately evaluate to a)
    e = homotopy(x^2 - p, x - sqrt(p))
    @test e isa Symbolics.Num || e isa SymbolicUtils.BasicSymbolic
    # the node should keep the name "homotopy"
    @test occursin("homotopy", string(e))

    # 2. rewrite_trivial replaces homotopy(a, s) with a
    rewritten = rewrite_trivial(e)
    expected = x^2 - p
    @test isequal(Symbolics.simplify(Symbolics.unwrap(rewritten) - Symbolics.unwrap(expected)), 0)

    # 3. expressions without a homotopy node should be returned as-is
    e_plain = x^2 + 1
    @test isequal(Symbolics.unwrap(rewrite_trivial(e_plain)), Symbolics.unwrap(e_plain))
end

println("Q1 OK")

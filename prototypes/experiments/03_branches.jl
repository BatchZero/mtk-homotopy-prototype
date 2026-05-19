# 03_branches.jl — Q3: can rewrite_trivial rewrite homotopy() nodes that sit inside if-branches?
#
# Modelica models branch expressions as if-then-else (in Symbolics this is IfElse.ifelse).
# Expectation: branch structure is preserved, but homotopy(a, s) nodes inside each branch are replaced with a.
# when-branches in MTK are implemented via discrete events; for Phase 0, looking only at if-branches is enough to back the RFC.

include(joinpath(@__DIR__, "..", "rewrite_trivial.jl"))
using Test
using Symbolics
using IfElse

@variables x p dp

@testset "Q3 homotopy inside if-branch" begin
    # mimic the two-branch structure of Buildings PressureDrop (simplified):
    # if cond then homotopy(actual_a, simplified_a) else homotopy(actual_b, simplified_b)
    cond = p > 0
    branch_expr = IfElse.ifelse(cond,
        homotopy(x^2 - p, x - sqrt(abs(p))),
        homotopy(-(x^2) - p, x + sqrt(abs(p))))

    rewritten = rewrite_trivial(branch_expr)

    # 1. branch structure should be preserved (rewritten still contains ifelse)
    @test occursin("ifelse", string(rewritten)) || occursin("IfElse", string(rewritten))

    # 2. no "homotopy" substring should remain
    @test !occursin("homotopy", string(rewritten))

    # 3. after substituting cond with true / false, the result should equal the corresponding branch actual
    rewritten_true = substitute(rewritten, Dict(cond => true))
    rewritten_false = substitute(rewritten, Dict(cond => false))
    # ifelse(true, A, B) -> A; ifelse(false, A, B) -> B (Symbolics typically folds these)
    diff_true = Symbolics.simplify(Symbolics.unwrap(rewritten_true) - Symbolics.unwrap(x^2 - p))
    @test isequal(diff_true, 0)
    diff_false = Symbolics.simplify(Symbolics.unwrap(rewritten_false) - Symbolics.unwrap(-(x^2) - p))
    @test isequal(diff_false, 0)
end

println("Q3 OK")

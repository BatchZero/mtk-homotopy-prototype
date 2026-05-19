# Phase 0 Prototype Findings

Date: 2026-05-19
Environment:

- Julia 1.12.4
- Symbolics v6.58.0
- SymbolicUtils v3.32.0
- IfElse v0.1.1
- Test v1.11.0 (stdlib)

Reference points:

- Branch `feature/homotopy-phase0-prototype` HEAD `99e8ccb` (immediately before this document was committed)
- The Manifest is pinned in `prototypes/Manifest.toml`; all 4 experiments exit 0 under `julia --project=. experiments/0X_*.jl`
- Roadmap `design/00-overview.md` §8 open questions Q1-Q4 map one-to-one to the sections below

## TL;DR

- **Q1 — traversal API:** `SymbolicUtils.Postwalk(PassThrough(@rule homotopy(~a,~s) => ~a))` solves it in one line; **no new traversal API is needed**.
- **Q2 — nested λ semantics:** two- and three-level nested `homotopy` collapses bottom-up to the innermost actual in a single Postwalk pass; under L0 trivial the semantics is unambiguous and **no `Fixpoint` wrap is required**.
- **Q3 — behavior inside `if`-branches:** `homotopy` nodes inside both branches of `IfElse.ifelse` are rewritten per-branch while the outer `ifelse` structure is preserved; `substitute(cond => true/false)` folds correctly to the corresponding branch actual.
- **Q4 — vectorization path:** scalar `@register_symbolic homotopy` + Julia broadcast (`homotopy.(...)`) produces per-element symbolic nodes on 3-element arrays, and `rewrite_trivial.(...)` lowers them element-wise; **Path B `@register_array_symbolic` is not required**.
- **L0 trivial feasibility: ✓** — all 4 corner cases verified; an L0 implementation only needs to hook one `rewrite_trivial` call at a single dispatch point in MTK's init pipeline, with no hard blockers requiring Symbolics upstream cooperation.

## Q1 — Symbolics traversal API

**Question:** Can the existing `SymbolicUtils.Postwalk` recognize and rewrite a `homotopy(a, s)` node, or does Symbolics need a new upstream traversal API?

**Experiment:** `prototypes/experiments/01_basic_register.jl` (4 Pass)

**Conclusion:** Sufficient. After declaring the primitive with `@register_symbolic homotopy(actual, simplified)`, the node is kept in the symbolic tree under the name `homotopy(...)`; the off-the-shelf SymbolicUtils combo `Postwalk + PassThrough + @rule` matches and replaces it directly, with no need for a PR to Symbolics upstream.

**Key code snippet:**

```julia
@register_symbolic homotopy(actual, simplified)

function rewrite_trivial(expr)
    rule = @rule homotopy(~a, ~s) => ~a
    SymbolicUtils.Postwalk(SymbolicUtils.PassThrough(rule))(Symbolics.unwrap(expr))
end
```

**Implication for L0 implementation:** the MTK fork only needs to `include` an equivalent small module (register the operator + provide `rewrite_trivial`); no upstream patch is needed and the change surface is contained to a single file in ModelingToolkit.jl.

**Reserved / caveat for L1+:** when L1+ introduces a λ parameter (`homotopy(λ * actual + (1-λ) * simplified, ...)` or similar), the `@rule` template will need to be swapped for one that binds λ, but the traversal skeleton (`Postwalk(PassThrough(...))`) carries over.

## Q2 — nested homotopy λ semantics

**Question:** For a nested form like `homotopy(homotopy(a1, s1), s2)`, which `actual` layer should it collapse to under L0 trivial? Once L1+ introduces λ, are the outer / inner λs shared or independent?

**Experiment:** `prototypes/experiments/02_nesting.jl` (4 Pass, covering 2-level + 3-level nesting)

**Conclusion:** Unambiguous under L0 trivial — a single bottom-up Postwalk wipes out every `homotopy` node, the result equals the innermost actual, and the string carries **no leftover `homotopy` substring**. **No `Fixpoint` wrap is needed** — Postwalk is itself bottom-up in one pass, and after rewriting the parent node no longer contains `homotopy`, so no re-run is required.

**Key code snippet:**

```julia
inner = homotopy(x^2 - p, x - sqrt(p))
outer = homotopy(inner, x - 1)
@test isequal(rewrite_trivial(outer), x^2 - p)        # two layers collapse to the innermost actual

triple = homotopy(homotopy(homotopy(x, x + 1), x + 2), x + 3)
@test isequal(rewrite_trivial(triple), x)              # three layers go in one pass too
```

**Implication for L0 implementation:** the L0 fork's rewrite pass needs no special handling for nested cases; the same `Postwalk(PassThrough(rule))` call is reused as-is.

**Reserved / caveat for L1+:** the real open question at L1+ is not the traversal but the **semantics** — do outer / inner `homotopy` nodes share a single continuation variable λ, or do they each have their own? Modelica spec 3.7.4 does not spell this out, and the OMC implementation seems to treat it as "globally shared λ". Defer the decision to when Layer 3 (NonlinearSolve continuation) is actually wired up; at L0 we use collapsing semantics to unblock the RFC.

## Q3 — behavior inside `if` / `when` branches

**Question:** When the Modelica translator emits an if-then-else expression with `homotopy()` inside (e.g. the two-branch pressure-drop model in `Buildings.Fluid.FixedResistances.PressureDrop`), can the rewrite pass preserve the branch structure while only rewriting the homotopy nodes?

**Experiment:** `prototypes/experiments/03_branches.jl` (4 Pass)

**Conclusion:** Yes. After running `rewrite_trivial` on `IfElse.ifelse(cond, homotopy(a_T, s_T), homotopy(a_F, s_F))`: (1) the outer `ifelse` structure is preserved as-is; (2) the `homotopy` nodes inside both branches are replaced by their respective actuals; (3) `substitute(cond => true)` / `substitute(cond => false)` fold to `a_T` / `a_F` respectively. **`when`-branches are MTK discrete events, which fall under Layer 2 discrete event system scope, beyond Phase 0; the L0 trivial RFC does not commit to covering them.**

**Key code snippet:**

```julia
cond = p > 0
branch_expr = IfElse.ifelse(cond,
    homotopy(x^2 - p,   x - sqrt(abs(p))),
    homotopy(-(x^2) - p, x + sqrt(abs(p))))
rewritten = rewrite_trivial(branch_expr)
# rewritten ≡ ifelse(p > 0, x^2 - p, -(x^2) - p), no leftover homotopy
```

**Implication for L0 implementation:** the L0 trivial semantics corresponds to Modelica spec 3.7.4 "translator may directly replace by actual"; this **also holds** for homotopy inside branches; no extra handling at branch boundaries is needed — a single Postwalk treats each branch body as a subexpression and traverses through.

**Reserved / caveat for L1+:** once L1+ introduces λ, whether the two branches share a λ is a fresh round of semantic discussion; in parallel, we need to confirm that the constant-folding timing of `IfElse.ifelse` in the MTK init pipeline does not "pick a branch before homotopy rewriting", which would prevent the other branch from ever entering continuation.

## Q4 — vectorization path

**Question:** For array-form `homotopy(actuals::AbstractVector, simplifieds::AbstractVector)`, go via `@register_symbolic + Julia broadcast` or open a separate `@register_array_symbolic`?

**Experiment:** `prototypes/experiments/04_vectorization.jl` (11 Pass, Path A only)

**Conclusion:** Path A is sufficient. Scalar `@register_symbolic homotopy(actual, simplified)` combined with Julia-native broadcast syntax `homotopy.(actuals, simplifieds)` produces per-element `homotopy` nodes on a 3-element `Vector{Num}`; `rewrite_trivial.(vec_expr)` likewise rewrites element-wise, and every entry of the result array carries no leftover `homotopy` substring. **Path B `@register_array_symbolic` does not need to be taken at L0** — lower complexity + a smaller upstream API surface = a better RFC chance.

**Key code snippet:**

```julia
@variables x[1:3] p[1:3]
actuals     = [x[i]^2 - p[i] for i in 1:3]
simplifieds = [x[i]   - p[i] for i in 1:3]

vec_expr  = homotopy.(actuals, simplifieds)   # 3-element Vector{Num}, every element is a homotopy node
rewritten = rewrite_trivial.(vec_expr)         # element-wise lowering, every entry == actuals[i]
```

**Implication for L0 implementation:** the MTK fork does not need a second registration path for the vector case; users can either write `homotopy.(...)` directly in component libraries or write `homotopy(actual, simplified)` inside an `@variables` array context, and the rewrite pass handles both uniformly.

**Reserved / caveat for L1+:** if Layer 3's continuation solver wants "one shared λ across the whole array" (rather than independent continuation per entry), it may later force an explicit array-aware `homotopy` overload — at that point add `@register_array_symbolic`, but L0 makes no advance commitment.

## Cross-cutting observations

- **What Symbolics handles for free:** `@register_symbolic` lets `homotopy` accept both `Num` and `BasicSymbolic` inputs automatically; broadcast (`homotopy.(...)`) works without extra registration; `substitute(cond => true)` folds `ifelse(true, A, B)` to `A` as a side effect. These together narrow the L0 implementation surface beyond what was anticipated at design time.
- **Unexpected small gotchas:**
  - `IfElse` is a standalone tiny package, **not a transitive dep of Symbolics**, so it must be explicitly listed in `Project.toml` to write `IfElse.ifelse(...)` inside a branch. The first run of the Q3 experiment failed at startup on this ImportError.
  - `Pkg.status` constantly warning "manifest is older than project" is not an error — it is a natural consequence of the compat between SymbolicUtils v3 / Symbolics v6, and can be ignored.
  - A primitive registered via `@register_symbolic` has no numerical method, so **calling `homotopy(1.0, 2.0)` at runtime throws MethodError**; this does not matter at the L0 symbolic stage (the pipeline rewrites away every homotopy node well before numericalization), but remember to add a method when implementing the L1+ λ numerics.
- **What turned out to be a non-issue:** during design we worried that "we might need `Fixpoint(Postwalk(...))` to wipe nested cases cleanly" — Q2 disproves this directly, a single bottom-up Postwalk is enough.

## Inputs for the upcoming Phase 1a

### Minimum L0 implementation change surface

Per `design/00-overview.md` §2 Layer 2, the MTK fork's dispatch hook is `src/initialization.jl::get_initialization_problem_type` (a 49-line function that picks a problem type based on `neqs` vs `nunknown`). For L0 trivial, only two things are needed here:

1. **Add a check:** scan the equations of the incoming system for any `homotopy(...)` symbolic node; if there are none, follow the existing logic unchanged.
2. **If there are:** before dispatching to a concrete problem constructor, run `rewrite_trivial` over the equation set once (this workspace's `prototypes/rewrite_trivial.jl` can be copied over as a starting point), replacing every `homotopy(a, s)` with `a`; then continue down the existing `LinearInitializationProblem / NonlinearProblem / ...` branches as usual.

The L0 trivial stage **does not introduce** a `HomotopyInit` algorithm type, **does not touch** NonlinearSolve, **does not touch** SciMLBase — the change is confined to ModelingToolkit.jl, one fork, one file, one if-branch + one Postwalk, fully consistent with the spec §1 "minimum change surface" constraint.

### Known traps (from Tasks 3-6 debugging)

- **Do not reach for `@register_array_symbolic` first:** scalar `@register_symbolic` + `homotopy.(...)` broadcast is already enough per Q4; introducing the array variant prematurely would enlarge the upstream API surface and significantly lower the PR's chance of acceptance.
- **Do not reach for `Fixpoint` first:** Q2 confirms `Postwalk(PassThrough(rule))` in a single bottom-up pass clears arbitrarily deep nesting; a Fixpoint wrap is redundant.
- **`IfElse` must be added as an explicit dep:** even though MTK already depends on Symbolics, writing `IfElse.ifelse(...)` directly inside a branch expression still requires listing `IfElse` separately under `[deps]` in MTK's `Project.toml` (Symbolics does not re-export it). The prototype `Project.toml` in Q3 handles this the same way.
- **`@register_symbolic` primitives have no numerical method:** safe at L0 (rewrite happens before evaluation), but at L1+ when adding λ, forgetting to add a `homotopy(actual::Real, simplified::Real, λ::Real) = ...` numerical definition will suddenly throw MethodError inside the ODE integrator.

### Material that can be copied directly into the RFC #1385 comment

- **One-sentence feasibility conclusion + link:** "We prototyped a Symbolics-only proof-of-concept (`prototypes/` in our fork) that registers `homotopy(actual, simplified)` and rewrites all such nodes to `actual` via a single `SymbolicUtils.Postwalk(PassThrough(@rule …))` pass; 4 corner cases (basic, nested, if-branch, vectorized) all pass under `julia --project=. experiments/0X_*.jl`. Findings: `notes/prototype-findings.md`."
- **Core rewrite snippet:** see Q1 "Key code snippet" in this document — 2 non-empty Julia lines, paste-ready in the #1385 comment.
- **Nesting semantics note:** Q2 "Conclusion" + "Key code snippet" in this document — directly usable in the RFC to answer "how does L0 handle nesting".
- **Branch handling note:** Q3 "Conclusion" + "Key code snippet" in this document — usable to show that the industrial if-branch pattern of `Buildings.Fluid.FixedResistances.PressureDrop` is naturally supported under L0 trivial.
- **Non-goals clarification:** the L0 trivial RFC explicitly does **not** commit to `when`-branches, does not commit to an array-aware `homotopy` overload, does not commit to numerical λ continuation — these three appear in the "Reserved / caveat for L1+" subsections of the respective Qs above.

The experiment scripts themselves (`prototypes/experiments/0X_*.jl`) are longer executable material; the RFC comment can link to them rather than inlining.

# prototypes/

Phase 0 Symbolics prototype experiments. Fully independent from any fork and from FlowForge.

## Run all experiments

```bash
cd prototypes
julia --project=. experiments/01_basic_register.jl
julia --project=. experiments/02_nesting.jl
julia --project=. experiments/03_branches.jl
julia --project=. experiments/04_vectorization.jl
```

Each script exits 0 on success.

## Rebuild dependencies

```bash
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

## Layout

- `rewrite_trivial.jl` — shared utility: registers the `homotopy(a, s)` operator and provides `rewrite_trivial(expr)` to lower it to `a`
- `experiments/0X_*.jl` — one script per open question listed in `design/00-overview.md` §8
- Experiment conclusions are written up in `../notes/prototype-findings.md`

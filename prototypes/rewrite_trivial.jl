# rewrite_trivial.jl — Phase 0 prototype shared module
#
# Registers the Modelica `homotopy(actual, simplified)` operator as a Symbolics
# primitive, and provides `rewrite_trivial(expr)` to replace every `homotopy(a, s)`
# node in the tree with `a` (i.e. spec 3.7.4 Trivial form: the translator lowers
# it directly to actual).

using Symbolics
using SymbolicUtils

# Register the operator. We only declare the symbolic primitive here; no numerical
# method is defined (runtime calls will error). What the init pipeline cares about
# is that during the symbolic stage the node is preserved as `homotopy(a, s)`,
# and downstream rewriting decides how to lower it (L0 trivial stage = replace with actual).
@register_symbolic homotopy(actual, simplified)

"""
    rewrite_trivial(expr)

Replace every `homotopy(actual, simplified)` node in the expression tree with `actual`.
Uses `SymbolicUtils.Postwalk` to eliminate them bottom-up in a single pass (nested
cases are handled in one go).
"""
function rewrite_trivial(expr)
    rule = @rule homotopy(~a, ~s) => ~a
    SymbolicUtils.Postwalk(SymbolicUtils.PassThrough(rule))(Symbolics.unwrap(expr))
end

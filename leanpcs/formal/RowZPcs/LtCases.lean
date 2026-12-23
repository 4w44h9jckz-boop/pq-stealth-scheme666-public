module
@[expose] public section

/-- `lt_cases h` with `h : x < n` (`n` a numeral) splits the goal into `n` goals, one for each value of
`x`, in increasing order. Each split replaces `h` (hiding it when the goal depends on it), so the
goal where `x` was substituted has no `h` and is not split again. -/
syntax "lt_cases " ident : tactic
macro_rules
  | `(tactic| lt_cases $h) => do
    let p ← `(rcasesPat| $h:ident)
    let r ← `(rcasesPat| $(Lean.mkIdent `rfl):ident)
    `(tactic| repeat' (first
        | exact absurd $h (Nat.not_lt_zero _)
        | (replace $h := Nat.lt_succ_iff_lt_or_eq.mp $h
           rcases $h:ident with $p | $r)))

end

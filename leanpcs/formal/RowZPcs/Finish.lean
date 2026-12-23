import RowZPcs.Circuit

/-!
# `finish`, up to the used rows

A transcription of `quotient::circuit::Builder::finish` (leanPCS) as `leanpcs/deployable`'s `build`
calls it, for the rows the gates use: after the rows of `build`, the packing rows of the eight
public words, then the anchors in the first `11` rows. The rows after them (idle, then the random
rows) and the wiring σ are not transcribed.

- **The public words** (`public_words(&acct, &constant(&[0; 32]))`): bit `j` of word `w < 4` is the
  wire of bit `j % 8` of `acct_commit`'s byte `8 w + 7 - j / 8`; words `4` to `7` are zero.
- **The packing** of a word, Horner's rule: `acc` starts at bit `63`, then for `j = 62, …, 0` a row
  `(3, bit j, acc)`, which computes `bit j + 2 · acc`.
- **The anchors**: row `k < 11` is `(0, 0, s_k)`, `s_k` the packed word `k` for `k < 8`, then the
  constants `0`, `1`, `3`.
-/

namespace RowZPcs

open Kc3Circuit Kc3Circuit.Builder

/-- Bit `j` of public word `w`. -/
def publicBit (acct : Array Src) (w j : Nat) : Src :=
  if w < 4 then acct.getD (8 * (8 * w + 7 - j / 8) + j % 8) .zero else .zero

/-- One packing step: the row `(3, bit, acc)`. -/
def packStep (bits : Nat → Src) (acc : Src) (i : Nat) : BuildM Src := row .three (bits (62 - i)) acc

/-- The packing rows of one word: `63` rows of Horner's rule from bit `63`. -/
def packWord (bits : Nat → Src) : BuildM Src := (List.range 63).foldlM (packStep bits) (bits 63)

/-- The packing rows of the eight words, in order; their results, the packed words. -/
def packWords (acct : Array Src) : BuildM (List Src) :=
  (List.range 8).mapM fun w => packWord (publicBit acct w)

/-- Anchor `k`: `(0, 0, s_k)`. -/
def anchor (words : List Src) (k : Nat) : Row :=
  ⟨.zero, .zero, (words ++ [Src.zero, Src.one, Src.three]).getD k .zero⟩

/-- The used rows of `finish` from a builder holding the rows of `build`, `acct` its acct wires:
the anchors, then the builder's rows from `11` on, then the packing rows. -/
def finishUsed (acct : Array Src) (b : Builder) : Array Row :=
  let r := runBuild (packWords acct) b
  ((List.range r.2.rows.size).map fun k => if k < publicRows then anchor r.1 k else r.2.rows.getD k .idle).toArray

/-- **Row Z's circuit, its used rows**: `build`, then `finish`'s packing rows and anchors. -/
def usedRows : Array Row :=
  let r := runBuild build Builder.new
  finishUsed r.1.2 r.2

end RowZPcs

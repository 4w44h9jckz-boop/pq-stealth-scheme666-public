import RowZPcs.Field

/-!
# The packing rows compute the words

`pack_fold`: the packing rows of a word, from any builder, push one row a step, and whatever
rows `R` hold them, outputs satisfying them give the packed word the value Horner's rule gives its
bits. `pack_words`: the eight words likewise.
-/

namespace RowZPcs

open Kc3Circuit Kc3Circuit.Builder Char2Domain

variable {K : Type} [Char2Domain K]

theorem push_rowsExt (b : Builder) (row : Row) : RowsExt b { b with rows := b.rows.push row } :=
  ⟨by simp, fun r hr => by simp only [getD_push, hr, ite_true]⟩

/-- **One word's packing rows.** -/
theorem pack_fold (bits : Nat → Src) (V : Nat → K) (fr : K) :
    ∀ (l : List Nat) (acc : Src) (b : Builder),
      RowsExt b (runB (l.foldlM (packStep bits) acc) b).2 ∧
      (runB (l.foldlM (packStep bits) acc) b).2.rows.size = b.rows.size + l.length ∧
      (runB (l.foldlM (packStep bits) acc) b).2.inputs = b.inputs ∧
      ∀ R : Array Row,
        (∀ r, b.rows.size ≤ r → r < b.rows.size + l.length →
          R.getD r .idle = (runB (l.foldlM (packStep bits) acc) b).2.rows.getD r .idle) →
        SatRange V fr R b.rows.size (b.rows.size + l.length) →
        readK V fr (runB (l.foldlM (packStep bits) acc) b).1 =
          l.foldl (fun a i => readK V fr (bits (62 - i)) + two * a) (readK V fr acc)
  | [], acc, b => ⟨RowsExt.refl b, by simp [runB_pure], by simp [runB_pure], fun _ _ _ => by simp [runB_pure]⟩
  | i :: l, acc, b => by
    rw [List.foldlM_cons, runB_bind]
    have h1 : runB (packStep bits acc i) b =
        (.row b.rows.size, { b with rows := b.rows.push ⟨.three, bits (62 - i), acc⟩ }) := runB_row _ _ _ _
    rw [h1]
    obtain ⟨e, sz, inp, h⟩ := pack_fold bits V fr l (.row b.rows.size)
      { b with rows := b.rows.push ⟨.three, bits (62 - i), acc⟩ }
    simp only [Array.size_push] at e sz inp h
    refine ⟨(push_rowsExt b _).trans e, by rw [sz]; simp; omega, inp, fun R hR hS => ?_⟩
    rw [h R (fun r h1 h2 => hR r (by omega) (by simp; omega))
      (fun r h1 h2 => hS r (by omega) (by simp; omega)), List.foldl_cons]
    congr 1
    -- the new row, `(3, bit, acc)` at `b.rows.size`
    have hrow : R.getD b.rows.size .idle = ⟨.three, bits (62 - i), acc⟩ := by
      rw [hR _ (Nat.le_refl _) (by simp), e.rows_eq _ (by simp)]
      simp
    have := hS b.rows.size (Nat.le_refl _) (by simp)
    rw [hrow] at this
    simp only [readK] at this ⊢
    rw [this, gateK_three]

/-- The packed word: `packWord`'s result reads Horner's rule on its bits. -/
theorem pack_word (bits : Nat → Src) (V : Nat → K) (fr : K) (b : Builder) :
    RowsExt b (runB (packWord bits) b).2 ∧
    (runB (packWord bits) b).2.rows.size = b.rows.size + 63 ∧
    (runB (packWord bits) b).2.inputs = b.inputs ∧
    ∀ R : Array Row,
      (∀ r, b.rows.size ≤ r → r < b.rows.size + 63 → R.getD r .idle = (runB (packWord bits) b).2.rows.getD r .idle) →
      SatRange V fr R b.rows.size (b.rows.size + 63) →
      readK V fr (runB (packWord bits) b).1 = hornerK fun j => readK V fr (bits j) := by
  have := pack_fold bits V fr (List.range 63) (bits 63) b
  rw [List.length_range] at this
  rw [show packWord bits = (List.range 63).foldlM (packStep bits) (bits 63) from rfl,
    show (hornerK fun j => readK V fr (bits j)) =
      (List.range 63).foldl (fun a i => readK V fr (bits (62 - i)) + two * a) (readK V fr (bits 63)) from rfl]
  exact this

/-- **The eight words' packing rows**, word after word. -/
theorem pack_words (acct : Array Src) (V : Nat → K) (fr : K) :
    ∀ (ws : List Nat) (b : Builder),
      RowsExt b (runB (ws.mapM fun w => packWord (publicBit acct w)) b).2 ∧
      (runB (ws.mapM fun w => packWord (publicBit acct w)) b).2.rows.size = b.rows.size + 63 * ws.length ∧
      (runB (ws.mapM fun w => packWord (publicBit acct w)) b).2.inputs = b.inputs ∧
      (runB (ws.mapM fun w => packWord (publicBit acct w)) b).1.length = ws.length ∧
      ∀ R : Array Row,
        (∀ r, b.rows.size ≤ r → r < b.rows.size + 63 * ws.length →
          R.getD r .idle = (runB (ws.mapM fun w => packWord (publicBit acct w)) b).2.rows.getD r .idle) →
        SatRange V fr R b.rows.size (b.rows.size + 63 * ws.length) →
        ∀ i < ws.length, readK V fr ((runB (ws.mapM fun w => packWord (publicBit acct w)) b).1.getD i .zero) =
          hornerK fun j => readK V fr (publicBit acct (ws.getD i 0) j)
  | [], b => ⟨RowsExt.refl b, by simp [runB_pure], by simp [runB_pure], by simp [runB_pure],
      fun _ _ _ i hi => absurd hi (Nat.not_lt_zero _)⟩
  | w :: ws, b => by
    rw [List.mapM_cons, runB_bind, runB_bind, runB_pure]
    obtain ⟨e1, sz1, in1, h1⟩ := pack_word (publicBit acct w) V fr b
    obtain ⟨e2, sz2, in2, len2, h2⟩ := pack_words acct V fr ws (runB (packWord (publicBit acct w)) b).2
    rw [sz1] at sz2 h2
    refine ⟨e1.trans e2, by rw [sz2]; simp [Nat.mul_succ]; omega, by rw [in2, in1], by simp [len2],
      fun R hR hS i hi => ?_⟩
    simp only [List.length_cons] at hi hR hS
    cases i with
    | zero =>
      simp only [List.getD_cons_zero]
      refine h1 R (fun r ha hb => ?_) (fun r ha hb => hS r ha (by rw [Nat.mul_succ]; omega))
      rw [hR r ha (by rw [Nat.mul_succ]; omega), e2.rows_eq r (by rw [sz1]; exact hb)]
    | succ i =>
      simp only [List.getD_cons_succ]
      exact h2 R (fun r ha hb => hR r (by omega) (by rw [Nat.mul_succ]; omega))
        (fun r ha hb => hS r (by omega) (by rw [Nat.mul_succ]; omega)) i (by omega)

end RowZPcs

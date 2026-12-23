import RowZPcs.Gadget

/-!
# Row Z's rows compute `C` and `acct_commit`

`spec_build`: the rows of `build` (Row Z's circuit before `finish`) are well formed, their inputs
are rows `11 … 522` (`msk`'s bits, then `ss`'s), and every valuation that satisfies them and whose
input bits are a 32-byte `msk` and `ss` has the wires of `C` reading `commitment msk` and the wires
of `acct_commit` reading `acctCommit msk ss`, bit by bit. `knowledge`: every satisfying valuation
has such an `msk` and `ss`, read off its input rows.
-/

set_option maxRecDepth 10000
set_option linter.deprecated false

namespace RowZPcs

open Kc3Circuit Kc3Circuit.Builder
open PcsCircuit (bitOf H pair_bits bytesOfBits bytesOfBits_length bitOf_bytesOfBits)

/-! ## The relation -/

/-- `C = keccak256(label("pqsap/spend/zk-c/v1") ‖ msk)`, over leanerVM's Keccak-256. -/
def commitment (msk : List UInt8) : List UInt8 := H (dsC ++ msk)

/-- `acct_commit = keccak256(label("pqsap/spend/zk-acct/v1") ‖ C ‖ ss)`. -/
def acctCommit (msk ss : List UInt8) : List UInt8 := H (dsAcct ++ commitment msk ++ ss)

theorem dsC_length : dsC.length = 32 := by decide +kernel
theorem dsAcct_length : dsAcct.length = 32 := by decide +kernel

/-! ## Helpers -/

-- Facts about the sources a gadget returns must not be unfolded (as in leanPCS's `Membership.lean`).
attribute [local irreducible] IsRow Below Valid

theorem array_append_getD {α : Type} (a b : Array α) (d : α) (p : Nat) :
    (a ++ b).getD p d = if p < a.size then a.getD p d else b.getD (p - a.size) d := by
  simp only [Array.getD_eq_getD_getElem?, Array.getElem?_append]
  split <;> rfl

theorem wf_new : WF Builder.new :=
  ⟨by simp [Builder.new], by simp [Builder.new], fun r h => by simp [Builder.new] at h,
    fun r h => by simp [Builder.new] at h, fun r h1 h2 => by simp [Builder.new] at h2; omega⟩

theorem new_size : Builder.new.rows.size = publicRows := by simp [Builder.new]

theorem constant_size (bytes : List UInt8) : (constant bytes).size = 8 * bytes.length := by
  simp [constant]

theorem constant_read (bytes : List UInt8) (v : Nat → Bool) (q : Nat) (hq : q < 8 * bytes.length) :
    read v ((constant bytes).getD q .zero) = bitOf bytes q := by
  simp only [constant]
  rw [map_range_getD _ _ _ _ hq]
  simp only [bitOf]
  split <;> simp_all

theorem constant_valid (bytes : List UInt8) (b : Builder) (q : Nat) : Valid b ((constant bytes).getD q .zero) := by
  by_cases hq : q < 8 * bytes.length
  · simp only [constant]
    rw [map_range_getD _ _ _ _ hq]
    split
    · exact valid_one b
    · exact valid_zero b
  · have : (constant bytes).getD q .zero = .zero := by
      simp only [Array.getD_eq_getD_getElem?]
      rw [Array.getElem?_eq_none (by rw [constant_size]; omega)]
      rfl
    rw [this]
    exact valid_zero b

/-! ## The rows -/

-- From here on a run is opaque: unifying with a run must not evaluate it.
attribute [local irreducible] runB

theorem freeBits_run (b : Builder) :
    runB (freeBits 256) b = ((runB ((List.range 256).mapM fun _ => input) b).1.toArray,
      (runB ((List.range 256).mapM fun _ => input) b).2) := by
  unfold freeBits; rewrite [runB_bind, runB_pure]; rfl

/-- **Row Z's rows** (`build` before `finish`). -/
theorem spec_build :
    ∃ c acct bf, runB build Builder.new = ((c, acct), bf) ∧ WF bf ∧
    bf.inputs = ((List.range 512).map (publicRows + ·)).toArray ∧
    (∀ k < 256, Valid bf (c.getD k .zero) ∧ Valid bf (acct.getD k .zero)) ∧
    ∀ msk ss : List UInt8, msk.length = 32 → ss.length = 32 → ∀ v, Sat v bf →
      (∀ k < 256, v (publicRows + k) = bitOf msk k) →
      (∀ k < 256, v (publicRows + 256 + k) = bitOf ss k) →
      ∀ k < 256, read v (c.getD k .zero) = bitOf (commitment msk) k ∧
        read v (acct.getD k .zero) = bitOf (acctCommit msk ss) k := by
  -- `msk`: the input rows `11 … 266`
  obtain ⟨h1ext, h1size, h1wf, h1inp, h1res, h1sat⟩ := spec_freeBits_list (List.range 256) Builder.new wf_new
  have hfb1 := freeBits_run Builder.new
  obtain ⟨⟨l1, b1⟩, hr1⟩ : ∃ r, runB ((List.range 256).mapM fun _ => input) Builder.new = r := ⟨_, rfl⟩
  rw [hr1] at h1ext h1size h1wf h1inp h1res h1sat hfb1
  simp only at h1ext h1size h1wf h1inp h1res h1sat hfb1
  simp only [List.length_range, new_size] at h1size h1inp h1res
  subst h1res
  -- `ss`: the input rows `267 … 522`
  obtain ⟨h2ext, h2size, h2wf, h2inp, h2res, h2sat⟩ := spec_freeBits_list (List.range 256) b1 h1wf
  have hfb2 := freeBits_run b1
  obtain ⟨⟨l2, b2⟩, hr2⟩ : ∃ r, runB ((List.range 256).mapM fun _ => input) b1 = r := ⟨_, rfl⟩
  rw [hr2] at h2ext h2size h2wf h2inp h2res h2sat hfb2
  simp only at h2ext h2size h2wf h2inp h2res h2sat hfb2
  simp only [List.length_range, h1size] at h2size h2inp h2res
  subst h2res
  obtain ⟨msk, hmdef⟩ : ∃ x, ((List.range 256).map fun k => Src.row (publicRows + k)).toArray = x := ⟨_, rfl⟩
  obtain ⟨ss, hsdef⟩ : ∃ x, ((List.range 256).map fun k => Src.row (publicRows + 256 + k)).toArray = x := ⟨_, rfl⟩
  have hms : msk.size = 256 := by rw [← hmdef]; simp
  have hss : ss.size = 256 := by rw [← hsdef]; simp
  have hmv : ∀ k < 256, msk.getD k .zero = .row (publicRows + k) := fun k hk => by
    rw [← hmdef]; exact map_range_getD _ _ _ _ hk
  have hsv : ∀ k < 256, ss.getD k .zero = .row (publicRows + 256 + k) := fun k hk => by
    rw [← hsdef]; exact map_range_getD _ _ _ _ hk
  rw [hmdef] at hfb1
  rw [hsdef] at hfb2
  -- `C`
  have hmsgC : ∀ p < 512, Valid b2 ((constant dsC ++ msk).getD p .zero) := by
    intro p hp
    rw [array_append_getD, constant_size, dsC_length]
    split
    · exact constant_valid _ _ _
    · rw [hmv _ (by omega)]
      exact valid_row (by unfold publicRows; omega) (by rw [h2size]; omega)
  obtain ⟨hg3, hc⟩ := spec_keccak256Block (msg := constant dsC ++ msk) false h2wf hmsgC
    (fun h => absurd h (by decide))
  have hcsize := keccak256Block_size (constant dsC ++ msk) b2
  obtain ⟨⟨c, b3⟩, hr3⟩ : ∃ r, runB (keccak256Block (constant dsC ++ msk)) b2 = r := ⟨_, rfl⟩
  rw [hr3] at hg3 hc hcsize
  simp only at hg3 hc hcsize
  -- `acct_commit`
  have hmsgA : ∀ p < 768, Valid b3 ((constant dsAcct ++ c ++ ss).getD p .zero) := by
    intro p hp
    rw [array_append_getD, array_append_getD, Array.size_append, constant_size, dsAcct_length, hcsize]
    split
    · split
      · exact constant_valid _ _ _
      · exact (hc _ (by omega)).2.1
    · rw [hsv _ (by omega)]
      exact valid_row (by unfold publicRows; omega)
        (by have := hg3.ext.size_le; rw [h2size] at this; omega)
  obtain ⟨hg4, hacct⟩ := spec_keccak256_96 (msg := constant dsAcct ++ c ++ ss) false hg3.wf hmsgA
    (fun h => absurd h (by decide))
  obtain ⟨⟨acct, b4⟩, hr4⟩ : ∃ r, runB (keccak256_96 (constant dsAcct ++ c ++ ss)) b3 = r := ⟨_, rfl⟩
  rw [hr4] at hg4 hacct
  simp only at hg4 hacct
  have heq : runB build Builder.new = ((c, acct), b4) := by
    unfold build hashes
    rewrite [runB_bind_of hfb1, runB_bind_of hfb2, runB_bind_of hr3, runB_bind_of hr4, runB_pure]
    rfl
  have hin4 : b4.inputs = ((List.range 512).map (publicRows + ·)).toArray := by
    rw [hg4.ext.inputs_eq, hg3.ext.inputs_eq, h2inp, h1inp]
    simp [Builder.new]
    apply List.ext_getElem (by simp)
    intro i h1 h2
    simp only [List.getElem_append, List.getElem_map, List.getElem_range, List.length_map, List.length_range]
    split <;> omega
  refine ⟨c, acct, b4, heq, hg4.wf, hin4,
    fun k hk => ⟨(hc k hk).2.1.of_ext hg4.ext, (hacct k hk).2.1⟩, fun M S hM hS v hv hvm hvs k hk => ?_⟩
  -- the semantics
  have hv3 : Sat v b3 := hv.of_rowsExt hg4.ext.toRowsExt
  have hcbits : ∀ k < 256, read v (c.getD k .zero) = bitOf (commitment M) k := by
    intro k hk
    rw [(hc k hk).2.2 v hv3]
    refine pair_bits dsC M dsC_length hM _ (fun p hp => ?_) k hk
    rw [array_append_getD, constant_size, dsC_length]
    split
    · exact constant_read _ _ _ (by rw [dsC_length]; omega)
    · rw [hmv _ (by omega), read_row, show publicRows + (p - 8 * 32) = publicRows + (p - 256) by rfl]
      exact hvm _ (by omega)
  refine ⟨hcbits k hk, ?_⟩
  rw [(hacct k hk).2.2 v hv]
  refine triple_bits dsAcct (commitment M) S dsAcct_length (PcsCircuit.H_length _) hS _ (fun p hp => ?_) k hk
  rw [array_append_getD, array_append_getD, Array.size_append, constant_size, dsAcct_length, hcsize]
  by_cases h1 : p < 256
  · rw [if_pos (show p < 8 * 32 + 256 by omega), if_pos (show p < 8 * 32 by omega), if_pos h1]
    exact constant_read _ _ _ (by rw [dsAcct_length]; omega)
  · by_cases h2 : p < 512
    · rw [if_pos (show p < 8 * 32 + 256 by omega), if_neg (show ¬ p < 8 * 32 by omega), if_neg h1, if_pos h2]
      exact hcbits _ (by omega)
    · rw [if_neg (show ¬ p < 8 * 32 + 256 by omega), if_neg h1, if_neg h2, hsv _ (by omega), read_row]
      rw [show publicRows + 256 + (p - (8 * 32 + 256)) = publicRows + 256 + (p - 512) by rfl]
      exact hvs _ (by omega)

/-- **Knowledge**: a valuation that satisfies Row Z's rows holds an `msk` and an `ss`, its input bits,
whose `acct_commit` the acct wires read. -/
theorem knowledge :
    ∃ c acct bf, runB build Builder.new = ((c, acct), bf) ∧
    bf.inputs = ((List.range 512).map (publicRows + ·)).toArray ∧
    ∀ v, Sat v bf → ∃ msk ss : List UInt8, msk.length = 32 ∧ ss.length = 32 ∧
      (∀ k < 256, v (publicRows + k) = bitOf msk k ∧ v (publicRows + 256 + k) = bitOf ss k) ∧
      ∀ k < 256, read v (acct.getD k .zero) = bitOf (acctCommit msk ss) k := by
  obtain ⟨c, acct, bf, heq, -, hin, -, h⟩ := spec_build
  refine ⟨c, acct, bf, heq, hin, fun v hv => ?_⟩
  have hm := fun k hk => (bitOf_bytesOfBits (fun k => v (publicRows + k)) k hk).symm
  have hs := fun k hk => (bitOf_bytesOfBits (fun k => v (publicRows + 256 + k)) k hk).symm
  exact ⟨_, _, bytesOfBits_length _, bytesOfBits_length _, fun k hk => ⟨hm k hk, hs k hk⟩,
    fun k hk => (h _ _ (bytesOfBits_length _) (bytesOfBits_length _) v hv hm hs k hk).2⟩

end RowZPcs

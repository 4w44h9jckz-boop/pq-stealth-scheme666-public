import RowZPcs.Pack
import RowZPcs.Build

/-!
# Row Z's used rows, over the field

`field_knowledge`: outputs `V` over any `Char2Domain` (GF(2^64) is one) that satisfy the used rows of
Row Z's circuit (`usedRows`: the rows of `build`, the packing rows, the anchors) hold an `msk` and an
`ss`, the bits of their input rows, and the eight anchors hold the public words of `acct_commit`:
anchor `k < 4` the field element of bytes `8k … 8k+7` read big-endian (`Statement::words`), anchors
`4` to `7` zero.

The steps: the input rows read themselves, so they are bits; every other row of `build` reads bits
or earlier rows, so by induction every output is a bit (`outputs_bits`), and the bits satisfy the
rows of `build` (`sat_of_fieldSat`), so `spec_build` applies. The packing rows give each anchor
Horner's rule on its word's bits (`pack_words`), which `beWord_testBit` reads as the word.

`field_knowledge_pinned`: when the verifier pins the anchors to the public words of an `acct`, and
the field maps 64-bit words one to one (GF(2^64) does: `1, x, …, x^63` is a basis), `acct` is
`acctCommit msk ss`.
-/

set_option linter.deprecated false

namespace RowZPcs

open Kc3Circuit Kc3Circuit.Builder Char2Domain
open PcsCircuit (bitOf H H_length bytesOfBits bytesOfBits_length bitOf_bytesOfBits foldl_bytes_testBit)

variable {K : Type} [Char2Domain K]

/-! ## The public words -/

/-- Public word `k` of `bytes`: bytes `8k … 8k+7`, big-endian (`Statement::words`). -/
def beWord (bytes : List UInt8) (k : Nat) : Nat :=
  (List.range 8).foldl (fun acc i => acc * 256 + (bytes.getD (8 * k + i) 0).toNat) 0

/-- Bit `j` of public word `k` is bit `j % 8` of byte `8k + 7 - j / 8`, the bit the packing reads. -/
theorem beWord_testBit (bytes : List UInt8) (k j : Nat) (hj : j < 64) :
    (beWord bytes k).testBit j = bitOf bytes (8 * (8 * k + 7 - j / 8) + j % 8) := by
  unfold beWord
  rw [foldl_bytes_testBit (fun i => (bytes.getD (8 * k + i) 0).toNat) (fun i => UInt8.toNat_lt _) 8 j
    (by omega)]
  simp only [bitOf]
  rw [show (8 * (8 * k + 7 - j / 8) + j % 8) / 8 = 8 * k + (8 - 1 - j / 8) by omega,
    show (8 * (8 * k + 7 - j / 8) + j % 8) % 8 = j % 8 by omega]

theorem foldl_bytes_lt (g : Nat → Nat) (hg : ∀ k, g k < 256) :
    ∀ n, (List.range n).foldl (fun acc k => acc * 256 + g k) 0 < 256 ^ n
  | 0 => by simp
  | n + 1 => by
    have ih := foldl_bytes_lt g hg n
    have hn := hg n
    rw [List.range_succ, List.foldl_append, List.foldl_cons, List.foldl_nil, Nat.pow_succ]
    generalize (List.range n).foldl (fun acc k => acc * 256 + g k) 0 = F at ih ⊢
    generalize 256 ^ n = P at ih ⊢
    omega

theorem beWord_lt (bytes : List UInt8) (k : Nat) : beWord bytes k < 2 ^ 64 :=
  foldl_bytes_lt _ (fun _ => UInt8.toNat_lt _) 8

/-- Two 32-byte strings with the same four public words are equal. -/
theorem eq_of_beWord (A B : List UInt8) (hA : A.length = 32) (hB : B.length = 32)
    (h : ∀ k < 4, beWord A k = beWord B k) : A = B := by
  have hbit : ∀ q < 256, bitOf A q = bitOf B q := by
    intro q hq
    have hj : 8 * (7 - q / 8 % 8) + q % 8 < 64 := by omega
    have := congrArg (fun n => n.testBit (8 * (7 - q / 8 % 8) + q % 8)) (h (q / 64) (by omega))
    rw [beWord_testBit _ _ _ hj, beWord_testBit _ _ _ hj,
      show 8 * (8 * (q / 64) + 7 - (8 * (7 - q / 8 % 8) + q % 8) / 8) + (8 * (7 - q / 8 % 8) + q % 8) % 8 = q
        by omega] at this
    exact this
  apply List.ext_getElem (by rw [hA, hB])
  intro p h1 h2
  apply UInt8.toNat_inj.mp
  apply Nat.eq_of_testBit_eq
  intro t
  by_cases ht : t < 8
  · have := hbit (8 * p + t) (by omega)
    simp only [bitOf, List.getD_eq_getElem?_getD] at this
    rw [show (8 * p + t) / 8 = p by omega, show (8 * p + t) % 8 = t by omega,
      List.getElem?_eq_getElem h1, List.getElem?_eq_getElem h2] at this
    exact this
  · have hle : 2 ^ 8 ≤ 2 ^ t := Nat.pow_le_pow_right (by decide) (by omega)
    rw [Nat.testBit_lt_two_pow (Nat.lt_of_lt_of_le (UInt8.toNat_lt _) hle),
      Nat.testBit_lt_two_pow (Nat.lt_of_lt_of_le (UInt8.toNat_lt _) hle)]

/-! ## From the field to bits -/

open Classical in
/-- The bit an output that is `0` or `1` stands for. -/
noncomputable def toBit (a : K) : Bool := decide (a = 1)

open Classical in
theorem toBit_bitK (b : Bool) : toBit (bitK b : K) = b := by
  unfold toBit
  cases b
  · exact decide_eq_false (zero_ne_one (K := K))
  · exact decide_eq_true (rfl : (bitK true : K) = 1)

theorem eq_bitK_toBit {a : K} {b : Bool} (h : a = bitK b) : a = bitK (toBit a) := by
  rw [h, toBit_bitK]

/-- A source row `r` may read holds the bit it reads, the outputs before `r` being bits. -/
theorem readK_of_below {V : Nat → K} {fr : K} {r : Nat} {s : Src} (hs : Below r s)
    (ih : ∀ r', publicRows ≤ r' → r' < r → V r' = bitK (toBit (V r'))) :
    readK V fr s = bitK (read (fun r => toBit (V r)) s) := by
  cases s with
  | zero => rfl
  | one => rfl
  | three => exact (hs : False).elim
  | row r' => exact ih r' hs.1 hs.2
  | free => exact (hs : False).elim

/-- **The outputs are bits**: outputs that satisfy rows `R` holding the rows of a well-formed `bf`
are `0` or `1` on `bf`'s rows from `11` on. -/
theorem outputs_bits (bf : Builder) (hwf : WF bf) (R : Array Row) (hsize : bf.rows.size ≤ R.size)
    (hR : ∀ r, publicRows ≤ r → r < bf.rows.size → R.getD r .idle = bf.rows.getD r .idle)
    (V : Nat → K) (fr : K) (hV : FieldSat V fr R) :
    ∀ r, publicRows ≤ r → r < bf.rows.size → V r = bitK (toBit (V r)) := by
  intro r
  refine Nat.strongRecOn (motive := fun r => publicRows ≤ r → r < bf.rows.size → V r = bitK (toBit (V r)))
    r ?_
  intro r ih h1 h2
  have hg := hV r (Nat.zero_le _) (Nat.lt_of_lt_of_le h2 hsize)
  rw [hR r h1 h2] at hg
  by_cases hin : r ∈ bf.inputs
  · -- an input row reads itself: `V = V + V + V·V = V²`
    rw [hwf.input_row r hin] at hg
    simp only [readK] at hg
    have hsq : gateK (V r) (V r) (V r) = V r * V r := by unfold gateK; rw [add_self, zero_add]
    rcases eq_zero_or_one _ (hg.trans hsq) with h | h
    · exact eq_bitK_toBit (b := false) h
    · exact eq_bitK_toBit (b := true) h
  · obtain ⟨hx, hy, hc⟩ := hwf.order r h1 h2 hin
    have ih' : ∀ r', publicRows ≤ r' → r' < r → V r' = bitK (toBit (V r')) :=
      fun r' a b => ih r' b a (by omega)
    rw [readK_of_below hx ih', readK_of_below hy ih', readK_of_below hc ih', gateK_bits] at hg
    exact eq_bitK_toBit hg

/-- **The bits satisfy the rows**: the bits of such outputs satisfy `bf`. -/
theorem sat_of_fieldSat (bf : Builder) (hwf : WF bf) (R : Array Row) (hsize : bf.rows.size ≤ R.size)
    (hR : ∀ r, publicRows ≤ r → r < bf.rows.size → R.getD r .idle = bf.rows.getD r .idle)
    (V : Nat → K) (fr : K) (hV : FieldSat V fr R) : Sat (fun r => toBit (V r)) bf := by
  have hb := outputs_bits bf hwf R hsize hR V fr hV
  intro r h1 h2
  by_cases hin : r ∈ bf.inputs
  · rw [hwf.input_row r hin]
    simp only [Row.eval, read_row, gateBits]
    generalize toBit (V r) = t
    cases t <;> rfl
  · have hg := hV r (Nat.zero_le _) (Nat.lt_of_lt_of_le h2 hsize)
    rw [hR r h1 h2] at hg
    obtain ⟨hx, hy, hc⟩ := hwf.order r h1 h2 hin
    have ih' : ∀ r', publicRows ≤ r' → r' < r → V r' = bitK (toBit (V r')) :=
      fun r' a b => hb r' a (by omega)
    rw [readK_of_below hx ih', readK_of_below hy ih', readK_of_below hc ih', gateK_bits] at hg
    show toBit (V r) = Row.eval (fun r => toBit (V r)) (bf.rows.getD r .idle)
    rw [hg, toBit_bitK]
    rfl

/-! ## `finish`'s used rows -/

theorem usedRows_eq {c acct : Array Src} {bf : Builder} (heq : runB build Builder.new = ((c, acct), bf)) :
    usedRows = finishUsed acct bf := by
  unfold usedRows
  rw [← runB_eq, heq]

theorem finishUsed_size (acct : Array Src) (b : Builder) :
    (finishUsed acct b).size = (runB (packWords acct) b).2.rows.size := by
  simp [finishUsed, runB_eq]

theorem finishUsed_getD (acct : Array Src) (b : Builder) (k : Nat) (hk : k < (runB (packWords acct) b).2.rows.size) :
    (finishUsed acct b).getD k .idle =
      if k < publicRows then anchor (runB (packWords acct) b).1 k else (runB (packWords acct) b).2.rows.getD k .idle := by
  unfold finishUsed
  rw [← runB_eq]
  exact map_range_getD _ _ _ _ hk

theorem getD_append_left {α : Type} (l l' : List α) (d : α) (k : Nat) (h : k < l.length) :
    (l ++ l').getD k d = l.getD k d := by
  simp only [List.getD_eq_getElem?_getD, List.getElem?_append_left h]

/-- An anchor holds what its cell reads: `V = 0 + s + 0 · s`. -/
theorem anchor_value (V : Nat → K) (fr : K) (R : Array Row) (hV : FieldSat V fr R) (words : List Src)
    (hlen : words.length = 8) (k : Nat) (hk : k < 8) (hkR : k < R.size) (hRk : R.getD k .idle = anchor words k) :
    V k = readK V fr (words.getD k .zero) := by
  rw [hV k (Nat.zero_le _) hkR, hRk]
  simp only [anchor, readK]
  rw [getD_append_left _ _ _ _ (by omega)]
  unfold gateK
  rw [zero_mul, add_zero, zero_add]

/-! ## The end theorem -/

-- From here on a run is opaque.
attribute [local irreducible] runB

/-- **Row Z's used rows, over the field.** Outputs `V` that satisfy the used rows of Row Z's circuit
hold an `msk` and an `ss` in their input rows (`11 … 266`, then `267 … 522`), and the anchors hold
the public words of `acctCommit msk ss`: anchor `k < 4` its bytes `8k … 8k+7` big-endian as a field
element, anchors `4` to `7` zero. -/
theorem field_knowledge (V : Nat → K) (fr : K) (hV : FieldSat V fr usedRows) :
    ∃ msk ss : List UInt8, msk.length = 32 ∧ ss.length = 32 ∧
      (∀ k < 256, V (publicRows + k) = bitK (bitOf msk k) ∧ V (publicRows + 256 + k) = bitK (bitOf ss k)) ∧
      (∀ k < 4, V k = embedWord (beWord (acctCommit msk ss) k)) ∧
      ∀ k, 4 ≤ k → k < 8 → V k = 0 := by
  obtain ⟨c, acct, bf, heq, hwf, hin, hvalid, hsem⟩ := spec_build
  rw [usedRows_eq heq] at hV
  -- `finish`: the packing rows after `bf`'s, the anchors in the first `11` rows
  have hsz := finishUsed_size acct bf
  have hget := finishUsed_getD acct bf
  obtain ⟨e, sz, -, len, hpack⟩ := pack_words acct V fr (List.range 8) bf
  rw [show (List.range 8).mapM (fun w => packWord (publicBit acct w)) = packWords acct from rfl]
    at e sz len hpack
  simp only [List.length_range] at sz len hpack
  generalize runB (packWords acct) bf = P at hsz hget e sz len hpack
  generalize finishUsed acct bf = R at hV hsz hget
  have hsize : bf.rows.size ≤ R.size := by rw [hsz, sz]; omega
  have hR : ∀ r, publicRows ≤ r → r < bf.rows.size → R.getD r .idle = bf.rows.getD r .idle := by
    intro r h1 h2
    rw [hget r (by omega), if_neg (by omega), e.rows_eq r h2]
  -- the bits
  have hb := outputs_bits bf hwf R hsize hR V fr hV
  have hv := sat_of_fieldSat bf hwf R hsize hR V fr hV
  have hm := fun k hk => (bitOf_bytesOfBits (fun k => toBit (V (publicRows + k))) k hk).symm
  have hs := fun k hk => (bitOf_bytesOfBits (fun k => toBit (V (publicRows + 256 + k))) k hk).symm
  have hacct := fun k hk =>
    (hsem _ _ (bytesOfBits_length _) (bytesOfBits_length _) _ hv hm hs k hk).2
  -- the anchors
  have hwords : ∀ k < 8, V k = hornerK fun j => readK V fr (publicBit acct k j) := by
    intro k hk
    have hk11 : k < publicRows := by unfold publicRows; omega
    rw [anchor_value V fr R hV P.1 len k hk (by have := hwf.size; omega) (by rw [hget k (by omega), if_pos hk11]),
      hpack R (fun r h1 h2 => by rw [hget r (by omega), if_neg (by have := hwf.size; omega)])
        (fun r _ h2 => hV r (Nat.zero_le _) (by rw [hsz, sz]; exact h2)) k hk]
    simp only [List.getD_eq_getElem?_getD, List.getElem?_range hk, Option.getD_some]
  have hmem : ∀ k < 512, publicRows + k ∈ bf.inputs := by
    intro k hk
    rw [hin, List.mem_toArray, List.mem_map]
    exact ⟨k, List.mem_range.mpr hk, rfl⟩
  refine ⟨bytesOfBits fun k => toBit (V (publicRows + k)), bytesOfBits fun k => toBit (V (publicRows + 256 + k)),
    bytesOfBits_length _, bytesOfBits_length _, fun k hk => ⟨?_, ?_⟩, fun k hk => ?_, fun k h1 h2 => ?_⟩
  · -- `msk`'s input rows
    have hlt := (hwf.input_range _ (hmem k (by omega))).2
    exact (hb _ (by omega) hlt).trans (congrArg bitK (hm k hk))
  · -- `ss`'s input rows
    have hlt := (hwf.input_range _ (hmem (256 + k) (by omega))).2
    rw [← Nat.add_assoc] at hlt
    exact (hb _ (by omega) hlt).trans (congrArg bitK (hs k hk))
  · -- the words of `acct_commit`
    rw [hwords k (by omega)]
    unfold embedWord
    refine hornerK_congr fun j hj => ?_
    rw [beWord_testBit _ _ _ hj]
    have hq : 8 * (8 * k + 7 - j / 8) + j % 8 < 256 := by omega
    simp only [publicBit, if_pos hk]
    rw [readK_of_below (hvalid _ hq).2 (fun r' a b => hb r' a b), hacct _ hq]
  · -- the zero words
    rw [hwords k h2]
    have : (fun j => readK V fr (publicBit acct k j)) = fun _ => (0 : K) := by
      funext j
      simp only [publicBit, if_neg (show ¬ k < 4 by omega)]
      rfl
    rw [this, hornerK_zero]

/-- **The pinned anchors.** When the verifier pins anchor `k < 4` to the public word `k` of a 32-byte
`acct`, and the field maps 64-bit words one to one, outputs that satisfy the used rows of Row Z's
circuit hold an `msk` and an `ss` with `acctCommit msk ss = acct`. -/
theorem field_knowledge_pinned
    (hinj : ∀ a b : Nat, a < 2 ^ 64 → b < 2 ^ 64 → (embedWord a : K) = embedWord b → a = b)
    (acct : List UInt8) (hacct : acct.length = 32) (V : Nat → K) (fr : K) (hV : FieldSat V fr usedRows)
    (hpin : ∀ k < 4, V k = embedWord (beWord acct k)) :
    ∃ msk ss : List UInt8, msk.length = 32 ∧ ss.length = 32 ∧ acctCommit msk ss = acct := by
  obtain ⟨msk, ss, hm, hs, -, hw, -⟩ := field_knowledge V fr hV
  exact ⟨msk, ss, hm, hs, eq_of_beWord _ _ (H_length _) hacct fun k hk =>
    hinj _ _ (beWord_lt _ _) (beWord_lt _ _) ((hw k hk).symm.trans (hpin k hk))⟩

end RowZPcs

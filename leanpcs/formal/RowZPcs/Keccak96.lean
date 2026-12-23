import Circuit.Bytes

/-!
# Keccak-256 of a 96-byte message, bit by bit

leanPCS proves Keccak-256 bit by bit for 64-byte messages (`PcsCircuit.keccak256_bits`). Row Z's
second hash, `acct_commit = keccak256(label ‖ C ‖ ss)`, takes 96 bytes, still one block. This file
adapts that proof: the block is the message, `0x01` at byte `96`, zeros, `0x80` at byte `135`
(`KeccakBits.init96`), and bit `k` of the digest is bit `k` of Keccak-f[1600] on it
(`keccak256_bits96`). `triple_bits` states it for three 32-byte strings.
-/

set_option linter.deprecated false

namespace RowZPcs

open PcsCircuit
open LeanVM.Parameters LeanVM.Semantics LeanVM.Protocol LeanVM.Protocol.KeccakHash

theorem keccak256_eq96 (data : List UInt8) (h : data.length = 96) :
    keccak256 data = #v[Keccak.lane (keccakF1600 (absorbState data)) 0, Keccak.lane (keccakF1600 (absorbState data)) 1,
      Keccak.lane (keccakF1600 (absorbState data)) 2, Keccak.lane (keccakF1600 (absorbState data)) 3] := by
  simp only [keccak256, keccak256With, h, rate]
  rfl

theorem padBlock_getD96 (data : List UInt8) (h : data.length = 96) (q : Nat) :
    (padBlock data).getD q 0 = if q < 96 then data.getD q 0 else if q = 96 then 1 else if q = 135 then 0x80 else 0 := by
  simp only [padBlock, h, rate, padFirst, padLast, List.getD_eq_getElem?_getD, List.getElem?_modify,
    List.getElem?_append, List.getElem?_replicate]
  by_cases hq : q < 96
  · have h1 : ¬ 135 = q := by omega
    have h2 : ¬ 96 = q := by omega
    simp [hq, h1, h2]
  · by_cases hq2 : q - 96 < 136 - 96
    · by_cases h96 : q = 96
      · subst h96; simp
      · by_cases h135 : q = 135
        · subst h135; simp
        · have h1 : ¬ 135 = q := by omega
          have h2 : ¬ 96 = q := by omega
          simp [hq, hq2, h1, h2, h96, h135]
    · have h1 : ¬ 135 = q := by omega
      have h2 : ¬ 96 = q := by omega
      have h96 : ¬ q = 96 := by omega
      have h135 : ¬ q = 135 := by omega
      simp [hq, hq2, h1, h2, h96, h135]

/-- The state Keccak-256 of a 96-byte message starts Keccak-f[1600] from, as bits: the message's
`768` bits, low bit first, then the padding, bit `768` (`0x01` at byte `96`) and bit `1087` (`0x80`
at byte `135`); the state `keccak256_96` builds. -/
def KeccakBits.init96 (m : Nat → Bool) : Bits := fun i z =>
  if 64 * i + z < 768 then m (64 * i + z) else if 64 * i + z = 64 * 12 then true
  else if 64 * i + z = 64 * 16 + 63 then true else false

theorem absorb_bits96 (data : List UInt8) (h : data.length = 96) :
    BitsEq (laneBits (absorbState data)) (KeccakBits.init96 (bitOf data)) := by
  intro i hi z hz
  simp only [laneBits, absorbState, Keccak.lane]
  simp only [Vector.toArray_ofFn, Array.getD_eq_getD_getElem?, Array.getElem?_ofFn, hi, dite_true,
    Option.getD_some, Vector.toArray_replicate, Array.getElem?_replicate, ite_true, UInt64.zero_xor]
  unfold KeccakBits.init96 bitOf
  by_cases h17 : i < 17
  · rw [if_pos h17, leLane_bit _ _ _ hz, padBlock_getD96 _ h]
    by_cases h12 : i < 12
    · have e1 : 64 * i + z < 768 := by omega
      have e2 : 8 * i + z / 8 < 96 := by omega
      have e3 : (64 * i + z) / 8 = 8 * i + z / 8 := by omega
      have e4 : (64 * i + z) % 8 = z % 8 := by omega
      rw [if_pos e1, if_pos e2, e3, e4]
    · have e1 : ¬ 64 * i + z < 768 := by omega
      have e2 : ¬ 8 * i + z / 8 < 96 := by omega
      rw [if_neg e1, if_neg e2]
      obtain ⟨t, ht, hzt⟩ : ∃ t, t < 8 ∧ z % 8 = t := ⟨z % 8, Nat.mod_lt _ (by decide), rfl⟩
      rw [hzt]
      by_cases q96 : 8 * i + z / 8 = 96
      · rw [if_pos q96]
        have : 64 * i + z = 64 * 12 ↔ t = 0 := by omega
        have h1135 : ¬ 64 * i + z = 64 * 16 + 63 := by omega
        rw [if_neg h1135]
        by_cases t0 : t = 0
        · rw [if_pos (this.mpr t0), t0]; decide
        · rw [if_neg (fun h => t0 (this.mp h))]
          lt_cases ht <;> first | decide | omega
      · rw [if_neg q96]
        have h768 : ¬ 64 * i + z = 64 * 12 := by omega
        rw [if_neg h768]
        by_cases q135 : 8 * i + z / 8 = 135
        · rw [if_pos q135]
          have : 64 * i + z = 64 * 16 + 63 ↔ t = 7 := by omega
          by_cases t7 : t = 7
          · rw [if_pos (this.mpr t7), t7]; decide
          · rw [if_neg (fun h => t7 (this.mp h))]
            lt_cases ht <;> first | decide | omega
        · rw [if_neg q135]
          have h1087 : ¬ 64 * i + z = 64 * 16 + 63 := by omega
          rw [if_neg h1087]
          simp
  · rw [if_neg h17]
    have e1 : ¬ 64 * i + z < 768 := by omega
    have e2 : ¬ 64 * i + z = 64 * 12 := by omega
    have e3 : ¬ 64 * i + z = 64 * 16 + 63 := by omega
    rw [if_neg e1, if_neg e2, if_neg e3]
    simp

/-- Keccak-256 of a 96-byte message, as bits: bit `k` of the digest. -/
def KeccakBits.hash96 (m : Nat → Bool) (k : Nat) : Bool :=
  KeccakBits.keccakF (KeccakBits.init96 m) (k / 64) (k % 64)

/-- **Keccak-256 of a 96-byte message, bit by bit.** -/
theorem keccak256_bits96 (data : List UInt8) (h : data.length = 96) (k : Nat) (hk : k < 256) :
    bitOf (H data) k = KeccakBits.hash96 (bitOf data) k := by
  have hS := keccakF_bits (absorbState data) (k / 64) (by omega) (k % 64) (mod64_lt k)
  have hI := foldl_round_congr keccakRC (absorb_bits96 data h) (k / 64) (by omega) (k % 64) (mod64_lt k)
  simp only [KeccakBits.hash96, KeccakBits.keccakF] at hS ⊢
  rw [← hI, ← hS]
  unfold H bitOf
  rw [keccak256_eq96 data h, digestBytes_getD _ _ _ _ _ (by omega), wordBytes_bit _ _ _ (Nat.mod_lt _ (by decide))
    (Nat.mod_lt _ (by decide))]
  have e : 8 * (k / 8 % 8) + k % 8 = k % 64 := by omega
  rw [e, show k / 8 / 8 = k / 64 by omega]
  have hj : k / 64 < 4 := by omega
  simp only [laneBits]
  generalize k / 64 = j at hj ⊢
  have g : ∀ (w0 w1 w2 w3 : UInt64) (j : Nat), j < 4 → #[w0, w1, w2, w3].getD j 0 = [w0, w1, w2, w3].getD j 0 :=
    fun _ _ _ _ _ _ => by simp [Array.getD_eq_getD_getElem?, List.getD_eq_getElem?_getD]
  rw [g _ _ _ _ _ hj]
  lt_cases hj <;> simp only [List.getD_cons_zero, List.getD_cons_succ]

/-- `hash96` reads only the message's first `768` bits. -/
theorem hash96_congr {m m' : Nat → Bool} (h : ∀ p < 768, m p = m' p) (k : Nat) (hk : k < 256) :
    KeccakBits.hash96 m k = KeccakBits.hash96 m' k := by
  have hI : BitsEq (KeccakBits.init96 m) (KeccakBits.init96 m') := by
    intro i hi z hz
    simp only [KeccakBits.init96]
    split
    · exact h _ (by assumption)
    · rfl
  exact foldl_round_congr _ hI _ (by omega) _ (mod64_lt k)

theorem bitOf_append3 (A B C : List UInt8) (hA : A.length = 32) (hB : B.length = 32) (p : Nat) (hp : p < 768) :
    bitOf (A ++ B ++ C) p =
      if p < 256 then bitOf A p else if p < 512 then bitOf B (p - 256) else bitOf C (p - 512) := by
  simp only [bitOf, List.getD_eq_getElem?_getD, List.append_assoc, List.getElem?_append, hA, hB]
  by_cases h1 : p < 256
  · have : p / 8 < 32 := by omega
    simp [h1, this]
  · have : ¬ p / 8 < 32 := by omega
    simp only [h1, this, if_false]
    by_cases h2 : p < 512
    · have : p / 8 - 32 < 32 := by omega
      simp only [h2, this, if_true]
      rw [show p / 8 - 32 = (p - 256) / 8 by omega, show p % 8 = (p - 256) % 8 by omega]
    · have : ¬ p / 8 - 32 < 32 := by omega
      simp only [h2, this, if_false]
      rw [show p / 8 - 32 - 32 = (p - 512) / 8 by omega, show p % 8 = (p - 512) % 8 by omega]

/-- The bits of `H(A ‖ B ‖ C)`, three 32-byte strings, are `hash96` of the concatenated bits. -/
theorem triple_bits (A B C : List UInt8) (hA : A.length = 32) (hB : B.length = 32) (hC : C.length = 32)
    (m : Nat → Bool)
    (hm : ∀ p < 768, m p = if p < 256 then bitOf A p else if p < 512 then bitOf B (p - 256) else bitOf C (p - 512))
    (k : Nat) (hk : k < 256) :
    KeccakBits.hash96 m k = bitOf (H (A ++ B ++ C)) k := by
  rw [keccak256_bits96 _ (by simp [hA, hB, hC]) k hk]
  exact hash96_congr (fun p hp => by rw [hm p hp, bitOf_append3 A B C hA hB p hp]) k hk

end RowZPcs

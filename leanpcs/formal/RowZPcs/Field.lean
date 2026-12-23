import RowZPcs.Finish
import Kc3Circuit.Semantics

/-!
# The circuit over a field

leanPCS's circuit lives in `K = GF(2^64)`: a cell holds a field element, and a row says
`V = Y + C + X·C`. `Char2Domain` states what the step from the field to bits needs of `K`: a
commutative ring of characteristic `2` with no zero divisors, and its generator `2` (`x`), from which
the constant `3 = 1 + 2`. GF(2^64) is one.

`readK` is the value a cell holds when it reads a source: the constants `0`, `1`, `3`, a row's
output `V`, or any value `fr` for a free cell. `FieldSat V fr R`: the outputs `V` satisfy every row of
`R`. That is the circuit relation once the wiring has done its work: σ puts each cell on the cycle
of its source, and the verifier pins the anchors' outputs, so a cell holds its source's value.

The algebra: an input row reads itself three times, so `V = V²` and `V` is `0` or `1`
(`eq_zero_or_one`); on bits the gate is `gateBits` (`gateK_bits`); a packing row `(3, b, acc)`
computes `b + 2 · acc` (`gateK_three`), so `63` of them compute a word by Horner's rule (`hornerK`),
the field element whose coefficients are the word's bits (`embedWord`).
-/

namespace RowZPcs

open Kc3Circuit

/-- What the proof needs of the field. -/
class Char2Domain (K : Type) extends Add K, Mul K, Zero K, One K where
  /-- The generator of the polynomial basis, `x`, which leanPCS writes `2`. -/
  two : K
  add_comm : ∀ a b : K, a + b = b + a
  add_assoc : ∀ a b c : K, a + b + c = a + (b + c)
  zero_add : ∀ a : K, 0 + a = a
  add_self : ∀ a : K, a + a = 0
  mul_comm : ∀ a b : K, a * b = b * a
  one_mul : ∀ a : K, 1 * a = a
  zero_mul : ∀ a : K, 0 * a = 0
  mul_add : ∀ a b c : K, a * (b + c) = a * b + a * c
  eq_zero_or_eq_zero_of_mul_eq_zero : ∀ a b : K, a * b = 0 → a = 0 ∨ b = 0
  zero_ne_one : (0 : K) ≠ 1

namespace Char2Domain

variable {K : Type} [Char2Domain K]

theorem add_zero (a : K) : a + 0 = a := by rw [add_comm, zero_add]
theorem mul_one (a : K) : a * 1 = a := by rw [mul_comm, one_mul]
theorem mul_zero (a : K) : a * 0 = 0 := by rw [mul_comm, zero_mul]
theorem add_add_self (a b : K) : a + b + b = a := by rw [add_assoc, add_self, add_zero]

end Char2Domain

open Char2Domain

variable {K : Type} [Char2Domain K]

/-- A bit as a field element. -/
def bitK (b : Bool) : K := if b then 1 else 0

@[simp] theorem bitK_true : (bitK true : K) = 1 := rfl
@[simp] theorem bitK_false : (bitK false : K) = 0 := rfl

theorem bitK_inj {a b : Bool} (h : (bitK a : K) = bitK b) : a = b := by
  cases a <;> cases b
  · rfl
  · exact absurd h (zero_ne_one (K := K))
  · exact absurd h.symm (zero_ne_one (K := K))
  · rfl

/-- An element `v` with `v = v²` is `0` or `1`. -/
theorem eq_zero_or_one (v : K) (h : v = v * v) : v = 0 ∨ v = 1 := by
  have h0 : v * (v + 1) = 0 := by rw [mul_add, mul_one, ← h, add_self]
  rcases eq_zero_or_eq_zero_of_mul_eq_zero _ _ h0 with h1 | h1
  · exact Or.inl h1
  · right; rw [← add_add_self v 1, h1, zero_add]

theorem eq_bitK_of {v : K} (h : v = 0 ∨ v = 1) : ∃ b, v = bitK b := by
  rcases h with h | h
  · exact ⟨false, h⟩
  · exact ⟨true, h⟩

/-- The gate over the field: `V = Y + C + X·C`. -/
def gateK (x y c : K) : K := y + c + x * c

/-- On bits, the gate is `gateBits`. -/
theorem gateK_bits (x y c : Bool) : gateK (bitK x : K) (bitK y) (bitK c) = bitK (gateBits x y c) := by
  cases x <;> cases y <;> cases c <;>
    simp only [gateK, gateBits, bitK_true, bitK_false, zero_add, add_zero, one_mul, zero_mul, mul_one,
      add_self, Bool.not_true, Bool.not_false, Bool.and_true, Bool.and_false, Bool.xor_true, Bool.xor_false,
      Bool.not_false, Bool.not_true] <;> rfl

/-- The constant `3 = 1 + 2`. -/
def three : K := 1 + two

/-- A packing row `(3, b, acc)` computes `b + 2 · acc`. -/
theorem gateK_three (y c : K) : gateK (three : K) y c = y + two * c := by
  unfold gateK three
  rw [mul_comm (1 + two) c, mul_add, mul_one, ← add_assoc, add_add_self, mul_comm c two]

/-- The value a cell holds when it reads `s`: the outputs being `V`, a free cell holding `fr`. -/
def readK (V : Nat → K) (fr : K) : Src → K
  | .zero => 0
  | .one => 1
  | .three => three
  | .row r => V r
  | .free => fr

/-- The outputs `V` satisfy the rows of `R` from `lo` to `hi`. -/
def SatRange (V : Nat → K) (fr : K) (R : Array Row) (lo hi : Nat) : Prop :=
  ∀ r, lo ≤ r → r < hi →
    V r = gateK (readK V fr (R.getD r .idle).x) (readK V fr (R.getD r .idle).y) (readK V fr (R.getD r .idle).c)

/-- **The circuit relation over the field**: the outputs `V` satisfy every row of `R`. -/
def FieldSat (V : Nat → K) (fr : K) (R : Array Row) : Prop := SatRange V fr R 0 R.size

/-- Horner's rule on the `64` coefficients `f 0, …, f 63`: `f 0 + 2 (f 1 + 2 (… + 2 f 63))`. -/
def hornerK (f : Nat → K) : K := (List.range 63).foldl (fun a i => f (62 - i) + two * a) (f 63)

/-- A 64-bit word as a field element: its bits the coefficients (leanPCS's `F64`). -/
def embedWord (n : Nat) : K := hornerK fun j => bitK (n.testBit j)

theorem foldl_congr_on {f g : Nat → K} :
    ∀ (l : List Nat) (a : K), (∀ i ∈ l, f (62 - i) = g (62 - i)) →
      l.foldl (fun a i => f (62 - i) + two * a) a = l.foldl (fun a i => g (62 - i) + two * a) a
  | [], _, _ => rfl
  | i :: l, a, h => by
    simp only [List.foldl_cons]
    rw [h i (by simp)]
    exact foldl_congr_on l _ fun j hj => h j (by simp [hj])

theorem hornerK_congr {f g : Nat → K} (h : ∀ j < 64, f j = g j) : hornerK f = hornerK g := by
  unfold hornerK
  rw [h 63 (by omega)]
  exact foldl_congr_on _ _ fun i hi => h _ (by have := List.mem_range.mp hi; omega)

theorem hornerK_zero : hornerK (fun _ => (0 : K)) = 0 := by
  unfold hornerK
  suffices ∀ l : List Nat, l.foldl (fun a _ => (0 : K) + two * a) 0 = 0 from this _
  intro l
  induction l with
  | nil => rfl
  | cons i l ih => rw [List.foldl_cons, mul_zero, zero_add]; exact ih

end RowZPcs

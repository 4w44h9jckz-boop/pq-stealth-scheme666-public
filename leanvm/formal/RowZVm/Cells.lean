import Spec.LeanIsa

/-! The lanes of a `KECCAK`'s input state, cell by cell, and the cells of its output: the two
layouts of `cellLanes`, written out. -/

namespace RowZVm

open LeanVM.Parameters LeanVM.Semantics

/-- Limb `0`'s lane. -/
def lo (x : E) : UInt64 := x.c0.lane

/-- Limb `1`'s lane. -/
def hi (x : E) : UInt64 := x.c1.lane

@[simp] theorem lo_ofLimbs (a b c : K) : lo (E.ofLimbs a b c) = a.lane := rfl
@[simp] theorem hi_ofLimbs (a b c : K) : hi (E.ofLimbs a b c) = b.lane := rfl
theorem lo_add (x y : E) : lo (x + y) = lo x ^^^ lo y := rfl
theorem hi_add (x y : E) : hi (x + y) = hi x ^^^ hi y := rfl

theorem vec25_ext {v w : Vector UInt64 25}
    (h : v[0] = w[0] ∧ v[1] = w[1] ∧ v[2] = w[2] ∧ v[3] = w[3] ∧ v[4] = w[4] ∧ v[5] = w[5] ∧ v[6] = w[6] ∧
        v[7] = w[7] ∧ v[8] = w[8] ∧ v[9] = w[9] ∧ v[10] = w[10] ∧ v[11] = w[11] ∧ v[12] = w[12] ∧
        v[13] = w[13] ∧ v[14] = w[14] ∧ v[15] = w[15] ∧ v[16] = w[16] ∧ v[17] = w[17] ∧ v[18] = w[18] ∧
        v[19] = w[19] ∧ v[20] = w[20] ∧ v[21] = w[21] ∧ v[22] = w[22] ∧ v[23] = w[23] ∧ v[24] = w[24]) : v = w := by
  apply Vector.ext
  intro i hi
  match i, hi with
  | 0, _ => exact h.1
  | 1, _ => exact h.2.1
  | 2, _ => exact h.2.2.1
  | 3, _ => exact h.2.2.2.1
  | 4, _ => exact h.2.2.2.2.1
  | 5, _ => exact h.2.2.2.2.2.1
  | 6, _ => exact h.2.2.2.2.2.2.1
  | 7, _ => exact h.2.2.2.2.2.2.2.1
  | 8, _ => exact h.2.2.2.2.2.2.2.2.1
  | 9, _ => exact h.2.2.2.2.2.2.2.2.2.1
  | 10, _ => exact h.2.2.2.2.2.2.2.2.2.2.1
  | 11, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.1
  | 12, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 13, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 14, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 15, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 16, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 17, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 18, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 19, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 20, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 21, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 22, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 23, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  | 24, _ => exact h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2
  | n + 25, hi => exact absurd hi (by omega)

theorem finRange_13 : List.finRange 13 = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12] := by decide

/-- The even layout: cell `c < 8` holds lanes `2c, 2c + 1`, cell `8` lane `16`, cell `c ≥ 9`
lanes `2c − 1, 2c`. -/
theorem stateOfCells_even (cells : Fin 13 → E) :
    stateOfCells cells false = #v[lo (cells 0), hi (cells 0), lo (cells 1), hi (cells 1), lo (cells 2), hi (cells 2),
      lo (cells 3), hi (cells 3), lo (cells 4), hi (cells 4), lo (cells 5), hi (cells 5),
      lo (cells 6), hi (cells 6), lo (cells 7), hi (cells 7), lo (cells 8), lo (cells 9),
      hi (cells 9), lo (cells 10), hi (cells 10), lo (cells 11), hi (cells 11), lo (cells 12),
      hi (cells 12)] := by
  have h0 : cellLanes false (((0 : Fin 13)) : Nat) = (some 0, some 1) := by decide
  have h1 : cellLanes false (((1 : Fin 13)) : Nat) = (some 2, some 3) := by decide
  have h2 : cellLanes false (((2 : Fin 13)) : Nat) = (some 4, some 5) := by decide
  have h3 : cellLanes false (((3 : Fin 13)) : Nat) = (some 6, some 7) := by decide
  have h4 : cellLanes false (((4 : Fin 13)) : Nat) = (some 8, some 9) := by decide
  have h5 : cellLanes false (((5 : Fin 13)) : Nat) = (some 10, some 11) := by decide
  have h6 : cellLanes false (((6 : Fin 13)) : Nat) = (some 12, some 13) := by decide
  have h7 : cellLanes false (((7 : Fin 13)) : Nat) = (some 14, some 15) := by decide
  have h8 : cellLanes false (((8 : Fin 13)) : Nat) = (some 16, none) := by decide
  have h9 : cellLanes false (((9 : Fin 13)) : Nat) = (some 17, some 18) := by decide
  have h10 : cellLanes false (((10 : Fin 13)) : Nat) = (some 19, some 20) := by decide
  have h11 : cellLanes false (((11 : Fin 13)) : Nat) = (some 21, some 22) := by decide
  have h12 : cellLanes false (((12 : Fin 13)) : Nat) = (some 23, some 24) := by decide
  rw [stateOfCells, finRange_13]
  simp only [List.foldl_cons, List.foldl_nil, h0, h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12]
  apply vec25_ext
  simp [lo, hi, E.limb]

/-- The odd layout: cell `0` holds lane `0` in limb `1`, cell `c ≥ 1` lanes `2c − 1, 2c`. -/
theorem stateOfCells_odd (cells : Fin 13 → E) :
    stateOfCells cells true = #v[hi (cells 0), lo (cells 1), hi (cells 1), lo (cells 2), hi (cells 2), lo (cells 3),
      hi (cells 3), lo (cells 4), hi (cells 4), lo (cells 5), hi (cells 5), lo (cells 6),
      hi (cells 6), lo (cells 7), hi (cells 7), lo (cells 8), hi (cells 8), lo (cells 9),
      hi (cells 9), lo (cells 10), hi (cells 10), lo (cells 11), hi (cells 11), lo (cells 12),
      hi (cells 12)] := by
  have h0 : cellLanes true (((0 : Fin 13)) : Nat) = (none, some 0) := by decide
  have h1 : cellLanes true (((1 : Fin 13)) : Nat) = (some 1, some 2) := by decide
  have h2 : cellLanes true (((2 : Fin 13)) : Nat) = (some 3, some 4) := by decide
  have h3 : cellLanes true (((3 : Fin 13)) : Nat) = (some 5, some 6) := by decide
  have h4 : cellLanes true (((4 : Fin 13)) : Nat) = (some 7, some 8) := by decide
  have h5 : cellLanes true (((5 : Fin 13)) : Nat) = (some 9, some 10) := by decide
  have h6 : cellLanes true (((6 : Fin 13)) : Nat) = (some 11, some 12) := by decide
  have h7 : cellLanes true (((7 : Fin 13)) : Nat) = (some 13, some 14) := by decide
  have h8 : cellLanes true (((8 : Fin 13)) : Nat) = (some 15, some 16) := by decide
  have h9 : cellLanes true (((9 : Fin 13)) : Nat) = (some 17, some 18) := by decide
  have h10 : cellLanes true (((10 : Fin 13)) : Nat) = (some 19, some 20) := by decide
  have h11 : cellLanes true (((11 : Fin 13)) : Nat) = (some 21, some 22) := by decide
  have h12 : cellLanes true (((12 : Fin 13)) : Nat) = (some 23, some 24) := by decide
  rw [stateOfCells, finRange_13]
  simp only [List.foldl_cons, List.foldl_nil, h0, h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12]
  apply vec25_ext
  simp [lo, hi, E.limb]

/-- `stateOfCells_even` with the cells named by their index. -/
theorem stateOfCells_even' (f : Nat → E) :
    stateOfCells (fun c ↦ f c.val) false = #v[lo (f 0), hi (f 0), lo (f 1), hi (f 1), lo (f 2), hi (f 2), lo (f 3), hi (f 3), lo (f 4),
      hi (f 4), lo (f 5), hi (f 5), lo (f 6), hi (f 6), lo (f 7), hi (f 7), lo (f 8), lo (f 9),
      hi (f 9), lo (f 10), hi (f 10), lo (f 11), hi (f 11), lo (f 12), hi (f 12)] := by
  rw [stateOfCells_even]; rfl

/-- `stateOfCells_odd` with the cells named by their index. -/
theorem stateOfCells_odd' (f : Nat → E) :
    stateOfCells (fun c ↦ f c.val) true = #v[hi (f 0), lo (f 1), hi (f 1), lo (f 2), hi (f 2), lo (f 3), hi (f 3), lo (f 4), hi (f 4),
      lo (f 5), hi (f 5), lo (f 6), hi (f 6), lo (f 7), hi (f 7), lo (f 8), hi (f 8), lo (f 9),
      hi (f 9), lo (f 10), hi (f 10), lo (f 11), hi (f 11), lo (f 12), hi (f 12)] := by
  rw [stateOfCells_odd]; rfl

theorem cellsOfState_even_0 (s : KeccakState) (h : 0 < 13) :
    cellsOfState s false ⟨0, h⟩ = E.ofLimbs (K.ofLane (Keccak.lane s 0)) (K.ofLane (Keccak.lane s 1)) 0 :=
  rfl

theorem cellsOfState_even_1 (s : KeccakState) (h : 1 < 13) :
    cellsOfState s false ⟨1, h⟩ = E.ofLimbs (K.ofLane (Keccak.lane s 2)) (K.ofLane (Keccak.lane s 3)) 0 :=
  rfl

theorem cellsOfState_odd_0 (s : KeccakState) (h : 0 < 13) :
    cellsOfState s true ⟨0, h⟩ = E.ofLimbs 0 (K.ofLane (Keccak.lane s 0)) 0 :=
  rfl

theorem cellsOfState_odd (s : KeccakState) (c : Nat) (h1 : 1 ≤ c) (h13 : c < 13) :
    cellsOfState s true ⟨c, h13⟩ =
      E.ofLimbs (K.ofLane (Keccak.lane s (2 * c - 1))) (K.ofLane (Keccak.lane s (2 * c))) 0 := by
  simp [cellsOfState, cellLanes, h1]

end RowZVm

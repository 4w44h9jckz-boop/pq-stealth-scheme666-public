import Spec.Keccak

/-!
# Messages of whole 64-bit words

Every Row Z message is a run of whole little-endian 64-bit words (`wordsBytes`), because every
field of it is 16-byte aligned. Over such messages leanVM's `keccak256` (`Spec/Keccak.lean`)
absorbs words, not bytes: `littleEndianLane` of a block is the block's word, and the padding is
two words. This file proves that, so the soundness proof can compare `keccak256` with the states
the program's `KECCAK` steps read.
-/

namespace RowZVm
open LeanVM.Protocol.KeccakHash

theorem bv_mod256 (y : BitVec 64) (j : Nat) (hj : j < 64) :
    (y % 256#64)[j] = (decide (j < 8) && y[j]) := by
  rw [BitVec.getElem_eq_testBit_toNat, BitVec.toNat_umod, BitVec.getElem_eq_testBit_toNat]
  have : (256#64).toNat = 2 ^ 8 := by decide
  rw [this, Nat.testBit_mod_two_pow]

/-- A word is the little-endian word of its eight bytes. -/
theorem lane_of_wordBytes (x : UInt64) :
    (List.range 8).foldl (fun acc k ↦
      acc ||| ((x >>> (8 * k).toUInt64).toUInt8.toUInt64 <<< (8 * k).toUInt64)) 0 = x := by
  apply UInt64.toBitVec_inj.mp
  simp [List.range, List.range.loop, List.foldl]
  ext i hi
  simp [bv_mod256]
  have e : ∀ c, (i - c < 8) = (i < c + 8 ∨ i < c) := fun c => by apply propext; omega
  by_cases h8 : i < 8 <;> by_cases h16 : i < 16 <;> by_cases h24 : i < 24 <;> by_cases h32 : i < 32 <;>
    by_cases h40 : i < 40 <;> by_cases h48 : i < 48 <;> by_cases h56 : i < 56 <;>
    simp (disch := omega) [e, h8, h16, h24, h32, h40, h48, h56, Nat.add_sub_cancel'] <;>
    omega

/-- The bytes of a run of words, each little-endian. -/
def wordsBytes (ws : List UInt64) : List UInt8 := ws.flatMap wordBytes

@[simp] theorem length_wordBytes (w : UInt64) : (wordBytes w).length = 8 := by simp [wordBytes]

@[simp] theorem wordsBytes_nil : wordsBytes [] = [] := rfl

@[simp] theorem wordsBytes_cons (w : UInt64) (ws : List UInt64) :
    wordsBytes (w :: ws) = wordBytes w ++ wordsBytes ws := by simp [wordsBytes]

@[simp] theorem wordsBytes_append (ws vs : List UInt64) :
    wordsBytes (ws ++ vs) = wordsBytes ws ++ wordsBytes vs := by simp [wordsBytes]

@[simp] theorem length_wordsBytes (ws : List UInt64) : (wordsBytes ws).length = 8 * ws.length := by
  induction ws with
  | nil => rfl
  | cons w ws ih => simp [ih]; omega

theorem getD_wordsBytes (ws : List UInt64) (i k : Nat) (hk : k < 8) :
    (wordsBytes ws).getD (8 * i + k) 0 = ((ws.getD i 0) >>> (8 * k).toUInt64).toUInt8 := by
  induction ws generalizing i with
  | nil => simp
  | cons w ws ih =>
    cases i with
    | zero => simp [List.getD_eq_getElem?_getD, List.getElem?_append_left, hk, wordBytes]
    | succ i =>
      rw [wordsBytes_cons, List.getD_eq_getElem?_getD, List.getElem?_append_right (by simp; omega)]
      simp only [length_wordBytes, List.getD_cons_succ]
      rw [show 8 * (i + 1) + k - 8 = 8 * i + k by omega, ← List.getD_eq_getElem?_getD, ih]

theorem foldl_congr_mem {α β : Type} (f g : β → α → β) (l : List α)
    (h : ∀ a ∈ l, ∀ b, f b a = g b a) (init : β) : l.foldl f init = l.foldl g init := by
  induction l generalizing init with
  | nil => rfl
  | cons a l ih =>
    simp only [List.foldl_cons]
    rw [h a (by simp), ih (fun a ha b => h a (by simp [ha]) b)]

/-- Lane `i` of a run of words is its word `i`. -/
theorem littleEndianLane_wordsBytes (ws : List UInt64) (i : Nat) :
    littleEndianLane (wordsBytes ws) i = ws.getD i 0 := by
  unfold littleEndianLane
  conv => rhs; rw [← lane_of_wordBytes (ws.getD i 0)]
  apply foldl_congr_mem
  intro k hk acc
  rw [getD_wordsBytes ws i k (List.mem_range.mp hk)]

theorem modify_append_right' {α : Type} (l l' : List α) (f : α → α) (i : Nat) :
    (l ++ l').modify (l.length + i) f = l ++ l'.modify i f := by
  induction l with
  | nil => simp
  | cons a l ih =>
    rw [List.cons_append, List.length_cons, show l.length + 1 + i = (l.length + i) + 1 by omega,
      List.modify_succ_cons, ih, List.cons_append]

theorem modify_append_left' {α : Type} (l l' : List α) (f : α → α) (i : Nat) (h : i < l.length) :
    (l ++ l').modify i f = l.modify i f ++ l' := by
  induction l generalizing i with
  | nil => simp at h
  | cons a l ih =>
    cases i with
    | zero => simp [List.modify_zero_cons]
    | succ i =>
      rw [List.cons_append, List.modify_succ_cons, List.modify_succ_cons,
        ih i (by simp at h; omega), List.cons_append]

/-- Changing byte `k` of word `pre.length` of a run of words. -/
theorem modify_wordsBytes (pre post : List UInt64) (w : UInt64) (k : Nat) (hk : k < 8)
    (f : UInt8 → UInt8) :
    (wordsBytes (pre ++ w :: post)).modify (8 * pre.length + k) f =
      wordsBytes pre ++ ((wordBytes w).modify k f ++ wordsBytes post) := by
  rw [wordsBytes_append, wordsBytes_cons, ← length_wordsBytes, modify_append_right',
    modify_append_left' _ _ _ _ (by simp; omega)]

theorem wordsBytes_replicate_zero (m : Nat) : wordsBytes (List.replicate m 0) = List.replicate (8 * m) 0 := by
  induction m with
  | zero => rfl
  | succ m ih =>
    rw [List.replicate_succ, wordsBytes_cons, ih,
      show wordBytes 0 = List.replicate 8 0 by decide, List.replicate_append_replicate]
    congr 1; omega

/-- A short last block's words: the message's, `0x01` in the next word's low byte, then zeros,
and `0x80` in the high byte of word 16. -/
def padWords (ws : List UInt64) : List UInt64 :=
  ws ++ [1] ++ List.replicate (15 - ws.length) 0 ++ [0x8000000000000000]

theorem length_padWords (ws : List UInt64) (h : ws.length < 16) : (padWords ws).length = 17 := by
  simp [padWords]; omega

/-- Keccak-256's padding of a run of fewer than sixteen words is the run's `padWords`. -/
theorem padBlock_wordsBytes (ws : List UInt64) (h : ws.length < 16) :
    padBlock (wordsBytes ws) = wordsBytes (padWords ws) := by
  unfold padBlock
  have hrep : wordsBytes ws ++ List.replicate (rate - (wordsBytes ws).length) 0 =
      wordsBytes (ws ++ 0 :: (List.replicate (15 - ws.length) 0 ++ [0])) := by
    rw [wordsBytes_append, wordsBytes_cons, wordsBytes_append, wordsBytes_replicate_zero,
      show wordsBytes [0] = List.replicate 8 0 by decide,
      show wordBytes 0 = List.replicate 8 0 by decide, length_wordsBytes]
    simp only [List.replicate_append_replicate, rate]
    congr 2; omega
  rw [hrep, length_wordsBytes, show 8 * ws.length = 8 * ws.length + 0 by rfl,
    modify_wordsBytes _ _ _ _ (by decide), show (wordBytes 0).modify 0 (· ^^^ padFirst) = wordBytes 1 by decide]
  have : wordsBytes ws ++ (wordBytes 1 ++ wordsBytes (List.replicate (15 - ws.length) 0 ++ [0])) =
      wordsBytes ((ws ++ [1] ++ List.replicate (15 - ws.length) 0) ++ [0]) := by simp
  rw [this, show rate - 1 = 8 * (ws ++ [1] ++ List.replicate (15 - ws.length) 0).length + 7 by
    simp [rate]; omega, modify_wordsBytes _ _ _ _ (by decide),
    show (wordBytes 0).modify 7 (· ^^^ padLast) = wordBytes 0x8000000000000000 by decide]
  simp [padWords]

theorem take_wordsBytes (ws : List UInt64) (m : Nat) :
    (wordsBytes ws).take (8 * m) = wordsBytes (ws.take m) := by
  induction ws generalizing m with
  | nil => simp
  | cons w ws ih =>
    cases m with
    | zero => simp
    | succ m =>
      rw [wordsBytes_cons, show 8 * (m + 1) = 8 + 8 * m by omega, List.take_append,
        List.take_of_length_le (by simp), length_wordBytes, show 8 + 8 * m - 8 = 8 * m by omega, ih,
        List.take_succ_cons, wordsBytes_cons]

theorem drop_wordsBytes (ws : List UInt64) (m : Nat) :
    (wordsBytes ws).drop (8 * m) = wordsBytes (ws.drop m) := by
  induction ws generalizing m with
  | nil => simp
  | cons w ws ih =>
    cases m with
    | zero => simp
    | succ m =>
      rw [wordsBytes_cons, show 8 * (m + 1) = 8 + 8 * m by omega, ← List.drop_drop,
        List.drop_left' (length_wordBytes w), ih, List.drop_succ_cons]

open LeanVM.Semantics LeanVM.Protocol

/-- The digest of a final state: its first four lanes. -/
def digestOf (s : KeccakState) : Digest256 :=
  #v[Keccak.lane s 0, Keccak.lane s 1, Keccak.lane s 2, Keccak.lane s 3]

/-- `s` with the words `ws` XORed into its seventeen rate lanes (zero past them), its capacity
unchanged: one block of whole words absorbed. -/
def absorbWords (s : KeccakState) (ws : List UInt64) : KeccakState :=
  Vector.ofFn fun i ↦ if i.val < 17 then Keccak.lane s i ^^^ ws.getD i 0 else Keccak.lane s i

/-- The sponge with Keccak-f[1600] as its permutation. -/
abbrev perm : KeccakState → Id KeccakState := fun s ↦ pure (keccakF1600 s)

/-- One block absorbed: the rate lanes XORed with the block's little-endian lanes. -/
def absorbBlock (s : KeccakState) (block : List UInt8) : KeccakState :=
  Vector.ofFn fun i ↦ if i.val < 17 then Keccak.lane s i ^^^ littleEndianLane block i else Keccak.lane s i

theorem keccak256_eq (data : List UInt8) :
    keccak256 data = digestOf (absorbWith perm (data.length / rate) (Vector.replicate 25 0) data) :=
  rfl

theorem absorbWith_zero (s : KeccakState) (data : List UInt8) :
    absorbWith perm 0 s data = keccakF1600 (absorbBlock s (padBlock data)) :=
  rfl

theorem absorbWith_succ (n : Nat) (s : KeccakState) (data : List UInt8) :
    absorbWith perm (n + 1) s data =
      absorbWith perm n (keccakF1600 (absorbBlock s (data.take rate))) (data.drop rate) :=
  rfl

theorem absorbBlock_wordsBytes (s : KeccakState) (ws : List UInt64) :
    absorbBlock s (wordsBytes ws) = absorbWords s ws := by
  unfold absorbBlock absorbWords
  simp only [littleEndianLane_wordsBytes]

theorem lane_replicate_zero (i : Nat) : Keccak.lane (Vector.replicate 25 0) i = 0 := by
  simp only [Keccak.lane, Vector.toArray_replicate, Array.getD_eq_getD_getElem?,
    Array.getElem?_replicate]
  split <;> rfl

theorem digestBytes_digestOf (s : KeccakState) :
    digestBytes (digestOf s) =
      wordsBytes [Keccak.lane s 0, Keccak.lane s 1, Keccak.lane s 2, Keccak.lane s 3] :=
  rfl

/-- keccak256 of fewer than sixteen words: one block. -/
theorem keccak256_oneBlock (ws : List UInt64) (h : ws.length < 16) :
    keccak256 (wordsBytes ws) =
      digestOf (keccakF1600 (absorbWords (Vector.replicate 25 0) (padWords ws))) := by
  have hdiv : (wordsBytes ws).length / rate = 0 := by simp [rate]; omega
  rw [keccak256_eq, hdiv, absorbWith_zero, padBlock_wordsBytes ws h, absorbBlock_wordsBytes]

/-- keccak256 of seventeen to thirty-two words: two blocks. -/
theorem keccak256_twoBlocks (ws : List UInt64) (h1 : 17 ≤ ws.length) (h2 : ws.length < 33) :
    keccak256 (wordsBytes ws) =
      digestOf (keccakF1600 (absorbWords
        (keccakF1600 (absorbWords (Vector.replicate 25 0) (ws.take 17))) (padWords (ws.drop 17)))) := by
  have hdiv : (wordsBytes ws).length / rate = 1 := by simp [rate]; omega
  have ht : (wordsBytes ws).take rate = wordsBytes (ws.take 17) := take_wordsBytes ws 17
  have hd : (wordsBytes ws).drop rate = wordsBytes (ws.drop 17) := drop_wordsBytes ws 17
  have hlen : (ws.drop 17).length < 16 := by simp; omega
  rw [keccak256_eq, hdiv, absorbWith_succ, absorbWith_zero, ht, hd, padBlock_wordsBytes _ hlen,
    absorbBlock_wordsBytes, absorbBlock_wordsBytes]

/-- keccak256 of seventeen words and then fewer than sixteen: two blocks. -/
theorem keccak256_twoBlocks' (ws1 ws2 : List UInt64) (h1 : ws1.length = 17) (h2 : ws2.length < 16) :
    keccak256 (wordsBytes (ws1 ++ ws2)) =
      digestOf (keccakF1600 (absorbWords
        (keccakF1600 (absorbWords (Vector.replicate 25 0) ws1)) (padWords ws2))) := by
  rw [keccak256_twoBlocks _ (by simp; omega) (by simp; omega)]
  rw [List.take_left' h1, List.drop_left' h1]

end RowZVm

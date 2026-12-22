import RowZVm.Run
import RowZVm.Cells
import RowZVm.Relation
import Security.LeanVmSoundness

/-! # What a valid execution of the claim program establishes

**`sound`**: on every valid execution of `RowZVm.program` (`ValidExecution`, leanVM's own
definition: the memory holds the public input, and `run` takes the initial registers to the final
ones), the memory's cells 13, 14 (`msk`), 2, 3 (`ss`) and 24 to 28 (`sighash ‖ pq_pk`) are a
witness of the Row Z relation on the public input's digest. -/

namespace RowZVm

open LeanVM LeanVM.Parameters LeanVM.Semantics LeanVM.Protocol LeanVM.Protocol.KeccakHash
open LeanVM.Guest.Data

/-- The word a memory holds in cell `i` of `main`'s frame, zero if it holds none there. -/
noncomputable def cell {κ : Nat} (mem : MemoryImage κ) (i : Nat) : E := (mem.read (a i)).getD 0

theorem cell_eq {κ : Nat} {mem : MemoryImage κ} {i : Nat} {x : E} (h : mem.read (a i) = some x) :
    cell mem i = x := by
  simp [cell, h]

theorem one_mul_a : ∀ i : Fin 64, (1 : K) * a i.val = a i.val := by decide +kernel

/-! ## One step's facts, in cells -/

section Steps

variable {κ : Nat} {mem : MemoryImage κ} {j : Nat} {r' : Registers K}

theorem set_fact {o : Nat} {kc : E} (ho : o < 64)
    (h : execute mem ⟨a j, 1⟩ (.setConstant (a o) kc) = some r') : cell mem o = kc := by
  have h1 := (setConstant_sound h).1
  rw [show (⟨a j, 1⟩ : Registers K).fp = 1 from rfl, one_mul_a ⟨o, ho⟩] at h1
  exact cell_eq h1

theorem xor_fact {oA oB oC : Nat} (hA : oA < 64) (hB : oB < 64) (hC : oC < 64)
    (h : execute mem ⟨a j, 1⟩ (.xor (a oA) (a oB) (a oC)) = some r') :
    cell mem oC = cell mem oA + cell mem oB := by
  obtain ⟨vA, vB, h1, h2, h3, _⟩ := xor_sound h
  rw [show (⟨a j, 1⟩ : Registers K).fp = 1 from rfl] at h1 h2 h3
  rw [one_mul_a ⟨oA, hA⟩] at h1
  rw [one_mul_a ⟨oB, hB⟩] at h2
  rw [one_mul_a ⟨oC, hC⟩] at h3
  rw [cell_eq h1, cell_eq h2, cell_eq h3]

/-- A `KECCAK` whose seventeen cells are those `idx` names, and whose input state, those cells'
state, is `S`: its output's first cells, from cell `oo`, are those of `keccakF1600 S`. -/
theorem keccak_fact {om : Fin 4 → K} {otail ob8 ocap oout : K} {ox : Fin 2 → K} {f : KeccakFlags}
    (idx : Nat → Nat) (oo : Nat) (S : KeccakState)
    (h : execute mem ⟨a j, 1⟩ (.keccak om otail ob8 ocap oout ox f) = some r')
    (hp : f.place = none) (hv : f.val = false)
    (hoff : ∀ c : Fin 17, 1 * keccakInputCellOffset om otail ob8 ocap ox c = a (idx c.val))
    (hout : ∀ c : Fin 13, c.val < f.written → 1 * (g ^ c.val * oout) = a (oo + c.val))
    (hS : stateOfCells (fun c ↦ cell mem (idx c.val)) f.odd = S) :
    ∀ c (h13 : c < 13), c < f.written →
      cell mem (oo + c) = cellsOfState (keccakF1600 S) f.outOdd ⟨c, h13⟩ := by
  obtain ⟨cells, hc, hw, _⟩ := keccak_sound hp hv h
  have e : ∀ c : Fin 17, cells c = cell mem (idx c.val) := by
    intro c
    have h1 := hc c
    rw [show (⟨a j, 1⟩ : Registers K).fp = 1 from rfl, hoff c] at h1
    exact (cell_eq h1).symm
  have hS' : stateOfCells (fun c ↦ cells (c.castLE (by decide))) f.odd = S := by
    rw [← hS]; congr 1; funext c; exact e _
  intro c h13 hcw
  have h1 := hw ⟨c, h13⟩ hcw
  rw [show (⟨a j, 1⟩ : Registers K).fp = 1 from rfl, hout ⟨c, h13⟩ hcw, hS'] at h1
  exact cell_eq h1

theorem odd_lanes {x : E} {s : KeccakState} {c : Nat} (h1 : 1 ≤ c) (h13 : c < 13)
    (h : x = cellsOfState s true ⟨c, h13⟩) :
    lo x = Keccak.lane s (2 * c - 1) ∧ hi x = Keccak.lane s (2 * c) := by
  rw [h, cellsOfState_odd s c h1 h13]; exact ⟨rfl, rfl⟩

end Steps

/-! ## The witness and the theorem -/

/-- The witness a memory holds: `msk` in cells 13 and 14, `ss` in 2 and 3, `sighash` in 24, 25
and limb 0 of 26, `pq_pk` in limb 1 of 26, then 27 and 28; each cell's limbs 0 and 1 are two
words, little-endian. -/
noncomputable def witnessOf {κ : Nat} (mem : MemoryImage κ) : Witness where
  msk := wordsBytes [lo (cell mem 13), hi (cell mem 13), lo (cell mem 14), hi (cell mem 14)]
  ss := wordsBytes [lo (cell mem 2), hi (cell mem 2), lo (cell mem 3), hi (cell mem 3)]
  sighash := wordsBytes [lo (cell mem 24), hi (cell mem 24), lo (cell mem 25), hi (cell mem 25),
    lo (cell mem 26)]
  pk := wordsBytes [hi (cell mem 26), lo (cell mem 27), hi (cell mem 27), lo (cell mem 28),
    hi (cell mem 28)]

set_option maxHeartbeats 4000000 in
/-- **Soundness of the claim program**: a valid execution's memory holds a witness of the Row Z
relation on its public input's digest. -/
theorem sound (input : PublicInput) (e : Execution program) (h : ValidExecution program input e) :
    Relation (publicInputDigest input) (witnessOf e.memory) := by
  obtain ⟨⟨_, _, hpi0, hpi1⟩, hrun⟩ := h
  have ex := run_exec_initial e.memory e.stepCount hrun
  generalize e.memory = mem at ex hpi0 hpi1 ⊢
  -- the constants
  obtain ⟨_, x⟩ := ex 0 (by decide); have v4 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 1 (by decide); have v5 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 2 (by decide); have v6 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 3 (by decide); have v7 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 4 (by decide); have v8 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 5 (by decide); have v9 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 6 (by decide); have v10 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 7 (by decide); have v11 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 8 (by decide); have v12 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 9 (by decide); have v15 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 10 (by decide); have v16 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 11 (by decide); have v21 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 12 (by decide); have v22 := set_fact (by decide) x
  obtain ⟨_, x⟩ := ex 13 (by decide); have v23 := set_fact (by decide) x
  -- C = keccak256(label ‖ msk): cells 17, 18
  obtain ⟨_, x⟩ := ex 14 (by decide)
  have k1 := keccak_fact (fun n ↦ [11, 12, 13, 14, 4, 5, 6, 7, 9, 5, 6, 7, 8, 5, 6, 5, 6].getD n 0) 17
    (absorbWords (Vector.replicate 25 0) (padWords (wordsC ++
      [lo (cell mem 13), hi (cell mem 13), lo (cell mem 14), hi (cell mem 14)])))
    x rfl rfl (by decide +kernel) (by decide +kernel) (by
      refine (stateOfCells_even' (fun n ↦ cell mem
        ([11, 12, 13, 14, 4, 5, 6, 7, 9, 5, 6, 7, 8, 5, 6, 5, 6].getD n 0))).trans ?_
      apply vec25_ext
      simp [absorbWords, padWords, lane_replicate_zero, wordsC, v4, v5, v6, v7, v8, v9, v11, v12, k,
        K.ofBits])
  have c17 := k1 0 (by decide) (by decide)
  have c18 := k1 1 (by decide) (by decide)
  rw [cellsOfState_even_0] at c17
  rw [cellsOfState_even_1] at c18
  generalize hO1 : keccakF1600 _ = O1 at c17 c18
  -- acct_commit = keccak256(label ‖ C ‖ ss): cells 19, 20
  obtain ⟨_, x⟩ := ex 15 (by decide)
  have k2 := keccak_fact (fun n ↦ [15, 16, 17, 18, 2, 3, 4, 5, 9, 5, 6, 7, 8, 5, 6, 5, 6].getD n 0) 19
    (absorbWords (Vector.replicate 25 0) (padWords (wordsAcct ++
      [lo (cell mem 17), hi (cell mem 17), lo (cell mem 18), hi (cell mem 18)] ++
      [lo (cell mem 2), hi (cell mem 2), lo (cell mem 3), hi (cell mem 3)])))
    x rfl rfl (by decide +kernel) (by decide +kernel) (by
      refine (stateOfCells_even' (fun n ↦ cell mem
        ([15, 16, 17, 18, 2, 3, 4, 5, 9, 5, 6, 7, 8, 5, 6, 5, 6].getD n 0))).trans ?_
      apply vec25_ext
      simp [absorbWords, padWords, lane_replicate_zero, wordsAcct, v4, v5, v6, v7, v8, v9, v15, v16,
        k, K.ofBits])
  have c19 := k2 0 (by decide) (by decide)
  have c20 := k2 1 (by decide) (by decide)
  rw [cellsOfState_even_0] at c19
  rw [cellsOfState_even_1] at c20
  generalize hO2 : keccakF1600 _ = O2 at c19 c20
  -- claim_digest's first block: cells 29 to 41, the whole state
  obtain ⟨W1, hW1⟩ : ∃ W1 : List UInt64, W1 = wordsClaim ++
      [lo (cell mem 19), hi (cell mem 19), lo (cell mem 20), hi (cell mem 20)] ++ [word40, word40] ++
      [lo (cell mem 24), hi (cell mem 24), lo (cell mem 25), hi (cell mem 25), lo (cell mem 26)] ++
      [hi (cell mem 26), lo (cell mem 27)] := ⟨_, rfl⟩
  obtain ⟨_, x⟩ := ex 16 (by decide)
  have k3 := keccak_fact (fun n ↦ [21, 22, 19, 20, 23, 24, 25, 26, 27, 5, 6, 7, 8, 5, 6, 5, 6].getD n 0)
    29 (absorbWords (Vector.replicate 25 0) W1)
    x rfl rfl (by decide +kernel) (by decide +kernel) (by
      refine (stateOfCells_even' (fun n ↦ cell mem
        ([21, 22, 19, 20, 23, 24, 25, 26, 27, 5, 6, 7, 8, 5, 6, 5, 6].getD n 0))).trans ?_
      subst hW1
      apply vec25_ext
      simp [absorbWords, lane_replicate_zero, wordsClaim, word40, v5, v6, v7, v8, v21, v22, v23, k,
        K.ofBits])
  generalize hO3 : keccakF1600 _ = O3 at k3
  have o29 := k3 0 (by decide) (by decide)
  rw [cellsOfState_odd_0] at o29
  have o30 := odd_lanes (c := 1) (by decide) (by decide) (k3 1 (by decide) (by decide))
  have o31 := odd_lanes (c := 2) (by decide) (by decide) (k3 2 (by decide) (by decide))
  have o32 := odd_lanes (c := 3) (by decide) (by decide) (k3 3 (by decide) (by decide))
  have o33 := odd_lanes (c := 4) (by decide) (by decide) (k3 4 (by decide) (by decide))
  have o34 := odd_lanes (c := 5) (by decide) (by decide) (k3 5 (by decide) (by decide))
  have o35 := odd_lanes (c := 6) (by decide) (by decide) (k3 6 (by decide) (by decide))
  have o36 := odd_lanes (c := 7) (by decide) (by decide) (k3 7 (by decide) (by decide))
  have o37 := odd_lanes (c := 8) (by decide) (by decide) (k3 8 (by decide) (by decide))
  have o38 := odd_lanes (c := 9) (by decide) (by decide) (k3 9 (by decide) (by decide))
  have o39 := odd_lanes (c := 10) (by decide) (by decide) (k3 10 (by decide) (by decide))
  have o40 := odd_lanes (c := 11) (by decide) (by decide) (k3 11 (by decide) (by decide))
  have o41 := odd_lanes (c := 12) (by decide) (by decide) (k3 12 (by decide) (by decide))
  simp only [Nat.reduceAdd, Nat.reduceMul, Nat.reduceSub] at o30 o31 o32 o33 o34 o35 o36 o37 o38 o39 o40 o41
  -- the second block's message cells: the output's rate XOR the rest of pq_pk and the padding
  obtain ⟨_, x⟩ := ex 17 (by decide); have x42 := xor_fact (by decide) (by decide) (by decide) x
  obtain ⟨_, x⟩ := ex 18 (by decide); have x43 := xor_fact (by decide) (by decide) (by decide) x
  obtain ⟨_, x⟩ := ex 19 (by decide); have x44 := xor_fact (by decide) (by decide) (by decide) x
  obtain ⟨_, x⟩ := ex 20 (by decide); have x45 := xor_fact (by decide) (by decide) (by decide) x
  -- claim_digest's second block: cells 0, 1, the public input
  obtain ⟨W2, hW2⟩ : ∃ W2 : List UInt64, W2 = [hi (cell mem 27), lo (cell mem 28), hi (cell mem 28)] :=
    ⟨_, rfl⟩
  obtain ⟨_, x⟩ := ex 21 (by decide)
  have k5 := keccak_fact
    (fun n ↦ [42, 43, 44, 32, 33, 34, 35, 36, 45, 38, 39, 40, 41, 5, 6, 5, 6].getD n 0) 0
    (absorbWords O3 (padWords W2))
    x rfl rfl (by decide +kernel) (by decide +kernel) (by
      refine (stateOfCells_odd' (fun n ↦ cell mem
        ([42, 43, 44, 32, 33, 34, 35, 36, 45, 38, 39, 40, 41, 5, 6, 5, 6].getD n 0))).trans ?_
      subst hW2
      apply vec25_ext
      have h29 : hi (cell mem 29) = Keccak.lane O3 0 := by rw [o29]; rfl
      simp [absorbWords, padWords, x42, x43, x44, x45, lo_add, hi_add, v4, v10, k, K.ofBits, h29,
        o30.1, o30.2, o31.1, o31.2, o32.1, o32.2, o33.1, o33.2, o34.1, o34.2, o35.1, o35.2, o36.1, o36.2, o37.1, o37.2, o38.1, o38.2, o39.1, o39.2, o40.1, o40.2, o41.1, o41.2])
  generalize hO5 : keccakF1600 _ = O5 at k5
  have pi0 := k5 0 (by decide) (by decide)
  have pi1 := k5 1 (by decide) (by decide)
  rw [cellsOfState_even_0, cell_eq hpi0] at pi0
  rw [cellsOfState_even_1, cell_eq hpi1] at pi1
  simp only [PublicInput.word0, PublicInput.word1, E.ofLimbs.injEq] at pi0 pi1
  have hpd : publicInputDigest input = digestOf O5 := by
    simp only [publicInputDigest, digestOf, pi0.1, pi0.2.1, pi1.1, pi1.2.1]
  -- the relation
  refine ⟨by simp [witnessOf], by simp [witnessOf], by simp [witnessOf], by simp [witnessOf], ?_⟩
  rw [hpd]
  simp only [witnessOf]
  have l17 : Keccak.lane O1 0 = lo (cell mem 17) := by rw [c17]; rfl
  have h17 : Keccak.lane O1 1 = hi (cell mem 17) := by rw [c17]; rfl
  have l18 : Keccak.lane O1 2 = lo (cell mem 18) := by rw [c18]; rfl
  have h18 : Keccak.lane O1 3 = hi (cell mem 18) := by rw [c18]; rfl
  have l19 : Keccak.lane O2 0 = lo (cell mem 19) := by rw [c19]; rfl
  have h19 : Keccak.lane O2 1 = hi (cell mem 19) := by rw [c19]; rfl
  have l20 : Keccak.lane O2 2 = lo (cell mem 20) := by rw [c20]; rfl
  have h20 : Keccak.lane O2 3 = hi (cell mem 20) := by rw [c20]; rfl
  -- C
  rw [commitment, dsC_eq, ← wordsBytes_append, keccak256_oneBlock _ (by simp [wordsC]), hO1]
  -- acct_commit
  rw [acctCommit, dsAcct_eq, digestBytes_digestOf, l17, h17, l18, h18, ← wordsBytes_append,
    ← wordsBytes_append, keccak256_oneBlock _ (by simp [wordsAcct]), hO2]
  -- claim_digest
  rw [claimDigest, dsClaim_eq, digestBytes_digestOf, l19, h19, l20, h20]
  simp only [length_wordsBytes, List.length_cons, List.length_nil, Nat.reduceAdd, Nat.reduceMul]
  rw [u64be_40]
  have hw : wordsBytes wordsClaim ++
      wordsBytes [lo (cell mem 19), hi (cell mem 19), lo (cell mem 20), hi (cell mem 20)] ++
      wordsBytes [word40] ++ wordsBytes [word40] ++
      wordsBytes [lo (cell mem 24), hi (cell mem 24), lo (cell mem 25), hi (cell mem 25),
        lo (cell mem 26)] ++
      wordsBytes [hi (cell mem 26), lo (cell mem 27), hi (cell mem 27), lo (cell mem 28),
        hi (cell mem 28)] = wordsBytes (W1 ++ W2) := by
    subst hW1 hW2
    simp only [wordsBytes_append, wordsBytes_cons, wordsBytes_nil, List.append_assoc,
      List.append_nil]
  rw [hw, keccak256_twoBlocks' W1 W2 (by subst hW1; simp [wordsClaim]) (by subst hW2; simp), hO3,
    hO5]

end RowZVm

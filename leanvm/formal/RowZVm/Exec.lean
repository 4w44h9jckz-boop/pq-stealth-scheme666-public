import Spec.LeanIsa

/-! What one successful step of each instruction the claim program uses says about memory. -/

namespace RowZVm

open LeanVM.Parameters LeanVM.Semantics LeanVM.Protocol

variable {read : K → Option E} {r r' : Registers K}

theorem setConstant_sound {o : K} {k : E}
    (h : executeWith read r (.setConstant o k) = some r') :
    read (r.fp * o) = some k ∧ r' = r.next := by
  simp only [executeWith, guard, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨v, hv, _, hk, he⟩ := h
  split at hk <;> simp_all

theorem xor_sound {oA oB oC : K} (h : executeWith read r (.xor oA oB oC) = some r') :
    ∃ vA vB, read (r.fp * oA) = some vA ∧ read (r.fp * oB) = some vB ∧
      read (r.fp * oC) = some (vA + vB) ∧ r' = r.next := by
  simp [executeWith, guard, Option.bind_eq_some_iff] at h
  obtain ⟨vA, hA, vB, hB, vC, hC, rfl, rfl⟩ := h
  exact ⟨vA, vB, hA, hB, hC, rfl⟩

theorem readCells_sound {fp : K} {offset : Fin 17 → K} {cells : Fin 17 → E}
    (h : readCells read fp offset = some cells) : ∀ c, read (fp * offset c) = some (cells c) := by
  have key : ∀ (l : List (Fin 17)) (cells : Fin 17 → E),
      l.foldr (fun (c : Fin 17) (acc : Option (Fin 17 → E)) ↦ do
        let v ← read (fp * offset c)
        let rest ← acc
        pure fun c' ↦ if c' = c then v else rest c') (some fun _ ↦ 0) = some cells →
      ∀ c ∈ l, read (fp * offset c) = some (cells c) := by
    intro l
    induction l with
    | nil => simp
    | cons c l ih =>
      intro cells h c' hc'
      simp only [List.foldr_cons, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.pure_def,
        Option.some.injEq] at h
      obtain ⟨v, hv, rest, hr, rfl⟩ := h
      by_cases hc : c' = c
      · subst hc; simp [hv]
      · simp only [hc, ite_false]
        exact ih rest hr c' (by simpa [hc] using hc')
  intro c
  exact key _ cells h c (List.mem_finRange c)

/-- A `KECCAK` that writes its output's first cells (no placed write) and reads no value slot:
the seventeen cells it reads, and its output's cells in memory. -/
theorem keccak_sound {om : Fin 4 → K} {otail ob8 ocap oout : K} {ox : Fin 2 → K}
    {f : KeccakFlags} (hp : f.place = none) (hv : f.val = false)
    (h : executeWith read r (.keccak om otail ob8 ocap oout ox f) = some r') :
    ∃ cells : Fin 17 → E,
      (∀ c, read (r.fp * keccakInputCellOffset om otail ob8 ocap ox c) = some (cells c)) ∧
      (∀ c : Fin 13, c.val < f.written →
        read (r.fp * (g ^ c.val * oout)) =
          some (cellsOfState (keccakF1600 (stateOfCells (fun c ↦ cells (c.castLE (by decide)))
            f.odd)) f.outOdd c)) ∧
      r' = r.next := by
  simp [executeWith, guard, Option.bind_eq_some_iff, keccakInput, hp, hv] at h
  obtain ⟨cells, hc, _, ⟨_, _, rfl⟩, hw, rfl⟩ := h
  exact ⟨cells, readCells_sound hc, hw, rfl⟩

theorem nonjump_next {i : LeanIsaInstruction} (hi : i.opcode ≠ .jump)
    (h : executeWith read r i = some r') : r' = r.next := by
  cases i with
  | jump => simp [LeanIsaInstruction.opcode] at hi
  | keccak om otail ob8 ocap oout ox f =>
    simp only [executeWith, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨_, _, _, _, h⟩ := h
    split at h
    · simp [guard, Option.bind_eq_some_iff] at h
      exact h.choose_spec.2.2.symm
    · simp [guard, Option.bind_eq_some_iff] at h
      exact h.2.symm
  | _ => simp [executeWith, guard, Option.bind_eq_some_iff] at h <;> grind

end RowZVm

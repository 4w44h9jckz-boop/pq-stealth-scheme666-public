import RowZVm.Program
import RowZVm.Exec

/-! A run of the claim program to its final state executes its slots `0` to `30` in order, once
each: no slot jumps, and the final `pc` is slot `31`'s. -/

namespace RowZVm

open LeanVM.Parameters LeanVM.Semantics LeanVM.Guest.Data

theorem lane_a : ∀ i : Fin 32, (a i.val).lane = (1 : UInt64) <<< i.val.toUInt64 := by
  decide +kernel

theorem a_inj {i j : Nat} (hi : i < 32) (hj : j < 32) (h : a i = a j) : i = j := by
  have h' := congrArg K.lane h
  rw [lane_a ⟨i, hi⟩, lane_a ⟨j, hj⟩] at h'
  have key : ∀ i j : Fin 32, (1 : UInt64) <<< i.val.toUInt64 = 1 <<< j.val.toUInt64 → i = j := by
    decide +kernel
  exact congrArg Fin.val (key ⟨i, hi⟩ ⟨j, hj⟩ h')

theorem g_mul_a : ∀ i : Fin 31, g * a i.val = a (i.val + 1) := by decide +kernel

theorem a_zero : a 0 = 1 := by decide +kernel

theorem final_eq : Registers.final program = ⟨a 31, 1⟩ := rfl

theorem opcode_ne : ∀ i : Fin 31, (instructions[i.val]).opcode ≠ .jump := by decide

theorem fetch_a (j : Nat) (hj : j < 32) : program.fetch (a j) = some instructions[j] := by
  unfold LeanIsaProgram.fetch addressIndex?
  have hex : ∃ i : Fin (2 ^ program.logSize), a j = addressOfIndex i := ⟨⟨j, hj⟩, rfl⟩
  rw [dite_eq_left hex]
  have hc := Classical.choose_spec hex
  have hv : (Classical.choose hex).val = j :=
    a_inj (Classical.choose hex).isLt hj hc.symm
  simp only [Option.map_some]
  congr 1
  show instructions[(Classical.choose hex).val] = instructions[j]
  simp only [hv]

/-- From slot `j`, a run that reaches the final state executes every slot from `j` to `30`. -/
theorem run_exec {κ : Nat} (mem : MemoryImage κ) :
    ∀ n j, j < 32 → run program mem n ⟨a j, 1⟩ = some (Registers.final program) →
      ∀ i, j ≤ i → (hi : i < 31) → ∃ r', execute mem ⟨a i, 1⟩ instructions[i] = some r' := by
  intro n
  induction n with
  | zero =>
    intro j hj h i hji hi
    rw [final_eq] at h
    simp only [run, Option.some.injEq, Registers.mk.injEq] at h
    have : j = 31 := a_inj hj (by decide) h.1
    omega
  | succ n ih =>
    intro j hj h i hji hi
    simp only [run] at h
    split at h
    · simp at h
    · rename_i hne
      have hj31 : j < 31 := by
        rcases Nat.lt_or_ge j 31 with h' | h'
        · exact h'
        · exfalso; apply hne; rw [final_eq, show j = 31 by omega]
      simp only [step, fetch_a j hj, Option.bind_eq_bind, Option.bind_some] at h
      obtain ⟨r', hr', hrun⟩ := Option.bind_eq_some_iff.mp h
      have hnext := nonjump_next (opcode_ne ⟨j, hj31⟩) hr'
      rcases Nat.eq_or_lt_of_le hji with rfl | hlt
      · exact ⟨r', hr'⟩
      · rw [hnext] at hrun
        simp only [Registers.next, g_mul_a ⟨j, hj31⟩] at hrun
        exact ih (j + 1) (by omega) hrun i (by omega) hi

/-- A valid run executes slots `0` to `30`. -/
theorem run_exec_initial {κ : Nat} (mem : MemoryImage κ) (n : Nat)
    (h : run program mem n Registers.initial = some (Registers.final program)) (i : Nat)
    (hi : i < 31) : ∃ r', execute mem ⟨a i, 1⟩ instructions[i] = some r' := by
  have h0 : Registers.initial = ⟨a 0, 1⟩ := by rw [a_zero]; rfl
  rw [h0] at h
  exact run_exec mem n 0 (by decide) h i (Nat.zero_le i) hi

end RowZVm

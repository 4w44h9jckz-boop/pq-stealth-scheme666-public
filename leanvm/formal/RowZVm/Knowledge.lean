import RowZVm.Sound

/-! # Knowledge soundness of the claim

`sound` composed with leanVM's knowledge soundness (`LeanVM.KnowledgeSoundness`, which leanVM's
`Proofs/lean_vm/LeanVM.lean` proves for its extractor program as `LeanVM.theorems_hold`): an
adversary of at most `Q` permutation queries gets a proof of the claim program on a public input
accepted while the extracted memory holds no witness of the Row Z relation on the input's digest
with probability at most `knowledgeSoundnessBound Q`, the same bound. -/

namespace RowZVm

open LeanVM LeanVM.Semantics

theorem sum_ofFn_le : ∀ {m : Nat} (f g : Fin m → Rat), (∀ i, f i ≤ g i) →
    (List.ofFn f).sum ≤ (List.ofFn g).sum
  | 0, _, _, _ => by simp only [List.ofFn_zero]; exact Rat.le_refl
  | m + 1, f, g, h => by
    simp only [List.ofFn_succ, List.sum_cons]
    exact Rat.le_trans (Rat.add_le_add_right.mpr (h 0))
      (Rat.add_le_add_left.mpr (sum_ofFn_le _ _ fun i ↦ h i.succ))

/-- The probability of an event is at most that of a larger event. -/
theorem Pr_mono {α : Type} (c : Rpm.Coins α) {p q : α → Prop} (h : ∀ a, p a → q a) :
    Rpm.Pr c p ≤ Rpm.Pr c q := by
  induction c with
  | pure a =>
    simp only [Rpm.Pr]
    by_cases hp : p a
    · simp [hp, h a hp]
    · simp only [hp, ite_false]
      split <;> decide
  | query n k ih =>
    simp only [Rpm.Pr]
    rw [Rat.div_def, Rat.div_def]
    have hpos : (0 : Rat) < (n : Rat) + 1 := by
      rw [show (n : Rat) + 1 = ((n + 1 : Nat) : Rat) by simp]
      exact Rat.natCast_pos.mpr (Nat.succ_pos n)
    exact Rat.mul_le_mul_of_nonneg_right (sum_ofFn_le _ _ ih)
      (Rat.le_of_lt (Rat.inv_pos.mpr hpos))

/-- **The adversary breaks the claim**: the verifier accepts its proof of the claim program on its
public input, and the extractor's execution, if any, holds no witness of the Row Z relation on the
input's digest. -/
def BreaksClaim (extractor : StraightLineExtractor) (outcome : ExperimentOutcome) : Prop :=
  outcome.accepted ∧ outcome.program = program ∧
    ¬ ∃ execution, extractor outcome.program outcome.input outcome.transcript outcome.proof =
        some execution ∧
      Relation (publicInputDigest outcome.input) (witnessOf execution.memory)

theorem breaksKnowledgeSoundness_of_breaksClaim {extractor : StraightLineExtractor}
    {outcome : ExperimentOutcome} (h : BreaksClaim extractor outcome) :
    BreaksKnowledgeSoundness extractor outcome := by
  obtain ⟨prog, input, proof, accepted, transcript⟩ := outcome
  obtain ⟨hacc, hprog, hno⟩ := h
  refine ⟨hacc, ?_⟩
  rintro ⟨execution, hex, hvalid⟩
  simp only at hprog
  subst hprog
  exact hno ⟨execution, hex, sound input execution hvalid⟩

/-- **Knowledge soundness of the claim program**, from leanVM's: with the extractor of a
knowledge-sound leanVM, the claim is broken with probability at most `knowledgeSoundnessBound Q`.
-/
theorem knowledgeSound {extractor : StraightLineExtractor} (hks : KnowledgeSoundness extractor)
    (adversary : RandomPermutationAdversary) (Q : Nat)
    (hQ : adversary.QueryCostAtMost Rpm.permutationCallCost Q) :
    Rpm.Pr (Rpm.run (knowledgeSoundnessExperiment adversary)) (BreaksClaim extractor) ≤
      knowledgeSoundnessBound Q :=
  Rat.le_trans (Pr_mono _ fun _ ↦ breaksKnowledgeSoundness_of_breaksClaim) (hks adversary Q hQ)

end RowZVm

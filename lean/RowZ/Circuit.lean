import Clean.Gadgets.Keccak.Permutation
import RowZ.Spec
import Mathlib.Tactic.IntervalCases

/-!
# Row Z: the claim circuit

A Clean circuit for the claim relation of `spec/ERC-SSSS-pq-spending.md` §4.3:

```
public:   acct_commit (32 bytes)
private:  msk, ss     (32 bytes each)
relation: acct_commit = keccak256(dsAcct ‖ keccak256(dsC ‖ msk) ‖ ss)
```

Each hash is one Keccak block (the messages are 64 and 96 bytes). From the zero state,
absorbing one block is placing its 17 rate lanes in the state, so the circuit is two calls of
Clean's verified `Permutation` gadget. The message bytes and the Keccak padding are wired into
the lanes' 8-bit limbs, the private inputs are range-checked as bytes, and the output is
checked for equality.

**Why not Clean's `AbsorbBlock`.** It XORs block lane `i` into state index `i`, for `i < 17`.
Clean's permutation indexes the state column-major (`5 * x + y`), and the byte stream's lane
`k` is `(x, y) = (k % 5, k / 5)`, so rate lane `k` belongs at `5 * (k % 5) + k / 5`. Indices
0–16 are not the rate lanes (index 4 is lane `(0, 4)`, a capacity lane), so no ordering of the
block helps. Clean's own `keccak256Bytes` does the mapping; `AbsorbBlock` and its spec
`absorbBlock` do not, so they are not Ethereum's keccak256 sponge.
`RowZ/Bridge.lean` shows the difference on the vectors.

**What is proved.** `soundness` and `completeness` hold for every prime `p > 2^16 + 2^8`
against `Spec`, which states the relation with `keccakOneBlock`: Clean's Keccak-f[1600] spec on
the padded block placed in the zero state. That `keccakOneBlock ds data` is keccak256 of
`ds ‖ data` is checked on the vectors in `RowZ/Bridge.lean`, not proved in general.

This is the verification layer of PLAN Q-C, path 1: the production prover is a leanVM program
written against the same `Spec`. Zero knowledge is the proof system's property, not this file's.
-/

namespace RowZ.Circuit
set_option linter.unusedSectionVars false
open Clean Specs.Keccak256 Gadgets.Keccak256
variable {p : ℕ} [Fact p.Prime] [p_large_enough : Fact (p > 2^16 + 2^8)]

instance : Fact (p > 512) := .mk (by linarith [p_large_enough.elim])

/-! ## Message layout, generic in the element type -/

/-- Domain separators as byte values: the labels, zero-padded to 32 bytes. -/
def dsCNat : List ℕ := [112, 113, 115, 97, 112, 47, 115, 112, 101, 110, 100, 47, 122, 107, 45, 99, 47, 118, 49,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
def dsAcctNat : List ℕ := [112, 113, 115, 97, 112, 47, 115, 112, 101, 110, 100, 47, 122, 107, 45, 97, 99, 99, 116, 47,
  118, 49, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

theorem dsCNat_eq : dsCNat = dsC.toList.map UInt8.toNat := by native_decide
theorem dsAcctNat_eq : dsAcctNat = dsAcct.toList.map UInt8.toNat := by native_decide

/-- Byte `i` of the single padded block `ds ‖ data ‖ 0x01 ‖ 0x00… ‖ 0x80` (rate 136 bytes),
with `const` embedding a constant byte. Assumes `ds.length + n < 135`. -/
def blockByte {α : Type} {n : ℕ} (const : ℕ → α) (ds : List ℕ) (data : Vector α n) (i : ℕ) : α :=
  if i < ds.length then const (ds.getD i 0)
  else if h : i - ds.length < n then data[i - ds.length]
  else if i = ds.length + n then const 0x01
  else if i = 135 then const 0x80
  else const 0

/-- The 17 rate lanes of a block, each a little-endian `U64` of eight bytes. -/
def lanes {α : Type} (byte : ℕ → α) : Vector (U64 α) RATE :=
  Vector.ofFn fun k => U64.mk (byte (8 * k)) (byte (8 * k + 1)) (byte (8 * k + 2)) (byte (8 * k + 3))
    (byte (8 * k + 4)) (byte (8 * k + 5)) (byte (8 * k + 6)) (byte (8 * k + 7))

/-- The state after absorbing one block into the zero state: rate lane `k` at column-major
index `5 * (k % 5) + k / 5`, every other lane `zero`. -/
def placeLanes {α : Type} (zero : α) (l : Vector α RATE) : Vector α 25 :=
  Vector.ofFn fun i =>
    if h : i.val / 5 + 5 * (i.val % 5) < RATE then l[i.val / 5 + 5 * (i.val % 5)] else zero

/-- The 32 digest bytes: the first four lanes of the byte stream are state lanes 0, 5, 10, 15
(Clean's state is column-major). -/
def digestLimbs {α : Type} (st : Vector (U64 α) 25) : Vector α 32 :=
  Vector.ofFn fun i => (st[5 * (i.val / 8)]'(by omega)).toLimbs[i.val % 8]'(by omega)

/-! ## The relation over natural numbers -/

/-- The 17 lane values of a byte stream. -/
def laneValues (byte : ℕ → ℕ) : Vector ℕ RATE := (lanes byte).map U64.valueNat

/-- The 32 digest bytes of a state given as lane values. -/
def digestBytes (st : Vector ℕ 25) : Vector ℕ 32 :=
  Vector.ofFn fun i => (st[5 * (i.val / 8)]'(by omega) / 256 ^ (i.val % 8)) % 256

/-- keccak256 of `ds ‖ data` for a message shorter than one block, as Clean's permutation
spec computes it. -/
def keccakOneBlock {n : ℕ} (ds : List ℕ) (data : Vector ℕ n) : Vector ℕ 32 :=
  digestBytes (keccakPermutation (placeLanes 0 (laneValues (blockByte id ds data))))

def commitmentNat (msk : Vector ℕ 32) : Vector ℕ 32 := keccakOneBlock dsCNat msk
def acctCommitNat (c ss : Vector ℕ 32) : Vector ℕ 32 := keccakOneBlock dsAcctNat (c ++ ss)

/-! ## The circuit -/

@[reducible] def Bytes32 := fields 32

structure Inputs (F : Type) where
  /-- public: the account's commitment -/
  acct : Bytes32 F
  /-- private: the receiver's master secret -/
  msk : Bytes32 F
  /-- private: the payment secret -/
  ss : Bytes32 F
deriving ProvableStruct

/-- A constant byte as an expression. -/
def constByte (b : ℕ) : Expression (F p) := Expression.const (b : F p)

def zeroLane : U64 (Expression (F p)) := U64.mk 0 0 0 0 0 0 0 0

def main (input : Var Inputs (F p)) : Circuit (F p) Unit := do
  -- the private inputs are bytes
  Circuit.forEach input.msk fun b => lookup Gadgets.ByteTable b
  Circuit.forEach input.ss fun b => lookup Gadgets.ByteTable b
  -- C = keccak256(dsC ‖ msk)
  let s1 ← Permutation.circuit (placeLanes zeroLane (lanes (blockByte constByte dsCNat input.msk)))
  -- acct_commit = keccak256(dsAcct ‖ C ‖ ss)
  let s2 ← Permutation.circuit
    (placeLanes zeroLane (lanes (blockByte constByte dsAcctNat (digestLimbs s1 ++ input.ss))))
  assertEquals (M := Bytes32) (digestLimbs s2) input.acct

instance elaborated : ElaboratedCircuit (F p) Inputs unit main := by
  elaborate_circuit

def Spec (input : Inputs (F p)) : Prop :=
  (∀ i : Fin 32, input.msk[i].val < 256 ∧ input.ss[i].val < 256) ∧
  input.acct.map ZMod.val =
    acctCommitNat (commitmentNat (input.msk.map ZMod.val)) (input.ss.map ZMod.val)

/-! ## Lemmas: the byte layout under evaluation -/

/-- A field element below 256 read as a byte. -/
lemma val_natCast_byte {b : ℕ} (hb : b < 256) : ((b : F p)).val = b := by
  have : (p > 2^16 + 2^8) := p_large_enough.elim
  rw [ZMod.val_natCast_of_lt (by omega)]

lemma eval_lanes (env : Environment (F p)) (b : ℕ → Expression (F p)) :
    eval env (lanes b : Var KeccakBlock (F p)) = lanes (fun i => Expression.eval env (b i)) := by
  rw [ProvableType.Clean.eval_vector]
  ext k hk : 1
  simp only [lanes, Vector.getElem_map, Vector.getElem_ofFn, U64.eval_of_literal]

lemma eval_placeLanes (env : Environment (F p)) (l : Var KeccakBlock (F p)) :
    eval env (placeLanes zeroLane l : Var KeccakState (F p)) =
      placeLanes (U64.mk 0 0 0 0 0 0 0 0) (eval env l) := by
  rw [ProvableType.Clean.eval_vector, ProvableType.Clean.eval_vector]
  ext i hi : 1
  simp only [placeLanes, Vector.getElem_map, Vector.getElem_ofFn]
  split
  · rfl
  · simp only [zeroLane, U64.eval_of_literal]
    rfl

lemma eval_placeLanes_lanes (env : Environment (F p)) (b : ℕ → Expression (F p)) :
    eval env (placeLanes zeroLane (lanes b) : Var KeccakState (F p)) =
      placeLanes (U64.mk 0 0 0 0 0 0 0 0) (lanes (fun i => Expression.eval env (b i))) := by
  rw [eval_placeLanes]
  congr 1
  exact eval_lanes env b

lemma placeLanes_normalized (fb : ℕ → F p) (h : ∀ i, (fb i).val < 256) :
    KeccakState.Normalized (placeLanes (U64.mk 0 0 0 0 0 0 0 0) (lanes fb)) := by
  intro i
  simp only [placeLanes, lanes, Vector.getElem_ofFn]
  split
  · simp only [U64.Normalized, h, and_self]
  · simp [U64.Normalized, ZMod.val_zero]

lemma placeLanes_value (fb : ℕ → F p) :
    KeccakState.value (placeLanes (U64.mk 0 0 0 0 0 0 0 0) (lanes fb)) =
      placeLanes 0 (laneValues (fun i => (fb i).val)) := by
  ext i hi
  simp only [KeccakState.value, placeLanes, laneValues, lanes, Vector.getElem_map, Vector.getElem_ofFn]
  split
  · simp only [U64.value, U64.valueNat]
  · simp [U64.value, ZMod.val_zero]

lemma eval_blockByte (env : Environment (F p)) {n : ℕ} (ds : List ℕ) (data : Vector (Expression (F p)) n)
    (i : ℕ) :
    Expression.eval env (blockByte constByte ds data i) =
      blockByte (fun b => (b : F p)) ds (data.map (Expression.eval env)) i := by
  unfold blockByte
  split_ifs <;> simp [constByte, Expression.eval]

lemma val_blockByte {n : ℕ} (ds : List ℕ) (hds : ∀ x ∈ ds, x < 256) (data : Vector (F p) n)
    (h : ∀ j (hj : j < n), data[j].val < 256) (i : ℕ) :
    (blockByte (fun b => (b : F p)) ds data i).val = blockByte id ds (data.map ZMod.val) i ∧
    (blockByte (fun b => (b : F p)) ds data i).val < 256 := by
  have hget : ds.getD i 0 < 256 := by
    rw [List.getD_eq_getElem?_getD]
    cases hx : ds[i]? with
    | none => simp
    | some x => exact hds x (List.mem_of_getElem? hx)
  unfold blockByte
  split_ifs with h1 h2
  · rw [val_natCast_byte hget]
    exact ⟨rfl, hget⟩
  · simp [Vector.getElem_map, h]
  · rw [val_natCast_byte (show 0x01 < 256 by decide)]
    exact ⟨rfl, by decide⟩
  · rw [val_natCast_byte (show 0x80 < 256 by decide)]
    exact ⟨rfl, by decide⟩
  · rw [val_natCast_byte (show 0 < 256 by decide)]
    exact ⟨rfl, by decide⟩

/-- The limbs of a normalized `U64` are the base-256 digits of its value. -/
lemma U64.limb_val {x : U64 (F p)} (hx : x.Normalized) (j : ℕ) (hj : j < 8) :
    (x.toLimbs[j]'hj).val = (x.value / 256 ^ j) % 256 := by
  rcases x with ⟨x0, x1, x2, x3, x4, x5, x6, x7⟩
  simp only [U64.Normalized] at hx
  obtain ⟨h0, h1, h2, h3, h4, h5, h6, h7⟩ := hx
  simp only [U64.value]
  interval_cases j <;> simp [U64.toLimbs, toElements] <;> omega

lemma digestLimbs_val (S : KeccakState (F p)) (hS : S.Normalized) :
    (digestLimbs S).map ZMod.val = digestBytes S.value ∧
    ∀ (i : ℕ) (hi : i < 32), ((digestLimbs S)[i]).val < 256 := by
  constructor
  · ext i hi
    simp only [digestLimbs, digestBytes, KeccakState.value, Vector.getElem_map, Vector.getElem_ofFn]
    exact U64.limb_val (hS ⟨5 * (i / 8), by omega⟩) (i % 8) (by omega)
  · intro i hi
    simp only [digestLimbs, Vector.getElem_ofFn]
    rw [U64.limb_val (hS ⟨5 * (i / 8), by omega⟩) (i % 8) (by omega)]
    exact Nat.mod_lt _ (by norm_num)

lemma eval_digestLimbs (env : Environment (F p)) (S : Var KeccakState (F p)) :
    eval env (digestLimbs S : Var Bytes32 (F p)) = digestLimbs (eval env S) := by
  rw [ProvableType.Clean.eval_fields]
  ext i hi
  simp only [digestLimbs, Vector.getElem_map, Vector.getElem_ofFn]
  rw [U64.ByteVector.getElem_eval_toLimbs, ProvableType.Clean.getElem_eval_vector]

/-- One absorbed block: if the permutation gadget's spec holds for the placed block, the digest
limbs of the output state are bytes and equal `keccakOneBlock` of the data. -/
lemma block_step {n : ℕ} (ds : List ℕ) (hds : ∀ x ∈ ds, x < 256) (data : Vector (F p) n)
    (hdata : ∀ j (hj : j < n), data[j].val < 256) (S : KeccakState (F p))
    (h : KeccakState.Normalized
        (placeLanes (U64.mk 0 0 0 0 0 0 0 0) (lanes (blockByte (fun b => (b : F p)) ds data))) →
      S.Normalized ∧ S.value =
        keccakPermutation (KeccakState.value (placeLanes (U64.mk 0 0 0 0 0 0 0 0)
          (lanes (blockByte (fun b => (b : F p)) ds data))))) :
    (digestLimbs S).map ZMod.val = keccakOneBlock ds (data.map ZMod.val) ∧
    ∀ (i : ℕ) (hi : i < 32), ((digestLimbs S)[i]).val < 256 := by
  obtain ⟨hn, hv⟩ := h (placeLanes_normalized _ fun i => (val_blockByte ds hds data hdata i).2)
  refine ⟨?_, (digestLimbs_val S hn).2⟩
  have hb : (fun i => (blockByte (fun b => (b : F p)) ds data i).val) =
      blockByte id ds (data.map ZMod.val) := funext fun i => (val_blockByte ds hds data hdata i).1
  rw [(digestLimbs_val S hn).1, hv, placeLanes_value, hb]
  rfl

lemma eval_blockByte' (env : Environment (F p)) {n : ℕ} (ds : List ℕ) (data : Vector (Expression (F p)) n)
    (i : ℕ) :
    Expression.eval env (blockByte constByte ds data i) =
      blockByte (fun b => (b : F p)) ds (eval env (data : Var (fields n) (F p))) i := by
  rw [eval_blockByte, ProvableType.Clean.eval_fields]

lemma eval_fields_append (env : Environment (F p)) {n m : ℕ} (a : Vector (Expression (F p)) n)
    (b : Vector (Expression (F p)) m) :
    eval env (a ++ b : Var (fields (n + m)) (F p)) = eval env a ++ eval env b := by
  simp only [ProvableType.Clean.eval_fields, Vector.map_append]

theorem dsCNat_bytes : ∀ x ∈ dsCNat, x < 256 := by decide
theorem dsAcctNat_bytes : ∀ x ∈ dsAcctNat, x < 256 := by decide

theorem soundness : FormalAssertion.Soundness (F p) main (fun _ => True) Spec := by
  circuit_proof_start [Permutation.circuit, Permutation.Spec, Permutation.Assumptions]
  obtain ⟨h_acct_in, h_msk_in, h_ss_in⟩ := h_input
  obtain ⟨h_msk, h_ss, h_p1, h_p2, h_out⟩ := h_holds
  generalize Permutation.stateVar (i₀ + 32 * 0 + 32 * 0 + 30912) 23 = s2 at h_p2 h_out
  generalize Permutation.stateVar (i₀ + 32 * 0 + 32 * 0) 23 = s1 at h_p1 h_p2
  have hmsk : ∀ j (hj : j < 32), (input_msk[j]).val < 256 := fun j hj => h_msk ⟨j, hj⟩
  have hss : ∀ j (hj : j < 32), (input_ss[j]).val < 256 := fun j hj => h_ss ⟨j, hj⟩
  have hm : input_var_msk.map (Expression.eval env) = input_msk := by
    rw [← ProvableType.Clean.eval_fields]; exact h_msk_in
  have hs : input_var_ss.map (Expression.eval env) = input_ss := by
    rw [← ProvableType.Clean.eval_fields]; exact h_ss_in
  have hd1 : (digestLimbs s1).map (Expression.eval env) = digestLimbs (eval env s1) := by
    rw [← eval_digestLimbs, ProvableType.Clean.eval_fields]
  have hmap : (digestLimbs s1 ++ input_var_ss).map (Expression.eval env) =
      digestLimbs (eval env s1) ++ input_ss := by
    ext j hj
    simp only [Vector.getElem_map, Vector.getElem_append]
    split
    · rw [← hd1, Vector.getElem_map]
    · rw [← hs, Vector.getElem_map]
  simp only [eval_placeLanes_lanes, eval_blockByte, hm, hmap] at h_p1 h_p2
  obtain ⟨hc, hcb⟩ := block_step dsCNat dsCNat_bytes input_msk hmsk (eval env s1) h_p1
  have hdata : ∀ j (hj : j < 64), ((digestLimbs (eval env s1) ++ input_ss)[j]).val < 256 := by
    intro j hj
    rw [Vector.getElem_append]
    split
    · exact hcb j (by omega)
    · exact hss (j - 32) (by omega)
  obtain ⟨ha, -⟩ := block_step dsAcctNat dsAcctNat_bytes _ hdata (eval env s2) h_p2
  rw [eval_digestLimbs] at h_out
  refine ⟨fun i => ⟨hmsk i i.isLt, hss i i.isLt⟩, ?_⟩
  rw [← h_out, ha, Vector.map_append, hc, acctCommitNat, commitmentNat]

theorem completeness : FormalAssertion.Completeness (F p) main (fun _ => True) Spec := by
  circuit_proof_start [Permutation.circuit, Permutation.Spec, Permutation.Assumptions]
  obtain ⟨h_acct_in, h_msk_in, h_ss_in⟩ := h_input
  obtain ⟨h_bytes, h_acct⟩ := h_spec
  obtain ⟨h_p1, h_p2⟩ := h_env
  generalize Permutation.stateVar (i₀ + 32 * 0 + 32 * 0 + 30912) 23 = s2 at h_p2 ⊢
  generalize Permutation.stateVar (i₀ + 32 * 0 + 32 * 0) 23 = s1 at h_p1 h_p2 ⊢
  have hmsk : ∀ j (hj : j < 32), (input_msk[j]).val < 256 := fun j hj => (h_bytes ⟨j, hj⟩).1
  have hss : ∀ j (hj : j < 32), (input_ss[j]).val < 256 := fun j hj => (h_bytes ⟨j, hj⟩).2
  have hm : input_var_msk.map (Expression.eval env.toEnvironment) = input_msk := by
    rw [← ProvableType.Clean.eval_fields]; exact h_msk_in
  have hs : input_var_ss.map (Expression.eval env.toEnvironment) = input_ss := by
    rw [← ProvableType.Clean.eval_fields]; exact h_ss_in
  have hd1 : (digestLimbs s1).map (Expression.eval env.toEnvironment) =
      digestLimbs (eval env.toEnvironment s1) := by
    rw [← eval_digestLimbs, ProvableType.Clean.eval_fields]
  have hmap : (digestLimbs s1 ++ input_var_ss).map (Expression.eval env.toEnvironment) =
      digestLimbs (eval env.toEnvironment s1) ++ input_ss := by
    ext j hj
    simp only [Vector.getElem_map, Vector.getElem_append]
    split
    · rw [← hd1, Vector.getElem_map]
    · rw [← hs, Vector.getElem_map]
  simp only [eval_placeLanes_lanes, eval_blockByte, hm, hmap] at h_p1 h_p2 ⊢
  have hn1 := placeLanes_normalized _ fun i => (val_blockByte dsCNat dsCNat_bytes input_msk hmsk i).2
  obtain ⟨hc, hcb⟩ := block_step dsCNat dsCNat_bytes input_msk hmsk _ h_p1
  have hdata : ∀ j (hj : j < 64),
      ((digestLimbs (eval env.toEnvironment s1) ++ input_ss)[j]).val < 256 := by
    intro j hj
    rw [Vector.getElem_append]
    split
    · exact hcb j (by omega)
    · exact hss (j - 32) (by omega)
  have hn2 := placeLanes_normalized _ fun i => (val_blockByte dsAcctNat dsAcctNat_bytes _ hdata i).2
  obtain ⟨ha, -⟩ := block_step dsAcctNat dsAcctNat_bytes _ hdata _ h_p2
  refine ⟨fun i => hmsk i i.isLt, fun i => hss i i.isLt, hn1, hn2, ?_⟩
  have hv : (digestLimbs (eval env.toEnvironment s2)).map ZMod.val = input_acct.map ZMod.val := by
    rw [ha, Vector.map_append, hc, h_acct, acctCommitNat, commitmentNat]
  rw [eval_digestLimbs]
  ext i hi
  apply ZMod.val_injective
  have hi' := congrArg (·[i]) hv
  simp only [Vector.getElem_map] at hi'
  exact hi'

/-- The Row Z claim circuit, bundled with its proofs. -/
def circuit : FormalAssertion (F p) Inputs where
  name := "RowZ.claim"
  main
  elaborated := elaborated
  computableWitnesses := by
    computable_witnesses [eval_placeLanes_lanes, eval_blockByte', eval_fields_append, eval_digestLimbs]
  Spec
  soundness
  completeness

end RowZ.Circuit

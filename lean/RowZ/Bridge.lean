import RowZ.Circuit
import RowZ.Vectors

/-!
# Bridge: the circuit's lane-level spec against the byte-level spec

`RowZ.Circuit.Spec` is stated with `keccakOneBlock` (Clean's permutation spec on one padded block).
`RowZ.Spec` is stated with Clean's `keccak256Bytes`. These checks run both on every row of
`vectors/spending/vectors.json`. They are tests, not a proof: a general proof that
`keccakOneBlock ds data = keccak256Bytes (ds ++ data)` for short messages is still open.
-/

namespace RowZ.Bridge
open RowZ RowZ.Circuit RowZ.Vectors

def toNatVec (b : Bytes) : Vector ℕ 32 := Vector.ofFn fun i => (b.getD i.val 0).toNat
def ofNatVec (v : Vector ℕ 32) : Bytes := v.toArray.map Nat.toUInt8

theorem row0_commitment : ofNatVec (commitmentNat (toNatVec row0_msk)) = commitment row0_msk := by native_decide
theorem row0_acct : ofNatVec (acctCommitNat (toNatVec row0_c) (toNatVec row0_ss)) = row0_acct := by native_decide
theorem row1_commitment : ofNatVec (commitmentNat (toNatVec row1_msk)) = commitment row1_msk := by native_decide
theorem row1_acct : ofNatVec (acctCommitNat (toNatVec row1_c) (toNatVec row1_ss)) = row1_acct := by native_decide
theorem row2_commitment : ofNatVec (commitmentNat (toNatVec row2_msk)) = commitment row2_msk := by native_decide
theorem row2_acct : ofNatVec (acctCommitNat (toNatVec row2_c) (toNatVec row2_ss)) = row2_acct := by native_decide
theorem row3_commitment : ofNatVec (commitmentNat (toNatVec row3_msk)) = commitment row3_msk := by native_decide
theorem row3_acct : ofNatVec (acctCommitNat (toNatVec row3_c) (toNatVec row3_ss)) = row3_acct := by native_decide

end RowZ.Bridge

namespace RowZ.Bridge
open RowZ.Circuit Specs.Keccak256

/-- The same single block absorbed Clean's `AbsorbBlock` way (lane `i` into state index `i`). -/
def absorbBlockWay (ds : List ℕ) (data : Vector ℕ 32) : Vector ℕ 32 :=
  digestBytes (absorbBlock initialState (laneValues (blockByte id ds data)))

/-- It is not keccak256: on `row-z-0`, it disagrees with `keccak256Bytes`. -/
theorem absorbBlock_is_not_keccak256 :
    ofNatVec (absorbBlockWay dsCNat (toNatVec Vectors.row0_msk)) ≠ commitment Vectors.row0_msk := by
  native_decide

end RowZ.Bridge

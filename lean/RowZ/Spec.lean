import Clean.Specs.Keccak256

/-!
# Row Z: the claim relation, at the byte level

`spec/ERC-SSSS-pq-spending.md` §4, written over Clean's executable Keccak-256
(`Specs.Keccak256.keccak256Bytes`, Ethereum's keccak256 with the `0x01` padding):

```
C            = keccak256("pqsap/spend/zk-c/v1"     ‖ msk)
acct_commit  = keccak256("pqsap/spend/zk-acct/v1"  ‖ C ‖ ss)
claim_digest = keccak256("pqsap/spend/zk-claim/v1" ‖ acct_commit ‖ sighash ‖ u32be(len pk) ‖ pk)
```

The claim proves knowledge of `(msk, ss)` such that `acct_commit` is the account's commitment.
`claim_digest` is the single public input under EIP-8288's leanSTARK route.
-/

namespace RowZ
open Specs.Keccak256

abbrev Bytes := Array UInt8

def dsC     : Bytes := "pqsap/spend/zk-c/v1".toUTF8.data
def dsAcct  : Bytes := "pqsap/spend/zk-acct/v1".toUTF8.data
def dsClaim : Bytes := "pqsap/spend/zk-claim/v1".toUTF8.data

/-- `u32be(n)`. -/
def u32be (n : Nat) : Bytes := #[(n >>> 24).toUInt8, (n >>> 16).toUInt8, (n >>> 8).toUInt8, n.toUInt8]

def keccak (msg : Bytes) : Bytes := (keccak256Bytes msg).toArray

/-- The receiver's `spend_pk`. -/
def commitment (msk : Bytes) : Bytes := keccak (dsC ++ msk)

/-- The account's commitment, from public `C` and the payment secret `ss`. -/
def acctCommit (c ss : Bytes) : Bytes := keccak (dsAcct ++ c ++ ss)

/-- The claim's public-input digest. -/
def claimDigest (acct sighash pk : Bytes) : Bytes :=
  keccak (dsClaim ++ acct ++ sighash ++ u32be pk.size ++ pk)

/-- The claim relation: the witness `(msk, ss)` opens the public `acct_commit`. -/
def Relation (acct msk ss : Bytes) : Prop :=
  msk.size = 32 ∧ ss.size = 32 ∧ acctCommit (commitment msk) ss = acct

/-- Message lengths. The relation's two hashes fit in one Keccak block each (at most 135 bytes,
so the `0x01` and `0x80` pad bytes fit), so the circuit absorbs exactly one block per hash.
`claim_digest` is not in the circuit. With 32-byte `sighash` and `pq_pk` it fits one block
too. With EIP-8141's 40-byte signing hash and 40-byte leanSPHINCS key it is 139 bytes: two
blocks. -/
theorem dsC_size : dsC.size = 19 := by decide
theorem dsAcct_size : dsAcct.size = 22 := by decide
theorem dsClaim_size : dsClaim.size = 23 := by decide
example : 19 + 32 ≤ 135 ∧ 22 + 32 + 32 ≤ 135 := by decide
example : 23 + 32 + 32 + 4 + 32 ≤ 135 ∧ 23 + 32 + 40 + 4 + 40 = 139 := by decide

end RowZ

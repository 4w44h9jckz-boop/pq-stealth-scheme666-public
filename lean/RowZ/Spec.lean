import Clean.Specs.Keccak256

/-!
# Row Z: the claim relation, at the byte level

`spec/ERC-SSSS-pq-spending.md` §4, written over Clean's executable Keccak-256
(`Specs.Keccak256.keccak256Bytes`, Ethereum's keccak256 with the `0x01` padding):

```
C            = keccak256(label("pqsap/spend/zk-c/v1")     ‖ msk)
acct_commit  = keccak256(label("pqsap/spend/zk-acct/v1")  ‖ C ‖ ss)
claim_digest = keccak256(label("pqsap/spend/zk-claim/v1") ‖ acct_commit
                         ‖ u64be(len sighash) ‖ u64be(len pk) ‖ sighash ‖ pk)
```

`label(s)` is the ASCII text zero-padded to 32 bytes (Solidity's `bytes32("...")`), so every
field starts on a 16-byte boundary, which is what a leanVM `KECCAK` reads (`leanvm/`).

The claim proves knowledge of `(msk, ss)` such that `acct_commit` is the account's commitment.
`claim_digest` is the single public input under EIP-8288's leanSTARK route.
-/

namespace RowZ
open Specs.Keccak256

abbrev Bytes := Array UInt8

/-- A label as a 32-byte word: the text's bytes, zero-padded. -/
def label (text : String) : Bytes := text.toUTF8.data ++ Array.replicate (32 - text.utf8ByteSize) 0

def dsC     : Bytes := label "pqsap/spend/zk-c/v1"
def dsAcct  : Bytes := label "pqsap/spend/zk-acct/v1"
def dsClaim : Bytes := label "pqsap/spend/zk-claim/v1"

/-- `u64be(n)`. -/
def u64be (n : Nat) : Bytes := (Array.range 8).map fun i => (n >>> (8 * (7 - i))).toUInt8

def keccak (msg : Bytes) : Bytes := (keccak256Bytes msg).toArray

/-- The receiver's `spend_pk`. -/
def commitment (msk : Bytes) : Bytes := keccak (dsC ++ msk)

/-- The account's commitment, from public `C` and the payment secret `ss`. -/
def acctCommit (c ss : Bytes) : Bytes := keccak (dsAcct ++ c ++ ss)

/-- The claim's public-input digest. -/
def claimDigest (acct sighash pk : Bytes) : Bytes :=
  keccak (dsClaim ++ acct ++ u64be sighash.size ++ u64be pk.size ++ sighash ++ pk)

/-- The claim relation: the witness `(msk, ss)` opens the public `acct_commit`. -/
def Relation (acct msk ss : Bytes) : Prop :=
  msk.size = 32 ∧ ss.size = 32 ∧ acctCommit (commitment msk) ss = acct

/-- Message lengths. The relation's two hashes fit in one Keccak block each (64 and 96 bytes, at
most 135, so the `0x01` and `0x80` pad bytes fit), so the circuit absorbs exactly one block per
hash. `claim_digest` is not in this circuit (it is in the leanVM program, `leanvm/`): with
32-byte `sighash` and `pq_pk` its message is 144 bytes, with EIP-8141's 40-byte signing hash
and 40-byte leanSPHINCS key 160 bytes, two blocks either way. -/
theorem dsC_size : dsC.size = 32 := by decide
theorem dsAcct_size : dsAcct.size = 32 := by decide
theorem dsClaim_size : dsClaim.size = 32 := by decide
example : 32 + 32 ≤ 135 ∧ 32 + 32 + 32 ≤ 135 := by decide
example : 32 + 32 + 16 + 32 + 32 = 144 ∧ 32 + 32 + 16 + 40 + 40 = 160 := by decide

end RowZ

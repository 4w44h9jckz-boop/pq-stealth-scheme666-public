import RowZVm.Bytes

/-! # The Row Z relation over leanVM's Keccak-256

`spec/ERC-SSSS-pq-spending.md` §4: `label(s)` is the ASCII text `s` zero-padded to 32 bytes,
`u64be(n)` eight big-endian bytes, and

* `C = keccak256(label("pqsap/spend/zk-c/v1") ‖ msk)`,
* `acct_commit = keccak256(label("pqsap/spend/zk-acct/v1") ‖ C ‖ ss)`,
* `claim_digest = keccak256(label("pqsap/spend/zk-claim/v1") ‖ acct_commit ‖ u64be(len sighash) ‖
  u64be(len pq_pk) ‖ sighash ‖ pq_pk)`.

The claim program's public input is `claim_digest`; its witness is `msk`, `ss`, `sighash` and
`pq_pk`, 32, 32, 40 and 40 bytes. The hash is `LeanVM.Protocol.KeccakHash.keccak256`, the
Keccak-256 of leanVM's own specification (Ethereum's padding), and a digest's bytes are
`digestBytes`, its four lanes little-endian: the 32 bytes Ethereum's `keccak256` returns. -/

namespace RowZVm

open LeanVM.Protocol LeanVM.Protocol.KeccakHash

def label (text : String) : List UInt8 :=
  text.toUTF8.toList ++ List.replicate (32 - text.utf8ByteSize) 0

def u64be (n : Nat) : List UInt8 := (List.range 8).map fun i ↦ (n >>> (8 * (7 - i))).toUInt8

def dsC : List UInt8 := label "pqsap/spend/zk-c/v1"
def dsAcct : List UInt8 := label "pqsap/spend/zk-acct/v1"
def dsClaim : List UInt8 := label "pqsap/spend/zk-claim/v1"

/-- `C`, the spending key's commitment. -/
def commitment (msk : List UInt8) : Digest256 := keccak256 (dsC ++ msk)

/-- `acct_commit`, the account's commitment. -/
def acctCommit (c : Digest256) (ss : List UInt8) : Digest256 :=
  keccak256 (dsAcct ++ digestBytes c ++ ss)

/-- `claim_digest`, the claim's public input. -/
def claimDigest (acct : Digest256) (sighash pk : List UInt8) : Digest256 :=
  keccak256 (dsClaim ++ digestBytes acct ++ u64be sighash.length ++ u64be pk.length ++ sighash ++ pk)

structure Witness where
  msk : List UInt8
  ss : List UInt8
  sighash : List UInt8
  pk : List UInt8

/-- **The Row Z relation** on the public digest `digest`: a 32-byte `msk` and `ss`, a 40-byte
`sighash` and `pq_pk`, whose claim digest is `digest`. -/
def Relation (digest : Digest256) (w : Witness) : Prop :=
  w.msk.length = 32 ∧ w.ss.length = 32 ∧ w.sighash.length = 40 ∧ w.pk.length = 40 ∧
    claimDigest (acctCommit (commitment w.msk) w.ss) w.sighash w.pk = digest

/-! ## The labels and lengths as words -/

/-- `label "pqsap/spend/zk-c/v1"`'s four words. -/
def wordsC : List UInt64 := [0x70732f7061737170, 0x632d6b7a2f646e65, 0x31762f, 0]
/-- `label "pqsap/spend/zk-acct/v1"`'s four words. -/
def wordsAcct : List UInt64 := [0x70732f7061737170, 0x612d6b7a2f646e65, 0x31762f746363, 0]
/-- `label "pqsap/spend/zk-claim/v1"`'s four words. -/
def wordsClaim : List UInt64 := [0x70732f7061737170, 0x632d6b7a2f646e65, 0x31762f6d69616c, 0]
/-- `u64be 40` as a word. -/
def word40 : UInt64 := 0x2800000000000000

theorem dsC_eq : dsC = wordsBytes wordsC := by decide +kernel
theorem dsAcct_eq : dsAcct = wordsBytes wordsAcct := by decide +kernel
theorem dsClaim_eq : dsClaim = wordsBytes wordsClaim := by decide +kernel
theorem u64be_40 : u64be 40 = wordsBytes [word40] := by decide +kernel

end RowZVm

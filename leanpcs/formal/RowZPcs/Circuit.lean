import Kc3Circuit.Defs

/-!
# Row Z's circuit, before `finish`

A transcription of `leanpcs/src/common.rs` (`keccak256_96`, `hashes`, `constant`) and of
`leanpcs/deployable/src/main.rs`'s `build` up to `finish`, on leanPCS's builder as its Lean
transcribes it (`Kc3Circuit.Builder`): `msk` and `ss` as `512` free bits, then

```text
C           = keccak256(label("pqsap/spend/zk-c/v1")    ‖ msk)    keccak256_64, 64 bytes
acct_commit = keccak256(label("pqsap/spend/zk-acct/v1") ‖ C ‖ ss) keccak256_96, 96 bytes
```

`Rows.lean` checks that these are the Rust's rows, one by one.
-/

namespace RowZPcs

open Kc3Circuit Kc3Circuit.Builder

/-- `label(s)`: the ASCII text zero-padded to 32 bytes (spec §4.1). -/
def label (text : String) : List UInt8 :=
  text.toUTF8.toList ++ List.replicate (32 - text.utf8ByteSize) 0

def dsC : List UInt8 := label "pqsap/spend/zk-c/v1"
def dsAcct : List UInt8 := label "pqsap/spend/zk-acct/v1"

/-- `constant`: bytes as constant wires, bit `i` the bit `i % 8` of byte `i / 8`. -/
def constant (bytes : List UInt8) : Array Src :=
  ((List.range (8 * bytes.length)).map fun i =>
    if (bytes.getD (i / 8) 0).toNat.testBit (i % 8) then Src.one else Src.zero).toArray

/-- `keccak256_96`: Keccak-256 of a 96-byte message in one block, its `768` bits in byte order and
low bit first; `0x01` at byte `96` (lane `12`, bit `0`) and `0x80` at byte `135` (lane `16`, bit
`63`); the digest's `256` bits likewise. -/
def keccak256_96 (message : Array Src) : BuildM (Array Src) := do
  let state : State := ((List.range 1600).map fun k =>
    if k < 768 then message.getD k .zero
    else if k = 64 * 12 then .one
    else if k = 64 * 16 + 63 then .one
    else .zero).toArray
  let out ← keccakF state
  pure ((List.range 256).map fun k => out.getD k .zero).toArray

/-- `hashes`: Row Z's two hashes on the wires of `msk` and `ss`; the wires of `C` and `acct_commit`. -/
def hashes (msk ss : Array Src) : BuildM (Array Src × Array Src) := do
  let c ← keccak256Block (constant dsC ++ msk)
  let acct ← keccak256_96 (constant dsAcct ++ c ++ ss)
  pure (c, acct)

/-- `build` before `finish`: `msk`'s `256` inputs, `ss`'s `256`, then the two hashes. -/
def build : BuildM (Array Src × Array Src) := do
  let msk ← freeBits 256
  let ss ← freeBits 256
  hashes msk ss

end RowZPcs

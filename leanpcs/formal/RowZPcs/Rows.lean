import RowZPcs.Finish

/-!
# Row Z's rows as bytes

The rows `build` makes from `11` on, its inputs, and the wires of `C` and `acct_commit`, as bytes
(`serialize`); `RowsMain.lean` hashes them, and the Rust (`leanpcs/deployable`) hashes its own the
same way. A source is a tag byte, `0` to `4` for zero, one, three, a row and a free cell, and a row's
number follows as four bytes, little-endian; an input is its row's number likewise.
`serializeUsed` lays out the finished circuit's used rows (`usedRows`), all of them, the same way.
-/

namespace RowZPcs

open Kc3Circuit

def u32le (n : Nat) : List UInt8 := (List.range 4).map fun i => (n >>> (8 * i)).toUInt8

def srcBytes : Src → List UInt8
  | .zero => [0]
  | .one => [1]
  | .three => [2]
  | .row r => 3 :: u32le r
  | .free => [4]

def serialize (b : Builder) (c acct : Array Src) : List UInt8 :=
  ((List.range' publicRows (b.rows.size - publicRows)).flatMap fun r =>
      let row := b.rows.getD r .idle
      srcBytes row.x ++ srcBytes row.y ++ srcBytes row.c) ++
    b.inputs.toList.flatMap u32le ++ c.toList.flatMap srcBytes ++ acct.toList.flatMap srcBytes

def serializeUsed (rows : Array Row) : List UInt8 :=
  rows.toList.flatMap fun row => srcBytes row.x ++ srcBytes row.y ++ srcBytes row.c

end RowZPcs

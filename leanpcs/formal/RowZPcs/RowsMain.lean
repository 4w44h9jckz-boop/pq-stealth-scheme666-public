import RowZPcs.Rows
import Statement.Fast.Keccak

/-!
`lake exe rowz-rows [file]`: runs `build`, prints its row and input counts and the Keccak-256 of
its rows (`serialize`), then the number of the finished circuit's used rows and their Keccak-256
(`serializeUsed usedRows`), and checks them against `file` (default `rows.txt`), which the Rust
writes (`cargo run --release -- --write-rows` in `leanpcs/deployable`).
-/

open RowZPcs Kc3Circuit LeanVM.Protocol

def hex (bytes : List UInt8) : String :=
  String.join (bytes.map fun b =>
    let s := (Nat.toDigits 16 b.toNat).asString
    if s.length < 2 then "0" ++ s else s)

def main (args : List String) : IO UInt32 := do
  let file := args.headD "rows.txt"
  let ((c, acct), b) := runBuild build Builder.new
  let digest := hex (KeccakHash.digestBytes (KeccakHash.keccak256 (serialize b c acct)))
  let used := usedRows
  let usedDigest := hex (KeccakHash.digestBytes (KeccakHash.keccak256 (serializeUsed used)))
  let ours := s!"rows {b.rows.size}\ninputs {b.inputs.size}\nkeccak256 {digest}\n" ++
    s!"used {used.size}\nkeccak256 {usedDigest}\n"
  IO.print ours
  let theirs ← IO.FS.readFile file
  if theirs == ours then
    IO.println s!"[ok] the rows of RowZPcs.build and RowZPcs.usedRows are the Rust's ({file})"
    return 0
  else
    IO.eprintln s!"[FAIL] the rows of RowZPcs.build or RowZPcs.usedRows differ from the Rust's ({file}):\n{theirs}"
    return 1

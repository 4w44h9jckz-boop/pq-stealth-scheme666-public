#!/usr/bin/env python3
"""Emit the Row Z claim as a hand-assembled leanISA program, for Rust and for Lean.

    gen_leanvm_claim.py            write leanvm/src/program.rs and leanvm/formal/RowZVm/Program.lean
    gen_leanvm_claim.py --check    exit 1 unless both files are current

One table below is the program. The Rust file feeds leanVM's prover (`leanvm/src/main.rs`); the
Lean file is the program the soundness proof is about (`leanvm/formal/RowZVm/Sound.lean`). Both
are written from the same list, so the program proved is the program run. After a change here,
`cargo run --release -- --write-bytecode` (from `leanvm/`) rewrites `RowZVm/Bytecode.lean`, leanVM's
encoding of the Rust program, which Lean proves is the Lean program's bytecode.

The program checks, with the public input the 32-byte `claim_digest` (memory cells 0 and 1):

    C            = keccak256(label("pqsap/spend/zk-c/v1")     ‖ msk)                       64 B
    acct_commit  = keccak256(label("pqsap/spend/zk-acct/v1")  ‖ C ‖ ss)                    96 B
    claim_digest = keccak256(label("pqsap/spend/zk-claim/v1") ‖ acct_commit
                             ‖ u64be(40) ‖ u64be(40) ‖ sighash ‖ pq_pk)                   160 B

for some msk, ss (32 bytes each), sighash and pq_pk (40 bytes each, EIP-8141's sizes). Every field
starts on a 16-byte boundary, so each message is a run of whole memory cells (two 64-bit lanes
each) and no instruction shifts bytes: four `KECCAK`s, four `XOR`s for the second block of the
claim digest, and `SET`s for the labels, the length word and the padding.

The witness (msk, ss, sighash ‖ pq_pk) is written by three hints at pc 0. The prover chooses those
cells; the `KECCAK` steps constrain them, and the last one writes its digest onto the public input.
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_RS = ROOT / "leanvm" / "src" / "program.rs"
OUT_LEAN = ROOT / "leanvm" / "formal" / "RowZVm" / "Program.lean"

SIGHASH_LEN = 40
PK_LEN = 40
LOG_SIZE = 5  # 2^5 instruction slots


def label32(text: bytes) -> bytes:
    assert len(text) <= 32
    return text + bytes(32 - len(text))


def le64(b: bytes) -> int:
    assert len(b) == 8
    return int.from_bytes(b, "little")


def cell_words(b: bytes) -> tuple[int, int, int]:
    """A 16-byte run as a memory word: two little-endian lanes in limbs 0 and 1."""
    assert len(b) == 16
    return (le64(b[:8]), le64(b[8:]), 0)


# ---- memory: cell names and their indices in main's frame (fp = g^0) ----

CELLS: dict[str, int] = {}


def cell(name: str, index: int) -> None:
    assert index not in CELLS.values() and name not in CELLS
    CELLS[name] = index


cell("PI0", 0)       # public input: claim_digest bytes 0..16
cell("PI1", 1)       # public input: claim_digest bytes 16..32
cell("SS0", 2)       # witness: ss (the tail of the acct_commit block starts here)
cell("SS1", 3)
cell("P0", 4)        # [1, 0, 0, 0, 0]: the 0x01 pad word, then a zero run
for i in range(1, 5):
    cell(f"P{i}", 4 + i)
cell("B8", 9)        # the 0x80 pad byte as lane 16 in limb 0 (a block's cell 8, even layout)
cell("B8ODD", 10)    # the 0x80 pad byte as lane 16 in limb 1 (cell 8, odd layout)
cell("DSC0", 11)
cell("DSC1", 12)
cell("MSK0", 13)     # witness: msk
cell("MSK1", 14)
cell("DSA0", 15)
cell("DSA1", 16)
cell("C0", 17)       # C, written by the first KECCAK
cell("C1", 18)
cell("A0", 19)       # acct_commit, written by the second
cell("A1", 20)
cell("DSK0", 21)
cell("DSK1", 22)
cell("LENS", 23)     # u64be(40) ‖ u64be(40)
cell("SH0", 24)      # witness: sighash ‖ pq_pk, 80 bytes, cells 24..28
cell("SH1", 25)
cell("M7", 26)
cell("M8", 27)
cell("M9", 28)
for i in range(13):
    cell(f"S{i}", 29 + i)  # the claim digest's state after its first block, odd layout
cell("X0", 42)       # the second block's message cells XORed into that state
cell("X1", 43)
cell("X2", 44)
cell("X8", 45)
MAIN_FRAME = 46

# ---- constants ----

DS_C = label32(b"pqsap/spend/zk-c/v1")
DS_ACCT = label32(b"pqsap/spend/zk-acct/v1")
DS_CLAIM = label32(b"pqsap/spend/zk-claim/v1")
LENGTHS = SIGHASH_LEN.to_bytes(8, "big") + PK_LEN.to_bytes(8, "big")
TOP = 1 << 63  # 0x80 in the top byte of a lane

assert 32 + 32 + 16 + SIGHASH_LEN + PK_LEN == 160, "the cell layout below is for 40-byte fields"

SETS: list[tuple[str, tuple[int, int, int]]] = [
    ("P0", (1, 0, 0)),
    ("P1", (0, 0, 0)),
    ("P2", (0, 0, 0)),
    ("P3", (0, 0, 0)),
    ("P4", (0, 0, 0)),
    ("B8", (TOP, 0, 0)),
    ("B8ODD", (0, TOP, 0)),
    ("DSC0", cell_words(DS_C[:16])),
    ("DSC1", cell_words(DS_C[16:])),
    ("DSA0", cell_words(DS_ACCT[:16])),
    ("DSA1", cell_words(DS_ACCT[16:])),
    ("DSK0", cell_words(DS_CLAIM[:16])),
    ("DSK1", cell_words(DS_CLAIM[16:])),
    ("LENS", cell_words(LENGTHS)),
]

# ---- the program ----
# ("set", cell, (c0, c1, c2)), ("xor", a, b, c): [c] = [a] + [b],
# ("keccak", m0..m3, tail, b8, cap, out, x0, x1, flags, comment)

ZERO_SLOT = "P1"  # cells P1, P2: a zero value slot
PROGRAM: list[tuple] = [("set", name, k) for name, k in SETS]
PROGRAM += [
    # C: cells DSC0 DSC1 MSK0 MSK1 | 01 0 0 0 | 80.. ; zero capacity. Writes C0, C1.
    ("keccak", ("DSC0", "DSC1", "MSK0", "MSK1"), "P0", "B8", "P1", "C0", (ZERO_SLOT, ZERO_SLOT),
     {"two"}, "C = keccak256(label_c ‖ msk), 64 bytes"),
    # acct_commit: DSA0 DSA1 C0 C1 | SS0 SS1 01 0 | 80.. . Writes A0, A1.
    ("keccak", ("DSA0", "DSA1", "C0", "C1"), "SS0", "B8", "P1", "A0", (ZERO_SLOT, ZERO_SLOT),
     {"two"}, "acct_commit = keccak256(label_acct ‖ C ‖ ss), 96 bytes"),
    # claim_digest, block 0 (bytes 0..136): DSK0 DSK1 A0 A1 | LENS SH0 SH1 M7 | M8 (lane 16 in
    # limb 0). Writes the state S0..S12 in the odd layout.
    ("keccak", ("DSK0", "DSK1", "A0", "A1"), "LENS", "M8", "P1", "S0", (ZERO_SLOT, ZERO_SLOT),
     {"state", "out_odd"}, "claim_digest, block 0 of 2"),
    # block 1 (bytes 136..160, then the padding) in the odd layout: message cells M8 (lane 0 in
    # limb 1), M9, then [01, 0], zeros, and [0, 80..]. Only four state cells change.
    ("xor", "S0", "M8", "X0"),
    ("xor", "S1", "M9", "X1"),
    ("xor", "S2", "P0", "X2"),
    ("xor", "S8", "B8ODD", "X8"),
    # Writes the digest onto the public input cells: a write-once equality with claim_digest.
    ("keccak", ("X0", "X1", "X2", "S3"), "S4", "X8", "S9", "PI0", (ZERO_SLOT, ZERO_SLOT),
     {"in_odd", "two"}, "claim_digest, block 1 of 2, onto the public input"),
]
N_CODE = len(PROGRAM)
N_SLOTS = 1 << LOG_SIZE
assert N_CODE < N_SLOTS
# Fill to the last slot with no-ops ([P1] = [P1] + [P1], zero), then the halt slot, which the
# machine never executes: it halts on reaching it in main's frame.
FILLER = ("xor", "P1", "P1", "P1")
PROGRAM += [FILLER] * (N_SLOTS - 1 - N_CODE)
PROGRAM += [("xor", "PI0", "PI0", "PI0")]  # halt slot, never executed
assert len(PROGRAM) == N_SLOTS

HINTS = [("msk", "MSK0", 2), ("ss", "SS0", 2), ("sighash_pk", "SH0", (SIGHASH_LEN + PK_LEN) // 16)]

# Lean names for the witness cells the proof reads.
WITNESS_DOC = "msk in cells 13, 14; ss in 2, 3; sighash ‖ pq_pk in 24..28"


def rs_flags(flags: set[str]) -> str:
    fields = ", ".join(f"{f}: true" for f in sorted(flags))
    return f"KeccakFlags {{ {fields}, ..KeccakFlags::default() }}"


def lean_flags(flags: set[str]) -> str:
    name = {"in_odd": "odd", "out_odd": "outOdd", "two": "two", "state": "state"}
    fields = ", ".join(f"{name[f]} := true" for f in sorted(flags, key=lambda f: name[f]))
    return "{ " + fields + " }"


def render_rs() -> str:
    c = CELLS
    out = [
        "// Generated by tools/gen_leanvm_claim.py. Do not edit.",
        "//! The Row Z claim program: leanISA instructions, its witness hints and its memory cells.",
        "",
        "use isa::{KeccakFlags, Op, RHint};",
        "use verifier::E;",
        "",
        f"/// Cells of `main`'s frame the program uses.",
        f"pub const MAIN_FRAME: u32 = {MAIN_FRAME};",
        f"/// The signing hash and key lengths the program is built for (EIP-8141's).",
        f"pub const SIGHASH_LEN: usize = {SIGHASH_LEN};",
        f"pub const PK_LEN: usize = {PK_LEN};",
        "",
        "/// The witness streams, each one entry of cells: (name, first cell, cell count).",
        "pub const STREAMS: [(&str, u32, u32); 3] = [",
    ]
    for name, at, n in HINTS:
        out.append(f'    ("{name}", {c[at]}, {n}),')
    out += [
        "];",
        "",
        "/// The witness hints, all at pc 0.",
        "pub fn hints() -> Vec<RHint> {",
        "    STREAMS",
        "        .iter()",
        "        .map(|&(name, base, len)| RHint::WitnessStack { name: name.into(), base, len })",
        "        .collect()",
        "}",
        "",
        f"/// The bytecode: {N_CODE} instructions, no-ops to slot {N_SLOTS - 2}, and the halt slot.",
        "#[rustfmt::skip]",
        "pub fn program() -> Vec<Op> {",
        "    vec![",
    ]
    for ins in PROGRAM:
        if ins[0] == "set":
            _, name, (k0, k1, k2) = ins
            out.append(f"        Op::Set {{ o: {c[name]}, k: E::new({k0:#x}, {k1:#x}, {k2:#x}) }}, // {name}")
        elif ins[0] == "xor":
            _, a, b, d = ins
            out.append(f"        Op::Xor {{ a: {c[a]}, b: {c[b]}, c: {c[d]} }}, // {d} = {a} + {b}")
        else:
            _, m, tail, b8, cap, o, x, flags, comment = ins
            ms = ", ".join(str(c[v]) for v in m)
            out.append(f"        // {comment}")
            out.append(
                f"        Op::Keccak {{ m: [{ms}], tail: {c[tail]}, b8: {c[b8]}, cap: {c[cap]}, out: {c[o]}, "
                f"x: [{c[x[0]]}, {c[x[1]]}], flags: {rs_flags(flags)} }},"
            )
    out += ["    ]", "}", ""]
    return "\n".join(out)


def render_lean() -> str:
    c = CELLS
    out = [
        "import Spec.LeanIsa",
        "",
        "/-! Generated by `tools/gen_leanvm_claim.py`, from the table that also writes",
        "`leanvm/src/program.rs`, the program leanVM's prover runs. Do not edit.",
        "",
        f"The Row Z claim program: {N_CODE} instructions, no-ops to slot {N_SLOTS - 2}, and the halt",
        f"slot. Operands name cells of `main`'s frame (`fp = g^0`). Witness: {WITNESS_DOC}. -/",
        "",
        "namespace RowZVm",
        "open LeanVM.Parameters LeanVM.Semantics LeanVM.Guest.Data",
        "",
        f"def instructions : Vector LeanIsaInstruction {N_SLOTS} := #v[",
    ]
    lines = []
    for ins in PROGRAM:
        if ins[0] == "set":
            _, name, (k0, k1, k2) = ins
            lines.append(f"  .setConstant (a {c[name]}) (k {k0:#x} {k1:#x} {k2:#x})")
        elif ins[0] == "xor":
            _, a_, b, d = ins
            lines.append(f"  .xor (a {c[a_]}) (a {c[b]}) (a {c[d]})")
        else:
            _, m, tail, b8, cap, o, x, flags, _comment = ins
            ms = " ".join(f"(a {c[v]})" for v in m)
            lines.append(
                f"  .keccak (quad {ms}) (a {c[tail]}) (a {c[b8]}) (a {c[cap]}) (a {c[o]})"
                f" (pair (a {c[x[0]]}) (a {c[x[1]]})) {lean_flags(flags)}"
            )
    out.append(",\n".join(lines) + "]")
    out += [
        "",
        "def program : LeanIsaProgram where",
        f"  logSize := {LOG_SIZE}",
        "  logSize_le := by decide",
        "  instructions := fun i => instructions[i]",
        "",
        "end RowZVm",
        "",
    ]
    return "\n".join(out)


def main(argv: list[str]) -> int:
    outputs = {OUT_RS: render_rs(), OUT_LEAN: render_lean()}
    if argv[1:] == ["--check"]:
        ok = True
        for path, text in outputs.items():
            good = path.is_file() and path.read_text(encoding="utf-8") == text
            ok &= good
            print(("OK: " if good else "FAIL: ") + str(path.relative_to(ROOT)) + (" is current" if good else " is stale"))
        return 0 if ok else 1
    for path, text in outputs.items():
        path.write_text(text, encoding="utf-8")
        print(f"wrote {path.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

#!/usr/bin/env python3
"""Authorisation-cost estimates with and without EIP-8288, from stated inputs only.

    cost_estimates.py            print the table that docs/cost.md embeds
    cost_estimates.py --check    exit 1 unless docs/cost.md contains exactly that table

Every output is an *estimate*: arithmetic on figures quoted from EIP-8141 and EIP-8288 (both
Draft, read on GitHub master 2026-12-22), the leanPCS draft EIP, and this repository's
prototype. Gas outside authorisation (base cost, the key install, transfers, pool state) is
not included. Ranges are [low, high].

EIP-8141 inputs (frame transactions, which every row uses):
- Calldata floor: FLOOR_GAS_PER_BYTE = 64 for every byte of every frame (EIP-7976's
  TOTAL_COST_FLOOR_PER_TOKEN * 4), except the proof of a protocol verifier defined by
  EIP-8141, at PROOF_FLOOR_GAS_PER_BYTE = 48. Gas used is max(standard, floor), so adding
  floor bytes to execution gas, as below, is an upper bound.
- SECP256K1_VERIFIER: 3,000 gas, a 65-byte proof.
- LEANSPHINCS_VERIFIER: 23,500 gas, a 6,772-byte signature (40-byte key and message).
  In the clear, a signature's bytes at the proof floor (325,056) exceed its execution, so the
  floor binds: the low end is the floor alone, the high end adds execution.
- A STARK verified by a contract is a contract verifier's proof: 64 per byte.

EIP-8288 inputs (quoted from the EIP):
- LEANSPHINCS_VERIFICATION_GAS = 3,000: frame execution charge per leanSPHINCS dependency.
- LEANSTARK_VERIFICATION_GAS = 30,000: frame execution charge per leanSTARK dependency.
- dependency_proof_gas = 30,000 per dependency triple, added to intrinsic gas. The formula
  uses LEANSTARK_VERIFICATION_GAS whatever the scheme. Read literally, a leanSPHINCS
  dependency pays 3,000 + 30,000. Read as a per-scheme charge, it pays 3,000 + 3,000. Both
  readings are carried as the range's ends.
- One dependency triple = 96 bytes of DEP_VERIFY frame data: 0 (floor not binding) to
  96 * 64 = 6,144 (floor binding).
- leanSTARK dependencies are reserved (invalid) in the draft. Row Z and the pools' rows
  assume they are enabled.
- A STARK is over 128 kB, up to 512 kB (Motivation).
- EIP-8288 still describes a 32-byte leanSPHINCS key; EIP-8141 now has 40 bytes. The triple
  is taken as 96 bytes, as EIP-8288 states.

leanPCS inputs (draft EIP, branch zk-with-basic-WHIR at f1c94d54, 2026-12-21; main's draft
of 2026-12-19 charged PCS_STATEMENT_GAS = 60,000 instead):
- PCS_GAS = 5,000 per leanPCS proof frame, in EIP-8288's dependency_proof_gas, whatever its
  number of PCS claims. A frame pays max(standard, floor), floor = 64 * len(data) + PCS_GAS.
- The openings never reach a transaction: the sender proves them client side and sends them in
  an EIP-8288 wrapper. leanPCS exists only with EIP-8288, so it has no in-the-clear column.
- leanPCS's own measurement (its AGENTS.md, "Numbers"): its zero-knowledge Keccak-256 Merkle
  membership (depth 32), one proof frame of 386 bytes, 29,704 gas (the floor binds).

This repository's measurements:
- leanvm/ proves the Row Z claim program with leanVM's prover (`cargo run --release`): the
  proof is 111,440 bytes at rate 1/16 and 190,792 at rate 1/2 (row 0; the other rows are
  within 3 kB at rate 1/2). It is not zero knowledge, and no EVM verifier for it exists, so the
  in-the-clear figure is its bytes at FLOOR alone.
- leanpcs/ proves the Row Z claim with leanPCS's zero-knowledge prover and runs its PIOP
  contract on revm (`cargo run --release`), in the membership example's layout: a proof frame
  of 386 bytes, PIOP execution 11,007 gas, standard 24,411-24,423, floor 29,704, which binds.
- leanpcs/deployable/ does the same in the deployable layout (a 52-byte key ROWZ_PIOP ||
  acct_commit, the 40-byte signing hash as message), on leanPCS patched (`./vendor.sh &&
  cargo run --release`): a proof frame of 382 bytes, PIOP execution 10,777 gas, standard
  23,781-23,793, floor 29,448, which binds. The table uses this figure.
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOC = ROOT / "docs" / "cost.md"

FLOOR = 64                      # EIP-8141 FLOOR_GAS_PER_BYTE, every frame byte
PROOF_FLOOR = 48                # EIP-8141 PROOF_FLOOR_GAS_PER_BYTE, protocol verifiers' proofs
TRIPLE = 96                     # bytes per dependency triple (EIP-8288)
SPHINCS_EXEC = 3_000
STARK_EXEC = 30_000
DEP_INTRINSIC = (3_000, 30_000)  # per-scheme reading, literal reading
ECDSA_PROOF = (3_000, 3_000 + 65 * PROOF_FLOOR)  # SECP256K1_VERIFIER; + 65 B proof at most

SIG_VERIFY = 23_500             # EIP-8141 LEANSPHINCS_VERIFIER
SIG_BYTES = 6_772               # EIP-8141 leanSPHINCS signature

# leanPCS proof frames (PCS_GAS = 5,000 included; the floor binds for both).
LEANPCS_ROW_Z_FRAME = 29_448    # measured, leanpcs/deployable/: 64 * 382 + 5,000
LEANPCS_POOL_FRAME = 29_704     # leanPCS's measurement of its membership example

STARK_BYTES = (128 * 1024, 512 * 1024)
LEANVM_CLAIM_BYTES = (111_440, 190_792)  # measured, leanvm/ (rates 1/16 and 1/2)


def add(*rs):
    return (sum(r[0] for r in rs), sum(r[1] for r in rs))


def sphincs_clear():
    # The floor binds (low end); adding execution gives the high end.
    return (SIG_BYTES * PROOF_FLOOR, SIG_BYTES * PROOF_FLOOR + SIG_VERIFY)


def sphincs_dep():
    return add((SPHINCS_EXEC, SPHINCS_EXEC), DEP_INTRINSIC, (0, TRIPLE * FLOOR))


def stark_dep():
    # Literal reading charges 30,000 execution + 30,000 intrinsic; low end assumes one charge.
    return add((STARK_EXEC, STARK_EXEC), (0, 30_000), (0, TRIPLE * FLOOR))


def stark_clear_calldata():
    return (STARK_BYTES[0] * FLOOR, STARK_BYTES[1] * FLOOR)


def leanvm_claim_calldata():
    return (LEANVM_CLAIM_BYTES[0] * FLOOR, LEANVM_CLAIM_BYTES[1] * FLOOR)


def fmt(r):
    lo, hi = r
    return f"{lo:,}" if lo == hi else f"{lo:,}–{hi:,}"


def rows():
    clear, dep, sdep = sphincs_clear(), sphincs_dep(), stark_dep()
    return [
        ("one leanSPHINCS signature", fmt(clear), fmt(dep)),
        ("Row M claim (ECDSA once + leanSPHINCS proof of possession)", fmt(add(ECDSA_PROOF, clear)), fmt(add(ECDSA_PROOF, dep))),
        ("Row M sweep or later spend (one leanSPHINCS signature)", fmt(clear), fmt(dep)),
        ("Row Z claim (claim STARK + leanSPHINCS proof of possession)",
         f"≥ {fmt(add(stark_clear_calldata(), clear))} (calldata only for the STARK; its verification is 'many millions')",
         fmt(add(sdep, dep))),
        ("Row Z claim, the measured leanVM proof (`leanvm/`, not zero knowledge) + leanSPHINCS proof of possession",
         f"≥ {fmt(add(leanvm_claim_calldata(), clear))} (calldata only; no EVM verifier exists)",
         fmt(add(sdep, dep))),
        ("Row Z claim via leanPCS, measured (`leanpcs/deployable/`, zero knowledge) + leanSPHINCS proof of possession",
         "— (leanPCS exists only with EIP-8288)",
         fmt(add((LEANPCS_ROW_Z_FRAME, LEANPCS_ROW_Z_FRAME), dep))),
        ("a pool's post-quantum proof (one STARK), proof part only",
         f"≥ {fmt(stark_clear_calldata())} (calldata only; verification 'many millions')",
         fmt(sdep)),
        ("a pool's post-quantum proof via leanPCS (leanPCS's Merkle membership, measured there), proof part only",
         "— (leanPCS exists only with EIP-8288)",
         fmt((LEANPCS_POOL_FRAME, LEANPCS_POOL_FRAME))),
    ]


def table() -> str:
    out = ["| authorisation component | EIP-8141, in the clear (estimate) | with EIP-8288 aggregation (estimate) |",
           "|---|---|---|"]
    out += [f"| {a} | {b} | {c} |" for a, b, c in rows()]
    return "\n".join(out) + "\n"


def main(argv):
    t = table()
    if argv[1:] == ["--check"]:
        if t in DOC.read_text(encoding="utf-8"):
            print("OK: docs/cost.md carries the current EIP-8288 table")
            return 0
        print("FAIL: docs/cost.md's EIP-8288 table differs from cost_estimates.py")
        return 1
    if argv[1:]:
        print(__doc__, file=sys.stderr)
        return 2
    sys.stdout.write(t)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

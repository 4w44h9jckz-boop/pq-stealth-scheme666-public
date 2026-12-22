#!/usr/bin/env python3
"""Generate the spending layer's conformance vectors, independently of `crates/`.

    gen_vectors.py            write vectors/spending/vectors.json
    gen_vectors.py --check    regenerate in memory and compare; exit 1 on any difference

Every value comes from the formulas in `spec/ERC-SSSS-pq-spending.md` and from
`tools/vecprim.py` (secp256k1 and keccak256 from the standards, shared unchanged with the
schemeId 3 tree), Python's `hashlib` (SHA-256, SHA3-256) and `hmac` (HKDF, RFC 5869). Nothing
here imports or runs the Rust code. `crates/spending/tests/vectors.rs` reads the file and
checks the Rust code against it.

Not covered, because no independent implementation is in the tree: the SLH-DSA stand-in's
public key from the account seed (the Rust test pins it as a golden value, marked as such),
the placeholder frame sighash, and the verifier identifiers (placeholders).
"""

from __future__ import annotations

import hashlib
import hmac
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import vecprim as vp  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "vectors" / "spending" / "vectors.json"

# Labels, as the specification fixes them.
DS_PQ_MASTER = b"pqsap/spend/pq-master/v1"
DS_ZK_MSK = b"pqsap/spend/zk-msk/v1"
DS_ACCT_KEY = b"pqsap/spend/acct-key/v1"
DS_TWEAK = b"pqsap/tweak/v1"
# Row Z hashes take their labels as 32-byte words: the ASCII text, zero-padded (Solidity's
# `bytes32("...")`), so every field of their messages starts on a 16-byte boundary.
def label32(text: bytes) -> bytes:
    assert len(text) <= 32
    return text + bytes(32 - len(text))


DS_ZK_C = label32(b"pqsap/spend/zk-c/v1")
DS_ZK_ACCT = label32(b"pqsap/spend/zk-acct/v1")
DS_ZK_CLAIM = label32(b"pqsap/spend/zk-claim/v1")
SLH_LABEL = b"SLH-DSA-SHA2-128s (stand-in for leanSPHINCS)"
SLH_SEED_BYTES = 48
# Placeholder verifier id (crates/spending/src/native.rs): 18 zero bytes, 0x50, 0xf4.
ZK_CLAIM_VERIFIER = bytes(18) + b"\x50\xf4"


def hkdf_extract(salt: bytes, ikm: bytes) -> bytes:
    return hmac.new(salt, ikm, hashlib.sha256).digest()


def hkdf_expand(prk: bytes, info: bytes, length: int) -> bytes:
    out, t, i = b"", b"", 1
    while len(out) < length:
        t = hmac.new(prk, t + info + bytes([i]), hashlib.sha256).digest()
        out += t
        i += 1
    return out[:length]


def hkdf(salt: bytes, ikm: bytes, info: bytes, length: int) -> bytes:
    return hkdf_expand(hkdf_extract(salt, ikm), info, length)


def sha3(*parts: bytes) -> bytes:
    return hashlib.sha3_256(b"".join(parts)).digest()


def label_bytes(name: str, n: int = 32) -> bytes:
    """Deterministic test inputs: SHA-256 of a name, stretched by counter if longer."""
    out = b""
    i = 0
    while len(out) < n:
        out += hashlib.sha256(name.encode() + i.to_bytes(4, "big")).digest()
        i += 1
    return out[:n]


def tweak(ss: bytes) -> int | None:
    t = int.from_bytes(sha3(DS_TWEAK, ss), "big")
    return t if 0 < t < vp.N else None


def row_m_case(name: str) -> dict:
    wallet_seed = label_bytes(f"{name}/wallet", 64)
    spending_sk = int.from_bytes(label_bytes(f"{name}/spending_sk"), "big") % vp.N
    ss = label_bytes(f"{name}/ss")
    t = tweak(ss)
    assert t is not None and spending_sk != 0
    stealth_sk = (spending_sk + t) % vp.N
    spending_pk = vp.mul(spending_sk)
    stealth_pk = vp.add(spending_pk, vp.mul(t))
    assert vp.mul(stealth_sk) == stealth_pk
    pq_master = hkdf(DS_PQ_MASTER, wallet_seed, b"", 32)
    info = bytes([len(SLH_LABEL)]) + SLH_LABEL + ss
    acct_seed = hkdf(DS_ACCT_KEY, pq_master, info, SLH_SEED_BYTES)
    return {
        "name": name,
        "wallet_seed": wallet_seed.hex(),
        "spending_sk": spending_sk.to_bytes(32, "big").hex(),
        "spending_pk": vp.encode_compressed(spending_pk).hex(),
        "ss": ss.hex(),
        "tweak": t.to_bytes(32, "big").hex(),
        "stealth_sk": stealth_sk.to_bytes(32, "big").hex(),
        "stealth_address": vp.address_of(stealth_pk).hex(),
        "pq_master": pq_master.hex(),
        "pq_label": SLH_LABEL.decode(),
        "acct_seed": acct_seed.hex(),
    }


def claim_digest(commit: bytes, sighash: bytes, new_pk: bytes) -> bytes:
    lengths = len(sighash).to_bytes(8, "big") + len(new_pk).to_bytes(8, "big")
    return vp.keccak256(DS_ZK_CLAIM + commit + lengths + sighash + new_pk)


def row_z_case(name: str) -> dict:
    wallet_seed = label_bytes(f"{name}/wallet", 64)
    ss = label_bytes(f"{name}/ss")
    msk = hkdf(DS_ZK_MSK, wallet_seed, b"", 32)
    c = vp.keccak256(DS_ZK_C + msk)
    commit = vp.keccak256(DS_ZK_ACCT + c + ss)
    address = vp.keccak256(b"\x50" + ZK_CLAIM_VERIFIER + commit)[12:]
    sighash = label_bytes(f"{name}/sighash")
    new_pk = label_bytes(f"{name}/new_pk")
    digest = claim_digest(commit, sighash, new_pk)
    # EIP-8141's sizes: a 40-byte signing hash and a 40-byte leanSPHINCS key. The leanVM claim
    # program (leanvm/) is built for these.
    sighash40 = label_bytes(f"{name}/sighash40", 40)
    new_pk40 = label_bytes(f"{name}/new_pk40", 40)
    return {
        "name": name,
        "wallet_seed": wallet_seed.hex(),
        "ss": ss.hex(),
        "msk": msk.hex(),
        "spend_pk_c": c.hex(),
        "acct_commit": commit.hex(),
        "zk_claim_verifier_placeholder": ZK_CLAIM_VERIFIER.hex(),
        "address": address.hex(),
        "claim_sighash": sighash.hex(),
        "claim_new_pk": new_pk.hex(),
        "claim_public_digest": digest.hex(),
        "claim40_sighash": sighash40.hex(),
        "claim40_new_pk": new_pk40.hex(),
        "claim40_public_digest": claim_digest(commit, sighash40, new_pk40).hex(),
    }


def build() -> dict:
    return {
        "about": "Spending-layer vectors, generated by tools/gen_vectors.py from the spec's "
                 "formulas and tools/vecprim.py; no value comes from crates/. Hex, no 0x.",
        "row_m": [row_m_case(f"row-m-{i}") for i in range(4)],
        "row_z": [row_z_case(f"row-z-{i}") for i in range(4)],
    }


def selftest() -> None:
    # RFC 5869 test case 1 holds the HKDF to a published answer.
    prk = hkdf_extract(bytes.fromhex("000102030405060708090a0b0c"), bytes([0x0b] * 22))
    okm = hkdf_expand(prk, bytes.fromhex("f0f1f2f3f4f5f6f7f8f9"), 42)
    assert okm.hex() == ("3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf"
                         "34007208d5b887185865"), "HKDF self-test"
    # keccak256("") holds keccak to its published value.
    assert vp.keccak256(b"").hex() == (
        "c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470"), "keccak self-test"


def main(argv: list[str]) -> int:
    selftest()
    text = json.dumps(build(), indent=2) + "\n"
    if argv[1:] == ["--check"]:
        if not OUT.is_file() or OUT.read_text(encoding="utf-8") != text:
            print(f"FAIL: {OUT.relative_to(ROOT)} differs from a fresh generation")
            return 1
        print(f"OK: {OUT.relative_to(ROOT)} matches")
        return 0
    if argv[1:]:
        print(__doc__, file=sys.stderr)
        return 2
    OUT.write_text(text, encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

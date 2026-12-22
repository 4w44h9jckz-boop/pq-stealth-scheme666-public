# Row Z: the zero-knowledge claim

**Status: design, with a verified circuit for the relation.** `crates/spending/src/row_z.rs`
holds the address form and checks the relation in the clear (`relation_holds`).
`InsecureClearProof` puts the witness in the clear so that the simulated chain can run a claim.
It reveals `msk` and exists only for tests. `lean/` holds the relation's circuit in Clean, with
machine-checked soundness and completeness (below). Phase 7 of `PLAN.md` builds the leanVM
prover.

## Why it exists

Row M leaves funds dependent on the KEM until the claim, and it needs the protocol to keep
ECDSA available for never-seen keys after any cutoff. Row Z needs neither:

- the account never has an ECDSA key;
- knowing `ss` (by breaking the KEM, or by running the scanner) gives `C` and `acct_commit`,
  never `msk`.

## The statement

```
public:   acct_commit, sighash, pq_pk          (or claim_digest over the three)
private:  msk, ss
relation: acct_commit = keccak256(label("pqsap/spend/zk-acct/v1") ‖ keccak256(label("pqsap/spend/zk-c/v1") ‖ msk) ‖ ss)
```

`label(s)` is the text zero-padded to 32 bytes, so every field sits on a 16-byte boundary
(spec §4.1). The relation is two hash invocations, over 64 and 96 bytes, one Keccak block each,
which is a small circuit. `sighash` and `pq_pk` are bound only as public inputs, so a proof made for one key
cannot install another. The test `row_z_claims_resist_outsiders_and_front_running` checks this
with the stand-in proof.

## The route: leanVM under EIP-8288 (Q-X default, v7.3)

The claim is proved in **leanVM**, the hash-based zkVM of the Lean Ethereum project. Its field
is binary, GF(2^192). It uses WHIR as its polynomial commitment, proves Keccak natively, and
claims 128-bit ROM soundness. The proof reaches the chain in one of two ways:

| route | what goes on chain | cost of a claim (estimate, `cost.md`) | status |
|---|---|---|---|
| EIP-8288 leanSTARK dependency | triple `(LEANSTARK_SCHEME, claim_digest, vk_hash)`; the STARK travels in the mempool and is aggregated into the block's proof | 36,000–105,288 with the proof of possession | `LEANSTARK_SCHEME` reserved in EIP-8288's draft |
| leanPCS (draft EIP, 2026-11-01) | the PIOP checked by an EVM contract; the PCS openings as an EIP-8288 dependency `(LEANPCS_SCHEME, statement, PCS_VK_HASH)` at 60,000 gas | 103,557–176,468 with the proof of possession, from leanPCS's old figures for other statements | draft; the prototype is not zero knowledge; its README warns it is unreviewed |

Both need the claim proof to be **zero knowledge**, since it hides `C` and `ss`. Neither
leanVM's README nor its Lean formalization claims zero knowledge (read 2026-12-22); leanPCS
specifies a zero-knowledge variant of WHIR, and its prototype is not zero knowledge. leanVM's
published figures are for signature aggregation (for example, 500 leanSPHINCS signatures:
362.0 KiB, 1.238 s to prove on an M4 Max), not for a statement like this one. Phase 7 measures
it.

**Visibility.**
- Under the leanSTARK route, the triple carries the claim circuit's `vk_hash`.
- Under leanPCS, the triple carries the shared `PCS_VK_HASH`, but the PIOP contract it calls is
  Row Z's own.

Either way a claim is recognisable as a Row Z claim unless the circuit or contract is shared
with other uses (PLAN D28).

**Mempool.** EIP-8141's public mempool admits only PROOF frames that target its own protocol
verifiers (secp256k1 and leanSPHINCS). A claim whose PROOF frame targets a contract
`ZK_CLAIM_VERIFIER` is refused there and goes to a builder privately. Under EIP-8288 or leanPCS
the claim is a dependency or a protocol-verifier proof instead, and those EIPs define its
mempool path. Under EIP-8141's own born-keyed account (Q-Z), the first transaction deploys
during validation, which the public mempool excludes whatever the proof. Wallet rule 3 asks for
a private route anyway once a quantum computer is feared.

**A conflict to resolve:** EIP-8288 mentions KoalaBear (its trace limit of 2^24), while the
leanVM and leanPCS repositories describe the binary field. They may be two generations of the
design. This draft follows the repositories.

## The circuit in Clean (PLAN Q-C, path 1)

[Clean](https://github.com/Verified-zkEVM/clean) is zkSecurity's Lean 4 DSL for zk circuits.
Every gadget in it carries machine-checked soundness and completeness proofs against a Lean
spec. It is MIT-licensed and funded by the Verified-zkEVM grant. Read from the source of
release `v4.35.0-patch1` (2026-12-22):

- it has verified Keccak-f[1600] gadgets (theta, rho-pi, chi, the round, the 24-round
  `Permutation`, `AbsorbBlock`), SHA-256 and BLAKE3 gadgets, over a prime field
  `p > 2^16 + 2^8`, with 64-bit lanes as eight byte limbs;
- it has no keccak256 gadget over a byte message (padding and sponge), only the permutation
  and `AbsorbBlock`;
- its backends are Plonky3 and Circom; binary fields ("Support Binius") are a roadmap item,
  and nothing links it to leanVM.

So Clean cannot produce a leanVM claim. Path 1 uses it as the verification layer: the relation
and the circuit are specified and proved in Lean, and the leanVM program is written against the
same spec.

| path | what it gives | cost |
|---|---|---|
| **1. Clean as the verification layer (chosen, done for the relation)** | the relation and a circuit for it, proved sound and complete in Lean | no machine-checked link from the leanVM program to the Lean circuit |
| 2. Clean → Plonky3, wrapped in a STARK for the leanSTARK route | the verified circuit itself on chain, via EIP-8288 (its Rationale allows client-side wrapping) | a recursion layer; larger prover cost |
| 3. contribute to Clean | a keccak256 sponge gadget, a binary-field / leanVM backend | the most work, shared with every Keccak user |
| 4. leanVM's own Lean formalization | leanVM's `formal/` specifies its instruction set in Lean 4 (six instructions, `KECCAK` among them: one Keccak-f[1600]) and proves leanVM knowledge sound and complete, in the random-permutation model. A Row Z leanISA program could be proved, against that semantics, to imply `RowZ/Spec.lean`'s relation; leanVM's soundness theorem would then carry it to accepted proofs | no zero-knowledge statement there; a Lean toolchain of its own (v4.36.0, Clean's is v4.35.0), so the two Keccak specs meet only through shared vectors or a separate proof |

Path 4 would close trust-base item 4 below, which path 1 leaves open. It became visible on reading
leanVM's repository for this check, after path 1 was chosen.

### What `lean/` holds

| file | content | how it is checked |
|---|---|---|
| `RowZ/Spec.lean` | the relation at the byte level, over Clean's executable `keccak256Bytes` (Ethereum keccak256) | builds |
| `RowZ/Vectors.lean` | generated by `tools/gen_lean_vectors.py`: `keccak256Bytes` on the four Row Z rows of `vectors/spending/vectors.json` (a third implementation, after `tools/vecprim.py` and Rust's `sha3`) | `native_decide` |
| `RowZ/Circuit.lean` | the claim circuit and its `FormalAssertion`: 64 byte lookups on `msk` and `ss`, two calls of Clean's `Permutation` (30,912 witness cells each), the domain separators and padding wired in as constants, and an equality on the 32 output bytes | soundness and completeness proved; no `sorry` |
| `RowZ/Bridge.lean` | the circuit's spec against the byte-level spec on the four rows; Clean's `AbsorbBlock` against keccak256 | `native_decide` |

**What is proved.** For every prime `p > 2^16 + 2^8`:

- *soundness:* if the constraints hold, `msk` and `ss` are bytes and
  `acct = keccakOneBlock(dsAcct, keccakOneBlock(dsC, msk) ‖ ss)`;
- *completeness:* if `msk` and `ss` are bytes and the equation holds, the honest witness
  satisfies the constraints.

`keccakOneBlock(ds, data)` is Clean's Keccak-f[1600] spec applied to the single padded block
`ds ‖ data ‖ 0x01 ‖ 0x00… ‖ 0x80`, absorbed into the zero state, and read out as 32 bytes.

**What is not proved (the trust base).**

1. That `keccakOneBlock(ds, data) = keccak256(ds ‖ data)` for every input. Both sides run on
   the four rows (`Bridge.lean`), for both hashes, and agree. A general proof is open.
2. That Clean's `keccakPermutation` is FIPS 202's Keccak-f[1600]. It agrees with Python and
   Rust on the vectors.
3. Axioms. `#print axioms RowZ.Circuit.circuit` lists Lean's three standard axioms and three
   `bv_decide` axioms from Clean's own gadget proofs (`not64_eq_sub`, `And8`,
   `ByteDecomposition`), which trust Lean's compiler. The `native_decide` checks in
   `Vectors.lean` and `Bridge.lean` are tests; the soundness proof does not use them.
4. The leanVM program. Its field is binary; the circuit's is prime. Nothing connects them
   except the shared spec. Path 4 would connect them.
5. The binding of `sighash` and `pq_pk`. They are public inputs of the proof system, not
   constraints of this circuit. The one-public-input form (`claim_digest`) is not in the circuit
   yet.

### A finding: Clean's `AbsorbBlock` is not keccak256's absorb

`AbsorbBlock` (and its spec `absorbBlock`, which Clean's `KeccakInductive` table also uses)
XORs block lane `i` into state index `i`, for `i < 17`. Clean's permutation indexes the state
column-major (`5 * x + y`), and lane `k` of the byte stream is `(x, y) = (k % 5, k / 5)`, so it
belongs at index `5 * (k % 5) + k / 5`. Indices 0–16 are not the rate lanes: index 4 is lane
`(0, 4)`, a capacity lane. No ordering of the block fixes that, so `absorbBlocks` is a sponge,
but not Keccak-256's. Clean's own `keccak256Bytes` maps the lanes correctly. `RowZ/Bridge.lean`
proves that on `row-z-0` the two give different digests (`absorbBlock_is_not_keccak256`). The
Row Z circuit places the lanes itself and calls `Permutation` directly. This is worth reporting
to Clean's maintainers.

## Open (phase 7)

| question | options | what decides it |
|---|---|---|
| hash inside the proof (Q-X) | **keccak256 (chosen in the draft)**: leanVM proves Keccak natively (a `KECCAK` operation, proved by GKR) | settled unless the proof route changes |
| verifier (Q-X) | a leanSTARK dependency under EIP-8288 (reserved in its draft; ~36k–105k gas per claim if enabled, `cost.md`); a contract verifier until then | whether the 26508 / EIP-8288 authors accept claim statements; a standalone proof's size and gas on L1 |
| proof system | hash-based (STARK / FRI family), so the claim is post-quantum | proof size: no figure for this statement yet. The only PQ proof figures in hand are GordieHowe's stand-in circuit (55.5–123.9 KiB, author's), so a standalone claim on L1 is likely ~3.6–8.1M gas in calldata alone at EIP-8141's 64 gas per byte (estimate) |
| verifier id on the address | a dedicated `ZK_CLAIM_VERIFIER` (marks Row Z accounts); a shared aggregated-proof id | indistinguishability (spec, Security Considerations). Under EIP-8288 the claim's triple also shows the circuit's verification-key hash, so a shared circuit is needed as well |
| does Row M remain (Q-Y) | yes, for existing stealth EOAs and while the exemption holds | — |

## Plan for the circuit

Done: the relation and a circuit for it in Clean, proved sound and complete (`lean/`). Next:

1. Write the relation as a leanVM program (two keccak256 calls), zero knowledge, against
   `lean/RowZ/Circuit.lean`'s spec.
2. Prove and verify locally. Record the proof size and the verifier time.
3. Put the verifier behind `native::VerifierId::ZkClaim` in the simulated chain, replacing
   `InsecureClearProof`.
4. Ask the 26495, 26508 and EIP-8288 authors about claims as protocol-level statements
   (phase 8).

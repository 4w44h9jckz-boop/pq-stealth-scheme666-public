# Row Z: the zero-knowledge claim

**Status: design, with a verified circuit and a leanVM claim program proved sound.**
`crates/spending/src/row_z.rs` holds the address form and checks the relation in the clear
(`relation_holds`). `InsecureClearProof` puts the witness in the clear so that the simulated
chain can run a claim. It reveals `msk` and exists only for tests. `lean/` holds the relation's
circuit in Clean, with machine-checked soundness and completeness (path 1, below). `leanvm/`
holds the claim as a leanVM program. leanVM's prover proves and verifies it, and a Lean proof
against leanVM's own formal semantics shows that every valid execution implies the claim
(path 4, below). leanVM's proofs are not zero knowledge, so the claim is not private yet.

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

claim_digest = keccak256(label("pqsap/spend/zk-claim/v1") ‖ acct_commit ‖ u64be(len sighash) ‖ u64be(len pq_pk) ‖ sighash ‖ pq_pk)
```

`label(s)` is the text zero-padded to 32 bytes, so every field sits on a 16-byte boundary
(spec §4.1). The relation is two hash invocations, over 64 and 96 bytes, one Keccak block each,
which is a small circuit. `sighash` and `pq_pk` are bound as public inputs, so a proof made for
one key cannot install another. The test `row_z_claims_resist_outsiders_and_front_running`
checks this with the stand-in proof.

leanVM takes one 32-byte public input, so the leanVM program proves the one-input form: public
`claim_digest`; private `msk`, `ss`, `sighash`, `pq_pk`; `claim_digest` computed from them as
above. The verifier computes `claim_digest` from the account's `acct_commit`, the
transaction's `sighash` and the new key, so the proof binds all three, up to a keccak256
collision. At EIP-8141's sizes (40-byte `sighash` and `pq_pk`) that hash is 160 bytes, two
blocks.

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
| **4. leanVM's own Lean formalization (done, `leanvm/`)** | leanVM's `formal/` specifies its instruction set in Lean 4 (six instructions, `KECCAK` among them: one Keccak-f[1600]) and proves leanVM knowledge sound and complete, in the random-permutation model. A Row Z leanISA program could be proved, against that semantics, to imply `RowZ/Spec.lean`'s relation; leanVM's soundness theorem would then carry it to accepted proofs | no zero-knowledge statement there; a Lean toolchain of its own (v4.36.0, Clean's is v4.35.0), so the two Keccak specs meet only through shared vectors or a separate proof |

Path 4 became visible on reading leanVM's repository for this check, after path 1 was
chosen. It is now done (see "The claim program in leanVM" below), and it closes trust-base
items 1, 4 and 5 for the leanVM program.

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
   except the shared spec and vectors. Path 4 proves the leanVM program itself against the
   relation, over leanVM's Keccak.
5. The binding of `sighash` and `pq_pk`. They are public inputs of the proof system, not
   constraints of this circuit. The one-public-input form (`claim_digest`) is not in this
   circuit; the leanVM program proves it.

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

## The claim program in leanVM (path 4)

`tools/gen_leanvm_claim.py` writes the program twice from one table: `leanvm/src/program.rs`,
which leanVM's prover runs, and `leanvm/formal/RowZVm/Program.lean`, which the proof reads.
`--check` holds both current.

**The program.** 32 slots of leanISA, hand-assembled, with `main`'s frame at `g^0`:

- 14 `SET`s: the padding words, the three labels and the two length words, as constants;
- 4 `KECCAK`s, one Keccak-f[1600] each: `C`, `acct_commit`, and `claim_digest`'s two blocks;
- 4 `XOR`s: the second block of `claim_digest` (the last 24 bytes of `pq_pk` and the padding)
  XORed into the first block's output, which the last `KECCAK` reads in the odd layout;
- no-ops to slot 30, and the halt slot 31. A run is 31 steps.

The witness enters memory as hints: `msk` in cells 13 and 14, `ss` in 2 and 3, `sighash ‖ pq_pk`
in 24 to 28, two 64-bit words to a cell. The last `KECCAK` writes its digest into cells 0 and 1,
which hold the public input. Every message is whole words, so each `KECCAK` reads cells as
they are and no byte is decomposed (spec §4.1).

**Measured** (`cd leanvm && cargo run --release`, a 4-vCPU cloud container, Xeon at 2.1 GHz;
51,388 committed words). Proof sizes are deterministic and vary by row only by ~3 kB. Times are
the range over two runs:

| rate | proof | prove | verify |
|---|---|---|---|
| 1/2 | 188,112–190,792 bytes (four rows) | 0.76–0.95 s | 13–19 ms |
| 1/4 | 141,944 bytes (row 0) | 0.72–0.94 s | 12 ms |
| 1/8 | 122,872 bytes | 0.79–0.80 s | 11 ms |
| 1/16 | 111,440 bytes | 0.79–0.97 s | 11 ms |

Posted in the clear at EIP-8141's 64 gas per byte, that is 7.1M–12.2M gas of calldata alone
(`cost.md`). Under EIP-8288 the proof travels in the mempool and the claim pays for its triple.

The same run checks refusals. A wrong `msk`, `ss`, `sighash` or `pq_pk` byte, or another row's
public input, gives no execution. A proof checked against another public input, or with one bit
flipped, fails to verify.

**What is proved** (`leanvm/formal`: Lean v4.36.0, on leanVM's own `Spec` and `Security`
packages at the pinned revision, no Mathlib):

| file | content | how it is checked |
|---|---|---|
| `RowZVm/Relation.lean` | the relation at the byte level over leanVM's `keccak256` (`Spec/Keccak.lean`, Ethereum's padding): `label`, `u64be`, `C`, `acct_commit`, `claim_digest`, lengths 32/32/40/40 | builds; each label equals its four words by `decide +kernel` |
| `RowZVm/Bytes.lean` | keccak256 of whole words absorbs words: the padding is two words, one block below 16 words, two blocks from 17 to 32 | proved, for every input |
| `RowZVm/Exec.lean`, `Run.lean`, `Cells.lean` | what one successful `SET`, `XOR` or `KECCAK` step says of memory; a run to the final state executes slots 0 to 30 once each; the two cell layouts | proved |
| `RowZVm/Sound.lean` | **`sound`**: every `ValidExecution` of the program (leanVM's definition: the memory holds the public input and `run` reaches the final registers) holds, in the cells above, a witness of the relation on the public input's digest | proved |
| `RowZVm/Knowledge.lean` | **`knowledgeSound`**: given leanVM's `KnowledgeSoundness` for an extractor, an adversary breaks the claim (an accepted proof whose extracted memory holds no witness) with probability at most leanVM's bound | proved from that hypothesis |
| `RowZVm/Vectors.lean` | generated by `tools/gen_lean_vectors.py`: `C`, `acct_commit` and the 40-byte claim digest of each row, by leanVM's `keccak256` (a fourth implementation) | `decide +kernel` |

`#print axioms` for `sound` and `knowledgeSound` lists only Lean's three standard axioms. CI
checks it, with no `native_decide` or `bv_decide` anywhere.

**What is not proved (the trust base of path 4).**

1. That leanVM's prover and verifier implement `Spec/LeanIsa.lean`, and that its
   `KnowledgeSoundness` holds. leanVM's `Proofs/lean_vm/LeanVM.lean` proves the latter for its
   extractor program (`LeanVM.theorems_hold`); this repository takes it as a hypothesis and does
   not rebuild that proof.
2. That `program.rs` and `Program.lean` are the same program. One table writes both, and the
   Rust run checks the program's behaviour on the rows, but nothing compares the bytecode the
   verifier commits to with `bytecodeWords RowZVm.program`.
3. Zero knowledge. Neither leanVM's README nor its formalization claims it. A proof may leak
   information about `msk` and `ss`, so the program is not deployable for privacy as is.
4. Other sizes. The program fixes `sighash` and `pq_pk` at 40 bytes, EIP-8141's sizes.

Against path 1's trust base: item 1 is proved here, for every word-aligned message, over
leanVM's Keccak (`Bytes.lean`); item 4 is closed for the leanVM program, which is proved directly
against the relation; item 5 is inside the proved statement. The Clean circuit and the leanVM
program share the spec and the vectors, not a proof: Clean's Keccak and leanVM's are separate
Lean definitions, on toolchains v4.35.0 and v4.36.0.

## Open (phase 7)

| question | options | what decides it |
|---|---|---|
| hash inside the proof (Q-X) | **keccak256 (chosen in the draft)**: leanVM proves Keccak natively (a `KECCAK` operation, proved by GKR) | settled unless the proof route changes |
| verifier (Q-X) | a leanSTARK dependency under EIP-8288 (reserved in its draft; ~36k–105k gas per claim if enabled, `cost.md`); a contract verifier until then | whether the 26508 / EIP-8288 authors accept claim statements; a standalone proof's size and gas on L1 |
| proof system | hash-based (WHIR in leanVM), so the claim is post-quantum | measured for this statement (path 4): 111,440–190,792 bytes, so a standalone claim on L1 is ~7.1M–12.2M gas in calldata alone at EIP-8141's 64 gas per byte. Zero knowledge is what is missing |
| verifier id on the address | a dedicated `ZK_CLAIM_VERIFIER` (marks Row Z accounts); a shared aggregated-proof id | indistinguishability (spec, Security Considerations). Under EIP-8288 the claim's triple also shows the circuit's verification-key hash, so a shared circuit is needed as well |
| does Row M remain (Q-Y) | yes, for existing stealth EOAs and while the exemption holds | — |

## Plan for the circuit

Done:

- the relation and a circuit for it in Clean, proved sound and complete (`lean/`);
- the relation as a leanVM program, proved and verified locally with sizes and times recorded,
  and proved sound against leanVM's formal semantics (`leanvm/`).

Next:

1. Zero knowledge: a zero-knowledge leanVM or leanPCS prover. This is leanVM's and leanPCS's
   work; the claim program does not change.
2. Compare the bytecode leanVM's verifier commits to with `bytecodeWords RowZVm.program`
   (trust-base item 2 of path 4).
3. Put the verifier behind `native::VerifierId::ZkClaim` in the simulated chain, replacing
   `InsecureClearProof`.
4. Ask the 26495, 26508 and EIP-8288 authors about claims as protocol-level statements
   (phase 8).

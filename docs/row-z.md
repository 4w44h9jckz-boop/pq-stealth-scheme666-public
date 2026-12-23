# Row Z: the zero-knowledge claim

**Status: design, with a verified circuit, a leanVM claim program proved sound, and a
zero-knowledge claim on leanPCS whose circuit's hashes are proved.** `crates/spending/src/row_z.rs` holds the address form and
checks the relation in the clear (`relation_holds`). The simulated chain takes any claim proof
(`ClaimProof`). Its default, `InsecureClearProof`, puts the witness in the clear; it reveals
`msk` and exists only for tests. `leanpcs/deployable/` runs the same chain with a zero-knowledge
proof in its place. `lean/` holds the relation's circuit in Clean, with machine-checked
soundness and completeness (path 1, below). `leanvm/` holds the claim as a leanVM program.
leanVM's prover proves and verifies it, and a Lean proof against leanVM's own formal semantics
shows that every valid execution implies the claim (path 4, below). leanVM's proofs are not zero
knowledge. `leanpcs/` proves the claim in zero knowledge with leanPCS's prover and checks it
with leanPCS's PIOP contract on revm (path 5, below). `leanpcs/deployable/` does it in the
layout a deployment would use, where the proof signs its claim transaction: a 382-byte proof
frame that pays 29,448 gas. `leanpcs/formal/` proves in Lean that the rows of that circuit,
over the field, put `acct_commit` into the statement's public words, and checks that they are
the Rust's rows. leanPCS is a draft
EIP and unreviewed code, and that layout needs a small patch to it, so the claim is not
deployable yet.

## Why it exists

Row M leaves funds dependent on the KEM until the claim, and it needs the protocol to keep
ECDSA available for never-seen keys after any cutoff. Row Z needs neither:

- the account never has an ECDSA key;
- knowing `ss` (by breaking the KEM, or by running the scanner) gives `C` and `acct_commit`,
  never `msk`.

**The sender knows part of the witness.** The claim's witness is `msk` and `ss`, and the sender
knows `ss`. With hash-based keys that cannot be avoided. To keep `C` hidden, the address has to
depend on a value that only the sender and the recipient know, and the proof can show that the
address came from the recipient's `C` only by recomputing it from `C` and that value.
Elliptic-curve stealth addresses have the same dependency, folded into the key by addition:
`stealth_sk = spending_sk + H(ss)`. It gives the sender no power to spend, because `msk` never
leaves the recipient. PLAN D39 lists the variants that were considered, among them a cold
device that signs and a hot device that proves, for hardware wallets.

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

## The routes: leanPCS or an EIP-8288 leanSTARK (Q-X, D38)

Both routes come from the Lean Ethereum project and share leanVM's binary field, GF(2^192),
WHIR as the polynomial commitment, and native Keccak. leanVM claims 128-bit ROM soundness.
The claim reaches the chain in one of two ways:

| route | what goes on chain | cost of a claim (`cost.md`) | status |
|---|---|---|---|
| leanPCS (draft EIP; branch `zk-with-basic-WHIR`, 2026-12-21) | one proof frame, its PIOP checked by Row Z's contract; the PCS openings as an EIP-8288 dependency `(LEANPCS_SCHEME, statement, PCS_VK_HASH)` at `PCS_GAS` = 5,000 | 35,448–68,592 with the proof of possession, **measured** (`leanpcs/deployable/`, path 5) | draft; zero knowledge for this circuit (path 5); its README warns it is unreviewed |
| EIP-8288 leanSTARK dependency | triple `(LEANSTARK_SCHEME, claim_digest, vk_hash)`; the STARK travels in the mempool and is aggregated into the block's proof | 36,000–105,288 with the proof of possession | `LEANSTARK_SCHEME` reserved in EIP-8288's draft |

Both need the claim proof to be **zero knowledge**, since it hides `C` and `ss`. leanVM's
proofs are not: neither its README nor its Lean formalization claims it (read 2026-12-22).
leanPCS's version 1 is plain WHIR, which is not zero knowledge either, but an application gets
zero knowledge from what it commits: its membership example masks its tables and pads its
circuit with random rows, and path 5 runs that prover on Row Z's circuit. leanVM's published
figures are for signature aggregation (for example, 500 leanSPHINCS signatures: 362.0 KiB,
1.238 s to prove on an M4 Max), not for a statement like this one; path 4 measures it.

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
| **5. leanPCS's zero-knowledge PIOP with Row Z's circuit (done, `leanpcs/`, `leanpcs/deployable/`)** | the claim proved in zero knowledge and checked by leanPCS's PIOP contract on revm, with its gas measured, in leanPCS's membership layout and in the layout a deployment would use | the circuit's rows are proved to compute the relation over the field (`leanpcs/formal/`), the wiring σ is taken as given; leanPCS's own Lean proofs cover its membership circuit on its previous PCS; the deployable layout needs a patch to leanPCS |

Path 4 turned up when leanVM's repository was read for this check, after path 1 had been
chosen. It is now done (see "The claim program in leanVM" below), and it closes trust-base
items 1, 4 and 5 for the leanVM program. Path 5 came from leanPCS's membership example
(2026-12-22), which proves a Merkle opening and a preimage opening in zero knowledge: Row Z's
relation is that preimage opening without the tree.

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
Row Z circuit places the lanes itself and calls `Permutation` directly. Clean's maintainers
should hear about it.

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
| `RowZVm/Bytecode.lean` | generated by `cargo run --release -- --write-bytecode`: leanVM's own encoding of `program.rs` (`isa::Program::stacked_bytecode`, 512 words, the words its verifier's `Bytecode` is made from). **`bytecode_eq`**: they are `bytecodeWords RowZVm.program`, the bytecode leanVM's formal verifier reads | `decide +kernel`; every Rust run checks the file is current |

`#print axioms` for `sound` and `knowledgeSound` lists only Lean's three standard axioms, and for
`bytecode_eq` two of them. CI checks it, with no `native_decide` or `bv_decide` anywhere.

**What is not proved (the trust base of path 4).**

1. That leanVM's prover and verifier implement `Spec/LeanIsa.lean`, and that its
   `KnowledgeSoundness` holds. leanVM's `Proofs/lean_vm/LeanVM.lean` proves the latter for its
   extractor program (`LeanVM.theorems_hold`); this repository takes it as a hypothesis and does
   not rebuild that proof.
2. That leanVM's Rust verifier reads the bytecode as its formal verifier reads
   `bytecodeWords`. The words are the same: `bytecode_eq` proves that leanVM's encoding of
   `program.rs` is `bytecodeWords RowZVm.program`, so the program proved is the program the
   verifier commits to. What the verifier does with them is part of item 1.
3. Zero knowledge. Neither leanVM's README nor its formalization claims it. A proof may leak
   information about `msk` and `ss`, so the program is not deployable for privacy as is.
4. Other sizes. The program fixes `sighash` and `pq_pk` at 40 bytes, EIP-8141's sizes.

Against path 1's trust base: item 1 is proved here, for every word-aligned message, over
leanVM's Keccak (`Bytes.lean`); item 4 is closed for the leanVM program, which is proved directly
against the relation; item 5 is inside the proved statement. The Clean circuit and the leanVM
program share the spec and the vectors, not a proof: Clean's Keccak and leanVM's are separate
Lean definitions, on toolchains v4.35.0 and v4.36.0.

## The claim on leanPCS (path 5)

leanPCS (`leanEthereum/leanPCS`, its draft EIP; branch `zk-with-basic-WHIR` at `f1c94d54`,
2026-12-21) splits a STARK in two. The PIOP is checked by a contract in the EVM; the PCS
openings are aggregated under EIP-8288. On that branch, version 1 of its PCS is leanVM's plain
WHIR, and an application gets zero knowledge from what it commits. Its example, a
zero-knowledge Keccak-256 Merkle membership (v5d), masks its two tables, pads its circuit with
random rows, and generates its PIOP contract from its verifier for a given circuit.

`leanpcs/` runs that prover and that contract unchanged on Row Z's circuit, built with
leanPCS's own circuit builder (one gate `V = Y + C + X·C` a row, Keccak-f[1600] on bits):

- **the circuit:** `msk`, `ss` and the claim digest as 768 free bits; `C` (one Keccak-f over
  `label ‖ msk`) and `acct_commit` (one Keccak-f over `label ‖ C ‖ ss`). That is 226,770 rows;
  with the packing rows and 34,870 random padding rows it fills 2^18, where the membership
  example's 34 permutations fill 2^22;
- **the public values:** the membership statement's two 32-byte slots, `acct_commit` and
  `claim_digest` (spec §4.3, 40-byte `sighash` and `pq_pk`). They are the frame's message,
  which the PIOP absorbs before any challenge;
- **the prover:** leanPCS's `prove`, with fresh randomness. It makes three PCS claims (`W` at
  2^22 words, the index at 2^20, `T` at 2^24) and opens each table once;
- **the contract:** leanPCS's v5d contract, generated for this circuit's index (4,567 bytes,
  307 `FIELD_MUL`s).

**Measured** (`cd leanpcs && cargo run --release`, the 4-vCPU container of path 4, AVX-512;
three runs over the four rows):

| | |
|---|---|
| prover | 0.46–0.53 s (reduction 0.23–0.29 s, openings 0.19–0.27 s) |
| verifier | 0.04 ms, plus 24–27 ms for the three openings |
| proof frame | 386 bytes: claim 98, statement 40, transcript 248 |
| gas | PIOP execution 11,007; standard 24,411–24,423; floor 29,704, which binds |
| openings | about 405, 345 and 444 kB, sent in the EIP-8288 wrapper, never on chain |

leanPCS's draft gives its membership example the same 386 bytes and 29,704 gas: the frame does
not grow with the circuit, and the floor binds. Its prover takes 2.4 s on 8 AVX2 cores and
1.4 s on 8 AVX-512 cores for 2^22 rows, including an estimated 0.1 s per claim for
aggregating the openings client side.

The run checks, on every row:

- the circuit's `C` and `acct_commit` against the vectors;
- the Rust verifier and the three openings;
- `pcs_statement` of the claims, which is what the block proves;
- `LEANPCS_VERIFIER` with the contract on revm, which accepts the frame and refuses it with one
  gas less.

The refusals:

- a proof does not verify for another `acct_commit`, for another claim digest (front-running),
  or for another PIOP's key;
- it does not verify with one bit flipped, or with another proof's openings;
- a wrong `msk` or `ss` gives no accepted proof.

**The deployable form (`leanpcs/deployable/`).** EIP-8141's way for a proof to sign its
transaction is a frame with `key = piop ‖ piop_key` and 40 zero message bytes, which the
protocol resolves to the transaction's signing hash. For Row Z:

```text
key   = ROWZ_PIOP (20) ‖ acct_commit (32)                  k = 52
claim = 52 ‖ 40 ‖ key ‖ bytes(40)                          m = 40, resolved to the signing hash
data  = claim ‖ statement (40) ‖ transcript (248)          382 bytes
```

What changes from the prototype:

- **the circuit:** `msk` and `ss` are its 512 free bits, and `acct_commit` is its one public
  value, in the statement's first four words. The other four words are zero. The inputs and
  the two hashes take 226,514 rows, and 35,126 random padding rows fill 2^18;
- **the signing hash** is not in the circuit. The PIOP absorbs the resolved claim, signing hash
  included, before any challenge, as the leanPCS draft requires of every PIOP. A proof made for
  one transaction fails for any other;
- **`claim_digest` is gone.** The signing hash binds `pq_pk`, because the frame that installs it
  is part of the signed transaction;
- **the account's check** is the draft's standard one: `HASCLAIM(LEANPCS_VERIFIER, p, 94)` on
  `0x34 ‖ 0x28 ‖ ROWZ_PIOP ‖ acct_commit ‖ signing hash`, the two bytes being the key's length
  (52) and the message's (40). The account stores `ROWZ_PIOP ‖ acct_commit` and reads the
  signing hash with `TXPARAM`;
- **the contract** comes from the same generator, for this layout: 4,452 bytes, 299
  `FIELD_MUL`s. Its entry checks the lengths 52 and 40 and accepts any `piop_key`.

leanPCS's code takes only its membership layout (`k = 32`, `m = 64`), so `vendor.sh` fetches
the same commit and applies `leanpcs-52-byte-key.patch`. The patch changes library code only,
in six files: the statement (its key, message and public words), the Rust verifier's
empty-key check, the contract's entry, and where the contract reads the statement's words.
leanPCS's EVM model passes the frame's message as it is, so the program puts the signing hash
in place of the 40 zero bytes itself, as EIP-8141's `resolve_claim` would. Each vector's
40-byte `sighash` stands in for the signing hash.

**Measured** (`cd leanpcs/deployable && ./vendor.sh && cargo run --release`, the same
container, three runs over the four rows):

| | |
|---|---|
| prover | 0.28–0.39 s (reduction 0.15–0.22 s, openings 0.13–0.17 s) |
| verifier | 0.03–0.05 ms, plus 23–24 ms for the three openings |
| proof frame | 382 bytes: claim 94, statement 40, transcript 248 |
| gas | PIOP execution 10,777; standard 23,781–23,793; floor 29,448, which binds |

The frame is 4 bytes shorter than the prototype's, so it pays 256 gas less. The PIOP's
execution drops by 230 gas, since the four zero words are constants of the contract, but the
floor binds either way.

Besides the prototype's checks, the run checks on every row that the frame carries 40 zero
message bytes, that the resolved claim is the account's 94 `HASCLAIM` bytes, and that
`LEANPCS_VERIFIER` refuses the frame left unresolved. It checks that each key is
`ROWZ_PIOP ‖ acct_commit` and that, with `ROWZ_PIOP` as `ZK_CLAIM_VERIFIER`, each
`acct_commit` gives the vector's address. The refusals are the prototype's, with another
transaction's signing hash in place of another claim digest, in Rust and on chain.

**On the simulated chain.** The run ends with `crates/spending`'s simulated chain, with this
proof behind its `ZkClaim` verifier in place of `InsecureClearProof` (`src/sim.rs`). The
chain's claim proof is the frame and the three openings, 1,196,090 bytes; under EIP-8288 the
openings go to the block builder, not on chain. Checking it does what a block holding the
claim does: put the signing hash in the frame's message, run `LEANPCS_VERIFIER`, compare the
resolved claim with the account's 94 `HASCLAIM` bytes, and check that the openings prove the
frame's statement. A receiver is paid, claims with a proof made in about half a second, and
spends with the installed key. The chain refuses the same proof in a claim that installs
another key (front-running), in another transaction of the account, and in another account's
claim, and refuses the claim with one bit flipped in its frame or in an opening; each refusal
leaves the account as it was. The chain's signing hash is a 32-byte placeholder; it enters as
EIP-8141's 40 bytes, zero-extended.

**The circuit, proved (`leanpcs/formal/`).** leanPCS's Lean has its own transcription of its
circuit builder (`Kc3Circuit`) and proofs that its Keccak gadget computes Keccak-f[1600] bit by
bit, and Keccak-256 of a 64-byte block. `leanpcs/formal/` vendors those files and the
Keccak-256 spec they rest on (leanerVM's, a transcription of the same `verifier.py` as the
leanVM spec of path 4). Each vendored file says where it comes from and what changed: Mathlib's
`interval_cases` is swapped for a small tactic of the same effect, so the project needs no
Mathlib. On top:

| file | what it holds |
|---|---|
| `RowZPcs/Keccak96.lean` | Keccak-256 of a 96-byte message, bit by bit (leanPCS proves the 64-byte case) |
| `RowZPcs/Circuit.lean` | Row Z's rows, transcribed: `keccak256_96`, `hashes`, `build` before `finish` |
| `RowZPcs/Gadget.lean` | `keccak256_96` computes Keccak-256 of its 768 input bits |
| `RowZPcs/Build.lean` | `spec_build`: every valuation that satisfies the rows' gates, with a 32-byte `msk` and `ss` as its input bits, has the wires of `C` and `acct_commit` reading `keccak256(label ‖ msk)` and `keccak256(label ‖ C ‖ ss)`, bit by bit. `knowledge`: every satisfying valuation holds such an `msk` and `ss` |
| `RowZPcs/Finish.lean` | `finish`, transcribed up to the rows the gates use (`usedRows`): the packing rows of the eight public words, then the anchors in the first 11 rows |
| `RowZPcs/Field.lean` | the gate over the field, `V = Y + C + X·C`, and what the proof needs of GF(2^64): a commutative ring of characteristic 2 with no zero divisors (`Char2Domain`). On bits the gate is the builder's; a packing row `(3, b, acc)` computes `b + 2·acc` |
| `RowZPcs/Pack.lean` | the 63 packing rows of a word compute it by Horner's rule on its bits |
| `RowZPcs/End.lean` | `field_knowledge`: outputs over the field that satisfy the used rows are bits on the rows of the two hashes (an input row reads itself three times, so `v = v²`), hold an `msk` and an `ss` in the input rows, and put the public words of `keccak256(label ‖ C ‖ ss)` in the anchors: word `k < 4` its bytes `8k … 8k+7` big-endian, words 4 to 7 zero. `field_knowledge_pinned`: when the verifier pins the anchors to an `acct`'s words, and the field maps 64-bit words one to one, `acct` is that hash |
| `RowZPcs/Vectors.lean` | generated by `tools/gen_lean_vectors.py`: `C` and `acct_commit` of the four rows, by leanerVM's Keccak-256 in the kernel (`decide +kernel`) |
| `RowZPcs/Rows.lean`, `RowsMain.lean`, `rows.txt` | the rows as bytes. `lake exe rowz-rows` hashes the Lean's rows, `leanpcs/deployable` hashes the Rust's, and both check the committed `rows.txt`: the same 226,514 rows and 512 inputs, and the same 227,018 used rows of the finished circuit, one by one |

The theorems rest on Lean's three standard axioms. `lake build` takes about four and a half minutes on
4 vCPUs.

**Why not leanVM by recursion.** leanPCS also verifies leanVM proofs (π2), which would carry
path 4's program as it is. That route is not zero knowledge: leanPCS's recursion spec says π2
needs none, since π1 (leanVM's proof) has none. The private route is therefore a circuit of its
own, as here.

**What is not proved (the trust base of path 5).**

1. The wiring σ and the field. `leanpcs/formal/` proves that outputs over the field that
   satisfy the finished circuit's used rows put `acct_commit` into the anchors, and checks
   those rows against the Rust's. It takes as given that σ makes each cell hold its source's
   value. It proves the field step for any commutative ring of characteristic 2 with no zero
   divisors; that GF(2^64), as leanPCS implements it, is one and maps 64-bit words one to one
   is left to the field. The rows after the used ones (idle, then random) need no
   transcription: the theorem asks only that the used rows be satisfied. leanPCS's Lean
   proves the wiring step for its membership circuit (`Kc3Closed`, with Mathlib), stated for
   that circuit.
2. leanPCS's protocol on its current PCS. Its Lean proofs cover its v5z/v5c protocol, for its
   membership circuit, on its previous PCS: knowledge soundness with no hypothesis, and zero
   knowledge over plain WHIR under one evaluated hypothesis (`WiringCheck5`). leanPCS states
   that its deployed v5d "rests on tests". `Index::new` asserts the pole condition that
   soundness needs, and the condition `WiringCheck5` states: the `b` correction's denominator
   is a nonzero quadratic in α. Both hold for Row Z's two circuits as leanPCS's Rust computes
   them, and both programs print the quadratic. leanPCS's Lean theorems fix its membership
   circuit (`WiringCheck5` is `wiringCheck5B hc5`), so they would need restating to cover
   this one. One loose end: on the membership circuit at the pinned commit, the Rust's
   quadratic (`c_1, c_2` = 1290193370108162130, 1043137373413828860) is not the one leanPCS's
   Lean run published (5287901263603474502, 1088465089426765114). Both use the same field and
   encoding. leanPCS's differential tests last ran against its Rust from before 2026-12-18,
   so the Lean transcription and the Rust may have drifted; settling it needs leanPCS's Lean
   build.
3. leanPCS's code. Its README warns that it is unreviewed, and it is pinned at a branch head.
4. The deployable form's patch to leanPCS, which leanPCS's authors have not seen, and the
   claim's resolution to the signing hash, which the program does in EIP-8141's place.

## Open (phase 7)

| question | options | what decides it |
|---|---|---|
| hash inside the proof (Q-X) | **keccak256 (chosen in the draft)**: leanVM proves Keccak natively (a `KECCAK` operation, proved by GKR) | settled unless the proof route changes |
| verifier (Q-X) | **a leanPCS PIOP contract (measured, path 5: 29,448 gas a claim in the deployable form, ~35k–69k with the proof of possession)**; a leanSTARK dependency under EIP-8288 (reserved in its draft; ~36k–105k if enabled, `cost.md`) | whether leanPCS and EIP-8288 ship, and which of leanPCS's drafts (`PCS_GAS` 5,000 on `zk-with-basic-WHIR`, `PCS_STATEMENT_GAS` 60,000 on main) |
| proof system | hash-based (WHIR), so the claim is post-quantum | measured for this statement. Path 4 (leanVM): 111,440–190,792 bytes, not zero knowledge, ~7.1M–12.2M gas in calldata alone standing on L1. Path 5 (leanPCS): zero knowledge, a 382-byte frame in the deployable form, prover ~0.3–0.5 s on 4 vCPUs |
| verifier id on the address | a dedicated `ZK_CLAIM_VERIFIER` (marks Row Z accounts); a shared aggregated-proof id | indistinguishability (spec, Security Considerations). Under EIP-8288 the claim's triple also shows the circuit's verification-key hash, so a shared circuit is needed as well |
| does Row M remain (Q-Y) | yes, for existing stealth EOAs and while the exemption holds | — |

## Plan for the circuit

Done:

- the relation and a circuit for it in Clean, proved sound and complete (`lean/`);
- the relation as a leanVM program, proved and verified locally with sizes and times recorded,
  and proved sound against leanVM's formal semantics (`leanvm/`), with the bytecode leanVM's
  verifier commits to proved equal to the program's in Lean;
- the relation as a leanPCS circuit, proved in zero knowledge with leanPCS's prover and checked
  by its PIOP contract on revm, with gas measured (`leanpcs/`);
- the same in the layout a deployment would use, a 52-byte key (`ROWZ_PIOP ‖ acct_commit`) and
  the signing hash as message, on leanPCS with a small patch (`leanpcs/deployable/`), and run
  behind the simulated chain's `ZkClaim` verifier: pay, claim, spend;
- that the leanPCS circuit's rows compute the relation over the field, from the input bits to
  the public words in the anchors, proved in Lean over leanPCS's own transcription of its
  builder, with the rows checked against the Rust's (`leanpcs/formal/`).

Next:

1. Offer the 52-byte-key layout to leanPCS's authors, with the patch as an example, so that
   the deployable form runs on leanPCS as it is.
2. Prove the wiring step for the leanPCS circuit (path 5, trust-base item 1), as leanPCS's
   `Kc3Closed` does for its membership circuit, and restate leanPCS's protocol theorems for
   this circuit. Its wiring meets `WiringCheck5`'s condition as leanPCS's Rust computes it;
   the mismatch in path 5's trust-base item 2 needs settling first.
3. Ask the leanPCS, 26495, 26508 and EIP-8288 authors about claims as protocol-level
   statements (phase 8).

# PQ Stealth Addresses — the spending layer

ERC-8441 and the agile KEM suites profile make the **viewing** side of stealth addresses
post-quantum: who received a payment stays hidden even from a quantum computer. **Spending**
still uses a secp256k1 key. This repository specifies and prototypes how a stealth account
ends up spending with a post-quantum key, on an Ethereum whose post-quantum verifier is
hash-based (leanSPHINCS, Hegota's native accounts).

> **First draft, end to end.** It has a specification, a prototype on a simulated chain,
> independent vectors, and notes on motivation and cost. Row Z's claim has a circuit with
> machine-checked soundness and completeness (Lean, Clean), a leanVM program proved sound in
> Lean against leanVM's own semantics, and a zero-knowledge proof on leanPCS checked by its EVM
> contract, in the frame layout a deployment would use, its circuit proved in Lean.
> Nothing is reviewed. The base layer it
> targets (EIP-8141 frame transactions and their set-key operation, EIP-8288 aggregation, the
> leanPCS draft, ethresear.ch 26495 / 26490 / 26508) is a set of drafts. The plan lives on the
> `PLAN` branch, which is never merged.

| | Row M (`spend_id 0x03`, proposed) | Row Z (`0xf4`, experimental) |
|---|---|---|
| address the sender pays | `address(stealth_pk)`, as `0x01` and ERC-8441 today | `keccak256(0x50 ‖ ZK_CLAIM_VERIFIER ‖ acct_commit)[12:]` |
| bytes added to the announcement | **0** | **0** |
| first transaction | the canonical EOA migration tx: ECDSA once, installs a per-account leanSPHINCS key | a ZK proof of `msk`, installs a per-account leanSPHINCS key |
| later spends | an ordinary leanSPHINCS account | same |
| funds depend on the KEM | until the claim | no |
| needs from the protocol | an ECDSA cutoff that exempts never-seen keys | a claim verifier (none yet) |
| existing ERC-8441 / ERC-5564 stealth EOAs | claimed in place | — |
| claim proof bytes (measured here) | 7,953 (stand-in: ECDSA 65 + SLH-DSA-128s pk 32 + sig 7,856) | a 382-byte leanPCS proof frame that signs its transaction, 29,448 gas, zero knowledge (`leanpcs/deployable/`); a leanVM proof of 111,440–190,792 bytes, not zero knowledge (`leanvm/`) |
| claim relation | — | a Clean circuit, proved sound and complete in Lean (`lean/`); a leanVM program, proved sound against leanVM's formal semantics (`leanvm/`); a leanPCS circuit, proved in Lean to compute the relation over the field, its wiring taken as given (`leanpcs/formal/`) |

## What is here

| path | what it is |
|---|---|
| `spec/ERC-SSSS-pq-spending.md` | the ERC draft: rows for the agile-suites profile's `spend_id` table, wallet rules, migration, rotation and recovery, security |
| `docs/why-sap.md` | why a stealth address protocol at all, and how it compares with Railgun and Privacy Pools v2 |
| `docs/cost.md` | the same flows costed across designs, each figure sourced |
| `docs/row-z.md` | the zero-knowledge claim: statement, proof routes, what the Lean circuit, the leanVM program and the leanPCS circuit prove and what they do not |
| `lean/` | Row Z's relation and claim circuit in Clean (Lean 4): byte-level spec, circuit, soundness and completeness proofs, vector checks |
| `leanvm/` | the Row Z claim as a leanISA program, run, proved and verified with leanVM's prover; `leanvm/formal` proves it sound against leanVM's formal specification (Lean 4), and that the bytecode leanVM's verifier commits to is the program proved |
| `leanpcs/` | the Row Z claim as a leanPCS proof frame: its circuit, a zero-knowledge proof by leanPCS's prover, and leanPCS's PIOP contract checking it on revm, with gas; in leanPCS's membership layout, on leanPCS as it is |
| `leanpcs/deployable/` | the same in the layout a deployment would use: the key `ROWZ_PIOP ‖ acct_commit`, the signing hash as message. leanPCS takes only its membership layout, so this runs on leanPCS with a small patch (`leanpcs-52-byte-key.patch`) |
| `leanpcs/formal/` | Lean, no Mathlib: the leanPCS circuit's rows (the two hashes, the packing, the anchors), over the field, put `acct_commit` into the statement's public words, on leanPCS's own Lean transcription of its builder (vendored); `lake exe rowz-rows` checks that they are the Rust's rows |
| `crates/spending` | the prototype: wallet roots, Row M, Row Z, frame transactions as structure, a simulated chain |
| `crates/core`, `ec`, `kem`, `per-payment` | unchanged copies of the ERC-8441 (schemeId 3) crates, used for the end-to-end migration test |
| `vectors/spending/vectors.json` | Row M and Row Z vectors from `tools/gen_vectors.py`, which does not use `crates/` |
| `vectors/section-*.json` | ERC-8441's vectors, shared unchanged |
| `tools/cost_estimates.py` | authorisation-cost estimates with and without EIP-8288 aggregation; `--check` holds `docs/cost.md` to them |
| `tools/check_shared.py` | checks the shared files against `tools/shared_with_scheme3.json` |
| `tools/gen_lean_vectors.py` | writes `lean/RowZ/Vectors.lean`, `leanvm/formal/RowZVm/Vectors.lean` and `leanpcs/formal/RowZPcs/Vectors.lean` from the vectors; `--check` holds them current |
| `tools/gen_leanvm_claim.py` | writes the claim program for leanVM's prover (`leanvm/src/program.rs`) and for the proof (`leanvm/formal/RowZVm/Program.lean`) from one table |

## Run it

```bash
cargo test --workspace
```

```bash
python3 tools/gen_vectors.py --check
```

```bash
python3 tools/check_shared.py
```

The Lean part needs [elan](https://github.com/leanprover/elan). Lake downloads Clean's and
Mathlib's prebuilt libraries:

```bash
cd lean && lake exe cache get && lake build
```

The leanVM part pulls leanVM's prover (Rust) and its formal packages (Lean, no Mathlib) at a
pinned revision:

```bash
cd leanvm && cargo run --release
```

```bash
cd leanvm/formal && lake build
```

The leanPCS part pulls leanPCS (Rust) at a pinned revision of its `zk-with-basic-WHIR` branch.
The prototype uses it as it is. The deployable form fetches the same revision and patches it
first:

```bash
cd leanpcs && cargo run --release
```

```bash
cd leanpcs/deployable && ./vendor.sh && cargo run --release
```

The proof that the circuit's hashes compute the relation needs only Lean:

```bash
cd leanpcs/formal && lake build && lake exe rowz-rows
```

`crates/spending/tests/end_to_end.rs` runs the whole flow:

1. Pay an ERC-8441 stealth address and scan it, with the real ERC-8441 crate.
2. Claim the address under Row M.
3. Watch the chain refuse a transaction signed by the old ECDSA key.
4. Sweep with the post-quantum key.

The same file checks that a claim has exactly the shape of an ordinary EOA's migration
transaction. It also checks the three ECDSA cutoff policies, and Row Z's resistance to
outsiders and to front-running.

## Stand-ins and placeholders

- **leanSPHINCS → SLH-DSA-SHA2-128s** (RustCrypto `slh-dsa`). Same shape: stateless,
  hash-based, a 32-byte public key, deterministic keygen from seeds. Different sizes.
- **Frame transactions** are modelled as structure. The signature hash is a placeholder, not
  EIP-8141's.
- **Verifier ids** are placeholder 20-byte values.
- **Hegota devnet → `sim::Chain`**. It enforces only the rules the rows depend on, and models
  no gas.
- **Row Z proof → `InsecureClearProof`** in `crates/spending`'s tests. It carries the witness
  in the clear. `leanpcs/deployable/` runs the same simulated chain with its zero-knowledge
  proof in that place; `leanvm/`'s proofs, which are not zero knowledge, are not run there.
- **`ROWZ_PIOP`**, the leanPCS PIOP contract's address in `leanpcs/`, is a placeholder too.
  `leanpcs/deployable/` takes each vector's 40-byte `sighash` as the transaction's signing
  hash, which it puts in place of the frame's zero message as EIP-8141 would.

## Related

- `pq-stealth-scheme3-public`: ERC-8441, the per-payment hybrid KEM this builds on.
- `pq-stealth-scheme5-public`: channels and memos.
- `kem-agi-4-privacy`: the agile KEM suites ERC, whose `spend_id` table these rows extend.
- `PQ_SA_Reference`: Spirit (lattice one-time keys), kept as research only.

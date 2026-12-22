# Row Z: the zero-knowledge claim

**Status: design only.** `crates/spending/src/row_z.rs` holds the address form and checks the
relation in the clear (`relation_holds`). `InsecureClearProof` puts the witness in the clear so
that the simulated chain can run a claim. It reveals `msk` and exists only for tests. Phase 7
of `PLAN.md` builds the circuit.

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
relation: acct_commit = keccak256("pqsap/spend/zk-acct/v1" ‖ keccak256("pqsap/spend/zk-c/v1" ‖ msk) ‖ ss)
```

The relation is two hash invocations over at most 86 bytes of input, which is a small
circuit. `sighash` and `pq_pk` are bound only as public inputs, so a proof made for one key
cannot install another. The test `row_z_claims_resist_outsiders_and_front_running` checks this
with the stand-in proof.

## The route: leanVM under EIP-8288 (Q-X default, v7.3)

The claim is proved in **leanVM**, the hash-based zkVM of the Lean Ethereum project. Its field
is binary, GF(2^192). It uses WHIR as its polynomial commitment, proves Keccak natively, and
claims 128-bit ROM soundness. The proof reaches the chain in one of two ways:

| route | what goes on chain | cost of a claim (estimate, `cost.md`) | status |
|---|---|---|---|
| EIP-8288 leanSTARK dependency | triple `(LEANSTARK_SCHEME, claim_digest, vk_hash)`; the STARK travels in the mempool and is aggregated into the block's proof | 36,000–100,680 with the proof of possession | `LEANSTARK_SCHEME` reserved in EIP-8288's draft |
| leanPCS (draft EIP, 2026-11-01) | the PIOP checked by an EVM contract; the PCS openings as an EIP-8288 dependency `(LEANPCS_SCHEME, statement, PCS_VK_HASH)` at 60,000 gas | ~97,000–160,000 with the proof of possession, from leanPCS's old figures for other statements | draft; the prototype is not zero knowledge; its README warns it is unreviewed |

Both need the claim proof to be **zero knowledge**, since it hides `C` and `ss`. leanVM's
published figures are for signature aggregation (for example, 500 leanSPHINCS signatures:
362.0 KiB, 1.238 s to prove on an M4 Max), not for a statement like this one. Phase 7 measures
it.

**Visibility.**
- Under the leanSTARK route, the triple carries the claim circuit's `vk_hash`.
- Under leanPCS, the triple carries the shared `PCS_VK_HASH`, but the PIOP contract it calls is
  Row Z's own.

Either way a claim is recognisable as a Row Z claim unless the circuit or contract is shared
with other uses (PLAN D28).

**A conflict to resolve:** EIP-8288 mentions KoalaBear (its trace limit of 2^24), while the
leanVM and leanPCS repositories describe the binary field. They may be two generations of the
design. This draft follows the repositories.

## Writing the circuit: Clean (candidate, PLAN Q-C)

[Clean](https://github.com/Verified-zkEVM/clean) is zkSecurity's Lean 4 DSL for zk circuits.
Every gadget in it carries machine-checked soundness and completeness proofs against a Lean
spec. It is MIT-licensed and funded by the Verified-zkEVM grant. For a statement of two hash
calls, a proof that the circuit is neither under- nor over-constrained is worth having in the
ERC.

**It cannot produce a leanVM claim today** (README and zkSecurity blog, read 2026-12-22):

- it has no Keccak, SHA-256 or SHA3 gadget; its verified gadgets include Poseidon (arity 1,
  BN254) and 8-bit addition;
- it targets prime-field AIR, with Plonky3 code generation in progress and R1CS / stwo on the
  roadmap;
- binary fields are a roadmap item only ("Support Binius"), and nothing links it to leanVM.

The usable paths:

| path | what it gives | cost |
|---|---|---|
| 1. Clean as the verification layer | the relation and the circuit's design specified and proved sound in Lean; the leanVM program written against that spec | no end-to-end guarantee that the leanVM program matches the Lean circuit |
| 2. Clean → Plonky3, wrapped in a STARK for the leanSTARK route | a fully verified circuit, on chain via EIP-8288 (its Rationale allows client-side wrapping) | a Keccak gadget to write and verify; a recursion layer; larger prover cost |
| 3. contribute to Clean | a verified Keccak gadget and a binary-field / leanVM backend | the most work, shared with every Keccak user |

Default: path 1 now; path 3 if the Clean maintainers are interested; choose between a native
leanVM program and path 2 in phase 7.

## Open (phase 7)

| question | options | what decides it |
|---|---|---|
| hash inside the proof (Q-X) | **keccak256 (chosen in the draft)**: leanVM proves Keccak natively (a `KECCAK` operation, proved by GKR) | settled unless the proof route changes |
| verifier (Q-X) | a leanSTARK dependency under EIP-8288 (reserved in its draft; ~36k–101k gas per claim if enabled, `cost.md`); a contract verifier until then | whether the 26508 / EIP-8288 authors accept claim statements; a standalone proof's size and gas on L1 |
| proof system | hash-based (STARK / FRI family), so the claim is post-quantum | proof size: no figure for this statement yet. The only PQ proof figures in hand are GordieHowe's stand-in circuit (55.5–123.9 KiB, author's), so a standalone claim on L1 is likely ~2–5M gas in calldata alone at 40 gas per byte (estimate) |
| verifier id on the address | a dedicated `ZK_CLAIM_VERIFIER` (marks Row Z accounts); a shared aggregated-proof id | indistinguishability (spec, Security Considerations). Under EIP-8288 the claim's triple also shows the circuit's verification-key hash, so a shared circuit is needed as well |
| does Row M remain (Q-Y) | yes, for existing stealth EOAs and while the exemption holds | — |

## Plan for the circuit

1. Write the relation as a leanVM program (two keccak256 calls), zero knowledge.
2. Prove and verify locally. Record the proof size and the verifier time.
3. Put the verifier behind `native::VerifierId::ZkClaim` in the simulated chain, replacing
   `InsecureClearProof`.
4. Ask the 26495, 26508 and EIP-8288 authors about claims as protocol-level statements
   (phase 8).

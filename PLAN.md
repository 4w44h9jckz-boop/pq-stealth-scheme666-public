# PLAN — post-quantum spending for stealth addresses

> **This file lives on the `PLAN` branch only. The `PLAN` branch is never merged.**
> It is the working plan for the repository: decisions, open questions and phases.
> Code, spec and vectors land on feature branches off `main`; this branch tracks
> what we intend and what we have decided, and is updated as answers come in.

Status: **DRAFT v0 — awaiting answers to §6 (open questions).** Nothing below is decided
unless it says *decided*.

---

## 1. Goal

ERC-8441 (`schemeId` 3, repo `pq-stealth-scheme3-public`) and the channel/blob drafts on top
of it (`schemeId` 5, repo `pq-stealth-scheme5-public`) make the **announcement layer**
post-quantum. Both say the same thing about spending:

> Spending still uses secp256k1 ECDSA and remains vulnerable to a quantum attacker.

This repository closes that gap: a stealth-address scheme whose **one-time spending key is
post-quantum**, so a CRQC gets neither the link (announcement) nor the money (spend).
Deliverables follow the same shape as the scheme3/scheme5 public repos: an ERC draft in
ERCs-repo format, a Rust implementation, independently generated test vectors, and gas
measured on real transactions.

## 2. What already exists (sources read for this plan)

| source | what it gives us |
|---|---|
| `PQ_SA_Reference` — `spec/ERC-YYYY-pq-spending.md` (§4), `docs/scheme-6.md`, `crates/spirit`, `crates/spending` | The full working-repo design of the PQ-spending rung ("schemeId 6"): Spirit (ePrint 2023/1148, without-key-exposure variant) — one-time keys are ML-DSA-style keys derived **key-homomorphically** from the master public key + a KEM shared secret. Rust port of the authors' C with byte-parity KATs (`c-compat`), `OPKGen` / `Track` / `OSKGen` / consuming `sign`, a hoisted global matrix for scanning, conformance rows V6-06…V6-16. `announce()` deliberately **refuses** (`AddressMappingOpen`). |
| `PQ_SA_Reference` — `spec/DECISIONS_20260823_scheme6.md`, `notes/fork_cost_20260824.md` | Author decisions: two-track parameters (Track R = Spirit doubled γ, KAT-parity oracle; Track D = FIPS-204-conformant signatures from Spirit-rerandomised keys, gated behind a soundness check). `ml-dsa` fork measured at ~105–130 lines (Variant A, tr 64→32) + 6 new `hybrid-array` sizes; osk double-range codec lives in the stealth crate. |
| `PQ_SA_Reference` — `notes/spirit_open_analysis_20260820.md` | Open security analysis: S14 multi-target MSIS under a global `A`; S15 seven known defects in Spirit paper/artifact; S16 one-time key's `[−2η,2η]` distribution never estimated; S17 our two deviations unchecked against the proofs. |
| `PQ_SA_Reference` — `harness/ntt`, §7 | On-chain lattice verification priced in **millions of gas** (ZKNOX ETHDILITHIUM / Kohaku `pq-account` 4.9M–8.4M per validation, hybrid). |
| `pq-stealth-scheme3-public` | The **current public announcement layer**: ERC-8441, ML-KEM-1024 + secp256k1 ECDH hybrid, 1 634 B meta-address, 1 602 B announcement, `ct` in `ephemeralPubKey`, 1-byte view tag. Crates `core`/`ec`/`kem` (ML-KEM-1024, ACVP-checked), Python independent vector generator, Anvil gas harness, CI incl. weekly NIST ACVP workflow. |
| `pq-stealth-scheme5-public` | The pattern for **building on top of ERC-8441 without forking it**: options entry under a new `schemeId`, shared crates kept byte-identical (`tools/shared_with_scheme3.json` + `check_shared.py`), vectors that reuse ERC-8441's rows. |

Key gap between the two lines: the reference's schemeId 6 sits on **stock ML-KEM-768, no
hybrid, non-hybrid view tag, no address mapping**; the public line has moved to
**ML-KEM-1024 + ECDH hybrid (ERC-8441)**. This repo has to reconcile them.

## 3. The two blockers the reference left open (carried forward)

1. **Address mapping (ref §4.6) — gates emission.** A one-time ML-DSA key (1 952 B at cat. 3)
   is not a 20-byte address, and an EOA can only be controlled by secp256k1. Every option is
   account abstraction. Reference decision: **(a) CREATE2 counterfactual ERC-4337 account**
   whose init code commits to `opk`, deployed on first spend; factory address, creation-code
   hash and salt construction must be **normative constants of the schemeId**. Kohaku's
   `pq-account` (ZKNOX) is the closest existing shape but requires *both* ECDSA and PQ
   signatures and has a VERSION-in-salt hazard — a PQ-only variant is needed.
2. **Parameter set — gates deployment.** Spirit's doubled γ (only config with correctness
   evidence, but rejected by stock FIPS 204 verifiers on 4 counts) vs. FIPS-204-conformant
   signing from rerandomised keys (verifier-compatible, 3.8–5.3× signing iterations,
   soundness at doubled secret norm unproven).

Plus a third that the reference parked and a *public* spec cannot: **§7 cost** — every spend
verifies a lattice signature on chain at millions of gas.

## 4. Proposed approach (DRAFT — pending §6)

Default proposal, to be confirmed or replaced:

- **Construction:** Spirit-style key-homomorphic ML-DSA one-time keys (the reference's
  §4.7 `OPKGen`/`Track`/`OSKGen`), with the reference's two mandatory deviations (global CRS
  `rho = keccak256("pq-stealth/crs/v1")`; per-one-time-key signing seed).
- **Announcement layer:** compose with **ERC-8441** (ML-KEM-1024 + ECDH hybrid) rather than
  restate a bare ML-KEM-768 KEM — so the shared secret that drives `OPKGen` is ERC-8441's
  payment secret under a new domain separator (scheme5's trick: same combiner, different DS).
  Meta-address = ERC-8441 keys + `t1 ‖ t0` (published under a new `schemeId`).
- **Address mapping:** CREATE2 counterfactual PQ-only ERC-4337 account with pinned factory /
  code hash / salt; spec + Solidity + Foundry tests.
- **Parameters:** ship Track R (doubled γ, KAT parity) as reference; spec Track D as the
  deployment profile once the soundness check is done.
- **Shared code:** `crates/core`, `ec`, `kem` byte-identical to scheme3 (checked by
  `check_shared.py`), port `crates/spirit` + `crates/spending` from the reference.

## 5. Phases (DRAFT)

| # | phase | output | exit criterion |
|---|---|---|---|
| 0 | **Plan & decisions** | this file, answers to §6 recorded under §7 | every §6 question answered or explicitly deferred |
| 1 | **Scaffold** | workspace copied from scheme3 (core/ec/kem shared + `check_shared.py`), CI, licences | `cargo test --workspace`, selftests and shared-file check green |
| 2 | **Spec draft** | `spec/ERC-SSSS-pq-spending.md` in ERCs format: keys, meta-address, announcement, sender, scanner, `OPKGen`/`Track`/`OSKGen`, spend, address mapping, security considerations (incl. S14–S17 honestly stated) | internally consistent; every MUST has a vector row or a named reason |
| 3 | **Lattice core** | port `pqsa-spirit` (+ `ml-dsa` fork / `hybrid-array` sizes if we go fork-plus-trait), KAT parity in `c-compat` | 36 KATs byte-exact; conforming build round-trips |
| 4 | **Spending crate** | keygen, sender, bind/scan (hoisted A), `OSKGen`, consuming `sign`, `verify`, `announce` (once mapping is decided) | scheme vectors pass; cross-category refusal; zeroisation story |
| 5 | **Vectors** | Python generator independent of Rust (incl. an independent Spirit/ML-DSA derivation — the reference has none), `vectors/PLAN.md` | `gen_vectors.py --check` clean; Rust runs every row |
| 6 | **Contracts** | PQ-only account + factory (CREATE2), on-chain verifier choice, Foundry tests | deploy-on-first-spend works on Anvil |
| 7 | **Gas harness** | registration, announcement, fund, **spend** (incl. account deployment + PQ verification) measured on Anvil | `bench.py all --check` re-derives every figure |
| 8 | **Docs & demo** | README in the scheme3/5 style, integrator notes | fresh-clone smoke test |

## 6. Open questions (need answers before Phase 1)

Q1. **Construction.** Spirit-style key-homomorphic ML-DSA (reference schemeId 6), or
    something else — e.g. ZK-proof-based spending (prove knowledge of a PQ master secret and
    the KEM-derived relation; hash-based, cheaper per the SPHINCS−/STARK line), or a
    one-time account owned by a long-term PQ key (simple, but spends are linkable)?

Q2. **Announcement layer.** Compose with ERC-8441 (ML-KEM-1024 + ECDH hybrid, like scheme5
    does), or keep the reference's stock ML-KEM-768 with no hybrid?

Q3. **Parameter set.** Track R (Spirit doubled γ, KAT parity) only; Track R + Track D
    (FIPS-204-conformant signatures, verifier-compatible with ZKNOX/Kohaku); or FIPS 204 only?

Q4. **Scope.** Spec + Rust + vectors only (like the reference — announce still refuses), or
    the full stack incl. the CREATE2 PQ-only account, on-chain verifier and spend-gas harness?

Q5. **schemeId.** The reference uses 6; scheme5-public already uses 5. Is the target `6`, and
    is "666" just the repo name? One `schemeId` for all three security categories (ref) or
    one per category (ref §4.5 says the latter is the right shape)? Which categories?

Q6. **Lattice core implementation.** Port the reference's hand-rolled `pqsa-spirit` as is, or
    do the measured `ml-dsa` fork (Variant A, ~105–130 lines) + upstream `hybrid-array` PR?

Q7. **Kohaku alignment.** Should the account/factory be designed to fit Kohaku `pq-account`
    (ERC-4337 `BaseAccount`, `setKey`/`verify` verifier interface), and is there a contact?

Q8. **Security analysis.** Are S14 (multi-target under global A) and S16 (one-time key
    distribution estimate) in scope here, or stated as open in Security Considerations?

Q9. **Authors / ERC header** — same author list as ERC-8441?

Q10. **Branch workflow** — feature work on `claude/*` branches → PRs into `main`; `PLAN` is
    updated alongside but never merged. OK?

## 7. Decisions log

_(empty — answers to §6 are recorded here with date and who decided)_

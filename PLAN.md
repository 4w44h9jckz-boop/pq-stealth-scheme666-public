# PLAN — post-quantum spending for stealth addresses

> **This file lives on the `PLAN` branch only. The `PLAN` branch is never merged.**
> It is the working plan for the repository: decisions, open questions and phases.
> Code, spec and vectors land on feature branches off `main`; this branch tracks
> what we intend and what we have decided, and is updated as answers come in.

Status: **DRAFT v2 — rounds 1 and 2 recorded in §7; remaining questions in §6 have defaults.**
Nothing below is decided unless it says *decided*.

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

## 4. Approach (v1, after round-1 answers)

Two decisions reshape the reference's design (§7, D1–D2):

- **Smart account first, construction later (D1).** The stealth address is a counterfactual
  **smart account**; how its owner authorises a spend is a pluggable *authoriser* behind a
  fixed interface. Spirit (key-homomorphic ML-DSA), ZK-proof spending, or anything else is a
  later choice of authoriser — not baked into the account, the address derivation or the wire.
- **Viewing-agnostic (D2).** The spending layer does not care how the payment was found. Any
  viewing layer (ERC-8441 / schemeId 3, scheme5 channels and memos, classical schemeId 1, a
  future one) hands it a per-payment secret, and the spending layer derives everything it
  needs from that secret under its own domain separator. No KEM is restated here.

Resulting layering:

```
viewing layer (any)            spending layer (this repo)                     chain
─────────────────────          ─────────────────────────────────────────     ──────────────
finds payment, yields   ──ss──▶ spend_secret = KDF("pq-stealth/spend/v1", ss)
per-payment secret ss           auth_pub  = Authoriser.derive_pub(spend_meta, spend_secret)
                                salt      = H(DS_salt ‖ authoriser_id ‖ auth_pub)
                                address   = CREATE2(FACTORY, salt, INIT_CODE_HASH)   ──▶ stealthAddress
recipient (spend)               auth_sk   = Authoriser.derive_sk(master, spend_secret)
                                sig/proof = Authoriser.sign(auth_sk, userOp)          ──▶ deploy-on-first-spend,
                                                                                         validate via verifier
```

- **Account:** minimal ERC-4337 account, PQ-only (no ECDSA co-signature, unlike Kohaku
  `pq-account`), deployed by a factory via CREATE2 on first spend, funded by the payment
  itself. `validateUserOp` delegates to a verifier contract selected by `authoriser_id`.
- **Normative constants:** factory address, init-code hash, salt construction and
  `authoriser_id` registry are pinned per spec version; changing any is a new version /
  `schemeId`, never a silent bump (ref §4.6 fund-loss hazard).
- **First authoriser:** to be chosen after the account exists (Q-A below). Spirit with
  **Track R + Track D** parameters is the leading candidate (D3).
- **Shared code:** `crates/core`, `ec`, `kem` byte-identical to scheme3 for the ERC-8441
  adapter; the spending crates depend on the viewing layer only through `ss`.

## 5. Phases (v1)

| # | phase | output | exit criterion |
|---|---|---|---|
| 0 | **Plan & decisions** | this file; §6 answered or deferred | round-2 answers recorded |
| 1 | **Scaffold** | Cargo workspace + Foundry project, CI, licences; shared crates from scheme3 with `check_shared.py` | `cargo test`, `forge test`, selftests green |
| 2 | **Spending-layer spec, account part** | `spec/ERC-SSSS-pq-spending.md`: viewing-agnostic `ss` interface, `spend_secret` KDF, authoriser interface, salt/CREATE2 derivation, account + factory behaviour, registration of the spending meta-key, deploy-on-first-spend, security considerations | every MUST has a vector row or test, or a named reason |
| 3 | **Smart account + factory** | Solidity: PQ-only ERC-4337 account, CREATE2 factory, verifier interface; a **test authoriser** (non-PQ, test-only) so the account is exercised before a PQ one is chosen | Anvil: counterfactual address → fund → deploy-on-first-spend → transfer out |
| 4 | **Rust spending crate (generic)** | address derivation, `spend_secret`, authoriser trait; adapters: ERC-8441 (`ss_3`), scheme5 channel memo secret | vectors pin address derivation from fixed `ss` for each adapter |
| 5 | **Authoriser decision + first PQ authoriser** | choose construction (Spirit / ZK / other); if Spirit: port `pqsa-spirit` + spending from the reference, Track R first, Track D behind its soundness check | round-trip sign → on-chain verify on Anvil |
| 6 | **Vectors** | independent Python generator, `vectors/PLAN.md` | `gen_vectors.py --check` clean; Rust and Solidity both run them |
| 7 | **Gas harness** | registration, announcement (per viewing layer), fund, **first spend incl. deployment**, later spends | `bench.py all --check` re-derives every figure |
| 8 | **Docs & demo** | README in scheme3/5 style, integrator notes | fresh-clone smoke test |

## 6. Open questions — round 2

Q-A. **First PQ authoriser** — deferred by D1 until the account exists (phase 5). Candidates:
     Spirit (key-homomorphic ML-DSA, reference code exists), ZK-proof spending, other.

Q-B…Q-E answered in round 2 — see §7 D5–D8.

Q-F. **`schemeId` / naming.** Is "666" just the repo name? Default: spending meta-key entry
     gets a placeholder `schemeId` (not 6, which the reference used for a different design);
     spec file `ERC-SSSS-pq-spending.md` until a number exists.

Q-G. **Security analysis** (ref S14 multi-target under global A; S16 one-time key
     distribution) — in scope here or stated as open? Only relevant if Q-A = Spirit.

Q-H. **Authors / ERC header** — same author list as ERC-8441?

Q-I. **Branch workflow** — feature work on `claude/*` branches → PRs into `main`; `PLAN` is
     updated alongside but never merged. OK?

## 7. Decisions log

Round 1 (2026-12-22, repo owner):

- **D1 — smart account first, construction later.** Build the stealth address as a smart
  account with a pluggable authoriser; choose Spirit vs. alternatives afterwards.
- **D2 — viewing-agnostic.** The spending layer consumes a per-payment secret from any
  viewing layer and does not fix a KEM.
- **D3 — parameters: Track R + Track D** (if/when the authoriser is Spirit): doubled-γ
  reference with KAT parity, plus a FIPS-204-conformant deployment profile gated on the
  soundness check.
- **D4 — scope: full stack.** Spec, Rust, vectors, contracts (account, factory, verifier),
  and a gas harness that includes the spend.

Round 2 (2026-12-22, repo owner):

- **D5 — own ERC-6538 entry for the spending meta-key**, under its own new `schemeId`
  (scheme5 options-entry pattern). Present → sender derives the PQ smart-account address;
  absent → sender falls back to the viewing scheme's ordinary address.
- **D6 — zero added announcement bytes.** The announcement is exactly what the viewing layer
  emits; only `stealthAddress` differs. The recipient (or a delegated scanner, which needs
  only public keys and `ss`) recomputes the authoriser public key and the account address.
  Consequence: an authoriser MUST be able to derive its one-time public key from public
  data + `ss` (Spirit's `OPKGen`/`Track` can; this filters candidates for Q-A), and the
  scanner's match test becomes "recomputed CREATE2 address == announced `stealthAddress`".
- **D7 — align with Kohaku interfaces.** Fresh PQ-only minimal account, but the verifier
  interface matches Kohaku `pq-account`'s (`setKey`/`verify`) so ZKNOX's deployed ML-DSA /
  Falcon verifiers can plug in. (Open sub-question for phase 3: their `setKey` stores a key
  per account; with a global CRS the per-account state can shrink to `t1_ot`.)
- **D8 — first spend paid from the account.** ERC-4337: the bundler is repaid from the
  account's received funds in the same op that deploys it (`initCode` path). No paymaster
  in the base spec (a paymaster can link the accounts it sponsors); may be added as an
  optional path later.

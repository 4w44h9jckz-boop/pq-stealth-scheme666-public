# PLAN — post-quantum spending for stealth addresses

> **This file lives on the `PLAN` branch only. The `PLAN` branch is never merged.**
> It is the working plan for the repository: why the work exists, decisions, open questions
> and phases. Code, spec and vectors land on feature branches off `main`.

Status: **DRAFT v5 (2026-12-22).** v5 adds the case for SAP at all (§3), a comparison with
post-quantum Privacy Pools and Railgun-style pools (§4), PQ UX, DevX and cost (§9–§11), and
an indistinguishability section (§7). Rows M and S are revised. Decisions are in §14 and open
questions in §13.

**How figures are marked.** *measured* = a receipt in a named repository. *author's* = quoted
from a post or README and not re-run here. *estimate* = arithmetic done in this file, with its
inputs shown. *unmeasured* = nobody has the number yet. Figures from different forks (Prague,
Osaka, bogota) are **not comparable** with each other.

---

## 1. Goal

ERC-8441 (`schemeId` 3) and the scheme5 drafts make the stealth-address **announcement
layer** post-quantum. Spending stays secp256k1 ECDSA. This repository specifies and builds
post-quantum **spending** for stealth addresses, migration of existing ones, and key
rotation and recovery. It does that only to the extent that SAP is worth having once
post-quantum pools exist, which §3–§4 argue.

## 2. Sources

| source | what it contributes |
|---|---|
| `PQ_SA_Reference` (§4 `ERC-YYYY-pq-spending.md`, `docs/scheme-6.md`, `crates/spirit`, `crates/spending`, `notes/`) | Spirit (ePrint 2023/1148): per-payment ML-DSA-style keys derived from the master public key + a KEM secret; Rust port with byte-parity KATs; open items §4.6 (address mapping), Track R/D parameters, on-chain cost, security S14–S17. |
| `pq-stealth-scheme3-public` | ERC-8441 (ML-KEM-1024 + ECDH). **Measured (Prague, Anvil):** announcement 88,440 gas; whole payment (announce, fund, spend) 130,440; registration 1,240,211; classical announcement baseline 28,313. |
| `pq-stealth-scheme5-public` | Building on ERC-8441 without forking it; 1-byte channel memos at 26,961 gas. |
| `kem-agi-4-privacy` (branch `claude/ethereum-crops-architecture-d2zzrs`) | Agile KEM suites + `spend_id` table (§10 of `erc/erc-agile-kem-suites.md`), delivery descriptor, `background/{spending,pq-privacy-kit,frame-transactions,stealth-addresses}.md`, `POST.md` (why a ciphertext is necessary), `railgun/` (PQ KEM swap measured on Railgun's own contracts), and the **on-chain census** used in §3.2. |
| ethresear.ch 26495 (Nero_eth), 26490 (Martinalli), 26508 (Babel & Camenisch), all Dec 2026 | Hegota native PQ accounts: frame transactions (EIP-8141), protocol verifiers (ECDSA, leanSPHINCS), a keystore, one-transaction EOA migration (`0xef0101`, EIP-7851) or codeless keystore records (26508), `ecrecover` handling (EIP-8151/8565 or `r = 0`). Figures in §11. |
| Miers et al., "decomposing Zerocash and Zexe-style protocols for PQ…" v0.3.1, via `kem-agi-4-privacy/background/pq-privacy-kit.md` | Modules of a PQ pool; GordieHowe proof sizes (author's) used in §11. |

## 3. Why SAP at all

### 3.1 The one thing only a ciphertext-to-stranger protocol does

`kem-agi-4-privacy/POST.md` proves that a **one-pass anonymous payment to someone the payer
has never talked to needs a ciphertext** under the receiver's key, on chain or delivered some
other way. The three ways around it are: self-payment (Tornado Cash, Privacy Pools), an
interactive invoice, or a pre-shared key (scheme5 channels). So the question is not "SAP or
pools" in general. It is: **for payments that need a ciphertext to a stranger, where should
the funds land?**

- **SAP:** at a fresh **ordinary account** that only the receiver controls.
- **Railgun-style pool:** as a **note inside the pool**; the payer must already be inside.

### 3.2 Who uses it today (measured, kem-agi census of 2026-11-26)

| protocol | on-chain notifications | trend |
|---|---|---|
| ERC-5564 canonical announcer | **296** announcements in 748 days; 260 in the last 365 days; 156 of them in June 2026 | tiny, bursty |
| Umbra | **25,556** announcements since May 2021: 867 (2021), 7,542 (2022), 8,079 (2023), 4,161 (2024), 3,886 (2025), 1,021 (2026 to 24 Nov) | declining since 2023 |
| Railgun | **≤ 316,091** note ciphertexts since May 2022 (upper bound from the commitment tree), ~190 a day | an order of magnitude more than all SAP |

Source: `kem-agi-4-privacy/bench/results/2026-11-26-*.json`, one indexer (Blockscout) or one
RPC node, mainnet only. Products that use stealth addresses **without** the canonical announcer
(for example wallets that notify through their own servers) are not in these counts and are
not measured here.

**Honest reading:** on-chain SAP usage is small and falling. The case for this work cannot rest
on current traction. It rests on §3.3–§3.4, and on the post-quantum transition changing the
cost balance in SAP's favour (§11).

### 3.3 Use cases where SAP fits better than a pool

| use case | why SAP fits | why a pool fits worse |
|---|---|---|
| **public donation / tip page, a name anyone can pay** (ENS, a profile) | any wallet, exchange withdrawal or contract pays a normal transfer + announcement | the payer must first shield into the pool, so most strangers will not |
| **payroll, grants, airdrops, DAO payouts** to recipients who registered once | the payer's existing tooling sends ordinary transfers; recipients run no server | the payer's treasury must enter the pool, and payout tooling must speak the pool |
| **non-fungible or unusual assets** (NFTs, positions, governance tokens, receipts from any contract) | the stealth address is an ordinary account, so any asset and any contract interaction works | pools support a fixed asset set and act through adapters |
| **offline or cold recipients**; **wallets restored from seed** | everything is found by scanning, and the seed recovers every key (§8) | also works by scanning, but funds sit in the pool |
| **recipients who must not depend on a proof system or an anonymity set** | no proof system, no trusted setup, no pool contract, no association-set policy | soundness of the proof system guards every pooled coin; a small pool is a small anonymity set |
| **cheap receiving** | ≈ a transfer plus one announcement per payment (§11) | a private Railgun transfer alone costs 1.07–1.37M gas today (§11); shield and unshield not measured here |

### 3.4 Where SAP is the wrong tool

- **Merchants, exchanges, payment processors:** they are online and issue invoices, so
  per-order addresses (BIP32-style) need no ciphertext and no scanning (`POST.md`).
- **Hiding the sender or the amount:** SAP hides only the receiver. Sender, amount and timing
  stay public. Use a pool.
- **Repeated payments between the same two parties:** scheme5 channels (1-byte memos) beat
  per-payment ciphertexts.
- **Holding and spending often after a CRQC:** every stealth account pays its own PQ spend
  authorisation (§11), so the intended pattern is **receive, then sweep** into a PQ main
  account or a pool.

### 3.5 Benefits, stated as claims the plan must defend

1. **Payer needs nothing new** beyond reading the registry and calling the announcer.
2. **Funds land in an ordinary account**, composable with everything on Ethereum.
3. **Fewest post-quantum dependencies:** a KEM (done: ERC-8441) and a PQ account (Hegota). No
   PQ proof system, which is the largest open cost for pools (§4.2, §11).
4. **Cheapest PQ receive path** among private-receiving options (§11).
5. **Composes with pools:** SAP is a good way *into* a pool for funds sent by strangers. The
   recipient sweeps a stealth account into a pool, which also fixes consolidation linking.

Each of these gets a section in the ERC's Motivation and a measured figure in phase 5, or it
is dropped.

## 4. SAP vs post-quantum Privacy Pools vs post-quantum Railgun-style pools

### 4.1 What each hides and needs

| | **PQ SAP** (this plan) | **PQ Privacy Pools / Tornado-style** | **PQ Railgun-style pool** |
|---|---|---|---|
| payment model | stranger pays a fresh ordinary account | **self-payment only**: deposit, later withdraw to a fresh address | private transfers between users inside the pool |
| hides | **receiver** | the deposit → withdrawal link | sender, receiver, amount (inside the pool) |
| reveals | sender, amount, timing, the announcement; consolidation links accounts | deposit and withdrawal amounts and times; anonymity set = the pool (or association set) | shield and unshield; set = the pool |
| ciphertext on chain | per payment (KEM) | **none** | per output (KEM in the note memo) |
| PQ pieces to replace | KEM ✅ (ERC-8441), spend authorisation (this repo), registry key | **proof system** (Groth16 → hash-based / STARK), withdrawal account (Hegota) | KEM (measured +30,271 gas per output for ML-KEM-768 hybrid), **proof system**, spend signature (BabyJubJub EdDSA → PQ), address format (17,420 characters with a suite list, 177 with a commitment) |
| what a CRQC breaks if not migrated | `0x01`: funds. Row M after migration: privacy only, and only if the KEM also breaks | **proof soundness → every coin in the pool** | proof soundness and BabyJubJub → every coin in the pool |
| a KEM break alone costs | privacy of past payments | nothing (no KEM) | privacy of past notes (funds safe; kem-agi Railgun scenario 5) |
| per-user spend-key rotation | per account (N transactions) | n/a (note secrets) | one key for all notes |
| payer requirements | any wallet | the payer is the recipient | payer must be shielded |
| recipient gets | ordinary account | ordinary account (after withdraw) | pool balance |

### 4.2 The structural trade

- **Pools amortise spend authorisation** across all notes in one proof, and will aggregate
  proofs across a block. SAP pays one PQ authorisation **per account**.
- **SAP needs no proof system.** Post-quantum pools need a hash-based proof that is large today
  (GordieHowe, stand-in circuit: 55.5 KiB without the signature, 123.9 KiB with ML-DSA-44
  inside, author's) until block-level aggregation (projected 7.4–9.0 KiB per payment, not
  built).
- **They compose rather than compete:** stranger → SAP account → sweep into a pool gives the
  stranger-payment property *and* pooled spending. The plan treats "sweep into a pool" as a
  first-class spend (§9).

### 4.3 Decision guide for the ERC's Motivation

| situation | use |
|---|---|
| anyone may pay me, without coordination, any asset | SAP |
| I want to hide what I spend, from whom, and how much | a pool |
| I am withdrawing my own funds to a fresh address | Privacy Pools (no SAP needed) |
| two parties paying each other repeatedly | scheme5 channel memos |
| an online merchant with invoices | per-order addresses, no SAP |
| strangers pay me and I then want pooled privacy | SAP, then sweep into a pool |

## 5. Design frame (carried from v4)

- **Spending schemes are `spend_id` rows** in `kem-agi-4-privacy`'s agile-suites ERC-5564
  profile (§10.3 there). ERC-8441 is covered by migration guidance (§8).
- **Native PQ accounts** (Hegota frame transactions + keystore), not our own account
  contract. A CREATE2 contract account is the fallback only.
- **0 bytes added** to the announcement. Every row derives the one-time address from `ss`
  and public data, so it works with any viewing layer.
- **Hash-based protocol verifiers cannot take a sender-derived key.** A sender can derive a
  per-payment secp256k1 or Spirit key, not a leanSPHINCS one. Each row is a different answer
  to that constraint.

## 6. Spending schemes

### 6.1 Row M — migrate on first claim (default, near term)

- **Receive:** the address as `0x01` derives it today, `address(spending_pk + H(ss)·G)`, a
  codeless EOA. No factory, no per-chain constants.
- **Claim (first transaction):** **exactly the canonical Hegota migration transaction** of
  whichever design ships: PROOF (ECDSA, stealth key) · PROOF (leanSPHINCS, a fresh
  per-account key derived from seed and `ss`) · VERIFY · SENDER `setKey` (26508) or keystore
  row + `0xef0101` (26495). **Nothing else in that transaction.** *(Changed in v5: the sweep
  is no longer in the same transaction; see §7.)*
- **Sweep / spend:** a later, separate transaction under the leanSPHINCS key, timed
  independently of the claim.
- **Migrates every existing ERC-8441 / scheme5 / ERC-5564 scheme-1 stealth EOA in place.**
- **Funds are safe** while the KEM holds and the stealth key stays unexposed until the claim;
  after a CRQC is feared the claim goes through a private route.
- **Lifetime limit:** it needs ECDSA-authorised `setKey` to remain available. A protocol
  cutoff that refuses ECDSA-authorised migrations would end Row M for new payments unless
  it exempts accounts whose key has never been seen (§8, protocol ask).

### 6.2 Row S — Spirit, long-term target via ML-DSA (Track D)

- **Receive:** codeless address `keccak256(0x50 ‖ VERIFIER ‖ pk)[12:]` (26508 form), with
  `pk = CRS_V1 ‖ t1_ot` derived by sender and scanner from `ss`. This resolves the
  reference's §4.6 address mapping **without a factory**.
- **Spend:** no ECDSA, ever. Funds do **not** depend on the KEM.
- **Two stages:**
  - *Track R / Spirit verifier contract (experimental):* a Solidity lattice verifier, millions
    of gas, above the public mempool's 100,000-gas validation budget (kem-agi
    `frame-transactions.md`), so it needs a private route or a builder. Study only.
  - *Track D on an ML-DSA protocol verifier (long-term target):* Track D produces **stock
    FIPS 204 ML-DSA signatures** from per-payment keys. If Ethereum adds an ML-DSA protocol
    verifier, a Row S account is spent exactly like a default ML-DSA account.
- **Blocker for indistinguishability:** every Row S key starts with the same 32-byte `rho`
  (`CRS_V1`). It blends in only under an **Ethereum-wide convention that ML-DSA accounts use a
  shared `rho`**. That convention also helps every ML-DSA user (the matrix is expanded once:
  roughly 55–68% of `Track`'s cost in the reference's measurements, and no ~20 KB expanded key
  per account) and costs the open multi-target question S14 for all of them.
- Gates: Track D soundness at doubled secret norm; an ML-DSA protocol verifier; the
  shared-`rho` convention. Until then Row S stays experimental.

### 6.3 Row Z — ZK claim (research note)

The address commits to `H(C ‖ spend_secret)` with `C` the recipient's hidden key commitment;
the claim is a PQ-sound proof of knowledge of the opening. With block-level proof aggregation
(EIP-8288, after Hegota) and a uniform verifier id and key format, this is the only route to
accounts indistinguishable from default **leanSPHINCS** accounts. Not scheduled.

### 6.4 Fallback — CREATE2 contract account

The v1–v3 design (counterfactual contract account, pluggable verifier). Built only if native
PQ accounts slip (Q-P).

## 7. Indistinguishability: which crowd a stealth account hides in

**What already leaks.** ERC-5564's `Announcement` event publishes `stealthAddress`, so an
address being a stealth address is public today. SAP's privacy claim is that the **receiver**
is hidden, by the KEM. Looking like a default account matters for (a) anything the spend
reveals beyond "an announced address spent" (wallet, scheme, timing, destination), and
(b) any future design that announces separately from the payment (`POST.md` suggests this).

| row | blends in with | stands out when |
|---|---|---|
| M | **legacy EOAs migrating to PQ** during the Hegota migration era: the claim is the same transaction | migration wave ends ("a young account that migrates in its first transaction"); the claim and the sweep are adjacent; several claims are batched or funded from one place |
| S, Track D, shared `rho` | **default ML-DSA accounts**, if the protocol verifier and the convention exist | without the convention: the 32-byte `rho` prefix marks every Row S key |
| S, Spirit verifier contract | nobody (unique verifier) | always |
| Z | default leanSPHINCS accounts, under aggregation and a uniform format | the verifier id or key format differs |

Wallet rules derived from this (go into the ERC's Security Considerations): claim with the
canonical transaction only; sweep separately and later; never batch claims of different
stealth accounts; never fund several claims from one source.

## 8. Migration of existing stealth addresses

- ERC-8441, scheme5 and ERC-5564 scheme-1 stealth addresses are EOAs, so Row M's claim
  migrates them in place.
- **Unspent stealth EOAs are better placed than ordinary EOAs:** the public key has never
  appeared, and the private key also needs `H(ss)`. A CRQC holder cannot claim them first
  while the KEM holds, **until the claim is visible**. The 26490 author cites a claimed
  ~21-second key recovery after exposure, so claims go through a private route once a CRQC is
  feared.
- **Cutoff vs pre-commitment** (TMerlini, 26495 replies): per-account pre-commitments (ERC-8373)
  cost a transaction each and can link accounts. A cutoff is better for stealth addresses
  **only if it exempts never-seen keys** (for example nonce-0 accounts with no code). That
  exemption weakens the cutoff for ordinary accounts that signed off-chain messages, so it is
  a protocol-level trade to raise in the 26495 thread, not something this ERC decides.

## 9. Post-quantum UX (Row M, end to end)

| actor | step | what they do | change vs today |
|---|---|---|---|
| recipient | setup | one ERC-6538 entry: suites + `spend_id`s; the account that writes it must already have a PQ key | spending key reused; no extra registration |
| sender | pay | look up entry, pay an ordinary address, announce | **none** |
| recipient / delegated scanner | scan | decapsulate, view tag, compare address | **none** |
| recipient | claim | one canonical migration transaction, through a private route once a CRQC is feared | new, automatic in the wallet |
| recipient | sweep / spend | later, separate leanSPHINCS transaction to a PQ main account or a pool | new; ~6.7 kB per transaction |
| recipient | recovery | seed re-derives every viewing key, stealth key and per-account PQ key | none |
| existing ERC-8441 user | migrate | the same claim on each funded stealth address | new |

**Open UX problems**

1. **Token-only accounts** have no ETH for the claim (Q-T). Options: the sender attaches ETH
   (ERC-5564's suggestion), a sponsor (links), a permit + relayer via `ecrecover r = 0`
   (26508; links to the relayer), or a pool that pays its own deposit fee in a frame.
2. **Private route** for claims after a CRQC is feared: required, and not yet infrastructure.
3. **Two transactions** (claim, then sweep) instead of one, for indistinguishability (§7).
4. **Hardware wallets** need leanSPHINCS (or, for Row S, ML-DSA) signing.
5. **Permit / ERC-1271** depend on the native design (Q-P): 26495's default code does not
   answer ERC-1271 today (replies frangio, bernalli); 26508 keeps `ecrecover` working.

## 10. Developer experience

**Wallets / SDKs: receiving is unchanged; claim and sweep are new.**

```rust
let ss  = erc8441::scan(&scanner, &ann)?;            // unchanged
let eoa = stealth::address(&spending_pk, &ss);        // unchanged (0x01 derivation)

let pq    = row_m::account_key(&seed, &ss);           // deterministic, unique per account
let claim = native::migration_tx(eoa, &stealth_sk, &pq, chain);  // canonical, nothing added
submit_private(claim)?;
// later, independently timed:
let sweep = native::pq_tx(eoa, &pq, to_pool_or_main, chain);
```

What helps:
- **Row M needs no contracts**: no factory constants, no account code to audit, no bundler.
- **It reuses the ecosystem's migration tooling**: any wallet that migrates ordinary EOAs on
  Hegota gets stealth claims with a different key derivation only.
- **JSON vectors** for every derivation, so non-Rust implementations need no Rust.

What hurts:
- **The base layer is moving:** two native designs (26495/26490 vs 26508), frame-transaction
  encoding not yet in common libraries, a tentative spec freeze. The spec stays abstract over
  "install a per-account PQ key" until Q-P is settled; prototypes run on a devnet or
  kem-agi's devnode.
- **Pitfalls named in the posts:** `0xef01` prefix checks that miss `0xef0101`; cold
  `ecrecover` with a hard-coded 3,000-gas stipend runs out of gas; an EIP-7702 authorisation
  survives a revert.
- **Key discipline is on the wallet:** per-account PQ keys must be unique, deterministic from
  the seed, never reused.
- **Row S** is the heavy part: a verifier contract, two parameter tracks, unreviewed lattice
  code.

## 11. Cost

| step | classical SAP (ERC-5564 scheme 1) | PQ SAP (ERC-8441 + Row M) | PQ SAP Row S | Railgun-style pool | Privacy Pools |
|---|---|---|---|---|---|
| register | 115,310 for 66 B (scheme3's all-nonzero baseline, Prague) | 1,240,211 for ERC-8441's 1,634 B (measured, Prague); agile-suites entry 9,996,612 for 2,825 B or 129,593 for a 31-byte commitment (measured, bogota, state gas dominates) | + `t1 ‖ t0` ≈ 4.4 KB unless derived elsewhere (estimate) | address, no registry | n/a |
| pay / receive | 28,313 announcement (measured, Prague) | 88,440 announcement; 130,440 announce + fund + spend (measured, Prague) | same as Row M | transfer 1,069,469 (Osaka) / 1,368,409 (bogota) today (measured, kem-agi) + 30,271 per output for ML-KEM-768 + the PQ proof | deposit: not measured here |
| first spend | ECDSA transfer | **claim: unmeasured.** Floor ≥ one leanSPHINCS transaction (~290k, author's) plus a keystore write | Spirit verifier: millions (reference §7; Kohaku hybrid 4.9–8.4M, author's) | proof: 55.5–123.9 KiB → ~3.6–8.1M gas of calldata alone at 64 gas/byte (estimate) before aggregation; 7.4–9.0 KiB per payment aggregated → ~0.48–0.59M (estimate, aggregation not built) | similar proof sizes for the withdrawal; today ETH pools paid relayers 224.5 ETH for 3.35 ETH of gas over 30 days (author's, kem-agi) |
| later spends | ECDSA | ≥ ~290k per leanSPHINCS transaction (author's) | as above | as above | n/a |
| comparison anchors | — | WOTS hash-based account 73,481 per transfer vs 27,382 ECDSA (author's, kem-agi frames); two-key SLH-DSA migration via a Solidity verifier 4,078,112 (measured by the 26490 author, unaudited) | — | — | — |

**Reading.** After a CRQC, every private-payment design pays for PQ authorisation. SAP pays it
**per account, once, with no proof system**, while pools pay a large proof per transaction until
aggregation exists. For receive-then-sweep, SAP should be the cheaper path. That is the claim
phase 5 must measure, not assume.

## 12. Phases (v5)

| # | phase | output | exit criterion |
|---|---|---|---|
| 0 | plan | this file; Q-O, Q-P, Q-U answered | decisions recorded |
| 1 | motivation | `docs/why-sap.md` from §3–§4 with every figure sourced; a census refresh (ERC-5564, Umbra, Railgun) and, if reachable, Privacy Pools deposit/withdraw gas | reviewed by the repo owner before any spec text |
| 2 | scaffold | Cargo workspace; shared crates from scheme3 (`check_shared.py`); local chain with frame transactions (kem-agi devnode at bogota, or a Hegota devnet) | a frame transaction runs locally |
| 3 | spec | `spec/ERC-SSSS-pq-spending.md` as a §10.3 extension of the agile-suites profile: Motivation from phase 1; Row M; Row S (experimental); §7 wallet rules; migration; rotation/recovery; Security (KEM dependence, exposure window, cutoff ask, S14–S17) | every MUST has a vector row, a test, or a named reason |
| 4 | Row M prototype | per-account key derivation; canonical claim transaction; separate sweep; migrate an ERC-8441 stealth EOA in place | claim, refuse an ECDSA tx from the old key, then sweep with the PQ key |
| 5 | cost | measure: claim, sweep, later spend, against `0x01`, `0x02` and the pool figures in §11 on the same chain | `bench.py --check` re-derives every figure; §11 updated, estimates replaced |
| 6 | vectors | independent Python generator for Row M derivations and Row S addresses | `gen_vectors.py --check` clean |
| 7 | Row S | port `pqsa-spirit` + spending; Spirit verifier contract (Track R); Track D behind its soundness check; draft the shared-`rho` convention as a separate note | sign, then PROOF-frame verify on the local chain |
| 8 | docs | README in the scheme3/5 style; integrator notes; wallet rules | fresh-clone smoke test |

## 13. Open questions (v5)

Q-U. **Is §3's case strong enough to proceed?** The census shows small, falling on-chain SAP
     use. Default: proceed, with the ERC's Motivation built on §3.3–§3.5 and phase 5's
     measured costs; revisit if phase 5 shows pools cheaper for receive-then-sweep.

Q-O. **Row M: new `spend_id` or a revision of kem-agi's `0x02`?** Default: propose Row M as
     `0x03` and suggest retiring `0x02`.

Q-P. **Native design to target:** 26495/26490 (keystore contract + `0xef0101`; EIP-7851 and
     EIP-8151 scheduled for Hegota) or 26508 (codeless protocol keystore; a proposal).
     Default: abstract the spec, prototype on what the devnet has, track both.

Q-V. **Raise two protocol asks?** (a) a migration cutoff that exempts never-seen keys (§8);
     (b) a shared-`rho` convention for ML-DSA accounts (§6.2). Default: write each as a short
     ethresear.ch reply after phase 3, not before.

Q-W. **Blending target** (§7): Row M's migrating crowd now, ML-DSA accounts later (Row S),
     leanSPHINCS accounts through ZK (Row Z)? Default: Row M now, Row S as the long-term
     target, Row Z as research.

Q-Q. **Private route** for claims after a CRQC is feared: what does the spec require?

Q-T. **Token-only stealth accounts:** which gas option goes in the base spec (§9)?

Q-A. **Build Row S now (phase 7)?** Default: yes, experimental.

Q-G. Spirit security (S14, S16): stated as open.

Q-K. **Recovery in the base spec:** none, virtual-key policy (26508), or the keystore
     contract's own policy (26495)?

Q-L. **Spend-side delay** against a stolen master?

Q-N. **Per-account PQ key scheme for Row M:** leanSPHINCS only, or also ML-DSA for HSMs?

Q-F. Naming: no new `schemeId`; spec file `ERC-SSSS-pq-spending.md`. Q-H: ERC-8441 author
     list. Q-I: feature work on `claude/*` → PRs into `main`; `PLAN` never merged.

## 14. Decisions log

Round 1 (2026-12-22, repo owner):

- **D1 — smart account first, construction later.** *Superseded in form by D9; the signing
  scheme stays pluggable.*
- **D2 — viewing-agnostic.** *Kept; expressed as `spend_id` rows (D10).*
- **D3 — Track R + Track D** for Spirit. *Kept; Track D is now Row S's long-term target (D16).*
- **D4 — scope: full stack.** *Kept.*

Round 2 (2026-12-22, repo owner):

- **D5 — own ERC-6538 entry for the spending key.** *Superseded by D10.*
- **D6 — zero added announcement bytes.** *Kept, every row.*
- **D7 — Kohaku `pq-account` verifier interface.** *Superseded by D9; fallback only.*
- **D8 — ERC-4337, first spend paid from the account.** *Superseded by D9 (frame transactions
  pay from the account); paymaster still excluded.*

Round 3 (2026-12-22, repo owner):

- **D9 — native PQ accounts** (Hegota frame transactions + keystore); CREATE2 contract account
  as fallback only.
- **D10 — spending schemes are `spend_id` rows** in kem-agi's agile-suites ERC-5564 profile;
  ERC-8441 covered by migration guidance.
- **D11 — Row M is the default**; it also migrates existing stealth EOAs in place. Row S optional.
- **D12 — race rules:** claim before or at the first spend; private route once a CRQC is
  feared. *"Prefer a cutoff" amended by D15.*
- **D13 — SAP's role:** receive from strangers into ordinary accounts; optimise for
  receive-then-sweep.

Round 4 (2026-12-22, repo owner, approving the v5 changes):

- **D14 — Row M's claim is exactly the canonical migration transaction**, with nothing added;
  the sweep is a separate, later transaction.
- **D15 — a cutoff is acceptable only if it exempts never-seen keys**, otherwise Row M ends with
  the migration era; raised as a protocol ask, not decided here.
- **D16 — Row S's long-term target is Track D on an ML-DSA protocol verifier with a shared-`rho`
  convention**; the Spirit verifier contract stays experimental.
- **D17 — the ERC must motivate SAP explicitly** (use cases, users, benefits, PQ UX, DevX, cost)
  and compare it with PQ Privacy Pools and PQ Railgun-style pools; this precedes spec text
  (phase 1).

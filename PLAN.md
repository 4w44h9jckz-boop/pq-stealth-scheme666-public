# PLAN — post-quantum spending for stealth addresses

> **This file lives on the `PLAN` branch only. The `PLAN` branch is never merged.**
> It is the working plan for the repository: why the work exists, decisions, open questions
> and phases. Code, spec and vectors land on feature branches off `main`.

Status: **DRAFT v6 (2026-12-22).** v6 corrects v5's comparison after checking Railgun's and
Privacy Pools' own docs and contracts: Privacy Pools v2 has private transfers (v5 said
self-payment only); Railgun's contracts accept shields to another user (v5 said the payer must
already be in the pool); "any wallet can pay" was false; v5 compared unlike flows and left out
protocol fees and past-privacy exposure. §3, §4 and §11 are rewritten; decisions in §14, open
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
| docs.railgun.org, docs.privacypools.com (read 2026-12-22) | Fees, trust model, assets, chains, PPOI, ASP, ragequit, Privacy Pools v2 transfers and notes (§4). Privacy Pools partly via a summary of its long docs file. |
| Miers et al., "decomposing Zerocash and Zexe-style protocols for PQ…" v0.3.1, via `kem-agi-4-privacy/background/pq-privacy-kit.md` | Modules of a PQ pool; GordieHowe proof sizes (author's) used in §11. |

## 3. Why SAP at all

### 3.1 What problem SAP solves, precisely

`kem-agi-4-privacy/POST.md` shows that a **one-pass anonymous payment to someone the payer has
never talked to needs a ciphertext** under the receiver's key, on chain or delivered some
other way. The ways around it are self-payment (Tornado Cash style), an interactive invoice,
or a pre-shared key (scheme5 channels).

**Shielded pools need that ciphertext too, for every transfer to someone else.** Railgun and
Privacy Pools v2 both carry encrypted notes to recipients (§4). So SAP is not the only
protocol for paying strangers privately. The question is narrower:

> For a payment to a stranger, should the funds land in a fresh **ordinary account**
> (SAP), or as a **note inside a pool** (Railgun, Privacy Pools v2)?

Both hide the receiver. They differ on what else is hidden, who the payer must be, what the
funds then depend on, and what they cost (§4).

### 3.2 Who uses it today

| protocol | measured usage | source and limits |
|---|---|---|
| ERC-5564 canonical announcer | **296** announcements in 748 days; 260 in the last 365 days; 156 in June 2026 alone | kem-agi census 2026-11-26, Blockscout, **mainnet only** |
| Umbra | **25,556** announcements since May 2021: 867 (2021), 7,542 (2022), 8,079 (2023), 4,161 (2024), 3,886 (2025), 1,021 (2026 to 24 Nov) | same; **mainnet only**, Umbra also runs on L2s, not counted |
| Railgun | **≤ 316,091** note ciphertexts since May 2022, ~190 a day | same, one RPC node, upper bound; **mainnet only**, Railgun also runs on BSC, Polygon, Arbitrum |
| Privacy Pools v2 | live on mainnet since 2026-09-01 (docs); **no usage figures found** | docs.privacypools.com |

Stealth-address products that notify through their own servers instead of the announcer are
not in these counts. **Reading:** on-chain SAP usage is small and has fallen since 2023;
Railgun's mainnet note count alone is ~12× all mainnet SAP announcements. The case for SAP
cannot rest on traction. Phase 1 refreshes this census on L2s and asks wallet teams (Kohaku,
SAP wallets) for demand before any spec text.

### 3.3 What only SAP gives

These are the properties that remain after §4's comparison. Each must survive phase 1's
review or be dropped.

1. **Funds do not sit in a shared pool.** There is no pool contract whose single soundness
   assumption guards everyone's coins. A Groth16 forgery, a verifier bug, or a CRQC breaking
   the pairing setup drains a whole pool; for SAP the blast radius is per account.
2. **No operator, setup or policy between the recipient and the funds.** No trusted setup, no
   association-set provider whose root gates spending (Privacy Pools v2), no screening wait
   (Railgun PPOI in supporting wallets), no admin role that can swap verifiers (Privacy Pools
   v2 `UPGRADER_ROLE`, per its docs).
3. **No protocol fee.** Railgun deducts 0.25% on shield and on unshield; SAP has no
   percentage cost.
4. **Any asset and any contract interaction**, because the recipient holds an ordinary
   account. Pools support a fixed asset set (Railgun: ERC-20 and NFTs; Privacy Pools v2
   mainnet: ETH and three yield-share tokens) and act on other contracts through adapters.
5. **The payer needs no pool position.** A Privacy Pools v2 transfer requires the payer to
   have deposited and been approved. Railgun's contracts accept a shield to another user's
   0zk address, so Railgun shares this property, but its user docs describe only shielding
   to oneself, and its post-quantum form needs a contract change (§4.3).
6. **The fewest post-quantum dependencies of any option that pays strangers:** a KEM
   (ERC-8441) and a PQ account (Hegota). No post-quantum proof system. Tornado-style pools need
   no KEM, but they cannot pay a stranger.

### 3.4 What SAP does not give, or does worse

- **Privacy after receipt is gone.** The account's balance, the amount received and every
  later spend are public. In a pool the funds stay private until withdrawn.
- **Only the receiver is hidden.** The payer, amount, asset and time are public. A Railgun
  shield to someone else has the same profile at payment time, but the funds then go private.
- **Each account pays its own spend authorisation**, which is costly after a CRQC (§11), and
  spending several accounts together links them.
- **The sender's wallet must implement SAP**: registry lookup, KEM encapsulation, the
  announcement. Only the funding step is an ordinary transfer. A pool payment equally needs
  a pool-aware wallet, so this is a tie, but "any wallet can pay" is false.
- **Token-only accounts need gas from somewhere** (§9), and whoever provides it can link them.

### 3.5 Use cases, with the honest alternative

| use case | SAP's advantage | best alternative and its advantage |
|---|---|---|
| public donation / tip page, name anyone can pay | payer needs no pool; funds land outside any pool; no fee | Railgun 0zk address: funds go private on arrival (if wallets support shielding to others) |
| payroll, grants, airdrops, DAO payouts | treasury tooling sends ordinary transfers; recipients may hold any asset | pool: recipients' balances stay private; the treasury must use the pool |
| receiving NFTs, positions, governance or arbitrary tokens | any asset, ordinary account | Railgun supports NFTs; pools do not cover arbitrary contract state |
| recipients who must not depend on a pool's proof system, setup, operator or fees | per-account risk, no operator, no fee | none comparable |
| paying a stranger while also hiding the payer | **compose**: withdraw from a pool **to a stealth address** hides both ends (amount public at withdrawal) | a private in-pool transfer hides payer, receiver and amount, if the receiver is in the pool |
| strangers pay me, then I want pooled privacy | **compose**: receive by SAP, sweep into a pool (pays the pool's entry fee and costs) | receive directly into the pool |
| merchants and exchanges with invoices | — (wrong tool) | per-order addresses, no ciphertext |
| repeated payments between two parties | — | scheme5 channel memos |

### 3.6 The position the ERC should take

SAP is the **ordinary-account endpoint** of private payments: the way a stranger's payment, or
a pool's withdrawal, reaches an account that does not depend on any pool. It complements pools
rather than competing with them, and a post-quantum stealth address is what makes a pool's
post-quantum **withdrawal to a fresh address** possible without reusing an address. That last
point is the strongest motivation found so far and must be checked in phase 1: whether Privacy
Pools v2 or Railgun wallets already withdraw to ERC-5564 stealth addresses.

## 4. Comparison: SAP vs Tornado-style pools vs shielded pools with transfers

Four families, each in its classical form today and its post-quantum form:
- **SAP**: ERC-5564 scheme 1 / Umbra today; ERC-8441 + this plan's spending rows (PQ).
- **Tornado-style pools** (Tornado Cash; Privacy Pools v1-style deposit-and-withdraw): no
  transfers between users.
- **Railgun**: shielded pool with private transfers, Groth16, BabyJubJub spend keys, Ed25519
  viewing keys, 0.25% shield and unshield deductions, optional PPOI screening.
- **Privacy Pools v2** (0xbow, live 2026-09-01): shielded pool with private transfers,
  Groth16, discoverable notes encrypted to a registered X25519 viewing key or delivered out of
  band, an association-set provider (operated by 0xbow) whose root gates transacting, and a
  public `ragequit` escape.

Sources: Railgun and Privacy Pools v2 facts from their docs (docs.railgun.org,
docs.privacypools.com, read 2026-12-22; Privacy Pools partly through a summary of its long
docs file, so second-hand where marked in the session notes); Railgun contract details and
measurements from `kem-agi-4-privacy/railgun/`.

### 4.1 Flows

| flow | SAP | Tornado-style | Railgun | Privacy Pools v2 |
|---|---|---|---|---|
| **stranger pays recipient** | SAP-aware wallet transfers to a stealth address + announces | not possible (no transfers) | shield to the recipient's 0zk address (supported by the contracts; not described in the docs; wallet support unknown) | payer must first deposit and be approved, then transfer in-pool |
| what that payment reveals | payer, amount, asset, time; the stealth address is marked by the announcement | — | payer, amount, token, time at the shield | the deposit is public; the transfer hides payer, recipient and amount |
| **recipient holds funds** | public balance in an ordinary account | private note | private note | private note |
| **recipient spends to a public counterparty** | ordinary transaction (PQ: after the claim, §6) | withdraw with a proof | unshield, 0.25% deduction | withdraw with a proof; amount public; ASP root must match |
| **recipient consolidates many payments** | links the accounts unless swept into a pool separately | n/a | private inside the pool | private inside the pool |
| **payer hidden** | no | yes (deposit unlinked from withdrawal) | if paying from inside the pool | if paying from inside the pool |

### 4.2 Trust, policy and risk

| | SAP | Tornado-style | Railgun | Privacy Pools v2 |
|---|---|---|---|---|
| trusted setup | none | Groth16 ceremony | Groth16 MPC ceremony (Perpetual Powers of Tau), new one per circuit upgrade | Groth16 phase-2 ceremony per circuit (details not found) |
| operator / policy | none | none (Tornado) | optional PPOI list providers; supporting wallets impose a 1-hour unshield-only standby on new shields | ASP run by 0xbow; transact proofs must match the latest root exactly; ragequit as public exit |
| admin keys | none in the protocol | — | not examined | `UPGRADER_ROLE` can swap any verifier (docs) |
| funds at risk from one bug or forgery | one account | the whole pool | the whole pool | the whole pool |
| protocol fee | none | relayer fees | 0.25% shield, 0.25% unshield; broadcaster ~10% of gas (optional) | no base-pool fee found; relayer fixed fee |
| assets | anything an account can hold | fixed per pool | ERC-20 and NFTs | mainnet: ETH and three yield-share tokens |
| chains (docs) | any EVM chain with the announcer and registry | — | Ethereum, BSC, Polygon, Arbitrum | Ethereum, BNB Chain, Citrea |

### 4.3 Post-quantum exposure and migration

| | SAP | Tornado-style | Railgun | Privacy Pools v2 |
|---|---|---|---|---|
| **past privacy after a CRQC** ("harvest now") | scheme 1 / Umbra: every stored announcement reveals its receiver. ERC-8441: protected | protected: no ciphertexts stored, and Groth16 proofs reveal nothing | every stored note ciphertext (≤ 316,091 on mainnet) opens: amounts, tokens, owners | discoverable notes (X25519, on chain) open; out-of-band notes are not on chain |
| **funds after a CRQC, if not migrated** | scheme 1: unspent accounts stealable (the KEM is ECDH too). ERC-8441: stealable once the account's key is exposed | pairing setup broken → proofs forged → whole pool | proofs forged and BabyJubJub keys → whole pool | proofs forged → whole pool; ragequit owner keys are secp256k1 |
| **post-quantum pieces to replace** | KEM ✅ (ERC-8441 draft); spending (this plan, needs Hegota); registry key | proof system | KEM in the memo (measured: +30,271 gas, +1,120 B per output, no circuit change); shield-to-others needs a contract change; proof system; spend signature inside the circuit; address format (17,420 characters with a suite list, 177 with a commitment) | X25519 notes → PQ KEM; proof system; owner and relayer accounts |
| **hardest piece** | the per-account spend authorisation (§6) | a PQ proof system | a PQ proof system plus in-circuit PQ signature | a PQ proof system |
| stated PQ plan (docs) | this work | — | none found | none found |

### 4.4 What the comparison says

- **For privacy of the funds after receipt, pools win.** SAP hides only who received.
- **For independence of the funds, SAP wins**: no shared soundness assumption, operator,
  setup, fee or admin role between a recipient and their money.
- **On post-quantum migration, SAP is the closest to done.** Its KEM exists and its spending
  needs only a PQ account. Every pool needs a post-quantum proof system, which nobody has
  deployed, and until then a CRQC drains whole pools rather than single accounts.
- **On past privacy, Tornado-style pools are the only fully protected design today.** SAP
  becomes protected for new payments with ERC-8441. Railgun and Privacy Pools v2 transfers
  store classical ciphertexts now.
- **They compose:** pool → stealth address withdrawals, and stealth address → pool sweeps.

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
| sender | pay | SAP-aware wallet: look up entry, encapsulate, pay an ordinary address, announce | none vs today's SAP; the wallet must implement SAP |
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

Compare the **same flow** across designs. Every cell says *measured*, *author's*, *estimate*
or *unmeasured*, and forks differ between sources, so columns are not directly comparable.

| flow | SAP classical | SAP PQ (ERC-8441 + Row M) | Railgun today | Privacy Pools v2 today |
|---|---|---|---|---|
| recipient setup | 66 B entry, 115,310 (measured, Prague, scheme3 baseline) | ERC-8441 entry 1,240,211 (measured, Prague); agile-suites entry 9,996,612 for 2,825 B, or 129,593 for a 31-byte commitment (measured, bogota) | none on chain (address off chain) | Keystore registration for discoverable notes: unmeasured here |
| stranger pays | 28,313 announcement (measured, Prague) + the transfer | 88,440 announcement (measured, Prague) + the transfer | shield to another user: unmeasured; **0.25% of the amount** | payer must already be in the pool: deposit + transfer, unmeasured here |
| recipient's first spend | ECDSA transfer | claim (canonical migration transaction): **unmeasured**, floor ≥ one leanSPHINCS transaction, ~290k (author's) | unshield: proof transaction (a private transfer is 1,069,469 Osaka / 1,368,409 bogota, measured by kem-agi) + **0.25%** | withdrawal: proof transaction, unmeasured here; relayer fee optional |
| later spends | ECDSA | ≥ ~290k per leanSPHINCS transaction (author's) | private transfer as above; no protocol fee | in-pool transfer, unmeasured |
| post-quantum delta | — | the claim and leanSPHINCS spends above | KEM: +30,271 gas per output (measured). **PQ proof: unknown.** Calldata only, if a proof of GordieHowe's stand-in size (55.5–123.9 KiB, author's, Zcash-style circuit, not Railgun's) were posted at today's EIP-7623 floor of 40 gas per byte: ~2.3–5.1M (estimate), before verification compute and before any aggregation | same unknown PQ proof cost; no KEM cost for deposits, a KEM cost for discoverable notes |

Points that matter more than the gas:
- **Percentage fees dominate pool costs for large amounts.** 0.25% in and 0.25% out of
  Railgun is 0.5% round trip; SAP has none.
- **Pools have no post-quantum proof cost to quote yet.** Every pool's PQ figure above is a
  placeholder for a proof system that is not deployed.
- **SAP's PQ cost is per account and paid once** if the recipient sweeps; its open number is
  the claim transaction, which phase 5 measures.

## 12. Phases (v6)

| # | phase | output | exit criterion |
|---|---|---|---|
| 0 | plan | this file; Q-O, Q-P, Q-U answered | decisions recorded |
| 1 | motivation | `docs/why-sap.md` from §3–§4, every figure sourced; census refresh including L2s; Privacy Pools v2 and Railgun gas for the §11 flows (deposit, shield to another user, withdraw, unshield); whether their wallets withdraw to stealth addresses; demand from wallet teams | reviewed by the repo owner before any spec text |
| 2 | scaffold | Cargo workspace; shared crates from scheme3 (`check_shared.py`); local chain with frame transactions (kem-agi devnode at bogota, or a Hegota devnet) | a frame transaction runs locally |
| 3 | spec | `spec/ERC-SSSS-pq-spending.md` as a §10.3 extension of the agile-suites profile: Motivation from phase 1; Row M; Row S (experimental); §7 wallet rules; migration; rotation/recovery; Security (KEM dependence, exposure window, cutoff ask, S14–S17) | every MUST has a vector row, a test, or a named reason |
| 4 | Row M prototype | per-account key derivation; canonical claim transaction; separate sweep; migrate an ERC-8441 stealth EOA in place | claim, refuse an ECDSA tx from the old key, then sweep with the PQ key |
| 5 | cost | measure: claim, sweep, later spend, against `0x01`, `0x02` and the pool figures in §11 on the same chain | `bench.py --check` re-derives every figure; §11 updated, estimates replaced |
| 6 | vectors | independent Python generator for Row M derivations and Row S addresses | `gen_vectors.py --check` clean |
| 7 | Row S | port `pqsa-spirit` + spending; Spirit verifier contract (Track R); Track D behind its soundness check; draft the shared-`rho` convention as a separate note | sign, then PROOF-frame verify on the local chain |
| 8 | docs | README in the scheme3/5 style; integrator notes; wallet rules | fresh-clone smoke test |

## 13. Open questions (v6)

Q-U. **Is §3's case strong enough to proceed?** On-chain SAP use is small and falling, and
     pools now also pay strangers. The remaining case is §3.3 (funds outside any pool, fewest
     PQ dependencies, composition as the pool's withdrawal endpoint). Default: proceed only if
     phase 1 confirms demand (wallet teams, L2 census) and the withdrawal-to-stealth-address
     use in Privacy Pools v2 or Railgun wallets; otherwise narrow the ERC to that composition.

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

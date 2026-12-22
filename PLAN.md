# PLAN — post-quantum spending for stealth addresses

> **This file lives on the `PLAN` branch only. The `PLAN` branch is never merged.**
> It is the working plan for the repository: decisions, open questions and phases.
> Code, spec and vectors land on feature branches off `main`; this branch records what we
> intend and what we have decided, and is updated as answers come in.

Status: **DRAFT v4 (2026-12-22).** Rounds 1–3 of decisions are in §10. v4 reframes the plan
around (a) `kem-agi-4-privacy`'s spending-scheme table and (b) Ethereum's native
post-quantum account work for Hegota (frame transactions + keystore). Superseded decisions
are kept in §10 and marked. Open questions are in §9.

---

## 1. Goal

ERC-8441 (`schemeId` 3, `pq-stealth-scheme3-public`) and the scheme5 drafts on top of it make
the **announcement layer** post-quantum. Spending stays secp256k1 ECDSA. This repository
specifies and builds post-quantum **spending** for stealth addresses, so that a CRQC gets
neither the link nor the money. It also covers moving existing stealth addresses over, and
rotating and recovering spending keys.

Deliverables follow the scheme3/5 shape: an ERC draft, Rust, independently generated
vectors, and gas measured on real transactions (D4).

## 2. Sources

| source | what it contributes |
|---|---|
| `PQ_SA_Reference` (§4 `ERC-YYYY-pq-spending.md`, `docs/scheme-6.md`, `crates/spirit`, `crates/spending`, `spec/DECISIONS_20260823_scheme6.md`, `notes/`) | Spirit (ePrint 2023/1148): one-time ML-DSA-style keys derived from the master public key + a KEM secret. Rust port with byte-parity KATs, `OPKGen`/`Track`/`OSKGen`, hoisted global matrix. Left open: address mapping (§4.6), parameter set (Track R / Track D), on-chain cost (millions of gas), security analysis S14–S17. |
| `pq-stealth-scheme3-public` | ERC-8441: ML-KEM-1024 + ECDH; stealth address = EOA of `spending_pk + H(ss)·G`. Shared crates `core`/`ec`/`kem`, Python vector generator, Anvil gas harness. |
| `pq-stealth-scheme5-public` | How to build on ERC-8441 without forking it (options entry, byte-identical shared crates checked by `check_shared.py`). |
| `kem-agi-4-privacy` (branch `claude/ethereum-crops-architecture-d2zzrs`): `erc/erc-agile-kem-suites.md` §10, `erc/erc-delivery-descriptor.md` §3.5, `background/spending.md`, `background/pq-privacy-kit.md`, `POST.md`, `railgun/` | **Spending schemes are already separated from KEM suites**: a 1-byte `spend_id` table in the agile-suites ERC-5564 profile, spending keys listed in the same ERC-6538 entry as the suites (meta v2), and §10.3 lets a later ERC add rows whose one-time address is "a function of public data and `ss`". `0x01` = EOA; `0x02` = counterfactual smart account, ECDSA first signer, rotate to a PQ validator in the first transaction (~196k gas measured on their devnode, WOTS+ validator tested). Per-layer key rotation model; Railgun/pool comparison; the "ciphertext is necessary" argument. |
| ethresear.ch 26495, Nero_eth, 2026-12-21, "No need to move out from EOA to PQ in one transaction" | Hegota: an EOA switches to a PQ key **in one frame transaction**, keeping address and history. Frames: PROOF (protocol verifier: ECDSA or **leanSPHINCS**, ~6.7 kB), VERIFY, SENDER. Shared keystore contract, one row per (account, key); delegation `0xef0101` (EIP-7851) turns ECDSA off; `ecRecover` gated (EIP-8151) with vouching (EIP-8565). New accounts: CREATE2 via EIP-7997 factory, init code holds the PQ key, so the address is counterfactual. No gas figures. Reply (TMerlini): once ECDSA is forgeable, whoever migrates first owns the account; remedies are a cutoff or a pre-committed key (ERC-8373). |
| ethresear.ch 26490, Martinalli, 2026-12-21, "Same-address post-quantum migration on Hegotá" | Status as stated: EIP-7851 and EIP-8151 scheduled for Hegota (SFI); EIP-8563 provisional; EIP-8562 PFI; devnet Dec 21, tentative spec freeze Dec 29. **Measured locally, unaudited:** two-key SLH-DSA bootstrap 4,078,112 gas (Solidity verifier path), ~4.11M total estimate; Solidity SLH-DSA-SHA2-128s verifier median 831,665 gas per signature. A simple leanSPHINCS transfer floor ≈ 290k gas after EIPs #12919. Key-slot limit: 20 + 1 + k ≤ 64 bytes fits 2 slots. Hazards: the `0xef01` prefix check, a cold `ecRecover` with a 3,000-gas stipend runs out of gas, and an EIP-7702 authorisation survives a revert. (Replies partly read second-hand.) |
| ethresear.ch 26508, Babel & Camenisch, 2026-12-20, "Post-quantum codeless EOAs" | Alternative to 26495: **no account code**. New account address = `keccak256(0x50 ‖ verifier ‖ pk)[12:]`; verifier is **any contract**. Existing accounts: a protocol keystore record `(verifier, pk)` set by `setKey` in a SENDER frame, with a PROOF of the new key. `ecrecover` with `r = 0` returns the account if the tx proves a claim under its current key, so permit and ERC-1271 work unchanged. Virtual keys `H(policy)` and a threshold verifier give multisig and social recovery. No gas figures, no implementation; needs one EIP-8141 change (HASCLAIM inside PROOF). |

Every figure quoted from the posts is the authors' own and has **not been re-run here**.

## 3. Reframing after v3

**3.1 The spending layer is a `spend_id` row, not a new registry.** kem-agi already has
viewing-agnostic spending (D2) as a 1-byte table whose rows take `ss` and public data. Our
work becomes **one or more new rows** (§10.3 of the agile-suites draft), with ERC-8441 covered
by guidance because it has a fixed spending scheme (§6).

**3.2 What `0x02` already gives, and what is left for us.** Under `0x02` the stealth ECDSA
key is hidden until the first transaction. A CRQC that recovers `spending_sk` from the
registry still lacks `H(ss)` while the KEM holds, so rotating in the first transaction
gives PQ spending **without Spirit**. What `0x02` cannot give:

- funds that do **not depend on the KEM**: if the KEM breaks before rotation, the attacker
  has `ss` and a CRQC gives `spending_sk`, so it takes every account not yet rotated;
- **no ECDSA signature ever**: the first transaction still shows `stealth_pk` and an ECDSA
  signature, and once a CRQC exists it must not go through the public mempool;
- coverage of **already-funded ERC-8441/scheme5 EOAs**, which are `0x01`.

**3.3 The account should be native, not a contract we write.** Hegota's frame transactions
plus a keystore (26495 / 26508) give: protocol verifiers (much cheaper than Solidity lattice
or SLH-DSA verifiers), per-account `setKey` rotation, self-paid validation without a bundler,
in-place migration of EOAs, and counterfactual new accounts. Our earlier D1 smart account,
the Kohaku verifier alignment (D7) and ERC-4337 (D8) are superseded by building on that, with
a CREATE2 contract account kept only as a fallback if native AA slips (§10, D9–D11).

**3.4 Hash-based protocol verifiers cannot take a sender-derived one-time key.** A sender
can derive a fresh secp256k1 or Spirit public key for the recipient, but not a fresh
leanSPHINCS / SLH-DSA key (no key homomorphism). So with a hash-based verifier, each
account's PQ key must be **installed by the recipient** (migrate on first spend), unless the
spend carries a PQ zero-knowledge proof (§5.3).

## 4. Where SAP fits (summary of the comparison)

| | SAP | Privacy Pools / Tornado | Railgun |
|---|---|---|---|
| notification | KEM ciphertext per payment | none (payer = payee) | KEM ciphertext in the note memo |
| where funds land | a fresh ordinary account | pool note, then withdraw to a fresh address | pool note |
| spend authorisation | per account: ECDSA / migrated PQ key / Spirit | ZK proof of note secret | one BabyJubJub key + Groth16 |
| CRQC breaks | `0x01`: funds. `0x02`: funds if the KEM also broke. Native migration / Spirit: privacy only | Groth16 soundness → pool funds | Groth16 + BabyJubJub → funds; a KEM break alone costs privacy |
| spend-key rotation | per account | n/a | one key for all notes |

**Conclusion carried into the plan:** SAP is worth having as the primitive for **receiving
from strangers into ordinary accounts** (donations, payroll, airdrops, cold wallets, NFTs and
any contract interaction), with no pool, proof system or anonymity set. After a CRQC it is a
poor primitive for **holding and repeatedly spending**, because every account pays its own PQ
authorisation. So the spending layer is optimised for **the first spend**, usually a sweep
into a pool or a PQ main account, and it must not make that sweep link accounts beyond what
ordinary consolidation already does.

## 5. Spending schemes to specify

All rows add **0 bytes** to the announcement (D6) and derive the one-time address from `ss`
and public data (D2).

### 5.1 Row M — "migrate on first spend" (default)

- Address: the stealth address as `0x01` derives it today (`address(spending_pk + H(ss)·G)`),
  **a codeless EOA**. No factory and no per-chain constants.
- First spend: one frame transaction that proves the stealth ECDSA key, proves a **fresh
  per-account PQ key** derived by the recipient from its seed and `ss`, installs it (26508
  `setKey`, or the 26495 keystore row + `0xef0101`), and sweeps or spends in the same
  transaction.
- Later spends, if any: protocol PQ verifier (leanSPHINCS; ~290k gas floor per the 26490
  author).
- The same mechanism **migrates every existing ERC-8441 / scheme5 stealth EOA in place** (§6).
- Security: funds = KEM ∧ ECDSA-hidden-until-first-spend ∧ private submission once a CRQC is
  feared. Unlinkable as long as no PQ key is reused across accounts.
- Relation to `0x02`: same idea, but native and codeless. Spec question: is it a new row, or a
  revision of `0x02` (§9 Q-O)?

### 5.2 Row S — Spirit one-time key (optional, experimental range until a verifier exists)

- Address: 26508-style codeless address `keccak256(0x50 ‖ SPIRIT_VERIFIER ‖ CRS_V1 ‖ t1_ot)[12:]`,
  derived by sender and scanner from `ss` (Spirit `OPKGen`/`Track`). This **resolves the
  reference's §4.6 address mapping without a CREATE2 factory**, if 26508's design ships.
  Otherwise use the 26495 / EIP-7997 factory form.
- Spend: PROOF frame to a contract verifier for Spirit signatures, so Solidity lattice
  verification at millions of gas, plus calldata at the contract-verifier rate.
- What it buys over Row M: funds independent of the KEM, and no ECDSA signature ever.
- Parameters: Track R + Track D (D3). Security analysis S14–S17 stated as open (§9 Q-G).
- Can `setKey` to a cheaper verifier later; that is per-account rotation.

### 5.3 Row Z — ZK-proof spending (research note only, not scheduled)

The address commits to `H(C ‖ spend_secret)`, where `C` is the recipient's hidden key
commitment. The spend proves with a PQ-sound proof (STARK-like, hash-based) that it knows
`msk` with `H(msk) = C`, without revealing `C`. Hash-only and unlinkable, but needs a PQ
proof verifier on chain. Tracked because it is the only route to cheap hash-based signatures
without per-account installation.

### 5.4 Fallback — CREATE2 contract account

The v1–v3 design (counterfactual contract account, pluggable verifier, ERC-4337) is kept as
the fallback **only** if Hegota's frame transactions or keystore do not ship. Nothing is
built for it until §9 Q-P says so.

## 6. Migration of existing stealth addresses (answers former Q-M)

ERC-8441 / scheme5 / ERC-5564 scheme 1 stealth addresses are EOAs, so the native one-transaction
migration applies to them unchanged:

- **Unspent stealth EOAs are better placed than ordinary EOAs**: their public key has never
  appeared on chain, and their private key needs `H(ss)`. A CRQC holder cannot migrate them
  ahead of the owner while the KEM holds, **until the migration transaction is visible**.
  The 26490 author cites a claimed ~21 s key recovery once a public key is exposed, so after a
  CRQC is feared the migration MUST go through a private route.
- TMerlini's remedies: a **cutoff** after which ECDSA-authorised migrations are refused, or
  a **pre-committed PQ key** (ERC-8373). A pre-commitment per stealth account costs the
  recipient a transaction per account and can link the accounts, so a cutoff suits stealth
  addresses better (§9 Q-R).
- Already-spent stealth EOAs have exposed keys and are ordinary EOAs for migration purposes.
- Wallet guidance: migrate on first spend; sweep with the same transaction; do not batch
  migrations of several stealth accounts in one transaction or from one funding source.

## 7. Key rotation and recovery (v4)

Per layer, following `kem-agi-4-privacy/background/pq-privacy-kit.md`:

| key | rotation | recovery / notes |
|---|---|---|
| viewing (KEM) keys | publish a new suite list; scanner keeps old keys, newest first | seed re-scan; forward privacy needs deleting old keys (no schedule defined anywhere yet) |
| registry authorisation key | must rotate first, to a PQ key, before ECDSA breaks (or lists can be forged) | the account's own keystore record |
| spending master (`spending_sk`, or Spirit `dsa_seed`) | new master = new registry entry; old accounts keep their per-account keys | seed |
| per-account spending key (Row M PQ key / Row S one-time key) | native `setKey`, per account (N transactions for N accounts) | seed recomputes every per-account key (Row M: derived from seed + `ss`; Row S: §4.8 of the reference) |
| lost seed | — | 26508 **virtual keys** `H(policy)` give threshold / social recovery per account. A per-account policy derived from `ss` stays unlinkable until used; using it reveals the policy (the "break-glass" trade of v3 O4) |

Constraints kept from v3: rotation helps only **before** a break; a stolen master is immediate
theft (only a spend-side delay helps); anything shared across accounts links them; and
rotating N accounts costs N transactions.

## 8. Phases (v4)

| # | phase | output | exit criterion |
|---|---|---|---|
| 0 | plan | this file; §9 answered or deferred | Q-O, Q-P answered |
| 1 | scaffold | Cargo workspace; shared crates from scheme3 (`check_shared.py`); a local chain with frame transactions (start from `kem-agi-4-privacy/chain/` devnode at bogota, or a Hegota devnet) | a frame transaction runs locally |
| 2 | spec | `spec/ERC-SSSS-pq-spending.md` as a §10.3 extension of the agile-suites profile: Row M, Row S (experimental), migration guidance for ERC-8441/scheme5, rotation/recovery, security (KEM dependence, mempool exposure, S14–S17) | every MUST has a vector row, a test, or a named reason |
| 3 | Row M prototype | Rust: per-account PQ key derivation from seed + `ss`; migration-and-sweep frame transaction builder; run on the local chain, including migrating an ERC-8441 stealth EOA in place | migrate, then refuse an ECDSA tx from the old key, then spend with the PQ key |
| 4 | vectors | independent Python generator (scheme3 style) for Row M's derivations and Row S's address | `gen_vectors.py --check` clean |
| 5 | gas | first spend (migrate + sweep), a later PQ spend, the Row S verify; against `0x01`, `0x02` and kem-agi's figures | `bench.py --check` re-derives every figure |
| 6 | Row S | port `pqsa-spirit` + spending from the reference; Spirit verifier contract; Track R, then Track D behind its soundness check | sign, then PROOF-frame verify on the local chain |
| 7 | docs | README in the scheme3/5 style, integrator notes, wallet guidance (private route, no batched migrations) | fresh-clone smoke test |

## 9. Open questions (v4)

Q-O. **Row M: a new `spend_id`, or a revision of kem-agi's `0x02`?** `0x02` today is a
     contract account with fixed factory constants; Row M is codeless. Default: propose Row M
     as `0x03` and suggest `0x02` be retired in its favour.

Q-P. **Which native design to target**: 26495/26490 (keystore contract + `0xef0101`
     delegation; EIP-7851 and EIP-8151 scheduled for Hegota) or 26508 (protocol keystore,
     codeless, `ecrecover r = 0`; a proposal without an implementation)? Default: abstract the
     spec over "install a per-account PQ key", prototype on whatever the devnet has, and track
     both.

Q-Q. **Private submission route** for the first spend after a CRQC is feared: what does the
     spec require (MUST use a private route? which ones count)?

Q-R. **Cutoff vs pre-commitment** for ECDSA-authorised migration of stealth EOAs (§6).
     Default: argue for a cutoff in the spec's security section; no per-account pre-commit.

Q-A. **Is Row S worth building now** (phase 6), given Row M covers PQ spending while the KEM
     holds? Default: yes, as experimental, because it is the only row whose funds survive a
     KEM break.

Q-G. **Spirit security analysis** (S14 multi-target under a global matrix, S16 one-time key
     distribution): stated as open. Default: stated, not solved here.

Q-K. **Recovery in the base spec**: none, virtual-key policy (26508), or the keystore
     contract's own policy (26495)? Is "linkable only when recovery is used" acceptable?

Q-L. **Spend-side delay** against a stolen master (timelock on large withdrawals, cancellable
     by a recovery key)?

Q-N. **Per-account PQ key scheme for Row M**: leanSPHINCS (the protocol verifier) only, or
     also ML-DSA for HSM custody (26508 notes HSMs that support only ML-DSA)?

Q-T. **Token-only stealth accounts**: frame transactions pay from the account's own ETH. An
     account holding only ERC-20 tokens still needs gas. Options: the sender attaches ETH
     (ERC-5564's suggestion), a sponsor frame (links), or a permit plus relayer via
     `ecrecover r = 0` (26508; links to the relayer).

Q-F. `schemeId` / naming: "666" is the repo name only. Default: no new `schemeId`; rows go in
     the agile-suites `spend_id` table, spec file `ERC-SSSS-pq-spending.md`.

Q-H. Authors: default the ERC-8441 author list.

Q-I. Branch workflow: feature work on `claude/*` → PRs into `main`; `PLAN` never merged.

Answered or superseded in v4: Q-B…Q-E (round 2), Q-J (accounts are rotatable via native
`setKey`), Q-M (§6), the v3 §9.3 options table (folded into §7).

## 10. Decisions log

Round 1 (2026-12-22, repo owner):

- **D1 — smart account first, construction later.** *Kept in spirit, superseded in form by
  D9:* the signing scheme stays pluggable, but the account is native rather than a contract.
- **D2 — viewing-agnostic.** The spending layer consumes `ss` from any viewing layer. *Kept;
  now expressed as `spend_id` rows (D10).*
- **D3 — parameters: Track R + Track D** for Spirit. *Kept; applies to Row S.*
- **D4 — scope: full stack.** *Kept.*

Round 2 (2026-12-22, repo owner):

- **D5 — own ERC-6538 entry for the spending meta-key.** *Superseded by D10.*
- **D6 — zero added announcement bytes.** *Kept, for every row.*
- **D7 — align the verifier interface with Kohaku `pq-account`.** *Superseded by D9 (protocol
  verifiers / keystore); kept only for the §5.4 fallback.*
- **D8 — first spend paid from the account via ERC-4337.** *Superseded by D9: a frame
  transaction approves payment from the account itself, with no bundler. Paymaster is
  still excluded from the base spec.*

Round 3 (2026-12-22, repo owner, approving the v4 proposal):

- **D9 — build on native PQ accounts** (Hegota frame transactions + keystore, 26495 / 26508)
  instead of our own smart-account contract. The CREATE2 contract account is the fallback
  only (§5.4).
- **D10 — spending schemes are `spend_id` rows** in `kem-agi-4-privacy`'s agile-suites
  ERC-5564 profile (§10.3 there), listed in the same ERC-6538 entry as the suites. ERC-8441 is
  covered by migration guidance.
- **D11 — default spending path is Row M**, "migrate on first spend" to a fresh per-account PQ
  key, which also migrates existing ERC-8441 / scheme5 stealth EOAs in place. Spirit (Row S)
  is the optional row for funds independent of the KEM.
- **D12 — race rules**: migrate before or at the first spend; after a CRQC is feared, only
  through a private route; prefer a cutoff over per-account pre-commitments (details Q-Q, Q-R).
- **D13 — SAP's role**: receive from strangers into ordinary accounts; optimise for the first
  spend (sweep), and do not try to make stealth accounts a good place to hold and repeatedly
  spend funds after a CRQC.

# PLAN — post-quantum spending for stealth addresses

> **This file lives on the `PLAN` branch only. The `PLAN` branch is never merged.**
> It is the working plan for the repository: why the work exists, decisions, open questions
> and phases. Code, spec and vectors land on feature branches off `main`.

## TL;DR (v7.10)

**What.** Make stealth-address *spending* post-quantum on a hash-based Ethereum, keeping SAP as
a public good that is straightforward to use (D29). Two rows of the agile-suites profile's
`spend_id` table, zero bytes added to announcements:

- **Row M (`0x03`, near term).** The sender pays today's address. The recipient's first spend is
  an ordinary EIP-8141 EOA migration (its Example 1d: ECDSA once, then a per-account
  leanSPHINCS key via set-key). Funds depend on the KEM until that claim, and Row M needs any
  future ECDSA cutoff to exempt never-seen keys (D20).
- **Row Z (`0xf4`, experimental, long term).** The sender pays an account that commits to
  `acct_commit`. The first spend is a zero-knowledge proof of `msk` (two keccak256 hashes),
  then a leanSPHINCS key. No ECDSA ever, nothing for a quantum computer or a scanner to steal.
  It needs a claim verifier. v7.8 has one in zero knowledge, in the form a deployment would
  use: a leanPCS proof frame that signs its transaction, 382 bytes, 29,448 gas, on leanPCS with
  a small patch (D38, D40).

**Progress** (branch `claude/gifted-clarke-3010xr`, unreviewed):

| | status |
|---|---|
| spec, Rust prototype on a simulated chain, independent vectors, `why-sap.md`, `cost.md` | first draft done (§15) |
| Row Z relation and circuit in Clean (Lean 4) | **done in v7.4**: soundness and completeness proved, no `sorry`, CI-checked; lane-level spec tied to keccak256 by vectors only (§6.2) |
| double-check against primary sources | **done in v7.4**: cost moves to EIP-8141's calldata floors and native leanSPHINCS verifier; EIP-8141's set-key is Row M's install (Q-P); Row Z's `0x50` address is only a proposal (Q-Z) |
| Row Z claim as a leanVM program (Q-C path 4) | **done in v7.5**: leanVM's prover proves and verifies it on the four rows (111,440–190,792 bytes, ~0.8 s to prove, 11–19 ms to verify, measured); proved sound in Lean against leanVM's own formal semantics, Lean's three axioms only, CI-checked; **not zero knowledge** (§6.2, D37). v7.9: the bytecode leanVM's verifier commits to is proved equal to the program proved |
| Row Z claim on leanPCS (path 5) | **done in v7.6**: Row Z's two hashes as a circuit (2^18 rows) on leanPCS's zero-knowledge prover and its PIOP contract, run on revm. On the four rows: prover 0.46–0.53 s, verifier 24–27 ms, a 386-byte proof frame, 11,007 gas of PIOP execution, 29,704 gas paid; refusals checked; CI-run. Circuit tested, not proved (§6.2, D38) |
| Row Z claim on leanPCS, deployable form | **done in v7.8**: key `ROWZ_PIOP ‖ acct_commit`, 40 zero message bytes resolved to the signing hash, `acct_commit` the only public value. leanPCS takes only its membership layout, so it runs on leanPCS with a patch kept here (six files, library code only). On the four rows: prover 0.28–0.39 s, a 382-byte frame, 10,777 gas of PIOP execution, 29,448 gas paid; refusals including another transaction's signing hash; CI-run (§6.2, D40). v7.9: run behind the simulated chain's claim verifier, in place of the clear stand-in: pay, claim, spend, and the front-running and replay refusals |
| Row Z leanPCS circuit, proved | **done in v7.10**: proved in Lean that outputs over the field which satisfy the circuit's rows (the two hashes, the packing, the anchors) hold an `msk` and an `ss` and put the public words of `acct_commit` in the anchors; with the anchors pinned to an `acct`'s words, `acct` is `acct_commit`. Over leanPCS's own Lean transcription of its builder, no Mathlib, Lean's three axioms only; the rows checked against the Rust's; CI-checked. The wiring σ is taken as given (§6.2) |
| gas on a real chain, protocol asks, census | not started (phases 5, 8, 1) |

**Settled in v7.7.** Row Z's claim takes the sender's `ss` as a hidden witness, and it stays
that way. With hash-based keys nothing folds `ss` into the key, the way elliptic-curve stealth
addresses do with `spending_sk + H(ss)`, and `ss` gives the sender no power to spend (D39). A
stealth wormhole for ETH is recorded as an idea, not a row (§6.5, Q-B).

**Next.** Offer the 52-byte-key layout to leanPCS's authors, so that the deployable form runs
on leanPCS unpatched (with the repo owner's go-ahead). Prove the leanPCS circuit's wiring step,
as leanPCS's `Kc3Closed` does for its own circuit. Gas on a frame-transaction devnet (phase 5).
The protocol asks (phase 8).

**Findings to send out, with the repo owner's go-ahead:** Clean's `AbsorbBlock` is not
keccak256's absorb (§6.2); EIP-8288 still describes a 32-byte leanSPHINCS key where EIP-8141
has 40 bytes; EIP-8288's `dependency_proof_gas` charges 30,000 per leanSPHINCS triple as
written (phase 8 ask d); leanPCS's code takes only its membership layout, where Row Z needs a
52-byte key and a 40-byte message (the patch in `leanpcs/deployable/` is one way to do it);
on leanPCS's membership circuit, the `WiringCheck5` coefficients its Rust computes are not the
ones its Lean run published (§6.2, v7.9). v7.10: the four messages are drafted for the repo
owner to review; none is sent.

---

Status: **DRAFT v7.10 (2026-12-23).** v7.10 adds a proof and no design change: the leanPCS
circuit's rows, over the field, are proved in Lean to compute the relation into the
statement's public words (`leanpcs/formal/`), the wiring σ taken as given. v7.9 added local
checks and no design change. Path 4:
the bytecode leanVM's verifier commits to is proved in Lean to be the program the soundness
proof is about, which closes the comparison path 4 left open. Path 5: both Row Z circuits meet
the two conditions leanPCS's proofs need of a circuit's wiring (the pole condition, and the
nonzero quadratic `WiringCheck5` states), and both programs now check them. On leanPCS's own
membership circuit, though, the quadratic its Rust computes is not the one its Lean run
published; that is recorded as a finding to send out. The simulated chain now takes any claim
proof, and `leanpcs/deployable/` runs it with the deployable proof behind `ZkClaim` in place of
the clear stand-in: a Row Z payment, its claim (frame and openings checked as a block would),
and a spend with the installed key, with front-running and replays refused.

v7.8 builds Row Z's claim in the leanPCS form a
deployment would use: the frame's key is `ROWZ_PIOP ‖ acct_commit` and its message the
transaction's signing hash, so the proof signs its transaction and `claim_digest` goes. It runs
on leanPCS with a small patch, since leanPCS's code takes only its membership layout. The frame
is 382 bytes and pays 29,448 gas (D40, §6.2, §11.1).

v7.7 recorded a design discussion and no new code. The
claim's witness includes `ss`, which the sender also knows. §6.2 now says why that cannot be
avoided with hash-based keys, and lists what was tried: a tweak in place of `ss`, account keys
indexed by address, a proof made at scan time, a cold signer with a hot prover, and
recursion. Only the cold signer is kept, as an option for hardware wallets (D39). §6.5 records
a stealth wormhole for ETH, in EIP-7503's shape, as an idea (Q-B).

v7.6 recorded path 5: Row Z's claim on leanPCS, whose
`zk-with-basic-WHIR` branch gets zero knowledge over plain WHIR from masked tables and random
padding rows. Row Z's relation is leanPCS's membership example without the Merkle tree, so its
prover and contract run on Row Z's circuit unchanged. The claim is proved in zero knowledge and
checked on revm, and its gas is measured (D38, §6.2, §11.1). leanVM by recursion is not a
private route (π2 is not zero knowledge).

v7.5 recorded path 4 of Q-C: the Row Z claim as a
leanVM program, proved and verified with leanVM's prover and proved sound in Lean against
leanVM's own formal semantics (D37). Row Z's hash inputs become word-aligned (D36). The proof
is measured (§6.2, §11.1) and is not zero knowledge.

v7.4 recorded the Row Z circuit in Clean (path 1 of Q-C,
D32) and a double-check of every external figure against its primary source (D33–D35). It
adds Q-Z (Row Z's address form) and path 4 of Q-C (leanVM's own Lean formalization).

v7.3 settled the motivation: **SAP is kept as an Ethereum
public good that is straightforward to use** (D29), which answers Q-U without waiting on usage
numbers. It sets Row Z's route: a leanVM proof aggregated under EIP-8288, as a leanSTARK
dependency, with leanPCS as the alternative (D30). Row Z's hashes become keccak256 (D31), and a
candidate for writing the circuit is recorded (§6.2).

v7.2 accounted for EIP-8288 aggregation in cost (§11.1):
post-quantum authorisation becomes cheap for SAP **and for pools**, which removes most of
SAP's gas advantage (§3.3 item 6, D27). It makes Row Z affordable if leanSTARK dependencies
are enabled, but does not hide Row Z claims (D28). Phase 8 gains two asks.

v7.1 recorded the first end-to-end draft on
`claude/gifted-clarke-3010xr` (§15) and one finding it surfaced: **after a CRQC, a delegated
scanner can spend unclaimed Row M accounts** (§6.1, D23). Phase status is in §12; new open
question Q-D, new decisions D23–D26.

v7 assumes a hash-based Ethereum (leanSPHINCS as the
protocol's PQ verifier; ML-DSA not favoured). Row Z (zero-knowledge claim) replaces Spirit
(Row S) as the long-term target; Spirit becomes research only; the cutoff exemption for
never-seen keys becomes the critical protocol ask; wallets claim promptly. v6's corrected
comparison (§3, §4, §11) is unchanged. Decisions in §14, open questions in §13.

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
| EIP-8141 (Draft, GitHub master read 2026-12-22) | Frame transactions; protocol verifiers `SECP256K1_VERIFIER` (3,000 gas) and `LEANSPHINCS_VERIFIER` (23,500 gas, 40-byte key, 6,772-byte signature); calldata floor 64 gas per byte, 48 for a protocol verifier's proof; the **set-key operation** and Example 1d (EOA → PQ key in one transaction); born-keyed accounts by `CREATE2`; public-mempool rules (v7.4). |
| EIP-8288 (Draft), leanPCS draft EIP, leanVM README and `formal/` (read 2026-12-22) | Aggregation constants (§11.1); leanPCS constants and old PIOP figures; leanVM's binary field, Keccak, benchmarks, and Lean 4 formalization of its ISA with knowledge-soundness proofs (no zero-knowledge statement) (v7.4). |
| Clean `v4.35.0-patch1` (source) | Verified Keccak-f[1600], SHA-256 and BLAKE3 gadgets over prime fields `p > 2^16 + 2^8`; no keccak256 sponge gadget; Plonky3 and Circom backends (v7.4). |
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
   no KEM, but they cannot pay a stranger. *v7.2: under EIP-8288 this is no longer a gas
   advantage (§11.1), only one of what must be built, deployed and trusted.*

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

**v7.3 (D29): SAP is an Ethereum public good that is straightforward to use, and that is the
reason to build it.** It is a pair of ERCs and two singleton contracts, with no operator,
token, fee, admin role, setup or pool. Any wallet can implement it, and no one can gate it.
The receiver registers once, the payer pays an ordinary address, and the funds land in an
ordinary account. Neither gas (which EIP-8288 equalises, §11.1) nor today's small usage (§3.2)
decides it. Kept honest:

- the sender's wallet must implement SAP;
- the PQ rows add one claim per account;
- balances after receipt are public.

Beyond that, SAP is the **ordinary-account endpoint** of private payments: the way a stranger's payment, or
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

## 5. Design frame

- **Spending schemes are `spend_id` rows** in `kem-agi-4-privacy`'s agile-suites ERC-5564
  profile (§10.3 there). ERC-8441 is covered by migration guidance (§8).
- **Native PQ accounts** (Hegota frame transactions + keystore), not our own account
  contract. A CREATE2 contract account is the fallback only.
- **0 bytes added** to the announcement. Every row derives the one-time address from `ss`
  and public data, so it works with any viewing layer.
- **Hash-based protocol verifiers cannot take a sender-derived key.** A sender can derive a
  per-payment secp256k1 or Spirit key, not a leanSPHINCS one. Row M answers with a classical
  bootstrap key, Row Z with a zero-knowledge claim (§6).

## 6. Spending schemes

Under a hash-based Ethereum (leanSPHINCS as the protocol's PQ verifier, ML-DSA not favoured),
there are only two ways to give a stealth account a key that only the recipient controls,
without linking the recipient's accounts: a **classical bootstrap key** the sender can derive
(Row M), or a **zero-knowledge claim** (Row Z). Every other hash-based idea (a shared
recipient key, a Merkle tree of one-time keys, a hash lock on a recipient key) reveals a
per-recipient value at claim time and links all of that recipient's accounts, unless a ZK
proof hides it. Lattice key homomorphism (Spirit, Row S) is the third way and is now research
only.

### 6.1 Row M — classical bootstrap, migrate on first claim (default, near term)

```
            payment                     claim (one tx)                        spend / sweep (later, separate tx)
 ┌─────────────────────────┐   ┌────────────────────────────────────┐   ┌──────────────────────────────────┐
 │ codeless EOA            │   │ PROOF  ECDSA       (stealth_sk)    │   │ PROOF  leanSPHINCS (pq_sk_j)     │
 │ addr = address(         │──▶│ PROOF  leanSPHINCS (pq_pk_j)       │──▶│ VERIFY                           │
 │   spending_pk + H(ss)·G)│   │ VERIFY                             │   │ SENDER  transfer / pool deposit  │
 │ key never used yet      │   │ SENDER setKey(LEANSPHINCS, pq_pk_j)│   │ ~6.7 kB, ≥ ~290k gas (author's)  │
 └─────────────────────────┘   └────────────────────────────────────┘   └──────────────────────────────────┘
```

| part | what it is |
|---|---|
| address | as `0x01` / ERC-8441 derive it today; no code, no factory, no per-chain constants |
| bootstrap key | `stealth_sk = spending_sk + H(ss)`, secp256k1, used **exactly once**, in the claim |
| PQ key | `pq_sk_j = KDF(seed, "pq-stealth/acct-key/v1" ‖ ss)` → leanSPHINCS keygen seed: unique per account, recoverable from the seed, stateless (many signatures) |
| after the claim (26508) | still codeless; protocol keystore record `(LEANSPHINCS_VERIFIER, pq_pk_j)`; ECDSA transactions invalid; `ecrecover` `r = 0` path for permits |
| after the claim (26495) | code `0xef0101 ‖ DEFAULT_ACCOUNT` + a keystore-contract row; `ecRecover` blocked unless vouched |
| registry | no new key: a `spend_id` in the recipient's existing entry |
| rotation / recovery | `setKey`, per account / seed, and 26508 policy keys |

- **Claim** is **exactly the canonical Hegota migration transaction**, nothing added (D14).
  **Sweep** is a later, separate transaction.
- **Migrates every existing ERC-8441 / scheme5 / ERC-5564 scheme-1 stealth EOA in place.**
- **Safety of an unclaimed account after a CRQC** rests on four things:
  1. the KEM keeps `ss` secret (ERC-8441's ML-KEM-1024 hybrid);
  2. **no one who already knows `ss` has a CRQC** (new in v7.1, D23);
  3. the claim is not visible before inclusion (private route);
  4. the protocol still accepts ECDSA-authorised `setKey` for never-seen keys (D15, now the
     **critical** protocol ask: without it, PQ stealth payments stop at the cutoff until Row Z
     exists).
- **The delegated scanner after a CRQC (v7.1).** A CRQC recovers `spending_sk` from the
  public registry entry, and `stealth_sk = spending_sk + H(ss)` then needs only `ss`. A
  delegated scanner holds the viewing keys, so it knows `ss` for every payment it scans. A
  scanner with a CRQC, or anyone who compromises the scanner and has a CRQC, can therefore spend
  **every unclaimed Row M account it has seen**, without breaking the KEM. Before a CRQC this
  is harmless (`spending_sk` is safe). After one, delegation becomes a spending risk. Wallet
  rule (D23): once a CRQC is feared, stop delegating scanning for Row M and claim every account
  the scanner knows about. Row Z does not have this problem: `ss` and `C` do not give `msk`.
  - Consequence for kem-agi's §10.3 claim 3 ("a KEM break reveals at most which payments are
    the receiver's, never a key that spends them"): for Row M it **holds only while secp256k1
    holds**. After a CRQC, a KEM break also gives every unclaimed account's `stealth_sk`. The
    spec states this rather than claiming it.
  - It also hardens the case for claim promptly (D21): the exposure window is payment → claim
    for both the KEM-breaker and the scanner.
- **Exposure window per account = payment → claim.** Wallet rule: claim promptly (D21).

### 6.2 Row Z — zero-knowledge claim (long-term target)

The only hash-based way to stealth accounts that never use ECDSA and stay unlinkable.

**Keys.** The recipient holds `msk` (from its seed) and publishes `C = H(msk)` (32 bytes) as
its `spend_pk` for this `spend_id`.

**Address.** The sender computes, from public data and `ss`:

```
acct_commit = H(label("pqsap/spend/zk-acct/v1") ‖ C ‖ ss)  (v7.3: H = keccak256, D31; v7.5: label() pads to 32 bytes, D36)
address     = keccak256(0x50 ‖ ZK_CLAIM_VERIFIER ‖ acct_commit)[12:]      (26508 form)
```

v7.4: this is 26508's proposal. EIP-8141's draft has no such address; its account born
without ECDSA gets a `CREATE2` address (EIP-7997 factory) from an initcode that stores the
verifier and key, and its first transaction is excluded from the public mempool (Q-Z).

0 bytes added to the announcement; the scanner recomputes it from `ss` like any other row.

**Claim statement** (public inputs: `acct_commit`, the transaction's signature hash, and the
new key `pq_pk_j`; private: `msk`, `ss`):

```
acct_commit = keccak256(label("pqsap/spend/zk-acct/v1") ‖ keccak256(label("pqsap/spend/zk-c/v1") ‖ msk) ‖ ss)
```

(v7.4: corrected to the spec's labels; v7.3 still showed an older label and a bare `H(msk)`.
v7.5, D36: `label(s)` is the text zero-padded to 32 bytes, and `claim_digest`'s lengths are
`u64be`, so every field is on a 16-byte boundary.)

With one public input, the statement is `claim_digest = keccak256(label("pqsap/spend/zk-claim/v1")
‖ acct_commit ‖ u64be(len sighash) ‖ u64be(len pq_pk) ‖ sighash ‖ pq_pk)`, with `msk`, `ss`,
`sighash` and `pq_pk` private. The verifier recomputes `claim_digest` from public data. This
is the form the leanVM program proves (v7.5).

The proof reveals neither `C` nor `ss`, so claims do not link a recipient's accounts. Binding
the signature hash and `pq_pk_j` stops a front-runner from reusing the proof for another key.
**Who cannot claim:** the sender and a delegated scanner know `C` and `ss` but not `msk`, and
a CRQC does not change that (no elliptic-curve key is involved), so Row Z is safe to delegate
scanning for after a CRQC, unlike Row M (§6.1).
After the claim, the account sets its key to `pq_pk_j` (leanSPHINCS; EIP-8141's set-key), as in
Row M, so the proof is paid once.

**Why this fits a hash-based Ethereum:** the statement is two hashes. It can be one more
claim inside the block-level STARK that EIP-8288 (planned after Hegota) aggregates, it uses
the same PQ proof system every pool needs (§4.3), and under aggregation a claim could look
like any aggregated proof. It removes the bootstrap key, so funds no longer depend on the KEM
and no cutoff exemption is needed.

**Open, to be settled in phase 7:**
- whether a protocol verifier can accept such a claim, or whether it needs a contract
  verifier (then: proof size and verification gas standing alone on L1);
- ~~which hash inside the proof~~ **settled in v7.3 (D31): keccak256** inside and outside,
  because leanVM proves Keccak natively and the EVM computes it;
- **route (v7.3, D30):** a leanVM proof aggregated by EIP-8288. It goes on chain either as a
  leanSTARK dependency `(LEANSTARK_SCHEME, claim_digest, vk_hash)`, reserved in the 8288
  draft, at ~36k–105k gas per claim (estimate, v7.4 inputs), or as a leanPCS statement (draft
  EIP by Greg Hirsch, 2026-11-01): EVM PIOP plus an aggregated PCS opening at 60,000 gas,
  ~104k–176k per claim from old figures for other statements. Both need a **zero-knowledge**
  proof: the leanPCS prototype is not ZK yet, and leanVM's README and Lean formalization claim
  no zero knowledge (v7.4). Both reveal a Row Z-specific `vk_hash` or PIOP contract
  (D28);
- **writing the circuit: Clean (zkSecurity's Lean 4 DSL, Verified-zkEVM grant, MIT), path 1 of
  Q-C, done in v7.4 (D32).** `lean/` on the draft branch holds:
  - `RowZ/Spec.lean`: the relation over Clean's executable keccak256;
  - `RowZ/Circuit.lean`: 64 byte lookups, two calls of Clean's verified Keccak-f
    `Permutation` gadget (30,912 witness cells each), padding and labels as constants, an
    equality on the 32 output bytes; **soundness and completeness proved** for every prime
    `p > 2^16 + 2^8`, bundled as a `FormalAssertion`; `#print axioms` shows no `sorryAx`
    (Lean's three plus three `bv_decide` axioms from Clean's own gadgets);
  - `RowZ/Vectors.lean`, `RowZ/Bridge.lean`: Clean's keccak256 against the Python and Rust
    vectors, and the circuit's lane-level spec against keccak256 on the four rows.

  Not proved: that the lane-level spec equals keccak256 for every input (vectors only); that
  Clean's permutation is FIPS 202's; the link to a leanVM program; the binding of `sighash`
  and `pq_pk` (left to the proof system). A mutation check confirms the bridge rejects a
  SHA3-style pad that the circuit's own proofs accept.

  *Corrections to v7.3.* Clean **does** have verified Keccak-f (theta, rho-pi, chi, round,
  permutation, `AbsorbBlock`), SHA-256 and BLAKE3 gadgets; v7.3's "no Keccak" came from a
  summary of its README and blog, not its source.

  *Finding.* Clean's `AbsorbBlock` (and its spec `absorbBlock`, used by its `KeccakInductive`
  table) XORs block lane `i` into state index `i`, but the permutation's state is column-major,
  so indices 0–16 are not the rate lanes (index 4 is a capacity lane). It is a sponge, not
  keccak256's. `Bridge.lean` proves the disagreement on a vector. Worth reporting to Clean's
  maintainers, with the repo owner's go-ahead.

  *Path 4 (v7.4 found it, v7.5 did it, D37).* leanVM's repository has its own Lean 4
  formalization: its instruction set (six instructions, `KECCAK` = one Keccak-f[1600]) and
  knowledge-soundness and completeness proofs in the random-permutation model. `leanvm/` on
  the draft branch holds:
  - the claim as a hand-assembled leanISA program (14 `SET`, 4 `KECCAK`, 4 `XOR`; 31 steps),
    written for leanVM's Rust prover and for Lean from one table by
    `tools/gen_leanvm_claim.py`; the witness enters as hints;
  - a run of leanVM's prover on the four rows: execution, proof and verification, plus
    refusals (wrong witness byte, another row's public input, a flipped proof bit). Measured:
    188,112–190,792 bytes at rate 1/2, 111,440 at 1/16; 0.72–0.97 s to prove, 11–19 ms to
    verify, on a 4-vCPU cloud container;
  - `leanvm/formal` (Lean v4.36.0 on leanVM's `Spec` and `Security`, no Mathlib):
    **`RowZVm.sound`**, every `ValidExecution` of the program holds a witness of the
    `claim_digest` relation over leanVM's keccak256, lengths 32/32/40/40; and
    **`RowZVm.knowledgeSound`**, which carries it to accepted proofs given leanVM's
    `KnowledgeSoundness` (leanVM proves that for its extractor, `LeanVM.theorems_hold`; taken
    here as a hypothesis). Keccak-256 over whole words is proved to absorb words, for every
    input. `#print axioms`: Lean's three only. Vectors by `decide +kernel`.

  Not proved by path 4: that leanVM's prover and verifier implement its `Spec`; zero
  knowledge. *v7.9:* the bytecode is no longer a gap. `RowZVm/Bytecode.lean` holds leanVM's
  own encoding of the Rust program (`stacked_bytecode`, 512 words), every Rust run checks that
  the file is current, and `RowZVm.bytecode_eq` proves the words are `bytecodeWords
  RowZVm.program` (`decide +kernel`; propext and Quot.sound only, CI-checked). Path 4 closes
  path 1's open items for the leanVM program: the one-block/keccak256 gap (proved for
  word-aligned messages), the link to the prover, and the binding of `sighash` and `pq_pk`
  (inside `claim_digest`).
  *Path 5 (v7.6, D38).* leanPCS (`leanEthereum/leanPCS`, branch `zk-with-basic-WHIR` at
  `f1c94d54`) checks a STARK's PIOP in an EVM contract and aggregates its PCS openings under
  EIP-8288. On that branch the PCS is plain WHIR, `PCS_GAS` is 5,000 per proof frame (main's
  draft: `PCS_STATEMENT_GAS` 60,000), and an application gets zero knowledge from what it
  commits. Its example, a Keccak-256 Merkle membership of depth 32, is a Merkle opening plus a
  preimage opening; Row Z needs only the preimage opening. `leanpcs/` on the draft branch:
  - Row Z's circuit built with leanPCS's builder: `msk`, `ss` and `claim_digest` as free bits,
    one Keccak-f for `C` and one for `acct_commit`; 2^18 rows (the example needs 2^22);
  - leanPCS's v5d prover and its PIOP contract, generated for this circuit, unchanged. The
    public values are the example's two 32-byte slots, `acct_commit ‖ claim_digest`, which
    are the frame's message;
  - measured on the four rows, 4 vCPUs: prover 0.46–0.53 s, verifier 24–27 ms, frame 386 bytes,
    PIOP execution 11,007 gas, 29,704 gas paid (the floor). The same frame size and gas as
    leanPCS's own example: the frame does not grow with the circuit;
  - checks on every row (the vectors, the Rust verifier, the openings, what the block proves,
    `LEANPCS_VERIFIER` on revm) and refusals (another `acct_commit`, another `claim_digest`,
    another PIOP key, a flipped bit, another proof's openings, a wrong `msk` or `ss`).

  *Deployable form (v7.8, D40).* EIP-8141's proof that signs its transaction: `key =
  ROWZ_PIOP ‖ acct_commit` (`k = 52`) and 40 zero message bytes, which the protocol resolves to
  the signing hash (`m = 40`). `leanpcs/deployable/`:
  - the circuit takes `msk` and `ss` (512 free bits); `acct_commit` is its one public value, the
    statement's first four words, the other four zero. The signing hash is not in the circuit:
    the PIOP absorbs the resolved claim before any challenge, as the leanPCS draft requires of
    every PIOP, so a proof for one transaction fails for any other. The signing hash binds
    `pq_pk`, so `claim_digest` goes;
  - the account checks `HASCLAIM(LEANPCS_VERIFIER, p, 94)` on `0x34 ‖ 0x28 ‖ ROWZ_PIOP ‖
    acct_commit ‖ signing hash`, which is the draft's standard check;
  - leanPCS's code takes only its membership layout (`k = 32`, `m = 64`), so `vendor.sh` fetches
    the pinned commit and applies `leanpcs-52-byte-key.patch`: the statement, the Rust
    verifier's empty-key check, the contract's entry and where it reads the statement's words.
    leanPCS's EVM model passes a frame's message as it is, so the program resolves the zero
    message itself; each vector's `sighash` stands in for the signing hash;
  - measured on the four rows, 4 vCPUs, three runs: prover 0.28–0.39 s, verifier 23–24 ms,
    frame 382 bytes, PIOP execution 10,777 gas, 29,448 gas paid (the floor). The contract is
    4,452 bytes with 299 `FIELD_MUL`s;
  - checks as for the prototype, plus: the frame's message is 40 zero bytes, the resolved claim
    is the account's 94 `HASCLAIM` bytes, the unresolved frame is refused, and with `ROWZ_PIOP`
    as `ZK_CLAIM_VERIFIER` each `acct_commit` gives the vector's address. Refusals as for the
    prototype, with another transaction's signing hash in place of another `claim_digest`.

  The prototype stays, on leanPCS unpatched, as the baseline that runs leanPCS's code as it
  is.

  Not proved by path 5: that the circuit computes the relation (tested on the vectors;
  *v7.10:* proved, see below); leanPCS's protocol on its current PCS (its Lean proofs cover its own circuit on its previous
  PCS, and it says v5d "rests on tests"); its zero-knowledge hypothesis `WiringCheck5` for this
  circuit. *v7.9:* the condition `WiringCheck5` states (the `b` correction's denominator is a
  nonzero quadratic in α) and the pole condition hold for both Row Z circuits as leanPCS's Rust
  computes them, and both programs print the quadratic. leanPCS's Lean theorems fix its
  membership circuit, so they would need restating for Row Z's. On that membership circuit at
  the pinned commit, the Rust's quadratic (`c_1, c_2` = 1290193370108162130,
  1043137373413828860) is not the one leanPCS's Lean run published (5287901263603474502,
  1088465089426765114), with the same field and encoding; leanPCS's differential tests predate
  its latest Rust, so the two may have drifted. Settling it needs leanPCS's Lean build.
  leanPCS's README warns that the code is unreviewed. leanVM by recursion (π2) would carry path
  4's program, but π2 is not zero knowledge, so it is not a private route.

  *v7.10: the circuit, proved (`leanpcs/formal/`).* leanPCS's Lean has its own transcription of
  its circuit builder and proofs that its Keccak gadget computes Keccak-256 of a 64-byte block.
  `leanpcs/formal/` vendors them, with leanerVM's Keccak-256 spec (a transcription of the same
  `verifier.py` as path 4's), and needs no Mathlib. On top: Keccak-256 of a 96-byte message bit
  by bit; Row Z's rows transcribed, the two hashes and `finish` up to the rows the gates use
  (the packing of the eight public words, the anchors). `field_knowledge`: outputs over any
  commutative ring of characteristic 2 with no zero divisors (GF(2^64) is one) that satisfy
  those rows are bits on the rows of the two hashes (an input row reads itself three times, so
  `v = v²`), hold an `msk` and an `ss` in the input rows, and put the public words of
  `acct_commit` in the anchors. `field_knowledge_pinned`: with the anchors pinned to an
  `acct`'s words, and the field mapping 64-bit words one to one, `acct` is `acct_commit`.
  `lake exe rowz-rows` and the deployable program both hash the rows (226,514 for the hashes,
  227,018 used) and check the committed `rows.txt`, so the rows proved are the Rust's. Taken as
  given: that σ makes each cell hold its source's value (leanPCS's `Kc3Closed` proves that
  for its membership circuit, with Mathlib), and that leanPCS's GF(2^64) is such a ring.
- **field conflict:** EIP-8288 mentions KoalaBear (its 2^24 trace limit), while the leanVM and
  leanPCS repositories use a binary field (GF(2^192), WHIR, Keccak). This plan follows the
  repositories until the EIP is updated;
- the verifier id: unless claims share the format of ordinary aggregated proofs, the
  `ZK_CLAIM_VERIFIER` id marks Row Z accounts (§7);
- proof sizes: **measured in v7.5** for this statement in leanVM: 111,440–190,792 bytes
  (rates 1/16 to 1/2), in line with EIP-8288's "over 128 kB"; not zero knowledge, and no EVM
  verifier exists, so standing alone it is ≥ 7.1M–12.2M gas of calldata (§11.1). **v7.6:** on
  leanPCS, a 386-byte frame in zero knowledge, 29,704 gas; the openings (~1.2 MB) stay off
  chain. **v7.8:** 382 bytes and 29,448 gas in the deployable form.

**The sender's secret in the claim (v7.7, D39).** The claim's witness is `msk` and `ss`, and
the sender knows `ss`. With hash-based keys that cannot be avoided. The sender builds the
address alone, from the public `C` and its own randomness. To keep `C` hidden, the address must
depend on a value that only the sender and the recipient know, which is `ss`. The recipient's
viewing key recovers it by decapsulating, so nothing has to be handed over. The claim must
then show that the address was built from the recipient's `C`, and with hashes alone the proof
can only do that by recomputing the address from `C` and `ss`. Elliptic-curve stealth
addresses have the same dependency, folded into the key by addition:
`stealth_sk = spending_sk + H(ss)`. Only a key scheme with algebraic structure folds it in:
elliptic curves, lattice key blinding (Row S, research), or a GPV-style lattice trapdoor with
which the recipient samples a key for the new public value.

`ss` gives no power to spend. It yields `C` and `acct_commit`, never `msk`. The proof hides it
from everyone else, and the claim tells the sender nothing it did not know when it paid.

What was considered to get around it:

| option | what it changes | verdict |
|---|---|---|
| an account tweak `t = keccak256(label ‖ ss)` in place of `ss` | the spending side cannot compute the view tag or the profile's `H(ss)` | dropped: the view tag is public, Row M's spending side holds `stealth_sk` until the claim anyway, and nothing else is derived from `ss`. The sender still knows `t` |
| the account key from `pq_master` and the address, not `ss` | later spends need nothing derived from the payment | rejected: a leaked `pq_master` alone would open every claimed account, by trying it against each account that has a key installed. With `ss`, the attacker also needs the viewing side |
| the proof made at scan time, binding `(acct_commit, pq_pk)`, with the proof-of-possession signature binding the transaction | the device that sends the claim needs neither `msk` nor `ss` | not adopted: the wallet keeps its address list anyway (a cache, rebuilt by rescanning), so dropping `ss` early buys nothing, and the prover still holds `msk` and the viewing key together. It would fit leanPCS's current layout (`acct_commit` and a digest) |
| a cold signer and a hot prover: the device with `msk` signs `claim_digest` under a hash-based key whose public key is `C` (XMSS-style); the prover, holding `ss`, proves in zero knowledge that the signature verifies under some `C` with `acct_commit = H(C ‖ ss)` | `msk` never meets `ss`; a hardware wallet can approve claims it cannot prove; a compromised prover cannot claim | **kept as an option** for hardware wallets. It costs a signature check inside the circuit: a few hundred Keccak-f instead of two, so about 2^25–2^26 rows against 2^18 (at about 114k rows per Keccak-f, as in Row Z's leanPCS circuit and leanPCS's membership example) and a prover time of roughly 20 s to 2 min (estimate, scaled from 0.5 s at 2^18 here and leanPCS's 2.4 s at 2^22). `C` becomes a signature key, and the cold device tracks which one-time keys it has used |
| the same split by recursion (PCD): the `msk` device proves "`C = H(msk)`, and I endorse this `claim_digest`", and the prover checks that proof inside its own | as above | not preferred: the inner proof does a signature's job at a higher cost inside the circuit, a hardware wallet cannot run a STARK prover, and leanPCS's recursion example is not zero knowledge |
| aggregation (PCD) | a builder folds many users' claims into one proof per block, with no secrets | EIP-8288's job; it lowers cost and changes nothing about `ss`. A wallet must not fold its own claims together (wallet rule 5) |

### 6.3 Row S — Spirit (research only)

Demoted in v7 (D19). Spirit's long-term target was Track D signatures on an ML-DSA protocol
verifier (former D16). If ML-DSA does not become a protocol verifier, Spirit has only a
contract verifier: millions of gas, above the public mempool's 100,000-gas validation budget,
and a crowd of one. Kept for study (the reference repo already has it), and D3's Track R / D
apply only if ML-DSA returns. Address form unchanged: `keccak256(0x50 ‖ VERIFIER ‖ CRS_V1 ‖
t1_ot)[12:]`.

### 6.4 Fallback — CREATE2 contract account

The v1–v3 design. Built only if native PQ accounts slip (Q-P).

### 6.5 Idea — a stealth wormhole for ETH (v7.7, Q-B)

Not a row. It answers another question: what if the stealth address is never spent from at
all, and the recipient spends only its amount?

EIP-7503 ("zero-knowledge wormholes"; Stagnant, created 2023-08-14; read 2026-12-23) sends ETH
to an address nobody can sign for, and later withdraws the amount to any address with a
zero-knowledge proof:

- the burn address is `sha256(0xfe ‖ secret)[12:]`. Someone who finds a burn address equal to
  an address they already control could withdraw and also spend normally. That search takes
  about 2^80 hashes; the EIP requires 24 bits of proof of work on the secret, which it says
  raises it to 2^92, and caps each deposit at 32 ETH;
- the proof shows a transfer log to the burn address under a recent beacon block root, through
  a SHA256 Merkle branch. Logs for ETH transfers come from EIP-7708;
- the nullifier is `sha256(0x01 ‖ secret)`. A partial withdrawal leaves a hidden change note;
- a new transaction type mints the ETH, so it needs a fork, and it covers ETH only. Its
  security section is one sentence: a faulty implementation can mint unlimited ETH.

In 7503 the person who makes the address is the one who withdraws. In SAP the sender makes the
address and must not be able to withdraw, so the secret splits:

- the address comes from `acct_commit = H(C ‖ ss)` as in Row Z, e.g. `H(0xfe ‖ acct_commit)[12:]`,
  and the payment is a plain ETH transfer from any wallet;
- the withdrawal proves knowledge of `msk` and `ss`, and a transfer log to that address;
- the nullifier includes `msk`, e.g. `H(label ‖ msk ‖ acct_commit)`, so the sender cannot spot
  the withdrawal;
- the proof of work falls on the sender, because an attacker searching for collisions varies the
  per-payment part. The sender grinds a nonce into the address until it meets the target (about
  2^24 hashes) and puts the nonce in the announcement.

What it would remove: the claim transaction, the per-account key, the special address form
(Q-Z), and the gap between a stealth account and an ordinary leanSPHINCS account, since the
funds land in the recipient's own account. The withdrawal is not tied to the payment address,
while a Row Z claim names the account it claims. The withdrawal proof is a Merkle opening plus
hash preimages, the shape of leanPCS's membership example.

What it would cost:

- a fork that mints ETH, from a stagnant EIP;
- ETH only. The protocol cannot mint tokens, and "any asset" is SAP's edge in §3.5;
- the 160-bit address bound above;
- privacy that is weaker than it looks. Amounts are public at both ends (change notes help),
  and announcements mark which deposits are stealth payments. Those never move, so they stand
  out among a withdrawal's possible sources;
- nullifiers kept forever, one per payment;
- `ss` is still a witness (D39);
- no measured cost: EIP-7503 proves against SHA256 roots, and leanPCS has Keccak gadgets only.

## 7. Indistinguishability: which crowd a stealth account hides in

**What already leaks.** ERC-5564's `Announcement` event publishes `stealthAddress`, so an
address being a stealth address is public today. SAP's privacy claim is that the **receiver**
is hidden, by the KEM. Looking like a default account matters for (a) anything the spend
reveals beyond "an announced address spent" (wallet, scheme, timing, destination), and
(b) any future design that announces separately from the payment (`POST.md` suggests this).

| row | blends in with | stands out when |
|---|---|---|
| M | **legacy EOAs migrating to PQ** during the Hegota migration era: the claim is the same transaction | migration wave ends ("a young account that migrates in its first transaction"); the claim and the sweep are adjacent; several claims are batched or funded from one place |
| Z | **any account whose proofs are aggregated**, if a claim can be a protocol-level statement in the block STARK; after `setKey`, an ordinary leanSPHINCS account | the `ZK_CLAIM_VERIFIER` id is visible on the address or the claim; claims are not aggregated |
| S (research) | nobody: a unique contract verifier; with ML-DSA, only under a shared-`rho` convention | always, today |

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
| recipient / delegated scanner | scan | decapsulate, view tag, compare address | **none**; but once a CRQC is feared, Row M scanning stops being delegated (D23) |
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
| recipient's first spend | ECDSA transfer | claim (EIP-8141's Example 1d migration transaction): **unmeasured**, floor ≥ one leanSPHINCS transaction, ~290k (EIP-8141's and 26490's figure; ~325k–349k by §11.1's estimate) | unshield: proof transaction (a private transfer is 1,069,469 Osaka / 1,368,409 bogota, measured by kem-agi) + **0.25%** | withdrawal: proof transaction, unmeasured here; relayer fee optional |
| later spends | ECDSA | ≥ ~290k per leanSPHINCS transaction (EIP-8141's figure; ~325k–349k by §11.1's estimate) | private transfer as above; no protocol fee | in-pool transfer, unmeasured |
| post-quantum delta | — | the claim and leanSPHINCS spends above | KEM: +30,271 gas per output (measured). **PQ proof: unknown.** Calldata only, if a proof of GordieHowe's stand-in size (55.5–123.9 KiB, author's, Zcash-style circuit, not Railgun's) were posted at today's EIP-7623 floor of 40 gas per byte: ~2.3–5.1M (estimate), before verification compute and before any aggregation | same unknown PQ proof cost; no KEM cost for deposits, a KEM cost for discoverable notes |

Points that matter more than the gas:
- **Percentage fees dominate pool costs for large amounts.** 0.25% in and 0.25% out of
  Railgun is 0.5% round trip; SAP has none.
- **Pools have no post-quantum proof cost to quote yet.** Every pool's PQ figure above is a
  placeholder for a proof system that is not deployed.
- **SAP's PQ cost is per account and paid once** if the recipient sweeps; its open number is
  the claim transaction, which phase 5 measures.

### 11.1 With EIP-8288 aggregation (v7.2; inputs corrected in v7.4)

EIP-8288 (Draft, 2026-06-03, Buterin and Coratger; no fork named, after Hegota per the
sources) replaces on-chain post-quantum signatures with 96-byte dependency triples in a
`DEP_VERIFY` frame. One recursive STARK per block proves them, built by mempool nodes and the
builder. The charges are:

- 3,000 gas per leanSPHINCS dependency, or 30,000 per leanSTARK dependency, as execution;
- `dependency_proof_gas` = 30,000 per triple, in intrinsic gas.

The 30,000 is charged for every scheme as written; both readings are carried.

Authorisation component only. These are estimates from `tools/cost_estimates.py`, embedded in
`docs/cost.md` on the draft branch:

| component | EIP-8141, in the clear | with EIP-8288 |
|---|---|---|
| one leanSPHINCS signature | 325,056–348,556 | 6,000–39,144 |
| Row M claim (ECDSA once + leanSPHINCS) | 328,056–354,676 | 9,000–45,264 |
| Row M sweep / later spend | 325,056–348,556 | 6,000–39,144 |
| Row Z claim (claim STARK + leanSPHINCS) | ≥ 8.7M–33.9M calldata alone, plus "many millions" to verify | 36,000–105,288, **if leanSTARK is enabled (reserved in the draft)** |
| Row Z claim, the measured leanVM proof (v7.5, not ZK) + leanSPHINCS | ≥ 7.5M–12.6M calldata alone; no EVM verifier | 36,000–105,288, same condition |
| Row Z claim via leanPCS, measured (v7.8 deployable form, ZK) + leanSPHINCS | — (leanPCS needs EIP-8288) | 35,448–68,592 |
| a pool's PQ proof (one STARK), proof part | ≥ 8.4M–33.6M calldata alone, plus verification | 30,000–66,144, same condition |
| a pool's PQ proof via leanPCS (its membership example, author's) | — | 29,704 |

Inputs (v7.4, D33): EIP-8141's native `LEANSPHINCS_VERIFIER` (23,500 gas, 6,772-byte
signature) and calldata floor (48 gas per byte for a protocol verifier's proof, 64 for every
other frame byte); EIP-8288's charges; a STARK over 128 kB up to 512 kB (EIP-8288). v7.2–v7.3
used EIP-8288's generic signature figures (2–3 kB, 150k–200k gas) and EIP-7623's 40 gas per
byte, which do not apply to frame transactions. EIP-8141 quotes ~290k for a simple leanSPHINCS
transfer's floor; 6,772 bytes at 48 gas already come to 325,056.

Consequences:
- **SAP's post-quantum spend becomes ordinary-priced.** The saving is the signature's bytes;
  native verification (23,500) already fits the mempool's 100k validation budget.
- **The pools' "unknown PQ proof cost" also becomes small**, so SAP keeps no meaningful gas
  advantage there (D27). Its case rests on the non-gas items of §3.3: no shared pool,
  operator, setup, fee or admin role, and per-account risk.
- **Row Z goes from millions to ~36k–105k**, conditional on leanSTARK dependencies, which the
  draft reserves. One STARK per transaction (`MAX_STARKS_PER_TX = 1`) fits one claim per
  transaction.
- **Row Z claims are not hidden by aggregation.** The triple shows the circuit's
  verification-key hash (D28).
- **The cost moves to the network.** Signatures and STARKs cross the mempool in wrappers; the
  builder carries ~256 kB per second and the block one aggregate of up to 1 MiB.
- Private-route claims rely on builders aggregating dependencies themselves. The EIP says
  this is the same task as for mempool nodes, but private submission is not covered.

## 12. Phases (v7.6)

Status after the first draft (§15): ✅ exit criterion met, ◐ drafted but exit criterion not
met, ○ not started.

| # | phase | output | exit criterion | status |
|---|---|---|---|---|
| 0 | plan | this file; Q-O, Q-P, Q-U answered | decisions recorded | ◐ Q-U answered (D29); Q-P mostly answered by EIP-8141's set-key (v7.4); Q-O open |
| 1 | motivation | `docs/why-sap.md` from §3–§4, every figure sourced; census refresh including L2s; Privacy Pools v2 and Railgun gas for the §11 flows; whether their wallets withdraw to stealth addresses; demand from wallet teams | reviewed by the repo owner before any spec text | ◐ `docs/why-sap.md` drafted from §3–§4; no census refresh, no review |
| 2 | scaffold | Cargo workspace; shared crates from scheme3 (`check_shared.py`); local chain with frame transactions (kem-agi devnode at bogota, or a Hegota devnet) | a frame transaction runs locally | ◐ workspace and shared crates ✅; no local chain with frame transactions (a simulated chain stands in) |
| 3 | spec | `spec/ERC-SSSS-pq-spending.md` as a §10.3 extension of the agile-suites profile: Motivation; Row M; Row Z specified as a statement and address form, marked experimental; §7 wallet rules (including claim promptly); migration; rotation/recovery; Security (KEM dependence, exposure window, cutoff exemption) | every MUST has a vector row, a test, or a named reason | ◐ drafted; every MUST mapped to a vector, test or reason except the wallet rules (§5–§7 of the spec) |
| 4 | Row M prototype | per-account key derivation; canonical claim; separate sweep; migrate an ERC-8441 stealth EOA in place | claim, refuse an ECDSA tx from the old key, then sweep with the PQ key | ✅ on the simulated chain, with an SLH-DSA stand-in for leanSPHINCS; not on a devnet |
| 5 | cost | claim, sweep, later spend, against `0x01`, `0x02` and the pool flows of §11, on one chain | `bench.py --check` re-derives every figure | ○ only stand-in proof bytes (§15) |
| 6 | vectors | independent Python generator for Row M derivations and Row Z addresses / statement inputs | `gen_vectors.py --check` clean | ✅ `gen_vectors.py --check` clean; PQ keygen pinned as golden, not independent |
| 7 | Row Z | the claim circuit (two hashes, bound to the signature hash and `pq_pk_j`) in a hash-based proof system (v7.3: leanVM, keccak256; Clean as the verification layer, Q-C); proof size and verification cost standing alone; questions to the 26495 / 26508 / EIP-8288 authors on claims as protocol-level statements | a claim proven and verified locally; size and cost recorded | ◐ v7.5: claim proven and verified locally with leanVM's prover, size and time measured, program proved sound in Lean against leanVM's semantics (`leanvm/`, D37), its bytecode proved equal to the verifier's (v7.9); not zero knowledge. v7.6: proven in zero knowledge on leanPCS and checked by its PIOP contract on revm, 29,704 gas (`leanpcs/`, D38). v7.8: the deployable frame layout, 29,448 gas, on leanPCS with a patch (`leanpcs/deployable/`, D40). v7.10: the circuit proved in Lean over the field, its wiring taken as given (`leanpcs/formal/`); questions not asked |
| 8 | protocol asks | ethresear.ch replies: (a) the cutoff exemption for never-seen keys (critical for Row M); (b) ZK claims inside block aggregation (for Row Z); and, on the EIP-8288 Magicians thread: (c) enabling leanSTARK dependencies (Row Z, pools); (d) whether `dependency_proof_gas` charges 30,000 per leanSPHINCS triple or is per scheme | posted, with this plan's reasoning | ○ |
| 9 | docs | README in the scheme3/5 style; integrator notes; wallet rules | fresh-clone smoke test | ◐ README drafted; no fresh-clone smoke test |

Spirit (Row S) has no phase; the reference repo keeps its implementation for study.

## 13. Open questions (v7.10)

Q-C. **Clean for the Row Z circuit (new in v7.3)?** *v7.4: path 1 done (D32). v7.5: path 4
     done (D37): the leanVM program is proved against leanVM's own semantics, so the prover
     candidate and the spec are connected.* Path 2 (Clean → Plonky3, wrapped) stays the
     fallback; path 3 if zkSecurity / Verified-zkEVM are interested. Report the `AbsorbBlock`
     finding to Clean only with the repo owner's go-ahead. Still open for path 1: a general
     proof that Clean's lane-level spec is keccak256 (path 4 proves the analogue over leanVM's
     Keccak). Still open for path 4: zero knowledge (v7.9: the bytecode comparison is
     proved). *v7.6: path 5 (leanPCS) gives zero knowledge with a circuit that is tested, not
     proved. v7.10: the circuit is proved in Lean over the field, its wiring taken as given.*

Q-Z. **Row Z's address form (new in v7.4).** 26508's `keccak256(0x50 ‖ verifier ‖ pk)[12:]`
     (a proposal) or EIP-8141's `CREATE2` born-keyed account (in the draft; first transaction
     outside the public mempool)? Both commit to `acct_commit` and the verifier. Default: keep
     the 26508 form in the vectors, specify both, and follow whichever the fork adopts.

Q-B. **A stealth wormhole for ETH (new in v7.7)?** §6.5. It needs EIP-7503 or a successor to
     ship, and covers ETH only. Default: record it, build nothing, and look again if a wormhole
     EIP moves.

Q-D. **Delegated scanning after a CRQC (new in v7.1).** D23 makes the wallet stop delegating
     Row M scanning once a CRQC is feared. Is that workable for wallets whose users rely on a
     scanning service, or should those users be steered to Row Z, or to a scanner that runs
     only on their own device? Can the scanner be given less than `ss` (for example, only the
     view tag) without breaking the match rule? Default: SHOULD in the draft spec (wallet rule
     6); raise it to MUST if wallet teams accept it in phase 1.

Q-U. ~~**Is §3's case strong enough to proceed?**~~ **Answered by D29 (v7.3)**: yes, as a
     public good that is straightforward to use. Phase 1 still refreshes the census and asks
     wallet teams, to shape the design, not to decide whether to do it. *Original text:* On-chain SAP use is small and falling, and
     pools now also pay strangers. The remaining case is §3.3 (funds outside any pool, fewest
     PQ dependencies, composition as the pool's withdrawal endpoint). Default: proceed only if
     phase 1 confirms demand (wallet teams, L2 census) and the withdrawal-to-stealth-address
     use in Privacy Pools v2 or Railgun wallets; otherwise narrow the ERC to that composition.

Q-O. **Row M: new `spend_id` or a revision of kem-agi's `0x02`?** Default: propose Row M as
     `0x03` and suggest retiring `0x02`.

Q-P. **Native design to target:** 26495/26490 (keystore contract + `0xef0101`; EIP-7851 and
     EIP-8151 scheduled for Hegota) or 26508 (codeless protocol keystore; a proposal).
     *v7.4: EIP-8141's draft now has a set-key operation (key in the account's storage, code
     `0xef0101 ‖ DEFAULT_ACCOUNT`, proof of possession required), and its Example 1d is Row M's
     claim. Default: target EIP-8141's set-key; keep the prototype's `Installer` abstraction
     until the fork is fixed.*

Q-V. **Protocol asks** (phase 8): (a) the cutoff exemption for never-seen keys (§6.1, critical);
     (b) ZK claims as protocol-level statements under aggregation (§6.2). Default: post after
     phase 3, with the spec text to point at.

Q-W. **Blending target** (§7): Row M's migrating crowd now, aggregated proofs later (Row Z).
     Settled by D18 unless ML-DSA returns.

Q-X. **Row Z's verifier.** *v7.3 default (D30): leanVM proof, EIP-8288 leanSTARK
     dependency; leanPCS as the alternative; keccak256 (D31). v7.6 default (D38): leanPCS, a
     proof frame checked by Row Z's PIOP contract, zero knowledge, measured; the leanSTARK
     route stays for the one-input form. v7.8 (D40): measured in the deployable layout, on
     leanPCS with a patch until leanPCS takes a 52-byte key and a 40-byte message.* Still
     open: enabling leanSTARK in 8288, zero knowledge (leanVM claims none, v7.4), and the
     field conflict. The leanVM program exists and is proved sound (v7.5, §6.2). Under
     EIP-8141 the public mempool admits only its own protocol verifiers' proofs, so a
     contract-verifier claim goes to a builder privately.
     *Original text:* protocol-level claim in the block STARK, or a contract verifier
     until then? And which hash inside the proof? Default: specify the statement abstractly,
     prototype with a contract verifier, ask for the protocol route (Q-V b).

Q-Y. **When Row Z exists, does Row M remain?** Default: yes, for existing stealth EOAs and as
     long as the cutoff exemption holds; new receivers may list Row Z first.

Q-Q. **Private route** for claims after a CRQC is feared: what does the spec require?

Q-T. **Token-only stealth accounts:** which gas option goes in the base spec (§9)?

Q-A. Row S: research only (D19); no phase. Q-G (Spirit security S14, S16): stated as open in
     the reference, not pursued here.

Q-K. **Recovery in the base spec:** none, virtual-key policy (26508), or the keystore
     contract's own policy (26495)?

Q-L. **Spend-side delay** against a stolen master?

Q-N. **Per-account PQ key scheme after the claim:** leanSPHINCS only (default, given D19), or
     also ML-DSA for HSMs if a verifier exists?

Q-F. Naming: no new `schemeId`; spec file `ERC-SSSS-pq-spending.md`. Q-H: ERC-8441 author
     list. Q-I: feature work on `claude/*` → PRs into `main`; `PLAN` never merged.

## 14. Decisions log

Round 1 (2026-12-22, repo owner):

- **D1 — smart account first, construction later.** *Superseded in form by D9; the signing
  scheme stays pluggable.*
- **D2 — viewing-agnostic.** *Kept; expressed as `spend_id` rows (D10).*
- **D3 — Track R + Track D** for Spirit. *Conditional since D19: applies only if ML-DSA returns.*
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
  convention**; the Spirit verifier contract stays experimental. *Superseded by D18–D19.*
- **D17 — the ERC must motivate SAP explicitly** (use cases, users, benefits, PQ UX, DevX, cost)
  and compare it with PQ Privacy Pools and PQ Railgun-style pools; this precedes spec text
  (phase 1).

Round 5 (2026-12-22, repo owner, approving the v7 changes, on the premise that ML-DSA is not
favoured as a protocol verifier):

- **D18 — Row Z (zero-knowledge claim) is the long-term "no ECDSA ever" target**, hash-based
  and unlinkable, sharing the PQ proof system pools need anyway.
- **D19 — Spirit (Row S) is research only**; no phase; D3 applies only if ML-DSA returns.
- **D20 — the cutoff exemption for never-seen keys (D15) is the critical protocol ask**,
  because Row M's lifetime depends on it until Row Z exists.
- **D21 — wallets claim promptly**: each account's exposure window runs from payment to claim.
- **D22 — Row Z gets a phase**: specify the claim statement, measure it standing alone, and
  ask the 26495 / 26508 / EIP-8288 authors about claims inside block aggregation.

Round 6 (2026-12-22, after the first end-to-end draft). D23 was approved by the repo owner. D24–D26
record choices the draft made, which stay open to revision:

- **D23 — after a CRQC is feared, Row M scanning is not delegated**, and the wallet claims
  every account a scanner already knows. A delegated scanner plus a CRQC spends unclaimed Row M
  accounts (§6.1). The spec states kem-agi §10.3 claim 3 for Row M as holding only while
  secp256k1 holds.
- **D24 — `pq_master` is derived by a hash-only path** from the wallet seed
  (`HKDF-SHA-256`, salt `pqsap/spend/pq-master/v1`), independent of every elliptic-curve and
  KEM key, and never delegated. Account keys are
  `HKDF-Expand(HKDF-Extract("pqsap/spend/acct-key/v1", pq_master), u8(len LABEL) ‖ LABEL ‖ ss)`.
- **D25 — first-draft stand-ins:** SLH-DSA-SHA2-128s for leanSPHINCS; frame transactions as
  structure with a placeholder signature hash; placeholder 20-byte verifier ids; a simulated
  chain for the devnet; Row Z's proof as the witness in the clear (tests only). Each is
  replaced when its real counterpart exists.
- **D26 — row ids in the draft:** Row M is proposed as `0x03` (Q-O default), Row Z sits at
  `0xf4` in the profile's experimental range until its verifier exists. Labels use the
  profile's `pqsap/` prefix and SHA3-256 outside the proof (Q-X decides inside).

Round 7 (2026-12-22, accounting for EIP-8288 on the repo owner's request; open to revision):

- **D27 — cost is shown with and without EIP-8288**, from one script with stated inputs. Under
  EIP-8288, SAP is not argued to be cheaper than PQ pools in gas; the motivation rests on the
  non-gas properties of §3.3.
- **D28 — aggregation makes Row Z cheap, not invisible.** Hiding Row Z claims needs a circuit
  shared with other uses, or protocol-level claim statements (Q-V b). D18 stands with that
  caveat.

Round 8 (2026-12-22, repo owner):

- **D29 — SAP is kept as an Ethereum public good that is straightforward to use.** This is the
  motivation, and it answers Q-U. Gas (equalised under EIP-8288) and usage counts inform the
  design but do not decide whether to do it. `docs/why-sap.md` leads with this (§0).
- **D30 — Row Z's route is leanVM under EIP-8288**: a leanSTARK dependency by default, a
  leanPCS statement as the alternative. Phase 8 asks for leanSTARK to be enabled (ask c).
- **D31 — Row Z's hashes are keccak256** (`C`, `acct_commit`, `claim_digest`), the hash leanVM
  proves natively. The profile's own values (`ss`, the tweak) stay SHA3-256. Applied on the
  draft branch in `b911469`, with vectors regenerated by the independent generator.

Round 9 (2026-12-22). D32 follows the repo owner's "go with path 1". D33–D35 are draft choices
from the double-check, open to revision:

- **D32 — Row Z's relation and circuit are specified and proved in Clean** (`lean/`), and CI
  rejects a `sorry`. Clean is the verification layer, not the prover.
- **D33 — cost inputs come from EIP-8141 for frame transactions**: its native leanSPHINCS
  verifier and its calldata floors (48 / 64 gas per byte). EIP-7623's 40 applies only to
  today's transaction types (the Railgun column).
- **D34 — A2 and A3 cite EIP-8141's set-key operation**; 26508 and 26495 / 26490 stay as
  earlier forms.
- **D35 — `0xf4` follows the profile's rule for experimental ids**: never in a receiver's list
  or paid on a public network; a public deployment takes a final `spend_id`.

Round 10 (2026-12-22). D37 follows the repo owner's "go ahead with path 4". D36 is a draft
choice made to write it, open to revision:

- **D36 — Row Z's hash inputs are word-aligned**: each label is zero-padded to 32 bytes
  (Solidity's `bytes32("...")`), and `claim_digest`'s lengths are `u64be`. Every field then
  starts on a 16-byte boundary, so leanVM's `KECCAK` reads whole cells and the program
  decomposes no byte. `C` hashes 64 bytes and `acct_commit` 96, one block each;
  `claim_digest` hashes 160 bytes at EIP-8141's sizes, two blocks. The address form is
  unchanged. Applied in `089f76b`, with vectors regenerated by the independent generator and
  the Clean proofs rebuilt.
- **D37 — the Row Z prover candidate is a hand-assembled leanISA program, proved against
  leanVM's formal semantics** (`leanvm/`). It proves the one-input `claim_digest` form at
  40/40 bytes. leanVM's own knowledge soundness enters as a hypothesis, which leanVM's proofs
  discharge for its extractor. CI runs the prover, builds the proof, rejects `sorry`, and
  checks that the end theorems use only Lean's three axioms.

Round 11 (2026-12-22). The repo owner pointed to leanPCS's `zk-with-basic-WHIR` branch, its
EIP draft and its membership example (a Merkle opening and a preimage opening, "the core things
about the privacy protocol"):

- **D38 — Row Z's private route is leanPCS, with a circuit of its own.** Row Z's relation is
  the example's preimage opening without the tree, so `leanpcs/` builds Row Z's two hashes with
  leanPCS's builder and runs its zero-knowledge prover and PIOP contract unchanged: a 386-byte
  frame, 29,704 gas. leanVM by recursion would reuse the leanVM program (D37) but is not zero
  knowledge. The leanVM program stays as the proved reference and as the leanSTARK route's
  claim. The target frame layout (`ROWZ_PIOP ‖ acct_commit` as key, the signing hash as
  message) needs leanPCS's statement and contract to take a 52-byte key and a 40-byte message.

Round 12 (2026-12-23). The repo owner asked whether spending can do without the sender's
secret, which the claim needs as an intermediate witness; whether PCD could aggregate the
secrets and forget them; whether some address derivation lets the recipient's trapdoor spend
without the sender's secret; and whether "a payment that is not spendable itself, but whose
amount can be spent" is zkWormhole:

- **D39 — Row Z's claim keeps `ss` as a witness.** With hash-based keys the claim must recompute
  the address from `C` and `ss`; only algebraic key schemes fold `ss` into the key (§6.2). An
  account tweak in place of `ss` was started and dropped on the repo owner's call, before any
  commit, because it hid only values that are public or already held. The account key stays
  derived from `pq_master` and `ss` (spec §3.3). The cold signer with a hot prover is the one
  variant kept, as an option for hardware wallets. The stealth wormhole is recorded as an idea
  (§6.5, Q-B).

Round 13 (2026-12-23). The repo owner asked for the deployable leanPCS form, and for whatever
else can be done locally:

- **D40 — Row Z's leanPCS frame is the proof that signs its transaction.** The key is
  `ROWZ_PIOP ‖ acct_commit` (52 bytes), the message 40 zero bytes resolved to the signing hash,
  and `acct_commit` the circuit's only public value; the transcript binds the signing hash, and
  `claim_digest` goes. leanPCS's code takes only its membership layout, so
  `leanpcs/deployable/` runs on leanPCS with a patch kept in this repository, applied to the
  pinned commit by `vendor.sh`. The membership-layout prototype (`leanpcs/`) stays unpatched.
  Offering the layout to leanPCS's authors waits for the repo owner's go-ahead.

Round 13, continued (v7.9). Local checks, no new decision: the leanVM bytecode is proved equal
to the program proved (path 4's trust-base item 2); the leanPCS wiring conditions are checked
for Row Z's circuits; the `WiringCheck5` mismatch on leanPCS's membership circuit joins the
findings to send out, with the repo owner's go-ahead; the simulated chain runs Row Z's claim
with the deployable leanPCS proof.

Round 13, continued (v7.10). A proof, no new decision: the leanPCS circuit's rows compute the
relation over the field, from the input bits to the public words in the anchors
(`leanpcs/formal/`); the wiring σ stays in path 5's trust base. The four findings are drafted as
messages for the repo owner to review before anything is sent.

## 15. First draft (v7.1)

Branch `claude/gifted-clarke-3010xr` (commits `c2781bb`, `1db0423`; v7.2 adds `1d1e885`, EIP-8288 cost; v7.3 `b911469`, `a3882bd`; v7.4 `0fc3b3b`, the Clean circuit, and `4d8d6b5`, the double-check; v7.5 `089f76b`, word-aligned inputs, `c22ab54`, the leanVM program, `c0944c5`, its Lean proof, and `8b74920`, docs; v7.6 `f4867d9`, the leanPCS claim, and `42c1340`, docs; v7.7 `34f347c`, docs on why the claim takes `ss`; v7.8 `724f307`, the deployable leanPCS form, and `f7409e9`, docs; v7.9 `a30ad0b`, the leanPCS wiring checks, `5a36375`, the leanVM bytecode proof, and `b58298a`, the simulated chain with the deployable proof; v7.10 `e800894`, the leanPCS circuit's two hashes proved on bits, and `aebfd39`, its rows proved over the field), end to end, unreviewed:

| path | what it holds |
|---|---|
| `spec/ERC-SSSS-pq-spending.md` | Row M (`0x03`) and Row Z (`0xf4`); base-layer assumptions A1–A6 (A4 = the cutoff exemption, A6 = the claim verifier); wallet rules incl. D23; migration; rotation/recovery; §10.3 claims table; requirement → test map |
| `crates/spending` | `wallet` (D24), `row_m`, `row_z`, `native` (frames, `Installer` over 26508 / 26495), `pq` (SLH-DSA stand-in), `sim` (three ECDSA policies) |
| `crates/{core,ec,kem,per-payment}` | ERC-8441 crates, byte-identical to scheme3 `9e9b3bd`, checked by `tools/check_shared.py` |
| `tools/gen_vectors.py`, `vectors/spending/vectors.json` | independent Row M / Row Z vectors (HKDF and keccak self-tested against published values) |
| `docs/why-sap.md`, `docs/cost.md`, `docs/row-z.md`, README, CI | from §3–§4 and §11 of this plan |
| `lean/` (v7.4) | Row Z's relation and claim circuit in Clean, soundness and completeness proved; vectors and bridge checks; CI builds it and rejects `sorry` |
| `leanvm/` (v7.5) | Row Z's claim as a leanISA program, run, proved and verified with leanVM's prover; `leanvm/formal` proves it sound against leanVM's formal semantics, and its knowledge soundness from leanVM's; v7.9: proves that the bytecode leanVM's verifier commits to is that program; CI runs and checks both |
| `leanpcs/` (v7.6) | Row Z's claim as a leanPCS proof frame: its circuit, a zero-knowledge proof by leanPCS's prover, leanPCS's PIOP contract checking it on revm, with gas; CI runs it |
| `leanpcs/formal/` (v7.10) | Lean, no Mathlib: the leanPCS circuit's rows (the two hashes, the packing, the anchors), over the field, put `acct_commit` into the statement's public words, on leanPCS's own Lean transcription of its builder (vendored); `lake exe rowz-rows` checks that they are the Rust's rows; CI builds it, runs the check and checks the axioms |
| `leanpcs/deployable/` (v7.8) | the same in the deployable layout (key `ROWZ_PIOP ‖ acct_commit`, the signing hash as message), on leanPCS with `leanpcs-52-byte-key.patch` applied by `vendor.sh`; v7.9: also runs `crates/spending`'s simulated chain with this proof behind `ZkClaim`; CI runs it |

What the tests show (simulated chain, stand-in scheme):
- an ERC-8441 payment is scanned with the real ERC-8441 crate, claimed in place under Row M, an
  ECDSA transaction from the old key is refused, and the sweep goes through with the PQ key;
- a Row M claim has exactly the shape and proof size of an ordinary EOA's migration (D14);
- a strict cutoff stops Row M and not Row Z; the exemption covers only a never-seen key
  installing a key;
- Row Z refuses a wrong `msk` and a front-runner who swaps in its own key (the proof binds
  `sighash` and `pq_pk`); v7.9: the same with the deployable leanPCS proof behind the claim
  verifier (`leanpcs/deployable/`), which binds the signing hash, and through it `pq_pk`;
- PQ account keys differ per account and do not depend on the elliptic-curve keys.

Measured here, stand-in only: claim proof bytes **7,953** (ECDSA 65 + pk 32 + SLH-DSA-128s
signature 7,856); sweep **7,888**. EIP-8141 fixes leanSPHINCS at 6,772 bytes. No gas.

What the draft does not have: a devnet with frame transactions, any gas figure, a leanSPHINCS
implementation, a deployable Row Z claim (v7.8 proves it in zero knowledge on leanPCS in the
deployable layout, on leanPCS with a patch; v7.10 proves its circuit in Lean, the wiring taken
as given),
phase 1's census and wallet-team answers, and a choice on
token-only accounts (Q-T), private routes (Q-Q) or recovery policy (Q-K).

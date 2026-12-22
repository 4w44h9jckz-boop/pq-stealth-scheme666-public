# Why a stealth address protocol, and how it compares

**Draft.** §0 records the repo owner's position (PLAN D29). §1–§2 are taken from `PLAN.md` §3–§4 (branch `PLAN`).
Phase 1 of the plan reviews them:
it refreshes the census on L2s, measures the pool flows, and asks wallet teams whether they
withdraw to stealth addresses. Until then, treat the conclusions as provisional. Every figure
names its source. "Measured" means measured by the named repository. "Author's" means quoted
from a post.

## 0. The case, in short

**SAP is worth keeping as an Ethereum public good that is straightforward to use** (repo
owner, PLAN D29). That is the reason to build it. It does not rest on gas or on today's
usage numbers.

- **A public good.** It is a pair of ERCs and two singleton contracts (the announcer and the
  registry). There is no operator, token, fee, admin role, trusted setup or pool. Any wallet
  can implement it from the text, and no one can turn it off or gate who uses it.
- **Straightforward to use.**
  - The receiver registers once and gets one name that anyone can pay.
  - The payer sends to an ordinary address.
  - The funds land in an ordinary account that holds any asset and talks to any contract.
  - Scanning and recovery come from the wallet seed.
- **It composes with pools.** It is the endpoint where a pool's withdrawal to a fresh address
  lands, and it can sweep into a pool when the receiver wants more privacy.

What "straightforward" does not cover, stated so the claim stays honest:

- the sender's wallet must implement SAP (registry lookup, KEM, announcement);
- under the post-quantum spending rows, the receiver sends one claim transaction per account
  before spending;
- the balance and later spends of a stealth account are public.

**Gas is not part of the case.** Under EIP-8288, post-quantum signatures and STARKs both cost
tens of thousands of gas, so a post-quantum pool's proof is no longer the expensive part
(`cost.md`). Sections 1 and 2 below give the detailed comparison and the usage census. They
inform the design. They are not the reason to do it.

## 1. Why SAP at all

### 1.1 What problem SAP solves, precisely

`kem-agi-4-privacy/POST.md` shows that a **one-pass anonymous payment to someone the payer has
never talked to needs a ciphertext** under the receiver's key, on chain or delivered some
other way. The ways around it are self-payment (Tornado Cash style), an interactive invoice,
or a pre-shared key (scheme5 channels).

**Shielded pools need that ciphertext too, for every transfer to someone else.** Railgun and
Privacy Pools v2 both carry encrypted notes to recipients (§2). So SAP is not the only
protocol for paying strangers privately. The question is narrower:

> For a payment to a stranger, should the funds land in a fresh **ordinary account**
> (SAP), or as a **note inside a pool** (Railgun, Privacy Pools v2)?

Both hide the receiver. They differ on what else is hidden, who the payer must be, what the
funds then depend on, and what they cost (§2).

### 1.2 Who uses it today

| protocol | measured usage | source and limits |
|---|---|---|
| ERC-5564 canonical announcer | **296** announcements in 748 days; 260 in the last 365 days; 156 in June 2026 alone | kem-agi census 2026-11-26, Blockscout, **mainnet only** |
| Umbra | **25,556** announcements since May 2021: 867 (2021), 7,542 (2022), 8,079 (2023), 4,161 (2024), 3,886 (2025), 1,021 (2026 to 24 Nov) | same; **mainnet only**, Umbra also runs on L2s, not counted |
| Railgun | **≤ 316,091** note ciphertexts since May 2022, ~190 a day | same, one RPC node, upper bound; **mainnet only**, Railgun also runs on BSC, Polygon, Arbitrum |
| Privacy Pools v2 | live on mainnet since 2026-09-01 (docs); **no usage figures found** | docs.privacypools.com |

Stealth-address products that notify through their own servers instead of the announcer are
not in these counts. **Reading:** on-chain SAP usage is small and has fallen since 2023;
Railgun's mainnet note count alone is ~12× all mainnet SAP announcements. The case for SAP
cannot rest on traction, and per §0 it does not. Phase 1 refreshes this census on L2s and asks wallet teams (Kohaku,
SAP wallets) for demand before any spec text.

### 1.3 What only SAP gives

These are the properties that remain after §2's comparison. Each must survive phase 1's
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
   to oneself, and its post-quantum form needs a contract change (§2.3).
6. **The fewest post-quantum dependencies of any option that pays strangers:** a KEM
   (ERC-8441) and a PQ account (Hegota). No post-quantum proof system. Tornado-style pools need
   no KEM, but they cannot pay a stranger. **Under EIP-8288 this stops being a gas advantage:**
   a pool's STARK would cost ~30k–64k gas, like a few signatures (`cost.md`). It remains an
   advantage in what must be built, deployed and trusted.

### 1.4 What SAP does not give, or does worse

- **Privacy after receipt is gone.** The account's balance, the amount received and every
  later spend are public. In a pool the funds stay private until withdrawn.
- **Only the receiver is hidden.** The payer, amount, asset and time are public. A Railgun
  shield to someone else has the same profile at payment time, but the funds then go private.
- **Each account pays its own spend authorisation**, which is costly after a CRQC (`cost.md`), and
  spending several accounts together links them.
- **The sender's wallet must implement SAP**: registry lookup, KEM encapsulation, the
  announcement. Only the funding step is an ordinary transfer. A pool payment equally needs
  a pool-aware wallet, so this is a tie, but "any wallet can pay" is false.
- **Token-only accounts need gas from somewhere** (the spec, Security Considerations), and whoever provides it can link them.

### 1.5 Use cases, with the honest alternative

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

### 1.6 The position the ERC should take

SAP is the **ordinary-account endpoint** of private payments: the way a stranger's payment, or
a pool's withdrawal, reaches an account that does not depend on any pool. It complements pools
rather than competing with them, and a post-quantum stealth address is what makes a pool's
post-quantum **withdrawal to a fresh address** possible without reusing an address. That last
point is the strongest motivation found so far and must be checked in phase 1: whether Privacy
Pools v2 or Railgun wallets already withdraw to ERC-5564 stealth addresses.

## 2. Comparison: SAP vs Tornado-style pools vs shielded pools with transfers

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

### 2.1 Flows

| flow | SAP | Tornado-style | Railgun | Privacy Pools v2 |
|---|---|---|---|---|
| **stranger pays recipient** | SAP-aware wallet transfers to a stealth address + announces | not possible (no transfers) | shield to the recipient's 0zk address (supported by the contracts; not described in the docs; wallet support unknown) | payer must first deposit and be approved, then transfer in-pool |
| what that payment reveals | payer, amount, asset, time; the stealth address is marked by the announcement | — | payer, amount, token, time at the shield | the deposit is public; the transfer hides payer, recipient and amount |
| **recipient holds funds** | public balance in an ordinary account | private note | private note | private note |
| **recipient spends to a public counterparty** | ordinary transaction (PQ: after the claim, see the spec) | withdraw with a proof | unshield, 0.25% deduction | withdraw with a proof; amount public; ASP root must match |
| **recipient consolidates many payments** | links the accounts unless swept into a pool separately | n/a | private inside the pool | private inside the pool |
| **payer hidden** | no | yes (deposit unlinked from withdrawal) | if paying from inside the pool | if paying from inside the pool |

### 2.2 Trust, policy and risk

| | SAP | Tornado-style | Railgun | Privacy Pools v2 |
|---|---|---|---|---|
| trusted setup | none | Groth16 ceremony | Groth16 MPC ceremony (Perpetual Powers of Tau), new one per circuit upgrade | Groth16 phase-2 ceremony per circuit (details not found) |
| operator / policy | none | none (Tornado) | optional PPOI list providers; supporting wallets impose a 1-hour unshield-only standby on new shields | ASP run by 0xbow; transact proofs must match the latest root exactly; ragequit as public exit |
| admin keys | none in the protocol | — | not examined | `UPGRADER_ROLE` can swap any verifier (docs) |
| funds at risk from one bug or forgery | one account | the whole pool | the whole pool | the whole pool |
| protocol fee | none | relayer fees | 0.25% shield, 0.25% unshield; broadcaster ~10% of gas (optional) | no base-pool fee found; relayer fixed fee |
| assets | anything an account can hold | fixed per pool | ERC-20 and NFTs | mainnet: ETH and three yield-share tokens |
| chains (docs) | any EVM chain with the announcer and registry | — | Ethereum, BSC, Polygon, Arbitrum | Ethereum, BNB Chain, Citrea |

### 2.3 Post-quantum exposure and migration

| | SAP | Tornado-style | Railgun | Privacy Pools v2 |
|---|---|---|---|---|
| **past privacy after a CRQC** ("harvest now") | scheme 1 / Umbra: every stored announcement reveals its receiver. ERC-8441: protected | protected: no ciphertexts stored, and Groth16 proofs reveal nothing | every stored note ciphertext (≤ 316,091 on mainnet) opens: amounts, tokens, owners | discoverable notes (X25519, on chain) open; out-of-band notes are not on chain |
| **funds after a CRQC, if not migrated** | scheme 1: unspent accounts stealable (the KEM is ECDH too). ERC-8441: stealable once the account's key is exposed | pairing setup broken → proofs forged → whole pool | proofs forged and BabyJubJub keys → whole pool | proofs forged → whole pool; ragequit owner keys are secp256k1 |
| **post-quantum pieces to replace** | KEM ✅ (ERC-8441 draft); spending (this plan, needs Hegota); registry key | proof system | KEM in the memo (measured: +30,271 gas, +1,120 B per output, no circuit change); shield-to-others needs a contract change; proof system; spend signature inside the circuit; address format (17,420 characters with a suite list, 177 with a commitment) | X25519 notes → PQ KEM; proof system; owner and relayer accounts |
| **hardest piece** | the per-account spend authorisation (the spec) | a PQ proof system | a PQ proof system plus in-circuit PQ signature | a PQ proof system |
| stated PQ plan (docs) | this work | — | none found | none found |

### 2.4 What the comparison says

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


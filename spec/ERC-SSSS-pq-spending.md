---
eip: SSSS
title: Post-quantum spending for stealth addresses
description: Spending schemes for the agile KEM suites ERC-5564 profile that end in a hash-based native account
author: TBD
discussions-to: TBD
status: Draft
type: Standards Track
category: ERC
created: 2026-12-22
requires: 5564, 6538, 8141
---

> **First draft, not for review yet.** This specification ships with a prototype
> (`crates/spending`), a simulated chain, and vectors from an independent generator. It sits
> on base-layer designs that are drafts: EIP-8141 frame transactions and their set-key
> operation, EIP-8288 aggregation, and the ethresear.ch account proposals 26495, 26490 and
> 26508. Text marked **[open]** depends on a question in `PLAN.md` §13 (branch `PLAN`).
> Values marked **[placeholder]** are stand-ins until that base layer fixes them.

## Abstract

This ERC adds two rows to the `spend_id` table of the agile KEM suites ERC-5564 profile
(that ERC's Section 10.3). Each row says which one-time address a sender pays and how the
receiver comes to spend from it with a post-quantum key. Both rows assume an Ethereum whose
protocol verifier for post-quantum keys is hash-based (leanSPHINCS).

- **Row M (`0x03`)** pays the same externally owned account as `0x01`. The receiver claims
  it with the canonical migration transaction. That transaction is signed once with the
  one-time secp256k1 key and installs a per-account leanSPHINCS key. Every later spend is
  post-quantum. Row M needs no contract and adds no announcement bytes. It also covers
  ERC-8441 and ERC-5564 scheme 1 stealth addresses that already exist.
- **Row Z (`0xf4`, experimental)** pays a codeless account whose address commits to the
  receiver's secret, hidden by `ss`. The receiver claims it with a zero-knowledge proof of that
  secret. The account never uses ECDSA, and its funds do not depend on the KEM.

## Motivation

A sender can derive a fresh secp256k1 key for a receiver, because secp256k1 keys add. It
cannot derive a fresh hash-based key, because hash-based keys have no such structure. So a
stealth payment under a hash-based Ethereum lands at an account that the receiver must take
over, unlinkably, before spending. There are two ways to do that:

- a classical key used once (Row M);
- a zero-knowledge claim (Row Z).

Every other hash-based idea reveals a per-receiver value when the account is first spent.
That value links all of the receiver's accounts.

Why a stealth address protocol is worth keeping at all, next to shielded pools that also pay
strangers, is argued in `docs/why-sap.md`. SAP is the ordinary-account endpoint of private
payments. Its funds sit outside any pool, with no shared soundness assumption, operator, fee
or admin role. With Row M it has the fewest post-quantum dependencies of any design that pays
strangers: a KEM and a post-quantum account, and no post-quantum proof system. And it is where
a pool's withdrawal to a fresh address lands.

## Specification

The key words "MUST", "MUST NOT", "REQUIRED", "SHALL", "SHALL NOT", "SHOULD", "SHOULD NOT",
"RECOMMENDED", "NOT RECOMMENDED", "MAY", and "OPTIONAL" in this document are to be
interpreted as described in RFC 2119 and RFC 8174.

### 1. Definitions

- `ss`, `H(ss)`, `stealth_pk`, `stealth_sk`, `address(·)`, `spend_pk`, `spend_id` are as in
  the agile KEM suites profile (its Sections 3 and 10). A wallet that claims an ERC-8441 or
  ERC-5564 scheme 1 address uses that scheme's `ss` and `stealth_sk` instead (Section 6).
- `SHA3-256`, `keccak256` as in that profile. `HKDF` is HKDF-SHA-256 (RFC 5869).
- `‖` is concatenation. `u8(x)` and `u64be(x)` are one byte and eight big-endian bytes.
- **PQ scheme** is the signature scheme of the protocol's hash-based verifier: a label
  `LABEL` (ASCII, at most 255 bytes) and a deterministic key generation from a seed of
  `SEED_BYTES` bytes. **[open]** leanSPHINCS's label, seed length and key generation are
  fixed when it is. The prototype uses SLH-DSA-SHA2-128s (FIPS 205) with
  `LABEL = "SLH-DSA-SHA2-128s (stand-in for leanSPHINCS)"` and `SEED_BYTES = 48`
  (`sk_seed ‖ sk_prf ‖ pk_seed`).
- **Install** means the base layer's operation that gives an existing account a
  post-quantum key and stops it from accepting ECDSA (Section 2).

### 2. What this ERC assumes of the base layer

| id | assumption | where it comes from |
|---|---|---|
| A1 | Frame transactions carry PROOF frames that verifiers check over one signature hash, then VERIFY, then SENDER frames. The account pays the fee from its own balance. | EIP-8141 |
| A2 | An existing EOA can **install** a post-quantum key `(verifier, pk)` in one transaction authorised by its secp256k1 key. After that, ECDSA no longer authorises it. | EIP-8141's set-key operation (`SET_KEY_SELECTOR`, in the Draft as of 2026-12-22): it stores the key in the account and writes `0xef0101 ‖ DEFAULT_ACCOUNT`. Earlier forms: 26508 `setKey`, 26495 / 26490 keystore row plus `0xef0101`. |
| A3 | The install takes a proof of possession by the new key over the same signature hash. | EIP-8141 set-key, step 3 (the transaction must prove the new key); its Example 1d is this ERC's claim transaction |
| A4 | **After any cutoff of ECDSA, A2 stays available to an account whose key has never been seen**: nonce 0, no code, no installed key. | **Not yet proposed.** Required for Row M after a cutoff; see Security Considerations. |
| A5 | (Row Z) A codeless account's address is `keccak256(0x50 ‖ verifier ‖ pk)[12:]`, and its first transaction reveals `pk` and is checked by `verifier`. | 26508, a proposal. **[open: Q-Z]** EIP-8141 (Draft, 2026-12-22) has no such address. It derives a keyed account born without ECDSA by `CREATE2` through the EIP-7997 factory, from an initcode that stores `verifier ‖ len(pk) ‖ pk`, and that account's first transaction is not eligible for the public mempool. |
| A6 | (Row Z) A verifier `ZK_CLAIM_VERIFIER` checks Section 4.3's statement. | **[open: Q-X]** Target: a leanPCS proof frame (draft EIP, `LEANPCS_SCHEME`; measured in `leanpcs/deployable/`), or an EIP-8288 leanSTARK dependency (`LEANSTARK_SCHEME`, reserved in its draft) |

A wallet MUST NOT pay or claim under a row whose assumptions the chain does not meet.

### 3. Row M: classical bootstrap, migrate on first claim (`spend_id 0x03`)

#### 3.1 Table row

| `spend_id` | one-time address the sender pays | key that spends | `spend_pk` |
|---|---|---|---|
| `0x03` | `address(stealth_pk)`, an externally owned account | `stealth_sk` once, to install the account key; then the account key | 33-byte compressed secp256k1 point |

`stealth_pk` is as for `0x01`. The address equals `0x01`'s for the same `spend_pk` and `ss`.
`0x03` and `0x01` MAY carry the same key.

**[open: Q-O]** `0x03` differs from `0x01` only in what the receiver promises to do. A
receiver lists it to say "I claim under Section 3.3". A sender treats the two alike. This
draft proposes `0x03` and suggests retiring the profile's `0x02` (a counterfactual contract
account), which Row M replaces without a factory. The alternatives are to revise `0x02`, or to
drop `0x03` and make Section 3.3 guidance for `0x01`.

#### 3.2 Sender and scanner

Unchanged from `0x01`. No byte is added to the announcement.

#### 3.3 Recipient

**Wallet root.** The wallet derives, from its seed:

```
pq_master = HKDF(salt = "pqsap/spend/pq-master/v1", ikm = wallet_seed, info = "", L = 32)
```

`pq_master` MUST NOT be derived from, or be computable from, any secp256k1 key, any KEM key,
or `ss`. It MUST NOT be given to a scanner.

**Account key.** For a matched payment with secret `ss`:

```
prk       = HKDF-Extract(salt = "pqsap/spend/acct-key/v1", ikm = pq_master)
acct_seed = HKDF-Expand(prk, info = u8(len(LABEL)) ‖ LABEL ‖ ss, L = SEED_BYTES)
(pq_sk, pq_pk) = PQ.KeyGen(acct_seed)
```

A wallet MUST use a different account key for every stealth account. A wallet MUST NOT derive
an account key from `stealth_sk`, `spending_sk`, or any value a scanner holds.

**Claim.** The claim is one transaction from the stealth address, at nonce 0, paying its fee
from the account:

```
PROOF   secp256k1    signature by stealth_sk over sighash
PROOF   leanSPHINCS  signature by pq_sk over sighash          (proof of possession)
VERIFY
SENDER  install(LEANSPHINCS, pq_pk)
```

- The claim MUST be the canonical migration transaction of the chain (A2, A3) for an ordinary
  EOA, with no frame, field or calldata added or changed. A wallet MUST NOT move value in the
  claim.
- Before signing, the recipient MUST check that `address(stealth_sk·G)` is the matched
  stealth address.
- `stealth_sk` MUST sign nothing but the claim.

**Spends.** After the claim, the account is an ordinary account with a leanSPHINCS key, and it
spends as one. The first spend (the sweep) SHOULD be a separate transaction, sent at an
independent time (Section 5).

### 4. Row Z: zero-knowledge claim (`spend_id 0xf4`, experimental)

Experimental, in the profile's `0xf0`–`0xfe` range, until A6 exists. As the profile requires
for that range (its Section 10.2), `0xf4` MUST NOT appear in a receiver's list on a public
network, and a sender MUST NOT pay under it there. Implementations MUST NOT pay under `0xf4` on
any chain without `ZK_CLAIM_VERIFIER`. A public deployment takes a final `spend_id`.

#### 4.1 Keys

```
msk     = HKDF(salt = "pqsap/spend/zk-msk/v1", ikm = wallet_seed, info = "", L = 32)
C       = keccak256(label("pqsap/spend/zk-c/v1") ‖ msk)
```

`label(s)` is the ASCII text `s` zero-padded to 32 bytes (Solidity's `bytes32("...")`). Every
field of this row's hashed messages therefore starts on a 16-byte boundary, which is how a
leanVM `KECCAK` reads a message: two 64-bit lanes to a memory cell. A field off that grid would
cost the claim program a bit decomposition to shift it.

| `spend_id` | one-time address the sender pays | key that spends | `spend_pk` |
|---|---|---|---|
| `0xf4` | Section 4.2 | a claim proof of `msk`, then the account key | `C`, 32 bytes |

#### 4.2 Address

From public `C` and `ss`, by sender and scanner alike:

```
acct_commit = keccak256(label("pqsap/spend/zk-acct/v1") ‖ C ‖ ss)
address     = keccak256(0x50 ‖ ZK_CLAIM_VERIFIER ‖ acct_commit)[12:]
```

`ZK_CLAIM_VERIFIER` is **[placeholder]** `0x00000000000000000000000000000000000050f4` (20 bytes). The scanner's match rule is the profile's: the derived
address equals `stealthAddress`.

**[open: Q-Z]** This is 26508's address form. EIP-8141's draft has no such form; its account
born without ECDSA has a `CREATE2` address from an initcode that stores
`ZK_CLAIM_VERIFIER ‖ len ‖ acct_commit` (A5). Either form commits to `acct_commit` and the
verifier, so the rest of this section is unchanged.

#### 4.3 Claim

Public inputs: `acct_commit`, the claim transaction's signature hash `sighash`, the new key
`pq_pk`. Private inputs: `msk`, `ss`. Statement:

```
acct_commit = keccak256(label("pqsap/spend/zk-acct/v1") ‖ keccak256(label("pqsap/spend/zk-c/v1") ‖ msk) ‖ ss)
```

A proof system that takes one public input uses

```
claim_digest = keccak256(label("pqsap/spend/zk-claim/v1") ‖ acct_commit
                         ‖ u64be(len(sighash)) ‖ u64be(len(pq_pk)) ‖ sighash ‖ pq_pk)
```

leanVM's public input is one 32-byte digest, so the leanVM claim program proves the statement
with `claim_digest` as its public input (`leanvm/`, for EIP-8141's 40-byte `sighash` and
`pq_pk`). The verifier recomputes `claim_digest` from the account's `acct_commit`, the
transaction's `sighash` and the new key, so the proof binds all three, up to a keccak256
collision.

The claim transaction is:

```
PROOF   ZK_CLAIM_VERIFIER  (acct_commit, proof)
PROOF   leanSPHINCS        signature by pq_sk over sighash     (proof of possession)
VERIFY
SENDER  install(LEANSPHINCS, pq_pk)
```

`pq_pk` is derived as in Section 3.3, with the same `pq_master`.

**Proof route [open: Q-X].** The claim proof MUST be zero knowledge: it hides `C` and `ss`.
Both candidate routes are hash-based over leanVM's binary field (GF(2^192)), which proves
Keccak natively, so this row's hashes are keccak256.

- **leanPCS (draft EIP).** The claim is a leanPCS proof frame. Its PIOP contract
  `ROWZ_PIOP` **[placeholder]** checks the proof and returns the statement of its PCS claims,
  whose openings EIP-8288 aggregates. The intended form is the draft's proof that signs its
  transaction: `key = ROWZ_PIOP ‖ acct_commit`, a 40-byte zero message that resolves to the
  signing hash, and `acct_commit` as the only public value. The signing hash binds `pq_pk`, so
  `claim_digest` is not needed. The account checks `HASCLAIM(LEANPCS_VERIFIER, p, 94)` on
  `0x34 ‖ 0x28 ‖ ROWZ_PIOP ‖ acct_commit ‖ signing hash`. `leanpcs/deployable/` proves the
  claim in this form, in zero knowledge, and checks it with its contract: a 382-byte frame,
  29,448 gas. leanPCS's code takes only its membership layout today, so that runs on leanPCS
  with a small patch; `leanpcs/` runs leanPCS unpatched with `acct_commit` and `claim_digest`
  as the message (`docs/row-z.md`, path 5).
- **EIP-8288 leanSTARK.** The claim becomes a dependency triple
  `(LEANSTARK_SCHEME, pub_input_hash = claim_digest, vk_hash)`. `LEANSTARK_SCHEME` is reserved
  in the draft until `get_deps_hash` is defined for it, and leanVM's proofs are not zero
  knowledge.

Either way, the frame or the triple names Row Z's contract or circuit, so claims are
recognisable as Row Z claims unless that contract or circuit is shared.

### 5. Wallet rules

A wallet that claims under Row M:

1. MUST claim with the canonical migration transaction only (Section 3.3).
2. SHOULD claim soon after the payment confirms. The exposure window of an unclaimed account
   runs from payment to claim (Security Considerations).
3. MUST send claims through a private route once a quantum computer is feared, so that no one
   sees `stealth_pk` before the claim is included. **[open: Q-Q]** what counts as a private
   route.
4. SHOULD send the sweep as a separate transaction at an independent time.
5. MUST NOT batch claims of different stealth accounts, or fund several claims from one
   source.
6. SHOULD stop using a delegated scanner for new payments once a quantum computer is feared,
   and claim every account the scanner knows about (Security Considerations).

Rules 3–5 apply to Row Z claims too.

**Token-only accounts [open: Q-T].** A claim is paid from the account (A1). An account that
received only tokens has no ETH for it. The options are:

- the sender attaches ETH (ERC-5564's suggestion);
- a sponsor pays (this links the accounts it sponsors);
- a permit plus a relayer, through 26508's `ecrecover` with `r = 0` (this links the account to
  the relayer);
- a pool deposit that pays its own fee inside a frame.

This draft does not choose one.

### 6. Migration of existing stealth addresses

ERC-8441, scheme5 and ERC-5564 scheme 1 stealth addresses are EOAs. Their owner claims them
in place, exactly as in Section 3.3, with that scheme's `ss` and `stealth_sk`. No new
registration and no new payment is needed. A wallet SHOULD claim every funded stealth address
it holds before any ECDSA cutoff that lacks A4.

ERC-5564 scheme 1 announcements carry an ECDH ephemeral key only. A quantum computer reveals
their `ss`, and with it (and the public `spending_pk`) their `stealth_sk`. Such accounts MUST be
claimed before a quantum computer exists. A4 does not save them.

### 7. Rotation and recovery

- **Recovery.** The wallet seed re-derives every viewing key, every stealth key, `pq_master`,
  `msk` and every account key. Given the announcements, nothing else is needed.
- **Rotating an account key.** The account installs a new key with a transaction authorised
  by its current key (A2 for post-quantum keys). A rotated key SHOULD come from
  `pq_master` with a counter; **[open]** the derivation is not fixed yet.
- **Rotating `pq_master`** changes nothing on chain. Accounts claimed before keep their keys.
- **Rotating the registry entry** (new `spend_pk`, new suites) follows the profile. The account
  that writes the entry needs a key that survives the break it plans for.
- **Losing the wallet seed** loses all of the above, as today. Social recovery and policy keys
  (26508) apply per account after the claim. **[open: Q-K]** whether this ERC specifies any
  recovery policy, or leaves it to the account design.

## Rationale

- **Why a bootstrap key at all.** Under a hash-based protocol verifier, only a classical key
  or a zero-knowledge claim lets a sender address an account that only the receiver can take
  over, without linking accounts. Row M takes the classical key, which exists today. Row Z
  takes the zero-knowledge claim, which needs a verifier nobody has built.
- **Why the canonical migration transaction.** The ecosystem will migrate every EOA with it.
  A claim that adds nothing looks like one of those migrations, and needs no tooling of its
  own beyond the key derivation.
- **Why `pq_master` is separate.** After the claim, `stealth_pk` is public, and a quantum
  computer recovers `stealth_sk` from it. Whoever breaks the KEM, or holds the scanner keys,
  knows `ss`. A key derived from either would be theirs.
- **Why the Row Z claim takes `ss`, which the sender knows.** The address must hide `C`, so it
  depends on a value that only the sender and the receiver know. With hash-based keys the claim
  can show that the address came from the receiver's `C` only by recomputing it from `C` and
  `ss`. Elliptic-curve stealth addresses depend on `ss` as well, through
  `stealth_sk = spending_sk + H(ss)`, where addition folds it into the key. Knowing `ss` gives
  no power to spend: the claim also needs `msk`.
- **Why HKDF-SHA-256, and keccak256 for Row Z.** HKDF follows ERC-8441's wallet seed KDF.
  Row Z's hashes run inside the claim proof. keccak256 is the hash leanVM proves natively and
  the one the EVM computes, so a sender, a scanner and the proof all use one function. The
  agile-suites profile's own values (`ss`, the tweak) stay SHA3-256.
- **Why Spirit (lattice key-homomorphic one-time keys) is not a row.** It needs ML-DSA as a
  protocol verifier. Under a hash-based protocol it has only a contract verifier, which costs
  millions of gas, exceeds the public mempool's validation budget, and is unique to stealth
  accounts. It stays research (`PLAN.md` D19).

### The profile's Section 10.3 claims

| claim | Row M | Row Z |
|---|---|---|
| 1. signatures EUF-CMA | ECDSA (classical) once; then the PQ scheme (leanSPHINCS: hash-based, EUF-CMA from its hash assumptions) | claim proof: soundness of the proof system **[open: Q-X]**; then the PQ scheme |
| 2. addresses unlinkable to each other and to `spend_pk` | as `0x01`: from the unlinkability of `H(ss)·G` given the KEM; account keys come from a PRF of `ss` | `acct_commit` is a hash of the secret `ss`; claims reveal `acct_commit` only, not `C` or `ss` (zero knowledge **[open]**) |
| 3. a KEM break reveals at most which payments are the receiver's | **holds while secp256k1 holds.** After a quantum computer, a KEM break also gives every unclaimed account's `stealth_sk`: see Security Considerations | **holds**: `ss` and `C` do not give `msk` |

## Backwards Compatibility

- Senders that implement `0x01` pay `0x03` receivers correctly without change.
- Existing stealth EOAs migrate in place (Section 6).
- Row Z addresses are new, and only Row Z-aware senders can pay them.

## Test Cases

`vectors/spending/vectors.json`, generated by `tools/gen_vectors.py` from this text and
`tools/vecprim.py`, without the reference implementation:

- Row M: `wallet_seed`, `spending_sk`, `ss` → tweak, `stealth_sk`, stealth address,
  `pq_master`, `acct_seed`.
- Row Z: `wallet_seed`, `ss` → `msk`, `C`, `acct_commit`, address, `claim_digest`.
- Row Z, EIP-8141's sizes: 40-byte `sighash` and `pq_pk` → `claim_digest` (`claim40_*`).

Not covered by independent vectors: PQ key generation from `acct_seed` (no second
leanSPHINCS or SLH-DSA implementation in the tree; the prototype pins a golden value), the
frame signature hash, and the verifier ids (both placeholders).

| requirement | covered by |
|---|---|
| 3.1 address equals `0x01`'s | vectors (`stealth_address`); `row_m_address_is_spend_id_0x01s` |
| 3.3 `pq_master` independent of EC keys | vectors (`pq_master` from `wallet_seed` only); `pq_keys_are_per_account_and_independent_of_ec_keys` |
| 3.3 one account key per account | vectors (`acct_seed` per `ss`); same test |
| 3.3 claim is the canonical migration tx | `a_claim_is_the_canonical_migration_tx_with_nothing_added` |
| 3.3 check address before signing | `Bootstrap::new` rejects a mismatched key |
| A2 ECDSA refused after install | `erc8441_stealth_eoa_claim_refuse_ecdsa_sweep` |
| A4 exemption scope | `the_exemption_covers_only_a_never_seen_key_installing`, `strict_cutoff_stops_row_m_but_not_row_z` |
| 4.2 Row Z address | vectors (`address`) |
| 4.3 statement and binding | vectors (`claim_public_digest`); `row_z_claims_resist_outsiders_and_front_running` |
| 4.3 statement as a circuit | `lean/RowZ/Circuit.lean`: a Clean circuit with soundness and completeness proved in Lean; `lean/RowZ/Vectors.lean` and `Bridge.lean` check it against the vectors |
| 4.3 statement as a leanVM program | `leanvm/`: the claim program, run, proved and verified with leanVM's prover on the four rows, and refused on a wrong witness or public input; `leanvm/formal`: every valid execution of it implies the statement with `claim_digest` (`RowZVm.sound`, Lean, against leanVM's formal semantics); `RowZVm/Vectors.lean` checks the rows with leanVM's own Keccak-256; `RowZVm/Bytecode.lean` proves that the bytecode leanVM's verifier commits to is the program proved |
| 4.3 statement on leanPCS | `leanpcs/`: the two hashes as a circuit, proved in zero knowledge with leanPCS's prover and checked by its PIOP contract on revm on the four rows; refused for another `acct_commit`, another `claim_digest`, another PIOP key, a flipped bit, another proof's openings, a wrong `msk` or `ss`. `leanpcs/deployable/`: the same in the intended form (key `ROWZ_PIOP ‖ acct_commit`, the signing hash as message, the account's 94 `HASCLAIM` bytes), on leanPCS with a patch; refused for another transaction's signing hash and with the message left unresolved; and behind the simulated chain's claim verifier, where a paid account is claimed and spent from, and front-running, a replayed or another account's proof, and a flipped bit in the frame or an opening are refused. `leanpcs/formal/`: the circuit's rows proved in Lean to put `acct_commit` into the statement's public words, over the field, and checked against the Rust's rows |
| 5, 6, 7 | wallet guidance; no test yet |

## Reference Implementation

`crates/spending` in this repository. It contains:

- `wallet` (roots);
- `row_m` and `row_z`;
- `native`: frame transactions as structure, with a placeholder signature hash;
- `pq`: the PQ scheme interface and the SLH-DSA stand-in;
- `sim`: a simulated chain with A1–A5, three ECDSA policies, and any claim proof behind
  `ZK_CLAIM_VERIFIER` (the clear stand-in by default; `leanpcs/deployable/` runs it with the
  leanPCS proof).

`crates/core`, `ec`, `kem` and `per-payment` are unchanged copies from the ERC-8441 tree. They
are used for the end-to-end migration test. Not reviewed. Not constant-time.

## Security Considerations

### Row M depends on the KEM until the claim

Before the claim, an attacker with a quantum computer recovers `spending_sk` from the
registry. `stealth_sk = spending_sk + H(ss)` then needs only `ss`. So an unclaimed Row M
account is safe exactly as long as `ss` stays secret. That means:

- the KEM holds: ERC-8441's hybrid needs ML-KEM-1024 broken; ERC-5564 scheme 1 has no
  post-quantum KEM, so it is already lost (Section 6);
- **and no one who knows `ss` has a quantum computer.** A delegated scanner knows `ss` for
  every payment it scans. Once a quantum computer exists, a scanner, or anyone who compromises
  one, can spend every unclaimed Row M account it has seen. Hence wallet rule 6.

The **exposure window** of an account is from payment to claim. Hence rule 2.

### The claim reveals `stealth_pk`

From the moment the claim is visible, `stealth_pk` is public. If a quantum computer is fast
enough (the 26490 author cites a claimed ~21 seconds), an attacker can replace the claim with
one that installs its own key. Hence rule 3: private routes. The account key is not exposed by
this, because it does not come from `stealth_sk`.

### The cutoff (A4) is the critical protocol dependency

If the protocol stops accepting ECDSA without exempting never-seen keys, Row M accounts that
are unclaimed at the cutoff are frozen, and new Row M payments stop. The exemption weakens
the cutoff for ordinary EOAs whose keys have signed something off chain without sending a
transaction. Whether that trade is acceptable is a protocol decision, not this ERC's. Row Z
does not need A4.

### Indistinguishability

The ERC-5564 announcement already marks `stealthAddress`. What the spending scheme adds:

- A Row M claim looks like any EOA's migration, while ordinary EOAs are migrating.
- After that period, "a young account that migrates in its first transaction" stands out.
- A claim and a sweep close together, batched claims, and claims funded from one place all
  link accounts (rules 4–5).
- A Row Z claim is marked by `ZK_CLAIM_VERIFIER`, unless claims share the format of other
  aggregated proofs **[open]**.

### Key separation

A wallet that derives account keys from `stealth_sk` or `spending_sk` loses every claimed
account to a quantum computer. The derivation in Section 3.3 prevents that only if `pq_master`
stays private. It is a spending secret and gets the same care as `spending_sk`.

### Row Z

Row Z's security rests on the proof system's soundness and zero knowledge, and on the binding
of `sighash` and `pq_pk`: as public inputs, or through the signing hash in leanPCS's form.
Without the binding, a front-runner could replay a proof to install its own key. The statement
has a Clean circuit proved sound and complete, a leanVM program proved sound against leanVM's
semantics, and a zero-knowledge proof on leanPCS in the intended frame form (`docs/row-z.md`
lists what each does not cover). Until leanPCS or EIP-8288 ships and the claim
is reviewed, Row Z is a design, not a scheme.

### Placeholders

The prototype's signature hash and verifier ids are placeholders, and its PQ scheme is a
stand-in. Nothing in it should be used with real funds.

## Copyright

Copyright and related rights waived via [CC0](../LICENSE-CC0).

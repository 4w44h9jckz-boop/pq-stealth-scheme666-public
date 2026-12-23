# Cost

**Draft.** Taken from `PLAN.md` v7 §11, plus the prototype's proof sizes. Phase 5 will measure
the open cells on one chain. Until then, each cell says *measured* (by the named repository),
*author's* (quoted from a post), *estimate*, or *unmeasured*. Forks differ between sources, so
the columns are not directly comparable.

## Proof bytes in this prototype (measured here, stand-in scheme)

`crates/spending/tests/end_to_end.rs::stand_in_proof_sizes`, with SLH-DSA-SHA2-128s
standing in for leanSPHINCS:

| transaction | PROOF frames | proof bytes |
|---|---|---|
| Row M claim | ECDSA 65 B + PQ public key 32 B + PQ signature 7,856 B | **7,953** |
| sweep or later spend | PQ public key 32 B + PQ signature 7,856 B | **7,888** |

EIP-8141 fixes leanSPHINCS at a 40-byte key and a 6,772-byte signature. Replace these rows
when an implementation exists. Gas is not modelled by the simulated chain.

## With EIP-8288 (aggregation)

EIP-8288 ("In-mempool signature and proof aggregation", Draft, created 2026-06-03, no fork
named; read 2026-12-22) changes the post-quantum part of every row below. A transaction no
longer carries its leanSPHINCS signature on chain. It carries a 96-byte dependency triple
`(scheme, data_hash, verification_key_hash)` in a new frame mode, `DEP_VERIFY` (5). Mempool
nodes and the builder aggregate the signatures, and one recursive STARK per block proves all
of them. The transaction pays fixed charges in place of verification and signature bytes:

- 3,000 gas per leanSPHINCS dependency, or 30,000 per leanSTARK dependency, as frame
  execution;
- 30,000 per dependency as intrinsic gas (`dependency_proof_gas`).

The "in the clear" column is EIP-8141 without aggregation (Draft, master read 2026-12-22): its
native `LEANSPHINCS_VERIFIER` costs 23,500 gas for a 6,772-byte signature, and the calldata
floor is 48 gas per byte for a protocol verifier's proof and 64 for every other frame byte. A
signature's bytes at the floor (325,056) outweigh its verification, so the floor binds.

The table comes from `tools/cost_estimates.py`, which states every input. `--check` holds this
file to it. Every cell is an *estimate* of the authorisation component only. It leaves out
the base cost, the key install, transfers and pool state.

| authorisation component | EIP-8141, in the clear (estimate) | with EIP-8288 aggregation (estimate) |
|---|---|---|
| one leanSPHINCS signature | 325,056–348,556 | 6,000–39,144 |
| Row M claim (ECDSA once + leanSPHINCS proof of possession) | 328,056–354,676 | 9,000–45,264 |
| Row M sweep or later spend (one leanSPHINCS signature) | 325,056–348,556 | 6,000–39,144 |
| Row Z claim (claim STARK + leanSPHINCS proof of possession) | ≥ 8,713,664–33,902,988 (calldata only for the STARK; its verification is 'many millions') | 36,000–105,288 |
| Row Z claim, the measured leanVM proof (`leanvm/`, not zero knowledge) + leanSPHINCS proof of possession | ≥ 7,457,216–12,559,244 (calldata only; no EVM verifier exists) | 36,000–105,288 |
| Row Z claim via leanPCS, measured (`leanpcs/deployable/`, zero knowledge) + leanSPHINCS proof of possession | — (leanPCS exists only with EIP-8288) | 35,448–68,592 |
| a pool's post-quantum proof (one STARK), proof part only | ≥ 8,388,608–33,554,432 (calldata only; verification 'many millions') | 30,000–66,144 |
| a pool's post-quantum proof via leanPCS (leanPCS's Merkle membership, measured there), proof part only | — (leanPCS exists only with EIP-8288) | 29,704 |

**Two readings of the draft.** `dependency_proof_gas` multiplies `LEANSTARK_VERIFICATION_GAS`
(30,000) by the number of triples, whatever their scheme. Read literally, a leanSPHINCS
signature costs 3,000 + 30,000 plus calldata. Read as a per-scheme charge, it costs
3,000 + 3,000. The ranges span both readings. For a leanSTARK dependency, the literal text may
charge 30,000 twice, so its range spans one charge and two. Phase 8 asks the authors.

**What changes**

- **The post-quantum spend stops being expensive.** One leanSPHINCS signature drops from
  ~325k–349k (in the clear; EIP-8141 itself quotes ~290k for a simple transfer's floor, which
  6,772 bytes at 48 gas each already exceed) to ~6k–39k. The saving is the signature's bytes:
  EIP-8141 verifies leanSPHINCS natively (23,500 gas), which already fits the public mempool's
  100,000-gas validation budget. Row M's claim and sweep become ordinary-priced transactions.
- **Row Z becomes affordable, through leanPCS (measured) or leanSTARK dependencies.**
  - *leanPCS* (`leanpcs/deployable/`, `row-z.md`): the claim is one proof frame of 382
    bytes, its key `ROWZ_PIOP ‖ acct_commit` and its message the transaction's signing hash.
    A PIOP contract checks it in 10,777 gas of execution, and its PCS openings are aggregated
    under EIP-8288. The frame pays the calldata floor, 29,448 gas with the zk-with-basic-WHIR
    draft's `PCS_GAS` of 5,000. With the proof of possession, the claim costs ~35k–69k. The
    proof is zero knowledge. This form runs on leanPCS with a small patch, since leanPCS's
    code takes only its membership example's layout; in that layout (`leanpcs/`, unpatched)
    the frame is 386 bytes and 29,704 gas. The draft on leanPCS's main branch charges
    `PCS_STATEMENT_GAS = 60,000` instead, which adds 55,000.
  - *leanSTARK dependencies* are reserved in EIP-8288's draft: a frame that uses one is
    invalid. If enabled, a claim moves from millions of gas standing alone to ~36k–105k. The
    claim proof travels only in the mempool. leanVM proves this repository's claim program
    (`leanvm/`) in 111,440 bytes at rate 1/16 and 190,792 at rate 1/2, in line with the EIP's
    "over 128 kB". That proof is not zero knowledge. `MAX_STARKS_PER_TX = 1` admits one claim
    per transaction, which wallet rule 5 asks for anyway.
- **The pools' unknown post-quantum proof cost gets a number too.** Under the same reading, a
  pool's STARK costs ~30k–66k for the proof part, and its state updates are unchanged.
  leanPCS measures its own zero-knowledge Merkle membership (depth 32, the core of a pool
  withdrawal) at 29,704 gas, 256 more than a Row Z claim because its frame is 4 bytes longer.
  Under leanPCS the two differ in prover work (34 Keccak permutations against 2) and in what
  a pool needs besides the proof, hardly in gas.
  **That removes most of SAP's gas advantage over post-quantum pools** (`why-sap.md` §1.3, item
  6). What is left of SAP's case is what is not gas: no shared pool, operator, setup, fee or
  admin role, and per-account risk. SAP still needs fewer post-quantum pieces, but under
  EIP-8288 the extra piece is cheap.
- **The cost moves off the transaction.** Signatures and STARKs still cross the mempool in
  aggregation wrappers. The builder carries a fixed ~256 kB per 1-second aggregation interval,
  and the block carries one aggregate proof of up to 1 MiB. The network bears these costs,
  not the sender.

**What it means for privacy**

- **Row M sweeps and later spends** carry `verification_key_hash = pq_pk`, as any leanSPHINCS
  account does. They blend in.
- **Row Z claims** would carry the claim circuit's verification-key hash in their triple. That
  marks them as Row Z claims unless other applications share the circuit. Under leanPCS the
  triple carries the shared `PCS_VK_HASH`, but the proof frame names Row Z's PIOP contract,
  which marks the claim too. EIP-8288 does not make claims look like ordinary signatures; it
  makes them cheap. `PLAN.md` §7 / D18's hope of
  "claims hidden among aggregated proofs" needs a shared circuit as well.
- **Private routes** (wallet rule 3): a claim sent straight to a builder skips mempool
  aggregation, so the builder must aggregate it itself. The EIP says builders do exactly the
  same task as mempool nodes. Whether builders accept private transactions that carry
  dependencies is not covered.

**What it does not change:** the claim is still one transaction per account, Row M still
depends on the KEM until the claim, and none of this exists before EIP-8288 ships (after
Hegota, per the plan's sources). Until then the in-the-clear column applies.

## Same flow across designs (without EIP-8288)

Compare the **same flow** across designs. Every cell says *measured*, *author's*, *estimate*
or *unmeasured*, and forks differ between sources, so columns are not directly comparable.

| flow | SAP classical | SAP PQ (ERC-8441 + Row M) | Railgun today | Privacy Pools v2 today |
|---|---|---|---|---|
| recipient setup | 66 B entry, 115,310 (measured, Prague, scheme3 baseline) | ERC-8441 entry 1,240,211 (measured, Prague); agile-suites entry 9,996,612 for 2,825 B, or 129,593 for a 31-byte commitment (measured, bogota) | none on chain (address off chain) | Keystore registration for discoverable notes: unmeasured here |
| stranger pays | 28,313 announcement (measured, Prague) + the transfer | 88,440 announcement (measured, Prague) + the transfer | shield to another user: unmeasured; **0.25% of the amount** | payer must already be in the pool: deposit + transfer, unmeasured here |
| recipient's first spend | ECDSA transfer | claim (EIP-8141's Example 1d migration transaction): **unmeasured**, floor ≥ one leanSPHINCS transaction, ~290k (EIP-8141's and 26490's figure; ~325k–349k by the estimate above) | unshield: proof transaction (a private transfer is 1,069,469 Osaka / 1,368,409 bogota, measured by kem-agi) + **0.25%** | withdrawal: proof transaction, unmeasured here; relayer fee optional |
| later spends | ECDSA | ≥ ~290k per leanSPHINCS transaction (EIP-8141's figure; ~325k–349k by the estimate above) | private transfer as above; no protocol fee | in-pool transfer, unmeasured |
| post-quantum delta | — | the claim and leanSPHINCS spends above | KEM: +30,271 gas per output (measured). **PQ proof: unknown.** Calldata only, if a proof of GordieHowe's stand-in size (55.5–123.9 KiB, author's, Zcash-style circuit, not Railgun's) were posted at today's EIP-7623 floor of 40 gas per byte: ~2.3–5.1M (estimate), before verification compute and before any aggregation | same unknown PQ proof cost; no KEM cost for deposits, a KEM cost for discoverable notes |

Points that matter more than the gas:
- **Percentage fees dominate pool costs for large amounts.** 0.25% in and 0.25% out of
  Railgun is 0.5% round trip; SAP has none.
- **Pools have no post-quantum proof cost to quote yet.** Every pool's PQ figure above is a
  placeholder for a proof system that is not deployed.
- **SAP's PQ cost is per account and paid once** if the recipient sweeps; its open number is
  the claim transaction, which phase 5 measures.


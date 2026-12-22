# Cost

**Draft.** Taken from `PLAN.md` v7 §11, plus the prototype's proof sizes. Phase 5 measures the
open cells on one chain, and a `bench.py --check` will re-derive every figure. Until then,
each cell says *measured* (by the named repository), *author's* (quoted from a post),
*estimate*, or *unmeasured*. Forks differ between sources, so the columns are not directly
comparable.

## Proof bytes in this prototype (measured here, stand-in scheme)

`crates/spending/tests/end_to_end.rs::stand_in_proof_sizes`, with SLH-DSA-SHA2-128s
standing in for leanSPHINCS:

| transaction | PROOF frames | proof bytes |
|---|---|---|
| Row M claim | ECDSA 65 B + PQ public key 32 B + PQ signature 7,856 B | **7,953** |
| sweep or later spend | PQ public key 32 B + PQ signature 7,856 B | **7,888** |

leanSPHINCS is quoted at about 6.7 kB per signature (26490, author's). Replace these rows when
an implementation exists. Gas is not modelled by the simulated chain.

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


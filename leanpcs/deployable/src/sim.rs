//! The simulated chain of `crates/spending` with this proof behind its `ZkClaim` verifier, in place of its clear
//! stand-in: a Row Z payment, its claim with a zero-knowledge proof, and a spend with the key the claim installs.
//!
//! The chain's claim proof is the frame and the three openings the block's PCS proof would cover. Checking it does what
//! a block holding the claim does:
//!
//! 1. EIP-8141's `resolve_claim` puts the transaction's signing hash in the frame's 40 zero message bytes;
//! 2. `LEANPCS_VERIFIER` runs the PIOP contract on revm;
//! 3. the account's `HASCLAIM` bytes, its `ROWZ_PIOP ‖ acct_commit` and the signing hash, must be the resolved claim;
//! 4. the openings must prove the frame's statement, as EIP-8288's block proof would. The PCS claims they open, which
//!    the claimer hands the block builder with them, are recomputed here by leanPCS's Rust verifier.
//!
//! The simulated chain's signing hash is a 32-byte placeholder (`native::TxBody::sighash`). It enters as EIP-8141's
//! 40 bytes, zero-extended. The new key is in the signed transaction, so the signing hash binds it.

use std::time::Instant;

use evm_link::frame::{STATEMENT_BYTES, proof_start, statement as frame_statement};
use pcs_claim::lean_pcs::block_proves;
use pqsa_spending::Error;
use pqsa_spending::native::{Call, Installer, Proof as TxProof, Tx, VerifierId};
use pqsa_spending::pq::{PqScheme, SlhDsaStandIn};
use pqsa_spending::row_m::{self, AccountKey};
use pqsa_spending::row_z::{self, ClaimProof, ClaimPublic};
use pqsa_spending::sim::{Chain, EcdsaPolicy, KeyState, Refusal};
use pqsa_spending::wallet::{PqMaster, ZkMaster};
use quotient::statement::RESOLVED_CLAIM_BYTES;
use quotient::v5z::prover;
use quotient::v5z::verifier::{Openings, open, verify};

use crate::common::{AMPLE, LOG_ROWS, ROWZ_PIOP, check};
use crate::{Setup, account_claim, address_of, inputs, resolve, statement};

type P = SlhDsaStandIn;
const CHAIN_ID: u64 = 7_011_893;
const FEE: u128 = 1_000;
const ETHER: u128 = 1_000_000_000_000_000_000;
/// The frame's length: the contract's input and the 40-byte statement.
const FRAME_BYTES: usize = evm::v5z::INPUT_LEN + STATEMENT_BYTES;

/// Row Z's claim proof on leanPCS, for the simulated chain: the frame, then the three openings, each after its length
/// (4 bytes, big-endian).
pub struct LeanPcsClaims<'a>(pub &'a Setup);

/// EIP-8141's 40-byte signing hash for the simulated chain's 32-byte one: zero-extended.
fn signing_hash(sighash: &[u8]) -> Option<[u8; 40]> {
    let h: &[u8; 32] = sighash.try_into().ok()?;
    let mut out = [0; 40];
    out[..32].copy_from_slice(h);
    Some(out)
}

fn encode(frame: &[u8], openings: &Openings) -> Vec<u8> {
    let mut data = frame.to_vec();
    for opening in &openings.0 {
        data.extend((opening.len() as u32).to_be_bytes());
        data.extend(opening);
    }
    data
}

fn decode(data: &[u8]) -> Option<(&[u8], Openings)> {
    let (frame, mut rest) = data.split_at_checked(FRAME_BYTES)?;
    let mut take = || {
        let (len, tail) = rest.split_first_chunk::<4>()?;
        let (opening, tail) = tail.split_at_checked(u32::from_be_bytes(*len) as usize)?;
        rest = tail;
        Some(opening.to_vec())
    };
    let openings = Openings([take()?, take()?, take()?]);
    rest.is_empty().then_some((frame, openings))
}

impl ClaimProof for LeanPcsClaims<'_> {
    fn prove(&self, public: &ClaimPublic, msk: &ZkMaster, ss: &[u8; 32]) -> Vec<u8> {
        let s = self.0;
        let sighash = signing_hash(&public.sighash).expect("the simulated chain's signing hash is 32 bytes");
        let cells = s.rz.circuit.cells(&inputs(msk.expose(), ss));
        let st = statement(public.acct_commit, sighash, ROWZ_PIOP);
        let proved = prover::prove(&s.half, &s.index, &s.commitment, &st, &cells);
        let pcs = evm::v5z::statement(&s.commitment, &proved.commitments, &proved.claims);
        let openings = open(proved.tables, &proved.claims, &s.index);
        let frame = evm::v5z::frame(&st, &proved.proof, &pcs).expect("a transcript");
        encode(&frame, &openings)
    }

    fn verify(&self, public: &ClaimPublic, data: &[u8]) -> bool {
        let s = self.0;
        let (Some(sighash), Some((frame, openings))) = (signing_hash(&public.sighash), decode(data)) else {
            return false;
        };
        // 1 and 2: the frame, its message resolved, through LEANPCS_VERIFIER.
        let resolved = resolve(frame, &sighash);
        if !s.chain.leanpcs_verifier(&resolved, AMPLE).accepted {
            return false;
        }
        // 3: the account's HASCLAIM.
        if resolved.get(..RESOLVED_CLAIM_BYTES) != Some(&account_claim(&public.acct_commit, &sighash)[..]) {
            return false;
        }
        // 4: the block's PCS proof of the frame's statement.
        let (Some(end), Some(pcs)) = (proof_start(&resolved), frame_statement(&resolved)) else {
            return false;
        };
        let input = [&resolved[..end], &resolved[end + STATEMENT_BYTES..]].concat();
        if input.len() != evm::v5z::INPUT_LEN {
            return false;
        }
        let (st, proof) = evm::v5z::parse(&input);
        let Ok((commitments, claims)) = verify(&s.commitment, &st, &proof, LOG_ROWS) else {
            return false;
        };
        let pairs: Vec<_> = evm::v5z::pcs_claims(&s.commitment, &commitments, &claims)
            .into_iter()
            .zip(openings.0)
            .collect();
        block_proves(&pcs, &pairs)
    }
}

/// Whether the chain refuses `tx` as a bad claim.
fn bad_claim<Z: ClaimProof>(chain: &mut Chain<P, Z>, tx: &Tx) -> bool {
    chain.apply(tx) == Err(Error::Refused(Refusal::BadClaim))
}

/// Pay a Row Z address, refuse the claims that must fail, claim with a proof, spend with the installed key.
pub fn run(s: &Setup, failures: &mut usize) {
    println!("the simulated chain (crates/spending), this proof behind its ZkClaim verifier");
    let claims = LeanPcsClaims(s);
    let mut chain = Chain::<P, _>::with_claim_proof(CHAIN_ID, EcdsaPolicy::CutoffStrict, LeanPcsClaims(s));

    // The receiver publishes C; the sender pays the address of C and ss.
    let msk = ZkMaster::from_wallet_seed(b"recipient");
    let pq_master = PqMaster::from_wallet_seed(b"recipient");
    let c = row_z::commitment(&msk);
    let ss = [0x77; 32];
    let addr = row_z::address(&c, &ss);
    check(
        addr == address_of(&row_z::acct_commit(&c, &ss)),
        "the chain's Row Z address is the one with ROWZ_PIOP as ZK_CLAIM_VERIFIER",
        failures,
    );
    chain.credit(addr, ETHER);
    let key = AccountKey::<P>::derive(&pq_master, addr, &ss);
    let t = Instant::now();
    let honest = row_z::claim_with(
        &claims,
        &msk,
        &ss,
        CHAIN_ID,
        Installer::SetKey,
        FEE,
        key.pk.clone(),
        |h| key.sign(h),
    );
    let t_claim = t.elapsed().as_secs_f64();
    let data = &honest.proofs[0].data;
    println!(
        "  claim built in {t_claim:.2} s (the proof and the new key's signature); claim proof {} bytes: frame \
         {FRAME_BYTES}, openings {} with their lengths (for the block builder, not the chain)",
        data.len(),
        data.len() - FRAME_BYTES
    );

    // Refusals. A refused transaction leaves the chain as it was.
    let attacker = <P as PqScheme>::keygen(&[3; 48]);
    let mut stolen = honest.clone();
    if let Call::InstallKey(k) = &mut stolen.body.call {
        k.pk = P::public_key(&attacker);
    }
    let h = stolen.body.sighash();
    stolen.proofs[1] = TxProof {
        verifier: VerifierId::LeanSphincs,
        public: P::public_key(&attacker),
        data: P::sign(&attacker, &h),
    };
    check(
        bad_claim(&mut chain, &stolen),
        "front-running: the proof in a claim that installs another key is refused",
        failures,
    );
    let mut other_fee = honest.clone();
    other_fee.body.fee += 1;
    let h = other_fee.body.sighash();
    other_fee.proofs[1].data = key.sign(&h);
    check(
        bad_claim(&mut chain, &other_fee),
        "the proof in another transaction of the account (another fee) is refused",
        failures,
    );
    // Another payment to the same receiver: its claim, carrying the first account's proof.
    let ss2 = [0x78; 32];
    let addr2 = row_z::address(&c, &ss2);
    chain.credit(addr2, ETHER);
    let key2 = AccountKey::<P>::derive(&pq_master, addr2, &ss2);
    let mut other_account = row_z::claim(&msk, &ss2, CHAIN_ID, Installer::SetKey, FEE, key2.pk.clone(), |h| {
        key2.sign(h)
    });
    other_account.proofs[0].data = data.clone();
    check(
        bad_claim(&mut chain, &other_account),
        "another account's claim carrying this proof is refused",
        failures,
    );
    let mut flipped = honest.clone();
    flipped.proofs[0].data[FRAME_BYTES - 100] ^= 1;
    check(
        bad_claim(&mut chain, &flipped),
        "the claim with one bit of its frame flipped is refused",
        failures,
    );
    let mut bad_opening = honest.clone();
    let first = u32::from_be_bytes(data[FRAME_BYTES..][..4].try_into().unwrap()) as usize;
    let middle = FRAME_BYTES + 4 + first / 2;
    bad_opening.proofs[0].data[middle] ^= 1;
    check(
        bad_claim(&mut chain, &bad_opening),
        "the claim with one bit of an opening flipped is refused (the block's PCS proof fails)",
        failures,
    );
    check(
        chain.account(&addr).nonce == 0 && chain.account(&addr).key == KeyState::Implicit,
        "after the refusals the account is untouched",
        failures,
    );

    // The claim, then a spend with the installed key.
    check(chain.apply(&honest).is_ok(), "the claim is accepted", failures);
    check(
        chain.account(&addr).key
            == KeyState::Installed {
                verifier: VerifierId::LeanSphincs,
                pk: key.pk.clone(),
            },
        "and installs the receiver's key",
        failures,
    );
    check(
        chain.apply(&honest) == Err(Error::Refused(Refusal::Nonce)),
        "the claim cannot be replayed",
        failures,
    );
    let spend = row_m::spend(&key, CHAIN_ID, 1, FEE, [0x22; 20], 5, vec![]);
    check(
        chain.apply(&spend).is_ok(),
        "a spend signed by the installed key is accepted",
        failures,
    );
    check(
        chain.account(&addr).balance == ETHER - 2 * FEE - 5 && chain.account(&[0x22; 20]).balance == 5,
        "the balances moved",
        failures,
    );
}

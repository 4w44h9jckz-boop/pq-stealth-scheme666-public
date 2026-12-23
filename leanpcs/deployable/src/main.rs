//! The Row Z claim in its deployable leanPCS form, on the rows of `vectors/spending/vectors.json`.
//!
//! The proof signs its transaction, as the leanPCS draft's "How a proof signs its transaction" describes. The frame is
//!
//! ```text
//! key   = ROWZ_PIOP (20) ‖ acct_commit (32)                  k = 52: acct_commit is the piop_key
//! claim = 52 ‖ 40 ‖ key ‖ bytes(40)                          m = 40: zero bytes select the signing hash
//! data  = claim ‖ statement (40) ‖ transcript (248)          382 bytes
//! ```
//!
//! and EIP-8141's `resolve_claim` hands the PIOP `52 ‖ 40 ‖ key ‖ signing hash`. The account checks
//! `HASCLAIM(LEANPCS_VERIFIER, p, 94)` on those bytes, with its stored `ROWZ_PIOP ‖ acct_commit` and the signing hash
//! from `TXPARAM`.
//!
//! The circuit is the prototype's two hashes (`leanpcs/src/main.rs`) without the claim digest: `msk` and `ss` are its
//! 512 free bits, `acct_commit` its one public value, packed into the statement's first four words (the other four
//! are zero). The signing hash is not in the circuit: the transcript absorbs the whole resolved claim before any
//! challenge, so a proof made for one signing hash fails for any other. The signing hash binds the claim's `pq_pk`,
//! because the frame that installs it is part of the signed transaction.
//!
//! leanPCS's code takes only its membership layout, so this runs on leanPCS patched (`leanpcs-52-byte-key.patch`:
//! the statement, the verifier's key check, the contract's entry and statement words). leanPCS's machine takes the
//! message as the frame gives it, so [`resolve`] puts the signing hash in place before `LEANPCS_VERIFIER` runs.
//!
//! Last, the simulated chain of `crates/spending` runs with this proof behind its `ZkClaim` verifier ([`sim`]): a Row Z
//! payment, its claim and a spend, and the claims that must be refused.
//!
//! The rows of the two hashes are the rows `leanpcs/formal` proves compute `C` and `acct_commit`: the run checks that
//! they hash to `leanpcs/formal/rows.txt`, and `lake exe rowz-rows` checks the Lean's against the same file
//! (`--write-rows` rewrites it).
//!
//! `./vendor.sh && cargo run --release` (from `leanpcs/deployable/`). Exits non-zero on any failed check.

use std::panic::{AssertUnwindSafe, catch_unwind};
use std::process::ExitCode;
use std::time::Instant;

use evm_link::frame::{COLD_ACCOUNT_ACCESS, proof_frame_gas};
use evm_link::machine::Chain;
use pcs_claim::lean_pcs::block_proves;
use quotient::circuit::{Builder, Circuit, PUBLIC_ROWS, PUBLIC_WORDS, Src, WORD_BITS, public_words};
use quotient::opening::Commitment;
use quotient::statement::{KEY_BYTES, MSG_AT, MSG_BYTES, RESOLVED_CLAIM_BYTES, Statement, key_of};
use quotient::transcript::Proof;
use quotient::v5z::circuit::{HalfCircuit, pole_condition_holds};
use quotient::v5z::index::Index;
use quotient::v5z::verifier::{Openings, open, verify, verify_openings};
use quotient::v5z::{prover, supported, table_vars};
use revm::primitives::{Address, keccak256};

#[path = "../../src/common.rs"]
mod common;
mod sim;
use common::{AMPLE, LOG_ROWS, OTHER_PIOP, ROWZ_PIOP, Row, bits, check, constant, hashes, range, read, rows};

#[global_allocator]
static ALLOCATOR: prover_alloc::ProverAlloc = prover_alloc::ProverAlloc;

/// The Row Z circuit and the wires of its two digests.
struct RowZ {
    circuit: Circuit,
    c: Vec<Src>,
    acct: Vec<Src>,
    /// Rows the two hashes and the inputs take, before the public words are packed.
    hash_rows: usize,
}

/// The inputs are `msk` and `ss`, 256 bits each, in that order ([`inputs`]). The public words are `acct_commit`'s
/// four, then four zero words, as [`Statement::words`] has them.
fn build(log_rows: usize) -> RowZ {
    let mut b = Builder::new();
    let msk: Vec<Src> = (0..256).map(|_| b.input()).collect();
    let ss: Vec<Src> = (0..256).map(|_| b.input()).collect();
    let (c, acct) = hashes(&mut b, msk, ss);
    let hash_rows = b.len();
    let public: [Vec<Src>; PUBLIC_WORDS] = public_words(&acct, &constant(&[0; 32]));
    assert!(public.iter().all(|w| w.len() == WORD_BITS));
    let circuit = b.finish(log_rows, &public);
    RowZ {
        circuit,
        c,
        acct,
        hash_rows,
    }
}

/// `leanpcs/formal/rows.txt`: the rows `leanpcs/formal`'s proof is about, which `lake exe rowz-rows` checks are its own.
const ROWS_TXT: &str = include_str!("../../formal/rows.txt");
const ROWS_PATH: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../formal/rows.txt");

/// A source as `leanpcs/formal/RowZPcs/Rows.lean` lays it out: a tag byte, then a row's number, little-endian.
fn src_bytes(src: Src, out: &mut Vec<u8>) {
    match src {
        Src::Zero => out.push(0),
        Src::One => out.push(1),
        Src::Three => out.push(2),
        Src::Row(r) => {
            out.push(3);
            out.extend_from_slice(&r.to_le_bytes());
        }
        Src::Free => out.push(4),
    }
}

/// The rows before `finish` from [`PUBLIC_ROWS`] on, the inputs and the wires of `C` and `acct_commit`, as
/// `RowZPcs.serialize` lays them out, then the finished circuit's used rows (the anchors, those rows, the packing
/// rows), as `RowZPcs.serializeUsed` does: their counts and Keccak-256, the lines of `rows.txt`.
fn rows_txt(rz: &RowZ) -> String {
    let mut bytes = Vec::new();
    for row in &rz.circuit.rows[PUBLIC_ROWS..rz.hash_rows] {
        for src in [row.x, row.y, row.c] {
            src_bytes(src, &mut bytes);
        }
    }
    for &r in &rz.circuit.inputs {
        bytes.extend_from_slice(&r.to_le_bytes());
    }
    for &src in rz.c.iter().chain(&rz.acct) {
        src_bytes(src, &mut bytes);
    }
    let mut used = Vec::new();
    for row in &rz.circuit.rows[..rz.circuit.used_rows] {
        for src in [row.x, row.y, row.c] {
            src_bytes(src, &mut used);
        }
    }
    format!(
        "rows {}\ninputs {}\nkeccak256 {}\nused {}\nkeccak256 {}\n",
        rz.hash_rows,
        rz.circuit.inputs.len(),
        hex::encode(keccak256(&bytes)),
        rz.circuit.used_rows,
        hex::encode(keccak256(&used))
    )
}

fn inputs(msk: &[u8; 32], ss: &[u8; 32]) -> Vec<bool> {
    [bits(msk), bits(ss)].concat()
}

/// The statement of a claim on `acct` signing the transaction whose signing hash is `sighash`, for the PIOP
/// contract at `piop`.
fn statement(acct: [u8; 32], sighash: [u8; 40], piop: [u8; 20]) -> Statement {
    Statement {
        piop: key_of(piop, acct),
        msg: sighash,
    }
}

/// EIP-8141's `resolve_claim` for a frame whose message is 40 zero bytes: the frame with the transaction's signing
/// hash in their place. `LEANPCS_VERIFIER` hands the PIOP this claim; leanPCS's machine takes the message as the frame
/// gives it, so the resolution is done here.
fn resolve(frame: &[u8], signing_hash: &[u8; 40]) -> Vec<u8> {
    let (k, m) = (frame[0] as usize, frame[1] as usize);
    let msg = 2 + k..2 + k + m;
    let mut resolved = frame.to_vec();
    if m == MSG_BYTES && frame[msg.clone()].iter().all(|&b| b == 0) {
        resolved[msg].copy_from_slice(signing_hash);
    }
    resolved
}

/// The bytes the account writes for `HASCLAIM(LEANPCS_VERIFIER, p, 94)`: `0x34 ‖ 0x28`, its stored
/// `piop_id = ROWZ_PIOP ‖ acct_commit`, and the signing hash (`TXPARAM`).
fn account_claim(acct: &[u8; 32], sighash: &[u8; 40]) -> Vec<u8> {
    [&[0x34, 0x28][..], &ROWZ_PIOP, acct, sighash].concat()
}

/// The circuit, its index and the index's commitment, made once.
struct Setup {
    rz: RowZ,
    half: HalfCircuit,
    index: Index,
    commitment: Commitment,
    chain: Chain,
}

/// Whether the verifier leaves claims whose openings hold: a proof of `st` that the block can prove.
fn accepted(s: &Setup, st: &Statement, proof: &Proof, openings: &Openings) -> bool {
    match verify(&s.commitment, st, proof, LOG_ROWS) {
        Ok((commitments, claims)) => verify_openings(LOG_ROWS, &s.commitment, &commitments, &claims, openings).is_ok(),
        Err(_) => false,
    }
}

/// Whether `LEANPCS_VERIFIER` accepts the frame of `st`'s key and `proof`, in a transaction whose signing hash is
/// `sighash`.
fn frame_accepted(s: &Setup, st: &Statement, proof: &Proof, pcs: &[u8; 40], sighash: &[u8; 40]) -> bool {
    let Ok(data) = evm::v5z::frame(st, proof, pcs) else {
        return false;
    };
    s.chain.leanpcs_verifier(&resolve(&data, sighash), AMPLE).accepted
}

struct Measured {
    cells: f64,
    reduction: f64,
    openings: f64,
    verify: f64,
    verify_openings: f64,
    frame: usize,
    zeros: usize,
    execution: u64,
    standard: u64,
    floor: u64,
    total: u64,
    opening_bytes: [usize; 3],
}

fn prove_row(s: &Setup, row: &Row, failures: &mut usize) -> (Measured, Statement, Proof, Openings, [u8; 40]) {
    let inp = inputs(&row.msk, &row.ss);
    let t = Instant::now();
    let cells = s.rz.circuit.cells(&inp);
    let t_cells = t.elapsed().as_secs_f64();
    let out = s.rz.circuit.outputs(&inp);
    check(
        read(&out, &s.rz.c) == row.c,
        "the circuit's C is the vector's",
        failures,
    );
    check(
        read(&out, &s.rz.acct) == row.acct,
        "the circuit's acct_commit is the vector's",
        failures,
    );

    let st = statement(row.acct, row.sighash, ROWZ_PIOP);
    let t = Instant::now();
    let prover::Proved {
        proof,
        commitments,
        claims,
        tables,
    } = prover::prove(&s.half, &s.index, &s.commitment, &st, &cells);
    let t_reduction = t.elapsed().as_secs_f64();
    let t = Instant::now();
    let openings = open(tables, &claims, &s.index);
    let t_openings = t.elapsed().as_secs_f64();

    let t = Instant::now();
    let verified = verify(&s.commitment, &st, &proof, LOG_ROWS);
    let t_verify = t.elapsed().as_secs_f64();
    check(verified.is_ok(), "the Rust verifier accepts the proof", failures);
    let t = Instant::now();
    let opened = verify_openings(LOG_ROWS, &s.commitment, &commitments, &claims, &openings);
    let t_verify_openings = t.elapsed().as_secs_f64();
    check(opened.is_ok(), "the three openings verify", failures);

    let pcs = evm::v5z::statement(&s.commitment, &commitments, &claims);
    let pairs: Vec<_> = evm::v5z::pcs_claims(&s.commitment, &commitments, &claims)
        .into_iter()
        .zip(openings.0.iter().cloned())
        .collect();
    check(
        block_proves(&pcs, &pairs),
        "the block proves the frame's statement",
        failures,
    );

    let data = evm::v5z::frame(&st, &proof, &pcs).expect("a transcript");
    check(
        data[..2] == [KEY_BYTES as u8, MSG_BYTES as u8] && data[MSG_AT..MSG_AT + MSG_BYTES] == [0; MSG_BYTES],
        "the frame's claim is 52 ‖ 40 ‖ key ‖ 40 zero bytes",
        failures,
    );
    let resolved = resolve(&data, &row.sighash);
    check(
        resolved[..RESOLVED_CLAIM_BYTES] == account_claim(&row.acct, &row.sighash)[..],
        "the resolved claim is the account's HASCLAIM bytes (94)",
        failures,
    );
    let execution = s.chain.proof_frame_execution(&resolved).expect("a frame");
    check(
        s.chain.leanpcs_verifier(&resolved, execution).accepted,
        "LEANPCS_VERIFIER accepts the frame, its message resolved",
        failures,
    );
    check(
        !s.chain.leanpcs_verifier(&resolved, execution - 1).accepted,
        "and refuses it with one gas less",
        failures,
    );
    check(
        !s.chain.leanpcs_verifier(&data, AMPLE).accepted,
        "and refuses it with its message left as 40 zero bytes",
        failures,
    );
    // The gas of the frame as the transaction carries it, its message zero.
    let gas = proof_frame_gas(&data, execution);
    let measured = Measured {
        cells: t_cells,
        reduction: t_reduction,
        openings: t_openings,
        verify: t_verify,
        verify_openings: t_verify_openings,
        frame: data.len(),
        zeros: data.iter().filter(|&&b| b == 0).count(),
        execution,
        standard: gas.standard,
        floor: gas.floor,
        total: gas.total,
        opening_bytes: [openings.0[0].len(), openings.0[1].len(), openings.0[2].len()],
    };
    (measured, st, proof, openings, pcs)
}

/// The stealth address of `acct` (spec §4.3): `keccak256(0x50 ‖ ZK_CLAIM_VERIFIER ‖ acct_commit)[12:]`, here with
/// the PIOP contract in the verifier's place.
fn address_of(acct: &[u8; 32]) -> [u8; 20] {
    keccak256([&[0x50][..], &ROWZ_PIOP, acct].concat())[12..]
        .try_into()
        .unwrap()
}

fn main() -> ExitCode {
    prover::set_memory_defaults();
    let threads = pcs_claim::threads_from_env();
    let mut failures = 0;
    let rows = rows();

    let t = Instant::now();
    let rz = build(LOG_ROWS);
    if std::env::args().any(|a| a == "--write-rows") {
        std::fs::write(ROWS_PATH, rows_txt(&rz)).expect("write leanpcs/formal/rows.txt");
        println!("wrote {ROWS_PATH}");
        return ExitCode::SUCCESS;
    }
    assert!(supported(LOG_ROWS));
    let half = HalfCircuit::of(&rz.circuit);
    let index = Index::new(&half);
    let commitment = Commitment::of(index.commit());
    let t_index = t.elapsed().as_secs_f64();
    let contract = evm::v5z::contract(LOG_ROWS, &commitment);
    let mut chain = Chain::default();
    chain.install(Address::from(ROWZ_PIOP), &contract.code);
    println!(
        "Row Z on leanPCS (v5d), deployable form, 2^{LOG_ROWS} rows: {} for the inputs and the two hashes, {} used, \
         {} padding; tables 2^{:?} (W, index, T); threads {threads}",
        rz.hash_rows,
        half.used_rows,
        half.padding_rows().len(),
        table_vars(LOG_ROWS)
    );
    check(
        rz.circuit.used_rows > 1 << (LOG_ROWS - 1),
        "2^18 is the smallest size that holds the rows",
        &mut failures,
    );
    check(
        rows_txt(&rz) == ROWS_TXT,
        "the rows of the two hashes and the finished circuit's used rows are leanpcs/formal/rows.txt's, \
         the rows the Lean proof is about (lake exe rowz-rows checks its own)",
        &mut failures,
    );
    // What `Index::new` asserts of the wiring, shown: v5z's pole condition, and the condition leanPCS's Lean
    // `WiringCheck5` states, the `b` correction's denominator a nonzero quadratic in α.
    check(
        pole_condition_holds(&half.sigma),
        "the wiring meets v5z's pole condition",
        &mut failures,
    );
    let quadratic = index.b_denominator().map(|c| c.0);
    check(
        quadratic != [0; 3],
        &format!(
            "the b correction's denominator is a nonzero quadratic in α: [c_0 + c_u c_v, c_1, c_2] = {quadratic:?}"
        ),
        &mut failures,
    );
    println!(
        "  circuit, index and its commitment {t_index:.2} s (once per circuit); contract {} bytes, {} FIELD_MULs, \
         {} KECCAK256s, {} memory words",
        contract.code.len(),
        contract.field_muls,
        contract.hashes,
        contract.memory_words
    );
    let setup = Setup {
        rz,
        half,
        index,
        commitment,
        chain,
    };

    let mut measured = Vec::new();
    let mut proofs = Vec::new();
    for row in &rows {
        println!("{}", row.name);
        let (m, st, proof, openings, pcs) = prove_row(&setup, row, &mut failures);
        println!(
            "  prover {:.3} s (cells {:.3}, reduction {:.3}, openings {:.3}); verifier {:.2} ms + openings {:.1} ms",
            m.reduction + m.openings,
            m.cells,
            m.reduction,
            m.openings,
            1e3 * m.verify,
            1e3 * m.verify_openings
        );
        println!(
            "  frame {} bytes ({} zero); execution {}; gas standard {} / floor {} → {}; openings {:?} bytes",
            m.frame, m.zeros, m.execution, m.standard, m.floor, m.total, m.opening_bytes
        );
        measured.push(m);
        proofs.push((st, proof, openings, pcs));
    }

    println!("the key and the address");
    check(
        rows.iter().all(|row| {
            let st = statement(row.acct, row.sighash, ROWZ_PIOP);
            st.piop[..20] == ROWZ_PIOP && st.piop_key() == row.acct
        }),
        "every key is ROWZ_PIOP ‖ acct_commit",
        &mut failures,
    );
    check(
        rows.iter()
            .all(|row| row.verifier == ROWZ_PIOP && address_of(&row.acct) == row.address),
        "with ROWZ_PIOP as ZK_CLAIM_VERIFIER, each acct_commit gives the vector's address",
        &mut failures,
    );

    println!("refusals");
    let s = &setup;
    let (st0, proof0, openings0, pcs0) = &proofs[0];
    let (st1, ..) = &proofs[1];
    let (sighash0, sighash1) = (&rows[0].sighash, &rows[1].sighash);
    // Another account: row 1's acct_commit in the key, row 0's proof.
    let other_acct = statement(st1.piop_key(), st0.msg, ROWZ_PIOP);
    check(
        !accepted(s, &other_acct, proof0, openings0),
        "a proof does not verify for another acct_commit",
        &mut failures,
    );
    check(
        !frame_accepted(s, &other_acct, proof0, pcs0, sighash0),
        "nor does its frame on chain",
        &mut failures,
    );
    // Front-running: the same frame in another transaction, whose signing hash differs.
    let other_tx = statement(st0.piop_key(), st1.msg, ROWZ_PIOP);
    check(
        !accepted(s, &other_tx, proof0, openings0),
        "a proof does not verify for another transaction's signing hash",
        &mut failures,
    );
    check(
        !frame_accepted(s, st0, proof0, pcs0, sighash1),
        "nor does its frame on chain in another transaction",
        &mut failures,
    );
    // Another PIOP contract's key.
    let other_key = statement(st0.piop_key(), st0.msg, OTHER_PIOP);
    check(
        !accepted(s, &other_key, proof0, openings0),
        "a proof does not verify for another PIOP's key",
        &mut failures,
    );
    // A changed scalar of the transcript.
    let mut flipped = proof0.clone();
    flipped.stream[6].c0 ^= 1;
    check(
        !accepted(s, st0, &flipped, openings0),
        "a proof with one bit flipped does not verify",
        &mut failures,
    );
    check(
        !frame_accepted(s, st0, &flipped, pcs0, sighash0),
        "nor does its frame on chain",
        &mut failures,
    );
    // Another row's openings.
    check(
        !accepted(s, st0, proof0, &proofs[1].2),
        "a proof does not verify with another proof's openings",
        &mut failures,
    );
    // A wrong witness: the honest prover on row 0's statement with one bit of msk, or of ss, flipped.
    for (what, msk, ss) in [
        (
            "msk",
            {
                let mut m = rows[0].msk;
                m[7] ^= 0x10;
                m
            },
            rows[0].ss,
        ),
        ("ss", rows[0].msk, {
            let mut x = rows[0].ss;
            x[31] ^= 0x01;
            x
        }),
    ] {
        let cells = s.rz.circuit.cells(&inputs(&msk, &ss));
        let result = catch_unwind(AssertUnwindSafe(|| {
            let proved = prover::prove(&s.half, &s.index, &s.commitment, st0, &cells);
            let openings = open(proved.tables, &proved.claims, &s.index);
            accepted(s, st0, &proved.proof, &openings)
        }));
        check(
            !matches!(result, Ok(true)),
            &format!(
                "a wrong {what} gives no accepted proof ({})",
                if result.is_err() {
                    "the prover stops"
                } else {
                    "the proof fails"
                }
            ),
            &mut failures,
        );
    }

    sim::run(&setup, &mut failures);

    println!("summary over {} rows", measured.len());
    println!(
        "  prover {} s (reduction {} s, openings {} s), verifier {} ms + openings {} ms",
        range(measured.iter().map(|m| m.reduction + m.openings), 1.0, 3),
        range(measured.iter().map(|m| m.reduction), 1.0, 3),
        range(measured.iter().map(|m| m.openings), 1.0, 3),
        range(measured.iter().map(|m| m.verify), 1e3, 2),
        range(measured.iter().map(|m| m.verify_openings), 1e3, 1)
    );
    let m = &measured[0];
    let claim = RESOLVED_CLAIM_BYTES;
    println!(
        "  frame {} bytes: claim {claim} (lengths 2, key ROWZ_PIOP ‖ acct_commit 52, msg 40 zero bytes for the signing \
         hash), statement 40, transcript {}",
        m.frame,
        m.frame - claim - 40
    );
    println!(
        "  gas: PIOP execution {}–{} (+ COLD_ACCOUNT_ACCESS {COLD_ACCOUNT_ACCESS}); standard {}–{}; floor {} (paid: {}–{})",
        measured
            .iter()
            .map(|m| m.execution - COLD_ACCOUNT_ACCESS)
            .min()
            .unwrap(),
        measured
            .iter()
            .map(|m| m.execution - COLD_ACCOUNT_ACCESS)
            .max()
            .unwrap(),
        measured.iter().map(|m| m.standard).min().unwrap(),
        measured.iter().map(|m| m.standard).max().unwrap(),
        m.floor,
        measured.iter().map(|m| m.total).min().unwrap(),
        measured.iter().map(|m| m.total).max().unwrap()
    );
    println!(
        "  openings (W, index, T), for the EIP-8288 wrapper: {:?} bytes",
        m.opening_bytes
    );
    if failures == 0 {
        println!("all checks passed");
        ExitCode::SUCCESS
    } else {
        println!("{failures} checks failed");
        ExitCode::FAILURE
    }
}

//! The Row Z claim as a leanPCS proof frame, on the rows of `vectors/spending/vectors.json`.
//!
//! The circuit is the relation's two hashes, built with leanPCS's own circuit builder (one gate
//! `V = Y + C + X·C` a row, Keccak-f[1600] on bits):
//!
//! ```text
//! C           = keccak256(label("pqsap/spend/zk-c/v1")    ‖ msk)       64 bytes, one block
//! acct_commit = keccak256(label("pqsap/spend/zk-acct/v1") ‖ C ‖ ss)    96 bytes, one block
//! ```
//!
//! Its public values fill the two 32-byte slots of leanPCS's membership statement: `acct_commit`,
//! and the claim digest (spec §4.3), which binds the claim transaction's `sighash` and `pq_pk` and
//! which the circuit takes as 256 free bits. `msk`, `ss` and `C` stay private. The prover is
//! leanPCS's v5d, zero knowledge over plain WHIR (masked tables and random padding rows); the
//! PIOP contract is leanPCS's, generated for this circuit's index.
//!
//! For every row: evaluate the circuit (its `C` and `acct_commit` against the vectors), prove,
//! open, verify in Rust, run the proof frame through `LEANPCS_VERIFIER` and the PIOP contract on
//! revm, and check what the block proves (the three PCS claims' openings and their statement).
//! Then the refusals. Prints the sizes, times and gas.
//!
//! `cargo run --release` (from `leanpcs/`). Exits non-zero on any failed check.

use std::panic::{AssertUnwindSafe, catch_unwind};
use std::process::ExitCode;
use std::time::Instant;

use evm_link::frame::{COLD_ACCOUNT_ACCESS, proof_frame_gas};
use evm_link::machine::Chain;
use pcs_claim::lean_pcs::block_proves;
use quotient::circuit::{Builder, Circuit, PUBLIC_WORDS, Src, WORD_BITS, public_words};
use quotient::opening::Commitment;
use quotient::statement::{Statement, key_of};
use quotient::transcript::Proof;
use quotient::v5z::circuit::{HalfCircuit, pole_condition_holds};
use quotient::v5z::index::Index;
use quotient::v5z::verifier::{Openings, open, verify, verify_openings};
use quotient::v5z::{prover, supported, table_vars};
use revm::primitives::Address;

mod common;
use common::{AMPLE, LOG_ROWS, OTHER_PIOP, ROWZ_PIOP, Row, bits, check, hashes, range, read, rows};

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

/// The inputs are `msk`, `ss` and the claim digest, 256 bits each, in that order ([`inputs`]).
fn build(log_rows: usize) -> RowZ {
    let mut b = Builder::new();
    let msk: Vec<Src> = (0..256).map(|_| b.input()).collect();
    let ss: Vec<Src> = (0..256).map(|_| b.input()).collect();
    let digest: Vec<Src> = (0..256).map(|_| b.input()).collect();
    let (c, acct) = hashes(&mut b, msk, ss);
    let hash_rows = b.len();
    let public: [Vec<Src>; PUBLIC_WORDS] = public_words(&acct, &digest);
    assert!(public.iter().all(|w| w.len() == WORD_BITS));
    let circuit = b.finish(log_rows, &public);
    RowZ {
        circuit,
        c,
        acct,
        hash_rows,
    }
}

fn inputs(msk: &[u8; 32], ss: &[u8; 32], digest: &[u8; 32]) -> Vec<bool> {
    [bits(msk), bits(ss), bits(digest)].concat()
}

fn statement(acct: [u8; 32], digest: [u8; 32], piop: [u8; 20]) -> Statement {
    Statement {
        y: acct,
        root: digest,
        piop: key_of(piop),
    }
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

/// The proof frame of `st` with the statement its own claims give (zeros if the Rust verifier
/// rejects it), and whether `LEANPCS_VERIFIER` accepts it on chain.
fn frame_accepted(s: &Setup, st: &Statement, proof: &Proof, pcs: &[u8; 40]) -> bool {
    let Ok(data) = evm::v5z::frame(st, proof, pcs) else {
        return false;
    };
    s.chain.leanpcs_verifier(&data, AMPLE).accepted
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
    let inp = inputs(&row.msk, &row.ss, &row.digest);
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

    let st = statement(row.acct, row.digest, ROWZ_PIOP);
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
    let execution = s.chain.proof_frame_execution(&data).expect("a frame");
    check(
        s.chain.leanpcs_verifier(&data, execution).accepted,
        "LEANPCS_VERIFIER accepts the frame",
        failures,
    );
    check(
        !s.chain.leanpcs_verifier(&data, execution - 1).accepted,
        "and refuses it with one gas less",
        failures,
    );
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

fn main() -> ExitCode {
    prover::set_memory_defaults();
    let threads = pcs_claim::threads_from_env();
    let mut failures = 0;
    let rows = rows();

    let t = Instant::now();
    let rz = build(LOG_ROWS);
    assert!(supported(LOG_ROWS));
    let half = HalfCircuit::of(&rz.circuit);
    let index = Index::new(&half);
    let commitment = Commitment::of(index.commit());
    let t_index = t.elapsed().as_secs_f64();
    let contract = evm::v5z::contract(LOG_ROWS, &commitment);
    let mut chain = Chain::default();
    chain.install(Address::from(ROWZ_PIOP), &contract.code);
    println!(
        "Row Z on leanPCS (v5d), 2^{LOG_ROWS} rows: {} for the inputs and the two hashes, {} used, {} padding; \
         tables 2^{:?} (W, index, T); threads {threads}",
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

    println!("refusals");
    let s = &setup;
    let (st0, proof0, openings0, pcs0) = &proofs[0];
    let (st1, ..) = &proofs[1];
    // Another account: row 1's acct_commit with row 0's proof.
    let other_acct = statement(st1.y, st0.root, ROWZ_PIOP);
    check(
        !accepted(s, &other_acct, proof0, openings0),
        "a proof does not verify for another acct_commit",
        &mut failures,
    );
    check(
        !frame_accepted(s, &other_acct, proof0, pcs0),
        "nor does its frame on chain",
        &mut failures,
    );
    // Front-running: the same account, another transaction's claim digest.
    let other_tx = statement(st0.y, st1.root, ROWZ_PIOP);
    check(
        !accepted(s, &other_tx, proof0, openings0),
        "a proof does not verify for another claim digest (sighash, pq_pk)",
        &mut failures,
    );
    check(
        !frame_accepted(s, &other_tx, proof0, pcs0),
        "nor does its frame on chain",
        &mut failures,
    );
    // Another PIOP contract's key.
    let other_key = statement(st0.y, st0.root, OTHER_PIOP);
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
        !frame_accepted(s, st0, &flipped, pcs0),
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
        let cells = s.rz.circuit.cells(&inputs(&msk, &ss, &rows[0].digest));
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
    println!(
        "  frame {} bytes: claim 98 (lengths 2, key 32, msg acct_commit ‖ claim digest 64), statement 40, \
         transcript {}",
        m.frame,
        m.frame - 138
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

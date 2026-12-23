//! What the two leanPCS programs share: the prototype in the membership example's layout (`leanpcs/`) and the
//! deployable form (`leanpcs/deployable/`). The vector rows, the two hashes as circuit gadgets, and the checks'
//! printing. Each program uses a part of it.
#![allow(dead_code)]

use quotient::circuit::{Builder, Src};
use serde_json::Value;

const VECTORS: &str = include_str!("../../vectors/spending/vectors.json");

/// The circuit's size: the smallest that holds its rows (each program checks it).
pub const LOG_ROWS: usize = 18;

/// The PIOP contract's address, in the proof frame's key: a placeholder, as the spec's
/// `ZK_CLAIM_VERIFIER` is (`0x…50f4`).
pub const ROWZ_PIOP: [u8; 20] = address(0xf4);
/// Another PIOP contract's address, for the refusals.
pub const OTHER_PIOP: [u8; 20] = address(0xf5);

const fn address(last: u8) -> [u8; 20] {
    let mut a = [0u8; 20];
    a[18] = 0x50;
    a[19] = last;
    a
}

/// Gas enough for any run of the contract.
pub const AMPLE: u64 = 1_000_000;

/// A row of `vectors.json`'s `row_z`.
pub struct Row {
    pub name: String,
    pub msk: [u8; 32],
    pub ss: [u8; 32],
    pub c: [u8; 32],
    pub acct: [u8; 32],
    /// The claim digest over the 40-byte `sighash` and `pq_pk` (spec §4.3): the prototype's second public value.
    pub digest: [u8; 32],
    /// The claim transaction's 40-byte signing hash: the deployable form's message.
    pub sighash: [u8; 40],
    /// The placeholder `ZK_CLAIM_VERIFIER` and the stealth address it gives with `acct_commit`.
    pub verifier: [u8; 20],
    pub address: [u8; 20],
}

fn hex<const N: usize>(v: &Value, key: &str) -> [u8; N] {
    let s = v[key].as_str().unwrap_or_else(|| panic!("missing {key}"));
    hex::decode(s)
        .expect("hex")
        .try_into()
        .unwrap_or_else(|_| panic!("{key}: {N} bytes"))
}

pub fn rows() -> Vec<Row> {
    let all: Value = serde_json::from_str(VECTORS).expect("vectors.json");
    all["row_z"]
        .as_array()
        .expect("row_z")
        .iter()
        .map(|v| Row {
            name: v["name"].as_str().unwrap().to_string(),
            msk: hex(v, "msk"),
            ss: hex(v, "ss"),
            c: hex(v, "spend_pk_c"),
            acct: hex(v, "acct_commit"),
            digest: hex(v, "claim40_public_digest"),
            sighash: hex(v, "claim40_sighash"),
            verifier: hex(v, "zk_claim_verifier_placeholder"),
            address: hex(v, "address"),
        })
        .collect()
}

/// `label(s)`: the ASCII text zero-padded to 32 bytes (spec §4.1).
pub fn label(s: &str) -> [u8; 32] {
    let mut out = [0u8; 32];
    out[..s.len()].copy_from_slice(s.as_bytes());
    out
}

/// Bytes as constant wires, bit `i` the bit `i % 8` of byte `i / 8` (the builder's order).
pub fn constant(bytes: &[u8]) -> Vec<Src> {
    (0..8 * bytes.len())
        .map(|i| {
            if (bytes[i / 8] >> (i % 8)) & 1 == 1 {
                Src::One
            } else {
                Src::Zero
            }
        })
        .collect()
}

/// Bytes as input bits, in the same order.
pub fn bits(bytes: &[u8]) -> Vec<bool> {
    (0..8 * bytes.len())
        .map(|i| (bytes[i / 8] >> (i % 8)) & 1 == 1)
        .collect()
}

/// Keccak-256 of a 96-byte message, one block: the builder has the 64-byte case only.
pub fn keccak256_96(b: &mut Builder, message: &[Src]) -> Vec<Src> {
    assert_eq!(message.len(), 768);
    let mut state = [[Src::Zero; 64]; 25];
    for (i, &bit) in message.iter().enumerate() {
        state[i / 64][i % 64] = bit;
    }
    // Keccak's padding of 96 bytes in one 136-byte block: 0x01 at byte 96, 0x80 at byte 135.
    state[12][0] = Src::One;
    state[16][63] = Src::One;
    let out = b.keccak_f(state);
    (0..256).map(|i| out[i / 64][i % 64]).collect()
}

/// Row Z's two hashes on 256 input wires each, `C` and `acct_commit`:
///
/// ```text
/// C           = keccak256(label("pqsap/spend/zk-c/v1")    ‖ msk)       64 bytes, one block
/// acct_commit = keccak256(label("pqsap/spend/zk-acct/v1") ‖ C ‖ ss)    96 bytes, one block
/// ```
pub fn hashes(b: &mut Builder, msk: Vec<Src>, ss: Vec<Src>) -> (Vec<Src>, Vec<Src>) {
    let c = b.keccak256_64(&[constant(&label("pqsap/spend/zk-c/v1")), msk].concat());
    let acct = keccak256_96(b, &[constant(&label("pqsap/spend/zk-acct/v1")), c.clone(), ss].concat());
    (c, acct)
}

/// 32 bytes from 256 wires, given every row's output bit.
pub fn read(v: &[u8], wires: &[Src]) -> [u8; 32] {
    let mut out = [0u8; 32];
    for (i, &w) in wires.iter().enumerate() {
        let bit = match w {
            Src::One => 1,
            Src::Row(r) => v[r as usize],
            Src::Zero | Src::Three | Src::Free => 0,
        };
        out[i / 8] |= bit << (i % 8);
    }
    out
}

pub fn check(ok: bool, what: &str, failures: &mut usize) {
    println!("  {} {what}", if ok { "ok  " } else { "FAIL" });
    if !ok {
        *failures += 1;
    }
}

pub fn range(xs: impl Iterator<Item = f64>, scale: f64, digits: usize) -> String {
    let v: Vec<f64> = xs.map(|x| x * scale).collect();
    let (lo, hi) = v
        .iter()
        .fold((f64::MAX, f64::MIN), |(lo, hi), &x| (lo.min(x), hi.max(x)));
    format!("{lo:.digits$}–{hi:.digits$}")
}

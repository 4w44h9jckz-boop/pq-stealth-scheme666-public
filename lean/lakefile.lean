import Lake
open Lake DSL

-- Row Z's claim relation, specified and checked with Clean (zkSecurity's Lean 4 DSL for
-- verified circuits). Path 1 of PLAN Q-C: Clean is the verification layer; the production
-- prover is leanVM, written against this spec.
package RowZ where
  leanOptions := #[⟨`autoImplicit, false⟩, ⟨`relaxedAutoImplicit, false⟩]

-- A release tag, so Lake downloads Clean's prebuilt library instead of compiling it.
require Clean from git "https://github.com/Verified-zkEVM/clean.git" @ "v4.35.0-patch1"

@[default_target]
lean_lib RowZ

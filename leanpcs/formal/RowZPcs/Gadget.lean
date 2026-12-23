import RowZPcs.Circuit
import RowZPcs.Keccak96
import Kc3Circuit.KeccakGadget

/-!
# `keccak256_96` computes Keccak-256 of 96 bytes

`spec_keccak256_96`: bit `k` of its result computes bit `k` of `KeccakBits.hash96` of the message's
bits. The proof is leanPCS's `spec_keccak256Block` with the 96-byte block.
-/

set_option maxRecDepth 10000

namespace RowZPcs

open Kc3Circuit Kc3Circuit.Builder
open PcsCircuit (Bits mod64_lt)

theorem spec_keccak256_96 {msg : Array Src} {b : Builder} (low : Bool) (hb : WF b)
    (hmsg : ∀ p < 768, Valid b (msg.getD p .zero))
    (hlow : low = true → ∀ p < 256, IsRow (msg.getD p .zero)) :
    Spec (keccak256_96 msg) b (keccakRows low) fun out b' =>
      ∀ k < 256, Out (low = true) (fun v => KeccakBits.hash96 (fun p => read v (msg.getD p .zero)) k)
        (out.getD k .zero) b' := by
  unfold keccak256_96
  have get0 : ∀ i < 25, ∀ z < 64, State.get (((List.range 1600).map fun k =>
      if k < 768 then msg.getD k .zero else if k = 64 * 12 then Src.one
      else if k = 64 * 16 + 63 then Src.one else Src.zero).toArray) i z =
      if 64 * i + z < 768 then msg.getD (64 * i + z) .zero else if 64 * i + z = 64 * 12 then Src.one
      else if 64 * i + z = 64 * 16 + 63 then Src.one else Src.zero := by
    intro i hi z hz
    simp only [State.get]
    rw [map_range_getD _ _ _ _ (by omega)]
  have hs : StateComputes b (((List.range 1600).map fun k =>
      if k < 768 then msg.getD k .zero else if k = 64 * 12 then Src.one
      else if k = 64 * 16 + 63 then Src.one else Src.zero).toArray)
      (fun v => KeccakBits.init96 fun p => read v (msg.getD p .zero)) := by
    intro i hi z hz
    rw [get0 i hi z hz]
    simp only [KeccakBits.init96]
    split
    · exact Computes.self (hmsg _ (by omega))
    · split
      · exact computes_one b
      · split
        · exact computes_one b
        · exact computes_zero b
  have hl : low = true → LowRows (((List.range 1600).map fun k =>
      if k < 768 then msg.getD k .zero else if k = 64 * 12 then Src.one
      else if k = 64 * 16 + 63 then Src.one else Src.zero).toArray) := by
    intro h i hi z hz
    rw [get0 i (by omega) z hz, if_pos (by omega)]
    exact hlow h _ (by omega)
  refine (Spec.bind (k := keccakRows low) (k' := 0) (spec_keccakF low hb hs hl)
    fun out b1 hg1 ⟨ho, hor⟩ => Spec.pure hg1.wf fun k hk => ?_).mono (by omega) fun _ _ _ h => h
  rw [map_range_getD _ _ _ _ hk]
  have e : out.getD k .zero = out.get (k / 64) (k % 64) := by
    simp only [State.get]; congr 1; omega
  rw [e]
  exact ⟨fun h => hor h _ (by omega) _ (mod64_lt k), ho _ (by omega) _ (mod64_lt k)⟩

theorem keccak256Block_size (msg : Array Src) (b : Builder) : (runB (keccak256Block msg) b).1.size = 256 := by
  unfold keccak256Block
  rw [runB_bind, runB_pure]
  simp

theorem keccak256_96_size (msg : Array Src) (b : Builder) : (runB (keccak256_96 msg) b).1.size = 256 := by
  unfold keccak256_96
  rw [runB_bind, runB_pure]
  simp

end RowZPcs

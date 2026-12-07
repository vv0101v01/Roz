///| 全域公理層（Global Axiom Layer）。
///
/// 公理不是註解，而是可執行的資料：每條公理都是一個 `Axiom` 值，
/// 內含一個 `check` 謂詞（在樣本空間上求值），因此「公理」同時是
/// 規格（spec）、測試生成器（generator）與定理搜尋的搜尋空間約束。

///|
/// 公理的作用域：全域（代數結構本身）或局部（權重/對稱的局部化）。
#derive(Debug, Eq, Hash)
pub(all) enum Scope {
  Global
  Local
}

///|
/// 公理層級：正交消滅與非交換遺傳代數是最底層（Layer 0/1），
/// 張量與希爾伯特空間層構築其上（Layer 2），局部公理是 Layer 3。
#derive(Debug, Eq, Hash)
pub(all) enum Layer {
  L0_Orthogonal
  L1_Genetic
  L2_TensorHilbert
  L3_Local
}

///|
/// 公理失敗時回報的診斷（用於 `moon prove` 契約與除錯）。
#derive(Debug, Eq)
pub(all) struct Violation {
  axiom : String
  detail : String
}

///|
/// 公理：名稱 + 作用域 + 層級 + 可執行謂詞 + 數學陳述。
pub(all) struct Axiom {
  name : String
  scope : Scope
  layer : Layer
  statement : String
  check : () -> Bool
}

///|
/// 七條全域/局部公理的登錄表（Registry）。
pub fn global_axioms() -> Array[Axiom] {
  [
    orthogonal_annihilation_axiom(),
    noncommutative_hereditary_axiom(),
    tensor_superalgebra_axiom(),
    hilbert_quadratic_stochastic_axiom(),
    left_symmetric_axiom(),
    semi_commutative_weight_axiom(),
    higher_weight_conservation_axiom(),
    partial_symmetry_axiom(),
  ]
}

///|
/// 逐條執行公理並收集違反項；空陣列代表「公理系統自洽」。
pub fn audit_axioms() -> Array[Violation] {
  let out : Array[Violation] = []
  for a in global_axioms() {
    if !(a.check)() {
      out.push({ axiom: a.name, detail: a.statement, })
    }
  }
  out
}

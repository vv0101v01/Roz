///| 型別可轉換層（type-convertible layer）。
///
/// Doz 的高級 IR 是「語意型別」的（AST / 向量 / 純量 / 張量 / 稠密碼），
/// 中端必須能在這些表示之間**有損或無損地轉換**，而且轉換本身要能被
/// 型別系統檢查。這裡定義：
///
///   Expr  ──to_vec──▶  Array[Double]  ──to_scalar──▶  Double
///     ▲                    │                            │
///     └──to_expr──── Array ◀┴── to_tensor ──▶ [[Double]] ┴── broadcast ──▶ Array
///
/// 兩個方向都提供：`trait DozCast`（多型）與自由函式（明確）。

///|
/// 多型轉換特徵：任何表示都可以投影到稠密向量。
pub(open) trait DozCast {
  fn to_vec(Self, Alg) -> Array[Double]
}

///|
/// AST → 稠密向量（求值）。
pub impl DozCast for Expr with fn to_vec(self, alg) {
  self.eval(alg).value
}

///|
/// 已是稠密向量：恆等（無損）。
pub impl DozCast for Array[Double] with fn to_vec(self, _alg) {
  self
}

///|
/// 向量 → 純量：跡泛函 τ（有損投影，但有明確數學意義）。
pub fn as_scalar(v : ArrayView[Double]) -> Double {
  let mut s = 0.0
  for x in v {
    s = s + x
  }
  s
}

///|
/// 純量 → 向量：廣播（`s ↦ s·e_0`，在代數中即標量單位嵌入）。
pub fn broadcast(s : Double, n : Int32) -> Array[Double] {
  let v = Array::make(n, 0.0)
  if n > 0 {
    v[0] = s
  }
  v
}

///|
/// 向量對 → 秩-2 張量：外積 `(a⊗b)_{ij} = a_i b_j`。
pub fn as_tensor(
  a : ArrayView[Double],
  b : ArrayView[Double],
) -> Array[Array[Double]] {
  Array::makei(a.length(), fn(i) {
    Array::makei(b.length(), fn(j) { a[i] * b[j] })
  })
}

///|
/// 張量 → 向量：對結構常數收縮（`Σ_{ij} T_{ij} c_{ij} e_{index(i,j)}`）。
pub fn contract(t : Array[Array[Double]], alg : Alg) -> Array[Double] {
  let n = alg.n()
  let out = Array::make(n, 0.0)
  for i in 0..<n {
    for j in 0..<n {
      out[alg.index(i, j)] = out[alg.index(i, j)] + t[i][j] * alg.coef(i, j)
    }
  }
  out
}

///|
/// 轉換成本標籤：讓中端可以在報告裡交代「這一步有沒有損失資訊」。
#derive(Debug, Eq)
pub(all) enum Fidelity {
  Lossless
  Lossy(String)
}

///|
pub fn Fidelity::tag(self : Fidelity) -> String {
  match self {
    Lossless => "lossless"
    Lossy(why) => "lossy(\{why})"
  }
}

///|
/// 轉換表的可審計描述（中端用於選擇轉換路徑）。
pub fn conversion_table() -> Array[(String, String, Fidelity)] {
  [
    ("Expr", "Array[Double]", Fidelity::Lossless),
    ("Array[Double]", "Array[Double]", Fidelity::Lossless),
    (
      "Array[Double]",
      "Double",
      Fidelity::Lossy("τ collapses the support (kernel ≠ 0 is lost)"),
    ),
    ("Double", "Array[Double]", Fidelity::Lossy("broadcast lands on e_0 only")),
    ("Array[Double] × Array[Double]", "[[Double]]", Fidelity::Lossless),
    (
      "[[Double]]",
      "Array[Double]",
      Fidelity::Lossy("contraction sums over i+j mod n"),
    ),
  ]
}

///|
/// 基底向量（中端產生的 MoonBit 源碼所呼叫的 helper）。
pub fn bas(a : Alg, i : Int32) -> Array[Double] {
  Individual::pure(a.n(), i).x
}

///|
/// 純量嵌入 `s ↦ s·e_0`。
pub fn lit(a : Alg, s : Double) -> Array[Double] {
  broadcast(s, a.n())
}

///|
/// 向量加法。
pub fn vadd(x : Array[Double], y : Array[Double]) -> Array[Double] {
  let n = x.length()
  Array::makei(n, fn(i) { x[i] + y[i] })
}

///|
/// 向量取負。
pub fn vneg(x : Array[Double]) -> Array[Double] {
  Array::makei(x.length(), fn(i) { -x[i] })
}

///|
/// 向量縮放。
pub fn vscale(c : Double, x : Array[Double]) -> Array[Double] {
  Array::makei(x.length(), fn(i) { c * x[i] })
}

///|
/// n 元線性組合（向量版，與 eDSL 的 `vsum(Array[Expr])` 區隔）。
pub fn vsum_vec(xs : Array[Array[Double]]) -> Array[Double] {
  if xs.length() == 0 {
    return []
  }
  let n = xs[0].length()
  let out = Array::make(n, 0.0)
  for x in xs {
    for i in 0..<n {
      out[i] = out[i] + x[i]
    }
  }
  out
}

///|
/// ---- 函式庫入口（library facade）----
///
/// 一次呼叫完成 解析 → 型別檢查 → 高級 IR → 執行，回傳 (成功, 向量, 說明)。
/// 這是 Doz 作為「函式庫」對外的主要 API：呼叫端不需要看見 IR。
pub fn doz_eval(
  src : String,
  alg : Alg,
) -> (Bool, Array[Double], Array[String]) {
  let notes : Array[String] = []
  let (ast, diags) = parse(src)
  if diags.length() > 0 {
    for d in diags {
      notes.push(d.show())
    }
    return (false, Array::make(alg.n(), 0.0), notes)
  }
  let ir = ir_of(ast)
  let (ty_ok, errs) = type_check(ir)
  if !ty_ok {
    for e in errs {
      notes.push(e)
    }
    return (false, Array::make(alg.n(), 0.0), notes)
  }
  let v = expr_of_ir(ir).eval(alg)
  notes.push("type: " + type_of(ir).show())
  notes.push("trace: " + show_trace(v.trace))
  let (eq_ok, eq_notes) = verify_midend(src, alg)
  notes.push_iter(eq_notes.iter())
  (eq_ok, v.value, notes)
}

///|
/// 把一個原始碼式子編譯成「可重複呼叫的閉包」——函式庫化的最後一步。
pub fn doz_compile_fn(src : String) -> (Alg) -> Array[Double] {
  let ast = parse(src).0
  let ir = ir_of(ast)
  fn(a : Alg) { expr_of_ir(ir).eval(a).value }
}

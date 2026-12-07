///| 遺傳代數 eDSL。
///
/// 設計原則：
/// 1. **表面語法即數學**：`e(0) * e(1) - e(1) * e(0)` 就是交換子，
///    運算子多載（`Add`/`Mul`/`Neg`/`Sub`/`Div`）對應代數運算。
/// 2. **每個節點可求值、可化簡、可印出**：`eval` 回傳 `Verbose`，
///    痕跡記錄每一步用了哪條公理（`A1`..`A8`），使「推導」成為資料。
/// 3. **可組合**：`Pipeline` 把世代演化、線性化、求根等串成宣告式流程。

///|
/// eDSL 的抽象語法樹（同時也是前端 IR 的語意層節點）。
#derive(Debug, Eq)
pub(all) enum Expr {
  EBase(Int32)
  EZero
  EConst(Double)
  EAdd(Expr, Expr)
  ESub(Expr, Expr)
  ENeg(Expr)
  EScale(Double, Expr)
  EMul(Expr, Expr)
  ECommutator(Expr, Expr)
  EAssociator(Expr, Expr, Expr)
  ETraceOf(Expr)
  EWeightOf(Expr)
  EApply(Expr, Expr) // QSO 套用
  ESum(Array[Expr])
}

///|
/// 便捷建構子。
pub fn e(i : Int32) -> Expr {
  EBase(i)
}

///|
pub fn zero() -> Expr {
  EZero
}

///|
pub fn const_(x : Double) -> Expr {
  EConst(x)
}

///|
pub fn vsum(xs : Array[Expr]) -> Expr {
  ESum(xs)
}

///|
/// 運算子多載：以 `Add`/`Mul`/`Neg`/`Sub`/`Div` 實作代數表面語法。
pub impl Add for Expr with fn add(self, other) {
  EAdd(self, other)
}

///|
pub impl Mul for Expr with fn mul(self, other) {
  EMul(self, other)
}

///|
pub impl Sub for Expr with fn sub(self, other) {
  ESub(self, other)
}

///|
pub impl Neg for Expr with fn neg(self) {
  ENeg(self)
}

///|
pub impl Div for Expr with fn div(self, other) {
  EScale(1.0, EMul(self, other))
}

///|
/// `Show` 需要「遞迴字串化」，用顯式函式避免 derive 的順序問題。
pub fn Expr::to_string(self : Expr) -> String {
  match self {
    EBase(i) => "e\{i}"
    EZero => "0"
    EConst(x) => x.to_string()
    EAdd(a, b) => "(\{a.to_string()} + \{b.to_string()})"
    ESub(a, b) => "(\{a.to_string()} - \{b.to_string()})"
    ENeg(a) => "-(\{a.to_string()})"
    EScale(c, a) => "\{c.to_string()}·\{a.to_string()}"
    EMul(a, b) => "(\{a.to_string()} · \{b.to_string()})"
    ECommutator(a, b) => "[\{a.to_string()}, \{b.to_string()}]"
    EAssociator(a, b, c) =>
      "{\{a.to_string()}, \{b.to_string()}, \{c.to_string()}}"
    ETraceOf(a) => "τ(\{a.to_string()})"
    EWeightOf(a) => "wt(\{a.to_string()})"
    EApply(f, a) => "\{f.to_string()}(\{a.to_string()})"
    ESum(xs) => {
      let parts : Array[String] = []
      for x in xs {
        parts.push(Expr::to_string(x))
      }
      "(+" + parts.join(" ") + ")"
    }
  }
}

///|
/// 向量輔助：把 `Array` 提升為 eDSL 的 n 元運算元。
pub fn vec(a : Array[Expr]) -> Array[Expr] {
  a
}

///|
/// 求值：把 eDSL 表達式求到代數 `A` 上的係數向量。
/// 每次求值都會累積痕跡（產生式規則：每個節點一行）。
pub fn Expr::eval(self : Expr, a : Alg) -> Verbose[Array[Double]] {
  let n = a.n()
  match self {
    EBase(i) => with_trace(Individual::pure(n, i).x, ["base e\{i}"])
    EZero => with_trace(Array::make(n, 0.0), ["zero"])
    // 純量以標量單位嵌入：s ↦ s·e_0（與 cast.broadcast / Lit 一致）
    EConst(x) =>
      with_trace(broadcast(x, n), ["const \{x.to_string()} ↦ s·e_0"])
    EAdd(x, y) => {
      let vx = x.eval(a)
      let vy = y.eval(a)
      let v = Array::makei(n, fn(i) { vx.value[i] + vy.value[i] })
      lift(v, combine_verbose(vx, vy, "add: bilinearity"))
    }
    ESub(x, y) => {
      let vx = x.eval(a)
      let vy = y.eval(a)
      let v = Array::makei(n, fn(i) { vx.value[i] - vy.value[i] })
      lift(v, combine_verbose(vx, vy, "sub: bilinearity"))
    }
    ENeg(x) => {
      let vx = x.eval(a)
      lift(Array::makei(n, fn(i) { -vx.value[i] }), vx)
    }
    EScale(c, x) => {
      let vx = x.eval(a)
      lift(Array::makei(n, fn(i) { c * vx.value[i] }), vx)
    }
    EMul(x, y) => {
      let vx = x.eval(a)
      let vy = y.eval(a)
      let v = a.mul(vx.value, vy.value)
      lift(
        v,
        combine_verbose(vx, vy, "mul: A2 (noncommutative hereditary product)"),
      )
    }
    ECommutator(x, y) => {
      let vx = x.eval(a)
      let vy = y.eval(a)
      let v = a.commutator(vx.value, vy.value)
      lift(v, combine_verbose(vx, vy, "commutator: A2 derivation"))
    }
    EAssociator(x, y, z) => {
      let vx = x.eval(a)
      let vy = y.eval(a)
      let vz = z.eval(a)
      let v = a.assoc_defect(vx.value, vy.value, vz.value)
      let t : Array[String] = []
      t.push_iter(vx.trace.iter())
      t.push_iter(vy.trace.iter())
      t.push_iter(vz.trace.iter())
      t.push("associator: measures non-associativity (A5 boundary)")
      with_trace(v, t)
    }
    ETraceOf(x) => {
      let vx = x.eval(a)
      let tau = a.trace(vx.value)
      let v = Array::make(n, 0.0)
      v[0] = tau
      lift(v, combine_verbose(vx, verbose(()), "trace τ (A7)"))
    }
    EWeightOf(x) => {
      let vx = x.eval(a)
      let mut w = 0.0
      for i in 0..<n {
        w = w + vx.value[i] * a.deg[i]
      }
      let v = Array::make(n, 0.0)
      v[0] = w
      lift(v, combine_verbose(vx, verbose(()), "weight (A7)"))
    }
    EApply(_, x) => {
      let vx = x.eval(a)
      let q = QSO::from_alg(a)
      let v = q.apply(vx.value)
      lift(v, combine_verbose(vx, verbose(()), "qso apply (A4)"))
    }
    ESum(xs) => {
      let acc = Array::make(n, 0.0)
      let tr : Array[String] = ["sum["]
      for x in xs {
        let vx = x.eval(a)
        for i in 0..<n {
          acc[i] = acc[i] + vx.value[i]
        }
        tr.push_iter(vx.trace.iter())
      }
      tr.push("]")
      with_trace(acc, tr)
    }
  }
}

///|
/// 化簡：常數摺疊 + 零消滅 + 係數合併（eDSL 的來源級最佳化）。
pub fn Expr::simplify(self : Expr) -> Expr {
  match self {
    EAdd(EZero, b) => b.simplify()
    EAdd(a, EZero) => a.simplify()
    EAdd(EConst(x), EConst(y)) => EConst(x + y)
    EAdd(EAdd(a, b), c) => EAdd(a, EAdd(b, c)).simplify() // 右結合正規化
    ESub(a, b) => {
      let x = a.simplify()
      let y = b.simplify()
      if x == y {
        EZero
      } else {
        ESub(x, y)
      }
    }
    ENeg(ENeg(a)) => a.simplify()
    ENeg(EZero) => EZero
    ENeg(EConst(x)) => EConst(-x)
    EScale(0.0, _) => EZero
    EScale(1.0, a) => a.simplify()
    EScale(c, EConst(x)) => EConst(c * x)
    EMul(_, EZero) => EZero
    EMul(EZero, _) => EZero
    EMul(EConst(x), EConst(y)) => EConst(x * y)
    EMul(EConst(1.0), b) => b.simplify()
    EMul(a, EConst(1.0)) => a.simplify()
    ECommutator(a, b) =>
      if a.simplify() == b.simplify() {
        EZero
      } else {
        ECommutator(a.simplify(), b.simplify())
      }
    EAssociator(a, b, c) =>
      EAssociator(a.simplify(), b.simplify(), c.simplify())
    ESum(xs) => {
      let out : Array[Expr] = []
      for x in xs {
        let sx = x.simplify()
        if sx != EZero {
          out.push(sx)
        }
      }
      if out.length() == 0 {
        EZero
      } else if out.length() == 1 {
        out[0]
      } else {
        ESum(out)
      }
    }
    other => other
  }
}

///|
/// 節點數量（成本模型 / 去重鍵）。
pub fn Expr::size(self : Expr) -> Int32 {
  match self {
    EBase(_) | EZero | EConst(_) => 1
    EAdd(a, b) | ESub(a, b) | EMul(a, b) | ECommutator(a, b) =>
      1 + a.size() + b.size()
    ENeg(a) | EScale(_, a) | ETraceOf(a) | EWeightOf(a) => 1 + a.size()
    EAssociator(a, b, c) => 1 + a.size() + b.size() + c.size()
    EApply(f, a) => 1 + f.size() + a.size()
    ESum(xs) => {
      let mut s = 1
      for x in xs {
        s = s + x.size()
      }
      s
    }
  }
}

///|
/// 結構性雜湊（AST 去重的鍵；-1 表未實作分支不發生）。
pub fn Expr::key(self : Expr) -> String {
  self.to_string()
}

///|
/// Pipeline：宣告式推導流程（每個 stage 附標籤）。
pub(all) struct Pipeline {
  stages : Array[(String, (Array[Double]) -> Array[Double])]
}

///|
pub fn Pipeline::new() -> Pipeline {
  { stages: [], }
}

///|
pub fn Pipeline::then(
  self : Pipeline,
  label : String,
  f : (Array[Double]) -> Array[Double],
) -> Pipeline {
  let s : Array[(String, (Array[Double]) -> Array[Double])] = []
  s.push_iter(self.stages.iter())
  s.push((label, f))
  { stages: s, }
}

///|
/// 執行 pipeline，回傳每個 stage 的輸出（可觀測性）。
pub fn Pipeline::run(
  self : Pipeline,
  x : Array[Double],
) -> Array[Array[Double]] {
  let out : Array[Array[Double]] = [x]
  let mut cur = x
  for (_, f) in self.stages {
    cur = f(cur)
    out.push(cur)
  }
  out
}

///|
pub fn Pipeline::labels(self : Pipeline) -> Array[String] {
  let out : Array[String] = []
  for (l, _) in self.stages {
    out.push(l)
  }
  out
}

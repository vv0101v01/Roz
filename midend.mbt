///| Doz 中端（mid-end）：高級 IR `Ir` → 四種目標形式。
///
///        ┌───────────────────────────── Doz high-level IR (Ir) ────────────────────────────┐
///        │  Load · Lit · Add · Mul · Neg · Comm · Assoc · Tr · Wt · Qso · Seq · Sum · Ret   │
///        └───────┬───────────────┬────────────────┬───────────────────┬────────────────────┘
///        lower_ir        tensorize          trace_ir          type_of_ir / universal_ir
///          │                 │                  │                    │
///      MoonBit 源碼      迴圈/分支 + 張量    型別可轉表示      普適特徵（後端無關）
///
/// 設計原則：中端不執行任何代數計算，只做**結構轉譯**；因此每一種輸出
/// 都可以被等價性測試（`run_program` / `verify_all`）驗證。

///|
/// ---- 1. 高級 IR → MoonBit 源碼 ----
pub(all) struct MoonbitFn {
  name : String
  src : String
  laws : Array[String]
}

///|
pub fn MoonbitFn::show(self : MoonbitFn) -> String {
  "// laws: \{self.laws.join("; ")}\n" + self.src
}

///|
/// 把 `Ir` 轉譯成一段**可編譯的 MoonBit 函式**。
/// 產生的函式簽名固定：`(a : @doz.Alg, x : Array[Double]) -> Array[Double]`，
/// 其中 `x` 是輸入上下文（供 `Lit` 的純量嵌入使用）。
pub fn to_moonbit(fn_name : String, ir : Ir) -> MoonbitFn {
  let body = mb_expr(ir)
  let src = "pub fn \{fn_name}(a : @doz.Alg, x : Array[Double]) -> Array[Double] {\n" +
    "  let n = a.n()\n" +
    "  \{body}\n" +
    "}\n"
  {
    name: fn_name,
    src,
    laws: [
      "emitted by doz mid-end (Ir → MoonBit)", "pure: no mutation of the input vector",
      "index arithmetic uses a.index(i,j) so both diagonal and wrapping algebras are supported",
    ],
  }
}

///|
fn mb_expr(ir : Ir) -> String {
  match ir {
    Load(i) => "bas(a, " + i.to_string() + ")"
    Lit(v) => "lit(a, " + v.to_string() + ")"
    Add(x, y) => "vadd(" + mb_expr(x) + ", " + mb_expr(y) + ")"
    Mul(x, y) => "a.mul(" + mb_expr(x) + ", " + mb_expr(y) + ")"
    Neg(x) => "vneg(" + mb_expr(x) + ")"
    Scale(c, x) => "vscale(" + c.to_string() + ", " + mb_expr(x) + ")"
    Comm(x, y) => "a.commutator(" + mb_expr(x) + ", " + mb_expr(y) + ")"
    Assoc(x, y, z) =>
      "a.assoc_defect(" +
      mb_expr(x) +
      ", " +
      mb_expr(y) +
      ", " +
      mb_expr(z) +
      ")"
    Tr(x) => "lit(a, a.trace(" + mb_expr(x) + "))"
    Wt(x) => "lit(a, wt_of(a, " + mb_expr(x) + "))"
    Qso(x) => "QSO::from_alg(a).apply(" + mb_expr(x) + ")"
    Seq(_, b) => mb_expr(b)
    Sum(xs) =>
      if xs.length() == 0 {
        "lit(a, 0.0)"
      } else {
        let parts : Array[String] = []
        for x in xs {
          parts.push(mb_expr(x))
        }
        "vsum_vec([" + parts.join(", ") + "])"
      }
    Ret(x) => mb_expr(x)
  }
}

///|
/// `Sum` 需要另一種展開方式（上面的 pipe 寫法不便閱讀），改用顯式累加。
pub fn to_moonbit_full(fn_name : String, ir : Ir) -> MoonbitFn {
  let (body, root) = mb_block(ir)
  let src = "pub fn " +
    fn_name +
    "(a : @doz.Alg) -> Array[Double] {\n" +
    body +
    "\n  " +
    root +
    "\n}\n"
  {
    name: fn_name,
    src,
    laws: [
      "emitted by doz mid-end (Ir → MoonBit, statement form)", "SSA-style local bindings, no external state",
      "weight/trace results are embedded back into the algebra as lit(a, ·)",
    ],
  }
}

///|
/// SSA 形式產生器：每個節點一行，便於人審與 diff。
priv struct Emit {
  lines : Array[String]
  mut k : Int32
}

///|
fn Emit::fresh(self : Emit) -> String {
  self.k = self.k + 1
  let v = "v" + self.k.to_string()
  self.lines.push(v) // 佔位，稍後由 caller 覆寫內容
  let idx = self.lines.length() - 1
  self.lines[idx] = ""
  v
}

///|
fn Emit::put(self : Emit, line : String) -> Unit {
  let idx = self.lines.length() - 1
  self.lines[idx] = "  let " + line
}

///|
fn mb_block(ir : Ir) -> (String, String) {
  let em : Emit = { lines: [], k: 0, }
  let root = mb_emit(ir, em)
  (em.lines.join("\n"), root)
}

///|
fn mb_emit(ir : Ir, em : Emit) -> String {
  match ir {
    Load(i) => {
      let v = em.fresh()
      em.put("\{v} = bas(a, \{i})")
      v
    }
    Lit(x) => {
      let v = em.fresh()
      em.put("\{v} = lit(a, \{x.to_string()})")
      v
    }
    Add(x, y) => {
      let a = mb_emit(x, em)
      let b = mb_emit(y, em)
      let v = em.fresh()
      em.put("\{v} = vadd(\{a}, \{b})")
      v
    }
    Mul(x, y) => {
      let a = mb_emit(x, em)
      let b = mb_emit(y, em)
      let v = em.fresh()
      em.put("\{v} = a.mul(\{a}, \{b})")
      v
    }
    Neg(x) => {
      let a = mb_emit(x, em)
      let v = em.fresh()
      em.put("\{v} = vneg(\{a})")
      v
    }
    Scale(c, x) => {
      let a = mb_emit(x, em)
      let v = em.fresh()
      em.put("\{v} = vscale(\{c.to_string()}, \{a})")
      v
    }
    Comm(x, y) => {
      let a = mb_emit(x, em)
      let b = mb_emit(y, em)
      let v = em.fresh()
      em.put("\{v} = a.commutator(\{a}, \{b})")
      v
    }
    Assoc(x, y, z) => {
      let a = mb_emit(x, em)
      let b = mb_emit(y, em)
      let c = mb_emit(z, em)
      let v = em.fresh()
      em.put("\{v} = a.assoc_defect(\{a}, \{b}, \{c})")
      v
    }
    Tr(x) => {
      let a = mb_emit(x, em)
      let v = em.fresh()
      em.put("\{v} = lit(a, a.trace(\{a}))")
      v
    }
    Wt(x) => {
      let a = mb_emit(x, em)
      let v = em.fresh()
      em.put("\{v} = lit(a, wt_of(a, \{a}))")
      v
    }
    Qso(x) => {
      let a = mb_emit(x, em)
      let v = em.fresh()
      em.put("\{v} = @doz.QSO::from_alg(a).apply(\{a})")
      v
    }
    Seq(x, y) => {
      let _ = mb_emit(x, em)
      mb_emit(y, em)
    }
    Sum(xs) =>
      if xs.length() == 0 {
        let v = em.fresh()
        em.put("\{v} = lit(a, 0.0)")
        v
      } else {
        let mut acc = mb_emit(xs[0], em)
        for i in 1..<xs.length() {
          let b = mb_emit(xs[i], em)
          let v = em.fresh()
          em.put("\{v} = vadd(\{acc}, \{b})")
          acc = v
        }
        acc
      }
    Ret(x) => mb_emit(x, em)
  }
}

///|
/// ---- 2. 高級 IR → 迴圈 / 條件分支 / 張量 ----
///
/// 這一層先降成一個**暫存器機（Imp）**，再從它印出目標語言中立的
/// 「迴圈 + 分支 + 張量索引」偽碼。Imp 同時具有直譯器 `run_imp`，
/// 因此「印出來的迴圈」與「高級 IR」可以被等價性測試互相驗證。
#derive(Debug, Eq)
pub(all) enum Imp {
  ILoad(Int32, Int32) // dst, i
  ILit(Double, Int32) // value, dst
  IAdd(Int32, Int32, Int32)
  IMul(Int32, Int32, Int32)
  INeg(Int32, Int32)
  IScale(Double, Int32, Int32)
  IComm(Int32, Int32, Int32)
  IAssoc(Int32, Int32, Int32, Int32)
  ITr(Int32, Int32)
  IWt(Int32, Int32)
  IQso(Int32, Int32)
  ISeq(Int32) // 只求值、不使用（副作用點）
  IRet(Int32)
}

///|
pub(all) struct ImpProg {
  ops : Array[Imp]
  regs : Int32
  /// 用到的張量階數（1 = 向量, 2 = 矩陣, 3 = 三階張量收縮）。
  rank : Int32
  /// 生成的分支（條件語句），用於「轉譯成迴圈條件分支」的報告。
  branches : Array[String]
}

///|
/// 高級 IR → Imp（暫存器機）。
pub fn to_imp(ir : Ir) -> ImpProg {
  let ctx : ImpCtx = { ops: [], nreg: 0, rank: 1, branches: [], }
  let root = imp_emit(ir, ctx)
  let ops : Array[Imp] = []
  ops.push_iter(ctx.ops.iter())
  ops.push(IRet(root))
  { ops, regs: ctx.nreg, rank: ctx.rank, branches: ctx.branches, }
}

///|
priv struct ImpCtx {
  ops : Array[Imp]
  mut nreg : Int32
  mut rank : Int32
  branches : Array[String]
}

///|
fn ImpCtx::reg(self : ImpCtx) -> Int32 {
  let r = self.nreg
  self.nreg = self.nreg + 1
  r
}

///|
fn ImpCtx::bump(self : ImpCtx, r : Int32) -> Unit {
  if self.rank < r {
    self.rank = r
  }
}

///|
fn imp_emit(ir : Ir, c : ImpCtx) -> Int32 {
  match ir {
    Load(i) => {
      let d = c.reg()
      c.ops.push(ILoad(d, i))
      d
    }
    Lit(x) => {
      let d = c.reg()
      c.ops.push(ILit(x, d))
      d
    }
    Add(x, y) => {
      let a = imp_emit(x, c)
      let b = imp_emit(y, c)
      let d = c.reg()
      c.ops.push(IAdd(a, b, d))
      d
    }
    Mul(x, y) => {
      c.bump(2)
      let a = imp_emit(x, c)
      let b = imp_emit(y, c)
      let d = c.reg()
      c.ops.push(IMul(a, b, d))
      d
    }
    Comm(x, y) => {
      c.bump(2)
      let a = imp_emit(x, c)
      let b = imp_emit(y, c)
      let d = c.reg()
      c.ops.push(IComm(a, b, d))
      d
    }
    Neg(x) => {
      let a = imp_emit(x, c)
      let d = c.reg()
      c.ops.push(INeg(a, d))
      d
    }
    Scale(k, x) => {
      let a = imp_emit(x, c)
      let d = c.reg()
      c.ops.push(IScale(k, a, d))
      d
    }
    Assoc(x, y, z) => {
      c.bump(3)
      let a = imp_emit(x, c)
      let b = imp_emit(y, c)
      let e = imp_emit(z, c)
      let d = c.reg()
      c.ops.push(IAssoc(a, b, e, d))
      d
    }
    Tr(x) => {
      c.branches.push(
        "trace: branch on a.wrap ⇒ cyclic index (i+j)%n vs diagonal index i",
      )
      let a = imp_emit(x, c)
      let d = c.reg()
      c.ops.push(ITr(a, d))
      d
    }
    Wt(x) => {
      c.branches.push(
        "weight: branch on a.wrap ⇒ sum over all grades vs diagonal projection",
      )
      let a = imp_emit(x, c)
      let d = c.reg()
      c.ops.push(IWt(a, d))
      d
    }
    Qso(x) => {
      c.bump(3)
      let a = imp_emit(x, c)
      let d = c.reg()
      c.ops.push(IQso(a, d))
      d
    }
    Seq(x, y) => {
      let a = imp_emit(x, c)
      c.ops.push(ISeq(a))
      imp_emit(y, c)
    }
    Sum(xs) =>
      if xs.length() == 0 {
        let d = c.reg()
        c.ops.push(ILit(0.0, d))
        d
      } else {
        let mut acc = imp_emit(xs[0], c)
        for i in 1..<xs.length() {
          let b = imp_emit(xs[i], c)
          let d = c.reg()
          c.ops.push(IAdd(acc, b, d))
          acc = d
        }
        acc
      }
    Ret(x) => imp_emit(x, c)
  }
}

///|
/// Imp 直譯器：語意 = 「向量長度 n 的迴圈 + 張量索引」。
pub fn run_imp(p : ImpProg, alg : Alg) -> Array[Double] {
  let n = alg.n()
  let regs = Array::makei(p.regs + 1, fn(_) { Array::make(n, 0.0) })
  let mut out = Array::make(n, 0.0)
  for op in p.ops {
    match op {
      ILoad(d, i) => regs[d] = Individual::pure(n, i).x
      ILit(x, d) => {
        let v = Array::make(n, 0.0)
        v[0] = x
        regs[d] = v
      }
      IAdd(a, b, d) =>
        regs[d] = Array::makei(n, fn(i) { regs[a][i] + regs[b][i] })
      IMul(a, b, d) => regs[d] = alg.mul(regs[a], regs[b])
      INeg(a, d) => regs[d] = Array::makei(n, fn(i) { -regs[a][i] })
      IScale(k, a, d) => regs[d] = Array::makei(n, fn(i) { k * regs[a][i] })
      IComm(a, b, d) => regs[d] = alg.commutator(regs[a], regs[b])
      IAssoc(a, b, e, d) =>
        regs[d] = alg.assoc_defect(regs[a], regs[b], regs[e])
      ITr(a, d) => {
        let v = Array::make(n, 0.0)
        v[0] = alg.trace(regs[a])
        regs[d] = v
      }
      IWt(a, d) => {
        let v = Array::make(n, 0.0)
        v[0] = wt_of(alg, regs[a])
        regs[d] = v
      }
      IQso(a, d) => regs[d] = QSO::from_alg(alg).apply(regs[a])
      ISeq(_) => ()
      IRet(a) => out = regs[a]
    }
  }
  out
}

///|
/// 印出「迴圈 + 分支 + 張量」偽碼（目標語言中立，可直接對映到 MoonBit/JS/C）。
pub fn print_loops(p : ImpProg) -> String {
  let lines : Array[String] = []
  lines.push("n := a.n()")
  for r in 0..<p.regs {
    lines.push("v" + r.to_string() + " := zeros(n)")
  }
  for op in p.ops {
    lines.push(imp_line(op))
  }
  lines.join("\n")
}

///|
fn imp_line(op : Imp) -> String {
  match op {
    ILoad(d, i) =>
      "for k in 0..<n { v" +
      d.to_string() +
      "[k] := if k == " +
      i.to_string() +
      " { 1.0 } else { 0.0 } }            // basis vector e" +
      i.to_string()
    ILit(x, d) =>
      "for k in 0..<n { v" +
      d.to_string() +
      "[k] := if k == 0 { " +
      x.to_string() +
      " } else { 0.0 } }"
    IAdd(a, b, d) =>
      "for k in 0..<n { v" +
      d.to_string() +
      "[k] := v" +
      a.to_string() +
      "[k] + v" +
      b.to_string() +
      "[k] }"
    IMul(a, b, d) =>
      "for i,j in n×n { k := (i+j) % n; v" +
      d.to_string() +
      "[k] += a.flat[i*n+j] * v" +
      a.to_string() +
      "[i] * v" +
      b.to_string() +
      "[j] }   // rank-2 tensor contraction"
    IComm(a, b, d) =>
      "for i,j in n×n { k := (i+j) % n; d := a.coef(i,j) - a.coef(j,i); " +
      "if d != 0 { v" +
      d.to_string() +
      "[k] += d * v" +
      a.to_string() +
      "[i] * v" +
      b.to_string() +
      "[j] } }   // branch: only non-commuting pairs contribute"
    INeg(a, d) =>
      "for k in 0..<n { v" +
      d.to_string() +
      "[k] := -v" +
      a.to_string() +
      "[k] }"
    IScale(c, a, d) =>
      "for k in 0..<n { v" +
      d.to_string() +
      "[k] := " +
      c.to_string() +
      " * v" +
      a.to_string() +
      "[k] }"
    IAssoc(a, b, e, d) =>
      "for i,j,l in n×n×n { v" +
      d.to_string() +
      "[(i+j+l)%n] += assoc_coef(i,j,l) * v" +
      a.to_string() +
      "[i]*v" +
      b.to_string() +
      "[j]*v" +
      e.to_string() +
      "[l] }   // rank-3 tensor contraction"
    ITr(a, d) =>
      "t := 0.0; for k in 0..<n { t += v" +
      a.to_string() +
      "[k] * a.trace_w[k] }; v" +
      d.to_string() +
      "[0] := t   // branch: wrap vs diagonal"
    IWt(a, d) =>
      "w := 0.0; for k in 0..<n { w += v" +
      a.to_string() +
      "[k] * a.deg[k] }; v" +
      d.to_string() +
      "[0] := w   // branch: wrap vs diagonal"
    IQso(a, d) =>
      "for i,j in n×n { for k in n { v" +
      d.to_string() +
      "[k] += qso_p[i][j][k] * v" +
      a.to_string() +
      "[i] * v" +
      a.to_string() +
      "[j] } }   // rank-3 stochastic quadratic map"
    ISeq(a) =>
      "// dead result: v" + a.to_string() + " is computed and discarded"
    IRet(a) => "return v" + a.to_string()
  }
}

///|
/// 舊的 `LoopForm` 介面保留（包裝 Imp），供 CLI 與相容性使用。
pub(all) struct LoopForm {
  code : String
  rank : Int32
  shape : Array[Int32]
  branches : Array[String]
}

///|
pub fn LoopForm::show(self : LoopForm) -> String {
  let sh : Array[String] = []
  for d in self.shape {
    sh.push(d.to_string())
  }
  "rank=" +
  self.rank.to_string() +
  " shape=[" +
  sh.join("x") +
  "] branches=" +
  self.branches.length().to_string() +
  "\n" +
  self.code
}

///|
/// 高級 IR → 迴圈形式（含分支報告與張量階數）。
pub fn to_loop(_name : String, ir : Ir) -> LoopForm {
  let p = to_imp(ir)
  {
    code: print_loops(p),
    rank: p.rank,
    shape: Array::makei(p.rank, fn(_) { 4 }),
    branches: p.branches,
  }
}

///| ---- 3. 型別可轉 ----

///|
/// 中端型別：每個 `Ir` 節點的推導型別（供 `to_moonbit` 產生正確簽名、
/// 供型別檢查器驗證「純量不能當向量用」）。
#derive(Debug, Eq)
pub(all) enum DozType {
  TUnit
  TScalar
  TVec
  TMat
  TTensor(Int32)
  TFn
}

///|
pub fn DozType::show(self : DozType) -> String {
  match self {
    TUnit => "Unit"
    TScalar => "Double"
    TVec => "Array[Double]"
    TMat => "Array[Array[Double]]"
    TTensor(r) => "Tensor\{r}[Double]"
    TFn => "(Alg, Array[Double]) -> Array[Double]"
  }
}

///|
/// 型別推導（中端的型別檢查器）。
pub fn type_of(ir : Ir) -> DozType {
  match ir {
    Load(_) => TVec
    Lit(_) => TScalar
    Add(x, y) | Mul(x, y) | Comm(x, y) => join_ty(type_of(x), type_of(y))
    Assoc(x, y, z) => join_ty(join_ty(type_of(x), type_of(y)), type_of(z))
    Neg(x) | Tr(x) | Wt(x) | Qso(x) => {
      let _ = x
      TVec
    }
    Scale(_, _) => TVec
    Seq(x, y) => {
      let _ = x
      type_of(y)
    }
    Sum(xs) =>
      if xs.length() == 0 {
        TScalar
      } else {
        let mut t = type_of(xs[0])
        for i in 1..<xs.length() {
          t = join_ty(t, type_of(xs[i]))
        }
        t
      }
    Ret(x) => type_of(x)
  }
}

///|
/// 型別合流：純量與向量相加會自動廣播（type-convertible 的核心規則）。
pub fn join_ty(a : DozType, b : DozType) -> DozType {
  match (a, b) {
    (TScalar, TScalar) => TScalar
    (TScalar, TVec) | (TVec, TScalar) => TVec
    (TMat, TVec) | (TVec, TMat) => TMat
    (TTensor(r), TVec) | (TVec, TTensor(r)) => TTensor(r)
    (TTensor(r), TTensor(s)) => TTensor(if r > s { r } else { s })
    (TMat, TMat) => TMat
    (TVec, TVec) => TVec
    (TUnit, x) | (x, TUnit) => x
    (TFn, _) => TFn
    (_, TFn) => TFn
    (TScalar, TMat) | (TMat, TScalar) => TMat
    (TScalar, TTensor(r)) | (TTensor(r), TScalar) => TTensor(r)
    (TMat, TTensor(r)) | (TTensor(r), TMat) =>
      TTensor(if r > 2 { r } else { 2 })
  }
}

///|
/// 型別檢查：回傳 (是否良型, 診斷)。純量 × 向量是允許的（自動廣播），
/// 但 `Unit` 出現在乘法中則報錯。
pub fn type_check(ir : Ir) -> (Bool, Array[String]) {
  let errs : Array[String] = []
  let _ty = tc_walk(ir, errs)
  (errs.length() == 0, errs)
}

///|
fn tc_walk(ir : Ir, errs : Array[String]) -> DozType {
  match ir {
    Mul(x, y) => {
      let a = tc_walk(x, errs)
      let b = tc_walk(y, errs)
      if a == TUnit || b == TUnit {
        errs.push("Mul: Unit operand is not a ring element")
      }
      TVec
    }
    Assoc(x, y, z) => {
      let _ = tc_walk(x, errs)
      let _ = tc_walk(y, errs)
      let _ = tc_walk(z, errs)
      TVec
    }
    Sum(xs) => {
      let mut t = TUnit
      for x in xs {
        t = join_ty(t, tc_walk(x, errs))
      }
      t
    }
    other => {
      for x in children(other) {
        let _ = tc_walk(x, errs)
      }
      type_of(other)
    }
  }
}

///|
fn children(ir : Ir) -> Array[Ir] {
  match ir {
    Load(_) | Lit(_) => []
    Add(x, y) | Mul(x, y) | Comm(x, y) | Seq(x, y) => [x, y]
    Neg(x) | Scale(_, x) | Tr(x) | Wt(x) | Qso(x) | Ret(x) => [x]
    Assoc(x, y, z) => [x, y, z]
    Sum(xs) => xs
  }
}

///| ---- 4. 普適性特徵（universal form） ----

///|
/// 與後端無關的規範形式：3 地址碼 + 明確的「效果分類」。
/// 任何後端（MoonBit / 解釋器 / 未來的 LLVM 或 GPU）都能從這個形式再降級。
pub(all) struct UniversalForm {
  /// 純函式化後的節點序列：`(暫存器, 操作, 運算元)`。
  nodes : Array[(String, String, Array[String])]
  /// 效果的普適性描述（pure / read / alloc）。
  effects : Array[String]
  /// 後端無關的契約（給 `moon prove` 或 CI 用）。
  contracts : Array[String]
}

///|
pub fn UniversalForm::show(self : UniversalForm) -> String {
  let lines : Array[String] = []
  for (d, op, args) in self.nodes {
    lines.push("\{d} = \{op}(\{args.join(", ")})")
  }
  lines.join("\n")
}

///|
priv struct Uni {
  nodes : Array[(String, String, Array[String])]
  mut k : Int32
}

///|
fn Uni::emit(self : Uni, op : String, args : Array[String]) -> String {
  self.k = self.k + 1
  let d = "u" + self.k.to_string()
  self.nodes.push((d, op, args))
  d
}

///|
pub fn to_universal(ir : Ir) -> UniversalForm {
  let u : Uni = { nodes: [], k: 0, }
  let root = uni_emit(ir, u)
  let effects : Array[String] = [
    "pure: " + root + " depends only on (Alg, e_i) — no global state",
    "read: Alg.flat / Alg.deg / Alg.trace_w",
    "alloc: O(n) per node, no aliasing of caller data",
  ]
  {
    nodes: u.nodes,
    effects,
    contracts: [
      "∀x: type_of(x) ∈ {Double, Array[Double], Tensor_r}", "comm(x,x) = 0  (mid-end algebraic identity)",
      "seq(a,b) ⇒ a is dead unless it allocates effects",
    ],
  }
}

///|
fn uni_emit(ir : Ir, u : Uni) -> String {
  match ir {
    Load(i) => u.emit("load", ["e" + i.to_string()])
    Lit(x) => u.emit("lit", [x.to_string()])
    Add(x, y) => uni_bin(u, "add", x, y)
    Mul(x, y) => uni_bin(u, "mul", x, y)
    Comm(x, y) => uni_bin(u, "comm", x, y)
    Neg(x) => {
      let a = uni_emit(x, u)
      u.emit("neg", [a])
    }
    Scale(c, x) => {
      let a = uni_emit(x, u)
      u.emit("scale", [c.to_string(), a])
    }
    Assoc(x, y, z) => {
      let a = uni_emit(x, u)
      let b = uni_emit(y, u)
      let c = uni_emit(z, u)
      u.emit("assoc", [a, b, c])
    }
    Tr(x) => {
      let a = uni_emit(x, u)
      u.emit("trace", [a])
    }
    Wt(x) => {
      let a = uni_emit(x, u)
      u.emit("weight", [a])
    }
    Qso(x) => {
      let a = uni_emit(x, u)
      u.emit("qso", [a])
    }
    Seq(x, y) => {
      let _ = uni_emit(x, u)
      uni_emit(y, u)
    }
    Sum(xs) =>
      if xs.length() == 0 {
        u.emit("lit", ["0"])
      } else {
        let mut acc = uni_emit(xs[0], u)
        for i in 1..<xs.length() {
          let b = uni_emit(xs[i], u)
          acc = u.emit("add", [acc, b])
        }
        acc
      }
    Ret(x) => uni_emit(x, u)
  }
}

///|
fn uni_bin(u : Uni, op : String, x : Ir, y : Ir) -> String {
  let a = uni_emit(x, u)
  let b = uni_emit(y, u)
  u.emit(op, [a, b])
}

///| ---- 5. 管線與等價性驗證 ----

///|
/// 完整中端管線的階段（可逐一報告）。
pub fn midend_pipeline() -> Array[String] {
  [
    "1 lex       : String → Array[Token]（位置＋診斷）", "2 parse     : Token → Ast（優先級爬升、[x,y] 糖）",
    "3 lower     : Ast → Ir（高級 IR，語意保留）", "4 typecheck : Ir → DozType（純量/向量/張量合流）",
    "5 moonbit   : Ir → MoonBit 源碼（SSA 語句式）", "6 loops     : Ir → 迴圈/分支/張量（imperative 偽碼）",
    "7 cast      : 表示互轉（lossless/lossy 標註）", "8 universal : Ir → 普適特徵（後端無關三地址碼＋契約）",
    "9 codegen   : Program（三地址碼）→ 常數摺疊/CSE/死碼",
  ]
}

///|
/// 一次跑完整條管線：回傳每一階段的可讀輸出（即 CLI 與 CI 的快照內容）。
pub fn run_pipeline(src : String) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  let (ast, diags) = parse(src)
  out.push(("1 lexers", "\{lex(src).0.length()} tokens"))
  out.push(("2 ast", ast.show()))
  let dtext : Array[String] = []
  for d in diags {
    dtext.push(d.show())
  }
  out.push(
    (
      "3 diagnostics",
      if dtext.length() == 0 {
        "none"
      } else {
        dtext.join("\n")
      },
    ),
  )
  let ir = ir_of(ast)
  out.push(("4 ir", ir.show()))
  out.push(("5 type", type_of(ir).show()))
  let mb = to_moonbit_full("doz_\{"gen"}", ir)
  out.push(("6 moonbit", mb.src))
  let lp = to_loop("doz_loop", ir)
  out.push(("7 loops", lp.show()))
  let uf = to_universal(ir)
  out.push(("8 universal", uf.show()))
  let (prog, _, _) = compile(src)
  let clean = clean_program(prog)
  out.push(
    (
      "9 codegen",
      "regs=\{prog.reg_count} cse=\{prog.cse_hits} folded=\{prog.folded} dead=\{prog.dead_ops} clean=\{clean.ops.length()}",
    ),
  )
  out
}

///|
/// 取出 AST 的高級 IR（供管線與外部工具使用）。
pub fn ir_of(ast : Ast) -> Ir {
  build_ir_public(ast)
}

///|
/// 等價性驗證（中端）：高級 IR 的三種落地方式 —— AST 直譯、Imp（迴圈/張量）
/// 直譯、三地址碼直譯 —— 必須給出同一個向量。
pub fn verify_midend(src : String, alg : Alg) -> (Bool, Array[String]) {
  let notes : Array[String] = []
  let (ast, _) = parse(src)
  let ir = ir_of(ast)
  let direct = expr_of_ir(ir).eval(alg).value
  let imp = to_imp(ir)
  let from_loops = run_imp(imp, alg)
  let (prog, _, _) = compile(src)
  let from_codegen = run_program(prog, alg)
  let cmp = fn(x : Array[Double], y : Array[Double]) {
    if x.length() != y.length() {
      false
    } else {
      let mut ok = true
      for i in 0..<x.length() {
        if !approx(x[i], y[i], eps=1.0e-9) {
          ok = false
        }
      }
      ok
    }
  }
  let ok1 = cmp(direct, from_loops)
  let ok2 = cmp(direct, from_codegen)
  notes.push(
    "AST-eval ≡ Imp(loops/tensors): " + (if ok1 { "ok" } else { "MISMATCH" }),
  )
  notes.push(
    "AST-eval ≡ three-address: " + (if ok2 { "ok" } else { "MISMATCH" }),
  )
  notes.push(
    "imp stats: regs=" +
    imp.regs.to_string() +
    " rank=" +
    imp.rank.to_string() +
    " branches=" +
    imp.branches.length().to_string(),
  )
  (ok1 && ok2, notes)
}

///|
/// 等價性驗證：三條路徑（AST 直譯 / 三地址碼直譯 / 型別推導）必須一致。
pub fn verify_equivalence(src : String, alg : Alg) -> (Bool, Array[String]) {
  let notes : Array[String] = []
  let (ast, _) = parse(src)
  let ir = ir_of(ast)
  let direct = expr_of_ir(ir).eval(alg).value
  let (prog, _, _) = compile(src)
  let ran = run_program(prog, alg)
  let mut same = direct.length() == ran.length()
  for i in 0..<direct.length() {
    if !approx(direct[i], ran[i], eps=1.0e-9) {
      same = false
    }
  }
  if same {
    notes.push("AST-eval ≡ three-address execution")
  } else {
    notes.push("MISMATCH between AST-eval and three-address execution")
  }
  let (ok_ty, errs) = type_check(ir)
  if ok_ty {
    notes.push("type check passed: \{type_of(ir).show()}")
  } else {
    for e in errs {
      notes.push("type error: " + e)
    }
  }
  let uf = to_universal(ir)
  notes.push(
    "universal form has \{uf.nodes.length()} nodes, effects=\{uf.effects.length()}",
  )
  let (mid_ok, mid_notes) = verify_midend(src, alg)
  notes.push_iter(mid_notes.iter())
  (same && ok_ty && mid_ok, notes)
}

///|
/// 高級 IR → eDSL 表達式（用於「轉譯回語意層」再求值，交叉驗證中端）。
pub fn expr_of_ir(ir : Ir) -> Expr {
  match ir {
    Load(i) => EBase(i)
    Lit(x) => EConst(x)
    Add(x, y) => EAdd(expr_of_ir(x), expr_of_ir(y))
    Mul(x, y) => EMul(expr_of_ir(x), expr_of_ir(y))
    Neg(x) => ENeg(expr_of_ir(x))
    Scale(c, x) => EScale(c, expr_of_ir(x))
    Comm(x, y) => ECommutator(expr_of_ir(x), expr_of_ir(y))
    Assoc(x, y, z) => EAssociator(expr_of_ir(x), expr_of_ir(y), expr_of_ir(z))
    Tr(x) => ETraceOf(expr_of_ir(x))
    Wt(x) => EWeightOf(expr_of_ir(x))
    Qso(x) => EApply(EBase(0), expr_of_ir(x))
    Seq(_, b) => expr_of_ir(b)
    Sum(xs) => {
      let ys : Array[Expr] = []
      for x in xs {
        ys.push(expr_of_ir(x))
      }
      ESum(ys)
    }
    Ret(x) => expr_of_ir(x)
  }
}

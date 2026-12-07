///|
/// genalg CLI：一次跑完「公理 → 定理 → 語法 → 演算法 → 前端編譯」全鏈路，
/// 輸出可審計的報告（純文字，便於 diff 與 CI 快照）。
///
/// 用法：
///   moon run cmd/main              # 完整報告
///   moon run cmd/main -- axioms    # 只跑公理審計
///   moon run cmd/main -- theorems  # 只跑定理帳本
///   moon run cmd/main -- syntax    # 只列 74 種語法
///   moon run cmd/main -- algos     # 只跑演算法
///   moon run cmd/main -- compile   # 前端 demo
fn main {
  let args = @env.args()
  let mode = if args.length() > 1 { args[1] } else { "all" }
  let want = fn(name : String) { mode == "all" || mode == name }
  println("# Doz — hereditary genetic algebra eDSL")
  println(
    "moonc v1.0.0-rc2+ca74ebe6d / moon 0.1.20261207 / preferred_target=wasm\n",
  )
  if want("axioms") {
    section_axioms()
  }
  if want("theorems") {
    section_theorems()
  }
  if want("syntax") {
    section_syntax()
  }
  if want("algos") {
    section_algorithms()
  }
  if want("compile") {
    section_compiler()
    section_edsl()
  }
  if want("midend") {
    section_midend()
  }
  if want("debt") {
    section_debt()
  }
  println(
    "\n# done · all sections are reproducible (deterministic seeds, no external I/O)",
  )
}

///|
fn section_axioms() -> Unit {
  println("## 1. 公理審計（8 條：4 全域 + 4 局部）")
  for a in @doz.global_axioms() {
    let ok = (a.check)()
    let scope = match a.scope {
      @doz.Global => "global"
      @doz.Local => "local "
    }
    println("  \{scope} \{a.name}: \{if ok { "HOLD" } else { "VIOLATED" }}")
    println("        ⊢ \{a.statement}")
  }
  let (ok, msg) = @doz.axiom_compatibility()
  println("  ⇒ compatible=\{ok} · \{msg}\n")
}

///|
fn section_theorems() -> Unit {
  println("## 2. 定理帳本（結構路徑 + 計算路徑）")
  let ts = @doz.discover_theorems()
  for t in ts {
    let mark = if t.ok() { "✓" } else { "·" }
    println("  \{mark} \{t.id} [\{t.status.tag()}] \{t.topic}")
    println("      ⊢ \{t.statement}")
    let mut passed = 0
    for (_, b) in t.evidence {
      if b {
        passed = passed + 1
      }
    }
    println(
      "      evidence: \{passed}/\{t.evidence.length()} checks via \{t.route.tag()}",
    )
  }
  println("")
}

///|
fn section_syntax() -> Unit {
  println("## 3. 語法目錄（74 種：60 代數原生 + 14 硬體適配）")
  let (n, fams) = @doz.catalog_summary()
  println("  total=\{n}")
  for f in fams {
    println("    \{f.0}: \{f.1}")
  }
  for s in @doz.syntax_catalog() {
    println("  \{s.show()}")
  }
  println("")
}

///|
fn section_algorithms() -> Unit {
  println("## 4. 演算法目錄（定理 → 語法 → 演算法）")
  let (n, probs) = @doz.algorithm_audit()
  for a in @doz.algorithm_catalog() {
    println("  \{a.show()}")
    println("      note: \{a.note}")
    println("      run : \{(a.run)()}")
  }
  println("  audit: \{n} algorithms, \{probs.length()} problems\n")
}

///|
fn section_compiler() -> Unit {
  println(
    "## 5. 前端：lexer → parser → AST → IR → 低階碼（去重/減債/清死碼）",
  )
  let src = "tau((e0*e1) - (e1*e0)) + (e0*e1) + (e1*e0) + 0 + comm(e2,e2) + 3*4*0 + seq(qso(comm(e0,e1)) * 2 * (3+4), e0)"
  let (prog, ast, diags) = @doz.compile(src)
  println("  source : \{src}")
  println("  ast    : \{ast.show()}")
  println("  diags  : \{diags.length()}")
  println(
    "  h-IR   : regs=\{prog.reg_count} folded=\{prog.folded} cse_hits=\{prog.cse_hits} dead=\{prog.dead_ops}",
  )
  for op in prog.ops {
    println("     \{op.show()}")
  }
  let clean = @doz.clean_program(prog)
  let rep = @doz.debt_report(ast, prog)
  println("  debt   : \{rep.show()}")
  println("  clean  : \{clean.ops.length()} ops after dead-code elimination")
  let a = @doz.Alg::standard(4)
  println("  exec   : [\{@doz.show_vec(@doz.run_program(prog, a))}]\n")
}

///|
fn section_edsl() -> Unit {
  println("## 6. eDSL 表面語法與推導痕跡")
  let a = @doz.Alg::standard(4)
  let ex = @doz.e(0) * @doz.e(1) - @doz.e(1) * @doz.e(0)
  let v = ex.eval(a)
  println("  expr : \{ex.to_string()}")
  println("  value: [\{@doz.show_vec(v.value)}]")
  println("  trace: \{@doz.show_trace(v.trace)}")
  let axioms = @doz.EAssociator(@doz.e(0), @doz.e(1), @doz.e(2))
  let av = axioms.eval(a)
  println("  assoc: [\{@doz.show_vec(av.value)}] (non-associativity witness)")
  println(
    "  size : \{ex.size()} nodes (before simplify) → \{ex.simplify().size()} nodes (after)",
  )
}

///|
/// 中端：高級 IR → MoonBit / 迴圈分支張量 / 型別可轉 / 普適特徵 + 等價性。
fn section_midend() -> Unit {
  println("## 7. Doz 中端轉譯器（pipeline）")
  for stage in @doz.midend_pipeline() {
    println("  " + stage)
  }
  let src = "comm(e0,e1) + tau(e2*e3) + wt(e1) * 2"
  println("\n  source: " + src)
  for (stage, text) in @doz.run_pipeline(src) {
    println("\n  ── " + stage + " ──")
    for line in text.split("\n") {
      println("    " + line.to_owned().to_string())
    }
  }
  let ir = @doz.ir_of(@doz.parse(src).0)
  println("\n  ── type-convertible table ──")
  for (f, t, fid) in @doz.conversion_table() {
    println("    " + f + " → " + t + " : " + fid.tag())
  }
  println("\n  ── universal contracts ──")
  for c in @doz.to_universal(ir).contracts {
    println("    • " + c)
  }
  println("\n  ── equivalence ──")
  let (ok, notes) = @doz.verify_midend(src, @doz.Alg::standard(4))
  for n in notes {
    println("    " + n)
  }
  println("    ⇒ equivalent=" + (if ok { "true" } else { "false" }))
}

///|
/// 技術債 / 去重 / 死碼預算報告（CI 會解析這一段的數字）。
fn section_debt() -> Unit {
  println("## 8. 除錯 · 去重 · 減債 · 清死碼（預算報告）")
  let cases = [
    "tau((e0*e1) - (e1*e0)) + (e0*e1) + (e1*e0) + 0 + comm(e2,e2) + 3*4*0", "seq(qso(comm(e0,e1)) * 2 * (3+4) * (e1 + e2), e0) + sum([e0, e1, e0, e1])",
  ]
  for src in cases {
    let (prog, ast, diags) = @doz.compile(src)
    let rep = @doz.debt_report(ast, prog)
    let clean = @doz.clean_program(prog)
    println("  src   : " + src)
    println(
      "  diags : " +
      diags.length().to_string() +
      " · before: nodes=" +
      rep.nodes.to_string() +
      " regs=" +
      rep.regs.to_string() +
      " cse=" +
      rep.cse_hits.to_string() +
      " folded=" +
      rep.folded.to_string() +
      " dead=" +
      rep.dead.to_string() +
      " · after: clean=" +
      clean.ops.length().to_string() +
      " ops",
    )
    println(
      "  budget: dup=" +
      fmt3(rep.duplicate_ratio) +
      " dead_ratio=" +
      fmt3(rep.dead_ratio) +
      " score=" +
      fmt3(rep.score),
    )
  }
}

///|
fn fmt3(x : Double) -> String {
  let s = x.to_string()
  if s.length() > 6 {
    s[0:6].to_owned().to_string()
  } else {
    s
  }
}

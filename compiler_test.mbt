///|
test "frontend: lex/parse/ir/codegen" {
  // 故意寫一段「重複 + 冗餘 + 死碼」的來源
  let src = "tau((e0*e1) - (e1*e0)) + (e0*e1) + (e1*e0) + 0 + 3*4*0 + comm(e2,e2) + seq(comm(e1,e2) * 2 * (3+4) * (qso(e0) + e1), e0)"
  let (prog, ast, diags) = @doz.compile(src)
  println("ast=\{ast.show()} nodes=\{ast.size()}")
  println("diags=\{diags.length()}")
  println(
    "regs=\{prog.reg_count} folded=\{prog.folded} cse=\{prog.cse_hits} dead=\{prog.dead_ops}",
  )
  for op in prog.ops {
    println("  \{op.show()}")
  }
  let clean = @doz.clean_program(prog)
  let rep = @doz.debt_report(ast, prog)
  println("debt: \{rep.show()}")
  println("clean_ops=\{clean.ops.length()}")
  // 編譯結果與 AST 直譯一致
  let a = @doz.Alg::standard(4)
  let ran = @doz.run_program(prog, a)
  println("run=\{@doz.show_vec(ran)}")
}

///|
test "frontend: error recovery" {
  let (_, diags) = @doz.parse("e0 * (e1 + ")
  println("diags=\{diags.length()}")
  for d in diags {
    println("  \{d.show()}")
  }
  let (_, d2) = @doz.parse("e0 @ e1")
  println("lex_diags=\{d2.length()}")
  for d in d2 {
    println("  \{d.show()}")
  }
  let toks = @doz.lex("e12 + 34 * [e0,e1]")
  println("tokens=\{toks.0.length()}")
  for t in toks.0 {
    println("  \{t.show()}")
  }
}

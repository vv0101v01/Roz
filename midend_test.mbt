///|
/// 中端測試：管線、型別、迴圈/張量、普適特徵、等價性。
test "midend pipeline" {
  let src = "comm(e0,e1) + tau(e2*e3) + wt(e1) * 2"
  for (stage, text) in @doz.run_pipeline(src) {
    println("== \{stage} ==")
    println(text)
  }
}

///|
test "midend equivalence (ast ≡ imp ≡ three-address)" {
  let srcs = [
    "comm(e0,e1) + 3*4", "tau((e0*e1) - (e1*e0))", "wt(e2) + sum([e0, e1, e2])",
    "qso(e0*e1) + seq(comm(e1,e2), e0)",
  ]
  for s in srcs {
    let (ok, notes) = @doz.verify_midend(s, @doz.Alg::standard(4))
    println("src=\{s} ok=\{ok}")
    for n in notes {
      println("   \{n}")
    }
  }
}

///|
test "cast layer" {
  let a = @doz.Alg::standard(3)
  let ex = @doz.e(0) + @doz.e(1)
  let v = @doz.DozCast::to_vec(ex, a)
  println("vec=\{@doz.show_vec(v)} scalar=\{@doz.as_scalar(v)}")
  let t = @doz.as_tensor([1.0, 2.0, 3.0], [1.0, 0.0, 0.0])
  println("tensor=\{@doz.show_mat(t)}")
  println("contract=\{@doz.show_vec(@doz.contract(t, a))}")
  println("broadcast=\{@doz.show_vec(@doz.broadcast(5.0, 3))}")
  for (f, t2, fid) in @doz.conversion_table() {
    println("  \{f} → \{t2} : \{fid.tag()}")
  }
}

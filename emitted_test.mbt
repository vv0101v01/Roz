///|
/// 這個檔案裡的函式是 **Doz 中端自動產生的 MoonBit 源碼**（逐字貼回），
/// 用來證明「高級 IR → MoonBit」的輸出不只長得像程式，而是真的可編譯、
/// 且與高級 IR 的語意完全相同。
///
/// 產生指令：`moon run cmd/main -- midend`
fn doz_gen(a : @doz.Alg) -> Array[Double] {
  let v1 = @doz.bas(a, 0)
  let v2 = @doz.bas(a, 1)
  let v3 = a.commutator(v1, v2)
  let v4 = @doz.bas(a, 2)
  let v5 = @doz.bas(a, 3)
  let v6 = a.mul(v4, v5)
  let v7 = @doz.lit(a, a.trace(v6))
  let v8 = @doz.vadd(v3, v7)
  let v9 = @doz.bas(a, 1)
  let v10 = @doz.lit(a, @doz.wt_of(a, v9))
  let v11 = @doz.lit(a, 2.0)
  let v12 = a.mul(v10, v11)
  let v13 = @doz.vadd(v8, v12)
  v13
}

///|
test "emitted MoonBit == high-level IR semantics" {
  let src = "comm(e0,e1) + tau(e2*e3) + wt(e1) * 2"
  let (ast, diags) = @doz.parse(src)
  assert_eq(diags.length(), 0)
  let ir = @doz.ir_of(ast)
  let a = @doz.Alg::standard(4)
  let expected = @doz.expr_of_ir(ir).eval(a).value
  let got = doz_gen(a)
  assert_eq(got.length(), expected.length())
  let mut close = true
  for i in 0..<got.length() {
    if !@doz.approx(got[i], expected[i], eps=1.0e-12) {
      close = false
    }
  }
  assert_true(close)
  // 交叉驗證：Imp（迴圈/張量）也必須一致
  let (mid_ok, _) = @doz.verify_midend(src, a)
  assert_true(mid_ok)
}

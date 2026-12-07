///|
test "edsl eval + trace" {
  let a = @doz.Alg::standard(4)
  let ex = @doz.e(0) * @doz.e(1) - @doz.e(1) * @doz.e(0)
  let v = ex.eval(a)
  println("expr=\{ex.to_string()}")
  println("val=\{@doz.show_vec(v.value)}")
  println("trace=\{@doz.show_trace(v.trace)}")
  let s = ex.simplify()
  println("simplified=\{s.to_string()} size=\{s.size()}")
  let assoc = @doz.EAssociator(@doz.e(0), @doz.e(1), @doz.e(2))
  let va = assoc.eval(a)
  println("assoc=\{@doz.show_vec(va.value)} n=\{@doz.norm2(va.value)}")
}

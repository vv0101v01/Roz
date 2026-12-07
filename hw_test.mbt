///|
test "catalog" {
  let (n, fams) = @doz.catalog_summary()
  println("total=\{n}")
  for f in fams {
    println("  \{f.0}: \{f.1}")
  }
  println("native=\{@doz.syntax_for_backend(@doz.Native).length()}")
  println("js=\{@doz.syntax_for_backend(@doz.Js).length()}")
}

///|
test "simd kernels" {
  let x = [1.0, 2.0, 3.0, 4.0, 5.0]
  let y = [0.5, 0.5, 0.5, 0.5, 0.5]
  println(
    "dot_unrolled2=\{@doz.dot_unrolled2(x, y)} dot_blocked=\{@doz.dot_blocked(x, y)} comp=\{@doz.dot_compensated(x, y)}",
  )
  println(
    "kahan=\{@doz.kahan_sum(x)} pairwise=\{@doz.pairwise_sum(x)} unroll4=\{@doz.sum_unrolled4(x)}",
  )
  println(
    "max=\{@doz.max_reduce(x)} mask=\{@doz.show_mask(@doz.ge_mask(x, 3.0))}",
  )
  let g = @doz.gs_simd([[1.0, 1.0, 0.0], [1.0, 0.0, 1.0]])
  println("gs=\{@doz.show_mat(g)}")
  println("bench=\{@doz.show_bench(@doz.bench_dot(8))}")
  println("softmax=\{@doz.show_vec(@doz.softmax_stable([1.0, 2.0, 3.0]))}")
  println("conv=\{@doz.show_vec(@doz.conv1d([1.0, 1.0], [1.0, 2.0, 1.0]))}")
  println(
    "jacobi=\{@doz.show_vec(@doz.jacobi_eigenvalues([[2.0, 1.0], [1.0, 2.0]]))}",
  )
  println("det=\{@doz.det([[1.0, 2.0], [3.0, 4.0]])}")
  let c = @doz.cholesky([[4.0, 2.0], [2.0, 3.0]])
  println("chol=\{@doz.show_mat(c)}")
  let cm = @doz.companion([-2.0, 1.0]) // x - 2
  println("companion=\{@doz.show_mat(cm)} det=\{@doz.det(cm)}")
  println("newton=\{@doz.newton_root([-2.0, 1.0], 0.0)}")
  let rs = @doz.training_roots([-2.0, 1.0])
  println("roots=\{@doz.show_complexes(rs)}")
}

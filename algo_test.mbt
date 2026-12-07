///|
test "algorithms" {
  let (n, probs) = @doz.algorithm_audit()
  println("algorithms=\{n} problems=\{probs.length()}")
  for p in probs {
    println("  \{p}")
  }
  for a in @doz.algorithm_catalog() {
    println("\{a.show()}")
    println("  → \{(a.run)()}")
  }
}

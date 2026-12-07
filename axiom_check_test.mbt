///|
test "axioms audit" {
  let v = @doz.audit_axioms()
  for a in @doz.global_axioms() {
    println("\{a.name}: \{if (a.check)() { "OK" } else { "FAIL" }}")
  }
  println("violations=\{v.length()}")
  let (ok, msg) = @doz.axiom_compatibility()
  println("compat=\{ok} \{msg}")
}

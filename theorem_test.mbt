///|
test "theorem ledger" {
  let ts = @doz.discover_theorems()
  let mut fails = 0
  for t in ts {
    if !t.ok() && t.status != @doz.Conjecture {
      fails = fails + 1
      println("FAILED \{t.id} \{t.topic}")
      for (l, b) in t.evidence {
        if !b {
          println("   ✗ \{l}")
        }
      }
    }
  }
  println("theorems=\{ts.length()} failures=\{fails}")
}

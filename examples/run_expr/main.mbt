///|
/// `run_expr` — 把 Doz 原始碼當成命令列輸入，一路跑到「向量」輸出。
///
/// ```bash
/// moon run examples/run_expr -- "comm(e0,e1) + tau(e2*e3)"
/// ```
/// 這是「Doz 封裝成函式庫」的最小可執行範例：外部程式不需要知道
/// lexer/parser/IR 的存在，只要呼叫 `doz_eval` 這一個入口。
fn main {
  let argv = @env.args()
  let src = if argv.length() > 1 {
    argv[1]
  } else {
    "comm(e0,e1) + tau(e2*e3) + wt(e1) * 2"
  }
  let n = 4
  let a = @doz.Alg::standard(n)
  println("src   : " + src)
  let (ok, vec, notes) = @doz.doz_eval(src, a)
  println("ok    : " + (if ok { "true" } else { "false" }))
  println("result: [" + @doz.show_vec(vec) + "]")
  for note in notes {
    println("  · " + note)
  }
  // 同一條式子也可以直接轉成 MoonBit 源碼（中端）
  let ir = @doz.ir_of(@doz.parse(src).0)
  println("-- emitted MoonBit --")
  println(@doz.to_moonbit_full("doz_generated", ir).src)
}

///|
/// 共用工具：`Verbose` 是「可觀測性」載體，所有代數操作回傳
/// `(值, 痕跡)`；痕跡用以在 eDSL 中印出每一步推導，並供定理引擎檢查
/// 「這一步用了哪條公理」。
#derive(Debug)
pub(all) struct Verbose[A] {
  value : A
  trace : Array[String]
}

///|
pub fn[A] verbose(value : A) -> Verbose[A] {
  { value, trace: [], }
}

///|
pub fn[A] with_trace(value : A, trace : Array[String]) -> Verbose[A] {
  { value, trace, }
}

///|
pub fn[A, B] lift(v : A, t : Verbose[B]) -> Verbose[A] {
  { value: v, trace: t.trace, }
}

///|
pub fn[A] map_verbose(self : Verbose[A], f : (A) -> A) -> Verbose[A] {
  { value: f(self.value), trace: self.trace, }
}

///|
pub fn[A, B] combine_verbose(
  a : Verbose[A],
  b : Verbose[B],
  msg : String,
) -> Verbose[Unit] {
  let t : Array[String] = []
  t.push_iter(a.trace.iter())
  t.push_iter(b.trace.iter())
  t.push(msg)
  { value: (), trace: t, }
}

///|
/// 全域單調計數器：提供確定性的命名（避免 hash 亂序造成不可重現輸出）。
priv struct Counter {
  mut n : Int32
}

///|
let counter : Counter = { n: 0, }

///|
pub fn fresh_name(prefix : String) -> String {
  counter.n = counter.n + 1
  "\{prefix}#\{counter.n}"
}

///|
/// 數值夾擠，用於機率與權重正規化。
pub fn clamp01(x : Double) -> Double {
  if x.is_nan() {
    0.0
  } else if x < 0.0 {
    0.0
  } else if x > 1.0 {
    1.0
  } else {
    x
  }
}

///|
/// 近似相等（定理驗證用；容差吸收浮點誤差）。
pub fn approx(a : Double, b : Double, eps~ : Double = 1.0e-9) -> Bool {
  (a - b).abs() <= eps
}

///|
/// 以 `Show` 呈型別，`trace` 以 `;` 串接成單行，便於 snapshot 測試。
pub fn show_trace(trace : Array[String]) -> String {
  trace.join("; ")
}

///|
/// 數值陣列的緊湊字串化（避免依賴 `Show for Array[Double]` 的格式）。
pub fn show_vec(x : ArrayView[Double]) -> String {
  let parts : Array[String] = []
  for v in x {
    let s = v.to_string()
    // 只保留 6 位有效數字，讓輸出穩定可讀
    let t = if s.length() > 9 { s[0:9].to_owned() } else { s }
    parts.push(t)
  }
  parts.join(", ")
}

///|
/// 整數陣列的顯示（SIMD 遮罩結果）。
pub fn show_mask(x : Array[Int32]) -> String {
  let parts : Array[String] = []
  for v in x {
    parts.push(v.to_string())
  }
  "[" + parts.join(", ") + "]"
}

///|
/// 矩陣的顯示（固定 6 位有效數字）。
pub fn show_mat(m : Array[Array[Double]]) -> String {
  let rows : Array[String] = []
  for r in m {
    rows.push(show_vec(r))
  }
  "[" + rows.join("; ") + "]"
}

///|
/// 三個內積結果的顯示。
pub fn show_bench(t : (Double, Double, Double)) -> String {
  "(" + t.0.to_string() + ", " + t.1.to_string() + ", " + t.2.to_string() + ")"
}

///|
/// 複數陣列的顯示。
pub fn show_complexes(xs : Array[Complex]) -> String {
  let parts : Array[String] = []
  for z in xs {
    parts.push(Show::to_string(z))
  }
  "[" + parts.join(", ") + "]"
}

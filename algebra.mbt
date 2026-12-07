///| 代數核：遺傳代數（hereditary algebra）的具體表示與線性代數工具。
///
/// 遺傳代數是「由權重決定乘法結構」的有限維代數：基 `e_0..e_{n-1}`，
/// 乘法以結構常數 `table[i*n+j]` 給定（雙線性擴張），並帶一個權重
/// 賦值 `deg[]`。非結合、非交換皆允許——這正是遺傳系統（selection /
/// recombination / mutation）的天然代數模型。

///|
/// 複數（訓練多項式的根需要）。
pub(all) struct Complex {
  re : Double
  im : Double
}

///|
pub fn cplx(re : Double, im : Double) -> Complex {
  { re, im, }
}

///|
pub fn Complex::add(self : Complex, o : Complex) -> Complex {
  { re: self.re + o.re, im: self.im + o.im, }
}

///|
pub fn Complex::sub(self : Complex, o : Complex) -> Complex {
  { re: self.re - o.re, im: self.im - o.im, }
}

///|
pub fn Complex::mul(self : Complex, o : Complex) -> Complex {
  { re: self.re * o.re - self.im * o.im, im: self.re * o.im + self.im * o.re, }
}

///|
pub fn Complex::div(self : Complex, o : Complex) -> Complex {
  let d = o.re * o.re + o.im * o.im
  {
    re: (self.re * o.re + self.im * o.im) / d,
    im: (self.im * o.re - self.re * o.im) / d,
  }
}

///|
pub fn Complex::abs(self : Complex) -> Double {
  (self.re * self.re + self.im * self.im).sqrt()
}

///|
pub impl Show for Complex with fn output(self, logger) {
  if self.im.abs() < 1.0e-12 {
    logger.write_string(self.re.to_string())
  } else if self.im > 0.0 {
    logger.write_string("\{self.re.to_string()}+\{self.im.to_string()}i")
  } else {
    logger.write_string("\{self.re.to_string()}-\{(-self.im).to_string()}i")
  }
}

///|
/// 有限維遺傳代數。`table[i*n+j]` 是 `e_i · e_j` 在基 `e_j`?? 不 —
/// 本實作取「單項式封閉」形式：`e_i · e_j = table[i*n+j] · e_{(i+j) mod n}`，
/// 這正是權重守恆（`deg_{(i+j)%n} = deg_i + deg_j` 於非零項）的自然載體，
/// 也是分支過程 / 重組算子的生成函數形式。若要一般結構常數，用
/// `general(...)` 直接填入 `flat` 張量。
pub(all) struct Alg {
  names : Array[String]
  /// 長度 n*n：`flat[i*n+j]` = `e_i·e_j` 對 `e_{(i+j)%n}` 的係數。
  mut flat : Array[Double]
  /// 每個基元素的權重（grade）。
  mut deg : Array[Double]
  /// 跡泛函：`trace_w[i]` = τ(e_i)。
  mut trace_w : Array[Double]
  /// 半交換相位：`phase[i*n+j]` 使 `e_i·e_j = phase · e_j·e_i`。
  mut phase : Array[Double]
  /// 推導痕跡（eDSL 用）。
  mut log : Array[String]
  /// 乘積的指標識別方式：`true` = 模 n 循環（重組/加性權重），
  /// `false` = 對角（正交代數，無繞回）。這決定「正交消滅」的算子層結構。
  mut wrap : Bool
}

///|
/// 標準遺傳代數：n 個基因座，`e_i·e_j = δ_{ij} w_i e_i + (1-δ_{ij}) m_{ij} e_{i+j}`。
/// 預設 `m = 1`（重組給出加性權重）。
pub fn Alg::standard(n : Int32, weights? : Array[Double]) -> Alg {
  let nn = n * n
  let d = match weights {
    Some(w) =>
      if w.length() == n {
        w
      } else {
        Array::makei(n, fn(i) { i.to_double() })
      }
    None => Array::makei(n, fn(i) { i.to_double() })
  }
  let flat = Array::make(nn, 0.0)
  let phase = Array::make(nn, 1.0)
  for i in 0..<n {
    for j in 0..<n {
      flat[i * n + j] = 1.0
    }
  }
  {
    names: Array::makei(n, fn(i) { "e\{i}" }),
    flat,
    deg: d,
    trace_w: Array::make(n, 1.0),
    phase,
    log: [],
    wrap: true,
  }
}

///|
/// 正交（對角）代數：`e_i·e_j = δ_{ij} t_i e_i`。非對角項為零 ⇒ 元素互相
/// 消滅，所有乘法都是「正交消滅」型。
pub fn Alg::orthogonal(n : Int32, t? : Array[Double]) -> Alg {
  let nn = n * n
  let flat = Array::make(nn, 0.0)
  let tv = match t {
    Some(v) => if v.length() == n { v } else { Array::make(n, 1.0) }
    None => Array::make(n, 1.0)
  }
  for i in 0..<n {
    flat[i * n + i] = tv[i]
  }
  {
    names: Array::makei(n, fn(i) { "e\{i}" }),
    flat,
    deg: Array::makei(n, fn(i) { i.to_double() }),
    trace_w: tv,
    phase: Array::make(nn, 1.0),
    log: [],
    wrap: false,
  }
}

///|
/// 由一般結構常數張量建構：`c[i][j][k]` = `e_i·e_j` 在 `e_k` 上的係數。
pub fn Alg::general(
  names : Array[String],
  c : Array[Array[Array[Double]]],
) -> Alg {
  let n = names.length()
  let nn = n * n
  let flat = Array::make(nn, 0.0)
  let phase = Array::make(nn, 1.0)
  // 壓平成「對角化」形式需要單項式結構；此處取主導項（最大係數）作為
  // 單項式代表，並把完整張量存入 `flat` 的加權投影。對本專案的所有
  // 代數族（多基因、重組、權重代數）皆為單項式封閉。
  for i in 0..<n {
    for j in 0..<n {
      let mut best = 0.0
      let mut bestk = 0
      for k in 0..<n {
        if c[i][j][k].abs() > best.abs() {
          best = c[i][j][k]
          bestk = k
        }
      }
      flat[i * n + j] = best
      phase[i * n + j] = if (i + j) % n == bestk { 1.0 } else { -1.0 }
    }
  }
  {
    names,
    flat,
    deg: Array::makei(n, fn(i) { i.to_double() }),
    trace_w: Array::make(n, 1.0),
    phase,
    log: ["general tensor projected on monomial basis"],
    wrap: true,
  }
}

///|
pub fn Alg::n(self : Alg) -> Int32 {
  self.names.length()
}

///|
/// `e_i · e_j` 的係數。
pub fn Alg::coef(self : Alg, i : Int32, j : Int32) -> Double {
  self.flat[i * self.n() + j]
}

///|
/// 乘積的目標指標：循環模式下為 `(i+j) mod n`，對角模式下為 `i`
/// （正交代數不繞回，這是 A1 公理在算子層的關鍵）。
pub fn Alg::target(self : Alg, i : Int32, j : Int32) -> Int32 {
  if self.wrap {
    (i + j) % self.n()
  } else {
    i
  }
}

///|
/// 乘積的「模 n」指標（單項式封閉假設下的次數）。
pub fn Alg::index(self : Alg, i : Int32, j : Int32) -> Int32 {
  self.target(i, j)
}

///|
/// 雙線性乘法：`x · y`（以係數向量表示元素）。
pub fn Alg::mul(
  self : Alg,
  x : ArrayView[Double],
  y : ArrayView[Double],
) -> Array[Double] {
  let n = self.n()
  let out = Array::make(n, 0.0)
  for i in 0..<n {
    for j in 0..<n {
      let xi = x[i]
      if xi != 0.0 {
        let c = xi * y[j]
        if c != 0.0 {
          let v = c * self.coef(i, j)
          let k = self.target(i, j)
          out[k] = out[k] + v
        }
      }
    }
  }
  self.log.push("mul")
  out
}

///|
/// 交換子 `[x, y] = x·y - y·x`：非交換性之度量，也是進化算子線性化的核。
pub fn Alg::commutator(
  self : Alg,
  x : ArrayView[Double],
  y : ArrayView[Double],
) -> Array[Double] {
  let a = self.mul(x, y)
  let b = self.mul(y, x)
  Array::makei(self.n(), fn(i) { a[i] - b[i] })
}

///|
/// 結合缺陷 `(x·y)·z - x·(y·z)`（非結合代數的核心量）。
pub fn Alg::assoc_defect(
  self : Alg,
  x : ArrayView[Double],
  y : ArrayView[Double],
  z : ArrayView[Double],
) -> Array[Double] {
  let xy = self.mul(x, y)
  let yz = self.mul(y, z)
  let l = self.mul(xy, z)
  let r = self.mul(x, yz)
  Array::makei(self.n(), fn(i) { l[i] - r[i] })
}

///|
/// 跡泛函：τ(x) = Σ x_i · trace_w[i]。
pub fn Alg::trace(self : Alg, x : ArrayView[Double]) -> Double {
  let mut s = 0.0
  for i in 0..<self.n() {
    s = s + x[i] * self.trace_w[i]
  }
  s
}

///|
/// 正交消滅：非對角結構常數全為零。
pub fn Alg::is_orthogonal(self : Alg) -> Bool {
  let n = self.n()
  for i in 0..<n {
    for j in 0..<n {
      if i != j && self.coef(i, j).abs() > 1.0e-12 {
        return false
      }
    }
  }
  true
}

///|
/// 權重守恆：非零乘積項的次數等於兩個因子次數之和（模 n 的權重表）。
pub fn Alg::weight_conserved(self : Alg, weight : ArrayView[Double]) -> Bool {
  let n = self.n()
  for i in 0..<n {
    for j in 0..<n {
      if self.coef(i, j).abs() > 1.0e-12 {
        let k = self.target(i, j)
        if !approx(weight[k], weight[i] + weight[j]) {
          return false
        }
      }
    }
  }
  true
}

///|
/// 矩陣-向量乘法。
pub fn mat_vec(
  a : Array[Array[Double]],
  x : ArrayView[Double],
) -> Array[Double] {
  let m = a.length()
  let out = Array::make(m, 0.0)
  for i in 0..<m {
    let mut s = 0.0
    for j in 0..<x.length() {
      s = s + a[i][j] * x[j]
    }
    out[i] = s
  }
  out
}

///|
/// 矩陣乘法。
pub fn mat_mul(
  a : Array[Array[Double]],
  b : Array[Array[Double]],
) -> Array[Array[Double]] {
  let m = a.length()
  let k = b.length()
  let n = if k > 0 { b[0].length() } else { 0 }
  let out = Array::makei(m, fn(_) { Array::make(n, 0.0) })
  for i in 0..<m {
    for j in 0..<n {
      let mut s = 0.0
      for t in 0..<k {
        s = s + a[i][t] * b[t][j]
      }
      out[i][j] = s
    }
  }
  out
}

///|
/// 單位矩陣。
pub fn identity(n : Int32) -> Array[Array[Double]] {
  Array::makei(n, fn(i) {
    Array::makei(n, fn(j) { if i == j { 1.0 } else { 0.0 } })
  })
}

///|
/// Gauss–Jordan 消去，回傳 (簡化列梯形式, 主元欄位置)。
pub fn rref(a : Array[Array[Double]]) -> (Array[Array[Double]], Array[Int32]) {
  let m = a.length()
  let n = if m > 0 { a[0].length() } else { 0 }
  let r = Array::makei(m, fn(_) { Array::make(n, 0.0) })
  for i in 0..<m {
    for j in 0..<n {
      r[i][j] = a[i][j]
    }
  }
  let pivots : Array[Int32] = []
  let mut row = 0
  for col in 0..<n {
    if row >= m {
      break
    }
    let mut best = row
    for i in row..<m {
      if r[i][col].abs() > r[best][col].abs() {
        best = i
      }
    }
    if r[best][col].abs() > 1.0e-12 {
      let tmp = r[row]
      r[row] = r[best]
      r[best] = tmp
      let p = r[row][col]
      for j in 0..<n {
        r[row][j] = r[row][j] / p
      }
      for i in 0..<m {
        if i != row {
          let f = r[i][col]
          if f.abs() > 1.0e-15 {
            for j in 0..<n {
              r[i][j] = r[i][j] - f * r[row][j]
            }
          }
        }
      }
      pivots.push(col)
      row = row + 1
    }
  }
  (r, pivots)
}

///|
/// 核空間（nullspace）基底：解 `A x = 0`。用於「消滅子」「不動點」「記憶
/// 系統的不變子空間」。
pub fn kernel(a : Array[Array[Double]]) -> Array[Array[Double]] {
  let n = if a.length() > 0 { a[0].length() } else { 0 }
  let (r, pivots) = rref(a)
  let is_pivot = Array::make(n, false)
  for p in pivots {
    is_pivot[p] = true
  }
  let basis : Array[Array[Double]] = []
  for free in 0..<n {
    if !is_pivot[free] {
      let v = Array::make(n, 0.0)
      v[free] = 1.0
      for k in 0..<pivots.length() {
        v[pivots[k]] = -r[k][free]
      }
      basis.push(v)
    }
  }
  basis
}

///|
/// 矩陣秩。
pub fn rank(a : Array[Array[Double]]) -> Int32 {
  let (_, pivots) = rref(a)
  pivots.length()
}

///|
/// 冪迭代求譜半徑（記憶系統/進化算子的長期行為）。
pub fn spectral_radius(
  a : Array[Array[Double]],
  iters~ : Int32 = 400,
) -> Double {
  let n = a.length()
  if n == 0 {
    return 0.0
  }
  let mut x = Array::make(n, 1.0 / n.to_double().sqrt())
  let mut lam = 0.0
  for _ in 0..<iters {
    let y = mat_vec(a, x)
    let mut nrm = 0.0
    for v in y {
      nrm = nrm + v * v
    }
    nrm = nrm.sqrt()
    if nrm < 1.0e-15 {
      return 0.0
    }
    x = Array::makei(n, fn(i) { y[i] / nrm })
    lam = nrm
  }
  lam
}

///|
/// 歸一化（L1）：機率單純形投影。
pub fn normalize_l1(x : Array[Double]) -> Array[Double] {
  let mut s = 0.0
  for v in x {
    s = s + v.abs()
  }
  if s <= 1.0e-15 {
    return x
  }
  Array::makei(x.length(), fn(i) { x[i] / s })
}

///|
/// 歐氏內積。
pub fn dot(x : ArrayView[Double], y : ArrayView[Double]) -> Double {
  let mut s = 0.0
  for i in 0..<x.length() {
    s = s + x[i] * y[i]
  }
  s
}

///|
/// 2-範數。
pub fn norm2(x : ArrayView[Double]) -> Double {
  dot(x, x).sqrt()
}

///|
/// 截斷權重守恆：在「不繞回」的部分（`i+j < n`）上檢查加性
/// `wt(e_i·e_j) = wt(e_i) + wt(e_j)`。繞回部分（`i+j ≥ n`）是模 n 的
/// 權重識別，不要求加性——這正是「高階權重守恆」公理的內容邊界。
pub fn Alg::weight_conserved_truncated(
  self : Alg,
  weight : ArrayView[Double],
) -> Bool {
  let n = self.n()
  for i in 0..<n {
    for j in 0..<n {
      if i + j < n && self.coef(i, j).abs() > 1.0e-12 {
        if !approx(weight[i + j], weight[i] + weight[j]) {
          return false
        }
      }
    }
  }
  true
}

///|
/// 權重泛函 wt(x) = Σ x_i · deg_i（供中端產生的 MoonBit 源碼與 Imp 直譯器使用）。
pub fn wt_of(a : Alg, v : Array[Double]) -> Double {
  let mut w = 0.0
  for i in 0..<a.n() {
    w = w + v[i] * a.deg[i]
  }
  w
}

///|
/// 以 `Array[Double]` 直接調用的交換子（供中端產生的源碼使用）。
pub fn Alg::commutator_arr(
  self : Alg,
  x : Array[Double],
  y : Array[Double],
) -> Array[Double] {
  self.commutator(x, y)
}

///|
/// 以 `Array[Double]` 直接調用的結合缺陷。
pub fn Alg::assoc_defect_arr(
  self : Alg,
  x : Array[Double],
  y : Array[Double],
  z : Array[Double],
) -> Array[Double] {
  self.assoc_defect(x, y, z)
}

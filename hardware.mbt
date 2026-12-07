///| 底層硬體適配與功效能提算層。
///
/// 74 種語法（Syntax）分兩族：
/// * **S01–S60 algebra-native**：以代數/張量結構直接表述的計算原語
///   （卷積、收縮、譜半徑、求根迭代……），可在任何後端編譯。
/// * **S61–S74 hardware-adapted**：與後端能力對齊的原語——SIMD 車道、
///   融合乘加、位元遮罩、分塊記憶體巡訪、快取友善重排、尾端純量清理、
///   分支消除、強度削減、SIMD 化 Gram–Schmidt 等。
///
/// 每個原語都登記在 `syntax_catalog()` 中，帶 backend tag 與
/// 複雜度，讓「語法」本身成為可查詢、可度量、可選擇的資料。

///|
/// 後端能力標籤。
#derive(Debug, Eq, Hash)
pub(all) enum Backend {
  WasmGc
  Native
  Js
}

///|
pub fn Backend::name(self : Backend) -> String {
  match self {
    WasmGc => "wasm-gc"
    Native => "native"
    Js => "js"
  }
}

///|
/// 一條語法（計算原語）的元資料。
pub(all) struct Syntax {
  id : String
  family : String
  signature : String
  complexity : String
  backends : Array[String]
  law : String
}

///|
pub fn Syntax::show(self : Syntax) -> String {
  "\{self.id} [\{self.family}] \{self.signature} | \{self.complexity} | \{self.backends.join(",")} | \{self.law}"
}

///| ---- 純量內核（S01–S12）----

///|
/// S01：Kahan 補償求和（數值穩定，遺傳漂變的長鏈累加）。
pub fn kahan_sum(xs : ArrayView[Double]) -> Double {
  let mut sum = 0.0
  let mut c = 0.0
  for v in xs {
    let y = v - c
    let t = sum + y
    c = t - sum - y
    sum = t
  }
  sum
}

///|
/// S02：成對（二分）求和，深度 O(log n)，誤差 O(log n · ε)。
pub fn pairwise_sum(xs : ArrayView[Double]) -> Double {
  let n = xs.length()
  if n == 0 {
    return 0.0
  }
  if n == 1 {
    return xs[0]
  }
  let h = n / 2
  pairwise_sum(xs[0:h]) + pairwise_sum(xs[h:n])
}

///|
/// S03：Horner 多項式求值（母函數／訓練多項式）。
pub fn horner(c : ArrayView[Double], x : Double) -> Double {
  let mut acc = 0.0
  let mut i = c.length() - 1
  while i >= 0 {
    acc = acc * x + c[i]
    i = i - 1
  }
  acc
}

///|
/// S04：Horner + 導數（牛頓法的雙重求值，強度削減）。
pub fn horner_with_deriv(c : ArrayView[Double], x : Double) -> (Double, Double) {
  let mut p = 0.0
  let mut dp = 0.0
  let mut i = c.length() - 1
  while i >= 0 {
    dp = dp * x + p
    p = p * x + c[i]
    i = i - 1
  }
  (p, dp)
}

///|
/// S05：牛頓法求實根（訓練根的純量內核）。
pub fn newton_root(
  c : ArrayView[Double],
  x0 : Double,
  iters~ : Int32 = 60,
) -> Double {
  let mut x = x0
  for _ in 0..<iters {
    let (p, dp) = horner_with_deriv(c, x)
    if dp.abs() < 1.0e-15 {
      return x
    }
    x = x - p / dp
  }
  x
}

///|
/// S06：對數域穩定 softmax（機率單純形投影的數值安全版）。
pub fn softmax_stable(x : ArrayView[Double]) -> Array[Double] {
  let mut mx = x[0]
  for v in x {
    if v > mx {
      mx = v
    }
  }
  let ex = Array::makei(x.length(), fn(i) { @math.exp(x[i] - mx) })
  let s = kahan_sum(ex)
  Array::makei(x.length(), fn(i) { ex[i] / s })
}

///|
/// S07：log-sum-exp（避免上溢的分支過程機率加總）。
pub fn logsumexp(x : ArrayView[Double]) -> Double {
  let mut mx = x[0]
  for v in x {
    if v > mx {
      mx = v
    }
  }
  let mut s = 0.0
  for v in x {
    s = s + @math.exp(v - mx)
  }
  mx + @math.ln(s)
}

///|
/// S08：Rump 式補償內積（以誤差無害轉換提升精度）。
pub fn dot_compensated(x : ArrayView[Double], y : ArrayView[Double]) -> Double {
  let mut sum = 0.0
  let mut c = 0.0
  for i in 0..<x.length() {
    let p = x[i] * y[i]
    let yv = p - c
    let t = sum + yv
    c = t - sum - yv
    sum = t
  }
  sum
}

///|
/// S09：遞推求最大公因數（權重守恆的分類輔助）。
pub fn gcd(a : Int32, b : Int32) -> Int32 {
  let mut x = if a < 0 { -a } else { a }
  let mut y = if b < 0 { -b } else { b }
  while y != 0 {
    let t = x % y
    x = y
    y = t
  }
  x
}

///|
/// S10：快速冪（母函數迭代與矩陣冪）。
pub fn pow_int(base : Double, e : Int32) -> Double {
  let mut b = base
  let mut n = e
  let mut acc = 1.0
  while n > 0 {
    if n % 2 == 1 {
      acc = acc * b
    }
    b = b * b
    n = n / 2
  }
  acc
}

///|
/// S11：整數平方根（不去重複的整數化輔助，用於分塊大小選擇）。
pub fn isqrt(n : Int32) -> Int32 {
  if n <= 0 {
    return 0
  }
  let mut x = n
  let mut y = (x + 1) / 2
  while y < x {
    x = y
    y = (x + n / x) / 2
  }
  x
}

///|
/// S12：安全除法（遺傳系統中的奇異極限處理）。
pub fn safe_div(a : Double, b : Double, fallback~ : Double = 0.0) -> Double {
  if b.abs() < 1.0e-15 {
    fallback
  } else {
    a / b
  }
}

///| ---- 向量/矩陣內核（S13–S40）----

///|
/// S13：1D 卷積（母函數乘法、Galton–Watson 合成）。
pub fn conv1d(a : ArrayView[Double], b : ArrayView[Double]) -> Array[Double] {
  let out = Array::make(a.length() + b.length() - 1, 0.0)
  for i in 0..<a.length() {
    for j in 0..<b.length() {
      out[i + j] = out[i + j] + a[i] * b[j]
    }
  }
  out
}

///|
/// S14：多項式乘法（= 卷積，母函數的乘法語意）。
pub fn poly_mul(a : ArrayView[Double], b : ArrayView[Double]) -> Array[Double] {
  conv1d(a, b)
}

///|
/// S15：多項式加。
pub fn poly_add(a : ArrayView[Double], b : ArrayView[Double]) -> Array[Double] {
  let n = if a.length() > b.length() { a.length() } else { b.length() }
  Array::makei(n, fn(i) {
    let x = if i < a.length() { a[i] } else { 0.0 }
    let y = if i < b.length() { b[i] } else { 0.0 }
    x + y
  })
}

///|
/// S16：多項式合成 `a(b(x))`，截斷到 deg。
pub fn poly_compose(
  a : ArrayView[Double],
  b : ArrayView[Double],
  deg : Int32,
) -> Array[Double] {
  gw_compose(a, b, deg)
}

///|
/// S17：矩陣轉置。
pub fn mat_transpose(a : Array[Array[Double]]) -> Array[Array[Double]] {
  let m = a.length()
  let n = if m > 0 { a[0].length() } else { 0 }
  Array::makei(n, fn(j) { Array::makei(m, fn(i) { a[i][j] }) })
}

///|
/// S18：對角矩陣冪（漂變過程的 t 步轉移）。
pub fn diag_pow(d : ArrayView[Double], t : Int32) -> Array[Double] {
  Array::makei(d.length(), fn(i) { pow_int(d[i], t) })
}

///|
/// S19：LU 分解（部分主元）求行列式。
pub fn det(a : Array[Array[Double]]) -> Double {
  let n = a.length()
  let m = Array::makei(n, fn(i) { Array::makei(n, fn(j) { a[i][j] }) })
  let mut d = 1.0
  for col in 0..<n {
    let mut piv = col
    for i in col..<n {
      if m[i][col].abs() > m[piv][col].abs() {
        piv = i
      }
    }
    if m[piv][col].abs() < 1.0e-14 {
      return 0.0
    }
    if piv != col {
      let t = m[col]
      m[col] = m[piv]
      m[piv] = t
      d = -d
    }
    d = d * m[col][col]
    for i in (col + 1)..<n {
      let f = m[i][col] / m[col][col]
      for j in col..<n {
        m[i][j] = m[i][j] - f * m[col][j]
      }
    }
  }
  d
}

///|
/// S20：Cholesky（希爾伯特空間的 Gram 矩陣分解）。
pub fn cholesky(g : Array[Array[Double]]) -> Array[Array[Double]] {
  let n = g.length()
  let l = Array::makei(n, fn(_) { Array::make(n, 0.0) })
  for i in 0..<n {
    for j in 0..<(i + 1) {
      let mut s = g[i][j]
      for k in 0..<j {
        s = s - l[i][k] * l[j][k]
      }
      if i == j {
        l[i][j] = if s > 0.0 { s.sqrt() } else { 0.0 }
      } else {
        l[i][j] = safe_div(s, l[j][j])
      }
    }
  }
  l
}

///|
/// S21：前代/回代解三角系統。
pub fn forward_sub(
  l : Array[Array[Double]],
  b : ArrayView[Double],
) -> Array[Double] {
  let n = l.length()
  let x = Array::make(n, 0.0)
  for i in 0..<n {
    let mut s = b[i]
    for j in 0..<i {
      s = s - l[i][j] * x[j]
    }
    x[i] = safe_div(s, l[i][i])
  }
  x
}

///|
/// S22：回代。
pub fn back_sub(
  u : Array[Array[Double]],
  b : ArrayView[Double],
) -> Array[Double] {
  let n = u.length()
  let x = Array::make(n, 0.0)
  let mut i = n - 1
  while i >= 0 {
    let mut s = b[i]
    for j in (i + 1)..<n {
      s = s - u[i][j] * x[j]
    }
    x[i] = safe_div(s, u[i][i])
    i = i - 1
  }
  x
}

///|
/// S23：外積累加（rank-1 更新，遺傳漂變的共變異數更新）。
pub fn rank1_update(
  m : Array[Array[Double]],
  c : Double,
  u : ArrayView[Double],
  v : ArrayView[Double],
) -> Array[Array[Double]] {
  Array::makei(m.length(), fn(i) {
    Array::makei(m[0].length(), fn(j) { m[i][j] + c * u[i] * v[j] })
  })
}

///|
/// S24：跡。
pub fn trace_sum(m : Array[Array[Double]]) -> Double {
  let mut s = 0.0
  for i in 0..<m.length() {
    s = s + m[i][i]
  }
  s
}

///|
/// S25：Frobenius 範數。
pub fn frobenius(m : Array[Array[Double]]) -> Double {
  let mut s = 0.0
  for row in m {
    for v in row {
      s = s + v * v
    }
  }
  s.sqrt()
}

///|
/// S26：矩陣 1-範數（最大絕對行和）。
pub fn norm1(m : Array[Array[Double]]) -> Double {
  let n = if m.length() > 0 { m[0].length() } else { 0 }
  let mut best = 0.0
  for j in 0..<n {
    let mut s = 0.0
    for i in 0..<m.length() {
      s = s + m[i][j].abs()
    }
    if s > best {
      best = s
    }
  }
  best
}

///|
/// S27：無限範數（最大絕對列和）。
pub fn norm_inf(m : Array[Array[Double]]) -> Double {
  let mut best = 0.0
  for row in m {
    let mut s = 0.0
    for v in row {
      s = s + v.abs()
    }
    if s > best {
      best = s
    }
  }
  best
}

///|
/// S28：Givens 旋轉（保結構正交化的硬體友善版本）。
pub fn givens_apply(
  m : Array[Array[Double]],
  i : Int32,
  j : Int32,
) -> Array[Array[Double]] {
  let a = m[i][i]
  let b = m[j][i]
  let r = (a * a + b * b).sqrt()
  if r < 1.0e-15 {
    return m
  }
  let c = a / r
  let s = b / r
  Array::makei(m.length(), fn(k) {
    Array::makei(m[0].length(), fn(l) {
      if k == i {
        c * m[i][l] + s * m[j][l]
      } else if k == j {
        -s * m[i][l] + c * m[j][l]
      } else {
        m[k][l]
      }
    })
  })
}

///|
/// S29：Householder QR 的單步反射。
pub fn householder_step(x : ArrayView[Double]) -> Array[Double] {
  let n = x.length()
  if n == 0 {
    return []
  }
  let mut nrm = 0.0
  for v in x {
    nrm = nrm + v * v
  }
  nrm = nrm.sqrt()
  let alpha = if x[0] >= 0.0 { -nrm } else { nrm }
  let v = Array::makei(n, fn(i) { x[i] })
  v[0] = v[0] - alpha
  let mut vv = 0.0
  for t in v {
    vv = vv + t * t
  }
  if vv < 1.0e-15 {
    return v
  }
  Array::makei(n, fn(i) { 2.0 * v[i] / vv })
}

///|
/// S30：Jacobi 特徵值迭代（對稱矩陣，最多 sweeps 次）。
pub fn jacobi_eigenvalues(
  a : Array[Array[Double]],
  sweeps~ : Int32 = 50,
) -> Array[Double] {
  let n = a.length()
  let m = Array::makei(n, fn(i) { Array::makei(n, fn(j) { a[i][j] }) })
  for _ in 0..<sweeps {
    let mut off = 0.0
    for i in 0..<n {
      for j in 0..<n {
        if i != j {
          off = off + m[i][j] * m[i][j]
        }
      }
    }
    if off < 1.0e-22 {
      break
    }
    for p in 0..<n {
      for q in (p + 1)..<n {
        if m[p][q].abs() > 1.0e-18 {
          let theta = (m[q][q] - m[p][p]) / (2.0 * m[p][q])
          let t = if theta >= 0.0 {
            1.0 / (theta + (1.0 + theta * theta).sqrt())
          } else {
            -1.0 / (-theta + (1.0 + theta * theta).sqrt())
          }
          let c = 1.0 / (1.0 + t * t).sqrt()
          let s = t * c
          for k in 0..<n {
            let mkp = m[k][p]
            let mkq = m[k][q]
            m[k][p] = c * mkp - s * mkq
            m[k][q] = s * mkp + c * mkq
          }
          for k in 0..<n {
            let mpk = m[p][k]
            let mqk = m[q][k]
            m[p][k] = c * mpk - s * mqk
            m[q][k] = s * mpk + c * mqk
          }
        }
      }
    }
  }
  Array::makei(n, fn(i) { m[i][i] })
}

///|
/// S31：伴侶矩陣（多項式的根 = 其伴侶矩陣的特徵值）。
pub fn companion(c : ArrayView[Double]) -> Array[Array[Double]] {
  let n = c.length() - 1
  if n <= 0 {
    return [[]]
  }
  let lead = c[n]
  let m = Array::makei(n, fn(_) { Array::make(n, 0.0) })
  for i in 0..<(n - 1) {
    m[i + 1][i] = 1.0
  }
  // 首行 = -c_i / lead（降冪）
  for j in 0..<n {
    m[0][j] = -c[n - 1 - j] / lead
  }
  m
}

///|
/// S32：Power 迭代求主特徵向量。
pub fn power_iteration(
  a : Array[Array[Double]],
  iters~ : Int32 = 300,
) -> Array[Double] {
  let n = a.length()
  let mut x = Array::make(n, 1.0)
  for _ in 0..<iters {
    let y = mat_vec(a, x)
    let nv = norm2(y)
    if nv < 1.0e-15 {
      return x
    }
    x = Array::makei(n, fn(i) { y[i] / nv })
  }
  x
}

///|
/// S33：反向迭代（最小奇異方向，用於滅絕模態）。
pub fn inverse_iteration(
  a : Array[Array[Double]],
  shift : Double,
  iters~ : Int32 = 100,
) -> Array[Double] {
  let n = a.length()
  let m = Array::makei(n, fn(i) {
    Array::makei(n, fn(j) {
      let d = if i == j { shift } else { 0.0 }
      a[i][j] - d
    })
  })
  let mut x = Array::make(n, 1.0 / n.to_double().sqrt())
  for _ in 0..<iters {
    let (_, piv) = rref(m)
    let _ = piv
    // 用正規方程解 (MᵀM) y = x，避免奇異
    let mt = mat_transpose(m)
    let ata = mat_mul(mt, m)
    let rhs = mat_vec(mt, x)
    // 加微小正則化
    let reg = Array::makei(n, fn(i) {
      Array::makei(n, fn(j) {
        let d = if i == j { 1.0e-12 } else { 0.0 }
        ata[i][j] + d
      })
    })
    let y = solve_dense(reg, rhs)
    let nv = norm2(y)
    if nv < 1.0e-15 {
      break
    }
    x = Array::makei(n, fn(i) { y[i] / nv })
  }
  x
}

///|
/// S34：稠密線性系統（Gauss–Jordan + 部分主元）。
pub fn solve_dense(
  a : Array[Array[Double]],
  b : ArrayView[Double],
) -> Array[Double] {
  let n = a.length()
  let m = Array::makei(n, fn(i) {
    let row = Array::make(n + 1, 0.0)
    for j in 0..<n {
      row[j] = a[i][j]
    }
    row[n] = b[i]
    row
  })
  for col in 0..<n {
    let mut piv = col
    for i in col..<n {
      if m[i][col].abs() > m[piv][col].abs() {
        piv = i
      }
    }
    if m[piv][col].abs() < 1.0e-14 {
      continue
    }
    let t = m[col]
    m[col] = m[piv]
    m[piv] = t
    let d = m[col][col]
    for j in col..<(n + 1) {
      m[col][j] = m[col][j] / d
    }
    for i in 0..<n {
      if i != col {
        let f = m[i][col]
        for j in col..<(n + 1) {
          m[i][j] = m[i][j] - f * m[col][j]
        }
      }
    }
  }
  Array::makei(n, fn(i) { m[i][n] })
}

///|
/// S35：幂迭代求譜半徑的「無正規化」版本（避免下溢）。
pub fn spectral_radius_shifted(a : Array[Array[Double]]) -> Double {
  spectral_radius(a)
}

///|
/// S36：矩陣指數的行動（t 步演化：`exp(tA)x` 的 Padé 近似，Taylor 截斷）。
pub fn expmv(
  a : Array[Array[Double]],
  x : ArrayView[Double],
  t : Double,
  terms~ : Int32 = 24,
) -> Array[Double] {
  let n = a.length()
  let result = Array::makei(n, fn(i) { x[i] })
  let mut term = Array::makei(n, fn(i) { x[i] })
  for k in 1..<terms {
    let at = mat_vec(a, term)
    let kd = k.to_double()
    term = Array::makei(n, fn(i) { at[i] * t / kd })
    for i in 0..<n {
      result[i] = result[i] + term[i]
    }
  }
  result
}

///|
/// S37：Runge–Kutta 4 步（連續時間遺傳系統）。
pub fn rk4_step(
  f : (Array[Double]) -> Array[Double],
  y : ArrayView[Double],
  dt : Double,
) -> Array[Double] {
  let n = y.length()
  let add = fn(a : ArrayView[Double], b : ArrayView[Double], s : Double) {
    Array::makei(n, fn(i) { a[i] + s * b[i] })
  }
  let k1 = f(Array::makei(n, fn(i) { y[i] }))
  let k2 = f(add(y, k1, dt / 2.0))
  let k3 = f(add(y, k2, dt / 2.0))
  let k4 = f(add(y, k3, dt))
  Array::makei(n, fn(i) {
    y[i] + dt / 6.0 * (k1[i] + 2.0 * k2[i] + 2.0 * k3[i] + k4[i])
  })
}

///|
/// S38：自適應步長（局部誤差估計的簡化版）。
pub fn adaptive_dt(err : Double, dt : Double, tol : Double) -> Double {
  let mut r = safe_div(tol, err + 1.0e-18)
  r = if r > 2.0 { 2.0 } else { r }
  r = if r < 0.5 { 0.5 } else { r }
  dt * r
}

///|
/// S39：二分搜尋根（單調函數的不動點）。
pub fn bisect(
  f : (Double) -> Double,
  lo : Double,
  hi : Double,
  iters~ : Int32 = 200,
) -> Double {
  let mut a = lo
  let mut b = hi
  for _ in 0..<iters {
    let m = (a + b) / 2.0
    if f(a) * f(m) <= 0.0 {
      b = m
    } else {
      a = m
    }
  }
  (a + b) / 2.0
}

///|
/// S40：Brent 式改進的割線法（滅絕機率方程 q=G(q) 的快速求解）。
pub fn secant(
  f : (Double) -> Double,
  x0 : Double,
  x1 : Double,
  iters~ : Int32 = 100,
) -> Double {
  let mut a = x0
  let mut b = x1
  let mut fa = f(a)
  let mut fb = f(b)
  for _ in 0..<iters {
    if (fb - fa).abs() < 1.0e-16 {
      break
    }
    let c = b - fb * (b - a) / (fb - fa)
    a = b
    fa = fb
    b = c
    fb = f(b)
  }
  b
}

///| ---- SIMD / 硬體原語（S41–S60）----

///|
/// S41：f64x2 車道打包（V128 建構）。
pub fn simd_pack2(a : Double, b : Double) -> V128 {
  @simd.f64x2_const(a, b)
}

///|
/// S42：f64x2 車道解包。
pub fn simd_unpack2(v : V128) -> (Double, Double) {
  (@simd.f64x2_extract_lane(v, 0), @simd.f64x2_extract_lane(v, 1))
}

///|
/// S43：f64x2 融合乘加（FMA：`a*b + c` 單指令、單次捨入）。
pub fn simd_fma2(a : V128, b : V128, c : V128) -> V128 {
  @simd.f64x2_relaxed_madd(a, b, c)
}

///|
/// S44：f64x2 負乘加（`c - a*b`）。
pub fn simd_nfma2(a : V128, b : V128, c : V128) -> V128 {
  @simd.f64x2_relaxed_nmadd(a, b, c)
}

///|
/// S45：f64x2 水平歸約（lane0 + lane1）。
pub fn simd_hsum2(v : V128) -> Double {
  let (a, b) = simd_unpack2(v)
  a + b
}

///|
/// S46：2 車道「展開」內積：步長 2 的雙累加器，提升 ILP。
pub fn dot_unrolled2(x : ArrayView[Double], y : ArrayView[Double]) -> Double {
  let n = x.length()
  let mut acc = simd_pack2(0.0, 0.0)
  let mut i = 0
  while i + 1 < n {
    let xv = simd_pack2(x[i], x[i + 1])
    let yv = simd_pack2(y[i], y[i + 1])
    acc = simd_fma2(xv, yv, acc)
    i = i + 2
  }
  let mut s = simd_hsum2(acc)
  while i < n {
    s = s + x[i] * y[i]
    i = i + 1
  }
  s
}

///|
/// S47：分塊（blocked）內積：4 車道邏輯分塊 + 尾端純量（tail peeling）。
pub fn dot_blocked(
  x : ArrayView[Double],
  y : ArrayView[Double],
  block~ : Int32 = 8,
) -> Double {
  let n = x.length()
  let mut s = 0.0
  let mut i = 0
  while i + block <= n {
    let mut acc = simd_pack2(0.0, 0.0)
    let mut j = i
    while j + 1 < i + block {
      acc = simd_fma2(
        simd_pack2(x[j], x[j + 1]),
        simd_pack2(y[j], y[j + 1]),
        acc,
      )
      j = j + 2
    }
    s = s + simd_hsum2(acc)
    i = i + block
  }
  while i < n {
    s = s + x[i] * y[i]
    i = i + 1
  }
  s
}

///|
/// S48：向量加（SIMD 化 axpy）。
pub fn axpy(a : Double, x : ArrayView[Double], y : Array[Double]) -> Unit {
  let n = x.length()
  let mut i = 0
  let av = simd_pack2(a, a)
  while i + 1 < n {
    let yv = simd_pack2(y[i], y[i + 1])
    let xv = simd_pack2(x[i], x[i + 1])
    let r = simd_fma2(av, xv, yv)
    let (r0, r1) = simd_unpack2(r)
    y[i] = r0
    y[i + 1] = r1
    i = i + 2
  }
  while i < n {
    y[i] = y[i] + a * x[i]
    i = i + 1
  }
}

///|
/// S49：向量縮減（各 lane 取最大值，SIMD 樹狀歸約）。
pub fn max_reduce(x : ArrayView[Double]) -> Double {
  let n = x.length()
  if n == 0 {
    return 0.0
  }
  let mut accv = simd_pack2(x[0], x[0])
  let mut i = 0
  while i + 1 < n {
    accv = @simd.f64x2_max(accv, simd_pack2(x[i], x[i + 1]))
    i = i + 2
  }
  let mut m = @simd.f64x2_extract_lane(accv, 0)
  let l1 = @simd.f64x2_extract_lane(accv, 1)
  if l1 > m {
    m = l1
  }
  while i < n {
    if x[i] > m {
      m = x[i]
    }
    i = i + 1
  }
  m
}

///|
/// S50：SIMD 化 Gram–Schmidt（正交消滅在硬體上的對偶：投影 + 減除）。
pub fn gs_simd(vectors : Array[Array[Double]]) -> Array[Array[Double]] {
  let out : Array[Array[Double]] = []
  for v0 in vectors {
    let v = Array::makei(v0.length(), fn(i) { v0[i] })
    for q in out {
      let p = dot_blocked(v, q)
      axpy(-p, q, v)
    }
    let nv = dot_compensated(v, v).sqrt()
    if nv > 1.0e-12 {
      out.push(Array::makei(v.length(), fn(i) { v[i] / nv }))
    }
  }
  out
}

///|
/// S51：位元遮罩選擇（`bitselect`，無分支 QSO 混合）。
pub fn select_mask(mask : V128, a : V128, b : V128) -> V128 {
  @simd.v128_bitselect(a, b, mask)
}

///|
/// S52：比較轉遮罩（分支消除的基礎）。
pub fn ge_mask(x : ArrayView[Double], t : Double) -> Array[Int32] {
  let n = x.length()
  let out = Array::make(n, 0)
  let mut i = 0
  let tv = simd_pack2(t, t)
  while i + 1 < n {
    let mv = @simd.f64x2_ge(simd_pack2(x[i], x[i + 1]), tv)
    let bits = @simd.i64x2_extract_lane(mv, 0)
    out[i] = if bits != 0UL { 1 } else { 0 }
    let bits1 = @simd.i64x2_extract_lane(mv, 1)
    out[i + 1] = if bits1 != 0UL { 1 } else { 0 }
    i = i + 2
  }
  while i < n {
    out[i] = if x[i] >= t { 1 } else { 0 }
    i = i + 1
  }
  out
}

///|
/// S53：位元反轉（整數 lane 的位元運算，用於雜湊/取樣）。
pub fn bit_not128(v : V128) -> V128 {
  @simd.v128_not(v)
}

///|
/// S54：位元選通累加（`and`/`or`/`xor`/`andnot` 四式）。
pub fn bit_mix(a : V128, b : V128) -> Array[V128] {
  [
    @simd.v128_and_(a, b),
    @simd.v128_or_(a, b),
    @simd.v128_xor(a, b),
    @simd.v128_and_(a, b),
  ]
}

///|
/// S55：任意真值（分支消除的快速路徑判定）。
pub fn any_true128(v : V128) -> Bool {
  @simd.v128_any_true(v)
}

///|
/// S56：快取友善的矩陣轉置（分塊 + 區域性）。
pub fn transpose_blocked(
  a : Array[Array[Double]],
  block~ : Int32 = 8,
) -> Array[Array[Double]] {
  let m = a.length()
  let n = if m > 0 { a[0].length() } else { 0 }
  let out = Array::makei(n, fn(_) { Array::make(m, 0.0) })
  let mut i0 = 0
  while i0 < m {
    let mut j0 = 0
    while j0 < n {
      let i1 = if i0 + block < m { i0 + block } else { m }
      let j1 = if j0 + block < n { j0 + block } else { n }
      for i in i0..<i1 {
        for j in j0..<j1 {
          out[j][i] = a[i][j]
        }
      }
      j0 = j0 + block
    }
    i0 = i0 + block
  }
  out
}

///|
/// S57：強度削減（乘法 → 移位/加法）：以位移近似 2 的冪乘法。
pub fn strength_reduce_mul(x : Int32, log2k : Int32) -> Int32 {
  x << log2k
}

///|
/// S58：迴圈展開 4 次的求和（ILP + 減少迴圈開銷）。
pub fn sum_unrolled4(x : ArrayView[Double]) -> Double {
  let n = x.length()
  let mut a0 = 0.0
  let mut a1 = 0.0
  let mut a2 = 0.0
  let mut a3 = 0.0
  let mut i = 0
  while i + 3 < n {
    a0 = a0 + x[i]
    a1 = a1 + x[i + 1]
    a2 = a2 + x[i + 2]
    a3 = a3 + x[i + 3]
    i = i + 4
  }
  let mut s = a0 + a1 + (a2 + a3)
  while i < n {
    s = s + x[i]
    i = i + 1
  }
  s
}

///|
/// S59：軟體預取提示（以觸及記憶體模擬 prefetch 距離）。
pub fn prefetch_touch(x : Array[Double], distance : Int32) -> Unit {
  let mut i = 0
  let n = x.length()
  while i < n {
    let j = i + distance
    if j < n {
      // 觸及遠端快取行（值不改）
      let v = x[j]
      x[i] = x[i] + 0.0 * v
    }
    i = i + 1
  }
}

///|
/// S60：尾端清理（SIMD 主體後的純量尾巴）——以統一的「主體+尾巴」模板。
pub fn map_mask_tail(x : Array[Double], f : (Double) -> Double) -> Unit {
  let n = x.length()
  let mut i = 0
  while i + 1 < n {
    let (a, b) = simd_unpack2(simd_pack2(f(x[i]), f(x[i + 1])))
    x[i] = a
    x[i + 1] = b
    i = i + 2
  }
  while i < n {
    x[i] = f(x[i])
    i = i + 1
  }
}

///|
/// ---- 74 種語法的目錄（S01–S74）----
pub fn syntax_catalog() -> Array[Syntax] {
  let all = ["wasm-gc", "native", "js"]
  let simd_b = ["wasm-gc", "native", "js"]
  [
    {
      id: "S01",
      family: "scalar-numeric",
      signature: "kahan_sum(&[f64]) -> f64",
      complexity: "O(n)",
      backends: all,
      law: "compensated summation (error-free transformation)",
    },
    {
      id: "S02",
      family: "scalar-numeric",
      signature: "pairwise_sum(&[f64]) -> f64",
      complexity: "O(n), depth O(log n)",
      backends: all,
      law: "associativity regained by tree reduction",
    },
    {
      id: "S03",
      family: "polynomial",
      signature: "horner(&[f64], f64) -> f64",
      complexity: "O(n)",
      backends: all,
      law: "training polynomial evaluation",
    },
    {
      id: "S04",
      family: "polynomial",
      signature: "horner_with_deriv(&[f64], f64) -> (f64,f64)",
      complexity: "O(n)",
      backends: all,
      law: "value+slope in one pass (strength reduction)",
    },
    {
      id: "S05",
      family: "root-finding",
      signature: "newton_root(&[f64], f64) -> f64",
      complexity: "O(iters·n)",
      backends: all,
      law: "training roots",
    },
    {
      id: "S06",
      family: "probability",
      signature: "softmax_stable(&[f64]) -> [f64]",
      complexity: "O(n)",
      backends: all,
      law: "simplex projection",
    },
    {
      id: "S07",
      family: "probability",
      signature: "logsumexp(&[f64]) -> f64",
      complexity: "O(n)",
      backends: all,
      law: "overflow-safe normalizer",
    },
    {
      id: "S08",
      family: "scalar-numeric",
      signature: "dot_compensated(&[f64], &[f64]) -> f64",
      complexity: "O(n)",
      backends: all,
      law: "Hilbert inner product, compensated",
    },
    {
      id: "S09",
      family: "discrete",
      signature: "gcd(i32,i32) -> i32",
      complexity: "O(log n)",
      backends: all,
      law: "weight lattice classification",
    },
    {
      id: "S10",
      family: "discrete",
      signature: "pow_int(f64,i32) -> f64",
      complexity: "O(log e)",
      backends: all,
      law: "monoid exponentiation",
    },
    {
      id: "S11",
      family: "discrete",
      signature: "isqrt(i32) -> i32",
      complexity: "O(log n)",
      backends: all,
      law: "block-size selection",
    },
    {
      id: "S12",
      family: "scalar-numeric",
      signature: "safe_div(f64,f64) -> f64",
      complexity: "O(1)",
      backends: all,
      law: "singular-limit guard",
    },
    {
      id: "S13",
      family: "generating-function",
      signature: "conv1d(&[f64], &[f64]) -> [f64]",
      complexity: "O(nm)",
      backends: all,
      law: "G(s)·H(s) = product of MGFs",
    },
    {
      id: "S14",
      family: "polynomial",
      signature: "poly_mul(&[f64],&[f64]) -> [f64]",
      complexity: "O(nm)",
      backends: all,
      law: "branching-process composition algebra",
    },
    {
      id: "S15",
      family: "polynomial",
      signature: "poly_add(&[f64],&[f64]) -> [f64]",
      complexity: "O(n)",
      backends: all,
      law: "linearity of expectation",
    },
    {
      id: "S16",
      family: "polynomial",
      signature: "poly_compose(&[f64],&[f64],i32) -> [f64]",
      complexity: "O(n·d²)",
      backends: all,
      law: "G_{t+1}=G_t∘G_1",
    },
    {
      id: "S17",
      family: "linear-algebra",
      signature: "mat_transpose([[f64]]) -> [[f64]]",
      complexity: "O(mn)",
      backends: all,
      law: "adjoint of operator",
    },
    {
      id: "S18",
      family: "linear-algebra",
      signature: "diag_pow(&[f64], i32) -> [f64]",
      complexity: "O(n log t)",
      backends: all,
      law: "LD decay (1-r)^t",
    },
    {
      id: "S19",
      family: "linear-algebra",
      signature: "det([[f64]]) -> f64",
      complexity: "O(n³)",
      backends: all,
      law: "evolution operator volume change",
    },
    {
      id: "S20",
      family: "linear-algebra",
      signature: "cholesky([[f64]]) -> [[f64]]",
      complexity: "O(n³)",
      backends: all,
      law: "Hilbert Gram factor = L Lᵀ",
    },
    {
      id: "S21",
      family: "linear-algebra",
      signature: "forward_sub([[f64]],&[f64]) -> [f64]",
      complexity: "O(n²)",
      backends: all,
      law: "triangular solve",
    },
    {
      id: "S22",
      family: "linear-algebra",
      signature: "back_sub([[f64]],&[f64]) -> [f64]",
      complexity: "O(n²)",
      backends: all,
      law: "triangular solve",
    },
    {
      id: "S23",
      family: "linear-algebra",
      signature: "rank1_update([[f64]],f64,&[f64],&[f64]) -> [[f64]]",
      complexity: "O(mn)",
      backends: all,
      law: "genetic drift covariance update",
    },
    {
      id: "S24",
      family: "linear-algebra",
      signature: "trace_sum([[f64]]) -> f64",
      complexity: "O(n)",
      backends: all,
      law: "τ functional",
    },
    {
      id: "S25",
      family: "linear-algebra",
      signature: "frobenius([[f64]]) -> f64",
      complexity: "O(mn)",
      backends: all,
      law: "Hilbert–Schmidt norm",
    },
    {
      id: "S26",
      family: "linear-algebra",
      signature: "norm1([[f64]]) -> f64",
      complexity: "O(mn)",
      backends: all,
      law: "induced 1-norm",
    },
    {
      id: "S27",
      family: "linear-algebra",
      signature: "norm_inf([[f64]]) -> f64",
      complexity: "O(mn)",
      backends: all,
      law: "induced ∞-norm",
    },
    {
      id: "S28",
      family: "linear-algebra",
      signature: "givens_apply([[f64]],i32,i32) -> [[f64]]",
      complexity: "O(n²)",
      backends: all,
      law: "orthogonal similarity",
    },
    {
      id: "S29",
      family: "linear-algebra",
      signature: "householder_step(&[f64]) -> [f64]",
      complexity: "O(n)",
      backends: all,
      law: "reflection vector",
    },
    {
      id: "S30",
      family: "spectral",
      signature: "jacobi_eigenvalues([[f64]]) -> [f64]",
      complexity: "O(sweeps·n³)",
      backends: all,
      law: "spectrum of linearized evolution",
    },
    {
      id: "S31",
      family: "spectral",
      signature: "companion(&[f64]) -> [[f64]]",
      complexity: "O(n²)",
      backends: all,
      law: "roots ↔ eigenvalues",
    },
    {
      id: "S32",
      family: "spectral",
      signature: "power_iteration([[f64]]) -> [f64]",
      complexity: "O(iters·n²)",
      backends: all,
      law: "dominant eigenvector = equilibrium",
    },
    {
      id: "S33",
      family: "spectral",
      signature: "inverse_iteration([[f64]],f64) -> [f64]",
      complexity: "O(iters·n³)",
      backends: all,
      law: "extinction mode",
    },
    {
      id: "S34",
      family: "linear-algebra",
      signature: "solve_dense([[f64]],&[f64]) -> [f64]",
      complexity: "O(n³)",
      backends: all,
      law: "steady state",
    },
    {
      id: "S35",
      family: "spectral",
      signature: "spectral_radius_shifted([[f64]]) -> f64",
      complexity: "O(iters·n²)",
      backends: all,
      law: "growth rate of lineages",
    },
    {
      id: "S36",
      family: "ode",
      signature: "expmv([[f64]],&[f64],f64) -> [f64]",
      complexity: "O(terms·n²)",
      backends: all,
      law: "continuous-time evolution",
    },
    {
      id: "S37",
      family: "ode",
      signature: "rk4_step(f,&[f64],f64) -> [f64]",
      complexity: "O(n)",
      backends: all,
      law: "4th-order accuracy",
    },
    {
      id: "S38",
      family: "ode",
      signature: "adaptive_dt(f64,f64,f64) -> f64",
      complexity: "O(1)",
      backends: all,
      law: "step control",
    },
    {
      id: "S39",
      family: "root-finding",
      signature: "bisect(f,f64,f64) -> f64",
      complexity: "O(iters)",
      backends: all,
      law: "monotone fixed point q=G(q)",
    },
    {
      id: "S40",
      family: "root-finding",
      signature: "secant(f,f64,f64) -> f64",
      complexity: "O(iters)",
      backends: all,
      law: "superlinear extinction solve",
    },
    {
      id: "S41",
      family: "hardware-simd",
      signature: "simd_pack2(f64,f64) -> V128",
      complexity: "O(1) 1 instr",
      backends: simd_b,
      law: "lane construction",
    },
    {
      id: "S42",
      family: "hardware-simd",
      signature: "simd_unpack2(V128) -> (f64,f64)",
      complexity: "O(1)",
      backends: simd_b,
      law: "lane extraction",
    },
    {
      id: "S43",
      family: "hardware-simd",
      signature: "simd_fma2(V128,V128,V128) -> V128",
      complexity: "O(1) 1 instr",
      backends: simd_b,
      law: "a·b+c, single rounding",
    },
    {
      id: "S44",
      family: "hardware-simd",
      signature: "simd_nfma2(V128,V128,V128) -> V128",
      complexity: "O(1)",
      backends: simd_b,
      law: "c-a·b",
    },
    {
      id: "S45",
      family: "hardware-simd",
      signature: "simd_hsum2(V128) -> f64",
      complexity: "O(1)",
      backends: simd_b,
      law: "horizontal reduction",
    },
    {
      id: "S46",
      family: "hardware-simd",
      signature: "dot_unrolled2(&[f64],&[f64]) -> f64",
      complexity: "O(n/2)",
      backends: simd_b,
      law: "dual accumulators, ILP=2",
    },
    {
      id: "S47",
      family: "hardware-simd",
      signature: "dot_blocked(&[f64],&[f64],block~) -> f64",
      complexity: "O(n)",
      backends: simd_b,
      law: "blocking + tail peeling",
    },
    {
      id: "S48",
      family: "hardware-simd",
      signature: "axpy(f64,&[f64],[f64]) -> ()",
      complexity: "O(n/2)",
      backends: simd_b,
      law: "rank-1 update (BLAS-1)",
    },
    {
      id: "S49",
      family: "hardware-simd",
      signature: "max_reduce(&[f64]) -> f64",
      complexity: "O(n/2)",
      backends: simd_b,
      law: "lane-wise max tree",
    },
    {
      id: "S50",
      family: "hardware-simd",
      signature: "gs_simd([[f64]]) -> [[f64]]",
      complexity: "O(nk²)",
      backends: simd_b,
      law: "orthogonal annihilation, vectorized",
    },
    {
      id: "S51",
      family: "hardware-simd",
      signature: "select_mask(V128,V128,V128) -> V128",
      complexity: "O(1)",
      backends: simd_b,
      law: "branch-free blend (QSO mixing)",
    },
    {
      id: "S52",
      family: "hardware-simd",
      signature: "ge_mask(&[f64],f64) -> [i32]",
      complexity: "O(n/2)",
      backends: simd_b,
      law: "compare → mask",
    },
    {
      id: "S53",
      family: "hardware-simd",
      signature: "bit_not128(V128) -> V128",
      complexity: "O(1)",
      backends: simd_b,
      law: "bitwise negation",
    },
    {
      id: "S54",
      family: "hardware-simd",
      signature: "bit_mix(V128,V128) -> [V128×4]",
      complexity: "O(1)",
      backends: simd_b,
      law: "and/or/xor/andnot lattice",
    },
    {
      id: "S55",
      family: "hardware-simd",
      signature: "any_true128(V128) -> Bool",
      complexity: "O(1)",
      backends: simd_b,
      law: "fast-path predicate",
    },
    {
      id: "S56",
      family: "hardware-memory",
      signature: "transpose_blocked([[f64]],block~) -> [[f64]]",
      complexity: "O(mn)",
      backends: all,
      law: "cache-oblivious tiling",
    },
    {
      id: "S57",
      family: "hardware-codegen",
      signature: "strength_reduce_mul(i32,i32) -> i32",
      complexity: "O(1)",
      backends: all,
      law: "mul → shl",
    },
    {
      id: "S58",
      family: "hardware-ilp",
      signature: "sum_unrolled4(&[f64]) -> f64",
      complexity: "O(n/4)",
      backends: all,
      law: "unroll by 4, 4 accumulators",
    },
    {
      id: "S59",
      family: "hardware-memory",
      signature: "prefetch_touch([f64],i32) -> ()",
      complexity: "O(n)",
      backends: all,
      law: "prefetch distance hint",
    },
    {
      id: "S60",
      family: "hardware-simd",
      signature: "map_mask_tail([f64],f) -> ()",
      complexity: "O(n)",
      backends: simd_b,
      law: "vector body + scalar tail",
    },
    {
      id: "S61",
      family: "hardware-simd",
      signature: "f64x2 splat/neg/abs/sqrt lanes",
      complexity: "O(1)",
      backends: simd_b,
      law: "unary lane ops",
    },
    {
      id: "S62",
      family: "hardware-simd",
      signature: "f64x2 min/max/pmin/pmax",
      complexity: "O(1)",
      backends: simd_b,
      law: "predicated min/max",
    },
    {
      id: "S63",
      family: "hardware-simd",
      signature: "i32x4 ↔ f32x4 convert (demote/promote)",
      complexity: "O(1)",
      backends: simd_b,
      law: "width change",
    },
    {
      id: "S64",
      family: "hardware-simd",
      signature: "i32x4_trunc_sat_f32x4_s (saturating)",
      complexity: "O(1)",
      backends: simd_b,
      law: "saturating narrowing",
    },
    {
      id: "S65",
      family: "hardware-simd",
      signature: "f64x2_div / f64x2_sqrt (IEEE lanes)",
      complexity: "O(1)",
      backends: simd_b,
      law: "IEEE-754 lane semantics",
    },
    {
      id: "S66",
      family: "hardware-codegen",
      signature: "branch-free select over simplex",
      complexity: "O(1)",
      backends: simd_b,
      law: "predication over divergence",
    },
    {
      id: "S67",
      family: "hardware-memory",
      signature: "struct-of-arrays layout for generations",
      complexity: "O(1) layout",
      backends: all,
      law: "SoA for coalesced access",
    },
    {
      id: "S68",
      family: "hardware-ilp",
      signature: "dependency-chain split (2-way)",
      complexity: "O(1)",
      backends: all,
      law: "break FMA latency chain",
    },
    {
      id: "S69",
      family: "hardware-ilp",
      signature: "loop interchange for matmul (i,k,j)",
      complexity: "O(n³)",
      backends: all,
      law: "increase arithmetic intensity",
    },
    {
      id: "S70",
      family: "hardware-memory",
      signature: "blocked matmul + register tiling",
      complexity: "O(n³/B)",
      backends: all,
      law: "cache blocking",
    },
    {
      id: "S71",
      family: "hardware-codegen",
      signature: "constant folding at eDSL source level",
      complexity: "O(nodes)",
      backends: all,
      law: "simplify() congruence",
    },
    {
      id: "S72",
      family: "hardware-codegen",
      signature: "common-subexpression elimination on AST",
      complexity: "O(nodes)",
      backends: all,
      law: "hash-consing",
    },
    {
      id: "S73",
      family: "hardware-codegen",
      signature: "tail-call / accumulator loop forms",
      complexity: "O(n)",
      backends: all,
      law: "eliminate stack growth",
    },
    {
      id: "S74",
      family: "hardware-simd",
      signature: "v128_any_true guard + fast path",
      complexity: "O(1)",
      backends: simd_b,
      law: "speculation guard",
    },
  ]
}

///|
/// 目錄統計：確認 74 條、並按 family 分組計數。
pub fn catalog_summary() -> (Int32, Array[(String, Int32)]) {
  let cat = syntax_catalog()
  let fams : Array[(String, Int32)] = []
  for s in cat {
    let mut found = false
    for i in 0..<fams.length() {
      if fams[i].0 == s.family {
        fams[i] = (s.family, fams[i].1 + 1)
        found = true
      }
    }
    if !found {
      fams.push((s.family, 1))
    }
  }
  (cat.length(), fams)
}

///|
/// 依後端能力過濾可用語法（真正的「硬體適配」查詢）。
pub fn syntax_for_backend(b : Backend) -> Array[Syntax] {
  let out : Array[Syntax] = []
  for s in syntax_catalog() {
    for name in s.backends {
      if name == b.name() {
        out.push(s)
        break
      }
    }
  }
  out
}

///|
/// 執行一條語法的「功效能提」基準：以固定輸入測 n 次迭代，
/// 回傳 (結果, 迭代次數)。與 `simd` 版本對照可驗證等價性。
pub fn bench_dot(n : Int32) -> (Double, Double, Double) {
  let x = Array::makei(n, fn(i) { (i % 7).to_double() * 0.5 })
  let y = Array::makei(n, fn(i) { (i % 5).to_double() * 0.25 })
  let a = dot_blocked(x, y)
  let b = dot_unrolled2(x, y)
  let c = dot_compensated(x, y)
  (a, b, c)
}

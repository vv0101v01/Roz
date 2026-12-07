///| 高階張量、超代數、希爾伯特空間與二次隨機算子（QSO）的具體模型。

///|
/// 2-張量：以 `n×n` 係數矩陣表示 `Σ c_{ij} e_i ⊗ e_j`。
pub(all) struct Tensor2 {
  n : Int32
  c : Array[Array[Double]]
  /// Z2-分次：每個基向量的奇偶性（0 偶 / 1 奇）。
  parity : Array[Int32]
}

///|
pub fn Tensor2::new(n : Int32, parity? : Array[Int32]) -> Tensor2 {
  {
    n,
    c: Array::makei(n, fn(_) { Array::make(n, 0.0) }),
    parity: match parity {
      Some(p) => p
      None => Array::make(n, 0)
    },
  }
}

///|
pub fn Tensor2::basis(n : Int32, i : Int32, j : Int32, v : Double) -> Tensor2 {
  let t = Tensor2::new(n)
  t.c[i][j] = v
  t
}

///|
/// 張量積 `(a⊗b)(i,j) = a_i · b_j`。
pub fn Tensor2::of_vectors(
  a : ArrayView[Double],
  b : ArrayView[Double],
) -> Tensor2 {
  let n = a.length()
  let m = b.length()
  {
    n: n * m,
    c: Array::makei(n, fn(i) { Array::makei(m, fn(j) { a[i] * b[j] }) }),
    parity: Array::make(n * m, 0),
  }
}

///|
/// 分次交換量：`ε(x,y) = (-1)^{|x||y|}`。
pub fn graded_sign(sx : Int32, sy : Int32) -> Double {
  if sx * sy % 2 == 0 {
    1.0
  } else {
    -1.0
  }
}

///|
/// 超交換符號：`ε(x,y) = (-1)^{|x||y|}`（偶元素與一切交換，奇元素彼此反交換）。
pub fn super_commutator_sign(px : Int32, py : Int32) -> Double {
  graded_sign(px, py)
}

///|
/// ε 必須是 Z2 上的雙特徵標（雙加性）：
/// `ε(a, b+c) = ε(a,b)·ε(a,c)` 與 `ε(a+b, c) = ε(a,c)·ε(b,c)`。
/// 注意 `ε(a,b)ε(b,c)=ε(a,c)` 對 `ε(a,b)=(-1)^{ab}` 並不成立（那是
/// 群 2-上循環的關係，不是特徵標的關係）——這正是 A3 的內容邊界。
pub fn koszul_consistent(a : Int32, b : Int32, c : Int32) -> Bool {
  let bc = (b + c) % 2
  let ab = (a + b) % 2
  let left = approx(graded_sign(a, bc), graded_sign(a, b) * graded_sign(a, c))
  let right = approx(graded_sign(ab, c), graded_sign(a, c) * graded_sign(b, c))
  left && right
}

///|
/// 分次積的「分次加法性」：`|x·y| = |x| + |y| (mod 2)`。
/// 回傳 (乘積向量, 結果分次)。
pub fn graded_product(
  x : ArrayView[Double],
  px : Int32,
  y : ArrayView[Double],
  py : Int32,
) -> (Array[Double], Int32) {
  let n = if x.length() < y.length() { x.length() } else { y.length() }
  let out = Array::makei(n, fn(i) { x[i] * y[i] })
  (out, (px + py) % 2)
}

///|
/// 希爾伯特空間：內積由 `gram` 給定（可為非標準內積，例如加權 L2）。
pub(all) struct Hilbert {
  n : Int32
  gram : Array[Array[Double]]
}

///|
pub fn Hilbert::std(n : Int32) -> Hilbert {
  { n, gram: identity(n), }
}

///|
pub fn Hilbert::weighted(w : Array[Double]) -> Hilbert {
  let n = w.length()
  {
    n,
    gram: Array::makei(n, fn(i) {
      Array::makei(n, fn(j) { if i == j { w[i] } else { 0.0 } })
    }),
  }
}

///|
pub fn Hilbert::ip(
  self : Hilbert,
  x : ArrayView[Double],
  y : ArrayView[Double],
) -> Double {
  let mut s = 0.0
  for i in 0..<self.n {
    for j in 0..<self.n {
      s = s + x[i] * self.gram[i][j] * y[j]
    }
  }
  s
}

///|
pub fn Hilbert::norm(self : Hilbert, x : ArrayView[Double]) -> Double {
  self.ip(x, x).sqrt()
}

///|
/// Gram–Schmidt 正交化（正交消滅公理在希爾伯特層的對偶）。
pub fn Hilbert::orthonormalize(
  self : Hilbert,
  xs : Array[Array[Double]],
) -> Array[Array[Double]] {
  let out : Array[Array[Double]] = []
  for x in xs {
    let mut v = x
    for q in out {
      let p = self.ip(v, q)
      v = Array::makei(self.n, fn(i) { v[i] - p * q[i] })
    }
    let nv = self.norm(v)
    if nv > 1.0e-12 {
      out.push(Array::makei(self.n, fn(i) { v[i] / nv }))
    }
  }
  out
}

///|
/// 二次隨機算子（QSO）：`x ↦ V(x)`，`V(x)_k = Σ_{i,j} p[i][j][k] x_i x_j`。
/// 若 `p[i][j][k] = p[j][i][k]` 且 `Σ_k p[i][j][k] = 1`，則 V 把單純形映到單純形。
pub(all) struct QSO {
  n : Int32
  p : Array[Array[Array[Double]]]
}

///|
/// 由遺傳代數導出的自然 QSO：`p[i][j][k] ∝ |c_{ij}|` 且集中在 `(i+j) mod n`。
pub fn QSO::from_alg(a : Alg) -> QSO {
  let n = a.n()
  let p = Array::makei(n, fn(_) {
    Array::makei(n, fn(_) { Array::make(n, 0.0) })
  })
  for i in 0..<n {
    for j in 0..<n {
      let k = (i + j) % n
      let c = a.coef(i, j)
      p[i][j][k] = if c.abs() > 1.0e-12 {
        c.abs()
      } else {
        // 消滅對：機率漏失到「吸收態」——全部集中到 k
        1.0
      }
    }
  }
  { n, p, }
}

///|
/// 套用 QSO。
pub fn QSO::apply(self : QSO, x : ArrayView[Double]) -> Array[Double] {
  let out = Array::make(self.n, 0.0)
  for i in 0..<self.n {
    for j in 0..<self.n {
      if x[i] != 0.0 && x[j] != 0.0 {
        for k in 0..<self.n {
          out[k] = out[k] + self.p[i][j][k] * x[i] * x[j]
        }
      }
    }
  }
  out
}

///|
/// 單純形檢查（非負且和為 1，容差內）。
pub fn QSO::is_stochastic(self : QSO, eps~ : Double = 1.0e-9) -> Bool {
  for i in 0..<self.n {
    for j in 0..<self.n {
      let mut s = 0.0
      for k in 0..<self.n {
        if self.p[i][j][k] < -eps {
          return false
        }
        s = s + self.p[i][j][k]
      }
      if !approx(s, 1.0) {
        return false
      }
    }
  }
  true
}

///|
/// 熵（自然對數）——QSO 的 Lyapunov 函數候選。
pub fn entropy(x : ArrayView[Double]) -> Double {
  let mut s = 0.0
  for v in x {
    if v > 1.0e-15 {
      s = s - v * @math.ln(v)
    }
  }
  s
}

///|
/// 二次熵（Tsallis q=2），對 QSO 單調下降是已知定理的離散版本。
pub fn quadratic_entropy(x : ArrayView[Double]) -> Double {
  1.0 - dot(x, x)
}

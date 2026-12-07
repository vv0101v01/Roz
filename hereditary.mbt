///|
/// 遺傳結構：個體 = 型別分布（在 `Alg` 的基上），世代演化 = 乘法 + 選擇。
/// 這個型別是「遺傳代數」與「分支過程」共用的語意載體。
pub(all) struct Individual {
  /// 型別分布（機率或數目）。
  x : Array[Double]
  /// 基因型標籤（多基因座 / 重組）。
  genotype : Array[Int32]
}

///|
pub fn Individual::of(x : Array[Double]) -> Individual {
  { x, genotype: [], }
}

///|
pub fn Individual::pure(n : Int32, i : Int32) -> Individual {
  let x = Array::make(n, 0.0)
  x[i] = 1.0
  { x, genotype: [i], }
}

///|
/// 遺傳系統：代數 + 適應度 + 突變率 + 重組率 + 記憶核。
pub(all) struct HereditarySystem {
  alg : Alg
  fitness : Array[Double]
  mutation : Double
  recombination : Double
  /// 記憶系統：狀態 = 過去 k 代的線性泛函（卷積核）。
  memory_kernel : Array[Double]
}

///|
pub fn HereditarySystem::of(
  alg : Alg,
  fitness? : Array[Double],
  mutation? : Double,
  recombination? : Double,
  memory? : Array[Double],
) -> HereditarySystem {
  let n = alg.n()
  {
    alg,
    fitness: match fitness {
      Some(f) => f
      None => Array::make(n, 1.0)
    },
    mutation: match mutation {
      Some(m) => m
      None => 0.01
    },
    recombination: match recombination {
      Some(r) => r
      None => 0.5
    },
    memory_kernel: match memory {
      Some(k) => k
      None => [1.0]
    },
  }
}

///|
/// 一個世代的演化算子：
/// `x' = normalize( (1-μ) · F ⊙ V(x) + μ · U · x )`，其中 V 是 QSO（二次）、
/// F 是適應度對角、U 是突變-重組混合（雙隨機矩陣）。
pub fn HereditarySystem::step(
  self : HereditarySystem,
  x : ArrayView[Double],
) -> Array[Double] {
  let n = self.alg.n()
  let qso = QSO::from_alg(self.alg)
  let v = qso.apply(x)
  let u_mix = self.recombination
  let next = Array::make(n, 0.0)
  for i in 0..<n {
    // 重組：與均勻分布混合（可視為雙親平均的另一極限）
    let recombined = (1.0 - u_mix) * v[i] + u_mix * (1.0 / n.to_double())
    next[i] = (1.0 - self.mutation) * self.fitness[i] * recombined
  }
  // 記憶核：動差回饋（線性泛函）
  if self.memory_kernel.length() > 0 {
    let mem = self.memory_kernel[0]
    for i in 0..<n {
      next[i] = next[i] + self.mutation * mem * x[i] * (1.0 / n.to_double())
    }
  }
  normalize_l1(next)
}

///|
/// 演化算子線性化：在平衡態 `x*` 的 Jacobian。
/// QSO 的導數：`∂V_k/∂x_m = 2 Σ_i p[i][m][k] x_i`（對稱情形）。
pub fn HereditarySystem::jacobian(
  self : HereditarySystem,
  x : ArrayView[Double],
) -> Array[Array[Double]] {
  let n = self.alg.n()
  let qso = QSO::from_alg(self.alg)
  let j = Array::makei(n, fn(_) { Array::make(n, 0.0) })
  for k in 0..<n {
    for m in 0..<n {
      let mut s = 0.0
      for i in 0..<n {
        s = s + (qso.p[i][m][k] + qso.p[m][i][k]) * x[i]
      }
      let recombined = (1.0 - self.recombination) * s
      j[k][m] = (1.0 - self.mutation) * self.fitness[k] * recombined
      if k == m {
        j[k][m] = j[k][m] + self.mutation / n.to_double()
      }
    }
  }
  j
}

///|
/// 不動點（平衡態）：單純形上的固定點，用不動點迭代求解。
pub fn HereditarySystem::fixed_point(
  self : HereditarySystem,
  iters~ : Int32 = 400,
  tol~ : Double = 1.0e-12,
) -> Array[Double] {
  let n = self.alg.n()
  let mut x = Array::make(n, 1.0 / n.to_double())
  for _ in 0..<iters {
    let y = self.step(x)
    let mut d = 0.0
    for i in 0..<n {
      d = d + (y[i] - x[i]).abs()
    }
    x = y
    if d < tol {
      break
    }
  }
  x
}

///|
/// 母函數（ordinary generating function）係數：
/// `G(s) = Σ p_n s^n`，其中 `p_n` = 第 n 代個體數分布（Galton–Watson）。
pub fn gw_mgf(coeffs : ArrayView[Double], s : Double) -> Double {
  let mut sum = 0.0
  let mut p = 1.0
  for c in coeffs {
    sum = sum + c * p
    p = p * s
  }
  sum
}

///|
/// 母函數的迭代：`G_{t+1} = G_t ∘ G_1`（Galton–Watson 的函數迭代）。
/// 以係數截斷多項式表示，`deg=6` 足以觀察滅絕/爆炸分界。
pub fn gw_compose(
  a : ArrayView[Double],
  b : ArrayView[Double],
  deg : Int32,
) -> Array[Double] {
  // a(b(s))
  let out = Array::make(deg, 0.0)
  // b^0 = 1
  let mut pow = Array::make(deg, 0.0)
  pow[0] = 1.0
  for j in 0..<a.length() {
    for k in 0..<deg {
      out[k] = out[k] + a[j] * pow[k]
    }
    // pow = pow * b
    let nxt = Array::make(deg, 0.0)
    for x in 0..<deg {
      for y in 0..<deg {
        if x + y < deg {
          nxt[x + y] = nxt[x + y] + pow[x] * b[y]
        }
      }
    }
    pow = nxt
  }
  out
}

///|
/// 分支過程的後代分布期望值（平均後代數，決定期望滅絕與否）。
pub fn offspring_mean(offspring : ArrayView[Double]) -> Double {
  let mut s = 0.0
  for k in 0..<offspring.length() {
    s = s + k.to_double() * offspring[k]
  }
  s
}

///|
/// 滅絕機率：最小固定點 `q = G(q)`，以單調迭代（從 0 起）求最小解。
pub fn extinction_probability(
  offspring : ArrayView[Double],
  iters~ : Int32 = 5000,
) -> Double {
  let mut q = 0.0
  for _ in 0..<iters {
    let nq = gw_mgf(offspring, q)
    if (nq - q).abs() < 1.0e-14 {
      return nq
    }
    q = nq
  }
  q
}

///|
/// 連鎖不平衡 D = f(AB) - f(A)f(B)（兩位點單倍型）。
pub fn linkage_disequilibrium(pAB : Double, pA : Double, pB : Double) -> Double {
  pAB - pA * pB
}

///|
/// 重組對 D 的衰減：`D_{t+1} = (1-r) D_t`。
pub fn ld_decay(d0 : Double, r : Double, t : Int32) -> Double {
  d0 * @math.pow(1.0 - r, t.to_double())
}

///|
/// 突變-選擇平衡下的等位基因頻率（單基因座、突變率 μ、選擇係數 s）：
/// `p̂ ≈ μ / s`（s ≫ μ 的一階近似）。
pub fn mutation_selection_equilibrium(mu : Double, s : Double) -> Double {
  if s <= 1.0e-15 {
    return 1.0
  }
  clamp01(mu / s)
}

///|
/// 基因漂變：Wright–Fisher 的變異數傳遞 `Var(p_{t+1}) = p(1-p)/(2N)`。
pub fn drift_variance(p : Double, pop_size : Int32) -> Double {
  p * (1.0 - p) / (2.0 * pop_size.to_double())
}

///|
/// 固定機率（選擇中立、初始頻率 p0、群體大小 N）：`P = p0`。
/// 若帶選擇：Kimura 近似 `P = (1-e^{-2Nsp0})/(1-e^{-2Ns})`。
pub fn fixation_probability(
  p0 : Double,
  pop_size : Int32,
  s : Double,
) -> Double {
  if s.abs() < 1.0e-12 {
    return p0
  }
  let nn = pop_size.to_double()
  let num = 1.0 - @math.exp(-2.0 * nn * s * p0)
  let den = 1.0 - @math.exp(-2.0 * nn * s)
  if den.abs() < 1.0e-15 {
    p0
  } else {
    clamp01(num / den)
  }
}

///|
/// 訓練多項式：由資料 `(x_i, y_i)` 生成的「適應度景觀」多項式
/// `T(z) = Σ y_i Π_{j≠i} (z-x_j)/(x_i-x_j)`（Lagrange 形式）。
pub fn training_polynomial(
  xs : ArrayView[Double],
  ys : ArrayView[Double],
) -> Array[Double] {
  let n = xs.length()
  let coeffs = Array::make(n, 0.0)
  for i in 0..<n {
    // 基底多項式
    let mut basis = Array::make(n, 0.0)
    basis[0] = 1.0
    let mut deg = 0
    let mut denom = 1.0
    for j in 0..<n {
      if j != i {
        // basis *= (z - x_j)
        let nxt = Array::make(n, 0.0)
        for k in 0..<n {
          if k <= deg + 1 {
            nxt[k] = nxt[k] - basis[k] * xs[j]
            if k + 1 < n {
              nxt[k + 1] = nxt[k + 1] + basis[k]
            }
          }
        }
        basis = nxt
        deg = deg + 1
        denom = denom * (xs[i] - xs[j])
      }
    }
    for k in 0..<n {
      coeffs[k] = coeffs[k] + ys[i] / denom * basis[k]
    }
  }
  coeffs
}

///|
/// 多項式求值（係數升冪）。
pub fn poly_eval(c : ArrayView[Double], x : Double) -> Double {
  let mut s = 0.0
  let mut p = 1.0
  for v in c {
    s = s + v * p
    p = p * x
  }
  s
}

///|
/// 多項式導數係數。
pub fn poly_deriv(c : ArrayView[Double]) -> Array[Double] {
  let n = c.length()
  if n <= 1 {
    return [0.0]
  }
  Array::makei(n - 1, fn(i) { c[i + 1] * (i + 1).to_double() })
}

///|
/// Durand–Kerner 求訓練根（複數牛頓法族的聯立迭代）。
pub fn training_roots(
  c : ArrayView[Double],
  iters~ : Int32 = 500,
) -> Array[Complex] {
  let n = c.length() - 1
  if n <= 0 {
    return []
  }
  // 首項正規化
  let lead = c[n]
  let co = Array::makei(c.length(), fn(i) { c[i] / lead })
  let roots = Array::makei(n, fn(k) {
    let ang = 2.0 * 3.141592653589793 * k.to_double() / n.to_double()
    // 半徑用 Cauchy 界，保證收斂
    let mut r = 1.0
    let mut mx = 0.0
    for i in 0..<n {
      if co[i].abs() > mx {
        mx = co[i].abs()
      }
    }
    r = 1.0 + mx
    cplx(r * @math.cos(ang), r * @math.sin(ang))
  })
  for _ in 0..<iters {
    for i in 0..<n {
      // Horner: p(z) = Σ c_k z^k
      // Horner：n+1 個係數 ⇒ n+1 次乘加
      let mut num = cplx(0.0, 0.0)
      for j in 0..<(n + 1) {
        num = num.mul(roots[i]).add(cplx(co[n - j], 0.0))
      }
      // 分母 Π_{j≠i} (z_i - z_j)
      let mut den = cplx(1.0, 0.0)
      for j in 0..<n {
        if i != j {
          den = den.mul(roots[i].sub(roots[j]))
        }
      }
      let dnorm = den.abs()
      if dnorm > 1.0e-15 {
        roots[i] = roots[i].sub(num.div(den))
      }
    }
  }
  roots
}

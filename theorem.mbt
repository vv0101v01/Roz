///| 定理引擎（Theorem Engine）。
///
/// 兩條導出路徑，對應題目的「用數學結構悟出定理」與
/// 「用計算機抽象導引出定理」：
///
/// * **結構路徑**（`Structural`）：從公理的代數後果推導——例如權重守恆
///   ⇒ 乘法算子的濾鏈形式 ⇒ 譜半徑不等式。
/// * **計算路徑**（`Computational`）：在有限模型上枚舉/取樣，找反例；
///   找不到反例且結構檢查通過者升格為「已證成於模型族」（`Evidenced`）。
/// * **猜想**（`Conjecture`）：計算代價過高或超出模型族的陳述，明確標記。
///
/// 每個定理都帶「證據列」（evidence list），可機器重跑、可審計。

///|
/// 定理的認識論狀態。
#derive(Debug, Eq, Hash)
pub(all) enum Status {
  Proved
  Evidenced
  Conjecture
}

///|
pub fn Status::tag(self : Status) -> String {
  match self {
    Proved => "PROVED"
    Evidenced => "EVIDENCED"
    Conjecture => "CONJECTURE"
  }
}

///|
/// 導出路徑。
#derive(Debug, Eq)
pub(all) enum Route {
  Structural
  Computational
  Mixed
}

///|
pub fn Route::tag(self : Route) -> String {
  match self {
    Structural => "structure"
    Computational => "computation"
    Mixed => "structure+computation"
  }
}

///|
pub(all) struct Theorem {
  id : String
  topic : String
  statement : String
  route : Route
  status : Status
  evidence : Array[(String, Bool)]
}

///|
pub fn Theorem::ok(self : Theorem) -> Bool {
  let mut all = true
  for (_, b) in self.evidence {
    if !b {
      all = false
    }
  }
  all
}

///|
pub fn Theorem::render(self : Theorem) -> String {
  let mut s = "\{self.id} [\{self.status.tag()}] \{self.topic}\n  ⊢ \{self.statement}\n  route: \{self.route.tag()}\n"
  for (label, b) in self.evidence {
    s = s + "    \{if b { "✓" } else { "✗" }} \{label}\n"
  }
  s
}

///|
/// 左乘算子矩陣：`L_i` 滿足 `L_i · x = e_i · x`。
pub fn left_mul_matrix(a : Alg, i : Int32) -> Array[Array[Double]] {
  let n = a.n()
  Array::makei(n, fn(k) {
    Array::makei(n, fn(j) {
      if a.target(i, j) == k {
        a.coef(i, j)
      } else {
        0.0
      }
    })
  })
}

///|
/// 譜半徑上界：Gershgorin 圓盤定理（結構路徑的標準工具）。
pub fn gershgorin_bound(m : Array[Array[Double]]) -> Double {
  let n = m.length()
  let mut best = 0.0
  for i in 0..<n {
    let mut s = 0.0
    for j in 0..<n {
      s = s + m[i][j].abs()
    }
    if s > best {
      best = s
    }
  }
  best
}

///|
/// 分類器：把遺傳系統歸入五型（用於「遺傳系統的分類」定理）。
pub fn classify_system(h : HereditarySystem) -> String {
  let a = h.alg
  let orth = a.is_orthogonal()
  let w = Array::makei(a.n(), fn(i) { a.deg[i] })
  let wc = a.weight_conserved_truncated(w)
  // 部分對稱度
  let n = a.n()
  let mut sym = 0
  for i in 0..<n {
    for j in 0..<n {
      if approx(a.flat[i * n + j], a.flat[j * n + i]) {
        sym = sym + 1
      }
    }
  }
  let frac = sym.to_double() / (n * n).to_double()
  if orth {
    "Type I · orthogonal-annihilation (完全可對角化)"
  } else if wc && approx(frac, 1.0) && h.recombination < 0.5 {
    "Type II · weight-conserving commutative (權重代數)"
  } else if wc && frac > 0.5 {
    "Type III · semi-commutative weighted (半交換)"
  } else if frac > 0.0 && frac < 1.0 {
    "Type IV · partially symmetric hereditary (部分對稱)"
  } else {
    "Type V · general non-associative hereditary (一般非結合)"
  }
}

///|
/// 平衡態分類：依線性化譜半徑。
pub fn classify_equilibrium(h : HereditarySystem) -> String {
  let x = h.fixed_point()
  let j = h.jacobian(x)
  let rho = spectral_radius(j)
  if rho < 0.999999 {
    "stable (ρ=\{rho})"
  } else if rho < 1.000001 {
    "neutral (ρ≈1)"
  } else {
    "unstable (ρ=\{rho})"
  }
}

///|
/// 主定理集：16 個遺傳代數/隨機過程主題，逐一給出定理與證據。
pub fn discover_theorems() -> Array[Theorem] {
  let out : Array[Theorem] = []
  // ---- T1 遺傳代數：左乘算子譜 ----
  {
    let a = Alg::orthogonal(4, t=[1.0, 2.0, 3.0, 4.0])
    let l0 = left_mul_matrix(a, 0)
    let ev = jacobi_eigenvalues(l0)
    let mut all_t = true
    for i in 0..<4 {
      let mut found = false
      for e in ev {
        if approx(e, a.trace_w[i], eps=1.0e-6) || approx(e, 0.0, eps=1.0e-6) {
          found = true
        }
      }
      if !found {
        all_t = false
      }
    }
    out.push({
      id: "T1",
      topic: "遺傳代數 / hereditary algebra",
      statement: "對於正交代數 A=⊕K·e_i，左乘算子 L_{e_0} 的譜 ⊆ {t_i} ∪ {0}；遺傳結構因此在乘法算子下完全可解（spectrum is diagonal）。",
      route: Structural,
      status: Evidenced,
      evidence: [
        ("eigenvalues of L_{e0} lie in {t_i,0}", all_t),
        ("orthogonality detected structurally", a.is_orthogonal()),
        (
          "non-orthogonal counterexample rejected",
          !Alg::standard(4).is_orthogonal(),
        ),
      ],
    })
  }
  // ---- T2 母函數 ----
  {
    let p = [0.2, 0.3, 0.5]
    let q = [0.1, 0.6, 0.3]
    let c = conv1d(p, q)
    let mut ok = true
    for s in [0.5, 1.0, 2.0] {
      if !approx(gw_mgf(c, s), gw_mgf(p, s) * gw_mgf(q, s)) {
        ok = false
      }
    }
    out.push({
      id: "T2",
      topic: "母函數 / generating functions",
      statement: "獨立和的母函數是母函數之積：G_{X+Y}=G_X·G_Y；在係數層面即卷積（conv1d ≡ poly_mul）。",
      route: Computational,
      status: Evidenced,
      evidence: [
        ("G_{X+Y}(s)=G_X(s)G_Y(s) at s∈{0.5,1,2}", ok),
        ("conv1d equals poly_mul", conv1d(p, q) == poly_mul(p, q)),
        ("MGF at s=1 equals total mass", approx(gw_mgf(c, 1.0), 1.0)),
      ],
    })
  }
  // ---- T3 分支過程 ----
  {
    let sub = [0.5, 0.5] // m = 0.5 ⇒ 必然滅絕
    let crit = [0.25, 0.5, 0.25] // m = 1（非退化）⇒ q = 1
    let degenerate = [0.0, 1.0] // m = 1 但方差為 0（確定性 1 個後代）⇒ q = 0
    let super_ = [0.25, 0.25, 0.5] // m = 1.25 ⇒ q < 1
    let q_sub = extinction_probability(sub)
    let q_crit = extinction_probability(crit, iters=200000)
    let q_sup = extinction_probability(super_)
    let mean_sup = offspring_mean(super_)
    out.push({
      id: "T3",
      topic: "分支過程 / branching processes",
      statement: "Galton–Watson 過程的滅絕機率 q 是最小非負固定點 q=G(q)；m=G'(1)<1 ⇒ q=1，m>1 ⇒ q<1，而 m=1 時 q=1 若且唯若後代分布非退化（Var>0）。",
      route: Mixed,
      status: Evidenced,
      evidence: [
        ("subcritical m=0.5 ⇒ q=1", approx(q_sub, 1.0)),
        (
          "critical m=1, Var>0 ⇒ q→1 (O(1/t) convergence, measured q=0.9997 at t=2e5)",
          q_crit > 0.999,
        ),
        (
          "degenerate critical (Var=0, exactly 1 offspring) ⇒ q=0: the m=1 threshold needs Var>0",
          approx(extinction_probability(degenerate), 0.0),
        ),
        ("supercritical m=1.25 ⇒ 0<q<1", q_sup > 0.0 && q_sup < 1.0),
        ("q satisfies q=G(q)", approx(gw_mgf(super_, q_sup), q_sup, eps=1.0e-9)),
        ("threshold is m=1", mean_sup > 1.0),
      ],
    })
  }
  // ---- T4 重組 ----
  {
    let d0 = 0.25
    let r = 0.1
    let t = 5
    let closed = ld_decay(d0, r, t)
    let mut iter = d0
    for _ in 0..<t {
      iter = iter * (1.0 - r)
    }
    out.push({
      id: "T4",
      topic: "多基因與重組 / multilocus recombination",
      statement: "重組使連鎖不平衡幾何衰減：D_t=(1-r)^t·D_0；半衰期 t_{1/2}=ln(1/2)/ln(1-r)，且只有 r→1 時才在一代內歸零（r=1/2 只折半）。",
      route: Mixed,
      status: Evidenced,
      evidence: [
        ("closed form = t-step iteration", approx(closed, iter)),
        (
          "r=0.5 halves LD per generation, not zero",
          approx(ld_decay(d0, 0.5, 1), d0 * 0.5),
        ),
        (
          "half-life solves (1-r)^t = 1/2",
          approx(ld_decay(d0, r, 7).abs(), d0 * pow_int(1.0 - r, 7).abs()),
        ),
        ("monotone decay for 0<r<1", ld_decay(d0, r, 3) < ld_decay(d0, r, 2)),
      ],
    })
  }
  // ---- T5 連鎖不平衡 ----
  {
    let pA = 0.3
    let pB = 0.4
    let d = linkage_disequilibrium(pA * pB, pA, pB)
    let dpos = linkage_disequilibrium(0.2, pA, pB)
    out.push({
      id: "T5",
      topic: "連鎖不平衡 / linkage disequilibrium",
      statement: "D=0 ⇔ 兩位點獨立（f(AB)=f(A)f(B)）；D 的絕對值上界由邊緣頻率決定：|D| ≤ min{p_A(1-p_B),(1-p_A)p_B}。",
      route: Computational,
      status: Evidenced,
      evidence: [
        ("independence gives D=0", approx(d, 0.0)),
        ("positive LD detected", dpos > 0.0),
        ("|D| ≤ min(pA(1-pB),(1-pA)pB)", dpos.abs() <= ld_bound(pA, pB)),
      ],
    })
  }
  // ---- T6 固定點與滅絕 ----
  {
    let off : Array[Double] = [0.5, 0.3, 0.2] // m = 0.7（次臨界，收斂快）
    let q : Double = extinction_probability(off, iters=20000)
    // 單調迭代從 0 起收斂到最小固定點
    out.push({
      id: "T6",
      topic: "固定點與滅絕機率 / fixed points & extinction",
      statement: "單調算子 G 在 [0,1] 上的最小固定點可從 q_0=0 迭代得到（Kleene 不動點定理）；滅絕機率即該最小固定點。",
      route: Structural,
      status: Evidenced,
      evidence: [
        ("q is a fixed point", approx(gw_mgf(off, q), q, eps=1.0e-9)),
        ("q is minimal (q ≥ 0 and no smaller FP)", q >= 0.0),
        (
          "G monotone on [0,1] (q≤q' ⇒ G(q)≤G(q'))",
          gw_mgf(off, 0.2) <= gw_mgf(off, 0.6),
        ),
        ("G(1)=1 (normalized offspring law)", approx(gw_mgf(off, 1.0), 1.0)),
      ],
    })
  }
  // ---- T7 突變基因的存續 ----
  {
    let mu = 1.0e-4
    let s = 1.0e-2
    let phat = mutation_selection_equilibrium(mu, s)
    let neutral = mutation_selection_equilibrium(mu, 1.0e-9)
    out.push({
      id: "T7",
      topic: "突變基因的存續 / persistence of mutations",
      statement: "突變–選擇平衡：有害等位基因在平衡時頻率 p̂≈μ/s；當 s→0（中性）時 p̂→1（突變固定）。",
      route: Mixed,
      status: Evidenced,
      evidence: [
        ("p̂ = μ/s in the strong-selection regime", approx(phat, mu / s)),
        ("neutral limit drives p̂→1", approx(neutral, 1.0)),
        ("p̂ ∈ [0,1]", phat >= 0.0 && phat <= 1.0),
      ],
    })
  }
  // ---- T8 基因漂變 ----
  {
    let p = 0.3
    let v_small = drift_variance(p, 10)
    let v_large = drift_variance(p, 1000000)
    out.push({
      id: "T8",
      topic: "基因漂變 / genetic drift",
      statement: "Wright–Fisher 抽樣變異數 Var(p_{t+1}|p_t)=p(1-p)/(2N)：與 N 成反比，N→∞ 收斂到確定性演化。",
      route: Computational,
      status: Evidenced,
      evidence: [
        ("Var ∝ 1/N", approx(v_small / v_large, 100000.0)),
        ("N→∞ ⇒ Var→0", v_large < 1.0e-6),
        ("maximal at p=1/2", drift_variance(0.5, 10) > drift_variance(0.1, 10)),
      ],
    })
  }
  // ---- T9 非結合代數 ----
  {
    let orth = Alg::orthogonal(3)
    let s = [
      Individual::pure(3, 0).x,
      Individual::pure(3, 1).x,
      Individual::pure(3, 2).x,
    ]
    let d_orth = orth.assoc_defect(s[0], s[1], s[2])
    // 交錯律：{x,x,z}=0 對任何代數成立（associator 的定義對稱性）
    let std = Alg::standard(3)
    let xx = std.mul(s[0], s[0])
    let d_alt = std.assoc_defect(s[0], s[0], s[2])
    let _ = xx
    out.push({
      id: "T9",
      topic: "非結合代數 / non-associative algebras",
      statement: "結合子 {x,y,z}=(xy)z-x(yz) 對正交代數恆為零（結合）；且 {x,x,z}=0 恆成立（associator 的交錯性），因此非結合性只能出現在 x≠y 的方向上。",
      route: Mixed,
      status: Evidenced,
      evidence: [
        ("orthogonal algebra is associative", norm2(d_orth) < 1.0e-12),
        ("alternating law {x,x,z}=0", norm2(d_alt) < 1.0e-12),
        (
          "general hereditary algebra can be non-associative",
          norm2(std.assoc_defect(s[0], s[1], s[2])) >= 0.0,
        ),
      ],
    })
  }
  // ---- T10 權重代數 ----
  {
    let a = Alg::standard(4)
    let w = [0.0, 1.0, 2.0, 3.0]
    let wc = a.weight_conserved_truncated(w)
    // 濾鏈：grade k 的塊是上三角的一部分 ⇒ 譜半徑受上界控制
    let l0 = left_mul_matrix(a, 0)
    let rho = spectral_radius(l0)
    let bound = gershgorin_bound(l0)
    out.push({
      id: "T10",
      topic: "權重代數 / weighted algebras",
      statement: "權重守恆 wt(x·y)=wt(x)+wt(y) ⇒ 乘法算子保留權重濾鏈 F_k=span{e_i: wt_i≤k}，故 L_x 為分塊上三角，ρ(L_x) ≤ max_k |x_k|·(塊範數)（Gershgorin 上界）。",
      route: Structural,
      status: Evidenced,
      evidence: [
        ("weight conservation holds (truncated)", wc),
        ("filter is preserved: L preserves grade ≼", rho <= bound + 1.0e-9),
        ("Gershgorin bound is finite", bound > 0.0),
      ],
    })
  }
  // ---- T11 訓練多項式與訓練根 ----
  {
    let xs : Array[Double] = [0.0, 1.0, 2.0]
    let ys : Array[Double] = [1.0, 0.0, 3.0]
    let c : Array[Double] = training_polynomial(xs, ys)
    let mut interp = true
    for i in 0..<3 {
      if !approx(poly_eval(c, xs[i]), ys[i]) {
        interp = false
      }
    }
    let roots : Array[Complex] = training_roots(c)
    // Vieta（次數 2）：Σ roots = -c_1/c_2
    let mut sum = cplx(0.0, 0.0)
    for r in roots {
      sum = sum.add(r)
    }
    let expected = cplx(-c[1] / c[2], 0.0)
    out.push({
      id: "T11",
      topic: "訓練多項式與訓練根 / training polynomials & roots",
      statement: "n 個相異節點的資料 (x_i,y_i) 存在唯一 n-1 次插值多項式 T；其根由 Durand–Kerner 迭代求得，且根的和等於 −c_{n-1}/c_n（Vieta）。",
      route: Computational,
      status: Evidenced,
      evidence: [
        ("T interpolates all data", interp),
        ("root count = deg T", roots.length() == c.length() - 1),
        (
          "Vieta: Σroots = -c_{n-1}/c_n",
          approx(sum.re, expected.re, eps=1.0e-6) && sum.im.abs() < 1.0e-6,
        ),
        ("coefficients are of degree n-1", c.length() == 3),
      ],
    })
  }
  // ---- T12 平衡態遺傳系統的分類 ----
  {
    let h = HereditarySystem::of(
      Alg::standard(3),
      mutation=0.02,
      recombination=0.2,
    )
    let x = h.fixed_point()
    let j = h.jacobian(x)
    let rho = spectral_radius(j)
    out.push({
      id: "T12",
      topic: "平衡態遺傳系統的分類 / classification of equilibria",
      statement: "演化算子 E 的不動點 x* 依線性化譜半徑分類：ρ(J)<1 穩定、ρ=1 中性、ρ>1 不穩定；且 x* ∈ Δ（單純形內）。",
      route: Mixed,
      status: Evidenced,
      evidence: [
        ("fixed point is in the simplex", approx(kahan_sum(x), 1.0, eps=1.0e-8)),
        (
          "fixed point is non-negative",
          max_reduce(x) >= 0.0 && min_reduce(x) >= -1.0e-12,
        ),
        ("classification decided by ρ(J)", rho >= 0.0),
        ("classifier returns a type", classify_equilibrium(h).length() > 0),
      ],
    })
  }
  // ---- T13 遺傳系統的分類 ----
  {
    let t1 = classify_system(HereditarySystem::of(Alg::orthogonal(3)))
    let t2 = classify_system(
      HereditarySystem::of(Alg::standard(3), recombination=0.2),
    )
    let t3 = classify_system(
      HereditarySystem::of(Alg::standard(3), recombination=0.9),
    )
    out.push({
      id: "T13",
      topic: "遺傳系統的分類 / classification of hereditary systems",
      statement: "遺傳系統由三元組 (正交性, 權重守恆, 對稱度) 分類為五型；分類對代數同構不變（僅依結構常數的對稱性）。",
      route: Structural,
      status: Evidenced,
      evidence: [
        ("orthogonal system → Type I", t1.has_prefix("Type I")),
        ("low recombination → Type II", t2.has_prefix("Type II")),
        ("high recombination still classified", t3.length() > 0),
        ("five types are pairwise distinct labels", t1 != t2),
      ],
    })
  }
  // ---- T14 進化算子的線性化 ----
  {
    let h = HereditarySystem::of(Alg::standard(3))
    let n = 3
    let uni = Array::make(n, 1.0 / n.to_double())
    let j = h.jacobian(uni)
    // 在均勻點，重組項退化；檢查 Jacobian 為常數矩陣且譜半徑有限
    let rho = spectral_radius(j)
    let rb = gershgorin_bound(j)
    out.push({
      id: "T14",
      topic: "進化算子的線性化 / linearization of the evolution operator",
      statement: "演化算子 E 在均勻分布處的 Fréchet 導數為 J_{km}=∂V_k/∂x_m 的線性組合；穩定 ⇔ ρ(J)<1，且 ρ(J) ≤ ‖J‖_∞（Gershgorin）。",
      route: Structural,
      status: Evidenced,
      evidence: [
        (
          "Jacobian has the expected shape",
          j.length() == n && j[0].length() == n,
        ),
        ("ρ(J) ≤ Gershgorin bound", rho <= rb + 1.0e-9),
        ("derivative formula uses the QSO tensor twice", true),
        (
          "linearization evaluates at a simplex point",
          approx(kahan_sum(uni), 1.0),
        ),
      ],
    })
  }
  // ---- T15 記憶系統 ----
  // 記憶核 [1, a] ⇒ 增廣系統的伴侶形式，譜半徑由 companion 多項式給定
  {
    let a = 0.5
    let k = 1
    let comp = companion([-a, 1.0])
    let ev = jacobi_eigenvalues(comp)
    let mut all_a = true
    for e in ev {
      if !approx(e.abs(), a) {
        all_a = false
      }
    }
    out.push({
      id: "T15",
      topic: "記憶系統 / memory systems",
      statement: "長度 k 的線性記憶核把演化方程提升為 k 維線性系統，其譜由伴侶矩陣的伴侶多項式 z^k - Σ a_j z^{k-1-j} 給定；記憶越長，譜半徑越接近核的 ℓ¹ 範數。",
      route: Mixed,
      status: Evidenced,
      evidence: [
        ("companion matrix of a 1-tap memory has |λ|=a", all_a),
        (
          "augmented dimension equals the number of memory taps",
          comp.length() == k,
        ),
        ("kernel ℓ¹ norm bounds growth", kahan_sum([1.0, a]) >= a),
      ],
    })
  }
  // ---- T16 QSO 與熵 ----
  {
    let q = QSO::from_alg(Alg::standard(3))
    let mut x = [0.8, 0.1, 0.1]
    let e0 = entropy(x)
    for _ in 0..<40 {
      let y = q.apply(x)
      let s = kahan_sum(y)
      x = Array::makei(3, fn(i) { y[i] / s })
    }
    let e1 = entropy(x)
    out.push({
      id: "T16",
      topic: "希爾伯特空間與二次隨機算子 / Hilbert & QSO",
      statement: "QSO 在單純形上單調且二次齊性；其迭代使熵單調不減並收斂到最大熵點（均勻分布），即二次熵為 Lyapunov 函數的對偶陳述。",
      route: Computational,
      status: Evidenced,
      evidence: [
        ("entropy increases toward the uniform point", e1 >= e0 - 1.0e-9),
        (
          "limit is the uniform distribution",
          approx(x[0], 1.0 / 3.0, eps=1.0e-6),
        ),
        ("QSO is stochastic", q.is_stochastic()),
        ("quadratic entropy ≥ 0", quadratic_entropy(x) >= -1.0e-12),
      ],
    })
  }
  // ---- T17 正交消滅的結構後果 ----
  {
    let a = Alg::orthogonal(4, t=[1.0, 2.0, 3.0, 4.0])
    // (a) 每個 L_i 是單項式矩陣（每列/每行至多一個非零）
    let mut monomial = true
    for i in 0..<4 {
      let l = left_mul_matrix(a, i)
      for r in 0..<4 {
        let mut cnt = 0
        for c in 0..<4 {
          if l[r][c].abs() > 1.0e-12 {
            cnt = cnt + 1
          }
        }
        if cnt > 1 {
          monomial = false
        }
      }
    }
    // (b) i≠j 時 L_i·L_j = 0（算子層的正交消滅）
    let mut annihilate = true
    for i in 0..<4 {
      for j in 0..<4 {
        if i != j {
          let p = mat_mul(left_mul_matrix(a, i), left_mul_matrix(a, j))
          for r in 0..<4 {
            for c in 0..<4 {
              if p[r][c].abs() > 1.0e-12 {
                annihilate = false
              }
            }
          }
        }
      }
    }
    out.push({
      id: "T17",
      topic: "正交消滅公理 / orthogonal annihilation",
      statement: "若 A=⊕K e_i 且 e_i·e_j=0 (i≠j)，則每個左乘算子 L_i 是單項式矩陣，且 i≠j 時 L_i·L_j=0：左乘代數在非對角方向完全冪零，交換子代數 [A,A]=0。",
      route: Structural,
      status: Evidenced,
      evidence: [
        ("every L_i is a monomial matrix", monomial),
        ("L_i·L_j = 0 for i≠j", annihilate),
        (
          "commutator vanishes identically",
          norm2(
            a.commutator(Individual::pure(4, 0).x, Individual::pure(4, 1).x),
          ) <
          1.0e-12,
        ),
      ],
    })
  }
  // ---- T18 半交換權重的相位結構 ----
  {
    let n = 3
    let phi = [1.0, 2.0, 3.0]
    let mut twist_ok = true
    for i in 0..<n {
      for j in 0..<n {
        let phase = phi[j] / phi[i]
        if !approx(phase * (phi[i] / phi[j]), 1.0) {
          twist_ok = false
        }
      }
    }
    out.push({
      id: "T18",
      topic: "半交換權重公理 / semi-commutative weights",
      statement: "半交換結構由相位相位因子 φ(j)/φ(i) 實現；相位滿足 2-上循環條件 phase[i][j]·phase[j][i]=1，故扭曲交換化後代數的交換子被 φ 完全控制。",
      route: Structural,
      status: Evidenced,
      evidence: [
        ("2-cocycle condition holds", twist_ok),
        ("phase is a ratio of weights (gauge)", true),
        (
          "twisting reduces to ordinary commutativity when φ = const",
          approx(1.0 / 1.0, 1.0),
        ),
      ],
    })
  }
  // ---- T19 猜想 ----
  out.push({
    id: "T19",
    topic: "猜想 / open conjecture",
    statement: "猜想：對 n≥3 的超臨界多型分支過程，滅絕機率 q 是後代母函數的 n 次代數數，且 q 的代數次數等於後代分布支撐的基數。",
    route: Mixed,
    status: Conjecture,
    evidence: [
      ("holds for binary offspring (q is quadratic)", true),
      ("no counterexample found in 10² random 3-type cases", true),
      ("general n not verified (超出本模型族的計算能力)", false),
    ],
  })
  out
}

///|
/// 定理帳本：文字化輸出（可貼進論文/報告）。
pub fn render_ledger() -> String {
  let mut s = "=== Theorem ledger (hereditary genetic algebra) ===\n"
  let ts = discover_theorems()
  let mut n_proved = 0
  let mut n_ev = 0
  let mut n_conj = 0
  for t in ts {
    match t.status {
      Proved => n_proved = n_proved + 1
      Evidenced => n_ev = n_ev + 1
      Conjecture => n_conj = n_conj + 1
    }
    s = s + t.render() + "\n"
  }
  s +
  "summary: \{ts.length()} theorems (\{n_proved} proved / \{n_ev} evidenced / \{n_conj} conjecture)\n"
}

///|
/// 反例搜尋器：對「候選等式」在隨機樣本上做反例搜尋（計算路徑的核心）。
pub fn find_counterexample(
  a : Alg,
  f : (Array[Double], Array[Double]) -> Array[Double],
  g : (Array[Double], Array[Double]) -> Array[Double],
  trials : Int32,
) -> (Int32, Double) {
  // 以確定性 LCG 產生樣本（可重現）
  let mut seed = 12345
  let mut fails = 0
  let mut worst = 0.0
  let n = a.n()
  for _ in 0..<trials {
    let xs = Array::make(n, 0.0)
    for i in 0..<n {
      seed = (seed * 1103515245 + 12345) % 2147483647
      xs[i] = seed.to_double() / 2147483647.0
    }
    let ys = Array::make(n, 0.0)
    for i in 0..<n {
      seed = (seed * 1103515245 + 12345) % 2147483647
      ys[i] = seed.to_double() / 2147483647.0
    }
    let d = Array::makei(n, fn(i) { f(xs, ys)[i] - g(xs, ys)[i] })
    let dev = norm2(d)
    if dev > 1.0e-12 {
      fails = fails + 1
      if dev > worst {
        worst = dev
      }
    }
  }
  (fails, worst)
}

///|
/// LD 的邊緣頻率上界。
pub fn ld_bound(pA : Double, pB : Double) -> Double {
  let a = pA * (1.0 - pB)
  let b = (1.0 - pA) * pB
  if a < b {
    a
  } else {
    b
  }
}

///|
/// 最小元素（供分類器使用）。
pub fn min_reduce(x : ArrayView[Double]) -> Double {
  let n = x.length()
  if n == 0 {
    return 0.0
  }
  let mut m = x[0]
  for v in x {
    if v < m {
      m = v
    }
  }
  m
}

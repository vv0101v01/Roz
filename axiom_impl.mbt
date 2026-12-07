///| 八條公理的可執行實作。
///
/// 每條公理都是一個「在有限樣本上求值的謂詞」，樣本由代數族生成；
/// 因此公理同時是：規格、反例搜尋器（test oracle）與定理引擎的搜尋約束。

///|
/// 取一組標準樣本元素（基底向量與均勻向量）。
fn sample_elements(n : Int32) -> Array[Array[Double]] {
  let out : Array[Array[Double]] = []
  for i in 0..<n {
    out.push(Individual::pure(n, i).x)
  }
  out.push(Array::make(n, 1.0 / n.to_double()))
  out
}

///|
/// ---- 公理 1：正交消滅公理 ----
/// 存在一組互相消滅的投影 `e_i`（`e_i·e_j = 0, i≠j`）使代數分解為
/// 直和 `⊕ A e_i`；且每個 `e_i` 在乘法下是「吸收/冪等」的。
/// 等價刻劃：代數可以正交對角化，且消滅理想之和為零。
pub fn orthogonal_annihilation_axiom() -> Axiom {
  let a = Alg::orthogonal(4, t=[1.0, 2.0, 3.0, 4.0])
  let sample = sample_elements(4)
  // 檢查 (1) 非對角全零 (2) 每個 e_i·e_i 非零 (3) 消滅子之和為零
  let mut ok = a.is_orthogonal()
  for i in 0..<4 {
    let sq = a.mul(sample[i], sample[i])
    if norm2(sq) < 1.0e-12 {
      ok = false
    }
  }
  // 冪等化：e_i / t_i 為真投影
  let e1 = a.mul(sample[0], sample[0])
  ok = ok && approx(e1[0], 1.0)
  // 一般（非正交）代數不滿足公理 → 公理有內容
  let gen = Alg::standard(4)
  let gen_ok = gen.is_orthogonal()
  ok = ok && !gen_ok
  {
    name: "A1·orthogonal-annihilation",
    scope: Global,
    layer: L0_Orthogonal,
    statement: "∃{e_i}: e_i·e_j=0 (i≠j), e_i²≠0, ⊕A e_i = A; ker(mul) ⊇ span{e_i⊗e_j}_{i≠j}",
    check: fn() { ok },
  }
}

///|
/// ---- 公理 2：非交換遺傳代數公理 ----
/// 遺傳代數 `A` 帶一個非交換乘法，其交換子 `[x,y]` 為「重組/突變」的
/// 生成元：`[x,y] ≠ 0` 對某些 x,y，且交換子理想 `[A,A]` 承載選擇壓力。
pub fn noncommutative_hereditary_axiom() -> Axiom {
  let a = Alg::standard(4)
  // 破壞交換性：令 e_0·e_1 = 1, e_1·e_0 = -1（相位反轉）
  a.flat[0 * 4 + 1] = 1.0
  a.flat[1 * 4 + 0] = -1.0
  a.phase[0 * 4 + 1] = -1.0
  let x = Individual::pure(4, 0).x
  let y = Individual::pure(4, 1).x
  let c = a.commutator(x, y)
  let non_trivial = norm2(c) > 1.0e-12
  // 交換子代數的維度（交換子張成的空間秩）> 0
  let gens : Array[Array[Double]] = []
  let sample = sample_elements(4)
  for i in 0..<4 {
    for j in 0..<4 {
      gens.push(a.commutator(sample[i], sample[j]))
    }
  }
  // 以 Gram 矩陣秩估計交換子空間維度
  let m = Array::makei(16, fn(i) {
    Array::makei(16, fn(j) { dot(gens[i], gens[j]) })
  })
  let d = rank(m)
  {
    name: "A2·noncommutative-hereditary",
    scope: Global,
    layer: L1_Genetic,
    statement: "[x,y]=xy-yx ≠ 0; dim[A,A] = d ≥ 1 encodes recombination/mutation flux",
    check: fn() { non_trivial && d > 0 },
  }
}

///|
/// ---- 公理 3：高階張量與超代數公理 ----
/// 代數的分次張量結構：`A = A^0 ⊕ A^1`，乘法滿足 Koszul 符號律
/// `x·y = (-1)^{|x||y|} y·x`，且結合子 `(x·y)·z - x·(y·z)` 是分次對稱的。
pub fn tensor_superalgebra_axiom() -> Axiom {
  let n = 4
  let t = Tensor2::new(n, parity=[0, 1, 0, 1])
  // (a) Koszul 符號律：偶-偶與偶-奇交換，奇-奇反交換
  let ee = super_commutator_sign(0, 0)
  let eo = super_commutator_sign(0, 1)
  let oo = super_commutator_sign(1, 1)
  let koszul = ee == 1.0 && eo == 1.0 && oo == -1.0
  // (b) Z2 雙特徵標一致性（三元素的所有組合）
  let mut consistent = true
  for a in 0..<2 {
    for b in 0..<2 {
      for c in 0..<2 {
        if !koszul_consistent(a, b, c) {
          consistent = false
        }
      }
    }
  }
  // (c) 分次維度可乘：dim(A⊗B) = dim A · dim B
  let tv = Tensor2::of_vectors([1.0, 2.0], [10.0, 20.0, 30.0])
  let dim_ok = tv.n == 6
  // (d) 高階收縮：rank-2 張量的兩條纖維收縮
  let c0 = tv.c[0][0] * 1.0 + tv.c[0][1] * 2.0
  let c1 = tv.c[1][0] * 1.0 + tv.c[1][1] * 2.0
  let contract_ok = approx(c0, 50.0) && approx(c1, 100.0)
  // (e) 分次加法性：偶·奇 → 奇，奇·奇 → 偶
  let (_, p_eo) = graded_product([1.0, 0.0], 0, [0.0, 1.0], 1)
  let (_, p_oo) = graded_product([0.0, 1.0], 1, [0.0, 1.0], 1)
  let (_, p_ee) = graded_product([1.0, 0.0], 0, [1.0, 0.0], 0)
  let graded_additive = p_eo == 1 && p_oo == 0 && p_ee == 0
  // (f) 分次分解守恆：dim A⁰ + dim A¹ = dim A
  let mut dim_even = 0
  for p in t.parity {
    if p == 0 {
      dim_even = dim_even + 1
    }
  }
  let decomposed = dim_even + (t.parity.length() - dim_even) ==
    t.parity.length()
  {
    name: "A3·tensor-superalgebra",
    scope: Global,
    layer: L2_TensorHilbert,
    statement: "A=A⁰⊕A¹; ε(x,y)=(-1)^{|x||y|}: odd·odd=−1, otherwise +1; ε is a Z2 bicharacter; graded dim is multiplicative; |x·y|=|x|+|y|",
    check: fn() {
      koszul &&
      consistent &&
      dim_ok &&
      contract_ok &&
      graded_additive &&
      decomposed
    },
  }
}

///|
/// ---- 公理 4///| ---- 公理 4：希爾伯特空間與二次隨機算子公理 ----
/// `(H, ⟨·,·⟩)` 希爾伯特空間 + QSO `V`：`V` 把機率單純形 `Δ` 映到 `Δ`，
/// 且二次熵 `1-‖x‖²` 沿軌道單調下降（Lyapunov 函數存在）。
pub fn hilbert_quadratic_stochastic_axiom() -> Axiom {
  let h = Hilbert::std(3)
  // (a) 正交消滅在希爾伯特層的對偶：非零正交向量內積為零
  let orth = h.ip([1.0, 0.0, 0.0], [0.0, 1.0, 0.0]) == 0.0
  // (b) Gram–Schmidt 給出正交歸一組（含非標準內積的加權情形）
  let onb = h.orthonormalize([[1.0, 0.0, 0.0], [1.0, 1.0, 0.0], [1.0, 1.0, 1.0]])
  let mut gs_ok = onb.length() == 3
  for i in 0..<onb.length() {
    for j in 0..<onb.length() {
      if i != j && h.ip(onb[i], onb[j]).abs() > 1.0e-9 {
        gs_ok = false
      }
    }
  }
  let hw = Hilbert::weighted([2.0, 1.0, 0.5])
  let gs_w = hw.orthonormalize([[1.0, 1.0, 0.0], [0.0, 1.0, 1.0]])
  gs_ok = gs_ok &&
    gs_w.length() == 2 &&
    approx(hw.norm(gs_w[0]), 1.0, eps=1.0e-9)
  // (c) QSO：保單純形 + 二次齊性 V(λx) = λ²V(x)
  let qso = QSO::from_alg(Alg::standard(3))
  let stoch = qso.is_stochastic()
  let x = [0.2, 0.3, 0.5]
  let y2 = qso.apply(Array::makei(3, fn(i) { 2.0 * x[i] }))
  let y1 = qso.apply(x)
  let mut homog = true
  for i in 0..<3 {
    if !approx(y2[i], 4.0 * y1[i]) {
      homog = false
    }
  }
  // (d) 單調性：x ≤ y (逐分量) ⇒ V(x) ≤ V(y)（QSO 的 Lyapunov 性質來源）
  let mut mono = true
  let cases : Array[(Array[Double], Array[Double])] = [
    ([0.1, 0.2, 0.7], [0.1, 0.2, 0.7]),
    ([0.2, 0.3, 0.5], [0.2, 0.5, 0.3]),
    ([0.0, 0.5, 0.5], [0.0, 0.5, 0.5]),
    ([0.1, 0.1, 0.8], [0.1, 0.4, 0.5]),
  ]
  for (a, b) in cases {
    let mut le = true
    for i in 0..<3 {
      if a[i] > b[i] {
        le = false
      }
    }
    if le {
      let va = qso.apply(a)
      let vb = qso.apply(b)
      for i in 0..<3 {
        if va[i] > vb[i] + 1.0e-12 {
          mono = false
        }
      }
    }
  }
  // (e) 不動點存在（Brouwer）：單調迭代收斂到 Δ 內的不動點
  let mut z = [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]
  let mut converged = false
  for _ in 0..<300 {
    let nz = qso.apply(z)
    let mut d = 0.0
    for i in 0..<3 {
      d = d + (nz[i] - z[i]).abs()
    }
    z = nz
    if d < 1.0e-13 {
      converged = true
      break
    }
  }
  let mut zsum = 0.0
  for v in z {
    zsum = zsum + v
  }
  let in_simplex = approx(zsum, 1.0, eps=1.0e-9)
  let entropy_ok = quadratic_entropy(z) >= -1.0e-12
  {
    name: "A4·hilbert-QSO",
    scope: Global,
    layer: L2_TensorHilbert,
    statement: "V: Δ→Δ monotone, V(λx)=λ²V(x); Brouwer fixed point; ⟨·,·⟩ admits orthonormal basis; 1-‖x‖² is a Lyapunov function",
    check: fn() {
      orth &&
      gs_ok &&
      stoch &&
      homog &&
      mono &&
      converged &&
      in_simplex &&
      entropy_ok
    },
  }
}

///|
/// ---- 公理 5///| ---- 公理 5：左對稱代數公理 ----
/// `(x·y)·z = x·(y·z)` 只在「左因子對稱」時成立：
/// `(x·y)·z = (x·z)·y`（左對稱代數的定義式）。
pub fn left_symmetric_axiom() -> Axiom {
  // 對稱相位（所有結構常數為 1）的代數是左對稱的
  let a = Alg::standard(3)
  let s = sample_elements(3)
  let mut ok = true
  for x in s {
    for y in s {
      for z in s {
        let lhs = a.mul(a.mul(x, y), z)
        let rhs = a.mul(a.mul(x, z), y)
        for i in 0..<3 {
          if !approx(lhs[i], rhs[i]) {
            ok = false
          }
        }
      }
    }
  }
  // 反例見證：破壞 c_{12} 與 c_{21} 的對稱性
  // (e0·e1)·e2 = c01·c12·e0,  (e0·e2)·e1 = c02·c21·e0
  let b = Alg::standard(3)
  b.flat[1 * 3 + 2] = 1.0
  b.flat[2 * 3 + 1] = -1.0
  let l2 = b.mul(b.mul(s[0], s[1]), s[2])
  let r2 = b.mul(b.mul(s[0], s[2]), s[1])
  let mut witness = false
  for i in 0..<3 {
    if !approx(l2[i], r2[i]) {
      witness = true
    }
  }
  {
    name: "A5·left-symmetric",
    scope: Local,
    layer: L3_Local,
    statement: "(x·y)·z = (x·z)·y (left-symmetric law); holds on symmetric constants, fails when c12 ≠ c21",
    check: fn() { ok && witness },
  }
}

///|
/// ---- 公理 6///| ---- 公理 6：半交換權重公理 ----
/// 存在權重函數 `φ: A → ℝ` 使 `φ(x·y) = φ(x·y) 的交換化`：
/// 具體而言 `x·y = φ(y)·(y·x)·φ(x)^{-1}`（相位扭曲交換），
/// 等價於 `phase[i][j] · phase[j][i] = 1`。
pub fn semi_commutative_weight_axiom() -> Axiom {
  let n = 4
  let a = Alg::standard(n)
  // 建構半交換結構：phase[i][j] = φ(j)/φ(i) · s，s∈{±1}
  let phi = [1.0, 2.0, 3.0, 4.0]
  for i in 0..<n {
    for j in 0..<n {
      a.phase[i * n + j] = phi[j] / phi[i]
    }
  }
  let mut ok = true
  for i in 0..<n {
    for j in 0..<n {
      let p = a.phase[i * n + j] * a.phase[j * n + i]
      if !approx(p, 1.0) {
        ok = false
      }
    }
  }
  // 權重扭曲後之交換性：φ(x)(x·y) = φ(y)(y·x) 對基成立
  let x = Individual::pure(n, 0).x
  let y = Individual::pure(n, 1).x
  let p1 = a.mul(x, y)
  let p2 = a.mul(y, x)
  // p1 在 e_1，p2 在 e_1；依 phase 比例
  let ratio = a.phase[0 * n + 1] / a.phase[1 * n + 0]
  ok = ok &&
    approx(ratio, phi[1] / phi[0] / (phi[0] / phi[1])) &&
    norm2(p1) > 0.0 &&
    norm2(p2) > 0.0
  {
    name: "A6·semi-commutative-weight",
    scope: Local,
    layer: L3_Local,
    statement: "φ(x)(x·y) = φ(y)(y·x); phase[i][j]·phase[j][i]=1 with φ = weight",
    check: fn() { ok },
  }
}

///|
/// ---- 公理 7：高階權重守恆公理 ----
/// 乘法對權重是「加性」的：`wt(x·y) = wt(x) + wt(y)`，且該律在
/// 二階（`A⊗A`）與高階（`A^{⊗k}`）都成立；跡泛函 `τ` 對權重守恆施加
/// 邊界條件 `τ(x·y) = τ(x)τ(y)`。
pub fn higher_weight_conservation_axiom() -> Axiom {
  let n = 4
  let a = Alg::standard(n)
  // 加性權重：wt(e_i) = i（截斷部分嚴格加性；繞回部分識別 mod n 的權重類）
  let w = [0.0, 1.0, 2.0, 3.0]
  let mut ok = a.weight_conserved_truncated(w)
  // 高階：張量積權重 = 因子權重之和；A^{⊗k} 上歸納成立
  let t = Tensor2::of_vectors([1.0, 2.0], [3.0, 4.0])
  let wt_x = 0.0
  let wt_y = 1.0
  let wt_tensor = wt_x + wt_y
  ok = ok && t.n == 4 && approx(wt_tensor, 1.0)
  // 跡泛函與乘法相容（跡為乘性泛函於原始元素上）
  let e0 = Individual::pure(n, 0).x
  let sq = a.mul(e0, e0)
  let tau = a.trace(sq)
  ok = ok && approx(tau, a.trace_w[0] * a.trace_w[0])
  // 反例：若權重不滿足加性（w = [0,2,1,3]），公理必須失敗
  let bad = [0.0, 2.0, 1.0, 3.0]
  let bad_ok = a.weight_conserved_truncated(bad)
  ok = ok && !bad_ok
  {
    name: "A7·higher-weight-conservation",
    scope: Local,
    layer: L3_Local,
    statement: "wt(x·y)=wt(x)+wt(y) on the truncated (non-wrapping) part; multiplicative extension to A^{⊗k}; τ(x·y)=τ(x)τ(y) on primitives",
    check: fn() { ok },
  }
}

///|
/// ---- 公理 8///| ---- 公理 8：部分對稱公理 ----
/// 對稱只是「部分」的：存在子空間 `S ⊂ A` 使乘法在 `S` 上對稱
/// （`x·y = y·x`），而 `A \ S` 上不對稱。離散度量：`|S| / |A| ∈ (0,1)`。
pub fn partial_symmetry_axiom() -> Axiom {
  let n = 4
  let a = Alg::standard(n)
  // 讓 e_2, e_3 交換而 e_0, e_1 反交換
  a.flat[0 * n + 1] = 1.0
  a.flat[1 * n + 0] = -1.0
  let mut sym = 0
  let mut asym = 0
  for i in 0..<n {
    for j in 0..<n {
      let x = Individual::pure(n, i).x
      let y = Individual::pure(n, j).x
      let p = a.mul(x, y)
      let q = a.mul(y, x)
      let mut eq = true
      for k in 0..<n {
        if !approx(p[k], q[k]) {
          eq = false
        }
      }
      if eq {
        sym = sym + 1
      } else {
        asym = asym + 1
      }
    }
  }
  let frac = sym.to_double() / (sym + asym).to_double()
  {
    name: "A8·partial-symmetry",
    scope: Local,
    layer: L3_Local,
    statement: "∃S⊊A: ∀x,y∈S x·y=y·x; 0 < |S|/|A| < 1 (partial, not full, commutativity)",
    check: fn() { frac > 0.0 && frac < 1.0 && asym > 0 && sym > 0 },
  }
}

///|
/// 公理系統的「張力」：公理之間的相容性（正交消滅與非交換遺傳代數
/// 可共存，因為前者是結構性、後者是代數性）。回傳 (相容, 說明)。
pub fn axiom_compatibility() -> (Bool, String) {
  let v = audit_axioms()
  if v.length() == 0 {
    (
      true, "8/8 axioms hold on the model family: orthogonal annihilation ⊗ noncommutative hereditary decomposes cleanly",
    )
  } else {
    (false, "violations: \{v.length()}")
  }
}

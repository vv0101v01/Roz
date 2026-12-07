///|
/// 演算法登錄表：每個演算法都由「定理 + 語法（74 種）」組合而成，
/// 因此可以回答「這個算法用了哪些語法、依據哪條定理、複雜度多少」。
pub(all) struct Algorithm {
  id : String
  name : String
  theorem : String
  syntaxes : Array[String]
  complexity : String
  note : String
  run : () -> String
}

///|
pub fn Algorithm::show(self : Algorithm) -> String {
  "\{self.id} \{self.name} | theorem \{self.theorem} | syntaxes \{self.syntaxes.join(",")} | \{self.complexity}"
}

///|
/// 由定理導出的演算法集（10 個）。
pub fn algorithm_catalog() -> Array[Algorithm] {
  [
    // A-01：滅絕機率（最小固定點）
    {
      id: "ALG-01",
      name: "extinction_by_minimal_fixed_point",
      theorem: "T3/T6",
      syntaxes: ["S13", "S39", "S40", "S03"],
      complexity: "O(iters·k)",
      note: "從 q=0 起以 q←G(q) 單調迭代；臨界情形用 secant(S40) 加速",
      run: fn() {
        let off : Array[Double] = [0.25, 0.25, 0.5]
        let q1 = extinction_probability(off, iters=5000)
        let q2 = secant(fn(x) { gw_mgf(off, x) - x }, 0.0, 0.4)
        "q(monotone)=\{q1} q(secant)=\{q2}"
      },
    },
    // A-02：分支過程 m 臨界判定與型別
    {
      id: "ALG-02",
      name: "branching_threshold_test",
      theorem: "T3",
      syntaxes: ["S03", "S13", "S16"],
      complexity: "O(k)",
      note: "m=G'(1)；m<1 次臨界、m=1 臨界（Var>0 才 q=1）、m>1 超臨界",
      run: fn() {
        let cases : Array[Array[Double]] = [
          [0.9, 0.1],
          [0.25, 0.5, 0.25],
          [0.25, 0.25, 0.5],
        ]
        let out : Array[String] = []
        for c in cases {
          let m = offspring_mean(c)
          let q = extinction_probability(c, iters=200000)
          out.push("m=\{m} ⇒ q≈\{q}")
        }
        out.join("; ")
      },
    },
    // A-03：LD 軌跡與半衰期
    {
      id: "ALG-03",
      name: "ld_trajectory_and_halflife",
      theorem: "T4/T5",
      syntaxes: ["S18", "S10", "S27"],
      complexity: "O(T)",
      note: "D_t=(1-r)^t D_0；半衰期由 ln(1/2)/ln(1-r) 給出",
      run: fn() {
        let d0 = 0.25
        let r = 0.1
        let mut t = 0
        let mut d = d0
        while d > d0 / 2.0 && t < 1000 {
          d = ld_decay(d0, r, t)
          t = t + 1
        }
        "D_0=\{d0} r=\{r} half-life≈\{t - 1} generations"
      },
    },
    // A-04：突變-選擇平衡與固定機率
    {
      id: "ALG-04",
      name: "mutation_selection_and_fixation",
      theorem: "T7/T8",
      syntaxes: ["S12", "S07"],
      complexity: "O(1)",
      note: "p̂≈μ/s；固定機率用 Kimura 公式（s=0 退化為 p0）",
      run: fn() {
        let phat = mutation_selection_equilibrium(1.0e-4, 1.0e-2)
        let f_neutral = fixation_probability(0.1, 100, 0.0)
        let f_sel = fixation_probability(0.1, 100, 0.01)
        "p̂=\{phat} P_fix(neutral)=\{f_neutral} P_fix(s=0.01)=\{f_sel}"
      },
    },
    // A-05：演化算子線性化 + 平衡分類
    {
      id: "ALG-05",
      name: "linearize_and_classify_equilibrium",
      theorem: "T12/T14",
      syntaxes: ["S19", "S30", "S32", "S35"],
      complexity: "O(iters·n² + n³)",
      note: "不動點迭代 → Jacobian → 譜半徑 → 穩定/中性/不穩定",
      run: fn() {
        let h = HereditarySystem::of(
          Alg::standard(3),
          mutation=0.02,
          recombination=0.2,
        )
        let x = h.fixed_point()
        let rho = spectral_radius(h.jacobian(x))
        let cls = classify_equilibrium(h)
        let xs = show_vec(x)
        "x*=[" + xs + "] ρ(J)=" + rho.to_string() + " ⇒ " + cls
      },
    },
    // A-06：遺傳系統五型分類
    {
      id: "ALG-06",
      name: "classify_hereditary_system",
      theorem: "T13",
      syntaxes: ["S24", "S26", "S27"],
      complexity: "O(n²)",
      note: "依 (正交性, 權重守恆, 對稱度) 三元組分類",
      run: fn() {
        let xs = [
          HereditarySystem::of(Alg::orthogonal(3)),
          HereditarySystem::of(Alg::standard(3), recombination=0.2),
          HereditarySystem::of(Alg::standard(3), recombination=0.9),
        ]
        let out : Array[String] = []
        for h in xs {
          out.push(classify_system(h))
        }
        out.join(" | ")
      },
    },
    // A-07：訓練多項式 → 訓練根
    {
      id: "ALG-07",
      name: "training_polynomial_roots",
      theorem: "T11",
      syntaxes: ["S03", "S05", "S31", "S34"],
      complexity: "O(n² + iters·n)",
      note: "Lagrange 插值 → Durand–Kerner → Vieta 校驗；亦可用伴侶矩陣的特徵值",
      run: fn() {
        let xs : Array[Double] = [0.0, 1.0, 2.0, 3.0]
        let ys : Array[Double] = [1.0, 0.0, 3.0, 0.0]
        let c = training_polynomial(xs, ys)
        let roots = training_roots(c)
        let rs : Array[String] = []
        for r in roots {
          rs.push(Show::to_string(r))
        }
        "T=[" + show_vec(c) + "] roots=[" + rs.join(", ") + "]"
      },
    },
    // A-08：正交分解（正交消滅的演算法化）
    {
      id: "ALG-08",
      name: "orthogonal_decomposition",
      theorem: "T1/T17",
      syntaxes: ["S50", "S08", "S20"],
      complexity: "O(nk²)",
      note: "Gram–Schmidt（SIMD 化）⇒ 正交基 ⇒ 代數的直和分解",
      run: fn() {
        let a = Alg::orthogonal(4, t=[1.0, 2.0, 3.0, 4.0])
        let basis : Array[Array[Double]] = []
        for i in 0..<4 {
          basis.push(a.mul(Individual::pure(4, i).x, Individual::pure(4, i).x))
        }
        let onb = gs_simd(basis)
        let mut s = ""
        for v in onb {
          s = s + "[" + show_vec(v) + "] "
        }
        "orthonormal basis of the image: " + s
      },
    },
    // A-09：記憶系統的譜
    {
      id: "ALG-09",
      name: "memory_kernel_spectrum",
      theorem: "T15",
      syntaxes: ["S31", "S30", "S10"],
      complexity: "O(k³)",
      note: "記憶核 → 伴侶矩陣 → 特徵值（記憶長度即增廣維度）",
      run: fn() {
        let kernel : Array[Double] = [0.5]
        let comp = companion([-kernel[0], 1.0])
        let ev = jacobi_eigenvalues(comp)
        "kernel=[" + show_vec(kernel) + "] ⇒ spectrum=[" + show_vec(ev) + "]"
      },
    },
    // A-10：QSO 熵流
    {
      id: "ALG-10",
      name: "qso_entropy_flow",
      theorem: "T16",
      syntaxes: ["S06", "S07", "S58"],
      complexity: "O(iters·n²)",
      note: "QSO 迭代 + 熵追蹤；收斂到最大熵點",
      run: fn() {
        let q = QSO::from_alg(Alg::standard(3))
        let mut x = [0.8, 0.1, 0.1]
        let e0 = entropy(x)
        for _ in 0..<40 {
          let y = q.apply(x)
          x = normalize_l1(y)
        }
        "H_0=" +
        e0.to_string() +
        " H_40=" +
        entropy(x).to_string() +
        " x_40=[" +
        show_vec(x) +
        "]"
      },
    },
  ]
}

///|
/// 演算法統計：確認登錄完整性並檢查所引用的語法都存在於 74 條目錄中。
pub fn algorithm_audit() -> (Int32, Array[String]) {
  let cat = syntax_catalog()
  let problems : Array[String] = []
  let algos = algorithm_catalog()
  for a in algos {
    for sid in a.syntaxes {
      let mut found = false
      for s in cat {
        if s.id == sid {
          found = true
        }
      }
      if !found {
        problems.push("\{a.id} references unknown syntax \{sid}")
      }
    }
    if a.theorem.length() == 0 {
      problems.push("\{a.id} has no theorem link")
    }
  }
  (algos.length(), problems)
}

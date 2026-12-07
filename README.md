# Doz — 遺傳代數 eDSL 與高級 IR 中端轉譯器（MoonBit）

[![doz-ci](https://github.com/vv0101v01/Roz/actions/workflows/ci.yml/badge.svg)](https://github.com/vv0101v01/Roz/actions/workflows/ci.yml)
[![tests](https://img.shields.io/badge/moon%20test-12%2F12%20%C3%97%203%20targets-brightgreen)]()

> **Doz** = 遺傳代數的可執行公理系統 + 74 種語法 + 定理／演算法引擎
> ＋ **把高級 IR 轉譯成 MoonBit／迴圈分支張量／型別可轉／普適特徵的中端**。
>
> 工具鏈：`moon 0.1.20261207` / `moonc v1.0.0-rc2+ca74ebe6d`（2026-12 最新穩定）
> CI：`moon fmt --check` → `moon check --deny-warn` → 三後端 `moon test` → 技術債預算 → 管線快照

```
moon test                        → 12/12 passed（wasm-gc / js / native 三後端）
moon check --deny-warn           → 0 warnings（CI 硬門檻）
moon run cmd/main                → 全鏈路報告（docs/report.txt）
moon run cmd/main -- midend      → 中端轉譯報告（docs/midend.txt）
moon run examples/run_expr -- "comm(e0,e1) + tau(e2*e3)"
```

---

## 1. 管線總覽

```
        Doz 原始碼（eDSL 表面語法）
              │
   ┌──────────┴─────────── 前端（front end）─────────────┐
   │ lexer → parser → ast tree → 高級 IR（Ir）            │
   └──────────┬──────────────────────────────────────────┘
              │
   ┌──────────┴─────────── 中端（mid-end）───────────────┐
   │ ① typecheck   Ir → DozType（純量/向量/張量合流）      │
   │ ② to_moonbit  Ir → 可編譯 MoonBit 源碼（SSA）         │
   │ ③ to_imp      Ir → 暫存器機 → 迴圈 / 條件分支 / 張量   │
   │ ④ cast        表示互轉（lossless / lossy 標註）        │
   │ ⑤ universal   Ir → 普適特徵（後端無關三地址碼＋契約）  │
   └──────────┬──────────────────────────────────────────┘
              │
   ┌──────────┴─────────── 後端目標 ──────────────────────┐
   │  MoonBit 函式庫（doz_eval / doz_compile_fn）          │
   │  三地址碼（常數摺疊 / CSE 去重 / 死碼清除 / 技術債）   │
   └──────────────────────────────────────────────────────┘
```

**等價性契約**：同一條式子的三條落地路徑必須給出同一個向量——
`AST 直譯 ≡ Imp（迴圈/張量）直譯 ≡ 三地址碼直譯`。
`verify_midend` 每次都驗，`moon test` 會失敗在漂移上。

---

## 2. 中端四種轉譯（題目要求逐項對應）

| 要求 | 實作 | 入口 |
|---|---|---|
| **轉譯成 MoonBit** | `Ir` 逐節點產出 SSA 語句（`bas/lit/vadd/a.mul/a.commutator/...`），輸出可直接貼回專案編譯 | `to_moonbit_full`、`docs/midend.txt`、`emitted_test.mbt` |
| **轉譯成迴圈條件分支與張量** | `Ir → Imp`（暫存器機）→ 印出 `for i,j in n×n { k := (i+j)%n; ... }`、`if d != 0 { ... }`、`if a.wrap { ... } else { ... }`；秩 1/2/3 張量收縮 | `to_imp` / `print_loops` / `run_imp` |
| **轉譯成型別可轉** | `DozType` 推導 + `join_ty` 合流（純量自動廣播到向量/張量）＋ `DozCast` 多型轉換＋`conversion_table` 的 lossless/lossy 標註 | `type_of` / `type_check` / `cast.mbt` |
| **轉譯成普適性特徵** | 後端無關的三地址碼 ＋ 效果分類（pure/read/alloc）＋ 可交給 `moon prove`/CI 的契約 | `to_universal` |

實際輸出（節錄，`moon run cmd/main -- midend`）：

```
── 6 moonbit ──
pub fn doz_gen(a : @doz.Alg) -> Array[Double] {
  let v1 = bas(a, 0)
  let v2 = bas(a, 1)
  let v3 = a.commutator(v1, v2)
  let v4 = bas(a, 2)
  let v5 = bas(a, 3)
  let v6 = a.mul(v4, v5)
  let v7 = lit(a, a.trace(v6))
  let v8 = vadd(v3, v7)
  ...
  v13
}

── 7 loops ──
for k in 0..<n { v1[k] := if k == 1 { 1.0 } else { 0.0 } }        // basis vector e1
for i,j in n×n { k := (i+j) % n; d := a.coef(i,j) - a.coef(j,i);
                 if d != 0 { v2[k] += d * v0[i] * v1[j] } }        // branch: non-commuting pairs
for i,j in n×n { k := (i+j) % n; v5[k] += a.flat[i*n+j] * ... }   // rank-2 tensor contraction
```

`emitted_test.mbt` 把產生出來的 MoonBit 源碼**逐字貼回專案**並斷言
`doz_gen(a) == 高級 IR 求值`——中端輸出不是「看起來像程式」，是真的可編譯。

---

## 3. 封裝成函式庫

```moonbit
// 一行搞定：解析 → 型別檢查 → 高級 IR → 執行 → 等價性驗證
let (ok, vec, notes) = @doz.doz_eval("comm(e0,e1) + tau(e2*e3)", @doz.Alg::standard(4))

// 或編譯成可重複呼叫的閉包
let f = @doz.doz_compile_fn("qso(e0*e1) + wt(e2)")
let y = f(@doz.Alg::orthogonal(4))

// 或直接取得生成的 MoonBit 源碼
let src = @doz.to_moonbit_full("doz_generated", @doz.ir_of(@doz.parse(code).0)).src
```

`examples/run_expr` 是函式庫 API 的最小可執行範例（CLI → Doz → 向量 → 生成的 MoonBit）。

---

## 4. 公理（8 條，可執行）／語法（74 種）／定理（19 條）／演算法（10 個）

* **公理**：正交消滅、非交換遺傳代數、高階張量與超代數、希爾伯特與 QSO（全域）；
  左對稱、半交換權重、高階權重守恆、部分對稱（局部）。
  `Axiom { name, scope, layer, check }`，`moon run cmd/main -- axioms` 逐條印 HOLD/VIOLATED。
* **語法**：`syntax_catalog()` = **74**（60 代數原生 + 14 硬體適配），含 `f64x2` FMA、
  分塊內積、SIMD Gram–Schmidt、`bitselect` 無分支混合、分塊轉置、`syntax_for_backend` 後端過濾。
* **定理**：19 條（T1–T18 附可重跑證據 + T19 明確標為猜想）。引擎曾自行抓出並修正三條
  假定理：`m=1` 臨界需 Var>0、`r=1/2` 只讓 LD 折半、`ε(a,b)ε(b,c)=ε(a,c)` 對 `(-1)^{ab}` 不成立。
* **演算法**：10 個（定理 → 語法 → 演算法），`algorithm_audit()` 驗證引用的語法 id 全存在。

---

## 5. 除錯 · 去重 · 減債 · 清死碼

`compiler.mbt` 的三地址碼階段做：常數摺疊、**CSE 去重**（含加法交換律正規化鍵）、
`comm(x,x)→0`、**死碼可達性分析**、`clean_program`；並把結果量化成可比較的分數：

```
src   : seq(qso(comm(e0,e1)) * 2 * (3+4) * (e1 + e2), e0) + sum([e0, e1, e0, e1])
before: nodes=23 regs=15 cse=6 folded=1 dead=6 · after: clean=10 ops
budget: dup=0.375 dead_ratio=0.375 score=0.4217
```

CI 用 `scripts/check_budget.py` 把這些數字變成門檻（`DOZ_MAX_DUP_RATIO=0.80` /
`DOZ_MAX_DEAD_RATIO=0.45` / `DOZ_MAX_DEBT_SCORE=0.60`），超標即紅燈。
第二個 demo 刻意注入死碼（`seq(..., e0)` + 重複 `e0`），死碼率 0.375 是預算內的預期值，
`clean_program` 會把 23 條指令清成 10 條——這正是「減債清死碼」被量測的地方。

---

## 6. CI（`.github/workflows/ci.yml`）

| job | 內容 |
|---|---|
| `build-test` | 矩陣 × {wasm-gc, js, native}：`moon fmt --check`、`moon check --deny-warn`、`moon test`、技術債預算 |
| `regression` | 重跑管線並比對 `docs/` 快照漂移；實際執行中端產生的 MoonBit 範例 |
| `library-api` | `doz_eval` / `doz_compile_fn` 冒煙測試 |

---

## 7. 專案結構

```
algebra.mbt      遺傳代數 Alg、複數、矩陣工具、wt_of
structure.mbt    張量、超代數 Koszul 符號、希爾伯特空間、QSO、熵
hereditary.mbt   演化算子、Jacobian、母函數、Galton–Watson、LD、漂變、訓練多項式/根
axioms.mbt       公理登錄與審計
axiom_impl.mbt   8 條公理的可執行實作（含反例見證）
edsl.mbt         Doz eDSL：Expr、運算子多載、eval 痕跡、simplify、Pipeline
compiler.mbt     lexer / parser / AST / 高級 IR / 三地址碼 / CSE / 死碼 / 技術債
midend.mbt       中端：型別、MoonBit 生成、Imp（迴圈/分支/張量）、普適特徵、管線
cast.mbt         型別可轉層（DozCast / broadcast / contract / vadd…）＋ 函式庫 facade
theorem.mbt      19 條定理 + 證據 + 反例搜尋
hardware.mbt     74 種語法目錄與硬體適配內核
algorithms.mbt   10 個演算法（定理 → 語法 → 演算法）
cmd/main         CLI 報告（axioms/theorems/syntax/algos/compile/midend/debt）
examples/run_expr 函式庫 API 範例
scripts/         gen_docs.sh、check_budget.py
```

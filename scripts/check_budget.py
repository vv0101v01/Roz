#!/usr/bin/env python3
"""Doz 品質預算檢查：把「去重率 / 死碼率 / 技術債分數」變成 CI 門檻。

用法：python3 scripts/check_budget.py debt.txt
環境變數：DOZ_MAX_DUP_RATIO / DOZ_MAX_DEAD_RATIO / DOZ_MAX_DEBT_SCORE
"""
import os
import re
import sys

MAXIMA = {
    "dup": float(os.environ.get("DOZ_MAX_DUP_RATIO", "0.80")),
    "dead_ratio": float(os.environ.get("DOZ_MAX_DEAD_RATIO", "0.40")),
    "score": float(os.environ.get("DOZ_MAX_DEBT_SCORE", "0.60")),
}


def parse(path):
    text = open(path).read()
    rows = []
    for line in text.splitlines():
        if "budget: dup=" not in line:
            continue
        v = dict(re.findall(r"(\w+)=([0-9.]+)", line))
        rows.append({k: float(v[k]) for k in ("dup", "dead_ratio", "score")})
    return rows


def main(path):
    rows = parse(path)
    if not rows:
        print("no budget line found in", path)
        return 1
    failed = 0
    for i, row in enumerate(rows):
        bad = [k for k in MAXIMA if row[k] > MAXIMA[k]]
        status = "OK" if not bad else "EXCEEDED " + ",".join(bad)
        print(f"case {i}: {row} limits {MAXIMA} -> {status}")
        failed += bool(bad)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "debt.txt"))

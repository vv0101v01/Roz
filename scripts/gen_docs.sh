#!/bin/sh
# 重新產生 docs/ 的管線快照（CI 會比對是否漂移）。
set -eu
mkdir -p docs
moon run cmd/main             > docs/report.txt
moon run cmd/main -- midend   > docs/midend.txt
moon run cmd/main -- syntax   > docs/syntax74.txt
moon run cmd/main -- theorems > docs/theorems.txt
moon run cmd/main -- debt     > docs/debt.txt
echo "docs/ regenerated"

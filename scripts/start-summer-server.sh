#!/usr/bin/env bash
# 启动 Summer 实时聊天后端（默认 0.0.0.0:8787，SQLite 持久化在 server/data/summer.sqlite）。
# 用法：bash scripts/start-summer-server.sh
# 环境变量：PORT（默认 8787）、HOST（默认 0.0.0.0）、DB_PATH（自定义 SQLite 路径）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT/server"

if [ ! -d node_modules ]; then
  echo "==> 首次运行，安装依赖（ws）..."
  npm ci
fi

export PORT="${PORT:-8787}"
export HOST="${HOST:-0.0.0.0}"
exec node --disable-warning=ExperimentalWarning src/index.js

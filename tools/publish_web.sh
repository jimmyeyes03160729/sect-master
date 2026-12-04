#!/usr/bin/env bash
# 把 Godot 專案匯出成網頁版，推到公開 repo sect-master-web（GitHub Pages）。
# 用法：tools/publish_web.sh [godot 執行檔路徑]
# 需求：Godot 4.3 與 4.3 匯出範本（web_nothreads_release.zip）；對 sect-master-web 有 push 權限。
set -euo pipefail

GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/web"
PAGES_REPO="https://github.com/jimmyeyes03160729/sect-master-web.git"
PAGES_DIR="$ROOT/build/pages"

echo "▶ 匯入資源"
"$GODOT" --headless --path "$ROOT/game" --import >/dev/null 2>&1 || true

echo "▶ 跑模擬測試"
"$GODOT" --headless --path "$ROOT/game" --script res://tests/sim_smoke.gd | tail -1 | grep -q PASS

echo "▶ 匯出網頁版"
rm -rf "$OUT" && mkdir -p "$OUT"
"$GODOT" --headless --path "$ROOT/game" --export-release "Web" "$OUT/index.html"
touch "$OUT/.nojekyll"

COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)"
echo "▶ 推到 sect-master-web（來源 commit ${COMMIT}）"
rm -rf "$PAGES_DIR"
git clone --depth 1 "$PAGES_REPO" "$PAGES_DIR" 2>/dev/null || { mkdir -p "$PAGES_DIR"; git -C "$PAGES_DIR" init -q -b main; git -C "$PAGES_DIR" remote add origin "$PAGES_REPO"; }
find "$PAGES_DIR" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
cp -R "$OUT"/. "$PAGES_DIR"/
git -C "$PAGES_DIR" add -A
NAME="$(git -C "$ROOT" log -1 --format='%an')"
EMAIL="$(git -C "$ROOT" log -1 --format='%ae')"
git -C "$PAGES_DIR" -c user.name="$NAME" -c user.email="$EMAIL" commit -q -m "網頁版更新：sect-master ${COMMIT}" || echo "（沒有變更）"
git -C "$PAGES_DIR" push -u origin main
echo "✔ 完成：https://jimmyeyes.com/sect-master-web/"

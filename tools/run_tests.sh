#!/usr/bin/env bash
# 跑全部無畫面測試。發佈網頁版前會自動執行（tools/publish_web.sh），也可以單獨跑。
# 用法：tools/run_tests.sh [godot 執行檔路徑]
#
# 為了不碰到真正的存檔，測試一律在暫存資料夾的專案副本裡跑，並依各測試的要求改 application/config/name
# （例如 start_screen_smoke 只肯在名稱以 sect-start- 開頭的專案執行）。
# 每個測試要「結束代碼 0 而且輸出裡有 PASS」才算通過；超過 TIME_LIMIT 秒沒結束算失敗
# （GDScript 的 assert 失敗時程式會停住不結束，所以一定要有時間上限）。
# 相容 macOS 內建的 bash 3.2 與 BSD 工具（不用 timeout、sed -i、關聯陣列）。
set -uo pipefail

GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TIME_LIMIT="${TIME_LIMIT:-300}"

# 「測試檔名:專案名稱」——專案名稱照各測試要求的開頭取
REQUIRED="
sim_smoke:sect-ci-sim
free_plots_smoke:sect-ci-plots
plot_type_ids_smoke:sect-ci-plot-types
overlord_smoke:sect-ci-overlord
elder_smoke:sect-ci-elder
spy_smoke:sect-ci-spy
star_smoke:sect-ci-star
grievance_smoke:sect-ci-grievance
tournament_smoke:sect-ci-tournament
technique_training_smoke:sect-ci-technique
sect_rivalries_ui_smoke:sect-ci-rivalries
business_layout_smoke:sect-business-layout-ci
founder_appearance_smoke:sect-founder-ci
member_rename_smoke:sect-rename-ci
start_screen_smoke:sect-start-ci
save_replace_smoke:sect-save-qa-ci
web_performance_smoke:sect-web-qa-ci
village_smoke:sect-ci-village
village_view_smoke:sect-village-ci
"
# 已知會失敗、還沒修好的測試：照跑、印結果，但不擋發佈（修好後搬到上面）
KNOWN_ISSUES="
"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/sect-tests.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
echo "▶ 建立測試用專案副本：$WORK"
cp -R "$ROOT/game" "$WORK/game"
"$GODOT" --headless --path "$WORK/game" --import >/dev/null 2>&1 || true

# 有時間上限地執行（perl 的 alarm 在 exec 後仍有效，時間到送 SIGALRM 結束 Godot）
run_limited() {
	perl -e 'alarm shift @ARGV; exec @ARGV' "$TIME_LIMIT" "$@"
}

FAILED=""
run_one() {  # $1 = 測試名稱，$2 = 專案名稱，$3 = 1 表示失敗要擋發佈
	local name="$1" app="$2" blocking="$3"
	local log="$WORK/$name.log"
	perl -pi -e 's/^config\/name=.*/config\/name="'"$app"'"/' "$WORK/game/project.godot"
	local start end code
	start=$(date +%s)
	run_limited "$GODOT" --headless --path "$WORK/game" --script "res://tests/$name.gd" >"$log" 2>&1
	code=$?
	end=$(date +%s)
	if [ "$code" -eq 0 ] && grep -q "PASS" "$log"; then
		printf "  ✔ %-28s %3ds\n" "$name" $((end - start))
		return
	fi
	local why="結束代碼 $code"
	[ "$code" -eq 142 ] && why="超過 ${TIME_LIMIT} 秒沒結束（可能是 assert 失敗卡住）"
	if [ "$blocking" = "1" ]; then
		printf "  ✘ %-28s %s\n" "$name" "$why"
		FAILED="$FAILED $name"
	else
		printf "  ! %-28s %s（已知問題，不擋發佈）\n" "$name" "$why"
	fi
	grep -E "FAIL|ERROR|SCRIPT ERROR|Assertion" "$log" | grep -v "ObjectDB instances\|resources still in use" | head -8 | sed 's/^/      /'
}

echo "▶ 跑測試"
for item in $REQUIRED; do
	run_one "${item%%:*}" "${item#*:}" 1
done
for item in $KNOWN_ISSUES; do
	run_one "${item%%:*}" "${item#*:}" 0
done

if [ -n "$FAILED" ]; then
	echo "✘ 測試沒過：$FAILED"
	exit 1
fi
echo "✔ 測試全部通過"

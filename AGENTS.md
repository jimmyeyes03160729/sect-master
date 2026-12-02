# 摸魚掌門人（sect-master）— AI 協作說明

這是手機豎屏的修仙宗門經營遊戲專案。所有 AI（Claude、Codex/ChatGPT、Gemini、OpenCode）進到這個資料夾，都先讀這份檔案。

## 開工前必讀

1. `docs/GDD.md`：完整企劃書，所有設計決策以它為準。
2. 線上最新版企劃書：https://claude.ai/artifact/9kW1gSsWgUUnof8CFdVzV3
   - `docs/GDD.md` 是匯出的副本；兩邊不一致時，先問使用者以哪邊為準，不要自己猜。

## 目前進度

- 階段：**第 1 階段「核心原型」— 第一版可跑，等使用者實測**
- 第 1 階段範圍：宗門地圖與建築、5 名弟子 AI 走動、即時時間與月結算、指派與偷懶
- 過關條件：弟子自己行動，而且看起來好笑
- 已完成：宗門地圖（佔位像素圖）、5 名弟子效用 AI（幹活／摸魚／睡覺／偷練／八卦／下山）、尋路走動、月結與納貢、指派職司、「盯著他」、日誌、時間暫停與 1/2/4 倍速
- 網頁試玩版：https://jimmyeyes.com/sect-master-web/ （公開 repo `sect-master-web` 只放匯出結果）
- 還沒做：手機實機回饋、存檔、正式美術素材

## 怎麼跑

- 用 Godot 4.3 以上打開 `game/project.godot`，按 F5。
- 無畫面模擬測試（改了平衡數值一定要跑）：
  `godot --headless --path game --script res://tests/sim_smoke.gd`，最後要印出 PASS。
  第一次跑之前先 `godot --headless --path game --import` 匯入資源。
- 更新網頁試玩版：`tools/publish_web.sh <godot 執行檔>`（會先跑模擬測試，再匯出 Web〔無執行緒版，GitHub Pages 可直接跑〕並推到 `sect-master-web`）。
- 截圖檢查（需要顯示環境，Linux 可用 xvfb-run）：
  `godot --path game --rendering-driver opengl3 --resolution 360x640 --script res://tests/screenshot.gd -- <輸出資料夾>`

## 程式架構

- `game/scripts/sim/`：模擬層（`SectSim`、`Disciple`），不碰任何畫面節點，只回傳事件與翻譯 key。
- `game/scripts/view/`：表現層（`main.gd` 主畫面、`SectMap` 地圖與尋路、`DiscipleSprite` 小人、`PixelArt` 佔位像素圖）。
- `game/scripts/core/game_data.gd`：讀 `game/data/*.json`。
- 平衡數值全部在 `game/data/`：`activities.json`（弟子 AI 打分）、`traits.json`（個性）、`jobs.json`（職司產出）、`economy.json`（價格、月俸、納貢、AI 參數）、`events.json`（日誌文案與下山結果）、`map.json`（宗門地圖）。
- 翻譯表：`game/i18n/strings.csv`（keys, zh_TW, zh_CN, en）。新增文字一定要加 key，不要把中文寫死在程式碼裡。en 欄位留空會自動退回繁中。
- 美術：正式素材登記在 `game/data/art.json`，由 `ArtLibrary` 讀取；沒登記的部分自動退回 `PixelArt` 程式佔位圖。規格見 `docs/ART_SPEC.md`，AI 生圖一律先用 `tools/pixelize.py` 轉成真像素圖（調色盤 `tools/palette.hex`）。
- 字型：`game/assets/fonts/cubic_11.ttf`（俐方體11號，像素中文字型，免費可商用，授權見同資料夾）。

## 不可違反的已定決策

- 引擎 Godot 4 + GDScript；手機固定豎屏；單機買斷、無課金。
- 模擬層與表現層分離：模擬層以「每日 tick」推進、不依賴畫面，要能無畫面高速跑。
- 事件、功法、法寶、姓名、戰報句型一律放資料檔，不寫死在程式碼。
- 所有顯示文字走翻譯表：繁體中文為主，預留簡中、英文欄位。
- 16×16 像素素材，宗門地圖預設放大 2~3 倍顯示。
- 掌門死亡 = 遊戲結束；但戰敗先走「戰敗緩衝」事件，不直接死。
- 所有角色都沒有壽命限制。
- 沒有名聲系統，只有正魔指數（內部 -100~+100，畫面只顯示 偏正／中立／偏魔）。
- 單一存檔、自動覆寫、不能讀檔重來。

## 協作規則

- 改設計前先改 `docs/GDD.md`，並在下方「變更紀錄」留一行；不要只改程式碼讓設計和實作脫節。
- 交付程式碼時給完整可替換的檔案，不要只給片段。
- 先做能在手機上實測的 MVP，再擴充功能。
- 開工前先看「變更紀錄」最後幾行，避免覆蓋其他 AI 尚未完成的工作。

## 資料夾結構

```
sect-master/
├─ AGENTS.md / CLAUDE.md / GEMINI.md   AI 協作說明（內容相同）
├─ docs/GDD.md                          企劃書
└─ game/                                Godot 專案
   ├─ data/                             平衡數值與事件資料（JSON）
   ├─ i18n/                             翻譯表
   ├─ scripts/sim|view|core/            模擬層／表現層／共用
   ├─ scenes/                           場景
   └─ tests/                            無畫面測試與截圖腳本
tools/publish_web.sh                    匯出並發佈網頁試玩版
tools/pixelize.py, palette.hex          AI 生圖轉真像素圖、專案調色盤
docs/ART_SPEC.md                        美術規格書（給 Gemini）
build/                                  匯出暫存（不進 git）
```

## 變更紀錄

- 2026-12-02 Claude：建立資料夾，放入企劃書 v0.1 與本說明。
- 2026-12-02 Claude：第 1 階段核心原型第一版（Godot 4.3）。資料檔改放在 `game/data/`（Godot 只能讀專案資料夾內的檔案）。原型的 1 倍速暫定 1 天 = 3 秒（`main.gd` 的 `DAY_SECONDS`），讓弟子走得到目的地；企劃書原本建議 1 天 ≈ 1 秒，實測後再定。
- 2026-12-02 Claude：加入 Web 匯出設定（`game/export_presets.cfg`）與 `tools/publish_web.sh`，網頁試玩版放在公開 repo `sect-master-web` 的 GitHub Pages。
- 2026-12-02 Claude：加入美術素材系統（`data/art.json` + `ArtLibrary`，可逐張替換）、`tools/pixelize.py`、`docs/ART_SPEC.md`。美術方向：以 CC0 素材包 Ninja Adventure 為基底，修仙特有素材由 Gemini 生成。
- 2026-12-02 Claude：套用 Ninja Adventure 素材（地面、小路自動拼接、樹、建築、9 種弟子外觀）；調色盤改由素材包統計產生。

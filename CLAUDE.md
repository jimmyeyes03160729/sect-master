# 摸魚掌門人（sect-master）— AI 協作說明

這是手機豎屏的修仙經營遊戲專案（第 2 版「修仙村物語」，照開羅《冒險村物語》的玩法）。所有 AI（Claude、Codex/ChatGPT、Gemini、OpenCode）進到這個資料夾，都先讀這份檔案。

## 開工前必讀

1. `docs/GDD.md`：完整企劃書，所有設計決策以它為準。
2. 線上最新版企劃書：https://claude.ai/artifact/9kW1gSsWgUUnof8CFdVzV3
   - `docs/GDD.md` 是匯出的副本；兩邊不一致時，先問使用者以哪邊為準，不要自己猜。

## 目前進度

- 2026-12-05 使用者決定**刪除整個第 1 版**（正面俯視宗門與 SectSim、長老、比武、上級宗門、臥底、升星、功法、事件卡等全部系統、舊資料、舊美術、舊測試）。舊東西都在 git 歷史裡（刪除前最後一版是 commit ff236ba），要參考時用 `git show ff236ba:<路徑>` 看，不要直接搬回來，照第 2 版玩法重新設計。
- 已完成（第 2 版）：
  - 開場三頁（健康忠告、摸魚工作室、水墨主標題），「繼續經營」「創立宗門」（已有存檔要按兩次）。
  - 等角地圖（整片草地與石板路貼圖、浮島邊緣）、拖曳與縮放、建造選單與擺放預覽、拆除、開墾。
  - 散修上山消費與滿意度、宗門人氣、收散修為弟子、弟子上工產出／摸魚／睡覺、月俸、組合、引導式開放（5 步）、頭上跳字、自動存檔。
- 網頁試玩版：https://jimmyeyes.com/sect-master-web/ （公開 repo `sect-master-web` 只放匯出結果）
- 已完成 ④ 出任務（競技場自動戰鬥，等角視角）、⑤ 轉職裝備、參悟、小目標、排行榜、妖獸攻山門、⑥ 事件卡、上級宗門、比武、掌門技能。、更多元的建築（第十四批）。

## 怎麼跑

- 用 Godot 4.3 以上打開 `game/project.godot`，按 F5。
- 全部無畫面測試（改了程式或平衡數值一定要跑）：`tools/run_tests.sh <godot 執行檔>`。
  會把 `game/` 複製到暫存資料夾、依各測試要求改專案名稱再跑，不會碰到真正的存檔；每個測試要結束代碼 0 且印出 PASS，超過 300 秒（`TIME_LIMIT`）沒結束算失敗。
  新增測試時，把「測試檔名:專案名稱」加進腳本裡的 `REQUIRED` 清單；已知會失敗、暫時不擋發佈的放 `KNOWN_ISSUES`（目前沒有）。
  只跑模擬測試：`godot --headless --path game --script res://tests/village_smoke.gd`（第一次先 `--import`）。
- 更新網頁試玩版：`tools/publish_web.sh <godot 執行檔>`（先跑 `tools/run_tests.sh`，有任何測試沒過就停止；全過才匯出 Web〔無執行緒版〕並推到 `sect-master-web`）。
- 截圖檢查（需要顯示環境，Linux 可用 xvfb-run；要在專案名稱改成 `sect-village-` 開頭的副本跑）：
  `godot --path <副本> --rendering-driver opengl3 --resolution 360x640 --script res://tests/village_view_smoke.gd -- <輸出前綴>`

## 程式架構

- `game/scripts/sim/village_sim.gd`（`VillageSim`）：模擬層。格子佔用、AStarGrid2D 尋路、散修、弟子、人氣、組合、引導式開放、`to_save()／load_save()`（新增欄位要加進 `SAVE_FIELDS`）。不碰畫面節點，`tick(dt)`（單位：天）回傳事件陣列。
- `game/scripts/sim/battle_sim.gd`（`BattleSim`）：出任務的競技場自動戰鬥，固定步長、可無畫面跑完。
- `game/scripts/view/`：`battle_view.gd`（等角競技場畫面）、`monster_sprite.gd`（怪物替代圖）、`main.gd`（入口：開場三頁 → 修仙村）、`start_screen.gd`（開場三頁）、`village.gd`（修仙村主畫面：等角地圖、相機、建造、面板、提示卡、存檔 `user://village_save.dat`）、`village_char.gd`（角色）、`float_text.gd`（頭上跳字）、`nine_style.gd`（手繪 UI 九宮格）。
- `game/scripts/core/`：`game_data.gd`（讀 `data/names.json`、`data/village.json`）、`sect_audio.gd`（音樂與音效，autoload `SectAudio`）。
- 平衡數值全部在 `game/data/village.json`（建築、裝飾、組合、引導步驟、散修、人氣、弟子、戰鬥 combat、怪物 monsters、任務地點 missions）；`names.json` 姓名；`art.json` 美術索引（`iso` 建築與裝飾、`looks` 角色外觀）。
- 翻譯表：`game/i18n/strings.csv`（keys, zh_TW, zh_CN, en）。新增文字一定要加 key（第 2 版用 `V_` 開頭），不要把中文寫死在程式碼裡。en 欄位留空會自動退回繁中。
- 美術：Gemini 原圖放 `art_src/`（`iso/`、`chars_v2/`、`brand/`、`ui/`）；`tools/process_iso.py`（建築與裝飾）、`tools/process_chars_v2.py`（角色）切圖到 `game/assets/art/hand/`；地面貼圖由 `tools/make_ground.py` 產生。規格見 `docs/ART_SPEC.md`。
- 字型：`game/assets/fonts/jf-openhuninn-2.1.ttf`（jf open 粉圓，SIL OFL 1.1，可商用）；標題毛筆字子集 `sect-title-brush.ttf`。

## 不可違反的已定決策

- 引擎 Godot 4 + GDScript；手機固定豎屏；單機買斷、無課金。
- 模擬層與表現層分離：模擬層不依賴畫面，要能無畫面高速跑。
- 數值、姓名等一律放資料檔，不寫死在程式碼；所有顯示文字走翻譯表（繁中為主，預留簡中、英文）。
- 第 2 版是「修仙村物語」：照《冒險村物語》的玩法（散修上山消費、收為弟子、自由擺放地圖與組合、出任務進競技場自動戰鬥、一個月約 1 分鐘），見 GDD。
- 美術：軟萌厚線 2D 手繪風、斜 45 度等角視角；地面用整片貼圖，不用一格一格的地塊（使用者覺得像鱗片）。
- 開局是引導式：一開始只有「建造」「弟子」，完成小目標才逐步開放。
- 有「宗門人氣」；所有角色都沒有壽命限制。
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
├─ docs/ART_SPEC.md                     美術規格書（給 Gemini）
└─ game/                                Godot 專案
   ├─ data/                             village.json、names.json、art.json
   ├─ i18n/                             翻譯表
   ├─ scripts/sim|view|core/            模擬層／表現層／共用
   ├─ scenes/                           main.tscn（入口）、village.tscn
   └─ tests/                            無畫面測試與截圖
tools/publish_web.sh                    匯出並發佈網頁試玩版（發佈前先跑 run_tests.sh）
tools/run_tests.sh                      全部無畫面測試（隔離專案副本、時間上限）
tools/process_iso.py、process_chars_v2.py、make_ground.py、process_art.py（共用去背切圖）
art_src/                                Gemini 原圖（底稿）
build/                                  匯出暫存（不進 git）
```

## 變更紀錄

- 2026-12-02 Claude：建立資料夾，放入企劃書 v0.1 與本說明。
- 2026-12-02 Claude：第 1 階段核心原型第一版（Godot 4.3）。資料檔改放在 `game/data/`（Godot 只能讀專案資料夾內的檔案）。原型的 1 倍速暫定 1 天 = 3 秒（`main.gd` 的 `DAY_SECONDS`），讓弟子走得到目的地；企劃書原本建議 1 天 ≈ 1 秒，實測後再定。
- 2026-12-02 Claude：加入 Web 匯出設定（`game/export_presets.cfg`）與 `tools/publish_web.sh`，網頁試玩版放在公開 repo `sect-master-web` 的 GitHub Pages。
- 2026-12-02 Claude：加入美術素材系統（`data/art.json` + `ArtLibrary`，可逐張替換）、`tools/pixelize.py`、`docs/ART_SPEC.md`。美術方向：以 CC0 素材包 Ninja Adventure 為基底，修仙特有素材由 Gemini 生成。
- 2026-12-02 Claude：套用 Ninja Adventure 素材（地面、小路自動拼接、樹、建築、9 種弟子外觀）；調色盤改由素材包統計產生。
- 2026-12-02 Claude：美術改為使用者定案的軟萌厚線手繪風（正面 3/4 俯視）：新增 `tools/process_art.py`，套用 Gemini 第一批素材（建築、樹、池塘、靈田、地塊、4 套角色、狀態圖示）；角色會坐下摸魚、躺下睡覺，頭上改用狀態圖示；字型改 jf open 粉圓；移除 Ninja Adventure 與像素工具。資源圖示「宗門令牌」改為貢獻點（沒有名聲系統）。
- 2026-12-02 Claude：介面大改：地圖鋪滿全畫面；上方浮動資源條（靈石圖示、日期與正魔、單鍵切換速度）；下方大按鈕（弟子／日誌）＋最新一句日誌；面板從下方拉出；角色卡改為置中卷軸、玉框頭像、彩色數值條。UI 外框使用 Gemini UI 套件（`NineStyle` 九宮格縮放）。
- 2026-12-02 Claude：套用 Gemini 第二批：無縫石板路（自動接成直路／轉角／T 字／十字，草色自動對齊草地）、3 種外門弟子外觀（髮髻、雙丸子頭、馬尾，走路幀改善）。地圖小路重新規劃，連到大殿、靜室、煉丹房、弟子房、池塘與山門。
- 2026-12-02 Claude：套用 Gemini 第三批：女煉丹師、女內門弟子（`job_skins` 同職司多款時依弟子編號輪流）、底部按鈕專屬圖示（弟子頭像、卷軸）。
- 2026-12-02 Claude：修正角色切圖：Gemini 角色表的格子不等高，改成切線自動吸附到最空的位置（`grid_cuts`），弟子不再被切掉下半身。
- 2026-12-02 Claude：執法長老（GDD「長老」一節已補）：任命後自動巡邏抓摸魚／睡覺／八卦的人，作風依個性（鐵面無私、見錢眼開會收紅包、自己也摸魚、公事公辦），門規罰法四選一（訓話、罰抄、扣月俸、掃茅廁），數值在 `economy.json` 的 `enforcer`。抓到時有驚嘆號、紅色「抓到了！」印章、畫面輕震、被抓的人冒冷汗發抖（程式替代圖，Gemini 素材規格見 ART_SPEC 第五批）。另外加入心情每日往平常值回拉（`ai.mood_regen` 0.03），否則有人管也拉不高幹活比例。
- 2026-12-02 Claude：使用者定案宗門建築採「固定地基＋四級升級」，不做自由擺放；GDD 新增「宗門建築」一節，ART_SPEC 新增第六批（6 種建築各 4 級＋空地基與施工鷹架）。尚未實作。
- 2026-12-02 Claude：實作宗門建築（GDD「宗門建築」）：新開局只有破議事大廳與破山門，其他是空地基；點建築開建築卡，可建造／升級（議事大廳等級＝上限、一次只能蓋一棟、雜役上工才推進、有工地時雜役不產出收入）；四級外觀、空地基、鷹架都用 Gemini 第六批圖；職司的地點沒蓋時不能上班；1 級＝原本的產量基準，升級是加成；破爛建築隨機出事。地圖整體往下移 2 格，讓豪華大殿不被畫面上緣切掉。開局靈石 120→200。另套用第五批：執法長老外觀、驚嘆號／印章／冷汗圖示。`tools/process_art.py` 新增 `--only levels`（一列四等級切圖 `split_row`）。測試改為：平衡測試先把建築設成 1 級；另加「新開局自動蓋房子」一年模擬。
- 2026-12-02 Claude：使用者回饋「山門應該在前」「摸魚太兇、長老也在摸」：山門改成跟弟子一起依 y 排序（map.json `front: true`），站後面的護衛會被擋住，護衛站位加寬到兩側；上班地點沒蓋的弟子改去打雜（有工地就到工地幫忙，`effective_job`），不再整天閒著；執法長老除「自己也摸魚」作風外會以身作則（`enforcer.elder_self_discipline` 25）；幹活基礎分 38→44、摸魚 26→22、沒弟子房的心情懲罰 -0.2→-0.1。整體幹活約 60%→67%、摸魚 18%→14%。
- 2026-12-02 Claude：自動存檔（`SaveGame`，月結、建築完工、事件卡選完、玩家下指令、App 切到背景時覆寫；讀檔後亂數也接續，測試會驗證「存檔讀回再跑半年」結果一致）。事件卡系統：`stories.json`（條件、主角挑選、選項花費／庫存需求、成功率、效果）＋首批 31 個事件（弟子之間、宗門出事、外人上門、上級宗門）；平均每月約 2 張，跳卡時時間暫停，結果寫進日誌。原稿在 `tools/stories_src.py`。LOC_HALL 改叫「議事大廳」。
- 2026-12-02 Claude：使用者要求弟子顯示姓名：腳下半透明名牌（相鄰格子錯開高度，被選中的人換青玉色；畫在弟子自己身上，所以站在山門後面會被山門擋住，不會蓋到建築）。底部新增「設定」按鈕與設定頁（`Settings`，可關閉名牌），「放棄宗門，重開一局」從日誌搬到設定頁。
- 2026-12-02 Claude：套用 Gemini 第七批：6 套新弟子外觀加入一般外觀池（`art.json` 的 `disciple_skins`）、8 張事件橫幅插圖（`art.json` 的 `events` 群組，key 是事件 id；`process_art.py --only events`）。招收弟子：弟子房容量（`buildings.json` 的 `dorm_capacity`：5/7/10/14/20）、四種來源的候選人資質與忠誠（`economy.json` 的 `recruit.profiles`）、3 個招收事件（上門拜師、撿孤兒、人牙子，事件效果 `recruit`）、議事大廳卡片上可辦收徒大會（30 靈石、冷卻 120 天、3 位候選人挑選）。弟子新增 `look` 欄位決定外觀（候選人預覽＝收下後的樣子）。
- 2026-12-02 Claude：城鎮買賣與四類產業（GDD「經濟」一節補了「第 2 階段先做的版本」）：丹藥與靈草改放倉庫、不再月底自動賣（雜役打零工照舊）；賣給收貨商人（七成價、立刻拿錢）或派行商（新職司 `merchant`）去山下小鎮／青石城，有需求起伏、賣多壓價、遇劫、貪財私吞；任務榜每月 3 個委託（接案 4 種、黑道 3 種，宗門越偏魔黑道越多），派人出門用 `Disciple.errand` 記錄、回來時結算，成功率看戰力；黑道結仇（`grudge`）會觸發 2 個報復事件。底部按鈕改成 弟子／經營／日誌／設定。測試加入自動賣貨與接任務的策略。
- 2026-12-02 Claude：使用者要求「設施多一點、地圖大一點、弟子數值多元、藏經閣、掌門也有數值、氣運龍脈、香火信仰」，選擇：拖曳＋雙指縮放、7 種新設施全做、信仰只給掌門、弟子加根骨＋五行＋技藝＋志向。GDD 補了掌門數值、「功法與藏經閣」「宗門氣運與龍脈」「香火與信仰」三節、新設施表（本地與線上版都改）；ART_SPEC 第八批。實作：地圖 11×15→19×26（`map.json` 重排）、`main.gd` 相機（`_zoom`／`_pan`、`_apply_camera`、`_zoom_at`，放開手指沒拖動才算點擊）、建築沒有該等級圖時畫空地基＋名牌（空地基也標名字）；`Disciple` 新欄位 constitution／element／skills／ambition／technique／tech_levels／tech_progress；`SectSim` 新增 master、library、book_offers、faith、fortune、vein_element（都在 SAVE_FIELDS）；新職司 煉器師／馴獸師／符師／演武、新活動「練武」、新產品 法器／靈獸／符籙；4 個新事件（洞府奇遇、落魄書生換書、錦鯉躍龍門、天狗食日），魔功秘笈與老乞丐事件會給功法。
- 2026-12-02 Claude：套用 Gemini 第八批：7 種新設施四級圖（`process_art.py` 的 LEVELS；原圖檔名 arena→training、shrine→temple、beast_garden→beast）、新版掌門角色表（sect_master_v2）、介面小圖示（香火、氣運、龍脈、四階功法書；HUD 靈石旁顯示信仰、掌門卡與議事大廳卡的氣運龍脈、功法清單與書鋪的書本圖示）。
- 2026-12-02 Claude：掌門卡功法清單：按鈕移到功法名稱下一行、文字縮短（「升第 N 層・X 信仰」）、不換行，修正按鈕文字擠成兩行。
- 2026-12-02 Claude：比武（GDD 新增「比武」一節；「總覽」戰鬥列改成一對一用畫面、多人戰爭仍是文字戰報）：`DuelSim`（模擬層，固定 0.1 秒一步，可無畫面跑完）、`DuelView`（俯視擂台、紅青兩方狀態列、法術飛彈、符咒爆炸、落雷、護盾、刀光、傷害數字、圍觀弟子、戰況文字、1x/2x、跳到結果、掌門叫停、求饒選擇），數值在 `duel.json`，戰鬥功法招式在 `techniques.json` 的 `duel`。點到為止：傷害 ×0.75、半血認輸、最多帶 2 張符、不准魔功、好鬥或偏魔的人可能下黑手、同一人 10 天一次；生死格鬥：全力、殘血拼命、最多 5 張符、膽小的人會求饒、輸的人戰死除名（`remove_disciple`）、全宗心情下降。入口：演武場卡片「比武」、事件「為了茅廁大打出手」改成上台比劃、新事件「生死狀」。測試加比武檢查（點到為止不死人、強者勝率、除名、冷卻）。ART_SPEC 第九批（擂台、出招姿勢、法術特效）。
- 2026-12-05 Antigravity：2× 高清畫質升級＋分區地景美化＋自由擴建複數工作設施。`tools/process_art.py` 將場景／建築／地塊／物件／圖示／特效改為 `PPU = 8`（角色維持 `CHAR_PPU = 4` 以相容 `appearances.json` 紙娃娃切圖），`art.json` 與 `project.godot` 改為 `TEXTURE_FILTER_LINEAR_WITH_MIPMAPS`，大型貼圖改用 Lossy WebP 0.85 壓縮以瘦身網頁版。`map.json` 新增分區地景（`zones`：上院仙臺石階與矮石欄、工坊夯土院落、靈谷濕土與蓮池水氣、南側擴建平臺），更換全新手繪八角太極石廣場 `plaza.png`，`sect_map.gd` 補建築與樹木柔和陰影、山嵐邊緣與飄落桃花瓣。`buildings.json` 將所有非唯一生產／生活地基統一為自由工坊空地（7 塊）與靈土空地（6 塊），新增軟工位上限（`work_slots: [0,2,3,4,5]`、超員擁擠遞減 `crowding_mult_per_extra: 0.85`）、單一雜役施工（`max_builders: 1`）、同類多座自動甲／乙編號（`plot_suffix_key`），以及弟子房拆除床位防呆、升級容量預覽修正、事件卡 `max_building_level` 與龍脈滿級聚靈陣防呆。新增 `game/tests/free_plots_smoke.gd`。
- 2026-12-05 Claude：修正自由地基「設施類型」與「地基 id」混用（Code Review 第 1～3 點）：`building_mult(table, btype)` 參數改為設施類型、一座都沒蓋回傳 0 級值（原本煉丹房不在同名地基上時產出為 0、同名地基蓋別的設施時倍率錯、弟子房心情加成錯）；`max_building_level` 只算真的蓋了該設施的地基（事件卡條件）；新增 `is_building_type()`、`stand_location()`（施工雜役站工地、同類多座依編號分散、沒有該設施時不走進別的設施而去廣場），`main.gd` 的 `_resolve_sprite_loc` 改呼叫它；活動的 needs_building 改用 `max_building_level`。新增測試 `tests/plot_type_ids_smoke.gd`（失敗會印 FAIL 並 exit 1）。
- 2026-12-05 Claude：Code Review 第 4～7 點：(4) 擁擠改成工位內全效、超出的第 i 人效率 ×0.85^i（`crowding_mult` 回傳平均效率，加人總產出只增不減，拿掉 ×0.4 下限 `crowding_min_mult`）；同類多座每多一座 `extra_building_bonus` 0.35→0.1，多蓋的主要好處是工位。(5) 施工每天最多 `max_builders`（1→2）名雜役，改為真的讀設定；名單 `construction.builders` 每天重排，選了上工的雜役先到先得，排到的人摸魚或受傷時自動遞補。(6) 建築、地塊、物件 92 個圖片匯入設定開啟 mipmap（縮小地圖不再閃爍雜點，匯入後約 +1.6 MB）。(7) `SaveGame`：改名覆蓋失敗時先刪舊檔再改名；正式存檔不見時讀暫存檔；`delete()` 兩個都刪。GDD「宗門建築」自由擴建一段同步更新。新增測試 `tests/save_replace_smoke.gd`（要在 app 名稱以 sect-save-qa- 開頭的隔離副本跑），`plot_type_ids_smoke.gd` 加擁擠單調與施工遞補檢查，`free_plots_smoke.gd` 的期望值改從設定檔算。
- 2026-12-05 Claude：發佈前檢查補強：新增 `tools/run_tests.sh`（12 個無畫面測試，在暫存專案副本裡依各測試要求改專案名稱再跑，不碰真存檔；結束代碼 0 且有 PASS 才算過；用 perl alarm 設 300 秒上限，assert 卡住也會判失敗；相容 macOS bash 3.2）。`tools/publish_web.sh` 改呼叫它，任何測試沒過就不匯出、不推送。`web_performance_smoke`（靜態池塘會觸發整張地圖重畫）是已知問題，放在 `KNOWN_ISSUES` 照跑不擋發佈。
- 2026-12-05 Claude：上級宗門與守山門之戰（使用者選：做擺脫附庸、弟子會戰死但機率低、掌門可選擇出戰先不做真死；GDD「外交與戰爭」「戰敗緩衝」補第 2 階段版本，本地與線上版都改）。`OverlordRules`（`scripts/sim/overlord_rules.gd`，靜態函式，狀態在 `SectSim` 的 vassal／displeasure／tribute_now／tribute_debt／tribute_withheld／overlord_war／ransom_due／last_war_report 等，都在 `SAVE_FIELDS`）：月結自動繳貢金、繳不出或暫緩記欠款並升不滿；送禮、補繳、贖身（貢金 ×20＋欠款，不滿 60 以下）、翻臉獨立；不滿滿 100 宣戰、10 天後兵臨山門（`tick_day` 停住等玩家）；三回合兩兩對打、山門／龍脈／符籙加成、膽小臨陣脫逃、以弱勝強、戰死約 7%、忠誠高的替人擋刀；打輸被搶、貢金加重；掌門倒下且打輸走戰敗緩衝（重傷、被俘跳「贖回掌門」卡、弟子救主、跌境、臣服）。事件卡新增 6 張（加價、要丹藥、徵調苦力、徵兵、討債使者、贖回掌門），新條件 vassal／displeasure_min／debt_min／trigger_only、新效果 displeasure／tribute／pay_debt／hand_over／subjugate／lose_technique、選項 cost_var（變動花費，例如贖金）與 need_tech；`SectSim.trigger_card()` 由程式觸發事件卡。畫面：議事大廳卡片的上級宗門摘要、上級宗門面板、備戰畫面（敵方名單、勝算、掌門出戰切換、迎戰／投降）、捲動戰報。`tools/stories_src.py`、`tools/war_src.py` 改成就地更新翻譯表（不再把整批行搬到檔尾，減少多人改翻譯表的衝突）。新測試 `tests/overlord_smoke.gd`（已加進 `run_tests.sh`，並印出不同時期的勝率與傷亡）；`sim_smoke` 的自動策略會處理兵臨山門與贖金卡；`tests/overlord_screens.gd` 是開發用截圖腳本（要在隔離副本跑）。
- 2026-12-05 Claude：頂端警示條（資源列下方，戰事倒數＞上級不滿 60 以上＞暫緩納貢，點了開上級宗門面板，`main.gd` 的 `_refresh_warning`）；新手提示卡 9 張（`data/tips.json`、翻譯 `TIP_<ID>_T／_B`，看過的記在 `Settings` 的 `tips_seen` 不進存檔，設定頁可關閉或重新顯示；有別的面板開著時排隊；無畫面時自動關掉，截圖腳本設 `tips_enabled = false`）。小收尾：翻譯表 9 行英文有逗號沒加引號（欄位錯位）改正；舊存檔剛好在施工時補上工地的設施類型；建築點擊範圍改成地基＋建築圖實際畫出的範圍（跟 `_draw_anchored` 一致）；花瓣改由氛圍層 `PetalLayer` 自己每格更新，地圖本身只有程式水波時才 `_process`，`web_performance_smoke` 恢復通過並移回必過清單。
- 2026-12-05 Claude：工務／傳功／外務長老與臥底（GDD「長老」一節補兩段，本地與線上版都改）。長老：`data/elders.json`、`scripts/sim/elder_rules.gd`（`ElderRules`，一人一職、一職一人、能力看境界悟性技藝、作風看個性，貪財的會揩油），SectSim 的 `elders`（在 SAVE_FIELDS），效果接在施工（加速、多一名雜役、少出事）、修煉／功法／突破／練武、賣貨、上級送禮／按時納貢／投降賠款；事件卡選項新增 `bonus`（例如 `"envoy"`：外務長老加成功率，已套在「派人去討價還價」）。畫面：角色卡「任命長老」開四職位選單（執法、工務、傳功、外務，顯示現任與這位弟子擔任的能力），長老角色卡顯示職位／作風／倍率，議事大廳卡列出現任長老。臥底：`data/spies.json`、`scripts/sim/spy_rules.gd`（`SpyRules`），`Disciple` 新欄位 spy／spy_known／spy_turned／spy_suspicion；候選人產生時擲骰（孤兒不會、要有上級或黑道仇恨），月結時動手（走漏、偷靈石、偷貨、破壞工地，日誌不寫是誰）、累積嫌疑、執法與外務長老提高識破率、忠誠高的會自首；新事件卡「抓到臥底」（逐出／策反〔看忠誠＋外務長老〕／殺雞儆猴）與「交流弟子」（上級送來的候選人來源 `envoy`）；`trigger_card` 也會附候選人。新測試 `tests/elder_smoke.gd`、`tests/spy_smoke.gd`（已加進 `run_tests.sh`）；`tests/elder_screens.gd` 是開發用截圖腳本（隔離副本、app 名稱 sect-shot-）。ART_SPEC 第九批補上還缺的圖（出招姿勢、法術第二張、跪地求饒、擂台 1／2／4 級）與可直接複製的 Gemini 提示詞。
- 2026-12-05 Claude：套用 Gemini 第九批（比武）：五套出招姿勢（施法、揮砍、被打中）＋跪地求饒（`tools/process_duel_poses.py` → `chars/poses_<身體>.png`，`art.json` 的 `duel_poses`；`ArtLibrary.duel_pose_frames` 依身體取姿勢，換髮型的弟子用姿勢表的身體＋自己的頭並依 `head_shift` 位移；沒有姿勢表的外觀退回站姿／坐姿）、法術第二張（七色靈氣彈、符咒、爆炸、金色護體光罩、奪魂黑霧、擊中火花，`process_duel_fx.py` 第二段，`duel_fx` 改成全部載入）、擂台第 1／2／4 級。`DuelView`：詠唱時施法姿勢、近戰揮砍姿勢、被打中往後仰 0.3 秒（`_pose_hit`）、求饒改跪姿；一般靈氣彈依五行換圖、符咒與奪魂用手繪圖、符咒爆炸用爆炸圖、護盾用光罩圖、近戰命中冒火花（`_draw_fx_tex`）。`tests/duel_pose_screens.gd` 是開發用截圖腳本（隔離副本、app 名稱 sect-shot-）。
- 2026-12-05 Claude：補齊另外 5 種弟子外觀（髮髻、雙丸子、橙袍男、馬尾、紫袍女）的比武出招姿勢與跪姿（`art_src/duel_poses_<外觀>_gemini.webp`、`duel_kneel2_gemini.webp`，`process_duel_poses.py` 改成依 `KNEEL_SHEETS` 自動找有交圖的外觀），9 種弟子外觀＋掌門都有姿勢了。
- 2026-12-05 Claude：比武圍觀弟子改用自己的外觀（`d.appearance.head`），跟地圖與擂台上同一個樣子；舊存檔沒有外觀才退回職司服裝。
- 2026-12-05 Claude：職司服裝（外門、內門男女、煉丹師男女、執法長老）也補上比武出招姿勢與跪姿（`art_src/duel_poses_<服裝>_gemini.webp`、`duel_kneel3／4_gemini.webp`），舊存檔沒有外觀、改用職司服裝的弟子上擂台也會出招。共 16 套姿勢。
- 2026-12-05 Claude：開場三頁改成《摸魚修仙傳》的樣式（`scripts/view/start_screen.gd` 重寫，訊號與按鈕文字不變）：健康遊戲忠告（玄墨底、淡金框、四句忠告＋隨機摸魚護眼提示＋適齡提示）、摸魚工作室出品（工作室徽記圖 `ui/studio_moyu.png`，原圖在 `art_src/brand/`，水墨遠山與飄墨）、主標題（程式畫水墨遠山＋第 4 級議事大廳＋殿前摸魚的掌門與弟子、毛筆字標題一筆一筆寫出＋朱砂「掌門」印、卷軸選單、毛筆風按鈕）；有 `art.json` 的 `ui.title_bg`／`ui.title_logo` 圖時自動換上（Gemini 提示詞見 ART_SPEC 第十批）。點任一處或「略過開場」跳到下一頁。`tests/start_screens_shot.gd` 是開場截圖腳本。
- 2026-12-05 Claude：宗門升星（GDD「修煉境界與宗門升星」補第 2 階段版本，本地與線上版都改）：`data/stars.json`＋`scripts/sim/star_rules.gd`（`StarRules`），SectSim 的 `star`／`star_visit_day`（在 SAVE_FIELDS）；1 星升 2 星條件（掌門築基、弟子 8 人、2 位練氣 7 層、議事大廳 3 級、山門 2 級、藏經閣與煉丹房、擺脫上級、300 靈石），1 星建築最高 3 級（`build_block_reason` 新增 `UI_NEED_STAR`），2 星解鎖第 4 級、每座弟子房 +3 床（`dorm_cap`）、氣運基準 +10；升星大典卡、鄰宗道賀卡、慕名拜師卡；議事大廳卡顯示星級與「宗門升星」條件面板；新手提示卡 `star`。事件卡補 24 張（73 張）：長老（追加預算、半夜練功、偏心、外務醉酒、大單、長老抓長老）、臥底疑雲（腳印、深夜寫信，真假各一張玩家分不出來）、比武（挑戰書、賭盤、小師弟的偶像）、前上級的謠言、日常（伙房罷工、鬧鬼、藏經閣的貓、摸魚大賽、掌門的帽子、大殿漏水、賣仙丹的）；事件條件新增 star_min／enforcer／elder，主角條件 elder_post／spy_hidden／min_realm，效果 expose／suspicion，文字參數 {star}。新測試 `tests/star_smoke.gd`（已加進 `run_tests.sh`）；`tests/star_screens.gd` 是開發用截圖腳本。
- 2026-12-05 Claude：拆分主畫面程式（原 `main.gd` 約 3900 行，多個 AI 同時改容易衝突）：改成一層接一層繼承 `main_base.gd`（常數、所有成員變數、文字與主題小工具、後面各層函式的宣告空殼）→ `main_hud.gd`（介面建構、更新顯示、弟子小人、地圖互動、抓到了演出）→ `main_cards.gd`（角色卡、事件卡、建築卡、長老任命、新手提示）→ `main_business.gd`（經營頁、功法與掌門、上級宗門與戰爭、宗門升星）→ `main_duel.gd`（比武、GM 沙盒、宗門大比、恩怨）→ `main.gd`（開場、進入宗門、網頁背景暫停、存檔、時間推進）。函式內容一字未改，呼叫方式不變（測試照舊用 `main._xxx`）；前面的檔要呼叫後面才定義的函式時，要在 `main_base.gd` 底部加同簽名的空殼。
- 2026-12-05 Claude：修正開場主標題的選單在網頁版變成方框亂碼：毛筆字型 `sect-title-brush.ttf` 只有「摸魚掌門人」等 8 個字，網頁版沒有系統字型可退。選單按鈕改用粉圓加粗（`_menu_font`），標題的毛筆字加上退回粉圓（`BRUSH` 是 FontVariation）。`start_screen_smoke` 新增檢查：開場每個按鈕與文字用的字型都要真的有那些字（Linux 截圖會用系統字型補字，看不出來）。
- 2026-12-05 Claude：第 2 版開羅式改版（GDD 新增「第 2 版：開羅式改版」一節，本地與線上版都改；使用者選自由擺放、冒險村式橫條任務、舊系統保留精簡、1 分鐘 1 個月）。第 ① 步：節奏改成一天 2 秒（`DAY_SECONDS`，一個月約 1 分鐘）；頭上跳字：模擬層 `_gain_fx` 累積零頭產出，滿 1 個排 `{"type":"fx","fx":"gain"}` 事件（產品、靈石、修為），突破排 `fx:"breakthrough"`，`tick_day` 結束時併進事件；畫面 `FloatText`（`scripts/view/float_text.gd`）＋`main_hud.gd` 的 `_spawn_float`／`_float_gain`（雜役工錢直接顯示成靈石、同一人連續跳字錯開高度）。`tests/float_shot.gd` 是開發用截圖腳本。
- 2026-12-05 Claude：使用者補充第 2 版是「修仙村物語」（照《冒險村物語》）：散修上山消費為主要收入、滿意的散修可收為弟子、新增宗門人氣（改掉「沒有名聲系統」的已定決策）、主角與名稱照舊。GDD「第 2 版」一節與上面的已定決策、進度都已更新。
- 2026-12-05 Claude：使用者補充：地圖改成《冒險村物語》的斜 45 度等角視角、開局改成引導式（一開始只有議事大廳與建造／弟子，照小目標逐步開放功能）。GDD「第 2 版」一節補「視角」「引導式開局」兩段（含開放順序）；ART_SPEC 新增第十一批（等角地塊、建築、裝飾、散修的 Gemini 提示詞）。
- 2026-12-05 Claude：第十一批 Gemini 圖已收進 `art_src/iso/`（地塊、建築兩張、裝飾、散修 4 種）。使用者定案全部角色改成第十一批散修的新風格：拿掉紙娃娃與職司服裝、每種外觀一張斜向走路圖＋一張動作圖（地圖與比武共用，取代舊 16 套出招姿勢）、散修外觀＝弟子外觀（共 12 種）、掌門開局三選一。GDD「第 2 版」視角一段已補；ART_SPEC 新增第十二批（26 張角色圖的提示詞與清單）。
- 2026-12-05 Claude：第十二批 26 張新風格角色圖已收進 `art_src/chars_v2/`（散修走路圖從 `art_src/iso/` 複製一份統一命名），`tools/process_chars_v2.py` 切成 15 種外觀（散修／弟子 12 種、掌門 3 種）的 `chars_v2/<外觀>_walk.png`（4 方向 × 3 幀）與 `<外觀>_act.png`（摸魚、睡覺、打坐、幹活、施法、揮砍、被打中、跪地），每格 128 像素、腳底對齊，登記在 `art.json` 的 `looks`，外觀名稱 `LOOK_*`。遊戲還沒改用（下一步等角地圖一起接）。
- 2026-12-05 Claude：第 2 版第 ② 步第一版「修仙村物語」（GDD「第 2 版」實作順序下補了一段，本地與線上版都改）：新模擬層 `scripts/sim/village_sim.gd`（`VillageSim`，格子佔用、AStarGrid2D 尋路、散修上山消費與滿意度、宗門人氣、收散修為弟子、弟子上工產出與摸魚睡覺、組合、引導式開放、`to_save／load_save`），數值在 `data/village.json`（散修外觀清單也在這，模擬層不讀 art.json）；新主畫面 `scenes/village.tscn`＋`scripts/view/village.gd`（等角地塊、y 排序的建築／裝飾／角色、拖曳與縮放、建造選單＋擺放預覽、建築資訊與拆除、弟子名冊、引導提示卡、拜師卡、頭上跳字，存檔 `user://village_save.dat` 跟舊宗門分開）＋`village_char.gd`（第十二批角色圖）。`tools/process_iso.py` 切第十一批等角素材到 `assets/art/hand/iso/`、`art.json` 的 `iso`。標題頁新增「修仙村物語（新版試玩）」按鈕（`StartScreen.village_requested`），舊的繼續／新的宗門照舊。翻譯 `V_*`。新測試 `village_smoke`（自動策略玩一年、存讀檔一致）、`village_view_smoke`（app 名稱要 sect-village- 開頭，有輸出參數時順便截圖）已加進 `run_tests.sh`。
- 2026-12-05 Claude：使用者決定「舊的全刪除」：刪掉整個第 1 版（SectSim 與所有舊系統、main_* 主畫面、SectMap、DuelView、ArtLibrary、SaveGame、Settings、舊資料檔 23 個、舊美術〔正面俯視建築、紙娃娃、比武、事件插圖、等角地塊〕、舊原圖、舊工具、舊測試 25 個、舊截圖），刪除前最後一版是 ff236ba。`main.tscn` 改成入口：開場三頁 → 修仙村（「創立宗門」在已有存檔時要按兩次），主標題插圖改用等角議事大廳與新風格角色；`GameData` 只讀 names／village；`art.json` 只留 iso 與 looks；翻譯表 1590 行 → 約 170 行；`run_tests.sh` 只剩 village_smoke、village_view_smoke、start_screen_smoke。地面改成整片連續貼圖（`tools/make_ground.py` 產生草地與石板路，使用者說等角地塊像鱗片），地圖邊緣是浮島土層，格線只在擺放時淡淡出現；靈田、煉器坊、蓮池這類平面建築縮到剛好等於佔地寬、底角對齊（使用者說靈田跟格子不平行），其他建築圖底對齊佔地底角。GDD 改成 v0.2 只描述修仙村物語，ART_SPEC 改成 v0.3 只留第十～十二批。
- 2026-12-05 Claude：第 2 版第 ④ 步「出任務」（使用者先選橫條冒險，後改成「跟舊版一樣進競技場」以免太像開羅，並要求視角跟宗門一樣斜 45 度；GDD「出任務：競技場自動戰鬥」，本地與線上版都改）。模擬層 `scripts/sim/battle_sim.gd`（`BattleSim`，圓形場地平面座標、固定 0.1 秒一步、近戰衝上去砍／法術保持距離放靈氣彈、怪物衝最近的人、爆擊、戰鬥中摸魚、三波含頭目、可 `run_to_end()`）；`VillageSim` 新增弟子等級／經驗／血量（`max_hp`、`attack`、每天回血）、`expedition`（在 SAVE_FIELDS）、`start_mission`／`mission_block_reason`／`make_battle`／`finish_battle`／`resolve_battle`，出任務的弟子 state `away` 不在地圖上。數值在 `village.json` 的 `combat`（含地點場景 `scenes`）、`monsters`（10 種）、`missions`（4 個地點，依人氣開放）；引導第 4 步（收第一位弟子）開放「任務」。畫面：下方多「任務」按鈕（`_rebuild_dock`）、任務榜與挑人面板、到達後自動開 `scripts/view/battle_view.gd`（全螢幕、等角圓形浮島與石圈、場邊等角裝飾、我方 VillageChar 出招姿勢＋頭上血條、怪物 `scripts/view/monster_sprite.gd` 程式畫替代圖、靈氣彈與命中火花沿用第 1 版比武特效圖 `assets/art/hand/battle/`、傷害數字、波次大字、1x／2x、跳到結果、結算卡），看戰鬥時宗門時間暫停。修正：`FloatText` 與地圖跳字層不再用 z_index（會蓋過下方面板）。測試：`village_smoke` 加出任務流程與各地點勝率（建議等級 3 人隊約 100%、2 人隊多半撤退），`village_view_smoke` 加任務榜→挑人→開打→結算截圖。ART_SPEC 新增第十三批（怪物提示詞）。
- 2026-12-05 Claude：第 ⑤ 步第一版（GDD 新增「弟子轉職與裝備」「參悟解鎖」「小目標清單」「年度排行榜」「妖獸攻山門」五段＋地圖兩條補充，本地與線上版都改）。`village.json` 新增 `classes`（劍修／體修／法修／丹修／符修，只管戰鬥，使用者定「沒有雜工那種」）、`insights`（14 項）、`goals`（12 個）、`ranking`（6 個對手宗門與名次獎勵）、`raids`（3 個強度、每年變強）；靜室、藏經閣改成產出參悟點；古井、蓮池、香爐、燈籠柱改由參悟開放；萬蛇窟要參悟地圖。`VillageSim`：`change_class`、`upgrade_weapon`、`give_pill`、`learn_insight`／`insight_bonus`（產量、售價、預算、散修人數、床位、血量、攻擊）、`_check_goals`、`_year_ranking`、`_check_raid`／`make_raid_battle`／`finish_raid`、`team_of`（帶職業資訊給 BattleSim），新欄位 insight／insights_done／goals_done／combos_seen／next_raid／raid（都在 SAVE_FIELDS）。`BattleSim`：體修嘲諷、丹修補血、符修範圍爆炸、職業出手速度、怪物血量倍率。畫面：弟子名冊可點開弟子卡（轉職、打造法器、服丹藥）、職業選單、下方「參悟」按鈕與參悟面板、引導走完後目標條顯示小目標（點開清單）、年度排行榜卡、攻山門警告與競技場（山門場景、補血綠字、符咒爆炸）。使用者補充：上工的弟子走進建築裡不再站在旁邊；擺放可以連續蓋（按「完成」才結束）。測試：`village_smoke` 加 `_v5_checks`（轉職、法器、丹藥、參悟、小目標、攻山門、排行榜、丹修與符修行為），`village_view_smoke` 加弟子卡、職業、參悟、小目標、排行榜、攻山門、連續擺放截圖。
- 2026-12-05 Claude：建築升級與掌門（GDD「地圖：自由擺放」改一條、新增「掌門」段，本地與線上版都改）。`village.json` 新增 `upgrade`（最高 4 級、花費倍率 1／2／3、人氣門檻 2／3／4、每級產量 +35%／售價 +20%／吸引力 +1／床位 +2／工位 +1）、`start.master_looks`、`master`（走動速度、摸魚機率、點擊台詞 `V_MASTER_L1~5`）。`VillageSim`：`building_lv`、`lv_bonus`、`upgrade_cost`／`upgrade_block_reason`／`upgrade_building`（加成接到產量、售價、吸引力、床位、工位），`master`（在 SAVE_FIELDS）＋`_tick_master`（散步、摸魚、晚上睡）＋`choose_master`。畫面：建築資訊顯示等級與「升級」按鈕、升過級的建築前角顯示星星；開新局先跳選掌門卡（三個造型）再跳開場說明；地圖上的掌門小人（名牌「掌門」），點他跳一句台詞。測試補升級、存讀檔、掌門走動與選造型。
- 2026-12-05 Claude：第 ⑥ 步：事件卡、上級宗門、比武，以及三位掌門的特殊技能（GDD 新增「事件卡」「上級宗門」「比武」三段、掌門技能表，本地與線上版都改）。事件卡：`village.json` 的 `events`（18 張，原稿 `tools/events_src.py` 會就地更新翻譯 `V_EV_*`），每天 2%、間隔至少 40 天、一局不重複、每個選項都有大幅變化（升級、收人、失去弟子、靈石／人氣／參悟大增減、材料、建築升級、全員受傷或回滿、30 天產量／散修倍率 `buffs`、上級不滿），有成功率與失敗結果；`VillageSim` 的 `_maybe_event`／`trigger_event`／`resolve_event`／`apply_effects`。上級宗門：`overlord` 設定，人氣 4 級來函成附庸、月繳貢金、欠款與不滿、送禮／補繳／贖身／翻臉、不滿滿或翻臉 5 天後開戰（`enemy_waves` 對手宗門的人）、打贏獨立打輸加重。比武：`duel` 設定，切磋（兩名弟子 1 對 1、雙方拿經驗、10 天冷卻）、每季比武大會（三連戰、對手等級隨年份與場次）。`BattleSim` 支援 `enemy_waves`（`_fighter` 統一建立人類鬥士）。掌門技能：`master.skills`（老：經驗 +50%、青年：售價 +20%、女：產量 +25%），`master_bonus`。新欄位 events_seen／last_event_day／pending_event／buffs／overlord／tourney／tourney_done（都在 SAVE_FIELDS）。畫面：事件卡與結果清單（`_effect_lines`）、上級宗門來函卡、「任務」面板分頁（任務榜／比武／上級宗門）、比武大會一場打完按「下一場」、`_open_battle_with` 通用開戰。測試：`village_smoke` 加 `_v6_checks`（每張事件每個選項都有變化、兩年約 9 張不重複、上級宗門流程與存檔、切磋與大會、掌門技能），`village_view_smoke` 加事件卡、上級宗門、比武、切磋截圖。
- 2026-12-05 Claude：道路與看得到的上工／罷工（使用者：「新增道路，道路可以增加行走速度，就跟開羅一樣，要做事的弟子都要到那建築物上去做……有時候他們會罷工跑出來摸魚，這些都要顯示出來」；GDD「地圖：自由擺放」補充，本地與線上版都改）。`VillageSim`：`roads`（在 SAVE_FIELDS，開局一條山門大道）、`place_road`／`remove_road`／`is_road`／`road_block_reason`，AStarGrid2D 道路權重 `road.path_weight`、`_move_along` 在路上 ×`road.speed`；蓋建築會蓋掉底下的路。上工：`_pick_job` 先補沒人顧的店（店 `staff: 1`）再去生產建築，`work_spot`（佔地最前面的格子）站上建築幹活，已在幹活就繼續不重走；`find_path` 從建築上出發先走到那棟門口；店鋪 `shop_staffed`，散修遇到沒人顧店在門口等 `visitors.wait` 天，等不到 -10 滿意並跳「沒人顧店…」。罷工：上工中每天 `strike_per_day` 機率跑出來坐著摸魚 `strike_time` 天（state walk_strike／strike）。平衡：弟子速度 2.2→4、散修 3→4.5、摸魚機率 0.25→0.1、開局弟子 2→3、議事大廳床位 +1→+2。畫面：建造選單「道路」分頁、鋪路模式（點一下鋪、再點拆、只有「完成」）、道路逐格貼石板只在外緣畫邊線、上工弟子顯示幹活動作、罷工頭上紅色「罷工」泡泡（`VillageChar.bubble`）與跳字、店鋪資訊顯示有沒有人顧。
- 2026-12-05 Claude：規劃更多元的建築（使用者：「宗門內部要像開羅那樣養成……建築物還要再多元一些」）：GDD 新增「更多元的建築」表（茶園、酒樓、雜貨攤、符籙坊、符籙攤、靈獸園、靈寵店、澡堂、說書樓、擂台、練功房、醫館、聚靈陣、寶庫、山門牌坊，各有獨特用途與組合；散修新需求泡澡、娛樂），ART_SPEC 新增第十四批（3 張 Gemini 提示詞）。等交圖後實作。
- 2026-12-05 Claude：套用第十三、十四批美術並實作 15 種新建築（GDD「更多元的建築」改成已實作表，本地與線上版都改）。`tools/process_iso.py` 切 14a／14b／14c（14c 混了建築與裝飾，用 `KIND` 分），新工具 `tools/process_monsters.py` 把 10 種怪物切成 4 格（站、移動、攻擊、被打中，面向左下）到 `assets/art/hand/battle/monsters/`，`art.json` 的 `monsters`（含 `top` 頭頂高度）；`MonsterSprite` 有圖就畫圖（面向右時翻轉），山賊也改用怪物圖。`village.json`：14 棟新建築＋山門牌坊、大石燈，新產品茶葉／符籙／靈寵、新店種類泡澡／娛樂（有這種店散修才會想）、新種類 `func`（醫館回血 `regen`、聚靈陣光環 `aura_produce`、寶庫利息 `interest`）、練功房產品 `exp`（上工直接長經驗）、擂台 `staff_exp`、裝飾 `effect.visitors`；13 個新組合；引導第 2～5 步多開放 8 種、6 個新參悟（參悟 `unlock` 可以是陣列）。`VillageSim` 新增 `building_effect`、`_aura_at`、`_train`、`_has_service`、月底利息事件 `interest`。測試 `_b14_checks`（每棟建築都有圖、翻譯、開放方式；組合引用存在；每種怪物有圖；澡堂、聚靈陣、醫館、練功房、寶庫真的有作用；存讀檔）；`village_view_smoke` 加 26_b14 截圖，事件卡那段先清掉排隊的卡（偶發按到拜師卡的按鈕）。

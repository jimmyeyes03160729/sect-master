# 摸魚掌門人 美術規格書 v0.2（軟萌厚線 2D 手繪風）

> 本文件供 Gemini 與其他生圖 AI 使用。請將整份規格連同已定稿的參考圖一起提供給 AI，依清單分項生成。
> v0.2 起正式放棄 16×16 像素風，改採高辨識度「軟萌厚線 2D 獨立遊戲手繪風」，舊的像素轉檔工具已移除。

## 1. 整體風格

- **核心畫風**：軟萌厚線 2D 獨立經營遊戲手繪／向量風（參考《進擊羔羊傳說》《Cozy Grove》質感）。
- **線條與上色**：圓潤滑順的**深棕色粗外框**（不用生硬純黑）、乾淨的扁平賽璐珞分層上色（flat cel-shading）、柔和暖色調低飽和配色。
- **角色比例**：軟萌 2 頭身（大頭圓臉、半睜厭世死魚眼、淡腮紅、些許呆毛），服裝為寬袖道袍、髮髻配木簪／玉簪、布鞋。
- **建築風格**：中式修仙宗門（飛簷瓦頂、溫潤朱紅／原木柱、石階、蒲團、青銅丹爐、晾衣竿、牌坊），造型圓潤可愛但不失古風細節。
- **調性**：正經修仙世界＋黑色幽默。從表情與動作一眼就能看出角色在「摸魚、放空、打瞌睡」。
- **不要**：寫實比例、複雜光影漸層、3D 渲染、模糊筆觸、日式忍者面罩、日式鳥居、匾額文字、浮水印。

## 2. 技術規格

| 項目 | 規格 |
| --- | --- |
| 輸出格式 | 高解析透明背景 PNG（生成底稿時使用乾淨純色米白 `#F5F2EB` 或純色底以便去背） |
| 建議遊戲內尺寸 | 角色單格 128×128 或 256×256；建築依佔地比例 256px～512px；狀態與資源圖示 64×64 |
| 視角 | **已定案：正面朝下 3/4 俯視**（對齊正方格地圖）。45° 等距斜角版保留在 `art_src/buildings/iso/` 作參考，之後不再生成 |
| 外框 | 一致粗細的圓潤深棕色外框 |
| 光源 | 左上方柔和自然光，搭配簡潔橢圓地面投影 |
| 匾額與文字 | 建築匾額與告示牌一律留白不寫字；角色睡覺姿勢不畫文字（Zzz 由獨立狀態圖示呈現）；UI 框內保持全空白由引擎疊字 |

### 角色表（Sprite Sheet）格式

- **4 欄 × 6 列**（畫布比例 2:3），無格線、無邊框、無文字。
- **欄 = 方向**：第 1 欄朝下（正面）、第 2 欄朝上（背面）、第 3 欄朝左、第 4 欄朝右。
- **列 = 動作幀**：第 1～4 列走路 4 幀；第 5 列「坐著摸魚」；第 6 列「躺著睡覺」。

### 紙娃娃角色分層（掌門開局造型）

- 對齊參考：`game/assets/art/hand/chars/disciple_celadon_m.png`、`disciple_rose_f.png`。交件使用一個圖層一張透明 PNG，4 欄 × 6 列，匯入規格每格 96 × 96。欄依序為朝下、朝上、朝左、朝右；第 0 列站立，可同時作走路第一幀；第 1–3 列其餘步態，第 4 列盤坐，第 5 列躺睡。
- 每格所有圖層共享同一身體比例、朝向、頸部與腳底錨點；站姿參考頸部 (48,48)、腳底 (48,94)。各姿勢允許不同頸部位置，但同一姿勢所有款式要一致。勿畫背景、文字、格線或預覽外框。
- 依序疊加衣著／身體、髮型／完整頭部、表情。原本神情隨頭部；額外表情需為沿臉部內側的遮覆圖塊，蓋住原眼鼻嘴、不蓋髮絲輪廓，背面透明。若各頭型臉位置有差異，交各頭型對應的表情素材，不要硬套。
- 在 `game/data/appearances.json` 的 `*_labels` 登記款式與翻譯 key，`layers.{body,head,expression}` 登記與 `art.json.characters` 相同格式的 atlas 項目。表情可用 `{"by_head":{"頭部ID":{atlas欄位}}}` 限定相容頭型。缺圖時沿用既有完整角色表或相容切層；未匯入的表情不會出現在可選清單。

## 3. 生圖清單與進度

### 第一批（風格定稿）
1. **外門弟子角色表**：灰藍色道袍、黑色髮髻木簪、布鞋（4 欄 × 6 列）。
2. **煉丹房**：深褐瓦飛簷、紅柱、藥草束、煙囪冒煙、門口青銅煉丹爐與炭火（正面俯視）。
3. **靈田地塊**：3 階段成長（翻土、剛發芽、發光靈草）。
4. **宗門大殿**：雙層朱紅飛簷屋頂、紅柱、石階、燈籠、匾額留白（正面俯視）。

### 第二批（核心角色、建築與道具）
5. **角色表（4×6）**：內門弟子（墨綠道袍）、煉丹師（紅袍＋棕色圍裙）、掌門（白袍、長白鬚、拂塵）。
6. **建築（正面俯視）**：靜室（藍瓦、門口蒲團與香爐）、弟子房（灰瓦、門口晾衣竿與道袍）、山門牌坊（朱紅飛簷牌坊、匾額留白）。
7. **場景道具**：池塘邊的釣魚竿道具組（竹竿、魚簍、小木凳）、後山的大樹蔭（大樹＋樹蔭乘涼石）。
8. **狀態小圖示（5 種）**：摸魚（魚）、睡覺（Zzz）、八卦（對話框）、偷練（小火焰）、下山（腳印）。

### 第三批（場景底圖與環境元件，全面取代 Ninja Adventure）
9. **草地地塊組（4 種無縫變體）**：純草地、小草叢、野花草地、碎石落葉。
10. **青石板路與廣場磚**：橫向路、縱向路、90° 轉角、宗門廣場整片青石磚。
11. **宗門池塘**：獨立池塘景觀（荷葉、睡蓮、錦鯉、蘆葦、岸邊石燈籠）。
12. **基礎樹木與山石**：山林松樹、翠竹叢、桃花樹、青苔山石與灌木。
13. **庭院邊界元件（正面俯視）**：白牆灰瓦圍牆、轉角、木柵欄、青苔石階、石燈籠、空白告示牌。

### 第四批（UI 與 HUD）
14. **宗門 UI 介面元件包**：木框卷軸對話框、玉飾頭像框、頂部資源條底框、三色圓角按鈕（朱紅／青玉／竹木），全空白可疊字。
15. **宗門資源 HUD 小圖示（6 種）**：靈石、靈草、丹藥、木材、宗門令牌（貢獻點）、香火靈氣。

### 第五批（執法長老與「抓到了」演出）✅ 已交圖、已套用
16. **執法長老角色表**：4×6 標準角色表。深紅或墨色長袍、腰間掛戒尺或令牌、表情嚴肅但還是軟萌（第 5 列坐姿可以是打瞌睡，給「自己也摸魚」的長老用）。
17. **演出小圖示（一張圖上 3 個，彼此間隔要大）**：
    - 白底對話泡泡裡一個紅色驚嘆號「！」（長老發現有人偷懶）
    - 紅色印章「抓到了！」：方框印泥風、稍微歪斜、邊緣有斑駁感；**字可以直接畫在章裡**（這是唯一允許有字的素材）
    - 兩滴淺藍冷汗

### 第六批（建築四個等級，一棟建築一張圖）✅ 已交圖、已套用
每張圖把同一棟建築的 4 個等級**由左到右橫排**：1 破爛 → 2 簡陋 → 3 像樣 → 4 豪華。四個等級的視角、地面佔地大小、中心點要一致（豪華可以比較高）。現有的建築圖當作第 3 級「像樣」的參考，一起丟給 Gemini。

18. **議事大廳**：茅草頂破木屋、屋頂補丁 → 木造小廳 → 現在的紅柱大廳 → 金瓦玉階、懸匾額（匾額空白）、香爐祥雲。
19. **弟子房**：漏風草棚、外面掛破衣服 → 木板通鋪房 → 青瓦宿舍 → 有小院子和燈籠的雅舍。
20. **煉丹房**：石頭堆的破灶 → 有小丹爐的棚子 → 磚房加煙囪 → 大銅丹爐、飄靈煙的丹閣。
21. **靜室**：樹下一塊蒲團 → 小茅亭 → 木造靜室 → 玉石台座、靈光環繞的閉關殿。
22. **山門**：兩根歪木柱加一塊破木板 → 木牌坊 → 現在的紅色牌樓 → 石雕大牌樓、石獅子一對。
23. **靈田**（正方形地塊，可拼接）：雜草荒地 → 小菜圃 → 整齊的靈田 → 發光的靈草田。
24. **空地基與施工**（一張圖 2 個）：長雜草的空地基（四角有石樁）、施工中的竹鷹架加木料堆。

**提示詞範例：**
```
Using the exact same cute 2D indie management game art style as the reference (smooth thick dark-brown rounded outlines, clean flat cel-shading, cozy warm muted palette), draw the SAME Chinese xianxia [BUILDING] at 4 upgrade levels, arranged left to right in one row with wide empty space between them:
1) shabby and run-down ([SHABBY DETAILS]), 2) simple and modest, 3) decent (match the reference image), 4) luxurious ([LUXURY DETAILS]).
All four in the same flat front-facing top-down 3/4 orthographic view, same ground footprint width, bottoms aligned on the same baseline. Plaques completely blank, strictly no text.
Isolated on a clean flat warm cream (#F5F2EB) background with soft ground shadows. No characters, no text, no watermark.
```

### 第七批 ✅ 已交圖、已套用（事件插圖 8 張、弟子外觀 6 套）
25. **事件卡小插圖**：卡片最上方放一張橫幅小圖（寬約 2:1），先做最常出現的 8 張：炸爐、池塘的魚開口、踢館、老乞丐、推銷法寶、上級使者、漏雨的大殿、半夜結拜。
26. **更多弟子外觀**（為「招收弟子」準備）：再 4～6 套 4×6 角色表，男女各半，髮型和衣服顏色要跟現有的分得出來。

### 第八批 ✅ 已交圖、已套用（新設施，畫法同第六批：一棟一張圖、四個等級由左到右）
27. **藏經閣**：一個舊書箱加草棚 → 小木書樓 → 兩層書閣、窗裡看得到書架 → 三層玉頂書塔、飄著發光的書頁。
28. **祖師堂**：一塊歪掉的牌位加破香爐 → 小木祠堂 → 紅牆祠堂、門口大香爐冒煙 → 金頂大殿、祖師雕像、香火繚繞。
29. **聚靈陣**（地上的陣法，不是房子，扁平俯視）：地上畫歪的粉筆圈 → 石頭排成的圓陣 → 刻紋石陣、淡淡靈光 → 玉石陣台、中間有發光的靈氣柱。
30. **演武場**：一塊空地插著木樁 → 有木人樁和兵器架的空地 → 石板演武場、圍欄 → 大理石擂台、旗幟。
31. **煉器房**：路邊的鐵砧和小爐 → 有風箱的鐵匠棚 → 磚造煉器房、火光 → 大型熔爐、飄著符文火花。
32. **靈獸園**：一個破籬笆圍著一隻雞 → 木柵欄小獸欄 → 有小屋的獸園、裡面有靈鹿 → 仙氣繚繞的園林、仙鶴和靈獸。
33. **符籙堂**：擺在石頭上的一疊黃紙和毛筆 → 小桌棚 → 掛滿符紙的小屋 → 高閣、門口飄著發光的符籙。
34. **介面小圖示**（一張圖上排一列，間隔要大）：香火（三炷香）、氣運（祥雲或錦鯉）、龍脈（盤繞的小龍）、功法（線裝書，四種顏色：黃、青、紫、金代表四個品階）。
35. **掌門角色表**：如果想換掉現在的掌門外觀，可以重畫一套 4×6 角色表；不換也可以。

### 第九批（比武畫面）第 3 級石板擂台已套用；其餘場地與角色姿勢仍用替代素材
- 場外私鬥：Gemini 繪製後山竹林，來源 `art_src/duel_bamboo_clearing_gemini.jpeg`；遊戲用 `game/assets/art/hand/duel/bamboo_clearing.jpeg`。正上方垂直俯視，外圍以竹葉、淺霧做框景，中央淺土色空地保留角色和法術的閱讀空間。
- 第 3 級來源：`art_src/duel_arena_lv3_gemini.jpeg`（Gemini 桌面版）。原圖等比例保留，遊戲副本為 `game/assets/art/hand/duel/arena_lv3.jpeg`，由 `art.json` 的 `duel_floors` 依等級載入。
- 第一批手繪法術特效來源：`art_src/duel_spell_fx_gemini.jpeg`。用 `python3 tools/process_duel_fx.py` 去洋紅色背景並切成烈焰、寒霜、落雷、回春四張透明圖，`art.json` 的 `duel_fx` 自動載入。金剛護體、奪魂、靈氣彈及爆炎符仍保留程式特效。
- 比武武器來源：Gemini 兩列四欄兵器圖 `art_src/duel_weapons_gemini.jpeg`。執行 `python3 tools/process_duel_weapons.py`，將洋紅底去背並切成八張透明圖；`art.json` 的 `duel_weapons` 以裝備 ID 讀取，`grip_y` 是在原圖中的垂直握點比例，避免有槍纓的長槍看起來握偏。
- 落雷改用 Gemini 獨立原圖 `art_src/duel_lightning_full_gemini.jpeg`，完整保留由細變粗的上端與落地火花。去背後四周保留透明邊；比武畫面會依擂台邊界縮放或移位，不截掉筆尖或飛行尾跡。
- 施法浮字使用正風毛筆（MasaFont Medium）的「Sect Duel Brush」繁中子集，只改出招名稱，戰報沿用粉圓。重建方式：`python3 tools/subset_duel_brush.py <MasaFont-Medium.ttf>`，授權與來源資料在 `game/assets/fonts/LICENSE-sect-duel-brush.txt`。
36. **比武場地（正上方俯視，不是 3/4 視角）**：圓形擂台，一張圖一個等級、四個等級由左到右：泥地圈（地上插木樁）→ 石圈地板 → 石板擂台、刻太極紋 → 大理石擂台、四角旗幟與香爐。正方形，擂台外圍留一圈草地（程式會在外圍畫圍觀弟子），不要畫人物和文字。
37. **角色出招姿勢**（沿用現有角色表的畫法，另外加一張 4 欄 × 3 列的表，欄＝下、上、左、右）：第 1 列 出掌施法（手往前推、手上有光）、第 2 列 揮刀近戰（刀光可以不畫，程式會畫）、第 3 列 被打中往後仰。先做外門弟子、內門弟子、掌門三套就好。
38. **法術與特效小圖**（一張圖排一列，間隔要大，米白底）：七種靈氣彈（金黃、木綠、水藍、火紅、土褐、雷紫、冰青，圓球帶小尾巴）、爆炎符（黃紙紅字符，不要真的中文字）、爆炸火花、金色護體光罩（半透明圓）、落雷（直的閃電）、奪魂黑紫霧氣。
39. **跪地求饒**：可選，跪著拱手的姿勢（下方向一格就好）。

**2026-12-05 已交圖、已套用**：9-A 五套出招姿勢（`disciple_celadon_m`／`apricot_f`／`indigo_m`／`rose_f`／`sect_master`）、9-B 法術第二張、9-C 跪姿、9-D 擂台 1／2／4 級。切圖：`python3 tools/process_duel_poses.py`（姿勢與跪姿 → `chars/poses_<身體>.png`，並寫 `art.json` 的 `duel_poses`，含換髮型時頭部要跟著移的 `head_shift`）、`python3 tools/process_duel_fx.py`（第二張 → `duel/fx_orb_*`、`fx_talisman`、`fx_explosion`、`fx_shield`〔洋紅底上的半透明光罩會改成金色〕、`fx_drain`、`fx_hit_spark`）。擂台直接縮成 1024 存 `duel/arena_lv<N>.jpeg`。

**2026-12-05 補齊**：另外 5 種弟子外觀（`disciple_bun`、`disciple_twinbun`、`disciple_amber_m`、`disciple_ponytail`、`disciple_lavender_f`）的出招姿勢與跪姿（`art_src/duel_kneel2_gemini.webp`）也已套用，9 種弟子外觀＋掌門都有比武姿勢。職司服裝（`disciple_outer`、`disciple_inner`、`disciple_inner_f`、`alchemist`、`alchemist_f`、`elder_enforcer`）也有了（跪姿在 `duel_kneel3`／`duel_kneel4`），只給舊存檔沒有外觀的弟子用。之後新增外觀時：生一張 9-A 姿勢表＋跪姿，把外觀加進 `process_duel_poses.py` 的 `KNEEL_SHEETS` 再跑一次。

原本的盤點：

| 編號 | 檔名（放 `art_src/`） | 內容 | 換掉什麼 |
|---|---|---|---|
| 9-A | `duel_poses_<角色>_gemini.png` | 出招姿勢表 4 欄 × 3 列（施法、揮砍、被打中），五套：`celadon_m`、`apricot_f`、`indigo_m`、`rose_f`、`sect_master` | 比武時角色只會走路／站著，靠刀光與法術撐場 |
| 9-B | `duel_fx2_gemini.png` | 法術小圖第二張：靈氣彈 ×7（五行＋雷＋冰）、爆炎符、爆炸火花、金色護體光罩、奪魂黑紫霧 | 程式畫的圓球、符紙、爆炸、護盾、紫霧 |
| 9-C | `duel_kneel_gemini.png` | 跪地拱手求饒，五套角色各一格（正面） | 求饒時用坐姿代替 |
| 9-D | `duel_arena_lv1/2/4_gemini.jpeg` | 擂台第 1、2、4 級（第 3 級與竹林已有） | 其他等級沿用第 3 級圖 |

- 姿勢表的頭部位置要跟同一角色的走路第 1 幀一樣高、一樣大（紙娃娃會用同一條切線把頭和身體分開，換上其他髮型）；被打中那列身體往後仰，但頭不要歪超過約 15 度。
- 法術小圖跟第一批一樣用 **純洋紅 #FF00FF 底**（`tools/process_duel_fx.py` 去背），每格之間留大空白；角色姿勢表與跪姿用米白 #F5F2EB 底（`tools/process_art.py`）。
- 交圖後要補：`process_duel_fx.py` 加第二張的切圖清單、`art.json` 的 `duel_fx` 登記新 key、`appearances` 加 `cast`／`slash`／`hit`／`kneel` 姿勢，`DuelView._draw_fighter` 出招時換姿勢。

## 4. 可直接複製給 Gemini 的提示詞

**角色表範例（建議附上外門弟子原圖作為參考）：**
```
Create a clean 2D indie game character sprite sheet matching the exact art style, proportions, and line weight of the reference (smooth thick dark-brown rounded outlines, clean flat cel-shading, squishy 2-head-tall chibi, cozy muted warm palette).
Subject: Chinese xianxia [ROLE] wearing [OUTFIT], black hair bun, cloth shoes, sleepy half-lidded slacking expression with soft cheek blush.
Uniform 4 columns by 6 rows grid (2:3 aspect ratio) on a flat warm cream (#F5F2EB) background, no grid lines, no borders, no text.
Columns = facing down, up (back view), left, right. Rows 1-4 = walking frames, Row 5 = sitting lazily slacking off, Row 6 = lying down sleeping peacefully (no Zzz text).
```

**建築範例（建議附上已定稿建築作為視角與畫風參考）：**
```
Using the exact same cute 2D indie management game art style as the reference (smooth thick dark-brown rounded outlines, clean flat cel-shading, cozy warm muted palette), draw a standalone Chinese xianxia [BUILDING] in flat front-facing top-down 3/4 orthographic view.
Features: [ROOF COLOR & DETAILS], wooden pillars, [PROPS]. Keep any wooden plaque completely blank with strictly no text.
Isolated on a clean flat warm cream (#F5F2EB) background with a soft ground shadow. No characters, no text, no watermark.
```

**第九批 9-A 出招姿勢（每套角色各生一張，附上該角色現有的角色表當參考）：**
```
Using the attached character sheet as the exact reference (same character, same outfit, same hairstyle, same head size, smooth thick dark-brown rounded outlines, clean flat cel-shading, squishy 2-head-tall chibi, cozy muted warm palette), draw a combat pose sprite sheet for a top-down xianxia duel game.
Uniform 4 columns by 3 rows grid on a flat warm cream (#F5F2EB) background, generous empty space between cells, no grid lines, no borders, no text.
Columns = facing down (front), up (back view), left, right.
Row 1 = casting a spell: one palm thrust forward, a small soft glowing light in the palm, determined expression.
Row 2 = melee swing: body twisted mid-swing, both arms swinging to one side, EMPTY hands (no weapon, the game draws the weapon), fierce expression.
Row 3 = getting hit: body leaning back, arms flung out, wincing with eyes squeezed shut, small sweat drops.
Keep the head the same size and at the same height as in the reference walking frames, head tilted no more than 15 degrees. Feet stay on the same baseline in every cell. No shadows under the feet except a tiny soft oval.
```

**第九批 9-B 法術小圖第二張：**
```
Cute 2D indie game spell effect sprites matching the attached reference effects (smooth thick rounded outlines, clean flat cel-shading, soft glow, cozy fantasy xianxia style).
Arrange 12 separate effects in a 4 columns by 3 rows layout on a solid pure magenta (#FF00FF) background, very generous empty space between every effect, nothing touching, no grid lines, no text, no characters.
Row 1: four glowing spirit orbs with a short comet tail pointing left — golden yellow, leaf green, water blue, flame red.
Row 2: three more spirit orbs with tails — earthy brown, thunder violet, frost cyan; then a yellow paper talisman with abstract red swirl runes (no real Chinese characters).
Row 3: a round orange fire explosion burst with sparks; a translucent golden dome-shaped protective light shield (round, glowing rim, see-through center); a swirling dark purple and black soul-draining mist wisp; a small cluster of white and gold hit sparks.
Do not use any magenta or hot pink inside the effects themselves.
```

**第九批 9-C 跪地求饒：**
```
Using the attached character sheets as exact references, draw each of the five characters kneeling on both knees facing the viewer (front view), hands clasped and raised in a begging bow, teary eyes, sweat drop. Same art style, smooth thick dark-brown rounded outlines, squishy 2-head-tall chibi.
One row of 5 cells on a flat warm cream (#F5F2EB) background, generous space between cells, no grid lines, no text.
```

**第九批 9-D 擂台（第 1、2、4 級各一張，附上第 3 級擂台圖當參考）：**
```
Using the attached duel arena as the exact style and camera reference (strict top-down orthographic view looking straight down, NOT 3/4 view, soft hand-painted cozy xianxia style), draw a square image of a circular sect duel arena, level [N]:
- Level 1: a packed-dirt circle ringed by short wooden stakes and rope, patchy grass around it.
- Level 2: a ring of rough grey flagstones with a few cracks, simple stone border.
- Level 4: a polished white marble arena with an inlaid gold taiji pattern, four banner poles at the corners and two small bronze incense burners.
Leave a ring of plain grass around the arena for spectators. The arena floor stays plain and readable in the middle. No characters, no text, no watermark.
```

## 5. 交件與匯入流程

1. AI 生成原圖統一存到 `art_src/` 保留底稿（米白 `#F5F2EB` 底即可，不用自己去背）。
2. 執行 `python tools/process_art.py`：自動去背、把地面影子轉成半透明、切圖、縮放，輸出到 `game/assets/art/hand/`，並產生總覽圖 `build/art_preview.png`（草綠底，方便檢查去背）。
   - 新素材要先在 `tools/process_art.py` 最上面的清單登記（檔名、輸出寬度）。
   - 尺寸單位：遊戲座標 1 單位 = 4 像素，地圖一格 = 16 單位（64 像素）。角色一格 24 單位、身高約 22 單位。
3. 在 `game/data/art.json` 登記，遊戲就會改用新圖；沒登記的部分會退回程式畫的佔位圖。

### 生圖時要注意（第一批踩到的坑）
- **地塊請畫成「可無縫拼接」的正方形，不要畫成有圓角外框的卡片**。石板路已補齊無縫版（橫、直、轉角、T 字、十字、盡頭，其他方向由程式旋轉產生）。
- **角色表 4 欄 × 6 列盡量等寬等高排好**，每列之間留足空白。程式會把切線吸附到最空的地方，但上一列的影子碰到下一列的頭時還是可能切壞。
- 同一張角色表的走路 4 幀，腳的位置要有明顯差異，不然走起來像在滑。

## 6. 授權備忘

- Gemini 生成的圖：商用前確認 Google 當時的服務條款允許商業使用。
- Ninja Adventure 過渡素材已全部移除，遊戲內只用本專案的手繪素材。
- 字型：已改用「jf open 粉圓 2.1」（SIL OFL 1.1，可商用，授權見 `game/assets/fonts/`）。

### 紙娃娃：七種新增表情
Gemini 原稿存於 `art_src/disciple_expressions_gemini.jpeg`；`python3 tools/process_paper_expressions.py` 轉成十種既有頭型的透明表情貼圖與索引。用正面站立格對位；側面、背面、走路、坐下與睡姿不拉伸臉。長老保留原有鬍鬚。

## 第十批：開場標題頁（2026-12-05）

開場三頁照《摸魚修仙傳》：健康遊戲忠告 → 摸魚工作室出品（徽記圖 `game/assets/art/hand/ui/studio_moyu.png`，取自 `art_src/brand/`）→ 主標題。主標題目前用程式畫（水墨遠山＋第 4 級議事大廳＋殿前摸魚的人＋毛筆字標題）；Gemini 交下面兩張後，存成 `art_src/title_bg_gemini.*`、`art_src/title_logo_gemini.*`，處理後放 `game/assets/art/hand/ui/title_bg.jpg`、`ui/title_logo.png`，在 `art.json` 加 `"ui": {"title_bg": {"sheet": ...}, "title_logo": {"sheet": ...}}` 就會自動換上（`start_screen.gd`）。

**10-A 主標題插圖（直式 1080×1920）：**
```
A tall vertical (9:16) title illustration for a cozy mobile xianxia sect-management game called "Slacker Sect Master". Style: soft Chinese ink-wash painting on warm rice paper mixed with cute chibi characters (smooth thick dark-brown rounded outlines, flat cel-shading, squishy 2-head-tall chibi), warm muted palette like the attached reference.
Composition: the top 22% is mostly empty pale rice-paper sky with faint mist (the game logo goes there). Middle: a misty mountain sect on a cliff — a grand golden-roofed main hall, pine trees, floating clouds, a red setting sun, cranes in the sky. Bottom 35% should be calm and low-detail (ground, mist, stone steps) because the menu scroll covers it; place the characters around the 60–65% height line: a white-haired sect master sitting on the hall steps sipping tea with a resigned smile, one disciple asleep on a broom, one disciple secretly fishing in a pond, one disciple napping under a pine.
No text, no letters, no logo, no watermark, no UI.
```

**10-B 毛筆標題字（橫式，透明或米白底）：**
```
Chinese calligraphy logo of exactly these five characters: 摸魚掌門人. Bold expressive black ink brush strokes with dry-brush texture, slightly playful, horizontally laid out in one line, on a plain flat warm cream (#F5F2EB) background, with one small red square seal stamp at the lower right. Matching the attached "摸魚修仙傳" logo style. No other text, no border, no shadow.
```

## 第十一批：等角地圖（修仙村物語，2026-12-05）

第 2 版地圖改成《冒險村物語》的斜 45 度等角視角（菱形格子，寬:高 = 2:1）。一格地塊菱形是 128×64 像素；建築佔 2×2 或 3×3 格，裝飾佔 1×1 格。每張圖都用 **米白 #F5F2EB 底**（程式去背），物件之間留大空白。風格照舊：軟萌厚線（深褐圓潤外框）、平塗上色、溫暖柔和的修仙配色，跟附上的參考圖一致（請附一張現有的建築或角色圖給 Gemini 當風格參考）。

存檔名：`art_src/iso_<編號>_gemini.png`。

**11-A 地塊（一張 4×3）：**
```
Isometric 2:1 dimetric game tiles for a cozy xianxia village builder, viewed from a 45-degree angle like Kairosoft's "Dungeon Village". Each tile is a flat diamond (rhombus) exactly twice as wide as it is tall, seen from above, no thickness except where noted. Same art style as the attached reference: smooth thick dark-brown rounded outlines, flat cel shading, warm soft palette.
Arrange 12 separate diamond tiles in a 4 columns by 3 rows layout on a flat warm cream (#F5F2EB) background with generous space between them, no grid lines, no text:
Row 1: lush grass, grass with tiny flowers, grass with small pebbles, packed dirt.
Row 2: grey stone-slab path, stone path with moss, wooden plank floor, clear pond water with a lotus.
Row 3: misty cliff-edge grass tile (front edge shows a short rocky side), bamboo grove ground, spirit-field soil with neat furrows, glowing jade spirit-vein tile.
```

**11-B 建築（每張 3×2，一棟一格；先畫第 1 級）：**
```
Isometric 2:1 dimetric buildings for a cozy xianxia village builder, 45-degree view like Kairosoft's "Dungeon Village", each building sitting on a 2x2 diamond footprint (the main hall on 3x3), entrance facing the lower-left. Same art style as the attached reference: smooth thick dark-brown rounded outlines, flat cel shading, chunky cute proportions, warm palette. Each building on its own, centered in its cell, on a flat warm cream (#F5F2EB) background with lots of empty space, no ground tiles under them except a small soft shadow, no text, no signs with letters.
Sheet 1 (3 columns x 2 rows): sect main hall (3x3, grand red pillars and golden roof), inn with a hanging lantern, noodle and dumpling restaurant with steam, pill shop with herb jars, weapon shop with swords on a rack, tea house with an open balcony.
Sheet 2 (3 columns x 2 rows): alchemy workshop with a big bronze cauldron, disciples' dormitory, quiet meditation pavilion, scripture library with bookshelves, small martial-arts training yard with wooden dummies, spirit-herb field plot with a tiny fence.
```

**11-C 裝飾（一張 4×3，每個佔 1×1 格）：**
```
Isometric 2:1 dimetric decorations for a cozy xianxia village builder, 45-degree view like Kairosoft's "Dungeon Village", each item fitting on a single diamond tile. Same art style as the attached reference. 12 separate items in a 4 columns by 3 rows layout on a flat warm cream (#F5F2EB) background, generous space, no text:
stone lantern, blooming peach tree, twisted pine, decorative rock garden stone, bronze incense burner with a wisp of smoke, stone bench, bamboo clump, flower bed, small koi pond (2x2), wooden signpost (no letters), wishing well, red paper lantern pole.
```

**11-D 散修（每種一張，4 欄 × 3 列）：**
```
Using the attached chibi character sheet as the exact art-style reference, draw a new wandering cultivator character as an isometric walking sprite sheet: 4 columns = facing lower-left, lower-right, upper-left, upper-right (diagonal directions for a 45-degree isometric map), 3 rows = walk frame 1, standing, walk frame 2. Squishy 2-head-tall chibi, smooth thick dark-brown rounded outlines, flat cel shading. Flat warm cream (#F5F2EB) background, generous space between cells, no text.
Character: [例如：背著長劍的年輕劍修，藍白道袍／戴斗笠的中年散修，灰袍拄杖／背藥簍的女丹修，綠衣／肌肉壯碩的體修，赤膊纏布帶]
```

## 第十二批：新風格角色（2026-12-05 使用者定案全部角色改新風格）

以第十一批散修（`art_src/iso/iso_11d_*`）為準。每種外觀兩張：走路圖（4 欄：左下、右下、左上、右上；3 列：走路 1、站、走路 2）與動作圖（面向左下，4 欄 × 2 列：摸魚坐、睡覺、打坐、幹活／施法、揮砍、被打中、跪地求饒；面向右下時程式左右翻轉）。生圖時附第十一批劍修走路圖當風格參考；給已有走路圖的角色畫動作圖時，改附該角色自己的走路圖。米白 #F5F2EB 底。

外觀清單：
- 已有走路圖（第十一批）：劍修、斗笠散修、背簍女丹修、赤膊體修（只缺動作圖）。
- 新外觀 8 種：灰袍髮髻懶散外門、雙丸子頭少女、圓滾橙袍胖子、高馬尾冷面藍袍女、紫袍長辮簪花女、綠袍摺扇眼鏡書生、桃紅短髮紅髮夾少女、頭帶藏青袍嚴肅高個。
- 掌門 3 種：白鬚老掌門（白金袍）、黑髮青年男掌門（黑金袍）、黑髮青年女掌門（白玉袍）。

提示詞（`Character:` 那行換成上面的英文描述，見對話記錄或下方）：

走路圖：
```
Using the attached sprite sheet as the EXACT art-style reference (same proportions, same clean thick dark-brown outlines, same bright flat cel shading, same cute face style), draw a new character as an isometric walking sprite sheet: 4 columns = facing lower-left, lower-right, upper-left, upper-right (diagonal directions for a 45-degree isometric map), 3 rows = walk frame 1, standing, walk frame 2. Feet on the same baseline in every cell, same character size as the reference. Flat warm cream (#F5F2EB) background, generous space between cells, no text.
Character: ______
```

動作圖：
```
Using the attached sprite sheet as the EXACT reference for this same character (same outfit, hair, colors, proportions and art style), draw an action pose sheet facing lower-left (3/4 front view for a 45-degree isometric game). 4 columns x 2 rows, every pose a separate cell, feet or body resting on the same baseline, same character size as the reference. Flat warm cream (#F5F2EB) background, generous space between cells, no text, no props except those mentioned.
Row 1: sitting on the ground slacking off with a lazy smile; lying on the ground fast asleep with a "zzz" bubble; sitting cross-legged meditating with eyes closed and a faint glow; working hard swinging a hoe.
Row 2: casting a spell with one palm thrust forward and a small glowing light in the palm; swinging both empty hands to one side in a fierce melee strike (no weapon, the game draws it); getting hit, leaning back with eyes squeezed shut and sweat drops; kneeling with hands clasped, begging with teary eyes.
Character: ______
```

角色描述（英文）：
1. a lazy young male outer disciple in a plain grey robe with his hair in a top bun held by a wooden pin, half-asleep eyes
2. a cheerful young girl disciple with two hair buns tied with ribbons, light grey robe
3. a chubby young man in an orange-brown robe with messy short hair, always looks hungry
4. a cool young woman with a long high ponytail, dark blue robe, a little aloof
5. a gentle young woman in a lavender robe with a long braid and a small white flower hair pin
6. a scholarly young man in a pale green robe holding a folded fan, thin glasses
7. a bright young girl in a peach-pink robe with short bob hair and a red hair clip
8. a tall young man in a navy robe with a headband, very serious face
- 掌門：the sect master: an old man with a long white beard and white hair bun, white-and-gold robe, kindly but tired smile／the sect master: a young handsome man with long black hair half tied up, black-and-gold robe, confident／the sect master: a young elegant woman with long black hair and a jade hairpin, white-and-jade robe, calm smile
- 已有散修的動作圖：the sword cultivator／the bamboo-hat wanderer／the herb-basket girl／the bare-chested body cultivator in the attached sheet


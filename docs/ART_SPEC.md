# 摸魚掌門人 美術規格書 v0.3（修仙村物語・軟萌厚線 2D 手繪風）

> 本文件供 Gemini 與其他生圖 AI 使用。請連同已定稿的參考圖（`game/assets/art/hand/iso/`、`chars_v2/`）一起提供，依清單分項生成。
> 2026-12-05 起第 1 版（正面 3/4 俯視宗門、紙娃娃、比武姿勢等）全部刪除，只保留第 2 版「修仙村物語」用的素材；舊規格在 git 歷史裡。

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
| 視角 | 《冒險村物語》式斜 45 度等角（菱形格子，寬:高 = 2:1），一格 128×64 像素 |
| 建築 | 佔 2×2 格（議事大廳 3×3），入口朝左下；圖寬 ≈ 佔地格數 × 128 × 1.04 |
| 裝飾 | 佔 1×1 格（蓮池 2×2） |
| 角色 | 每種外觀一張走路圖（4 方向 × 3 幀）＋一張動作圖（4×2），每格 128，腳底對齊 |
| 底色 | 生圖一律米白 `#F5F2EB` 純色底，由程式去背 |
| 外框與光源 | 一致粗細的圓潤深棕外框；左上柔光，簡單橢圓影子 |
| 文字 | 匾額、告示牌、UI 框一律不寫字，由遊戲疊字 |

## 3. 交件與匯入流程

1. 原圖存到 `art_src/`（`iso/`、`chars_v2/`、`brand/`、`ui/`），保留底稿。
2. 建築與裝飾：`python3 tools/process_iso.py`（去背、切圖、縮放到 `game/assets/art/hand/iso/`，寫 `game/data/art.json` 的 `iso`）。
3. 角色：`python3 tools/process_chars_v2.py`（切成 `chars_v2/<外觀>_walk.png`、`<外觀>_act.png`，寫 `art.json` 的 `looks`）。
4. 地面貼圖：`python3 tools/make_ground.py`（程式產生，不用生圖）。
5. 去背、切線吸附等共用函式在 `tools/process_art.py`。

## 4. 授權備忘

- Gemini 生成的圖：商用前確認 Google 當時的服務條款允許商業使用。
- 字型：jf open 粉圓 2.1（SIL OFL 1.1）；標題毛筆字子集見 `game/assets/fonts/`。

## 第十批：開場標題頁（2026-12-05）

開場三頁照《摸魚修仙傳》：健康遊戲忠告 → 摸魚工作室出品（徽記圖 `game/assets/art/hand/ui/studio_moyu.png`，取自 `art_src/brand/`）→ 主標題。主標題目前用程式畫（水墨遠山＋等角議事大廳＋殿前摸魚的人＋毛筆字標題）；Gemini 交下面兩張後，存成 `art_src/title_bg_gemini.*`、`art_src/title_logo_gemini.*`，處理後放 `game/assets/art/hand/ui/title_bg.png`、`ui/title_logo.png`，檔案存在就會自動換上（`start_screen.gd`）。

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

地面不用等角地塊（一格一格拼起來像鱗片，2026-12-05 使用者反映），改用 `tools/make_ground.py` 產生的整片可重複草地與石板路貼圖，所以 11-A 不再需要。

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


## 第十三批：任務怪物（2026-12-05，競技場自動戰鬥用）

出任務在斜 45 度等角的競技場打怪（GDD「出任務」）。目前怪物是程式畫的替代圖（`game/scripts/view/monster_sprite.gd`），交圖後換上。每種怪物一張動作圖：**面向左下（3/4 前側）**，4 欄 × 1 列：站著、移動、攻擊、被打中；面向右下時程式左右翻轉。跟第十二批角色同風格同大小（附一張第十二批角色圖當參考），頭目約大 1.5 倍。米白 #F5F2EB 底，存成 `art_src/monsters/<id>_gemini.png`。

```
Using the attached chibi character sheet as the EXACT art-style reference (same clean thick dark-brown outlines, bright flat cel shading, cute rounded proportions), draw a monster for a cozy xianxia game as an action sheet facing lower-left (3/4 front view for a 45-degree isometric map). 4 columns x 1 row: idle, moving, attacking, getting hit (flinching with eyes squeezed shut). Same size as the reference character, feet on the same baseline. Flat warm cream (#F5F2EB) background, generous space between cells, no text.
Monster: ______
```

怪物描述（英文）：
1. slime — a round green jelly slime with big cute eyes
2. boar — a stubby brown wild boar with small tusks
3. boar_king — a huge dark-brown boar king with big tusks, spiky mane and a scar (boss, 1.5x)
4. wolf — a grey wolf with a fluffy tail, mischievous look
5. fox — an orange fox spirit with one tail and a floating blue flame
6. fox_queen — a white nine-tailed fox demon with pink markings and blue foxfire (boss, 1.5x)
7. bandit — a chubby mountain bandit with a headscarf, holding a wooden club
8. bandit_chief — a burly bandit chief with an eye patch and a big saber (boss, 1.5x)
9. snake — a green snake coiled up, tongue out
10. python_king — a giant purple-scaled python with a golden horn crown (boss, 1.5x)

## 第十四批：更多元的建築（2026-12-05）

跟第十一批建築同規格（斜 45 度等角、2×2 佔地、入口朝左下、米白 #F5F2EB 底、軟萌厚線）。生圖時附一張第十一批建築圖（例如 `game/assets/art/hand/iso/inn.png`）當風格參考。存成 `art_src/iso/iso_14a_gemini.png`、`iso_14b_gemini.png`、`iso_14c_gemini.png`。

**14-A（3 欄 × 2 列）：**
```
Isometric 2:1 dimetric buildings for a cozy xianxia village builder, 45-degree view like Kairosoft's "Dungeon Village", each building sitting on a 2x2 diamond footprint, entrance facing the lower-left. Use the attached building as the EXACT art-style reference: smooth thick dark-brown rounded outlines, flat cel shading, chunky cute proportions, warm palette. Each building on its own, centered in its cell, on a flat warm cream (#F5F2EB) background with lots of empty space, no ground tiles under them except a small soft shadow, no text, no signs with letters.
3 columns x 2 rows: terraced tea garden with neat green tea bushes and a tiny shed; two-story tavern restaurant with red lanterns and a balcony; small general goods stall with baskets of herbs under a cloth awning; talisman workshop with yellow paper talismans hanging to dry and an ink desk; talisman stall with a wooden counter covered in yellow talismans; spirit beast pen with a wooden fence, a hay hut and cute small spirit creatures.
```

**14-B（3 欄 × 2 列）：**
```
(same first paragraph as 14-A)
3 columns x 2 rows: spirit pet shop with cages and a cute fox-like pet in the window; steamy bathhouse with a wooden tub roof and rising steam; storyteller hall with an open stage, a little table and benches; martial arena with a raised stone platform, flags and weapon racks; training dojo with a wooden floor hall and practice dummies; herbal clinic with medicine cabinets and a red cross-like herb sign without letters.
```

**14-C（2 欄 × 2 列；聚靈陣 2×2、寶庫 2×2、山門牌坊 3×1 橫跨）：**
```
(same first paragraph as 14-A, but with these footprints)
2 columns x 2 rows: spirit-gathering array — a flat glowing jade formation circle on the ground with small stone pillars (2x2, mostly flat); treasure vault — a sturdy stone storehouse with a big bronze door and gold trim (2x2); grand mountain gate archway — a tall red-and-gold Chinese paifang gate (spans 3 tiles wide, 1 tile deep); a big stone lantern pair for the gate (1x1 each).
```

> 2026-12-05：第十三批（怪物 10 張）與第十四批（建築 14a／14b／14c）已交圖並套用：`tools/process_monsters.py`、`tools/process_iso.py`。

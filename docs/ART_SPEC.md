# 摸魚掌門人 美術規格書 v0.1（給 Gemini 與其他生圖 AI）

> 這份文件是給生圖 AI 看的。請把整份貼給 Gemini，再依「生圖清單」一次要一項。
> 生出來的圖一律先過 `tools/pixelize.py` 修成真正的像素圖，再放進遊戲。

## 1. 整體風格

- **基底**：沿用 CC0 素材包 **Ninja Adventure**（pixel-boy）的畫風。東方題材、俯視角、16×16 像素、粗黑外框、飽和但柔和的配色、圓潤可愛的比例（約 2 頭身）。
- **本作差異**：修仙宗門，不是忍者。服裝是道袍、髮髻、拂塵；建築是飛簷屋頂、紅柱、石階、牌坊。
- **調性**：正經修仙世界＋黑色幽默。角色要能從動作看出「在摸魚」：趴著睡、蹲著釣魚、伸懶腰。
- **不要**：寫實比例、漸層、模糊陰影、反鋸齒邊、超過調色盤的顏色、文字、浮水印、日式忍者面罩。

## 2. 技術規格（最重要，請照做）

| 項目 | 規格 |
| --- | --- |
| 單格大小 | 16×16 像素（角色、地塊）；建築可以是 16 的倍數，例如 48×48、80×64 |
| 視角 | 俯視（略帶 3/4 斜角），與 Ninja Adventure 相同 |
| 外框 | 1 像素深色外框 |
| 顏色 | 只用 `tools/palette.hex` 裡的顏色（約 60 色，取自 Ninja Adventure）；一張圖不超過 16 色 |
| 背景 | 純色、和角色差很多的顏色（例如洋紅 #FF00FF），方便去背；**地塊**例外，要畫滿整格 |
| 光源 | 左上方 |
| 生圖尺寸 | 請 AI 畫成「每個像素是一個清楚的方塊」的放大圖，例如 16×16 放大 32 倍 = 512×512。格子要整齊、不要模糊 |

### 角色表（sprite sheet）格式

- 4 欄 × N 列，每格 16×16。
- **欄 = 方向**：第 1 欄朝下（正面）、第 2 欄朝上（背面）、第 3 欄朝左、第 4 欄朝右。
- **列 = 幀**：第 1~4 列是走路 4 幀；第 5 列「坐著／摸魚」；第 6 列「睡覺」（可只畫朝下那格）。
- 跟 Ninja Adventure 的 `SpriteSheet.png` 排法一致，遊戲可以直接讀。

## 3. 生圖清單（依優先順序）

Ninja Adventure 已經有的（草地、路、水、樹、石頭、一般村民）**不用畫**。下面是它缺、本作一定要的：

### 第一批（試作，先做這 4 項確認風格）
1. **外門弟子角色表**：灰藍色道袍、黑色髮髻、布鞋。4 欄 × 6 列。
2. **煉丹房**：48×48。小屋，正中一座青銅煉丹爐、煙囪冒煙、紅柱、深褐瓦屋頂。
3. **靈田地塊**：16×16 × 3 種（翻土、剛發芽、長成的發光靈草）。
4. **宗門大殿**：80×48。飛簷紅柱、朱紅屋頂、匾額處留白（不要寫字）。

### 第二批
5. 內門弟子角色表（墨綠道袍）、煉丹師角色表（紅袍、圍裙）、掌門角色表（白袍、長鬚、拂塵）
6. 靜室（32×32，藍瓦、門口蒲團）、弟子房（32×32，灰瓦、晾衣竿）、山門牌坊（48×32，朱紅）
7. 池塘邊的釣魚竿道具（16×16）、後山的大樹蔭（32×32）
8. 狀態小圖示 8×8：摸魚（魚）、睡覺（Zzz）、八卦（對話框）、偷練（小火焰）、下山（腳印）

## 4. 可直接複製給 Gemini 的提示詞

**角色表範例：**
```
Pixel art sprite sheet, top-down RPG, Ninja Adventure asset pack style.
A chibi Chinese xianxia sect disciple: grey-blue Taoist robe, black hair bun, cloth shoes.
Exactly 16x16 pixels per frame, drawn as a crisp upscaled grid (each pixel = 32x32 block), no anti-aliasing, no blur, no gradients.
Layout: 4 columns x 6 rows. Columns = facing down, up, left, right. Rows 1-4 = walking frames, row 5 = sitting lazily, row 6 = sleeping.
1-pixel dark outline, light from top-left, max 16 colors, flat magenta #FF00FF background. No text.
```

**建築範例：**
```
Pixel art building, top-down RPG, Ninja Adventure asset pack style, 3/4 view.
A small Chinese xianxia alchemy hut: bronze pill furnace in front, chimney with smoke, red pillars, dark brown tiled roof with upturned eaves.
Exactly 48x48 pixels, drawn as a crisp upscaled grid (each pixel = 16x16 block), no anti-aliasing, no blur.
1-pixel dark outline, light from top-left, flat magenta #FF00FF background. No text.
```

## 5. 交件與轉檔

1. Gemini 的原圖存到 `art_src/`（之後可以重新轉檔）。
2. 轉檔：
   ```
   python tools/pixelize.py art_src/disciple_grey.png -o game/assets/art/chars/disciple_grey.png --kind sheet --cols 4 --rows 6 --preview
   python tools/pixelize.py art_src/alchemy.png -o game/assets/art/buildings/alchemy.png --kind sprite --preview
   python tools/pixelize.py art_src/field_1.png -o game/assets/art/tiles/field_1.png --kind tile
   ```
3. 看 `_preview.png` 檢查，沒問題就在 `game/data/art.json` 登記（格式見檔案內範例），遊戲就會改用新圖。
4. 不滿意就請 Gemini 重畫，不要手動在遊戲裡調色。

## 6. 目前已套用的 Ninja Adventure 素材

- 完整素材包放在 Mac mini：`/Users/jimmy/Projects/_assets/NinjaAdventure/`（不進 git，89MB）。
- 用到的部分由 `tools/import_ninja_adventure.py <素材包資料夾>` 複製到 `game/assets/art/ninja_adventure/`，並組出池塘、靈田、廣場。
- 對應關係在 `game/data/art.json`：大殿＝紅瓦廟、靜室＝石屋、煉丹房＝窯爐、弟子房＝土屋、山門＝鳥居（之後由 Gemini 換成修仙風牌坊）；弟子外觀 9 種，`Master`（白鬍子老者）保留給掌門。

## 7. 授權

- Ninja Adventure：CC0，可商用、免署名（仍會在製作名單致謝 pixel-boy）。
- Gemini 生成的圖：使用前確認 Google 當時的服務條款允許商業使用。
- 字型 俐方體11號：免費可商用。

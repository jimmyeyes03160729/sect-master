class_name PixelArt
extends RefCounted
## 第 1 階段的佔位像素圖：全部用程式畫 16×16 的圖。
## 之後換成 AI 生成的正式素材時，只要讓 tex()/character() 改成讀 res://assets/ 的圖即可。

const T := 16

static var _cache: Dictionary = {}


static func tex(key: String) -> Texture2D:
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(T, T, false, Image.FORMAT_RGBA8)
	match key:
		"grass_0", "grass_1", "grass_2":
			_grass(img, int(key.right(1)))
		"path":
			_noise_fill(img, Color("#c9b27c"), Color("#b89f69"), 7)
			for i in 3:
				img.set_pixel(_h(i, 1) % T, _h(i, 2) % T, Color("#a48c5a"))
		"plaza":
			_stone(img)
		"field":
			_field(img)
		"water_0", "water_1":
			_water(img, int(key.right(1)))
		"tree":
			_grass(img, 0)
			_tree(img)
		"bush":
			_grass(img, 1)
			_bush(img)
		_:
			img.fill(Color.MAGENTA)
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


## 弟子小人：robe=道袍顏色，frame 0/1 = 走路兩幀，2 = 坐著（摸魚、睡覺）。
static func character(robe: Color, frame: int) -> Texture2D:
	var key := "char_%s_%d" % [robe.to_html(false), frame]
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(T, T, false, Image.FORMAT_RGBA8)
	var skin := Color("#f1c9a0")
	var hair := Color("#2b2321")
	var robe_dark := robe.darkened(0.3)
	var belt := Color("#e8d9a8")
	var sitting := frame == 2
	var y0 := 3 if sitting else 1  # 坐下時整個人矮兩格
	# 頭髮與髮髻
	_rect(img, 6, y0, 4, 1, hair)
	_rect(img, 5, y0 + 1, 6, 2, hair)
	# 臉
	_rect(img, 5, y0 + 3, 6, 3, skin)
	img.set_pixel(6, y0 + 4, Color("#1a1a1a"))
	img.set_pixel(9, y0 + 4, Color("#1a1a1a"))
	# 道袍
	_rect(img, 4, y0 + 6, 8, 5, robe)
	_rect(img, 4, y0 + 6, 1, 5, robe_dark)
	_rect(img, 11, y0 + 6, 1, 5, robe_dark)
	_rect(img, 5, y0 + 8, 6, 1, belt)
	# 手
	img.set_pixel(3, y0 + 8, skin)
	img.set_pixel(12, y0 + 8, skin)
	if sitting:
		_rect(img, 3, y0 + 11, 10, 2, robe_dark)
	else:
		# 腳：兩幀交替
		var shoe := Color("#3a2a20")
		if frame == 0:
			_rect(img, 5, 12, 2, 2, robe_dark)
			_rect(img, 9, 12, 2, 2, robe_dark)
			_rect(img, 5, 14, 2, 1, shoe)
			_rect(img, 9, 14, 2, 1, shoe)
		else:
			_rect(img, 6, 12, 2, 2, robe_dark)
			_rect(img, 8, 12, 2, 2, robe_dark)
			_rect(img, 6, 14, 2, 1, shoe)
			_rect(img, 8, 14, 2, 1, shoe)
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


# ───────────────────────── 繪圖小工具 ─────────────────────────

static func _h(a: int, b: int) -> int:
	return absi(hash(Vector2i(a, b)))


static func _rect(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	img.fill_rect(Rect2i(x, y, w, h), c)


static func _noise_fill(img: Image, base: Color, alt: Color, seed_value: int) -> void:
	img.fill(base)
	for y in T:
		for x in T:
			if _h(x + seed_value * 31, y) % 5 == 0:
				img.set_pixel(x, y, alt)


static func _grass(img: Image, variant: int) -> void:
	_noise_fill(img, Color("#6fa04a"), Color("#5f8f3e"), variant + 1)
	var tuft := Color("#88b85c")
	for i in 3:
		var x := _h(variant, i) % 14 + 1
		var y := _h(i, variant + 9) % 13 + 2
		img.set_pixel(x, y, tuft)
		img.set_pixel(x, y - 1, tuft)


static func _stone(img: Image) -> void:
	img.fill(Color("#b9b2a2"))
	var line := Color("#9c9584")
	_rect(img, 0, 7, 16, 1, line)
	_rect(img, 0, 15, 16, 1, line)
	_rect(img, 7, 0, 1, 7, line)
	_rect(img, 3, 8, 1, 7, line)
	_rect(img, 12, 8, 1, 7, line)


static func _field(img: Image) -> void:
	img.fill(Color("#7a5a3a"))
	for row in [2, 7, 12]:
		_rect(img, 0, row + 2, 16, 1, Color("#664a2f"))
		for x in [2, 7, 12]:
			_rect(img, x, row, 2, 2, Color("#5fb04a"))
			img.set_pixel(x + 1, row - 1, Color("#8fd46a"))


static func _water(img: Image, frame: int) -> void:
	img.fill(Color("#3f7fb8"))
	var hl := Color("#6aa6d8")
	for i in 3:
		var x := (_h(i, 3) + frame * 3) % 12
		var y := _h(i, 4) % 14 + 1
		_rect(img, x, y, 4, 1, hl)


static func _tree(img: Image) -> void:
	_rect(img, 7, 11, 2, 4, Color("#6b4a2b"))
	var leaf := Color("#2f6b34")
	var leaf_hl := Color("#3f8a44")
	_rect(img, 3, 3, 10, 8, leaf)
	_rect(img, 5, 1, 6, 2, leaf)
	_rect(img, 4, 4, 4, 3, leaf_hl)
	_rect(img, 2, 5, 1, 4, leaf)
	_rect(img, 13, 5, 1, 4, leaf)


static func _bush(img: Image) -> void:
	_rect(img, 3, 8, 10, 6, Color("#3f7a3a"))
	_rect(img, 5, 6, 6, 2, Color("#3f7a3a"))
	_rect(img, 5, 8, 3, 2, Color("#56994d"))

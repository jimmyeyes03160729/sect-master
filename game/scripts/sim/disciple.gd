class_name Disciple
extends RefCounted
## 一位弟子的純資料。只放狀態，不放畫面；行為決策在 SectSim 裡。

var id: int = 0
var name: String = ""
var traits: Array[String] = []
var root: int = 50            ## 靈根 1~100，影響修煉速度
var comprehension: int = 50   ## 悟性 1~100，影響突破成功率
var mood: float = 70.0        ## 心情 0~100
var loyalty: float = 60.0     ## 忠誠 0~100
var alignment: int = 0        ## 正魔指數 -100(魔)~+100(正)
var job: String = ""          ## 被指派的職司 id，空字串 = 沒有職司
var activity: String = "rest" ## 今天實際在做的活動 id
var location: String = "dorm" ## 今天所在地點 id（對應 map.json）
var realm: int = 1            ## 練氣第幾層（10 以上 = 築基）
var cultivation: float = 0.0  ## 目前修為
var watched_days: int = 0     ## 還剩幾天被掌門盯著
var away_days: int = 0        ## 下山還剩幾天
var injured_days: int = 0     ## 養傷還剩幾天
var deter_days: int = 0       ## 剛被罰過，還有幾天不太敢偷懶
var punish_days: int = 0      ## 受罰（罰抄、掃茅廁）還剩幾天
var punish_loc: String = ""   ## 受罰地點（對應 map.json）
var constitution: int = 50    ## 根骨 1~100：戰力、受傷時間
var element: String = ""      ## 五行靈根屬性（talents.json 的 elements）
var skills: Dictionary = {}   ## 技藝熟練度：技藝 id → 0~100
var ambition: String = ""     ## 志向（talents.json 的 ambitions）
var technique: String = ""    ## 主修功法 id
var tech_levels: Dictionary = {}  ## 功法 id → 層數（1~5）
var tech_progress: float = 0.0    ## 主修進度，沿用舊存檔欄位
var tech_side: Dictionary = {}    ## 類別 → 副修功法 id
var tech_book_progress: Dictionary = {} ## 非主修功法 id → 已累積的進度
var errand: Dictionary = {}   ## 出門辦事：{"kind": "caravan"/"mission", ...}；空 = 一般下山或在宗門
var spy: String = ""          ## 臥底：""＝不是；"overlord"／"gang"＝誰派來的（畫面上看不出來，SpyRules）
var spy_known: bool = false    ## 已被識破
var spy_turned: bool = false   ## 已策反（反過來幫宗門）
var spy_suspicion: int = 0     ## 動手過幾次（越多越容易被識破）
var look: int = -1            ## 外觀編號（-1 = 用 id 決定；招收的新弟子會隨機給，候選人預覽才會跟收下後一樣）
var appearance: Dictionary = {}  ## 紙娃娃：head / body / expression 各保留各自的素材 ID。

var weapon_id: String = ""          ## 空字串＝拳頭
var weapon_inventory: Array[String] = []
var personal_stones: int = 0          ## 私人月俸與交易所得
var last_weapon_trip: int = -9999
var weapon_auto_trade: bool = true
var private_ward: bool = false        ## 護身法器，擋一次場外先手

## 本月統計（月結後歸零）
var month_work_days: int = 0
var month_slack_days: int = 0


func skill(id: String) -> float:
	return float(skills.get(id, 0.0))


func tech_level(id: String) -> int:
	return int(tech_levels.get(id, 0))


func tech_progress_for(id: String) -> float:
	return tech_progress if id == technique else float(tech_book_progress.get(id, 0.0))


func set_tech_progress_for(id: String, value: float) -> void:
	if id == technique:
		tech_progress = value
	else:
		tech_book_progress[id] = value


## 決定外觀用的編號。
func look_index() -> int:
	return look if look >= 0 else id


func has_trait(trait_id: String) -> bool:
	return traits.has(trait_id)


func is_away() -> bool:
	return away_days > 0


func alignment_key() -> String:
	if alignment >= 25:
		return "ALIGN_RIGHTEOUS"
	if alignment <= -25:
		return "ALIGN_DEMONIC"
	return "ALIGN_NEUTRAL"


## 存檔用：把所有欄位轉成純字典（陣列轉成一般 Array，存檔格式才穩定）。
func to_save() -> Dictionary:
	var out := {}
	for p in get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var v: Variant = get(p.name)
		if v is Array:
			var plain: Array = []
			plain.assign(v)
			v = plain
		out[p.name] = (v as Dictionary).duplicate(true) if v is Dictionary else v
	return out


## 讀檔用：只讀認得的欄位，舊存檔少的欄位維持預設值。
func load_save(s: Dictionary) -> void:
	for p in get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or not s.has(p.name):
			continue
		var cur: Variant = get(p.name)
		if cur is Array:
			(cur as Array).assign(s[p.name])
		elif cur is Dictionary:
			var loaded: Variant = s[p.name]
			if loaded is Dictionary:
				set(p.name, (loaded as Dictionary).duplicate(true))
		else:
			set(p.name, s[p.name])


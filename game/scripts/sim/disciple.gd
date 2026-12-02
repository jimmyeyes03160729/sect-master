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

## 本月統計（月結後歸零）
var month_work_days: int = 0
var month_slack_days: int = 0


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

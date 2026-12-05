#!/usr/bin/env python3
"""事件卡的原稿：在這裡寫文案與效果，執行後產生 game/data/stories.json，並把文字寫進翻譯表。

用法：python tools/stories_src.py
（需要 opencc 產生簡體欄位：pip install opencc-python-reimplemented 或 opencc）

每個事件：
  id, title, body, weight（越大越常出現）, cooldown（天）, once（只出一次）
  need：level_min / level_max {地點: 等級}、construction（施工中才會出）、stock_min、min_day、room（弟子房還有空位）、grudge_min（黑道結的仇）、
        star_min（宗門星級）、enforcer（要有執法長老）、elder（"works"／"teaching"／"envoy"：要有這位長老）
  target：主角條件 trait / job / min_align / max_align / enforcer / enforcer_style /
          elder_post（主角是哪位長老）/ spy_hidden（true＝沒被識破的臥底、false＝清白的人；兩張同文案的卡配成一對，玩家分不出真假）/ min_realm
  needs_other：要有第二位弟子在宗門
  options：text、result、effects；可加 cost（花靈石，不夠就不能選）、need_stock、
           chance（成功機率）或 chance_stat（用主角的某個數值/100 當機率，例如 loyalty），
           以及失敗時的 fail_result / fail_effects
  candidate：這張卡附一位候選人（fair / walkin / orphan / bought，見 economy.json 的 recruit.profiles），文字用 {cand}
效果 key：expose（主角若是臥底就當場識破）、suspicion（主角若是臥底，嫌疑 +N）、displeasure（上級不滿值）、tribute（每月貢金永久增減）、pay_debt（補繳欠款）、hand_over（主角被押去當人質，從宗門除名）、spy（處置臥底："expel"／"turn"／"flee"／"harsh"，見 SpyRules.handle）、subjugate（被迫臣服，貢金 ×1.5）、lose_technique（藏經閣隨機少一本功法）、duel（"spar"／"death"，主角和配角上演武場比武）、stones、stock{產品: 數量}、build（施工進度）、dismiss_enforcer、recruit（收下候選人）、recruit_loyalty（收下時加忠誠）、grudge（仇恨增減）、
          fortune（氣運）、faith（信仰）、technique（功法 id，或 "random:最高品階"），
          以及 mood / loyalty / align / cult / rest（休息天數）/ away（下山天數）/ deter（幾天不太敢偷懶），
          後面加 _other 是配角、加 _all 是全宗。
文字參數：{name} 主角、{other} 配角、{elder} 執法長老、{overlord} 上級宗門、{loc} 工地、{star} 宗門星級、{cand} 候選人。
"""
import csv
import io
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

SETTINGS = {"first_day": 6, "min_gap_days": 7, "daily_chance": 0.14, "default_cooldown": 150}

E = []


def ev(id, title, body, options, weight=10, **kw):
    E.append(dict(id=id, title=title, body=body, options=options, weight=weight, **kw))


def opt(text, result, cost=0, **kw):
    o = dict(text=text, result=result, **kw)
    if cost:
        o["cost"] = cost
    return o


# ───────────── 弟子之間 ─────────────
ev("pill_theft", "丹藥失竊", "煉丹房少了三顆丹藥。{name}的嘴角還沾著藥粉，打嗝都是丹香。", [
    opt("罰他掃一個月茅廁", "{name}一邊掃茅廁一邊打嗝，連茅廁都香了。", effects={"mood": -8, "loyalty": -3, "deter": 10}),
    opt("算了，就當給他補身體", "{name}感動得痛哭流涕，修為還真的漲了一截。", effects={"cult": 15, "loyalty": 5}),
    opt("讓他當試藥弟子", "{name}試了七種丹藥，居然悟出一點門道。", chance=0.5, effects={"cult": 25},
        fail_result="{name}試到第三種就開始說自己是一隻鶴，休養了五天。", fail_effects={"rest": 5, "mood": -4}),
], need={"level_min": {"alchemy": 1}})

ev("brawl", "為了茅廁大打出手", "{name}和{other}為了誰先用茅廁，在廣場上打成一團，圍觀的人比幹活的多。", [
    opt("各打五十大板", "兩人揉著屁股回去幹活，三天不敢坐下。", effects={"mood": -5, "mood_other": -5, "deter": 5, "deter_other": 5}),
    opt("上演武場比劃比劃（點到為止）", "兩人擺開架勢，圍觀的人搬來了板凳和瓜子。", effects={"duel": "spar"}),
    opt("罰他們一起掃茅廁", "掃完之後兩人成了好兄弟，因為只有對方懂那種痛。", effects={"mood": -2, "mood_other": -2, "loyalty": 3, "loyalty_other": 3}),
], needs_other=True)

ev("death_pact", "生死狀", "{name}和{other}積怨已深，兩人拿著一張寫好的生死狀來找掌門蓋印，墨跡還沒乾。", [
    opt("准了，生死各安天命", "全宗門的人都來了，沒有人帶瓜子。", effects={"duel": "death"}),
    opt("改成點到為止", "兩人都不太甘心，但還是上了演武場。", effects={"duel": "spar"}),
    opt("當場撕掉生死狀", "兩人瞪著對方走了，聽說晚飯都坐在桌子的兩頭。", effects={"mood": -4, "mood_other": -4, "loyalty": -3, "loyalty_other": -3}),
], weight=4, cooldown=240, needs_other=True, target={"trait": "brawler"}, need={"min_day": 90})

ev("sworn_brothers", "半夜結拜", "{name}和{other}半夜在後山結拜，點的香是從議事大廳偷來的。", [
    opt("祝福他們", "兩人感動地發誓要一起為宗門賣命，然後一起去摸魚。", effects={"mood": 5, "mood_other": 5, "loyalty": 4, "loyalty_other": 4}),
    opt("香錢從月俸扣", "兩人扣了錢，結拜誓詞多了一句：「掌門小氣。」", effects={"stones": 3, "mood": -4, "mood_other": -4}),
], needs_other=True)

ev("crush", "門口的野花", "{name}在{other}的房門口放了一束野花，被半個宗門看到了。", [
    opt("掌門出面撮合", "兩人紅著臉一起去靈田幹活，那天靈草長得特別好。", chance=0.5,
        effects={"mood": 10, "mood_other": 8},
        fail_result="被婉拒了。{name}在池塘邊坐了一整晚，魚都替他尷尬。", fail_effects={"mood": -10}),
    opt("宗門禁止兒女私情", "{name}默默把花收回去，插在自己床頭。", effects={"mood": -6, "align": 3}),
    opt("假裝沒看到", "第二天，{other}的門口多了兩束花。整個宗門開始下注。", effects={"mood_all": 2}),
], needs_other=True)

ev("staring_bet", "發呆比賽", "{name}和{other}打賭誰能在池塘邊坐最久不動，已經坐了兩天。", [
    opt("叫他們回去幹活", "兩人站起來的時候腳都麻了，被扶回去的。", effects={"mood": -3, "mood_other": -3}),
    opt("掌門也下注", "掌門押對了，贏了一筆。輸的人說掌門作弊，因為掌門偷偷搔了另一個人的癢。", cost=5, chance=0.5,
        effects={"stones": 12, "mood_all": 3},
        fail_result="掌門押錯了。贏的那個人說他早就睡著了，所以才沒動。", fail_effects={"mood_all": 3}),
], needs_other=True)

ev("cooking", "輪到他煮飯", "今天輪到{name}煮飯。現在整個宗門都在排隊上茅廁。", [
    opt("換人煮", "{name}被撤下廚房，鬆了一口氣，大家也是。", effects={"mood": -2, "mood_all": 2}),
    opt("「吃下去也是修行」", "全宗弟子含淚吃完，據說腸胃的修為都提升了。", effects={"cult_all": 4, "mood_all": -5}),
    opt("讓他專心練廚藝", "{name}從此專攻廚藝，一個月後大家都胖了一圈，心情很好。", chance=0.6,
        effects={"mood_all": 6},
        fail_result="{name}練出一道「斷腸湯」，名副其實。", fail_effects={"mood_all": -6, "rest": 2}),
])

ev("rumor_master", "掌門的往事", "宗門裡在傳：掌門年輕時曾被{overlord}的宗主甩過。", [
    opt("嚴禁議論", "沒人敢說了，但大家看掌門的眼神都多了一點同情。", effects={"mood_all": -3, "deter_all": 3}),
    opt("澄清：是我甩他的", "大家更興奮了，八卦傳得更兇。", effects={"mood_all": 5}),
    opt("默默點頭", "弟子們突然覺得掌門很可憐，那幾天沒人好意思摸魚。", effects={"loyalty_all": 3, "deter_all": 4}),
])

ev("ghost_backhill", "後山怪聲", "半夜後山傳來哭聲，{name}說他看到一道白影飄過竹林。", [
    opt("派{name}去查", "原來是{other}躲在後山偷練功，練到哭。", chance=0.5, effects={"cult_other": 10, "mood": 3},
        fail_result="{name}什麼都沒查到，嚇得三天睡不著。", fail_effects={"mood": -8}),
    opt("貼張符了事", "符貼上去之後就沒聲音了。賣符的說這叫專業。", cost=5, effects={"mood_all": 2}),
    opt("聽說後山有寶，派人去挖", "挖到一罐不知道誰埋的靈石！", chance=0.3, effects={"stones": 40, "mood_all": 3},
        fail_result="挖出一雙破草鞋。是誰的？沒人承認。", fail_effects={"mood_all": -2}),
], needs_other=True)

ev("lazy_genius", "摸魚悟道", "{name}在池塘邊摸了好幾個月的魚，今天突然站起來說：「我悟了。」", [
    opt("讓他閉關", "{name}閉關三天，出關時周身靈氣翻湧。摸魚果然是大道。", chance=0.5, effects={"cult": 40, "mood": 5},
        fail_result="{name}閉關三天，出來說：「悟錯了。」然後又去摸魚。", fail_effects={"mood": 5}),
    opt("叫他回去幹活", "{name}嘆了一口氣：「凡人不懂。」", effects={"mood": -5, "loyalty": -2}),
], target={"trait": "lazy"}, weight=8)

ev("burnout", "站著睡著", "{name}連續做了二十天，今天在幹活的時候站著睡著了，還打呼。", [
    opt("放他三天假", "{name}睡了三天，醒來第一句話是：「今天要做什麼？」", effects={"rest": 3, "mood": 12}),
    opt("頒發「勤勞弟子」稱號", "{name}感動得不得了，第二天又站著睡著了。", effects={"mood": 4, "loyalty": 6}),
], target={"trait": "diligent"}, weight=8)

ev("side_business", "仙門直營店", "{name}偷偷把宗門的靈草拿去山下賣，還掛了一塊「仙門直營」的招牌。", [
    opt("收歸宗門經營", "生意不錯，但{name}說掌門搶他飯碗。", effects={"stones": 15, "mood": -6}),
    opt("抽三成", "{name}爽快答應，帳本上寫的是「孝敬掌門」。", effects={"stones": 6, "align": -3, "loyalty": 3}),
    opt("關掉，不准再犯", "{name}把招牌拆了，改掛「仙門加盟」。", effects={"align": 3, "mood": -4}),
], target={"trait": "greedy"}, weight=8)

ev("timid_ghost", "抱著棉被的弟子", "{name}聽說宗門鬧鬼，半夜抱著棉被睡到議事大廳門口。", [
    opt("掌門陪他守夜", "一夜無事。{name}說有掌門在，鬼都不敢來，因為掌門打呼太大聲。", effects={"mood": 8, "loyalty": 6}),
    opt("跟他說鬼最怕勤快的人", "{name}這幾天勤快得嚇人，連鬼都不敢靠近。", effects={"deter": 7, "mood": -2}),
], target={"trait": "timid"}, weight=8)

ev("demonic_book", "枕頭下的魔功", "{name}的枕頭底下搜出一本《血煞大法》，書頁折了好幾個角，顯然看得很認真。", [
    opt("沒收燒掉", "書燒了。{name}很失落，但看起來正常了一點。", effects={"align": 6, "mood": -6}),
    opt("讓他繼續練，但不准說出去", "{name}進步神速，就是眼睛有點紅。", effects={"cult": 30, "align": -15, "loyalty": 5}),
    opt("掌門沒收，收進藏經閣", "掌門看了一整晚，隔天黑眼圈很重，默默把書放進藏經閣最裡面。", effects={"align_all": -2, "technique": "xuesha"}),
], target={"max_align": 10}, weight=7, cooldown=300)

ev("righteous_banner", "仁義之師", "{name}在山下打跑了一群山賊，鎮民送來一面「仁義之師」的錦旗。", [
    opt("掛在議事大廳", "錦旗掛起來，整個大廳都亮了，漏雨的地方剛好被擋住。", effects={"align_all": 3, "mood_all": 3}),
    opt("把錦旗拿去賣", "錦旗賣了 8 靈石。隔天鎮民又送來一面：「見利忘義」。", effects={"stones": 8, "align_all": -2}),
], target={"min_align": 15}, weight=7)

ev("strange_egg", "奇怪的蛋", "{name}從山下回來，背著一顆比頭還大的蛋，說是路邊撿的。", [
    opt("孵孵看", "孵出一隻會說人話的鵝。牠罵人很難聽，但大家都很愛牠。", chance=0.5, effects={"mood_all": 6},
        fail_result="孵了一個月，孵出一顆更大的蛋。", fail_effects={"mood_all": -1}),
    opt("煎了", "煎蛋夠全宗吃一頓，{name}還分到最大塊。", effects={"mood_all": 3, "cult": 5}),
], weight=7)

ev("master_birthday", "掌門壽辰", "今天是掌門壽辰，弟子們偷偷湊了錢，說要給掌門一個驚喜。", [
    opt("開心收下", "驚喜是一張全宗弟子聯名的「感謝掌門」卷軸。後面附了一張請假單。", effects={"mood_all": 6, "loyalty_all": 3}),
    opt("叫大家回去幹活", "弟子們默默散了。那天的飯很鹹，不知道是誰的眼淚。", effects={"loyalty_all": -3, "mood_all": -3}),
], once=True, need={"min_day": 60})

# ───────────── 宗門裡出事 ─────────────
ev("alchemy_explosion", "炸爐", "煉丹房轟的一聲，{name}頂著一頭爆炸頭走出來，手裡還捧著半顆焦黑的丹藥。", [
    opt("先請大夫治傷", "{name}包紮好了，爆炸頭留著，說是新造型。", cost=8, effects={"mood": 3, "loyalty": 3}),
    opt("叫他繼續煉", "誤打誤撞，這一爐居然出了好丹！", chance=0.4, effects={"stock": {"pill": 4}, "mood": 4},
        fail_result="又炸了一次。{name}這下真的要休養了。", fail_effects={"rest": 6, "mood": -6}),
    opt("怪丹爐太爛", "工匠檢查了半天，說丹爐沒問題，是人的問題。", effects={"mood": -3}),
], target={"job": "alchemist"}, need={"level_min": {"alchemy": 1}})

ev("field_pests", "靈田長蟲", "靈田裡冒出一窩靈蟲，把靈草啃得只剩梗，蟲還長得特別肥。", [
    opt("全宗出動抓蟲", "大家趴在田裡抓了一整天，靈草保住了，人倒是累壞了。", effects={"mood_all": -3, "stock": {"herb": 3}}),
    opt("抓來煉丹", "靈蟲煉成的丹意外好用！", chance=0.5, effects={"stock": {"pill": 3}},
        fail_result="煉出來的丹會動，沒人敢吃。", fail_effects={"mood_all": -1}),
    opt("放著不管", "蟲吃飽就走了，田裡只剩一堆梗和一張「謝謝招待」的葉子。", effects={"stock": {"herb": -5}}),
], need={"level_min": {"field": 1}})

ev("fish_spirit", "池塘的魚開口了", "池塘裡那條被大家摸了一整年的魚，今天突然開口說話：「你們夠了沒有？」", [
    opt("收為鎮宗靈獸", "魚接受了，但要求每天一顆丹藥，還不准別人再摸牠。", effects={"mood_all": 5, "stock": {"pill": -1}}),
    opt("燉了", "{name}喝了一碗魚湯，修為大增，但從此不敢靠近池塘。", effects={"cult": 20, "align": -3, "mood_all": -2}),
    opt("跟牠談判", "魚答應不再罵人，條件是弟子們少摸點魚。大家很不甘願。", effects={"deter_all": 5, "mood_all": -2}),
], once=True, need={"min_day": 90})

ev("leaky_roof", "屋頂比篩子還透", "大雨連下三天，議事大廳的屋頂漏得跟篩子一樣，大家在裡面撐傘開會。", [
    opt("花錢補屋頂", "屋頂補好了，雖然補丁的顏色跟原本的不一樣。", cost=15, effects={"mood_all": 3}),
    opt("叫雜役用茅草塞", "塞好了，又漏了，又塞好了。雜役說這是一種修行。", effects={"mood_all": -2}),
    opt("宣稱這是「承天之露」", "弟子們半信半疑地在雨中打坐，修為漲了一點，也感冒了一片。", effects={"cult_all": 3, "mood_all": -4}),
], need={"level_max": {"hall": 1}}, weight=8)

ev("mouse_plague", "鼠患", "弟子房鬧老鼠。{name}的被子被咬了一個洞，形狀很像宗門地圖。", [
    opt("養隻貓", "貓來了，老鼠跑了。貓現在睡在{name}的床上，{name}睡地上。", cost=6, effects={"mood_all": 3}),
    opt("當作天意，照著洞擴張地盤", "大家研究了一下午，發現洞把山門咬掉了，決定當作沒看到。", effects={"mood_all": 1}),
], need={"level_min": {"dorm": 1}, "level_max": {"dorm": 1}}, weight=8)

ev("scaffold_rod", "鷹架少了一根", "{loc}的工地上，昨天搭好的鷹架今天少了一根竹竿。", [
    opt("派人守夜", "守夜的人抓到了小偷：一隻扛著竹竿的猴子。", effects={"mood": -2, "build": 1}),
    opt("查查看是誰拿的", "查到是{name}拿去當釣竿了，釣到兩條魚。", effects={"mood": 2, "build": -2, "deter": 4}),
], need={"construction": True})

ev("spirit_rain", "天降靈雨", "天空飄起帶著靈氣的細雨，聞起來有一點甜。", [
    opt("全宗出去淋雨修煉", "大家修為都漲了一截，順便洗了個澡。", effects={"cult_all": 8, "mood_all": -1}),
    opt("拿盆接起來賣", "接了三大缸，拿到山下賣了個好價錢。", effects={"stones": 12}),
], weight=6)

# ───────────── 外人上門 ─────────────
ev("scam_salesman", "推銷法寶", "一個穿得很亮的人上門推銷「九轉玲瓏塔」，說能讓宗門靈氣翻倍，只要 30 靈石。", [
    opt("買！", "居然是真的！宗門的靈氣濃了一點點。", cost=30, chance=0.2, effects={"cult_all": 15},
        fail_result="塔放在議事大廳三天就掉漆，底下刻著「山下雜貨鋪出品」。", fail_effects={"mood_all": -2}),
    opt("殺價到 5 靈石", "買到一座很亮的塔。至少很亮。", cost=5, effects={"mood_all": 1}),
    opt("請他出去", "推銷員走之前，送了大家一人一張傳單。", effects={}),
])

ev("challenger", "踢館", "一個背著大刀的人站在山門口大喊：「叫你們最能打的出來！」", [
    opt("派{name}迎戰", "{name}三招把對方打趴，對方留下盤纏當學費。", chance=0.55, effects={"stones": 15, "mood": 8, "align": 2},
        fail_result="{name}被打飛到池塘裡，魚都看傻了。", fail_effects={"rest": 6, "mood_all": -3}),
    opt("掌門親自出手", "掌門一出手，對方就跪了。原來他只是來問路的。", effects={"mood_all": 4, "loyalty_all": 2}),
    opt("關門裝沒人", "他在門口喊了一下午，最後跟護衛借了水才走。", effects={"mood_all": -2}),
], target={"job": "guard"})

ev("beggar_master", "山門口的老乞丐", "一個髒兮兮的老乞丐倒在山門口，有氣無力地說：「給碗飯吧……」", [
    opt("給他飯吃", "老乞丐吃完，在{name}額頭點了一下就走了。{name}當晚修為暴漲。", cost=3, chance=0.3,
        effects={"cult": 40, "align_all": 2, "technique": "random:2", "fortune": 5},
        fail_result="老乞丐吃了三碗飯就走了，還順走一雙筷子。", fail_effects={"align_all": 2}),
    opt("趕走", "老乞丐慢慢走下山，背影莫名讓人心虛。", effects={"align_all": -2}),
])

ev("debt_collector", "討酒錢", "山下酒樓的掌櫃找上門，說{name}已經賒了八個月的酒錢。", [
    opt("宗門先幫他還", "{name}感激涕零，發誓再也不賒帳了，改成記在宗門帳上。", cost=20, effects={"loyalty": 6, "mood": 5}),
    opt("讓他自己還", "{name}要做白工還債，臉比苦瓜還苦。", effects={"mood": -6, "loyalty": -4, "deter": 5}),
    opt("否認有這個人", "掌櫃看著{name}，{name}看著天空。", effects={"align_all": -2, "mood": 2}),
])

# ───────────── 上級宗門 ─────────────
ev("overlord_birthday", "上級宗主大壽", "{overlord}派人來說：宗主大壽，各附屬宗門要另外送 20 靈石壽禮。", [
    opt("乖乖送", "使者很滿意，說會在宗主面前美言幾句。", cost=20, effects={}),
    opt("送一盒「親手煉製」的丹藥", "使者聞了聞，勉強收下了。", need_stock={"pill": 3}, effects={}),
    opt("哭窮", "使者看到漏雨的議事大廳，默默把壽禮減半。", chance=0.5, effects={"stones": -10},
        fail_result="使者冷笑：「哭窮的加倍。」", fail_effects={"stones": -30, "mood_all": -3}),
], need={"min_day": 45, "vassal": True}, cooldown=360)

ev("overlord_inspection", "上級來巡查", "{overlord}的長老突然來巡查，說要看看弟子們的修行成果。", [
    opt("叫大家趕快裝認真", "長老很滿意地走了。他一走，全宗同時倒在地上。", effects={"mood_all": -4}),
    opt("如實呈現", "長老看了看池塘邊的弟子，說：「真性情。」然後自己也去摸了一下魚。", chance=0.5, effects={"mood_all": 3},
        fail_result="長老看到三個人在池塘摸魚，當場罰款 10 靈石。", fail_effects={"stones": -10}),
    opt("請他吃飯", "長老吃得很開心，走的時候說下次還要來。大家的臉都綠了。", cost=12, effects={"loyalty_all": 1}),
], need={"min_day": 30, "vassal": True})

ev("overlord_poach", "上級要人", "{overlord}看上了{name}，想把人調去上級宗門。", [
    opt("不放人", "使者臉色很難看，下個月的「關係費」看來要多付了。{name}很感動。", effects={"stones": -15, "loyalty": 8}),
    opt("讓{name}自己決定", "{name}想了一晚，說：「我是這裡的人。」", chance_stat="loyalty",
        effects={"loyalty": 10, "mood": 5},
        fail_result="{name}說想去見見世面，下山去上級宗門見習半個月。", fail_effects={"away": 15, "mood": 5}),
], need={"min_day": 120, "vassal": True}, cooldown=360, weight=6)

ev("overlord_raise", "上級加價", "{overlord}來函：「近來開銷大，各附屬宗門每月貢金一律加 10 靈石。」", [
    opt("認了", "回信寫得很恭敬，{overlord}很滿意。", effects={"tribute": 10, "displeasure": -5}),
    opt("派人去討價還價", "使者說得口沫橫飛，對方最後只加 5 靈石。", chance=0.5, bonus="envoy", effects={"tribute": 5},
        fail_result="對方嫌你們不識相，照加 10 靈石，還記了一筆。", fail_effects={"tribute": 10, "displeasure": 10}),
    opt("一口回絕", "回信只有兩個字：「不給。」{overlord}氣得摔了茶杯。", effects={"displeasure": 25}),
], need={"vassal": True, "min_day": 60}, cooldown=240, weight=8)

ev("overlord_pills", "上級要丹藥", "{overlord}的使者遞來一張單子：宗主要閉關，限你們交出 6 顆丹藥。", [
    opt("交出 6 顆丹藥", "使者點了點數量，滿意地走了。", need_stock={"pill": 6}, effects={"displeasure": -10}),
    opt("用 40 靈石抵", "使者收了靈石，說下不為例。", cost=40, effects={"displeasure": -5}),
    opt("推說煉丹爐炸了", "使者看了一眼好端端的煉丹房，冷笑一聲。", effects={"displeasure": 15}),
], need={"vassal": True, "min_day": 45}, cooldown=200, weight=8)

ev("overlord_levy", "徵調苦力", "{overlord}要修山門，點名要{name}去當一個月苦力。", [
    opt("讓{name}去", "{name}扛著扁擔下山，臨走前回頭看了掌門一眼。", effects={"away": 30, "mood": -10, "displeasure": -10}),
    opt("塞紅包給使者，換個說法", "使者收了紅包，說{name}「腰不好」，換別家去了。", cost=25, effects={"displeasure": -2}),
    opt("不放人", "使者冷笑：「好，我會如實稟報。」{name}很感動。", effects={"displeasure": 15, "loyalty": 5}),
], need={"vassal": True, "min_day": 30}, cooldown=180, weight=8)

ev("overlord_draft", "上級徵兵", "{overlord}跟鄰近的宗門起了衝突，要各附屬宗門派人助陣。使者點名要{name}。", [
    opt("派{name}去", "{name}隨軍出征，半個月後灰頭土臉地回來，還帶回一點戰利品。", chance=0.75,
        effects={"away": 15, "stones": 20, "displeasure": -15, "mood": 5},
        fail_result="{name}在戰場上被流矢射中，被抬了回來。", fail_effects={"rest": 20, "displeasure": -10, "mood": -10}),
    opt("說{name}正在閉關", "使者盯著正在池塘邊摸魚的{name}看了很久。", effects={"displeasure": 20}),
], need={"vassal": True, "min_day": 90}, cooldown=240, weight=6)

ev("overlord_collector", "討債使者", "{overlord}派了兩個凶神惡煞的使者來，說是來「關心」你們的欠款。", [
    opt("把欠款補上（有多少繳多少）", "使者數完靈石，臉色緩和了一點。", effects={"pay_debt": True}),
    opt("塞紅包給使者", "使者把紅包揣進懷裡：「我就說你們最近手頭緊。」", cost=30, effects={"displeasure": -10}),
    opt("把使者轟出去", "使者被{name}用掃帚掃出山門，邊跑邊喊：「你們等著！」", effects={"displeasure": 30, "mood_all": 3}),
], need={"vassal": True, "displeasure_min": 60, "debt_min": 1}, cooldown=60, weight=14)

ev("master_captured", "贖回掌門", "掌門被{overlord}押走了。使者說：拿東西來換人。", [
    opt("付贖金", "靈石送過去，掌門一瘸一拐地回到山門。", cost_var="ransom_due", effects={}),
    opt("交出一本功法", "一本功法換回了掌門。藏經閣空了一格，弟子們嘆了口氣。", need_tech=2, effects={"lose_technique": True}),
    opt("讓{name}去當人質", "{name}含著淚下山，換回了掌門。", effects={"hand_over": True, "mood_all": -5}),
    opt("付不出來……", "掌門在臣服書上按了手印才被放回來，往後貢金加五成。", effects={"subjugate": True}),
], need={"trigger_only": True})

# ───── 宗門升星（StarRules 觸發）─────
ev("star_ceremony", "升星大典", "宗門升上 {star} 星！山門外鞭炮響了一整天，弟子們眼巴巴望著掌門：今晚要不要加菜？", [
    opt("大宴賓客", "流水席從山門排到後山，{name}吃到被抬回弟子房。全宗上下與有榮焉。", cost=80,
        effects={"mood_all": 12, "loyalty_all": 3, "fortune": 5}),
    opt("低調辦完", "掌門上了三炷香，發了一人一顆糖。弟子們嘴上說好，心裡有點委屈。", effects={"mood_all": 3}),
], need={"trigger_only": True})

ev("star_visitors", "鄰宗道賀", "聽說宗門升了星，隔壁山頭的宗門派人來「道賀」。帶隊的師兄提著禮盒，眼睛卻一直瞄著演武場。", [
    opt("收下賀禮，留他們吃飯", "賓主盡歡，對方臨走還偷偷把食譜抄走了。", effects={"stones": 60, "mood_all": 2}),
    opt("派{name}跟他們切磋", "{name}三招就把對方師兄打得心服口服，名聲傳遍附近山頭。", chance_stat="loyalty",
        effects={"fortune": 8, "mood_all": 6, "loyalty": 5},
        fail_result="{name}被打得滿頭包，對方笑著說：「升星了也不過如此嘛。」", fail_effects={"mood_all": -5, "rest": 5}),
    opt("閉門謝客", "對方在山門外站了一下午，回去到處說我們小氣。", effects={"fortune": -3}),
], need={"trigger_only": True})

ev("star_applicants", "慕名而來", "宗門升星的消息傳到山下，一大早就有個年輕人{cand}跪在山門外，說非這裡不拜。", [
    opt("收下", "{cand}磕了三個響頭，順便問伙房幾點開飯。", effects={"recruit": True, "recruit_loyalty": 8}),
    opt("讓他回去", "{cand}一步三回頭地走了，看起來有點可惜。", effects={}),
], candidate="walkin", need={"star_min": 2, "room": True}, cooldown=120, weight=8)

# ───── 長老們 ─────
ev("works_elder_budget", "工務長老追加預算", "工務長老{name}拿著一卷圖紙來找掌門：「{loc}的木料漲價了，得追加 30 靈石。」", [
    opt("照給", "{name}拍胸脯保證：這次一定如期完工。", cost=30, effects={"build": 20}),
    opt("不給，自己想辦法", "{name}嘆了口氣，帶雜役上山砍樹去了。", effects={"mood": -5}),
    opt("先查帳", "一查之下，木料根本沒漲，{name}多報了一筆。追回 20 靈石。", chance=0.5,
        effects={"stones": 20, "loyalty": -4, "deter": 15},
        fail_result="帳目清清楚楚，木料真的漲了。{name}被懷疑，委屈得一整天沒說話。", fail_effects={"loyalty": -8, "mood": -8}),
], target={"elder_post": "works"}, need={"construction": True}, cooldown=200)

ev("teaching_elder_drill", "半夜練功", "傳功長老{name}說「修行要趁夜深人靜」，半夜敲鑼把全宗叫起來打坐。", [
    opt("支持長老", "大家頂著黑眼圈打坐到天亮，修為確實漲了一點，脾氣也漲了一點。", effects={"cult_all": 12, "mood_all": -6}),
    opt("叫他讓大家睡覺", "{name}悻悻然收起銅鑼，全宗睡了個好覺。", effects={"mood_all": 3, "loyalty": -2}),
], target={"elder_post": "teaching"}, cooldown=180)

ev("teaching_elder_favorite", "長老偏心", "大家都在傳，傳功長老{name}私下開小灶，只教{other}一個人。", [
    opt("由他去", "{other}突飛猛進，其他人看在眼裡，酸在心裡。", effects={"cult_other": 30, "mood_all": -3}),
    opt("要他一視同仁", "{name}只好把小灶改成大鍋飯，每個人都多學了一點。", effects={"cult_all": 8, "loyalty": -3}),
], target={"elder_post": "teaching"}, needs_other=True, cooldown=200)

ev("envoy_elder_drunk", "外務長老喝醉了", "外務長老{name}去{overlord}送公文，在酒席上喝多了，當眾說對方宗主的鬍子像掃把。", [
    opt("備禮賠罪", "禮送到了，對方宗主摸著鬍子，臉色才好看一點。", cost=40, effects={"displeasure": -4}),
    opt("罰他閉門思過", "{name}在房裡寫了三天悔過書，字比鬍子還亂。", effects={"displeasure": 6, "mood": -6, "deter": 10}),
    opt("笑笑帶過", "{overlord}那邊記住了這筆帳。", effects={"displeasure": 10}),
], target={"elder_post": "envoy"}, need={"vassal": True}, cooldown=240)

ev("envoy_elder_deal", "大單上門", "外務長老{name}談到一筆大生意：山下藥行想一口氣收 5 顆丹藥，價錢比收貨商人好得多。", [
    opt("賣", "藥行老闆笑得合不攏嘴，靈石一箱一箱抬上山。", need_stock={"pill": 5}, effects={"stock": {"pill": -5}, "stones": 90}),
    opt("留著自己用", "{name}嘴上說好，心裡在算佣金飛了多少。", effects={"mood": -3}),
], target={"elder_post": "envoy"}, need={"stock_min": {"pill": 5}}, cooldown=150)

ev("elder_catches_elder", "長老抓長老", "執法長老{elder}巡邏到工地，發現工務長老{name}躺在木料堆上睡得正香。", [
    opt("照門規處罰", "{name}被罰掃茅廁，雜役們偷笑了一整天，工地反而更勤快了。", effects={"mood": -8, "deter": 15, "deter_all": 5}),
    opt("網開一面", "{elder}搖搖頭走了。{name}從此對{elder}特別客氣。", effects={"loyalty": 3, "mood": 3}),
], target={"elder_post": "works"}, need={"enforcer": True}, cooldown=200)

# ───── 臥底疑雲（真假各一張，玩家分不出來）─────
for _spy, _sid in ((True, "spy_hint_footprints"), (False, "spy_hint_footprints_false")):
    ev(_sid, "可疑的腳印", "伙房外的泥地上有一串陌生腳印，一路通到後山。{name}說那是自己半夜去偷吃留下的。", [
        opt("相信他", "{name}拍拍胸口：「掌門英明！」" if _spy else "{name}拍拍胸口：「掌門英明！」", effects={}),
        opt("暗中派人盯著", "{name}好像察覺到什麼，最近特別安分。" if _spy else "盯了半個月，{name}每天都準時去伙房偷吃，真的只是偷吃。",
            effects={"suspicion": 3} if _spy else {"mood": -2}),
        opt("全宗大搜查", "搜出一包來路不明的密信，但字被水泡糊了。大家人心惶惶。" if _spy else "翻遍弟子房只搜出一堆零嘴，大家人心惶惶，{name}的零嘴也被沒收了。",
            effects={"suspicion": 5, "mood_all": -4} if _spy else {"mood_all": -4, "loyalty": -4}),
    ], target={"spy_hidden": _spy}, need={"min_day": 120}, cooldown=240, weight=6 if _spy else 4)

for _spy, _sid in ((True, "spy_hint_letter"), (False, "spy_hint_letter_false")):
    ev(_sid, "深夜寫信", "有弟子說，看見{name}三更半夜躲在柴房裡寫信，寫完還塞進牆縫。", [
        opt("拆開那封信", "信上寫滿宗門的帳目與弟子名冊。{name}當場臉色發白。" if _spy else "原來是寫給娘的家書，寫到「掌門對我很好」。{name}紅著眼眶把信搶了回去。",
            effects={"expose": True} if _spy else {"loyalty": -8, "mood": -8}),
        opt("裝作不知道", "牆縫裡的信第二天就不見了。" if _spy else "牆縫裡的信第二天就不見了，大概寄出去了。", effects={"suspicion": 1} if _spy else {}),
    ], target={"spy_hidden": _spy}, need={"min_day": 150}, cooldown=300, weight=5 if _spy else 4)

# ───── 比武恩怨 ─────
ev("duel_challenge_note", "挑戰書", "{name}在演武場貼了一張挑戰書，指名要跟{other}比劃比劃。圍觀的人已經開始押注了。", [
    opt("准他們上台", "兩人摩拳擦掌走上擂台。", effects={"duel": "spar"}),
    opt("撕掉挑戰書", "兩人互瞪了一整天，晚飯坐在桌子兩頭。", effects={"mood": -3, "mood_other": -3}),
], target={"trait": "brawler"}, needs_other=True, need={"level_min": {"training": 1}}, cooldown=150)

ev("duel_betting", "比武賭盤", "弟子們私下開了賭盤，拿月俸押下一場比武誰贏。賭盤莊家是{name}。", [
    opt("宗門抽成", "{name}乖乖交出一成，大家玩得更起勁了。", effects={"stones": 15, "align_all": -2}),
    opt("一律禁賭", "賭盤散了，大家悶悶不樂，練功倒是專心了一點。", effects={"mood_all": -3, "deter_all": 5}),
    opt("掌門也押一注", "掌門押中冷門，贏了一大筆，弟子們佩服得五體投地。", cost=20, chance=0.5,
        effects={"stones": 50, "mood_all": 4},
        fail_result="掌門押錯邊，二十靈石打了水漂，弟子們憋笑憋得很辛苦。", fail_effects={"mood_all": 3}),
], need={"level_min": {"training": 1}}, cooldown=200)

ev("duel_idol", "小師弟的偶像", "上次比武後，{name}多了一群崇拜者，走到哪都有人喊「師兄好帥」。", [
    opt("讓他帶大家練功", "{name}帶著一群小師弟扎馬步，大家練得特別起勁。", effects={"cult_all": 6, "mood": 5}),
    opt("提醒他別驕傲", "{name}收斂了一點，但走路還是有點飄。", effects={"loyalty": -2, "deter": 5}),
], target={"min_realm": 4}, need={"level_min": {"training": 1}}, cooldown=200)

# ───── 上級宗門的花招 ─────
ev("ex_overlord_rumor", "前上級的謠言", "擺脫附庸之後，{overlord}在外面到處說我們「忘恩負義、早晚完蛋」。", [
    opt("花錢澄清", "請說書先生在山下講了三天我們的好話，聽眾反應熱烈。", cost=30, effects={"fortune": 3}),
    opt("不理他", "謠言傳了一陣，弟子們出門買菜都被指指點點。", effects={"fortune": -4, "mood_all": -2}),
], need={"vassal": False, "min_day": 60}, cooldown=300)

# ───── 日常 ─────
ev("cook_strike", "伙房罷工", "伙房的{name}罷工了，說每天煮五十人份的飯只領一份月俸，太不公平。", [
    opt("加菜錢", "{name}心滿意足地回到灶前，當晚多了一道紅燒肉。", cost=20, effects={"mood_all": 6, "loyalty": 4}),
    opt("掌門親自下廚", "掌門煮的粥一半焦一半生，弟子們邊吃邊哭，但心意到了。", effects={"mood_all": -2, "loyalty_all": 2}),
], cooldown=200)

ev("dorm_ghost", "弟子房鬧鬼", "這幾天半夜弟子房都傳來嗚嗚的怪聲，好幾個弟子嚇得不敢睡。", [
    opt("請道士來作法", "道士揮了半天桃木劍，收了錢走了。怪聲倒是真的沒了。", cost=15, effects={"mood_all": 3}),
    opt("掌門親自守夜", "守到三更，發現是{name}在夢遊練功，邊走邊唸口訣。", effects={"mood_all": 4, "cult": 10}),
    opt("不予理會", "大家頂著黑眼圈上工，效率差了一截。", effects={"mood_all": -4}),
], need={"level_min": {"dorm": 1}}, cooldown=240)

ev("library_cat", "藏經閣的貓", "一隻野貓住進了藏經閣，每天睡在功法秘笈上，誰來借書就哈氣。", [
    opt("收養牠", "貓成了藏經閣的鎮閣之寶，弟子們借書前都會先摸摸牠。", effects={"mood_all": 4, "fortune": 2}),
    opt("趕走", "貓走了，秘笈上留下一撮貓毛，和一點點寂寞。", effects={"mood_all": -1}),
], need={"level_min": {"library": 1}}, cooldown=400, once=True)

ev("slack_contest", "摸魚大賽", "弟子們私下辦了一場「摸魚大賽」，比誰能在長老眼皮底下睡最久。{name}已經連贏三屆。", [
    opt("沒收獎品", "獎品是一顆滷蛋，被掌門沒收後當場吃掉了。", effects={"mood_all": -3, "deter_all": 5}),
    opt("掌門當評審", "掌門看得津津有味，還頒了一個「最佳睡姿獎」。全宗笑翻了。", effects={"mood_all": 8, "cult_all": -5}),
], cooldown=300)

ev("master_hat", "掌門的帽子", "一陣怪風把掌門的帽子吹到了大殿前的老松樹頂上。{name}自告奮勇要爬上去拿。", [
    opt("讓{name}去", "{name}三兩下就爬上去，把帽子恭恭敬敬地遞回來。", chance=0.6, effects={"loyalty": 5, "mood": 4},
        fail_result="{name}爬到一半摔下來，帽子還在樹上。", fail_effects={"rest": 3}),
    opt("算了，換一頂", "掌門戴著新帽子走了。那頂舊帽子後來成了鳥窩。", effects={"stones": -5}),
], cooldown=300)

ev("hall_leak", "大殿漏水", "下了一夜的雨，議事大廳的屋頂漏得像篩子，掌門的座位泡在水裡。", [
    opt("找人修", "雜役爬上屋頂補了一整天，總算不漏了。", cost=20, effects={}),
    opt("拿盆接著", "大殿裡擺滿了盆子，開會時叮叮咚咚像在演奏。", effects={"mood_all": -3}),
], need={"level_max": {"hall": 2}}, cooldown=200)

ev("fake_pill_seller", "賣仙丹的", "山門口來了個賣藥郎中，說他有「祖傳築基丹」，一顆只要 60 靈石。{name}眼睛都直了。", [
    opt("買一顆給{name}", "{name}吃下去之後，渾身發熱，修為真的漲了！", cost=60, chance=0.25, effects={"cult": 60},
        fail_result="{name}吃下去之後拉了三天肚子。郎中早就跑了。", fail_effects={"rest": 3, "mood": -6}),
    opt("把他趕走", "郎中邊跑邊喊：「你們會後悔的！」", effects={}),
], cooldown=300)

ev("spy_caught", "抓到臥底", "{name}半夜在後山跟陌生人碰頭，懷裡還揣著宗門的帳本。是別人派來的臥底。", [
    opt("逐出山門", "{name}被押到山門外，回頭看了一眼，頭也不回地走了。", effects={"spy": "expel"}),
    opt("將計就計，策反他", "{name}沉默了很久，最後跪下來說：「以後我只聽掌門的。」", chance_stat="loyalty", bonus="envoy",
        effects={"spy": "turn"},
        fail_result="{name}嘴上答應，當天夜裡就捲了一包靈石翻牆跑了。", fail_effects={"spy": "flee"}),
    opt("廢去修為，殺雞儆猴", "全宗弟子都看見了。之後好一陣子，沒人敢在大白天摸魚。", effects={"spy": "harsh"}),
], target={"spy": True}, need={"trigger_only": True})

ev("overlord_exchange", "交流弟子", "{overlord}派人送來一位年輕弟子{cand}，說是「兩宗交流，互通有無」。", [
    opt("收下", "{cand}恭恭敬敬地行了禮，住進了弟子房。看起來很老實。", effects={"recruit": True}),
    opt("婉拒", "使者臉色一沉，帶著人走了。", effects={"displeasure": 6}),
], candidate="envoy", need={"vassal": True, "room": True, "min_day": 90}, cooldown=300, weight=6)

ev("elder_red_envelopes", "長老的紅包", "有弟子偷偷告狀：執法長老{elder}收紅包收到袖子都塞不下了。", [
    opt("搜他的袖子", "搜出一大把靈石，全部充公。{elder}說那是他的私房錢。", effects={"stones": 12, "mood": -10}),
    opt("睜一隻眼閉一隻眼", "弟子們發現紅包有用，摸魚摸得更理直氣壯了。", effects={"mood_all": 2}),
    opt("撤掉他的職位", "{elder}交出令牌，順便把袖子裡的東西也交了出來。", effects={"dismiss_enforcer": True, "stones": 5}),
], target={"enforcer_style": "greedy"}, weight=12)


# ───────────── 招收弟子 ─────────────
ev("walk_in", "上門拜師", "一個叫{cand}的年輕人在山門口跪了一整夜，說非本宗不拜。", [
    opt("收下", "{cand}磕了三個響頭，額頭都紅了。從今天起就是本宗弟子。", effects={"recruit": True}),
    opt("讓他再跪三天，看看誠意", "{cand}跪滿三天，站起來時腳麻到跌倒，但眼神很堅定。", chance=0.6,
        effects={"recruit": True, "recruit_loyalty": 15},
        fail_result="{cand}跪到第二天，被隔壁宗門路過的人撿走了。", fail_effects={}),
    opt("婉拒", "{cand}嘆了口氣下山去了，臨走前還把山門口的雜草拔乾淨。", effects={}),
], candidate="walkin", need={"room": True, "min_day": 10}, weight=12, cooldown=60)

ev("orphan", "撿到孤兒", "{name}下山回來，身後跟著一個髒兮兮的小孩。小孩說他叫{cand}，已經沒有家了。", [
    opt("收養，當本宗弟子", "{cand}洗乾淨之後，眼睛亮晶晶的。整個宗門好像都變溫柔了一點。", effects={"recruit": True, "mood_all": 3}),
    opt("送去山下的善堂", "{name}送{cand}下山，回來的路上一句話也沒說。", effects={"mood": -3, "align_all": 1}),
], candidate="orphan", need={"room": True, "min_day": 20}, weight=8, cooldown=90)

ev("slave_trader", "人牙子上門", "一個人牙子帶著{cand}上山，開價 40 靈石：「資質包您滿意，不滿意……也不退。」", [
    opt("買下", "人牙子收了錢就跑。{cand}站在原地，不太確定自己是不是該高興。", cost=40, effects={"recruit": True, "align_all": -2}),
    opt("殺價到 20 靈石", "人牙子嘟囔了半天，還是收了錢。", chance=0.4, effects={"recruit": True, "stones": -20, "align_all": -2},
        fail_result="人牙子翻了個白眼，帶著{cand}走了。", fail_effects={}),
    opt("把人牙子趕走", "人牙子罵罵咧咧地下山了，{cand}回頭看了宗門好幾眼。", effects={"align_all": 2}),
], candidate="bought", need={"room": True, "min_day": 30}, weight=7, cooldown=90)


# ───────────── 黑道的代價 ─────────────
ev("revenge_thugs", "苦主找上門", "之前被劫的商隊請了一群打手，堵在山門口要討個說法。", [
    opt("賠錢了事", "打手們數完錢，心滿意足地下山了。帶頭的還說下次有生意可以找他。", cost=30, effects={"grudge": -1}),
    opt("派{name}把他們打出去", "{name}一個人把打手全打跑了。這下仇算是了結……或是更深了。", chance=0.5,
        effects={"grudge": -1, "mood_all": 3, "align_all": -1},
        fail_result="{name}寡不敵眾，被抬回來的。打手們砸了山門才走。", fail_effects={"rest": 6, "mood_all": -4}),
    opt("說是隔壁宗門幹的", "打手們半信半疑地去了隔壁宗門。那邊傳來好大的打鬥聲。", chance=0.5,
        effects={"grudge": -1, "align_all": -3},
        fail_result="打手們不信，在山門口罵了三天三夜，全宗都沒睡好。", fail_effects={"mood_all": -5}),
], target={"job": "guard"}, need={"grudge_min": 1}, weight=14, cooldown=45)

ev("constable", "捕快查案", "山下官府派了個捕快上山，說最近的劫案「線索都指向貴宗」。", [
    opt("塞點茶水錢", "捕快收下茶水錢，在冊子上寫：「查無實據」。", cost=20, effects={"grudge": -1}),
    opt("請他喝酒，順便套話", "捕快喝醉了，說出苦主是誰，還說他其實也看那商隊不順眼。", chance=0.6,
        effects={"grudge": -1, "mood_all": 2},
        fail_result="捕快酒量太好，反而把{name}灌醉，問出了一堆不該說的。", fail_effects={"align_all": -2, "stones": -15}),
    opt("全宗裝傻", "大家異口同聲：「什麼劫案？我們在修仙。」捕快臉都綠了。", effects={"align_all": -1}),
], need={"grudge_min": 1}, weight=10, cooldown=60)


# ───────────── 功法與氣運 ─────────────
ev("cave_discovery", "洞府奇遇", "{name}採藥時掉進一個山洞，洞裡有一具坐化的前輩遺骸，旁邊放著一個玉匣。", [
    opt("恭恭敬敬拜三拜，帶回玉匣", "玉匣裡是一本功法秘笈！{name}回來的路上一直傻笑。", effects={"technique": "random:3", "fortune": 3, "mood": 6}),
    opt("就地打坐，感悟前輩遺留的道韻", "{name}坐了三天三夜，出來時整個人都不一樣了。", effects={"cult": 35, "rest": 3}),
    opt("連遺骸一起搬回來供奉", "祖師堂多了一位不知名的前輩。弟子們上香時都多拜一下，據說很靈。", effects={"faith": 25, "align_all": 1}),
], weight=5, cooldown=240, need={"min_day": 40})

ev("scholar_trade", "落魄書生換書", "一個落魄書生背著一箱舊書上山，想用一本祖傳的功法換一頓飽飯和一間客房。", [
    opt("請他住下，換書", "書生吃飽睡好，留下書就走了。書上還夾著一張寫了一半的情書。", cost=10, effects={"technique": "random:2"}),
    opt("請他吃飯就好，書不用了", "書生感動得說要替宗門寫一篇傳記。三天後他就把宗門寫成了話本，在山下大賣。", cost=5, effects={"fortune": 4, "align_all": 1}),
], weight=6, cooldown=180, need={"min_day": 25})

ev("koi_omen", "錦鯉躍龍門", "池塘裡的錦鯉一條接一條跳出水面，在空中劃出一道彩虹。山下的人都說這是吉兆。", [
    opt("舉宗慶祝", "大家在池塘邊開了個小宴會，魚也分到了麵包屑。", cost=8, effects={"fortune": 12, "mood_all": 4}),
    opt("趁機宣傳收徒", "山下傳開了「仙門出祥瑞」，最近上門拜師的人變多了。", effects={"fortune": 8}),
], weight=5, cooldown=200)

ev("heavenly_dog", "天狗食日", "大白天突然一片漆黑，山下的人敲鑼打鼓，弟子們躲在議事大廳不敢出來。", [
    opt("掌門登高作法", "掌門站在屋頂上比了幾個手勢，太陽就回來了。弟子們看掌門的眼神都變了。", effects={"loyalty_all": 4, "fortune": -2}),
    opt("帶大家一起躲著", "天亮之後，大家都有點不好意思。氣運好像也被吃掉了一點。", effects={"fortune": -8, "mood_all": -2}),
], weight=4, cooldown=300, need={"min_day": 60})


# ───────────────────────── 產生檔案 ─────────────────────────


def merge_csv_rows(csv_path, prefixes, rows, to_cn):
    """就地更新翻譯表：已有的 key 留在原位置改內容（保留英文欄），原稿裡刪掉的 key 移除，新 key 加在最後。
    其他 key 的行一個字都不動，減少多人同時改翻譯表時的衝突。"""
    import csv as _csv
    import io as _io
    new = {k: tw for k, tw in rows}
    order = [k for k, _ in rows]
    out, seen = [], set()
    for line in csv_path.read_text(encoding="utf-8").splitlines():
        key = line.split(",", 1)[0]
        if not key.startswith(prefixes):
            out.append(line)
            continue
        if key not in new or key in seen:
            continue
        old = next(_csv.reader(_io.StringIO(line)))
        en = old[3] if len(old) > 3 else ""
        buf = _io.StringIO()
        _csv.writer(buf, lineterminator="").writerow([key, new[key], to_cn(new[key]), en])
        out.append(buf.getvalue())
        seen.add(key)
    for key in order:
        if key not in seen:
            buf = _io.StringIO()
            _csv.writer(buf, lineterminator="").writerow([key, new[key], to_cn(new[key]), ""])
            out.append(buf.getvalue())
    csv_path.write_text("\n".join(out) + "\n", encoding="utf-8")


def main():
    try:
        import opencc
        cc = opencc.OpenCC("t2s")
        to_cn = cc.convert
    except Exception:
        to_cn = lambda s: s  # noqa: E731
    stories = {
        "_說明": "事件卡（由 tools/stories_src.py 產生，請改原稿再重新產生，不要直接改這個檔）。",
        "settings": SETTINGS,
        "events": {},
    }
    strings = []
    for e in E:
        k = "EV_" + e["id"].upper()
        out = {"weight": e["weight"], "title": k + "_T", "body": k + "_B", "options": []}
        strings += [(k + "_T", e["title"]), (k + "_B", e["body"])]
        for key in ("cooldown", "once", "need", "target", "needs_other", "candidate"):
            if key in e:
                out[key] = e[key]
        for i, o in enumerate(e["options"], start=1):
            oo = {"text": f"{k}_O{i}", "result": f"{k}_R{i}", "effects": o.get("effects", {})}
            strings += [(f"{k}_O{i}", o["text"]), (f"{k}_R{i}", o["result"])]
            for key in ("cost", "cost_var", "need_tech", "chance", "chance_stat", "bonus", "need_stock", "fail_effects"):
                if key in o:
                    oo[key] = o[key]
            if "fail_result" in o:
                oo["fail_result"] = f"{k}_F{i}"
                strings.append((f"{k}_F{i}", o["fail_result"]))
            out["options"].append(oo)
        stories["events"][e["id"]] = out
    (ROOT / "game/data/stories.json").write_text(json.dumps(stories, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    # 翻譯表：EV_ 開頭的行就地更新（位置不變），新事件加在最後
    merge_csv_rows(ROOT / "game/i18n/strings.csv", ("EV_",), strings, to_cn)
    print(f"{len(E)} 個事件、{len(strings)} 行文字")


if __name__ == "__main__":
    main()

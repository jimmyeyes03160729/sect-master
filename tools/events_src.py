# 事件卡原稿：產生 village.json 的 events 與翻譯 V_EV_*
import json, csv, opencc
cc = opencc.OpenCC('t2s')
E = [
 ("old_master", {}, "隱世高人", "一位白鬍子老頭在山門口打瞌睡，醒來說他三百年前是某大宗門的長老，願意指點一二。",
  [("奉茶請教（100 靈石）", {"stones": -100, "lv_all": 1}, "老頭喝完茶，隨手點了幾下，全宗弟子茅塞頓開，全體等級 +1！"),
   ("請他留下開壇講道", {"insight": 40, "buff": {"visitors": 0.5, "days": 30}}, "講道整整一個月，參悟 +40；可惜散修嫌太吵，這 30 天上山的人少了一半。")]),
 ("caravan", {}, "大商隊路過", "一支浩浩蕩蕩的商隊在山腳紮營，領頭的胖商人搓著手看向宗門。",
  [("包下整批貨（150 靈石）", {"stones": -150, "stock": {"pill": 15, "weapon": 8}}, "倉庫塞滿了：丹藥 +15、法器 +8。"),
   ("請他們上山擺攤", {"buff": {"visitors": 2.0, "days": 30}}, "市集一開，這 30 天上山的散修變成兩倍！")]),
 ("spirit_spring", {"min_day": 60}, "後山湧出靈泉", "後山一聲巨響，一道冒著白煙的靈泉湧了出來，泡一下渾身舒暢。",
  [("圍起來給弟子修煉", {"heal_all": True, "insight": 30}, "弟子們泡得通體舒暢：全員血量回滿，參悟 +30。"),
   ("開放給散修泡湯", {"pop": 150}, "「仙泉湯屋」一開張，消息傳遍山下，人氣 +150！")]),
 ("kitchen_fire", {"building": "restaurant"}, "伙房失火", "飯館的大廚又在偷睡，鍋子燒乾了，火舌竄上屋頂！",
  [("全宗弟子去救火", {"hurt_all": 0.3}, "火是滅了，但弟子們全都灰頭土臉、燒傷累累，血量只剩三成。"),
   ("讓它燒，先保住庫房", {"stones_pct": -0.35}, "飯館燒成焦炭，重蓋又買材料，靈石少了三成五。")]),
 ("famous_guest", {}, "名人散修來訪", "修仙界小有名氣的「逍遙劍仙」上山遊玩，身後跟了一群仰慕者。",
  [("好好款待（120 靈石）", {"stones": -120, "pop": 200}, "劍仙玩得很開心，到處幫宗門說好話，人氣 +200！"),
   ("請他收一名弟子為徒", {"lv_one": 3, "stones_pct": -0.2}, "劍仙勉強答應，親傳了三天三夜，{name} 連升 3 級；學費收走了兩成靈石。")]),
 ("orphan_twins", {}, "山門口的雙胞胎", "清晨，山門口坐著一對雙胞胎，說爹娘被妖獸吃了，想拜入宗門。",
  [("收留他們", {"recruit": 2}, "兩個小傢伙歡天喜地拜入宗門，弟子 +2！"),
   ("給盤纏送下山（50 靈石）", {"stones": -50, "pop": 80}, "山下的人都說宗門心腸好，人氣 +80。")]),
 ("treasure_map", {"min_day": 30}, "藏寶圖", "一位散修付不出房錢，拿了一張皺巴巴的藏寶圖抵帳。",
  [("派人去挖", {"chance": 0.5, "stones": 600}, "挖到一箱上古靈石，靈石 +600！", {"hurt_all": 0.3}, "挖到的是蛇窩，全員被咬得血量只剩三成。"),
   ("轉賣給商人", {"stones": 200}, "商人眼睛一亮，出價 200 靈石。")]),
 ("night_thief", {"min_day": 30}, "夜裡遭小偷", "半夜庫房傳來聲響，一個黑影扛著一袋靈石翻牆要跑。",
  [("全宗追上去", {"chance": 0.6, "pop": 100}, "人贓俱獲！賊人被押去山下示眾，大家都說宗門厲害，人氣 +100。", {"stones_pct": -0.25}, "追了一夜還是讓他跑了，靈石少了兩成五。"),
   ("加強門禁（100 靈石）", {"stones": -100, "insight": 20}, "請人重修門禁陣法，弟子們順便研究陣法，參悟 +20。")]),
 ("heaven_thunder", {"min_day": 90}, "天降雷劫", "宗門上空烏雲密布，一道天雷正在醞釀，像是要劈誰。",
  [("讓最強的弟子去引雷修煉", {"lv_top": 4, "hurt_all": 0.4}, "{name} 硬接天雷，連升 4 級！其他人被餘波震傷，血量剩四成。"),
   ("把雷引到煉器坊", {"stock": {"weapon": 15}}, "天雷淬鍊了一爐好鐵，法器 +15。")]),
 ("rival_challenge", {"unlocked": "missions"}, "鄰宗踢館", "隔壁山頭的宗門帶了十幾個弟子上門，指名要挑戰。",
  [("應戰", {"chance": 0.6, "pop": 250}, "宗門弟子大獲全勝，鄰宗灰溜溜下山，人氣 +250！", {"pop": -120}, "被打得落花流水，消息傳遍山下，人氣 -120。"),
   ("閉門不出", {"pop": -80, "insight": 25}, "被嘲笑是縮頭烏龜，人氣 -80；不過大家關起門來苦修，參悟 +25。")]),
 ("ancient_recipe", {"building": "alchemy"}, "丹聖遺方", "整理煉丹房時，從丹爐底下翻出一張泛黃的丹方。",
  [("照方試煉", {"stock": {"pill": 25}}, "一爐出了二十五顆好丹，丹藥 +25！"),
   ("高價賣掉", {"stones": 350}, "丹藥鋪老闆眼紅，出價 350 靈石。")]),
 ("beggar", {}, "乞丐討飯", "一個髒兮兮的老乞丐坐在飯館門口，說三天沒吃飯了。",
  [("請他吃一頓", {"insight": 50}, "老乞丐吃飽打了個嗝，原來是雲遊的丹修，臨走前留下心得，參悟 +50！"),
   ("趕他走", {"buff": {"produce": 0.6, "days": 30}}, "老乞丐冷笑一聲下山去了……這 30 天宗門的產量怎麼都只剩六成。")]),
 ("auspicious_cloud", {"min_day": 45}, "祥雲籠罩", "一朵七彩祥雲停在宗門上空，久久不散。",
  [("設壇祭拜（100 靈石）", {"stones": -100, "upgrade": 2}, "祥雲化作靈氣灑落，兩棟建築各升 1 級！"),
   ("大肆宣傳", {"pop": 150}, "「祥瑞之地」的名號傳開了，人氣 +150。")]),
 ("elopement", {"disciples_min": 4}, "弟子要私奔", "{name} 愛上了山下茶館的姑娘，打包好行李，跪在大殿前。",
  [("成全他們", {"lose_one": True, "pop": 120}, "{name} 下山成家了，山下都在傳宗門有人情味，人氣 +120。"),
   ("棒打鴛鴦", {"lv_one": 2, "buff": {"produce": 0.8, "days": 30}}, "{name} 化悲憤為力量連升 2 級，但宗門氣氛低迷，這 30 天產量只剩八成。")]),
 ("golden_boar", {"min_day": 120}, "金色野豬闖進宗門", "一頭渾身金光的野豬撞翻了花圃，在宗門裡橫衝直撞。",
  [("抓起來賣錢", {"chance": 0.7, "stones": 500}, "金豬賣給了富商，靈石 +500！", {"hurt_all": 0.3}, "金豬太猛，全員被撞得血量只剩三成。"),
   ("養成吉祥物", {"pop": 180}, "「金豬宗門」成了觀光景點，人氣 +180。")]),
 ("meteor", {"min_day": 60}, "隕鐵落在後山", "一顆隕石轟隆落在後山，挖出來是一大塊閃著星光的隕鐵。",
  [("拿來打造法器", {"stock": {"weapon": 20}}, "煉器坊叮叮噹噹打了三天，法器 +20！"),
   ("整塊賣掉", {"stones": 400}, "被一位煉器大師用 400 靈石買走。")]),
 ("overlord_inspection", {"vassal": True}, "上級宗門巡查", "玄天宗的執事帶著兩個跟班上山「巡查」，眼睛一直往庫房瞄。",
  [("好好招待（200 靈石）", {"stones": -200, "displeasure": -40}, "執事吃飽喝足，回去說了好話，上級不滿 -40。"),
   ("敷衍了事", {"displeasure": 40}, "執事臉色鐵青地下山了，上級不滿 +40。")]),
 ("overlord_levy", {"vassal": True, "disciples_min": 3}, "上級徵調弟子", "玄天宗來函：缺人手，限三日內送一名弟子過去「效力」。",
  [("交出一名弟子", {"lose_one": True, "displeasure": -50}, "{name} 被帶走了……上級不滿 -50。"),
   ("拒絕", {"displeasure": 50}, "回信說人手不足，上級不滿 +50。")]),
]
events=[]; strings={}
for eid, need, title, body, opts in E:
    K="V_EV_"+eid.upper()
    strings[K+"_T"]=title; strings[K+"_B"]=body
    oo=[]
    for i,o in enumerate(opts):
        text, eff, res = o[0], dict(o[1]), o[2]
        od={"text":f"{K}_O{i+1}","result":f"{K}_R{i+1}"}
        strings[od["text"]]=text; strings[od["result"]]=res
        if "chance" in eff:
            od["chance"]=eff.pop("chance")
            od["fail"]=o[3]; od["fail_result"]=f"{K}_F{i+1}"; strings[od["fail_result"]]=o[4]
        od["effects"]=eff
        oo.append(od)
    events.append({"id":eid,"title":K+"_T","body":K+"_B","need":need,"options":oo})
import os; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'game')); p='data/village.json'; d=json.load(open(p,encoding='utf-8'))
d['events']={"_說明":"事件卡（GDD「事件卡」）：每天 daily_chance 機率、距離上一張至少 min_gap 天、每張一局只出一次。原稿在 tools/events_src.py，改文案請改原稿再執行。效果：stones／stones_pct／pop／insight／stock／lv_all／lv_one／lv_top／recruit／lose_one／upgrade／hurt_all／heal_all／buff{visitors|produce: 倍率, days}／displeasure。",
 "daily_chance":0.02,"min_gap":40,"start_stage":2,"list":events}
json.dump(d,open(p,'w',encoding='utf-8'),ensure_ascii=False,indent=1); open(p,'a').write('\n')
path='i18n/strings.csv'
rows=list(csv.reader(open(path,encoding='utf-8')))
idx={r[0]:i for i,r in enumerate(rows) if r}
for k,v in strings.items():
    if k in idx: rows[idx[k]][1]=v; rows[idx[k]][2]=cc.convert(v)
    else: rows.append([k,v,cc.convert(v),''])
csv.writer(open(path,'w',newline='',encoding='utf-8'),lineterminator='\n').writerows(rows)
print(len(events),'events',len(strings),'strings')

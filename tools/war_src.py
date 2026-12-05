#!/usr/bin/env python3
"""上級宗門與守山門之戰的文字原稿：產生 game/data/war.json，並更新翻譯表裡 WAR_ 與 OV_ 開頭的行。
改戰報句型、上級宗門介面文字、日誌文字都改這裡，再執行：python3 tools/war_src.py
（需要 opencc 產生簡體欄位：pip install opencc-python-reimplemented 或 opencc）

戰報句型的文字參數：
  {name} 我方弟子、{other} 替人擋刀的弟子、{enemy} 敵人名字、{etitle} 敵人身分（長老／內門弟子／外門弟子）、
  {overlord} 上級宗門、{n} 人數或回合、{s} 靈石。
同一類句型可以寫好幾句，戰報會隨機挑一句。
"""
import csv
import io
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent

# ── 戰報句型（類別 → 句子列表）
LINES = {
    "opening_punish": [
        "{overlord}的 {n} 名弟子殺到山門前，帶頭的長老說：「宗主讓我們來教教你們規矩。」",
        "山下塵土飛揚，{overlord}來了 {n} 個人，說是來「討個說法」。",
    ],
    "opening_independence": [
        "{overlord}傾巢而出，{n} 名弟子在山門外排開陣勢。這一戰，決定本門還是不是別人的附庸。",
    ],
    "gate": [
        "山門擋下了第一波衝鋒，守山弟子士氣大振。",
        "對方撞了半天山門，撞得自己頭昏眼花。",
    ],
    "array": ["聚靈陣靈氣翻湧，守山弟子越打越有精神。"],
    "talisman": ["眾弟子一口氣甩出 {n} 張符籙，炸得對方灰頭土臉。"],
    "master_join": ["掌門站上山門，衣袖一甩：「誰敢上來？」"],
    "flee": [
        "{name}看到對面的陣勢，腿一軟，往後山跑了。",
        "{name}說要回去拿兵器，然後就再也沒回來。",
    ],
    "win": [
        "{name}和{etitle}{enemy}過了十幾招，一掌把對方拍下石階。",
        "{name}趁{etitle}{enemy}罵陣罵到一半，一腳把人踹翻。",
        "{name}跟{etitle}{enemy}纏鬥半天，最後用鍋蓋砸中對方後腦。",
    ],
    "lose": [
        "{name}被{etitle}{enemy}一劍挑飛，滾到台階下爬不起來。",
        "{name}擋不住{etitle}{enemy}的攻勢，被打得眼冒金星。",
        "{name}正想放狠話，就被{etitle}{enemy}一拳打斷。",
    ],
    "upset": ["誰也沒想到，{name}竟然打贏了比自己強得多的{etitle}{enemy}！一戰之後似有所悟，修為大漲。"],
    "master_win": [
        "掌門出手，{etitle}{enemy}連退三步，被一袖子掃下山去。",
        "掌門只用了三成功力，{etitle}{enemy}就跪了。",
    ],
    "master_lose": ["掌門與{etitle}{enemy}硬拚一掌，嘴角溢血，退回陣中。"],
    "death": [
        "{name}倒在山門前，再也沒有起來。",
        "{name}用最後一口氣把敵人推下石階，自己也閉上了眼睛。",
    ],
    "shield": ["{other}撲過去替{name}擋下致命一擊，自己卻沒能站起來。"],
    "timeout": ["三回合打完，雙方都喘得說不出話，只好比比誰站著的人多。"],
    "victory_punish": ["{overlord}的人馬丟下 {n} 個傷號，灰溜溜地撤了。弟子們撿到 {s} 靈石的戰利品。"],
    "victory_independence": ["{overlord}的大軍潰退。從今天起，本門不再是任何人的附庸！"],
    "defeat": ["守山弟子撐不住了。{overlord}的人衝進庫房，搬走了 {s} 靈石。"],
    "buffer_injured": ["掌門重傷，被弟子們抬回議事大廳，往後兩個月只能躺著。"],
    "buffer_captured": ["掌門被{overlord}的人押走了！對方派人來談贖金。"],
    "buffer_rescued": ["{name}趁亂殺入敵陣，背起掌門就跑，硬是把人搶了回來。"],
    "buffer_rescued_dead": ["{name}把掌門背回山門，自己卻倒在了石階上。"],
    "buffer_realm_drop": ["掌門強行運功，經脈受損，修為跌了一層。"],
    "buffer_subjugated": ["掌門被迫在{overlord}的臣服書上按了手印，往後貢金加五成。"],
}

# ── 其他文字（key → 繁中）。戰報回合標題、介面、日誌。
TEXTS = {
    "WAR_ROUND": "── 第 {n} 回合 ──",
    # 關係、敵人身分、勝算
    "OV_REL_CALM": "和睦", "OV_REL_COOL": "冷淡", "OV_REL_ANGRY": "不滿", "OV_REL_FURIOUS": "震怒",
    "OV_ENEMY_OUTER": "外門弟子", "OV_ENEMY_INNER": "內門弟子", "OV_ENEMY_ELDER": "長老",
    "OV_EST_SURE": "穩操勝券", "OV_EST_EVEN": "勢均力敵", "OV_EST_GRIM": "凶多吉少",
    # 不能做的原因
    "OV_NOT_VASSAL": "已經不是附庸了",
    "OV_GIFT_COOLDOWN": "剛送過禮，過一陣子再送",
    "OV_AT_WAR": "正在打仗",
    "OV_TOO_ANGRY": "對方正在氣頭上，不肯談贖身（不滿要降到 60 以下）",
    "OV_RETRY_LATER": "剛打輸，{n} 天後才能再翻臉",
    # 議事大廳卡片與上級宗門面板
    "OV_BTN_OPEN": "上級宗門",
    "OV_TITLE": "上級宗門：{overlord}",
    "OV_FREE_TITLE": "已脫離{overlord}",
    "OV_FREE_DESC": "本門已不是任何人的附庸，不用再納貢。",
    "OV_REL_LINE": "關係：{rel}（{d}／100）",
    "OV_TRIBUTE_LINE": "每月貢金 {t} 靈石・欠款 {debt} 靈石",
    "OV_WITHHELD_NOTE": "目前暫緩納貢：每月都會記欠款、不滿上升",
    "OV_WAR_COUNTDOWN": "{overlord}的人馬 {n} 天後殺到！",
    "OV_HELP": "不滿滿 100 就會派兵來懲戒。按時納貢、補繳欠款、送禮可以讓不滿下降。",
    "OV_BTN_PAY_DEBT": "補繳欠款（{s} 靈石）",
    "OV_BTN_GIFT": "送禮（{s} 靈石，不滿 −{r}）",
    "OV_BTN_WITHHOLD": "暫緩納貢",
    "OV_BTN_RESUME": "恢復納貢",
    "OV_BTN_BUYOUT": "贖身（{s} 靈石）",
    "OV_BTN_INDEPENDENCE": "翻臉獨立",
    "OV_INDEP_CONFIRM": "確定翻臉",
    "OV_INDEP_WARN": "{overlord}會在 {d} 天後派 {n} 名弟子打上門。打贏就獨立；打輸要賠錢、貢金加重。確定嗎？",
    "OV_MASTER_INJURED": "掌門養傷中，還要 {n} 天",
    # 頂端警示條（點了打開上級宗門面板）
    "OV_HUD_WAR": "！{overlord}的人馬 {n} 天後殺到",
    "OV_HUD_ANGRY": "！{overlord}{rel}（{d}／100）",
    "OV_HUD_WITHHELD": "暫緩納貢中，{overlord}越來越不滿",
    # 備戰畫面
    "OV_WAR_TITLE_PUNISH": "{overlord}兵臨山門",
    "OV_WAR_TITLE_INDEPENDENCE": "獨立決戰",
    "OV_WAR_FOES": "敵方：{n} 人，戰力約 {p}",
    "OV_WAR_OURS": "我方：{n} 人可上陣，戰力約 {p}（含山門、龍脈、符籙加成）",
    "OV_WAR_EST": "勝算：{e}",
    "OV_WAR_FOE_LINE": "{title}{name}",
    "OV_WAR_MASTER_JOIN": "掌門親自出戰",
    "OV_WAR_MASTER_STAY": "掌門坐鎮後方",
    "OV_WAR_MASTER_RISK": "掌門上陣如果倒下、又打輸了，可能重傷、被俘或跌境。",
    "OV_WAR_FIGHT": "迎戰",
    "OV_WAR_SURRENDER": "投降賠款（{s} 靈石）",
    "OV_WAR_SURRENDER_INDEPENDENCE": "放棄獨立（賠 {s} 靈石）",
    # 戰報畫面
    "OV_REPORT_TITLE": "守山門戰報",
    "OV_REPORT_WIN": "大獲全勝",
    "OV_REPORT_LOSE": "山門失守",
    "OV_REPORT_DEATHS": "戰死：{names}",
    "OV_REPORT_CLOSE": "知道了",
    # 日誌
    "OV_LOG_DEBT": "這個月沒繳{overlord}的貢金 {n} 靈石，欠款累積到 {debt}。上級宗門很不高興。",
    "OV_LOG_PAY_DEBT": "補繳了{overlord}的欠款 {n} 靈石（還欠 {debt}）。",
    "OV_LOG_GIFT": "派人帶著 {s} 靈石的禮物去拜見{overlord}，對方臉色好看了一點。",
    "OV_LOG_WITHHOLD": "掌門決定暫緩向{overlord}納貢。弟子們議論紛紛。",
    "OV_LOG_RESUME": "恢復按月向{overlord}納貢。",
    "OV_LOG_BUYOUT": "付了 {s} 靈石給{overlord}，贖回自由身！從此不用再納貢。",
    "OV_LOG_WARN": "{overlord}震怒，派了 {count} 名弟子來懲戒，{n} 天後兵臨山門！",
    "OV_LOG_DECLARE": "掌門撕了{overlord}的令牌，宣布本門獨立！{n} 天後對方 {count} 人大軍壓境。",
    "OV_LOG_ARRIVE": "{overlord}的 {count} 名弟子殺到山門前了！",
    "OV_LOG_SURRENDER": "掌門低頭賠了 {s} 靈石，{overlord}的人才肯撤走。",
    "OV_LOG_WIN": "守山門之戰獲勝！打倒對方 {n} 人，我方戰死 {dead} 人。",
    "OV_LOG_LOSE": "守山門之戰落敗。打倒對方 {n} 人，我方戰死 {dead} 人。",
    "OV_LOG_DEATH": "{name}在守山門之戰中戰死。",
    "OV_LOG_HAND_OVER": "{name}被押去{overlord}當人質。",
    "OV_LOG_LOSE_TECH": "交出了一本《{tech}》給{overlord}。",
    "OV_LOG_SUBJUGATE": "付不出贖金，掌門被迫向{overlord}臣服，往後貢金加五成。",
    "OV_LOG_MONTH_FREE": "{y}年{m}月月結：收入 {income}，月俸 -{salary}，不用再納貢，剩 {stones} 靈石。",
}

PREFIXES = ("WAR_", "OV_")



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


def main() -> None:
    try:
        import opencc
        cc = opencc.OpenCC("t2s")
        to_cn = cc.convert
    except Exception:  # 沒裝 opencc 時簡中先放繁中
        to_cn = lambda s: s

    rows = []
    war = {"_說明": "守山門之戰的戰報句型（類別 → 翻譯 key 列表，隨機挑一句）。由 tools/war_src.py 產生，改文字請改原稿。", "lines": {}}
    for kind, texts in LINES.items():
        keys = []
        for i, text in enumerate(texts, 1):
            key = f"WAR_{kind.upper()}_{i}"
            keys.append(key)
            rows.append((key, text))
        war["lines"][kind] = keys
    rows.extend(TEXTS.items())

    (ROOT / "game/data/war.json").write_text(json.dumps(war, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    merge_csv_rows(ROOT / "game/i18n/strings.csv", PREFIXES, rows, to_cn)
    print(f"war.json：{len(LINES)} 類句型；翻譯表 WAR_／OV_：{len(rows)} 行")


if __name__ == "__main__":
    main()

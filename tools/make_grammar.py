#!/usr/bin/env python3
"""Writes the grammar data from the tables below:

  data/grammar.json            the keyboard's review: learner mistakes (with a fix where
                               one is safe), counter words, and the grammar points a
                               sentence uses (Shared/Grammar.swift)
  data/jlpt/jlpt-grammar.json  the app's grammar library: the same points with their
                               structure, an explanation and examples (App/GrammarLibrary.swift)

    python3 -I tools/make_grammar.py

Text is written in English and Vietnamese; the other languages show the English.
tools/test_grammar.py checks every rule against sentences that must and must not match.
Levels are JLPT levels: 5 is N5, 1 is N1.
"""
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

KANJI = "一-鿿々〆"
NOUN_START = f"[{KANJI}ァ-ヺ]"

# i-adjectives, in kanji and kana. Only these get the i-adjective rules, so a
# na-adjective that ends in い (きれい, きらい, ゆうめい) is never mistaken for one.
I_ADJECTIVES_ALL = """大きい 小さい 新しい 古い 高い 安い 低い 長い 短い 早い 速い 遅い 暑い 寒い 熱い 冷たい 楽しい
難しい 易しい 優しい 美しい 嬉しい 悲しい 面白い 忙しい 若い 多い 少ない 悪い 白い 黒い 赤い 青い 広い 狭い 近い
遠い 強い 弱い 重い 軽い 甘い 辛い 痛い 可愛い 美味しい 不味い 明るい 暗い 汚い 危ない 寂しい 眠い 怖い 欲しい
正しい 珍しい 素晴らしい 厳しい 詳しい 細い 太い 丸い 硬い 柔らかい 深い 浅い 薄い 厚い 温かい 暖かい 涼しい
おおきい ちいさい あたらしい ふるい たかい やすい ひくい ながい みじかい はやい おそい あつい さむい つめたい
たのしい むずかしい やさしい うつくしい うれしい かなしい おもしろい いそがしい わかい おおい すくない わるい
しろい くろい あかい あおい ひろい せまい ちかい とおい つよい よわい おもい かるい あまい からい いたい かわいい
おいしい まずい あかるい くらい きたない あぶない さびしい ねむい こわい ほしい ただしい めずらしい すばらしい""".split()
# Kana spellings that are also other words: くらい (about), からい (から + い), いたい (〜ていたい), おもい (思い).
I_ADJECTIVES = [a for a in I_ADJECTIVES_ALL if a not in ("くらい", "からい", "いたい", "おもい")]

# na-adjectives that are hardly ever nouns before の (元気の源, 自由の女神 and 安全の確保 are fine).
# 下手の横好き, 親切の代償 and 休暇の are fine, so 下手, 親切 and 暇 are left out.
NA_ADJECTIVES = """きれい 綺麗 静か 有名 便利 不便 簡単 上手 素敵 賑やか 丈夫 立派 しずか ゆうめい べんり
ふべん かんたん じょうず すてき にぎやか じょうぶ りっぱ""".split()

ANIMATE = "猫 犬 子供 子ども 友達 先生 学生 鳥 魚 彼 彼女 兄 姉 弟 妹 母 父 お母さん お父さん 店員 医者 ねこ いぬ ともだち せんせい".split()

# 来週に持ち越し and 来月に引っ越す read naturally, so only the everyday words are checked.
TIME_WORDS = "今日 明日 昨日 今朝 今晩 今夜 毎日 毎朝 毎晩 あした きょう きのう まいにち".split()

# Godan verb stems whose te-form learners build like an ichidan verb (書きて for 書いて).
TE_FORMS = {
    "書き": "書いて", "聞き": "聞いて", "歩き": "歩いて", "働き": "働いて", "置き": "置いて", "泣き": "泣いて",
    "行き": "行って", "飲み": "飲んで", "読み": "読んで", "住み": "住んで", "休み": "休んで", "頼み": "頼んで",
    "待ち": "待って", "持ち": "持って", "立ち": "立って", "帰り": "帰って", "作り": "作って", "取り": "取って",
    "乗り": "乗って", "知り": "知って", "分かり": "分かって", "入り": "入って", "走り": "走って", "座り": "座って",
    "泳ぎ": "泳いで", "急ぎ": "急いで", "遊び": "遊んで", "呼び": "呼んで", "飛び": "飛んで", "選び": "選んで",
    "死に": "死んで", "買い": "買って", "会い": "会って", "言い": "言って", "使い": "使って", "習い": "習って",
    "歌い": "歌って", "洗い": "洗って", "手伝い": "手伝って", "話し": None, "かき": "かいて",
    "のみ": "のんで", "よみ": "よんで", "まち": "まって", "もち": "もって", "かえり": "かえって", "つくり": "つくって",
    "あそび": "あそんで", "つかい": "つかって", "ならい": "ならって",
}

VERB_PLAIN_END = "うくぐすつぬぶむる"

# Where things are done: 一生懸命に勉強する and 一緒に食事する are fine, so only places are checked.
PLACES = "図書館 学校 会社 家 部屋 公園 大学 教室 喫茶店 レストラン 店 うち 駅 ジム 事務所 カフェ 台所 としょかん がっこう".split()


def alternation(words):
    return "|".join(sorted(map(re.escape, words), key=len, reverse=True))


def t(en, vi):
    return {"en": en, "vi": vi}


ISSUES = [
    dict(id="i-adj-na", level=5, regex=f"({alternation(I_ADJECTIVES)})な(?={NOUN_START})", fix=r"\1",
         title=t("い-adjective + な", "Tính từ đuôi い + な"),
         note=t("い-adjectives go straight before a noun: 大きい家, not 大きいな家. な is for な-adjectives (静かな部屋).",
                "Tính từ đuôi い đứng thẳng trước danh từ: 大きい家, không phải 大きいな家. な chỉ dùng cho tính từ đuôi な (静かな部屋)."),
         good=["大きい家に住んでいます", "静かな部屋です", "きれいな花"], bad=["大きいな家に住んでいます", "新しいな車を買った"]),
    dict(id="i-adj-no", level=5, regex=f"({alternation(I_ADJECTIVES)})の(?={NOUN_START})(?!方|中|時|上|下|前|後|間)", fix=r"\1",
         title=t("い-adjective + の + noun", "Tính từ đuôi い + の + danh từ"),
         note=t("No の between an い-adjective and its noun: 赤い車, not 赤いの車. 赤いのが好き (the red one) is fine.",
                "Không dùng の giữa tính từ đuôi い và danh từ: 赤い車, không phải 赤いの車. 赤いのが好き (cái màu đỏ) thì đúng."),
         good=["赤い車が好きです", "赤いのが好きです", "高いの方がいい"], bad=["赤いの車が好きです", "おいしいの料理"]),
    dict(id="i-adj-da", level=5, regex=f"({alternation(I_ADJECTIVES)})だ(?![ろっけそ])", fix=r"\1",
         title=t("い-adjective + だ", "Tính từ đuôi い + だ"),
         note=t("Plain い-adjectives end the sentence on their own: この本は高い, not 高いだ. Polite: 高いです.",
                "Tính từ đuôi い tự kết thúc câu ở thể thường: この本は高い, không phải 高いだ. Lịch sự: 高いです."),
         good=["この本は高い", "高いだろう", "高いですね"], bad=["この本は高いだ", "今日は寒いだ。"]),
    dict(id="i-adj-deshita", level=5, regex=f"({alternation([a[:-1] for a in I_ADJECTIVES])})いでした", fix=r"\1かったです",
         title=t("い-adjective past: 〜かったです", "Quá khứ tính từ đuôi い: 〜かったです"),
         note=t("The past of an い-adjective is 〜かった: 楽しかったです, not 楽しいでした.",
                "Quá khứ của tính từ đuôi い là 〜かった: 楽しかったです, không phải 楽しいでした."),
         good=["旅行は楽しかったです"], bad=["旅行は楽しいでした", "昨日は寒いでした"]),
    dict(id="i-adj-negative", level=5, regex=f"({alternation([a[:-1] for a in I_ADJECTIVES])})い(?:では|じゃ)(ありません|ないです)", fix=r"\1く\2",
         title=t("い-adjective negative: 〜くない", "Phủ định tính từ đuôi い: 〜くない"),
         note=t("い-adjectives turn い into く for the negative: 高くありません or 高くないです, not 高いではありません.",
                "Tính từ đuôi い đổi い thành く khi phủ định: 高くありません hoặc 高くないです, không phải 高いではありません."),
         good=["高くありません", "静かではありません"], bad=["この部屋は広いではありません", "高いじゃないです"]),
    dict(id="ii-past", level=5, regex="いい(かった|くない|くて|ければ)", fix=r"よ\1",
         title=t("いい conjugates as よい", "いい chia theo よい"),
         note=t("いい takes its forms from よい: よかった, よくない, よくて, よければ.",
                "いい chia theo よい: よかった, よくない, よくて, よければ."),
         good=["天気がよかった", "いいですね"], bad=["天気がいいかった", "あまりいいくない"]),
    dict(id="na-adj-no", level=5, regex=f"({alternation(NA_ADJECTIVES)})の(?={NOUN_START})", fix=r"\1な",
         title=t("な-adjective + な + noun", "Tính từ đuôi な + な + danh từ"),
         note=t("な-adjectives take な before a noun: 静かな町, 有名な人, not 静かの町.",
                "Tính từ đuôi な cần な trước danh từ: 静かな町, 有名な人, không phải 静かの町."),
         good=["静かな町です", "元気の源"], bad=["静かの町です", "有名の人に会った"]),
    dict(id="verb-desu", level=5, regex=f"(?:(?<=[{KANJI}])[うぐすぬぶむ]|(?<=[行書聞歩働置泣])く|(?<=[待持立])つ|(?<=[{KANJI}][いきしちにひみりぎびえけせてねべめれ])る|(?<![ぁ-ん{KANJI}])する)です", fix=None,
         title=t("Verb + です", "Động từ + です"),
         note=t("です does not follow a verb. Use the ます form: 行きます, 食べます, not 行くです.",
                "です không đi sau động từ. Dùng thể ます: 行きます, 食べます, không phải 行くです."),
         good=["学校に行きます", "大きいです", "行くんです"], bad=["明日学校に行くです", "毎日ご飯を食べるです"]),
    dict(id="ga-suki", level=5, regex="(?<!こと)を(好き|嫌い|上手|下手|得意|苦手|すき|きらい|じょうず|へた)(です|だ|でした)", fix=r"が\1\2",
         title=t("〜が好き / 〜が上手", "〜が好き / 〜が上手"),
         note=t("好き, 嫌い, 上手, 下手, 得意 and 苦手 mark what they are about with が: 猫が好きです.",
                "好き, 嫌い, 上手, 下手, 得意, 苦手 đánh dấu đối tượng bằng が: 猫が好きです."),
         good=["猫が好きです", "彼女を好きになった"], bad=["猫を好きです", "日本語を上手です"]),
    dict(id="ga-wakaru", level=5, regex="を(分か|わか)(る|ります|りません|らない|った|りました)", fix=r"が\1\2",
         title=t("〜が分かる", "〜が分かる"),
         note=t("分かる marks what is understood with が: 日本語が分かります.",
                "分かる đánh dấu điều được hiểu bằng が: 日本語が分かります."),
         good=["日本語が分かります"], bad=["日本語を分かります", "意味をわからない"]),
    dict(id="ga-dekiru", level=4, regex="を(できる|できます|できません|できない|出来る|出来ます|出来ません|出来ない)(?!だけ|限り|かぎり)", fix=r"が\1",
         title=t("〜ができる", "〜ができる"),
         note=t("できる marks what someone can do with が: テニスができます.",
                "できる đánh dấu việc làm được bằng が: テニスができます."),
         good=["テニスができます"], bad=["テニスをできます", "料理をできない"]),
    dict(id="ga-hoshii", level=5, regex="を(欲しい|ほしい)", fix=r"が\1",
         title=t("〜が欲しい", "〜が欲しい"),
         note=t("欲しい marks what is wanted with が: 新しい車が欲しいです.",
                "欲しい đánh dấu thứ muốn có bằng が: 新しい車が欲しいです."),
         good=["新しい車が欲しいです", "来てほしい"], bad=["新しい車を欲しいです"]),
    dict(id="de-action", level=5, regex=f"({alternation(PLACES)})に(勉強|仕事|食事|買い物|運動|練習|べんきょう|しごと)(します|する|しました|している|しています|した)", fix=r"\1で\2\3",
         title=t("Place of an action: で", "Nơi diễn ra hành động: で"),
         note=t("The place where something is done takes で: 図書館で勉強します. に is for where something is or goes.",
                "Nơi diễn ra hành động dùng で: 図書館で勉強します. に dùng cho nơi tồn tại hoặc nơi đến."),
         good=["図書館で勉強します", "日本に勉強しに来ました"], bad=["図書館に勉強します", "会社に仕事しています"]),
    dict(id="iru-aru", level=5, regex=f"({alternation(ANIMATE)})(が|も|は)(あります|ありません|ありました|ある(?![{KANJI}])|あった(?![{KANJI}]))", fix=None,
         title=t("People and animals: いる", "Người và động vật: いる"),
         note=t("For people and animals use いる/います; ある/あります is for things: 猫がいます, 本があります.",
                "Với người và động vật dùng いる/います; ある/あります cho đồ vật: 猫がいます, 本があります."),
         good=["猫がいます", "本があります"], bad=["猫があります", "友達がありません"]),
    dict(id="time-ni", level=5, regex=f"({alternation(TIME_WORDS)})に(?![はもなとかけよつ限])", fix=r"\1",
         title=t("Relative time words take no に", "Từ chỉ thời gian tương đối không dùng に"),
         note=t("今日, 明日, 毎日, 来週 and other relative times take no に: 明日行きます. Dates and clock times do: 三時に.",
                "今日, 明日, 毎日, 来週… không đi với に: 明日行きます. Ngày tháng và giờ thì có: 三時に."),
         good=["明日行きます", "明日には着く", "三時に会いましょう"], bad=["明日に行きます", "毎日に勉強します"]),
    dict(id="double-particle", level=5, regex=f"(?:をが|がを|をを)(?=[{KANJI}ァ-ヺ])", fix=None,
         title=t("Two case particles together", "Hai trợ từ cách đi liền nhau"),
         note=t("を and が do not stack: keep the one the verb needs (本を読む, 猫が好き).",
                "を và が không đi liền nhau: giữ trợ từ động từ cần (本を読む, 猫が好き)."),
         good=["本を読みます", "では、また"], bad=["本をが読みます", "水がを飲みたい"]),
    dict(id="te-form", level=5, regex=f"({alternation([k for k, v in TE_FORMS.items() if v])})て(?!え)",
         fix=None, fixes={k + "て": v for k, v in TE_FORMS.items() if v},
         title=t("て-form of a う-verb", "Thể て của động từ nhóm 1"),
         note=t("う-verbs change their ending for て: 書く → 書いて, 飲む → 飲んで, 待つ → 待って, 帰る → 帰って.",
                "Động từ nhóm 1 biến đổi đuôi khi chia thể て: 書く → 書いて, 飲む → 飲んで, 待つ → 待って, 帰る → 帰って."),
         good=["手紙を書いて", "起きて", "見て"], bad=["手紙を書きてください", "水を飲みて寝ました"]),
]

# Counter words: a number, a counter, の and a noun the counter does not fit.
NUMBERS = "[0-9０-９一二三四五六七八九十百千何]+|ひと|ふた|いっ|いち|に|さん|よん|ご|ろっ|なな|はっ|きゅう|じゅっ|なん"
COUNTERS = {
    "本": "ほん、ぺん、ぼん", "枚": "", "冊": "", "匹": "", "頭": "", "台": "", "人": "", "個": "", "羽": "", "杯": "", "足": "", "着": "", "軒": "",
}
COUNTER_NOUNS = {
    "本": "冊", "雑誌": "冊", "ノート": "冊", "辞書": "冊", "教科書": "冊",
    "ペン": "本", "鉛筆": "本", "傘": "本", "瓶": "本", "ビール": "本", "木": "本", "映画": "本", "ネクタイ": "本",
    "紙": "枚", "切手": "枚", "写真": "枚", "シャツ": "枚", "皿": "枚", "切符": "枚", "チケット": "枚", "葉書": "枚",
    "猫": "匹", "犬": "匹", "魚": "匹|尾", "虫": "匹",
    "馬": "頭", "牛": "頭|匹", "象": "頭",
    "車": "台", "自転車": "台", "テレビ": "台", "パソコン": "台", "冷蔵庫": "台",
    "学生": "人", "子供": "人", "先生": "人", "友達": "人", "女性": "人", "男性": "人",
    "鳥": "羽", "鶏": "羽",
    "靴": "足", "靴下": "足",
    "コーヒー": "杯", "牛乳": "杯|本", "水": "杯", "お茶": "杯", "ご飯": "杯",
    "家": "軒",
    "服": "着", "コート": "着",
    "りんご": "個|つ", "卵": "個|つ", "ケーキ": "個|つ",
}
COUNTER_TEXT = dict(
    title=t("Counter word", "Trợ số từ"),
    note=t("%1$@ is counted with %2$@.", "%1$@ đếm bằng %2$@."),
)

PATTERNS = [
    # id, level, regex, title, note, structure, examples [(ja, en, vi)]
    ("teiru", 5, "て(い|お)(る|ます|ました|た|ない|ません)|でい(る|ます)", t("〜ている: ongoing or a state", "〜ている: đang diễn ra hoặc trạng thái"),
     t("Verb て-form + いる: an action going on (食べています) or a state that holds (結婚しています).",
       "Động từ thể て + いる: hành động đang diễn ra (食べています) hoặc trạng thái (結婚しています)."),
     "Verb (て-form) + いる", [("今、ご飯を食べています。", "I'm eating now.", "Bây giờ tôi đang ăn cơm."),
                               ("姉は結婚しています。", "My older sister is married.", "Chị tôi đã kết hôn.")]),
    ("tekudasai", 5, "て(ください|下さい)|で(ください|下さい)", t("〜てください: please do", "〜てください: hãy làm"),
     t("Verb て-form + ください asks someone politely to do something.", "Động từ thể て + ください: nhờ ai đó làm gì một cách lịch sự."),
     "Verb (て-form) + ください", [("ここに名前を書いてください。", "Please write your name here.", "Hãy viết tên vào đây."),
                                  ("ちょっと待ってください。", "Please wait a moment.", "Xin chờ một chút.")]),
    ("tai", 5, "[いきしちにひみりぎびえけせてねべめれ]た(い|く|かった)", t("〜たい: want to", "〜たい: muốn"),
     t("Verb ます-stem + たい says what the speaker wants to do. It conjugates like an い-adjective (行きたくない).",
       "Gốc động từ thể ます + たい: muốn làm gì. Chia như tính từ đuôi い (行きたくない)."),
     "Verb (ます-stem) + たい", [("日本に行きたいです。", "I want to go to Japan.", "Tôi muốn đi Nhật."),
                               ("何も食べたくない。", "I don't want to eat anything.", "Tôi không muốn ăn gì cả.")]),
    ("masenka", 5, "ませんか", t("〜ませんか: invitation", "〜ませんか: lời mời"),
     t("A negative question with ません invites someone: won't you…?", "Câu hỏi phủ định với ません dùng để mời: …không?"),
     "Verb (ます-stem) + ませんか", [("一緒に映画を見ませんか。", "Would you like to see a movie together?", "Cùng đi xem phim không?")]),
    ("mashou", 5, "ましょう", t("〜ましょう: let's", "〜ましょう: chúng ta hãy"),
     t("ます-stem + ましょう suggests doing something together.", "Gốc ます + ましょう: rủ cùng làm gì."),
     "Verb (ます-stem) + ましょう", [("少し休みましょう。", "Let's take a short break.", "Chúng ta nghỉ một chút nhé.")]),
    ("temoii", 5, "て(も|は)(いい|良い|よろしい|かまわない|構わない)", t("〜てもいい: may", "〜てもいい: được phép"),
     t("て-form + もいい gives or asks permission: 入ってもいいですか.", "Thể て + もいい: xin hoặc cho phép: 入ってもいいですか."),
     "Verb (て-form) + もいい", [("ここで写真を撮ってもいいですか。", "May I take photos here?", "Tôi chụp ảnh ở đây được không?")]),
    ("tewaikenai", 5, "て(は|ちゃ)(いけ|だめ|ダメ|なら)|ちゃ(いけ|だめ)", t("〜てはいけない: must not", "〜てはいけない: không được"),
     t("て-form + はいけない forbids something.", "Thể て + はいけない: cấm làm gì."),
     "Verb (て-form) + はいけない", [("ここでたばこを吸ってはいけません。", "You must not smoke here.", "Không được hút thuốc ở đây.")]),
    ("kara-reason", 5, "(から)(?=[、,。]|$)|からです", t("〜から: because", "〜から: vì"),
     t("A clause + から gives the reason for what follows.", "Mệnh đề + から nêu lý do cho vế sau."),
     "Clause + から", [("雨が降っているから、出かけません。", "It's raining, so I won't go out.", "Vì trời mưa nên tôi không ra ngoài.")]),
    ("yori-hou", 5, "より[^。]{0,12}(ほう|方)が|(ほう|方)が[^。]{0,12}より", t("〜より〜のほうが: comparison", "〜より〜のほうが: so sánh"),
     t("A より B のほうが…: B is more … than A.", "A より B のほうが…: B … hơn A."),
     "A より B のほうが + Adj", [("電車よりバスのほうが安いです。", "The bus is cheaper than the train.", "Xe buýt rẻ hơn tàu điện.")]),
    ("mae-ni", 5, "(る|う|く|ぐ|す|つ|ぬ|ぶ|む|の)(前|まえ)に", t("〜前に: before", "〜前に: trước khi"),
     t("Dictionary form or noun + の + 前に: before doing something.", "Thể từ điển hoặc danh từ + の + 前に: trước khi."),
     "Verb (dictionary) / Noun の + 前に", [("寝る前に歯を磨きます。", "I brush my teeth before going to bed.", "Tôi đánh răng trước khi ngủ.")]),
    ("ato-de", 5, "(た|だ|の)(後|あと)で", t("〜後で: after", "〜後で: sau khi"),
     t("た-form or noun + の + 後で: after something.", "Thể た hoặc danh từ + の + 後で: sau khi."),
     "Verb (た-form) / Noun の + 後で", [("仕事の後で飲みに行きましょう。", "Let's go for a drink after work.", "Sau giờ làm đi uống nhé.")]),
    ("deshou", 5, "でしょう|だろう", t("〜でしょう: probably", "〜でしょう: có lẽ"),
     t("でしょう (plain だろう) guesses: it will probably…", "でしょう (thể thường だろう) phỏng đoán: có lẽ…"),
     "Plain form + でしょう", [("明日は雨でしょう。", "It will probably rain tomorrow.", "Ngày mai có lẽ mưa.")]),
    ("dake", 5, "だけ", t("〜だけ: only", "〜だけ: chỉ"),
     t("だけ limits: only this much.", "だけ giới hạn: chỉ."),
     "Noun + だけ", [("一つだけください。", "Just one, please.", "Cho tôi một cái thôi.")]),
    ("node", 4, "ので", t("〜ので: since", "〜ので: vì"),
     t("ので gives a reason more softly than から, often in polite requests.", "ので nêu lý do nhẹ nhàng hơn から, hay dùng khi nhờ vả lịch sự."),
     "Plain form (な-adj/noun + な) + ので", [("熱があるので、休みます。", "I have a fever, so I'll take the day off.", "Vì bị sốt nên tôi nghỉ.")]),
    ("nakereba", 4, "なければ(なら|なり|いけ)|なくては(なら|いけ)|なきゃ|なくちゃ|ないといけ", t("〜なければならない: must", "〜なければならない: phải"),
     t("ない-form without い + ければならない: something must be done.", "Thể ない bỏ い + ければならない: phải làm gì."),
     "Verb (ない-form −い) + ければならない", [("明日までにレポートを出さなければなりません。", "I have to hand in the report by tomorrow.", "Tôi phải nộp báo cáo trước ngày mai.")]),
    ("koto-ga-aru", 4, "(た|だ)ことが(ある|あります|ない|ありません|あった)", t("〜たことがある: have done", "〜たことがある: đã từng"),
     t("た-form + ことがある: something you have experienced.", "Thể た + ことがある: đã từng làm gì."),
     "Verb (た-form) + ことがある", [("富士山に登ったことがあります。", "I have climbed Mount Fuji.", "Tôi đã từng leo núi Phú Sĩ.")]),
    ("tsumori", 4, "つもり", t("〜つもり: intend to", "〜つもり: định"),
     t("Dictionary form + つもり: what you intend to do.", "Thể từ điển + つもり: dự định làm gì."),
     "Verb (dictionary / ない) + つもり", [("来年、日本へ留学するつもりです。", "I plan to study in Japan next year.", "Năm sau tôi định đi du học Nhật.")]),
    ("to-omou", 4, "と(思|おも)(う|います|った|いました|っています)", t("〜と思う: I think", "〜と思う: tôi nghĩ"),
     t("Plain form + と思う gives an opinion or a guess.", "Thể thường + と思う: nêu ý kiến hoặc suy đoán."),
     "Plain form + と思う", [("彼は来ないと思います。", "I don't think he'll come.", "Tôi nghĩ anh ấy sẽ không đến.")]),
    ("kamoshirenai", 4, "かもしれ(ない|ません|なかった)|かも(?=[。、]|$)", t("〜かもしれない: might", "〜かもしれない: có thể"),
     t("Plain form + かもしれない: it might be so.", "Thể thường + かもしれない: có thể là."),
     "Plain form + かもしれない", [("午後は雪が降るかもしれません。", "It might snow in the afternoon.", "Chiều nay có thể có tuyết.")]),
    ("sou-look", 4, "[^っ]そう(だ|です|な|に)", t("〜そう: looks like", "〜そう: trông có vẻ"),
     t("ます-stem or adjective stem + そう: it looks as if (おいしそう). After a plain form, そう reports hearsay.",
       "Gốc ます hoặc gốc tính từ + そう: trông có vẻ (おいしそう). Sau thể thường, そう là nghe nói."),
     "Verb (ます-stem) / Adj stem + そう", [("このケーキはおいしそうですね。", "This cake looks delicious.", "Cái bánh này trông ngon nhỉ.")]),
    ("ba", 4, "[えけげせてねべめれ]ば(?![か])", t("〜ば: if", "〜ば: nếu"),
     t("The ば conditional: if A happens, B follows.", "Điều kiện ば: nếu A thì B."),
     "Verb (ば-form)", [("安ければ買います。", "If it's cheap, I'll buy it.", "Nếu rẻ thì tôi mua.")]),
    ("tara", 4, "(た|だ|かった|でし)ら(?![しい])", t("〜たら: if, when", "〜たら: nếu, khi"),
     t("た-form + ら: if or once something happens.", "Thể た + ら: nếu hoặc sau khi."),
     "Verb (た-form) + ら", [("駅に着いたら、電話してください。", "Call me when you get to the station.", "Đến ga thì gọi cho tôi nhé.")]),
    ("nara", 4, "なら(?![ない])", t("〜なら: if it is", "〜なら: nếu là"),
     t("なら takes up a topic or condition: if that's the case.", "なら nêu chủ đề hoặc điều kiện: nếu là vậy thì."),
     "Noun / Plain form + なら", [("京都に行くなら、秋がいいですよ。", "If you're going to Kyoto, autumn is best.", "Nếu đi Kyoto thì mùa thu là đẹp nhất.")]),
    ("passive", 4, "[あかがさたなばまらわ]れ(る|ます|た|ました|て)|られ(る|ます|た|ました|て)", t("Passive 〜られる", "Bị động 〜られる"),
     t("The passive: something is done to the subject, often unwelcome (雨に降られた).", "Bị động: chủ ngữ chịu tác động, thường là điều không mong muốn (雨に降られた)."),
     "Verb (passive)", [("先生に褒められました。", "I was praised by the teacher.", "Tôi được thầy khen.")]),
    ("causative", 4, "[あかがさたなばまらわ]せ(る|ます|た|ました|て)|させ(る|ます|た|ました|て)", t("Causative 〜させる", "Sai khiến 〜させる"),
     t("The causative: make or let someone do something.", "Thể sai khiến: bắt hoặc cho phép ai làm gì."),
     "Verb (causative)", [("母は弟に野菜を食べさせました。", "My mother made my brother eat vegetables.", "Mẹ bắt em trai ăn rau.")]),
    ("teshimau", 4, "て(しま|しまい)|で(しま|しまい)|ちゃ(う|った|います)|じゃ(う|った)", t("〜てしまう: end up, regret", "〜てしまう: lỡ, xong mất"),
     t("て-form + しまう: something is done completely, or happened to your regret.", "Thể て + しまう: làm xong hoàn toàn, hoặc lỡ làm (tiếc nuối)."),
     "Verb (て-form) + しまう", [("財布を忘れてしまいました。", "I forgot my wallet.", "Tôi lỡ quên ví mất rồi.")]),
    ("teoku", 4, "て(おく|おき|おいた|おいて)|で(おく|おき|おいた)|と(く|いた|いて)(?=[。、]|$)", t("〜ておく: do in advance", "〜ておく: làm sẵn"),
     t("て-form + おく: do something ahead of time, or leave it as it is.", "Thể て + おく: làm sẵn trước, hoặc để nguyên."),
     "Verb (て-form) + おく", [("旅行の前にホテルを予約しておきます。", "I'll book the hotel before the trip.", "Tôi đặt khách sạn trước chuyến đi.")]),
    ("temiru", 4, "て(みる|みます|みた|みたい|みて|みましょう)|で(みる|みます|みた|みて)", t("〜てみる: try", "〜てみる: thử"),
     t("て-form + みる: try doing something to see how it is.", "Thể て + みる: thử làm xem sao."),
     "Verb (て-form) + みる", [("この服を着てみてもいいですか。", "May I try these clothes on?", "Tôi mặc thử bộ này được không?")]),
    ("giving", 4, "て(あげ|くれ|もら|くださ|いただ)|で(あげ|くれ|もら)", t("〜てあげる/くれる/もらう: favours", "〜てあげる/くれる/もらう: cho/nhận hành động"),
     t("て-form + あげる (I do for others), くれる (others do for me), もらう (I get done).",
       "Thể て + あげる (làm cho người khác), くれる (người khác làm cho mình), もらう (nhờ được làm)."),
     "Verb (て-form) + あげる / くれる / もらう", [("友達が駅まで送ってくれました。", "My friend took me to the station.", "Bạn tôi đưa tôi ra ga.")]),
    ("sugiru", 4, "すぎ(る|ます|た|ました|て)|過ぎ(る|ます|た|ました|て)", t("〜すぎる: too much", "〜すぎる: quá"),
     t("ます-stem or adjective stem + すぎる: too much, more than is good.", "Gốc ます hoặc gốc tính từ + すぎる: quá mức."),
     "Verb (ます-stem) / Adj stem + すぎる", [("昨日は食べすぎました。", "I ate too much yesterday.", "Hôm qua tôi ăn quá nhiều.")]),
    ("yasui", 4, "[いきしちにひみりぎびえけせてねべめれ](やす|にく)(い|く|かった)", t("〜やすい / 〜にくい: easy / hard to", "〜やすい / 〜にくい: dễ / khó"),
     t("ます-stem + やすい (easy to) or にくい (hard to).", "Gốc ます + やすい (dễ) hoặc にくい (khó)."),
     "Verb (ます-stem) + やすい / にくい", [("このペンは書きやすいです。", "This pen is easy to write with.", "Cây bút này dễ viết.")]),
    ("koto-ga-dekiru", 4, "ことが(でき|出来)", t("〜ことができる: can", "〜ことができる: có thể"),
     t("Dictionary form + ことができる: be able to.", "Thể từ điển + ことができる: có thể làm."),
     "Verb (dictionary) + ことができる", [("私は漢字を読むことができます。", "I can read kanji.", "Tôi có thể đọc kanji.")]),
    ("you-ni-naru", 4, "ように(なる|なり|なった|なって)", t("〜ようになる: come to", "〜ようになる: trở nên, đã có thể"),
     t("Dictionary or potential form + ようになる: a change that came about.", "Thể từ điển hoặc khả năng + ようになる: sự thay đổi dần dần."),
     "Verb + ようになる", [("日本語が話せるようになりました。", "I've become able to speak Japanese.", "Tôi đã nói được tiếng Nhật.")]),
    ("temo", 4, "て(も)(?![いよらかう])|で(も)(?=[、,])|くても", t("〜ても: even if", "〜ても: dù"),
     t("て-form + も: even if, even though.", "Thể て + も: dù, cho dù."),
     "Verb / Adj (て-form) + も", [("雨が降っても行きます。", "I'll go even if it rains.", "Dù mưa tôi vẫn đi.")]),
    ("shika", 4, "しか[^。]{0,10}(ない|ません|なかった)", t("〜しか〜ない: only", "〜しか〜ない: chỉ"),
     t("しか with a negative verb: nothing but, only.", "しか đi với động từ phủ định: chỉ."),
     "Noun + しか + negative", [("お金が百円しかありません。", "I only have a hundred yen.", "Tôi chỉ có một trăm yên.")]),
    ("nagara", 4, "[いきしちにひみりぎび]ながら", t("〜ながら: while", "〜ながら: vừa… vừa"),
     t("ます-stem + ながら: doing two things at once.", "Gốc ます + ながら: làm hai việc cùng lúc."),
     "Verb (ます-stem) + ながら", [("音楽を聞きながら勉強します。", "I study while listening to music.", "Tôi vừa nghe nhạc vừa học.")]),
    ("tame-ni", 3, "ために|為に", t("〜ために: for, in order to", "〜ために: để, vì"),
     t("Dictionary form or noun + の + ために: in order to, for the sake of.", "Thể từ điển hoặc danh từ + の + ために: để, vì."),
     "Verb (dictionary) / Noun の + ために", [("家を買うために貯金しています。", "I'm saving to buy a house.", "Tôi tiết kiệm để mua nhà.")]),
    ("you-ni", 3, "ように(?!なる|なり|なった|なって)", t("〜ように: so that", "〜ように: để mà"),
     t("Potential or negative form + ように: so that something happens or doesn't.", "Thể khả năng hoặc phủ định + ように: để (không) xảy ra."),
     "Verb (potential / ない) + ように", [("忘れないようにメモします。", "I'll write it down so I don't forget.", "Tôi ghi lại để không quên.")]),
    ("hazu", 3, "はず", t("〜はず: should be", "〜はず: chắc chắn là"),
     t("Plain form + はず: what is expected to be true.", "Thể thường + はず: điều được cho là chắc chắn."),
     "Plain form + はず", [("彼はもう着いたはずです。", "He should have arrived by now.", "Chắc anh ấy đã đến rồi.")]),
    ("rashii", 3, "らしい", t("〜らしい: apparently, typical of", "〜らしい: nghe nói, đúng kiểu"),
     t("Plain form + らしい: it seems, from what I hear; noun + らしい: typical of.", "Thể thường + らしい: nghe nói; danh từ + らしい: đúng chất."),
     "Plain form / Noun + らしい", [("明日は休みらしいです。", "Apparently tomorrow is a holiday.", "Nghe nói ngày mai được nghỉ.")]),
    ("mitai", 3, "みたい", t("〜みたい: seems like", "〜みたい: hình như, giống như"),
     t("Plain form + みたい: it seems, or it is like (casual ようだ).", "Thể thường + みたい: hình như, giống như (thân mật của ようだ)."),
     "Plain form / Noun + みたい", [("外は寒いみたいです。", "It seems cold outside.", "Hình như ngoài trời lạnh.")]),
    ("you-da", 3, "ようだ|ようです|ような|ように見", t("〜ようだ: it seems", "〜ようだ: dường như"),
     t("Plain form (noun + の) + ようだ: it seems, judging by what you see.", "Thể thường (danh từ + の) + ようだ: dường như."),
     "Plain form + ようだ", [("誰もいないようです。", "It seems nobody is here.", "Dường như không có ai.")]),
    ("bakari", 3, "ばかり", t("〜ばかり: nothing but, just", "〜ばかり: toàn, vừa mới"),
     t("Noun + ばかり: nothing but; た-form + ばかり: have just done.", "Danh từ + ばかり: toàn là; thể た + ばかり: vừa mới."),
     "Noun + ばかり / Verb (た) + ばかり", [("日本に来たばかりです。", "I've just come to Japan.", "Tôi vừa mới đến Nhật.")]),
    ("noni", 3, "のに", t("〜のに: although", "〜のに: vậy mà"),
     t("Plain form + のに: although, with surprise or regret.", "Thể thường + のに: vậy mà (ngạc nhiên, tiếc nuối)."),
     "Plain form + のに", [("たくさん勉強したのに、試験に落ちました。", "I failed the exam even though I studied a lot.", "Đã học nhiều vậy mà vẫn trượt.")]),
    ("zuni", 3, "ずに", t("〜ずに: without", "〜ずに: mà không"),
     t("ない-stem + ずに: without doing.", "Gốc ない + ずに: mà không làm."),
     "Verb (ない-stem) + ずに", [("朝ご飯を食べずに出かけました。", "I left without eating breakfast.", "Tôi ra ngoài mà không ăn sáng.")]),
    ("mama", 3, "まま", t("〜まま: as it is", "〜まま: để nguyên"),
     t("た-form or noun + の + まま: leaving things as they are.", "Thể た hoặc danh từ + の + まま: giữ nguyên trạng thái."),
     "Verb (た) / Noun の + まま", [("電気をつけたまま寝てしまった。", "I fell asleep with the light on.", "Tôi ngủ quên mà vẫn bật đèn.")]),
    ("ni-tsuite", 3, "について|に就いて", t("〜について: about", "〜について: về"),
     t("Noun + について: about, concerning.", "Danh từ + について: về."),
     "Noun + について", [("日本の文化について話します。", "I'll talk about Japanese culture.", "Tôi sẽ nói về văn hóa Nhật.")]),
    ("ni-yotte", 3, "によって|により|による", t("〜によって: by, depending on", "〜によって: bởi, tùy theo"),
     t("Noun + によって: by (an agent or means), or depending on.", "Danh từ + によって: bởi, bằng, hoặc tùy theo."),
     "Noun + によって", [("人によって考え方が違います。", "Ways of thinking differ from person to person.", "Cách nghĩ khác nhau tùy người.")]),
    ("okage", 3, "おかげ|お陰", t("〜おかげで: thanks to", "〜おかげで: nhờ"),
     t("Plain form or noun + の + おかげで: thanks to.", "Thể thường hoặc danh từ + の + おかげで: nhờ có."),
     "Noun の / Plain form + おかげで", [("先生のおかげで合格しました。", "I passed thanks to my teacher.", "Nhờ thầy mà tôi đã đỗ.")]),
    ("sei", 3, "せいで|せいだ", t("〜せいで: because of (blame)", "〜せいで: tại vì"),
     t("Plain form or noun + の + せいで: because of, laying the blame.", "Thể thường hoặc danh từ + の + せいで: tại vì (đổ lỗi)."),
     "Noun の / Plain form + せいで", [("雨のせいで試合が中止になった。", "The game was called off because of the rain.", "Tại mưa nên trận đấu bị hủy.")]),
    ("tokoro", 3, "ところ(だ|です|に|で)", t("〜ところ: just about to, just did", "〜ところ: sắp, đang, vừa"),
     t("Dictionary form + ところ: about to; ている + ところ: in the middle of; た + ところ: just did.",
       "Thể từ điển + ところ: sắp; ている + ところ: đang; た + ところ: vừa."),
     "Verb + ところだ", [("今から出かけるところです。", "I'm just about to go out.", "Tôi sắp ra ngoài.")]),
    ("keigo-sonkei", 3, "(いらっしゃ|おっしゃ|召し上が|ご覧にな|なさ)|お[一-鿿ぁ-ん]+にな(る|ります|りました)", t("Respectful language (尊敬語)", "Tôn kính ngữ (尊敬語)"),
     t("Respectful verbs raise the person you talk about: いらっしゃる, おっしゃる, 召し上がる, お〜になる.",
       "Động từ tôn kính nâng người được nói đến: いらっしゃる, おっしゃる, 召し上がる, お〜になる."),
     "お + Verb (ます-stem) + になる", [("先生は何時にいらっしゃいますか。", "What time will the teacher come?", "Mấy giờ thầy đến ạ?")]),
    ("keigo-kenjou", 3, "(参り|伺い|伺う|申し|いたし|致し|拝見|おり(ます|まし))|お[一-鿿ぁ-ん]+(します|しました|する)", t("Humble language (謙譲語)", "Khiêm nhường ngữ (謙譲語)"),
     t("Humble verbs lower yourself: 参ります, 申します, いたします, お〜します.",
       "Động từ khiêm nhường hạ mình xuống: 参ります, 申します, いたします, お〜します."),
     "お + Verb (ます-stem) + する", [("明日、そちらに伺います。", "I will visit you tomorrow.", "Ngày mai tôi xin phép đến chỗ anh.")]),
]


def check_regex(item):
    regex = re.compile(item["regex"])
    for sentence in item.get("bad", []):
        assert regex.search(sentence), (item["id"], "should match", sentence)
    for sentence in item.get("good", []):
        assert not regex.search(sentence), (item["id"], "should not match", sentence)


def main():
    issues = []
    for item in ISSUES:
        check_regex(item)
        entry = {k: item[k] for k in ("id", "level", "regex", "title", "note")}
        if item.get("fix") is not None:
            entry["fix"] = item["fix"]
        if item.get("fixes"):
            entry["fixes"] = item["fixes"]
        entry["good"], entry["bad"] = item.get("good", []), item.get("bad", [])
        issues.append(entry)
    patterns = []
    library = []
    for pid, level, regex, title, note, structure, examples in PATTERNS:
        re.compile(regex)
        patterns.append(dict(id=pid, level=level, regex=regex, title=title, note=note))
        library.append(dict(
            id=pid, level=level, structure=structure,
            examples=[{"ja": ja} for ja, _, _ in examples],
            text={lang: dict(title=title[lang], category="", explanation=note[lang],
                             examples=[en if lang == "en" else vi for _, en, vi in examples])
                  for lang in ("en", "vi")}))
    counters = dict(numbers=NUMBERS, counters="".join(sorted({c for v in COUNTER_NOUNS.values() for c in v.split("|")} | set(COUNTERS) | {"つ"})),
                    nouns=COUNTER_NOUNS, **COUNTER_TEXT)
    with open(os.path.join(ROOT, "data", "grammar.json"), "w") as out:
        json.dump(dict(issues=issues, patterns=patterns, counters=counters), out, ensure_ascii=False, indent=1)
    os.makedirs(os.path.join(ROOT, "data", "jlpt"), exist_ok=True)
    with open(os.path.join(ROOT, "data", "jlpt", "jlpt-grammar.json"), "w") as out:
        json.dump(library, out, ensure_ascii=False, indent=1)
    print(f"{len(issues)} issues, {len(patterns)} grammar points, {len(COUNTER_NOUNS)} counted nouns")


if __name__ == "__main__":
    main()

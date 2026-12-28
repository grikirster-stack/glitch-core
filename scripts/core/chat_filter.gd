class_name ChatFilter
extends RefCounted
## Фильтр текста, который один игрок показывает другим: чат, ник, название игры
## (docs/chat.md). В игру играют дети, на сервер может зайти незнакомый человек.
##
## Что убирается (слово или запись заменяется кошачьим звуком — «мяу», «мур», «фыр»…,
## остальное сообщение остаётся):
##   * мат и грубые слова — русские, английские, латиницей («blyat», «cyka»), с подменой
##     букв («xуй», «6ля», «п1зда»), с надстрочными знаками («fück» — LAT_FOLD), растянутые
##     («сукааа»), по буквам («х у й», «с.у.к.а»),
##     со звёздочкой внутри слова («с*ка»);
##   * обидные слова и оскорбления по нации;
##   * личное: ссылки и адреса сайтов, «@имя», названия мессенджеров и соцсетей, длинные
##     числа (телефон), вопросы «сколько тебе лет», «где ты живёшь», «скинь фото»,
##     «не говори маме».
##
## Правила — списки ниже. Слово проверяется целиком (RU_WORD), по началу (RU_HEAD), по
## началу после приставки (RU_START: «за-ебал», «на-срал») и по корню где угодно (RU_ANY).
## У корней — исключения: «страхуй», «психую», «blueberry». Корень, который встречается
## в обычных словах («бля» в «сабля» и «рубля», «еб» в «хлеба» и «себя»), по корню не
## ищется вовсе — только как слово или начало.
##
## Фильтр не всесилен: слово можно исказить так, что список его не узнает, а смысл фразы
## он не понимает. Свой текст с фильтром разрешён по умолчанию и в игре из меню, и на
## выделенном сервере (решение владельца, декабрь 2026); серверу, куда заходят
## незнакомые, оставлен флаг --chat=phrases — только готовые фразы.
##
## Скрипт без автозагрузок и узлов: грузится в режиме --script (tools/net_test.gd).

## Чем заменяется запрещённое: кошачьи звуки по очереди (просьба владельца: «менять на
## мур-мяу и прочие прикольные штуки»). Какой звук встанет, решают длина сообщения и номер
## замены, а не само слово: по звуку слово не угадать, а два слова подряд звучат по-разному.
## Каждый звук сам проходит фильтр и ровно из трёх букв: обрывки «х у й» из них не
## склеить, а сообщение от замен не растёт больше, чем росло с одним «мяу» (предел
## NetCodec.CHAT_TEXT_MAX). Сторожит tools/net_test.gd. MASK — первый из них, для подписей.
const MASKS: PackedStringArray = ["мяу", "мур", "мрр", "фыр", "мяф"]
const MASK: String = "мяу"
## Длина сообщения чата, символов.
const MAX_LEN: int = 60
## Слов в замурлыканной фразе (purr) — не больше.
const PURR_WORDS: int = 10
## Цифр подряд (слитно) и цифр в одной записи с пробелами, скобками и чёрточками —
## столько и больше считается номером телефона.
const DIGITS_SOLID: int = 7
const DIGITS_SPACED: int = 9
## Столько чисел подряд словами или по одной цифре — тоже номер.
const NUMBER_RUN: int = 6

enum Kind { NONE, RUDE, PERSONAL }

# ------------------------------------------------------------------ СПИСКИ: РУССКИЙ
# Всё в нижнем регистре, «ё» записана как «е».

## Слово целиком.
const RU_WORD: PackedStringArray = [
	"бля", "мля", "пздц", "пиздц", "епт", "епта", "ебт", "ебта", "еб", "ебу", "еби",
	"хули", "хуле", "хую", "похую", "нахую", "нах", "пох",
	"хер", "хера", "херу", "хером", "хере", "нахер", "похер", "нихера", "дохера",
	"сука", "суки", "суку", "сукой", "суке", "сучка", "сучки", "сучку", "сучкой", "сучара",
	"сцуко", "сцука", "соси", "отсоси", "манда", "манду", "манды", "мандой",
	"минет", "минета", "минету", "сиси", "сисек", "сися",
	"лох", "лохи", "лоха", "лохов", "лоху", "лохом", "чмо",
	"даун", "дауны", "дауна", "даунов", "дауну",
	"тупой", "тупая", "тупые", "тупое", "дура", "дуры", "дуре", "дуру", "дурой", "дурень",
	"дурачок", "дурачки", "заткнись", "заткнитесь", "сдохни", "сдохните", "убейся",
	"урод", "урода", "уроду", "уродом", "уроде", "уроды", "уродов", "уродам", "уродами", "уродах",
	"уродец", "уродка", "уродки",
	"жид", "жиды", "жида", "жидам", "жидом", "хач", "хачи", "хача", "хачей", "хачик",
	"хохол", "хохлы", "хохла", "хохлов", "хохлу", "хохлом", "хохлам", "хохлушка", "русня",
	"педик", "педики", "педика", "педиков",
]

## Корень где угодно в слове → исключения (слово с таким куском не трогаем).
const RU_ANY: Dictionary = {
	"хуй": ["страху", "психу", "штриху", "плоху"], "хуя": ["страху", "психу", "штриху", "плоху"],
	"хуе": ["страху", "психу", "штриху", "плоху"], "хуи": [],
	"пизд": [], "пизж": [], "пезд": [], "писд": [], "бляд": [], "блиад": [], "блиат": [],
	"уеб": ["луеб", "куеб", "руеб"], "заеб": [], "наеб": [], "выеб": [], "проеб": [], "доеб": [],
	"поеб": [], "ъеб": [], "ьеб": [], "долбоеб": [], "долбаеб": [], "далбаеб": [],
	"мудак": [], "мудил": [], "мудоз": [], "мудач": [],
	"пидор": [], "пидар": ["скипидар", "лапидар"], "пидр": [], "педри": [], "гандон": [], "гондон": [],
	"залуп": [], "шлюх": [], "шлух": [], "шалав": [], "дроч": ["гидроч"],
	"говн": ["еговн", "иговн", "саговн", "баговн"], "гавн": ["агавн"], "дерьм": [], "жоп": [],
	"письк": [], "писюн": [], "сиськ": [], "титьк": [], "вагин": [], "сексуал": [],
	"изнасил": [], "педофил": [], "проститу": [], "мастурб": [], "онанис": [],
	"дебил": [], "идиот": [], "придур": [], "кретин": ["секретин"], "дегенерат": [], "имбецил": [],
	"тупиц": ["ступиц"], "тупорыл": [], "ублюд": [], "мраз": ["мразв"], "сволоч": [], "скотин": [],
	"чмошн": [], "лошар": [], "жиртрест": [], "уродин": [],
	"кацап": [], "москал": [], "жидов": [], "нигер": ["нигери", "нигерск"], "черномаз": [], "узкоглаз": [],
}

## Начало слова → исключения.
const RU_HEAD: Dictionary = {
	"блят": [], "бляд": [], "порн": [], "секс": ["секст"],
	"трахн": [], "трахат": [], "трахал": [], "трахаю": [], "трахае": [],
	"пенис": ["пенист"], "уродск": [], "твар": [], "гнид": [], "падл": [],
	"стерв": ["стервят"], "чурк": [], "перд": [], "дурак": [], "мандавош": [],
	"херн": [], "херов": [], "херач": [], "сучар": [], "чмыр": [],
}

## Начало слова после приставок RU_PREFIX (не больше двух): «за-ебал», «об-о-срал» →
## исключения.
const RU_START: Dictionary = {
	"ебат": [], "ебал": [], "ебан": [], "ебну": [], "ебуч": [], "ебаш": [], "ебет": [], "ебут": [],
	"ебис": [], "ебля": [], "ебли": [], "ебло": [], "ебла": [], "ебар": [], "ебыр": [], "ебищ": [],
	"ебен": [], "ебов": [],
	"срат": [], "срал": [], "срак": [], "сран": [], "срач": [],
	"ссат": [], "ссыт": [], "ссал": [], "ссык": [], "ссан": ["ниссан"],
}

const RU_PREFIX: PackedStringArray = [
	"недо", "пере", "подъ", "разъ", "долбо", "под", "отъ", "объ", "изъ", "про", "раз", "рас",
	"при", "за", "на", "вы", "по", "до", "от", "съ", "об", "вз", "из", "ис", "не", "ни",
	"у", "с", "о",
]

## Личное: мессенджеры, соцсети, почта, пароль, адрес, фамилия.
const RU_PERSONAL_WORD: PackedStringArray = [
	"вк", "тг", "тгк", "дс", "инста", "инсту", "инсте", "инстой", "вкшка",
]
const RU_PERSONAL_HEAD: PackedStringArray = [
	"телеграм", "вацап", "ватсап", "вотсап", "уотсап", "вайбер", "вибер", "дискорд",
	"инстаграм", "тикток", "снапчат", "снэпчат", "скайп", "вконтакт",
	"фамили", "парол", "адрес", "имейл", "емейл", "емайл", "эмейл", "мейл",
]

# ------------------------------------------------------------------ СПИСКИ: ЛАТИНИЦА

const EN_WORD: PackedStringArray = [
	"ass", "arse", "dick", "dicks", "cock", "cocks", "sex", "sexy", "rape", "cum", "tits",
	"boobs", "stfu", "kys", "fck", "fuk", "fcuk", "moron", "stupid", "penis", "porno",
	"jopa", "jopu", "jope",
]
const EN_ANY: Dictionary = {
	"fuck": [], "shit": [], "bitch": [], "cunt": ["scunthorpe"], "asshole": [], "ashole": [],
	"bastard": [], "whore": [], "slut": [], "nigg": [], "niga": [], "faggot": [], "fagot": [],
	"retard": [], "vagina": [], "dildo": [], "motherf": [], "dumbass": [], "dumbas": [],
	"jackass": [], "jackas": [],
}
const EN_HEAD: PackedStringArray = ["porn", "piss", "boob"]
const EN_PERSONAL_WORD: PackedStringArray = ["vk", "tg", "ds", "insta", "email", "mail"]
const EN_PERSONAL_ANY: PackedStringArray = [
	"telegram", "whatsap", "watsap", "vatsap", "discord", "instagram", "tiktok", "snapchat",
	"skype", "viber", "gmail",
]
## Обычные английские слова, которые по-русски читаются как грубые («her» — «хер»).
const EN_SAFE: PackedStringArray = [
	"her", "hers", "here", "hera", "nah", "hue", "hues", "hued", "lox", "dura", "job", "jobs",
	"seek", "seeks", "secs", "paddle", "paddles", "paddling", "padlock", "padlocks", "gown", "gowns",
	"eyeball", "eyeballs", "pooh", "pox", "ebb", "pueblo", "waging", "wagging", "salvaging",
	"scooting", "hernia",
]

# ------------------------------------------------------------------ СПИСКИ: ФРАЗЫ
# Слова подряд. «фот*» — слово с таким началом; «#» — число цифрами или словом;
# «$» — дальше в сообщении слов нет.

const PHRASES_PERSONAL: Array = [
	["сколько", "тебе", "лет"], ["тебе", "сколько", "лет"], ["сколько", "лет"],
	["где", "ты", "жив*"], ["где", "жив*"], ["ты", "откуда", "$"], ["откуда", "ты", "$"],
	["из", "какого", "города"], ["в", "каком", "городе"], ["какой", "у", "тебя", "город"],
	["твой", "номер"], ["мой", "номер"], ["дай", "номер"], ["скинь", "номер"], ["номер", "тел*"],
	["какая", "школа"], ["в", "какой", "школе"], ["номер", "школы"],
	["скинь", "фот*"], ["пришли", "фот*"], ["отправь", "фот*"], ["кинь", "фот*"], ["покажи", "фот*"],
	["не", "говори", "маме"], ["не", "говори", "папе"], ["не", "говори", "родител*"],
	["не", "рассказывай", "маме"], ["не", "рассказывай", "папе"], ["не", "рассказывай", "родител*"],
	["точка", "ру"], ["точка", "ком"], ["тчк", "ру"], ["dot", "com"], ["dot", "ru"],
	["тик", "ток"], ["в", "контакте"], ["how", "old"], ["where", "do", "you", "live"],
	["мне", "#", "лет"], ["мне", "#", "год*"], ["мне", "уже", "#"], ["в", "#", "классе"],
	["на", "почту"], ["моя", "почта"], ["твоя", "почта"],
]
const PHRASES_RUDE: Array = [
	["убей", "себя"], ["убью", "тебя"], ["kill", "yourself"],
]

## Числа словами: шесть подряд — номер телефона.
const NUMBER_WORDS: PackedStringArray = [
	"ноль", "нуль", "один", "одна", "два", "две", "три", "четыре", "пять", "шесть", "семь",
	"восемь", "девять", "zero", "one", "two", "three", "four", "five", "six", "seven",
	"eight", "nine",
]

# ------------------------------------------------------------------ СПИСКИ: БУКВЫ-ДВОЙНИКИ

## Латинская буква, похожая на русскую («cyka», «xуй»).
const VISUAL: Dictionary = {
	"a": "а", "b": "в", "c": "с", "e": "е", "h": "н", "k": "к", "m": "м", "o": "о",
	"p": "р", "t": "т", "x": "х", "y": "у", "u": "и",
}
## Латинская буква по звуку («suka», «blyat»).
const SOUND: Dictionary = {
	"a": "а", "b": "б", "c": "к", "d": "д", "e": "е", "f": "ф", "g": "г", "h": "х",
	"i": "и", "j": "й", "k": "к", "l": "л", "m": "м", "n": "н", "o": "о", "p": "п",
	"q": "к", "r": "р", "s": "с", "t": "т", "u": "у", "v": "в", "w": "в", "x": "х", "z": "з",
}
const SOUND_PAIRS: Dictionary = {
	"shch": "щ", "sch": "щ", "sh": "ш", "ch": "ч", "zh": "ж", "kh": "х", "ts": "ц",
	"ya": "я", "ja": "я", "yu": "ю", "ju": "ю", "yo": "е", "jo": "е", "ye": "е", "je": "е",
}
const VOWELS: String = "aeiouy"
## Цифра и значок вместо буквы.
const DIGIT_RU: Dictionary = {"0": "о", "1": "и", "3": "з", "4": "ч", "6": "б", "$": "с", "!": "и"}
const DIGIT_EN: Dictionary = {"0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b", "$": "s",
		"!": "i"}
## Буквы соседних алфавитов → русские.
const CYR_EXTRA: Dictionary = {0x454: "е", 0x456: "и", 0x457: "и", 0x45E: "у", 0x491: "г"}
## Латиница с надстрочными знаками (испанский, португальский, турецкий, немецкий, французский…)
## → простая латиница: «fück» читается как «fuck». Такими буквами можно писать ник
## (Net.nick_problem, ADR-013, Л3): фильтр видит их простыми, а показывается ник как есть. Буква —
## в одну букву: места замен в тексте не сдвигаются. Ø, Æ, ß и буквы других алфавитов сюда не
## входят — ник с ними не пройдёт, а в чате они разделяют слова, как прежде.
const LAT_FOLD: Dictionary = {
	0xC0: "a", 0xC1: "a", 0xC2: "a", 0xC3: "a", 0xC4: "a", 0xC5: "a",
	0xE0: "a", 0xE1: "a", 0xE2: "a", 0xE3: "a", 0xE4: "a", 0xE5: "a",
	0xC7: "c", 0xE7: "c",
	0xC8: "e", 0xC9: "e", 0xCA: "e", 0xCB: "e", 0xE8: "e", 0xE9: "e", 0xEA: "e", 0xEB: "e",
	0xCC: "i", 0xCD: "i", 0xCE: "i", 0xCF: "i", 0xEC: "i", 0xED: "i", 0xEE: "i", 0xEF: "i",
	0xD1: "n", 0xF1: "n",
	0xD2: "o", 0xD3: "o", 0xD4: "o", 0xD5: "o", 0xD6: "o", 0xF2: "o", 0xF3: "o", 0xF4: "o", 0xF5: "o", 0xF6: "o",
	0xD9: "u", 0xDA: "u", 0xDB: "u", 0xDC: "u", 0xF9: "u", 0xFA: "u", 0xFB: "u", 0xFC: "u",
	0xDD: "y", 0xFD: "y", 0xFF: "y",
	0x11E: "g", 0x11F: "g", 0x130: "i", 0x131: "i", 0x15E: "s", 0x15F: "s",
}

const URL_RE: String = "(?:https?://|www\\.)\\S+"
const DOMAIN_RE: String = "[a-zа-я0-9][a-zа-я0-9\\-]*\\.(?:ru|com|net|org|рф|su|me|io|gg|tv|cc|ly|app|xyz|info|online|site|by|ua|kz|pro|top|club|link|fun|store|shop|dev)(?![a-zа-я0-9])"

static var _regex: Dictionary = {}


# ------------------------------------------------------------------ СНАРУЖИ

## Чистый ли текст (ничего не пришлось бы заменить).
static func is_clean(raw: String) -> bool:
	return int(clean(raw, 200)["hits"]) == 0


## Годится ли имя (ник): чистое и по отдельности, и слитно («Су_ка», «х.у.й»).
static func name_ok(raw: String) -> bool:
	if not is_clean(raw):
		return false
	var low: String = _lower(tidy(raw, 200))
	var glued: String = ""
	for i in low.length():
		var u: int = low.unicode_at(i)
		if _is_letter(u) or _is_digit(u):
			glued += low[i]
	return _kind_of(glued, false) == Kind.NONE


## Привести в порядок без фильтра: невидимые и управляющие знаки — прочь, любые пробелы
## и переводы строки — один пробел, по краям пробелов нет, не длиннее max_len символов.
static func tidy(raw: String, max_len: int = MAX_LEN) -> String:
	var out: String = ""
	var gap: bool = false
	var n: int = mini(raw.length(), max_len * 4)
	for i in n:
		var u: int = raw.unicode_at(i)
		if _is_space(u):
			gap = out != ""
			continue
		if _is_hidden(u):
			continue
		if gap:
			out += " "
			gap = false
		out += raw[i]
		if out.length() >= max_len:
			break
	return out.strip_edges()


## Отфильтровать текст. Итог: {text — что можно показать, hits — сколько мест заменено,
## personal — среди них было личное (телефон, ссылка, мессенджер, вопрос про возраст)}.
static func clean(raw: String, max_len: int = MAX_LEN) -> Dictionary:
	var txt: String = tidy(raw, max_len)
	var res: Dictionary = {"text": txt, "hits": 0, "personal": false}
	if txt == "":
		return res
	var low: String = _lower(txt)
	if low.length() != txt.length():
		txt = low
	var spans: Array = []   # [начало, конец, вид]
	_contact_spans(low, spans)
	var toks: Array = _tokens(low)
	for t in toks:
		var k: int = _kind_of(String(t["s"]), false)
		if k != Kind.NONE:
			spans.append([int(t["a"]), int(t["b"]), k])
	_run_spans(toks, spans)
	_phrase_spans(toks, spans)
	_number_spans(toks, spans)
	return _apply(txt, spans, res)


## Замурлыкать фразу целиком: каждое слово — кошачьим звуком, «!» и «?» в конце остаются.
## Так слышен игрок, которого чат «замурлыкал» (ChatRules, docs/chat.md): видно, что он что-то
## сказал, а что именно — уже не важно. Смысл владельца: плохие слова не наказывают, а
## обезвреживают. Фраза собрана из тех же звуков, что ставит фильтр, — сама она его проходит;
## слов в ней не больше PURR_WORDS, так что длиннее MAX_LEN она не бывает.
static func purr(raw: String) -> String:
	var txt: String = tidy(raw)
	if txt == "":
		return ""
	var low: String = _lower(txt)      # «НЕ ИГРАЙ С НИМ» — тоже четыре слова
	var words: int = 0
	var inside: bool = false
	for i in low.length():
		var word: bool = _is_word(low.unicode_at(i))
		if word and not inside:
			words += 1
		inside = word
	var out: PackedStringArray = PackedStringArray()
	for k in clampi(words, 1, PURR_WORDS):       # «!!!» — тоже реплика: один звук
		out.append(mask_at(txt.length(), k))
	var last: String = txt.right(1)
	return " ".join(out) + (last if last == "!" or last == "?" else "")


## Сколько в тексте цифр (число словом — одна): хост копит их по игроку, чтобы номер
## телефона нельзя было передать по кусочку в нескольких сообщениях.
static func digits_in(raw: String) -> int:
	var low: String = _lower(tidy(raw, 200))
	var n: int = 0
	for i in low.length():
		if _is_digit(low.unicode_at(i)):
			n += 1
	for t in _tokens(low):
		if NUMBER_WORDS.has(String(t["s"])):
			n += 1
	return n


## Заменить все числа (цифрами и словами). Итог — как у clean().
static func mask_digits(raw: String, max_len: int = MAX_LEN) -> Dictionary:
	var txt: String = tidy(raw, max_len)
	var res: Dictionary = {"text": txt, "hits": 0, "personal": false}
	var low: String = _lower(txt)
	if low.length() != txt.length():
		txt = low
	var spans: Array = []
	for t in _tokens(low):
		var s: String = String(t["s"])
		if _digits_only(s) or NUMBER_WORDS.has(s):
			spans.append([int(t["a"]), int(t["b"]), Kind.PERSONAL])
	return _apply(txt, spans, res)


## Почему слова заменились: строка на каждое слово, которое фильтр узнал, —
## «слово → как прочитано: правило». Для разбора ложных срабатываний (docs/chat.md).
static func explain(raw: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for t in _tokens(_lower(tidy(raw, 200))):
		var hit: Array = _hit_of(String(t["s"]), false)
		if not hit.is_empty():
			out.append("%s → %s: %s" % [t["s"], hit[1], hit[2]])
	return out


# ------------------------------------------------------------------ ЗНАКИ

static func _lower(s: String) -> String:
	return _fold(s).to_lower().replace("ё", "е")


## Латиница с надстрочными знаками — простой латиницей (LAT_FOLD), длина та же.
static func _fold(s: String) -> String:
	var hit: bool = false
	for i in s.length():
		if LAT_FOLD.has(s.unicode_at(i)):
			hit = true
			break
	if not hit:
		return s
	var out: String = ""
	for i in s.length():
		var u: int = s.unicode_at(i)
		out += String(LAT_FOLD[u]) if LAT_FOLD.has(u) else s[i]
	return out


static func _is_space(u: int) -> bool:
	return u == 0x20 or (u >= 0x09 and u <= 0x0D) or u == 0xA0 or u == 0x1680 \
			or (u >= 0x2000 and u <= 0x200A) or u == 0x2028 or u == 0x2029 or u == 0x202F \
			or u == 0x205F or u == 0x3000


## Управляющие, невидимые и надстрочные знаки: ими разрывают слово, не меняя его вида.
static func _is_hidden(u: int) -> bool:
	return u < 0x20 or (u >= 0x7F and u <= 0x9F) or u == 0xAD or (u >= 0x300 and u <= 0x36F) \
			or (u >= 0x483 and u <= 0x489) or (u >= 0x200B and u <= 0x200F) \
			or (u >= 0x202A and u <= 0x202E) or (u >= 0x2060 and u <= 0x206F) \
			or (u >= 0xFE00 and u <= 0xFE0F) or u == 0xFEFF or (u >= 0xE0000 and u <= 0xE0FFF)


static func _is_cyr(u: int) -> bool:
	return (u >= 0x430 and u <= 0x44F) or u == 0x451 or CYR_EXTRA.has(u)


static func _is_lat(u: int) -> bool:
	return u >= 0x61 and u <= 0x7A


static func _is_letter(u: int) -> bool:
	return _is_cyr(u) or _is_lat(u)


static func _is_digit(u: int) -> bool:
	return u >= 0x30 and u <= 0x39


## Знак слова: буква, цифра и значки, которыми заменяют буквы.
static func _is_word(u: int) -> bool:
	return _is_letter(u) or _is_digit(u) or u == 0x2A or u == 0x40 or u == 0x24


static func _digits_only(s: String) -> bool:
	if s == "":
		return false
	for i in s.length():
		if not _is_digit(s.unicode_at(i)):
			return false
	return true


static func _letters(s: String) -> int:
	var n: int = 0
	for i in s.length():
		if _is_letter(s.unicode_at(i)):
			n += 1
	return n


## Слова текста: [{a — начало, b — конец (не включая), s — слово}]. Восклицательный
## знак между буквами — буква («п!зда»), в конце слова — знак.
static func _tokens(low: String) -> Array:
	var out: Array = []
	var a: int = -1
	var n: int = low.length()
	for i in n + 1:
		var inside: bool = i < n and _is_word(low.unicode_at(i))
		if i > 0 and i < n - 1 and low.unicode_at(i) == 0x21:
			inside = _is_letter(low.unicode_at(i - 1)) and _is_letter(low.unicode_at(i + 1))
		if inside and a < 0:
			a = i
		elif not inside and a >= 0:
			out.append({"a": a, "b": i, "s": low.substr(a, i - a)})
			a = -1
	return out


# ------------------------------------------------------------------ ОДНО СЛОВО

## Вид слова. strict — слово склеено из обрывков («х у й»): считается только то, что
## совпало целиком или с начала, а не корень в середине.
static func _kind_of(s: String, strict: bool) -> int:
	var hit: Array = _hit_of(s, strict)
	return Kind.NONE if hit.is_empty() else int(hit[0])


## Что сработало на слове: [вид, прочтение слова, правило] или [] — ничего.
static func _hit_of(s: String, strict: bool) -> Array:
	if s.contains("@"):
		return [Kind.PERSONAL, s, "знак @"]
	if _star_inside(s):
		return [Kind.RUDE, s, "звёздочка внутри слова"]
	s = s.replace("*", "")
	if _letters(s) < 2:
		return []
	var has_cyr: bool = false
	var has_lat: bool = false
	for i in s.length():
		var u: int = s.unicode_at(i)
		has_cyr = has_cyr or _is_cyr(u)
		has_lat = has_lat or _is_lat(u)
	# Слово целиком латиницей: сначала английские списки; русские личные слова к нему не
	# примеряем («families» читалось бы как «фамилия», «bk» — как «вк»).
	var latin_only: bool = has_lat and not has_cyr
	if latin_only:
		for f in _en_forms(s):
			var he: Array = _en_hit(f, strict)
			if not he.is_empty():
				return he
		if EN_SAFE.has(s):
			return []
	for f in _ru_forms(s, has_lat, latin_only):
		var hr: Array = _ru_hit(f, strict, not latin_only)
		if not hr.is_empty():
			return hr
	return []


## Звёздочка между буквами: «с*ка», «п***ц». По краям (*машет лапой*) — не считается.
static func _star_inside(s: String) -> bool:
	var first: int = s.find("*")
	if first < 0:
		return false
	var before: bool = false
	for i in first:
		before = before or _is_letter(s.unicode_at(i))
	if not before:
		return false
	for i in range(s.rfind("*") + 1, s.length()):
		if _is_letter(s.unicode_at(i)):
			return true
	return false


static func _collapse(s: String) -> String:
	var out: String = ""
	for i in s.length():
		if i == 0 or s[i] != s[i - 1]:
			out += s[i]
	return out


static func _push(list: PackedStringArray, s: String) -> void:
	if s.length() >= 2 and not list.has(s):
		list.append(s)


## Русские прочтения слова: буквы-двойники по виду и по звуку, без повторов букв.
## Слово целиком латиницей читается «по виду», только если каждая его буква похожа на
## русскую («cyka», «xyu»): иначе «scale» читалось бы как «ссале».
static func _ru_forms(s: String, has_lat: bool, latin_only: bool) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for base in [s, _collapse(s)]:
		if not latin_only or _all_look_alike(base):
			var seen: String = _by_look(base)
			_push(out, seen)
			_push(out, _collapse(seen))
		if has_lat:
			var heard: String = _by_sound(base)
			_push(out, heard)
			_push(out, _collapse(heard))
	return out


static func _all_look_alike(s: String) -> bool:
	for i in s.length():
		if _is_lat(s.unicode_at(i)) and not VISUAL.has(s[i]):
			return false
	return true


static func _by_look(s: String) -> String:
	var out: String = ""
	for i in s.length():
		var ch: String = s[i]
		var u: int = s.unicode_at(i)
		if CYR_EXTRA.has(u):
			out += String(CYR_EXTRA[u])
		elif _is_lat(u):
			out += String(VISUAL.get(ch, SOUND.get(ch, ch)))
		else:
			out += String(DIGIT_RU.get(ch, ch))
	return out


static func _by_sound(s: String) -> String:
	var out: String = ""
	var i: int = 0
	while i < s.length():
		var ch: String = s[i]
		var u: int = s.unicode_at(i)
		if not _is_lat(u):
			out += String(CYR_EXTRA[u]) if CYR_EXTRA.has(u) else String(DIGIT_RU.get(ch, ch))
			i += 1
			continue
		var took: bool = false
		for size in [4, 3, 2]:
			var chunk: String = s.substr(i, size)
			if chunk.length() == size and SOUND_PAIRS.has(chunk):
				out += String(SOUND_PAIRS[chunk])
				i += size
				took = true
				break
		if took:
			continue
		if ch == "y":
			var after_vowel: bool = i == 0 or VOWELS.contains(s[i - 1])
			out += "й" if after_vowel else "ы"
		else:
			out += String(SOUND.get(ch, ch))
		i += 1
	return out


static func _en_forms(s: String) -> PackedStringArray:
	var plain: String = ""
	for i in s.length():
		plain += String(DIGIT_EN.get(s[i], s[i]))
	var out: PackedStringArray = PackedStringArray()
	_push(out, plain)
	_push(out, _collapse(plain))
	return out


static func _excepted(f: String, exceptions: Array) -> bool:
	for e in exceptions:
		if f.contains(String(e)):
			return true
	return false


## personal — примерять и личные слова (мессенджеры, пароль, адрес).
static func _ru_hit(f: String, strict: bool, personal: bool) -> Array:
	if RU_WORD.has(f):
		return [Kind.RUDE, f, "слово «%s»" % f]
	if personal and RU_PERSONAL_WORD.has(f):
		return [Kind.PERSONAL, f, "личное слово «%s»" % f]
	if not strict:
		for root in RU_ANY:
			if f.contains(String(root)) and not _excepted(f, RU_ANY[root]):
				return [Kind.RUDE, f, "корень «%s»" % root]
	for head in RU_HEAD:
		if f.begins_with(String(head)) and not _excepted(f, RU_HEAD[head]):
			return [Kind.RUDE, f, "начало «%s»" % head]
	if personal:
		for head in RU_PERSONAL_HEAD:
			if f.begins_with(head):
				return [Kind.PERSONAL, f, "личное начало «%s»" % head]
	for c in _unprefixed(f):
		for stem in RU_START:
			if c.begins_with(String(stem)) and not _excepted(f, RU_START[stem]):
				return [Kind.RUDE, f, "начало после приставки «%s»" % stem]
		if strict:
			for root in RU_ANY:
				if c.begins_with(String(root)) and not _excepted(f, RU_ANY[root]):
					return [Kind.RUDE, f, "корень «%s» с начала" % root]
	return []


## Слово и его остатки без приставок (не больше двух, остаток не короче двух букв).
static func _unprefixed(f: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray([f])
	var level: PackedStringArray = PackedStringArray([f])
	for depth in 2:
		var next: PackedStringArray = PackedStringArray()
		for w in level:
			for p in RU_PREFIX:
				if w.length() >= p.length() + 2 and w.begins_with(p):
					var rest: String = w.substr(p.length())
					if not out.has(rest):
						out.append(rest)
						next.append(rest)
		level = next
	return out


static func _en_hit(f: String, strict: bool) -> Array:
	if EN_WORD.has(f):
		return [Kind.RUDE, f, "слово «%s»" % f]
	if EN_PERSONAL_WORD.has(f):
		return [Kind.PERSONAL, f, "личное слово «%s»" % f]
	for root in EN_ANY:
		var r: String = String(root)
		if (f.begins_with(r) if strict else f.contains(r)) and not _excepted(f, EN_ANY[root]):
			return [Kind.RUDE, f, "корень «%s»" % r]
	for head in EN_HEAD:
		if f.begins_with(head):
			return [Kind.RUDE, f, "начало «%s»" % head]
	for root in EN_PERSONAL_ANY:
		if f.begins_with(root) if strict else f.contains(root):
			return [Kind.PERSONAL, f, "личный корень «%s»" % root]
	return []


# ------------------------------------------------------------------ НЕСКОЛЬКО СЛОВ

## Слово по буквам и слогам: «х у й», «с.у.к.а», «на ху й». Обрывки не длиннее двух
## букв, между ними — не больше трёх знаков. Склейка проверяется строго (_kind_of).
static func _run_spans(toks: Array, spans: Array) -> void:
	for i in toks.size():
		if not _is_scrap(toks[i]):
			continue
		var glued: String = String(toks[i]["s"])
		var j: int = i + 1
		while j < toks.size() and j - i < 8 and _is_scrap(toks[j]) \
				and int(toks[j]["a"]) - int(toks[j - 1]["b"]) <= 3:
			glued += String(toks[j]["s"])
			var k: int = _kind_of(glued, true)
			if k != Kind.NONE:
				spans.append([int(toks[i]["a"]), int(toks[j]["b"]), k])
			j += 1


static func _is_scrap(t: Dictionary) -> bool:
	var s: String = String(t["s"])
	return s.length() <= 2 and _letters(s) == s.length()


static func _phrase_spans(toks: Array, spans: Array) -> void:
	for pair in [[PHRASES_PERSONAL, Kind.PERSONAL], [PHRASES_RUDE, Kind.RUDE]]:
		for phrase in pair[0]:
			var words: Array = phrase
			for i in toks.size():
				var end: int = _phrase_end(toks, i, words)
				if end >= 0:
					spans.append([int(toks[i]["a"]), int(toks[end]["b"]), int(pair[1])])


## Номер последнего слова фразы, начатой со слова i, или −1.
static func _phrase_end(toks: Array, i: int, words: Array) -> int:
	var at: int = i
	for w in words:
		var want: String = String(w)
		if want == "$":
			return at - 1 if at >= toks.size() else -1
		if at >= toks.size():
			return -1
		var have: String = String(toks[at]["s"])
		if want == "#":
			if not (_digits_only(have) or NUMBER_WORDS.has(have)):
				return -1
		elif want.ends_with("*"):
			if not have.begins_with(want.trim_suffix("*")):
				return -1
		elif have != want:
			return -1
		at += 1
	return at - 1


## Числа подряд словами или по одной: «восемь девять один шесть …».
static func _number_spans(toks: Array, spans: Array) -> void:
	var i: int = 0
	while i < toks.size():
		var j: int = i
		while j < toks.size() and (NUMBER_WORDS.has(String(toks[j]["s"])) or _digits_only(String(toks[j]["s"]))):
			j += 1
		if j - i >= NUMBER_RUN:
			spans.append([int(toks[i]["a"]), int(toks[j - 1]["b"]), Kind.PERSONAL])
		i = maxi(j, i + 1)


## Ссылки, адреса сайтов и телефоны — по всему тексту.
static func _contact_spans(low: String, spans: Array) -> void:
	var digits: String = "[0-9]{%d,}|\\+?[0-9](?:[ \\-().]{0,2}[0-9]){%d,}" % [DIGITS_SOLID, DIGITS_SPACED - 1]
	for pattern in [URL_RE, DOMAIN_RE, digits]:
		for m in _re(pattern).search_all(low):
			spans.append([m.get_start(), m.get_end(), Kind.PERSONAL])


static func _re(pattern: String) -> RegEx:
	if not _regex.has(pattern):
		_regex[pattern] = RegEx.create_from_string(pattern)
	return _regex[pattern]


# ------------------------------------------------------------------ ЗАМЕНА

## Какой кошачий звук встанет вместо куска номер hit (с нуля) в сообщении длиной len.
static func mask_at(len: int, hit: int) -> String:
	return MASKS[posmod(len + hit, MASKS.size())]


## Заменить найденные куски на звуки MASKS (пересекающиеся — одной заменой).
static func _apply(txt: String, spans: Array, res: Dictionary) -> Dictionary:
	if spans.is_empty():
		return res
	spans.sort_custom(func(x: Array, y: Array) -> bool: return int(x[0]) < int(y[0]))
	var out: String = ""
	var at: int = 0
	var hits: int = 0
	var end: int = -1
	for sp in spans:
		if int(sp[2]) == Kind.PERSONAL:
			res["personal"] = true
		if int(sp[0]) < end:
			if int(sp[1]) > end:
				end = int(sp[1])
				at = end
			continue
		out += txt.substr(at, int(sp[0]) - at) + mask_at(txt.length(), hits)
		end = int(sp[1])
		at = end
		hits += 1
	out += txt.substr(at)
	res["text"] = out
	res["hits"] = hits
	return res

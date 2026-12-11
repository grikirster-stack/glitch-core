class_name CatRetell
extends RefCounted
## Пересказ по-кошачьи (docs/adr/0014-kids-safety.md, § 3.11).
##
## Цензор — служба с моделью — про грубую реплику, в которой есть дело, присылает не только
## «плохая», но и пересказ: «отвали от моего дома» → «отойди от моего дома, мяу». Обида ушла,
## дело осталось. Здесь — проверка этого пересказа: модель не должна сказать за ребёнка ничего
## своего. Проба со свободным пересказом превращала «уходи отсюда» в «пожалуйста, не уходи».
##
## Пересказ годится, когда:
##   * реплика грубая (rude). Травлю не пересказывают: в «уходи от нас» и «ломай его домик»
##     обидно само дело, а не слово, — на замере пересказ оставлял его как есть. Расспросы о
##     личном, уговор уйти из игры, угрозу и неприличное не пересказывают никогда;
##   * он получается из реплики вычёркиванием: слова стоят в прежнем порядке, новых нет.
##     Добавить можно только кошачьи звуки и мягкие слова SOFT;
##   * отрицание на месте. «Не» и «ни» держатся своего слова: «не трогай» не станет «трогай».
##     Вычеркнуть отрицание — «не …», «ни …», «нет», «нету», «нельзя» — можно только вместе с
##     соседними словами: «не надо ломать» не станет «ломать», «руды тут нет» — «руды тут»;
##   * от реплики что-то осталось и что-то из неё убрано;
##   * он проходит фильтр слов и не длиннее сообщения чата.
## В конце — кошачий звук: по нему видно, что реплику пересказал кот-цензор. Не годится —
## реплика звучит мурчанием целиком, как раньше.
##
## Те же правила — у службы (tools/server/moderator.py, retell); общая таблица случаев —
## tools/server/retell_cases.json, её читают проверки обеих сторон. От автозагрузок не зависит.

## Что пересказывают: остальное — только мурчанием.
const CATEGORIES: PackedStringArray = ["rude"]
## Мягкие слова взамен грубых: других новых слов в пересказе быть не может.
# i18n: нет
const SOFT: PackedStringArray = ["отойди", "тише", "хватит"]
## Частицы: стоят перед своим словом и в сверке склеены с ним.
# i18n: нет
const NEGATIONS: PackedStringArray = ["не", "ни"]
## Отрицания-слова: стоят сами по себе.
# i18n: нет
const HOLD: PackedStringArray = ["нет", "нету", "нельзя"]
const TAIL: String = ", мяу"   # i18n: нет — кошачий звук, как у фильтра
const EDGE: String = " ,.!?-—:;"
## Знак между словами делит реплику на куски. Дефис — тоже, если он не внутри слова («из-за»).
const BREAKS: String = ",.!?;:—"


## Пересказ say реплики line в том виде, в каком его увидят игроки; "" — не годится.
static func fix(line: String, say: String, category: String) -> String:
	if not CATEGORIES.has(category):
		return ""
	# Пробелы, табуляции и переводы строк — один пробел; знаки и пробелы по краям — прочь.
	var flat: String = say.replace("\t", " ").replace("\n", " ").replace("\r", " ")
	var text: String = _strip(" ".join(flat.split(" ", false)))
	if text == "" or not _allowed(text):
		return ""
	var was: PackedStringArray = words(line)
	var now: PackedStringArray = words(text)
	if now.is_empty():
		return ""
	# Смысл не перевернуть: слова, которого ребёнок не говорил, в пересказе нет; «не трогай»
	# не станет «трогай», «трогай» — «не трогай», а «дай кирку, дам руду» — «дай руду, дам кирку».
	var kept: PackedStringArray = PackedStringArray()
	for piece in pieces(text):
		var said: String = piece[0]
		if not ChatFilter.MASKS.has(said) and not SOFT.has(said):
			kept.append(said)
	if not _fits(pieces(line), kept):
		return ""
	# От реплики осталось дело: хотя бы одно её слово длиннее предлога.
	var stayed: bool = false
	for w in now:
		if was.has(w) and not ChatFilter.MASKS.has(w) and not NEGATIONS.has(w) and w.length() >= 3:
			stayed = true
	if not stayed:
		return ""
	# Что-то убрано — или убирать было нечего: обидное слово фильтр уже заменил на «мяу».
	var dropped: bool = false
	var masked: bool = false
	for w in was:
		if not now.has(w):
			dropped = true
		if ChatFilter.MASKS.has(w):
			masked = true
	if not dropped and not masked:
		return ""
	if not ChatFilter.MASKS.has(now[now.size() - 1]):
		text += TAIL
	if text.length() > ChatFilter.MAX_LEN or not ChatFilter.is_clean(text):
		return ""
	return text


## Слова для сверки: строчные, «ё» — как «е»; слово — буквы и цифры подряд.
static func words(text: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var low: String = _low(text)
	var word: String = ""
	for i in low.length():
		if _word_char(low.unicode_at(i)):
			word += low[i]
		elif word != "":
			out.append(word)
			word = ""
	if word != "":
		out.append(word)
	return out


## Куски реплики для сверки: [слова, отрицание, с нового куска]. «Не» и «ни» склеены со словом,
## перед которым стоят: «не трогай» — один кусок, и «трогай» ему не равен. Знак препинания
## между словами начинает новый кусок: через него соседей нет.
static func pieces(text: String) -> Array:
	var out: Array = []
	var low: String = _low(text)
	var n: int = low.length()
	var word: String = ""
	var held: PackedStringArray = PackedStringArray()   # частицы, которые ждут своего слова
	var held_fresh: bool = false
	var fresh: bool = true
	for i in n + 1:
		if i < n and _word_char(low.unicode_at(i)):
			word += low[i]
			continue
		if word != "":
			if NEGATIONS.has(word):
				if held.is_empty():
					held_fresh = fresh
				held.append(word)
			elif not held.is_empty():
				held.append(word)
				out.append([" ".join(held), true, held_fresh])
				held = PackedStringArray()
			else:
				out.append([word, HOLD.has(word), fresh])
			fresh = false
			word = ""
		if i < n and _breaks(low, i):
			if not held.is_empty():
				out.append([" ".join(held), true, held_fresh])
				held = PackedStringArray()
			fresh = true
	if not held.is_empty():
		out.append([" ".join(held), true, held_fresh])
	return out


## Получается ли kept из реплики одним вычёркиванием: куски идут в прежнем порядке, и ни одно
## отрицание не вычеркнуто отдельно от соседей по куску. Слово в реплике может стоять дважды —
## перебираем, какое из них осталось. Состояние — число: сколько кусков пересказа уже нашлось
## (старшие биты), остался ли сосед слева (1) и надо ли вычеркнуть следующий (2).
static func _fits(line: Array, kept: PackedStringArray) -> bool:
	var states: Dictionary = {0: true}
	for piece in line:
		var said: String = piece[0]
		var denies: bool = piece[1]
		var fresh: bool = piece[2]
		var after: Dictionary = {}
		for state: int in states:
			var done: int = state >> 2
			var left_kept: bool = (state & 1) != 0 and not fresh
			var must_drop: bool = (state & 2) != 0 and not fresh
			if not must_drop and done < kept.size() and kept[done] == said:
				after[((done + 1) << 2) | 1] = true
			if not (denies and left_kept):
				after[(done << 2) | (2 if denies else 0)] = true
		states = after
	for state: int in states:
		if (state >> 2) == kept.size():
			return true
	return false


static func _low(text: String) -> String:
	return text.to_lower().replace("ё", "е")   # i18n: нет


static func _word_char(u: int) -> bool:
	return (u >= 0x30 and u <= 0x39) or (u >= 0x61 and u <= 0x7A) or (u >= 0x430 and u <= 0x44F)


## Знак на месте i делит реплику на куски.
static func _breaks(low: String, i: int) -> bool:
	if BREAKS.find(low[i]) >= 0:
		return true
	if low[i] != "-":
		return false
	var inside: bool = i > 0 and i + 1 < low.length() \
			and _word_char(low.unicode_at(i - 1)) and _word_char(low.unicode_at(i + 1))
	return not inside


## В пересказе — только буквы, цифры, пробел и знаки письма.
static func _allowed(text: String) -> bool:
	var low: String = _low(text)
	for i in low.length():
		if not _word_char(low.unicode_at(i)) and EDGE.find(low[i]) < 0:
			return false
	return true


## Без знаков и пробелов по краям.
static func _strip(text: String) -> String:
	var a: int = 0
	var b: int = text.length()
	while a < b and EDGE.find(text[a]) >= 0:
		a += 1
	while b > a and EDGE.find(text[b - 1]) >= 0:
		b -= 1
	return text.substr(a, b - a)

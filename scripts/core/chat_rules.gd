class_name ChatRules
extends RefCounted
## Правила чата по сети (docs/chat.md) без узлов и автозагрузок: режимы, готовые фразы
## и решение хоста по каждому сообщению. Узел чата — scripts/net/net_chat.gd, фильтр
## слов — scripts/core/chat_filter.gd.
##
## Два способа говорить:
##   * готовая фраза — по сети идёт её номер, чужих слов в ней быть не может;
##   * свой текст — проходит фильтр ChatFilter на хосте и ещё раз у каждого получателя.
##
## Режим игры (Mode) задаёт хозяин: выделенному серверу — флаг --chat=off|phrases|text
## (по умолчанию text: свой текст, который хост пропускает через фильтр слов; общему
## серверу, куда может зайти кто угодно, — --chat=phrases), игре из меню — настройка
## «Чат» в настройках игры (по умолчанию тоже text). Та же настройка
## на своём устройстве режет чат лично для игрока: он видит и пишет не больше, чем
## разрешают и сервер, и его настройка.
##
## Хост — единственный, кто решает (judge): режим, частота, повтор, фильтр, «штрафы».
## Клиент ничего не показывает сам — только то, что вернул хост.

## Режим чата. Число идёт по сети в welcome — только дописывать в конец.
enum Mode { OFF, PHRASES, TEXT }
const MODE_KEYS: PackedStringArray = ["off", "phrases", "text"]
const MODE_LABELS: PackedStringArray = ["выключен", "только готовые фразы", "фразы и свой текст"]   # i18n: таблица

## Готовые фразы. По сети идёт номер — только дописывать в конец. Слова — ключи: каждый
## видит фразу на своём языке (переводит показ — NetChat._show, окно чата).
# i18n: таблица
# TRANSLATORS: готовая фраза чата детской игры — коротко, как на кнопке
const PHRASES: PackedStringArray = [
	"Привет!", "Пока!", "Спасибо!", "Да", "Нет", "Иди сюда!", "Я тут!", "Где ты?",
	"Помоги!", "Тени идут!", "Давай строить!", "Пойдём копать!", "Я нашёл руду!",
	"Нужна еда", "Молодец!", "Мяу!",
]

## Частота: в запасе BURST сообщений, одно возвращается раз в REFILL_SEC секунд.
const BURST: int = 3
const REFILL_SEC: float = 2.0
## То же самое сообщение второй раз — не раньше, с.
const REPEAT_SEC: float = 6.0
## Сообщений с запрещённым за STRIKE_WINDOW секунд — и игрок «замурлыкан» на PURR_SEC секунд:
## свой текст у него слышен только мурчанием (ChatFilter.purr), готовые фразы — как обычно.
## Решение владельца (декабрь 2026): плохие слова не наказывают, а обезвреживают — раньше на
## эти пять минут свой текст отключался совсем.
const STRIKES: int = 4
const STRIKE_WINDOW: float = 300.0
const PURR_SEC: float = 300.0
## Цифр от одного игрока за DIGIT_WINDOW секунд — дальше числа заменяются: номер
## телефона по кусочку в нескольких сообщениях не передать.
const DIGIT_WINDOW: float = 45.0
const DIGIT_LIMIT: int = 10

# Отказы и замечания хоста — ключи: строку целиком переводит игра получателя (Game.notify).
const NOTE_OFF: String = "Чат в этой игре выключен"   # i18n: таблица
const NOTE_PHRASES_ONLY: String = "Здесь говорят только готовыми фразами"   # i18n: таблица
const NOTE_FAST: String = "Не так быстро — подожди пару секунд"   # i18n: таблица
const NOTE_REPEAT: String = "Это уже было в чате — подожди немного"   # i18n: таблица
const NOTE_RUDE: String = "Грубые слова в чате превращаются в «мяу» и «мур»"   # i18n: таблица
const NOTE_PERSONAL: String = "Не пиши в чате телефон, адрес и соцсети — это небезопасно"   # i18n: таблица
# Про замурлыкивание: строки без подстановок — их целиком переводит игра получателя
# (docs/adr/0013-localization.md). «Пять минут» — это PURR_SEC: сверяет tools/net_test.gd.
const NOTE_PURR_START: String = "Слишком много запрещённых слов. Пять минут твои слова будут мурчанием"   # i18n: таблица
const NOTE_PURRED: String = "Сейчас твои слова слышны мурчанием. Готовые фразы — как обычно"   # i18n: таблица

## Жалоба на игрока (docs/adr/0014-kids-safety.md, слой 5). Номер причины идёт по сети в кадре
## CHAT.REPORT — только дописывать в конец.
enum Report { RUDE, PERSONAL, SCARE, OTHER }
const REPORT_KEYS: PackedStringArray = ["rude", "personal", "scare", "other"]
const REPORT_LABELS: PackedStringArray = ["Грубит", "Выспрашивает про меня", "Пугает", "Другое"]   # i18n: таблица
## Жалоб от одного игрока: в запасе REPORT_BURST, одна возвращается раз в REPORT_REFILL_SEC
## секунд. На того же игрока второй раз — не раньше чем через REPORT_SAME_SEC: первая жалоба
## уже записана.
const REPORT_BURST: int = 3
const REPORT_REFILL_SEC: float = 120.0
const REPORT_SAME_SEC: float = 300.0
const NOTE_REPORTED: String = "Спасибо, что сказал. Мы посмотрим"   # i18n: таблица
const NOTE_REPORT_FAST: String = "Жалоб слишком много. Подожди немного"   # i18n: таблица


## Режим по слову флага или настройки; −1 — не режим.
static func parse_mode(s: String) -> int:
	return MODE_KEYS.find(s.strip_edges().to_lower())


static func mode_key(mode: int) -> String:
	return MODE_KEYS[clampi(mode, 0, MODE_KEYS.size() - 1)]


## Название режима на языке игрока (настройка «Чат по сети»).
static func mode_label(mode: int) -> String:
	return Tr.s(MODE_LABELS[clampi(mode, 0, MODE_LABELS.size() - 1)])


## Режим чата игры, которую поднимает этот процесс: флаг --chat= важнее всего; без него
## выделенному серверу — фразы и свой текст с фильтром (так решил владелец: детям тесно
## в шестнадцати фразах; раньше было «только фразы»), игре из меню — настройка хозяина.
static func mode_for_host(args: PackedStringArray, dedicated: bool, own_setting: int) -> int:
	for a in args:
		if a.begins_with("--chat="):
			var m: int = parse_mode(a.substr(7))
			if m >= 0:
				return m
	if dedicated:
		return Mode.TEXT
	return clampi(own_setting, Mode.OFF, Mode.TEXT)


## Что игроку можно на самом деле: не больше, чем разрешают сервер и его настройка.
static func effective(server_mode: int, own_setting: int) -> int:
	return clampi(mini(server_mode, own_setting), Mode.OFF, Mode.TEXT)


## Память хоста об одном игроке.
static func new_sender() -> Dictionary:
	return {"tokens": float(BURST), "t": -1.0, "last": "", "last_t": -1.0e9,
			"strikes": [], "purr_until": 0.0, "digits": [],
			"reports": float(REPORT_BURST), "report_t": -1.0, "reported": {}}


## Причина жалобы словом для журнала и файла ("" — такой причины нет).
static func report_key(reason: int) -> String:
	return REPORT_KEYS[reason] if reason >= 0 and reason < REPORT_KEYS.size() else ""


## Решение хоста по жалобе игрока. st — память о том, кто жалуется, now — часы, с; on — на
## кого (ключ игрока). Итог: {ok — жалоба принята, fresh — её надо записать (false — на этого
## игрока он только что жаловался: записана первая), note — что сказать тому, кто жалуется}.
static func report(st: Dictionary, now: float, on: String) -> Dictionary:
	var seen: Dictionary = st["reported"]
	for key in seen.keys():
		if now - float(seen[key]) >= REPORT_SAME_SEC:
			seen.erase(key)
	if seen.has(on):
		return {"ok": true, "fresh": false, "note": NOTE_REPORTED}
	var have: float = float(st["reports"])
	if float(st["report_t"]) >= 0.0:
		have = minf(float(REPORT_BURST), have + maxf(0.0, now - float(st["report_t"])) / REPORT_REFILL_SEC)
	st["report_t"] = now
	if have < 1.0:
		st["reports"] = have
		return {"ok": false, "fresh": false, "note": NOTE_REPORT_FAST}
	st["reports"] = have - 1.0
	seen[on] = now
	return {"ok": true, "fresh": true, "note": NOTE_REPORTED}


## Замурлыкать игрока до времени until (часы хоста, с): так решил модератор (ChatWatch).
## Срок только растёт.
static func purr(st: Dictionary, until: float) -> void:
	st["purr_until"] = maxf(float(st.get("purr_until", 0.0)), until)


## Решение хоста по сообщению игрока. st — его память (new_sender), now — часы, с;
## text_kind — свой текст (иначе фраза номер phrase).
## Итог: {ok, why — что сказать отправителю при отказе ("" — молча), text — что показать
## всем (у фразы — сама фраза), phrase, hits, personal, note — замечание отправителю,
## когда сообщение прошло, но в нём что-то заменили, purred — игрок замурлыкан: вместо его
## слов всем идёт мурчание}.
static func judge(st: Dictionary, now: float, mode: int, text_kind: bool, phrase: int, text: String) -> Dictionary:
	var res: Dictionary = {"ok": false, "why": "", "text": "", "phrase": phrase, "hits": 0,
			"personal": false, "note": "", "purred": false}
	if mode <= Mode.OFF:
		res["why"] = NOTE_OFF
		return res
	if text_kind and mode < Mode.TEXT:
		res["why"] = NOTE_PHRASES_ONLY
		return res
	if not text_kind and (phrase < 0 or phrase >= PHRASES.size()):
		return res
	if not _take(st, now):
		res["why"] = NOTE_FAST
		return res
	var key: String = "#%d" % phrase
	if text_kind:
		var r: Dictionary = ChatFilter.clean(text)
		if _digits_over(st, now, ChatFilter.digits_in(String(r["text"]))):
			var hits_before: int = int(r["hits"])
			var personal_before: bool = bool(r["personal"])
			r = ChatFilter.mask_digits(String(r["text"]))
			r["hits"] = int(r["hits"]) + hits_before
			r["personal"] = bool(r["personal"]) or personal_before
		if String(r["text"]) == "":
			return res
		res["text"] = String(r["text"])
		res["hits"] = int(r["hits"])
		res["personal"] = bool(r["personal"])
		if now < float(st["purr_until"]):
			# Замурлыкан: что бы он ни написал, всем слышно мурчание — и ему самому тоже.
			res["text"] = ChatFilter.purr(String(r["text"]))
			res["purred"] = true
			res["hits"] = 0
			res["personal"] = false
			res["note"] = NOTE_PURRED
		elif int(r["hits"]) > 0:
			res["note"] = NOTE_PERSONAL if bool(r["personal"]) else NOTE_RUDE
			if _strike(st, now):
				res["note"] = NOTE_PURR_START
		key = String(r["text"]).to_lower()
	else:
		res["text"] = PHRASES[phrase]
	if key == String(st["last"]) and now - float(st["last_t"]) < REPEAT_SEC:
		res["why"] = NOTE_REPEAT
		res["note"] = ""
		return res
	st["last"] = key
	st["last_t"] = now
	res["ok"] = true
	return res


## Взять одно сообщение из запаса (запас растёт со временем до BURST).
static func _take(st: Dictionary, now: float) -> bool:
	var last: float = float(st["t"])
	var have: float = float(st["tokens"])
	if last >= 0.0:
		have = minf(float(BURST), have + maxf(0.0, now - last) / REFILL_SEC)
	st["t"] = now
	if have < 1.0:
		st["tokens"] = have
		return false
	st["tokens"] = have - 1.0
	return true


## Реплику игрока замурлыкал цензор (NetChat): она идёт в тот же счёт, что и сообщения со
## словами из списков. true — их набралось STRIKES за STRIKE_WINDOW, игрок замурлыкан.
static func strike(st: Dictionary, now: float) -> bool:
	return _strike(st, now)


## Сообщение с запрещённым: true — их набралось STRIKES за STRIKE_WINDOW, игрок замурлыкан.
static func _strike(st: Dictionary, now: float) -> bool:
	var list: Array = st["strikes"]
	list.append(now)
	while not list.is_empty() and now - float(list[0]) > STRIKE_WINDOW:
		list.remove_at(0)
	if list.size() < STRIKES:
		return false
	list.clear()
	st["purr_until"] = maxf(float(st["purr_until"]), now + PURR_SEC)
	return true


## Учесть цифры сообщения: true — за DIGIT_WINDOW их набралось DIGIT_LIMIT и больше.
static func _digits_over(st: Dictionary, now: float, n: int) -> bool:
	var list: Array = st["digits"]
	while not list.is_empty() and now - float(list[0][0]) > DIGIT_WINDOW:
		list.remove_at(0)
	if n <= 0:
		return false
	list.append([now, n])
	var total: int = 0
	for e in list:
		total += int(e[1])
	return total >= DIGIT_LIMIT

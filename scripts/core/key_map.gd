class_name KeyMap
extends RefCounted
## Переназначение клавиш (доступность, docs/adr/0031-key-remap.md): на ПК любое действие из
## ACTIONS можно повесить на другую клавишу. Код игры по-прежнему спрашивает клавиши по смыслу —
## KEY_E, KEY_A, KEY_I (Player._key, UI._input): это логические клавиши, они же едут по сети битами
## (NetCodec.KEY_BITS). Здесь только перевод: какая физическая клавиша сейчас значит KEY_E
## (physical) и какую логическую значит нажатая (logical).
##
## Правила:
##   * у действия одна своя клавиша; стрелки, Tab и Enter остаются запасными и не переназначаются;
##   * занять можно букву, пробел или Shift (ASSIGNABLE). Esc, Enter, Tab, цифры хотбара, F5/F9,
##     стрелки и Ctrl — нет: на них держатся пауза, окна, хотбар и колесо;
##   * клавиша уже у другого действия — они меняются местами: все действия остаются на клавишах;
##   * клавиша, с которой действие ушло и которую никто не занял, молчит (logical → 0).
##
## Хранится в профиле устройства — [access] keys: {id действия: код клавиши}, только изменённые.
## Телефон клавиш не видит: кнопки и джойстик дают логические клавиши сами (TouchControls).
## От автозагрузок не зависит.

## Действия, которые можно переназначить: id — ключ в профиле, CODES — логическая клавиша, NAMES —
## что она делает (строка экрана «Клавиши»). Порядок — как в справке «Управление».
const IDS: Array[String] = ["left", "right", "up", "down", "jump", "run", "use", "take", "pulse", "rocket",
		"rollcall", "bag", "journal", "schemes", "skills", "gift", "chat"]
const CODES: Array[int] = [KEY_A, KEY_D, KEY_W, KEY_S, KEY_SPACE, KEY_SHIFT, KEY_E, KEY_X, KEY_Q, KEY_F,
		KEY_G, KEY_I, KEY_J, KEY_N, KEY_K, KEY_P, KEY_T]
# i18n: таблица
const NAMES: Array[String] = [
	"Идти влево",
	"Идти вправо",
	"Вверх: прыжок, лиана",
	"Вниз: слезть, сесть",
	"Прыжок",
	"Бежать",
	"Действие рядом",
	"Забрать постройку",
	"Импульс",
	"Ракета",
	"Перекличка",
	"Рюкзак",
	"Журнал",
	"Тетрадь схем",
	"Навыки котика",
	"Подарок рассвета",
	"Чат по сети",
]
## Подписи клавиш, у которых своё слово, а не буква.
const SPACE_NAME: String = "Пробел"   # i18n: таблица
## Почему клавишу занять нельзя (assign → why).
const WHY_LOCKED: String = "Эту клавишу занять нельзя: на ней пауза, окна или хотбар"   # i18n: таблица
const WHY_NO_ACTION: String = "Нет такого действия"   # i18n: таблица
const SHIFT_NAME: String = "Shift"   # i18n: нет

static var _map: Dictionary = {}      ## логическая → физическая (только изменённые)
static var _back: Dictionary = {}     ## физическая → логическая (только изменённые)
static var _known: bool = false
## Номер раскладки: растёт при каждой смене (справка и подсказки перестраивают подписи).
static var rev: int = 0


## Можно ли занять эту клавишу: буква, пробел или Shift.
static func assignable(code: int) -> bool:
	return (code >= KEY_A and code <= KEY_Z) or code == KEY_SPACE or code == KEY_SHIFT


## Номер действия с этой логической клавишей (−1 — не переназначается).
static func index_of(logical_code: int) -> int:
	return CODES.find(logical_code)


## Физическая клавиша, которая сейчас значит логическую logical_code. Для стрелок, цифр, Esc и
## прочих непереназначаемых — она сама.
static func physical(logical_code: int) -> int:
	_ensure()
	return int(_map.get(logical_code, logical_code))


## Логическая клавиша нажатой физической code: для своей клавиши действия — его логическая; для
## клавиши, с которой действие ушло и которую никто не занял, — 0 (молчит); остальные — как есть.
static func logical(code: int) -> int:
	_ensure()
	if _back.has(code):
		return int(_back[code])
	if _map.has(code):
		return 0   # эта клавиша была своей у действия, а действие переехало
	return code


## Клавиша действия i сейчас (физическая).
static func key_of(i: int) -> int:
	return physical(CODES[i]) if i >= 0 and i < CODES.size() else 0


## Переназначено ли хоть что-то.
static func remapped() -> bool:
	_ensure()
	return not _map.is_empty()


## Повесить действие i на клавишу code. Клавиша у другого действия — меняются местами.
## Итог: {ok: bool, why: String (почему нельзя), swapped: int (номер действия, с которым
## поменялись; −1 — ни с кем)}. Профиль не пишет — это save().
static func assign(i: int, code: int) -> Dictionary:
	_ensure()
	if i < 0 or i >= CODES.size():
		return {"ok": false, "why": WHY_NO_ACTION, "swapped": -1}
	if not assignable(code):
		return {"ok": false, "why": WHY_LOCKED, "swapped": -1}
	var current: Array[int] = []
	for k in CODES.size():
		current.append(key_of(k))
	var other: int = current.find(code)
	if other == i:
		return {"ok": true, "why": "", "swapped": -1}
	var old: int = current[i]
	current[i] = code
	if other >= 0:
		current[other] = old
	_set_all(current)
	return {"ok": true, "why": "", "swapped": other}


## Все действия — на своих клавишах, как было.
static func reset() -> void:
	_known = true
	_map = {}
	_back = {}
	rev += 1


## Подпись клавиши для игрока: буква, «Пробел», «Shift».
static func key_name(code: int) -> String:
	if code == KEY_SPACE:
		return Tr.s(SPACE_NAME)
	if code == KEY_SHIFT:
		return SHIFT_NAME
	return OS.get_keycode_string(code)


## Подпись клавиши, которая сейчас значит логическую logical_code.
static func name_of(logical_code: int) -> String:
	return key_name(physical(logical_code))


## Строка с теми клавишами, что сейчас: действие на R — «[E] — открыть» читается «[R] — открыть», а
## «нажми E» — «нажми R» (KeyWords). Разом, поэтому обмен местами не путает подписи.
static func relabel(text: String) -> String:
	if not remapped():
		return text
	var swap: Dictionary = _name_swaps()
	var bare: Dictionary = swap.duplicate()
	if physical(KEY_SPACE) != KEY_SPACE:
		bare[KeyWords.SPACE] = name_of(KEY_SPACE)
	text = KeyWords.swap(text, bare)
	if not text.contains("["):
		return text
	var re: RegEx = RegEx.create_from_string("\\[([^\\[\\]]{1,12})\\]")
	var out: String = ""
	var at: int = 0
	for m in re.search_all(text):
		var inner: String = m.get_string(1)
		out += text.substr(at, m.get_start() - at)
		out += "[" + String(swap.get(inner, inner)) + "]"
		at = m.get_end()
	return out + text.substr(at)


## Строка справки «Управление» (левая колонка: «Пробел или W», «Tab или I», «K,  P») или
## вводной подсказки HUD («ПРОБЕЛ», «A  D») с теми клавишами, что сейчас: слова меняются целиком,
## по одному разу; написанное заглавными остаётся заглавным.
static func relabel_keys(label: String) -> String:
	if not remapped():
		return label
	var swap: Dictionary = {}
	var names: Dictionary = _name_swaps()
	for from in names:
		swap[Tr.upper(String(from))] = String(names[from])
	var out: String = ""
	var word: String = ""
	for ch in label + " ":
		if ch == " " or ch == ",":
			var up: String = Tr.upper(word)
			if word != "" and swap.has(up):
				var to: String = String(swap[up])
				out += (Tr.upper(to) if word.length() > 1 and word == up else to) + ch
			else:
				out += word + ch
			word = ""
		else:
			word += ch
	return out.left(out.length() - 1)


## Подпись по умолчанию → подпись сейчас, для переназначенных действий.
static func _name_swaps() -> Dictionary:
	var out: Dictionary = {}
	for i in CODES.size():
		var now: int = key_of(i)
		if now != CODES[i]:
			out[key_name(CODES[i])] = key_name(now)
	return out


## Раскладка из профиля (path пустой — профиль устройства). Чужое и повторы — мимо.
static func load_from(path: String = "") -> void:
	var cfg: ConfigFile = ConfigFile.new()
	var saved: Variant = {}
	if Profile.fetch(cfg, path if path != "" else Profile.default_path()) == OK:
		saved = cfg.get_value("access", "keys", {})
	var current: Array[int] = []
	for k in CODES.size():
		current.append(CODES[k])
	if saved is Dictionary:
		for k in CODES.size():
			var v: Variant = (saved as Dictionary).get(IDS[k])
			if v is int and assignable(int(v)):
				current[k] = int(v)
		# Две клавиши на одно (файл правили руками) — вся раскладка как было: угадывать, какое из
		# двух действий хотели, не берёмся.
		var seen: Dictionary = {}
		for k in CODES.size():
			if seen.has(current[k]):
				current = []
				for j in CODES.size():
					current.append(CODES[j])
				break
			seen[current[k]] = true
	_set_all(current)


## Записать раскладку в профиль: только изменённые действия.
static func save_to(path: String = "") -> void:
	var keep: Dictionary = {}
	for k in CODES.size():
		var now: int = key_of(k)
		if now != CODES[k]:
			keep[IDS[k]] = now
	var p: String = path if path != "" else Profile.default_path()
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, p)
	cfg.set_value("access", "keys", keep)
	Profile.store(cfg, p)


static func _set_all(keys: Array[int]) -> void:
	_map = {}
	_back = {}
	for k in CODES.size():
		if keys[k] != CODES[k]:
			_map[CODES[k]] = keys[k]
	# Обратный перевод — для каждой физической клавиши действия, если раскладка не своя.
	if not _map.is_empty():
		for k in CODES.size():
			_back[keys[k]] = CODES[k]
	_known = true
	rev += 1


static func _ensure() -> void:
	if not _known:
		load_from()

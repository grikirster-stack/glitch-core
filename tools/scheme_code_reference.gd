extends "res://tools/load_reference.gd"
## Эталон ADR-037: схемы из чужих рук. Код `murschema1:` (scripts/world/scheme_code.gd), что в чужой схеме видно
## ребёнку (SchemeBook.tame), «Мои схемы» и тетрадь мира (Game.share_scheme). Схемы — страницы тетради, в которых
## случайно подменены клетки, лучи и слова: есть табло с надписями, телефоны и грубые слова, лишнее и обрезанное.
## То же самое повторяет engine/examples/verify_scheme_code.rs.
##
##     python3 -B tools/ci_tool.py res://tools/scheme_code_reference.gd --quit-after 2

const CODE_OUTPUT := "res://engine/target/scheme_code.bin"
## Фильтр слов здесь не быстрый: схема со всеми словами — до сотой доли секунды.
const SCHEMES := 40
const SHARED := 40
const DEEDS := 60
const TITLES: Array[String] = ["Моя схема 3", "Моя схема 12 2", "Схема друга", "Схема друга 7", "Схема на 7 блоков",
	"Схема на 1 блок 2", "Схема", "Моя схема три", "Дверь", "Дверь", "Дверь на код от нижнего амбара до мельницы",
	"Кодовый замок", "Звони 8 916 123 45 67", "\\ и \"кавычки\"\n\t♥", ""]
const TAGS: Array[String] = ["", "ДА", "НЕ", "≥3", "≥123", "0,5 с", "12,5 с", "2 с", "с", ",5 с", "осн. 16", "осн.16",
	"осн.", "осн. ", "ЛЯ", "ПИШИ", "×2", "→", "звони мне", "ДЕНЬ", "да"]
const SIGNS: Array[String] = ["МУР", "МЯУ!", "МУРЗИК", "COOL 7", "123", "СЕМЁН", "ПРИВЕТ ДРУГ", "?!", "♥", "BEEP"]
const AUTHORS: Array[String] = ["Мурзик", "Мурзик", "Tom 7", "", "Пётр Иванович Предлинный-Хвост", " котик "]

var _filter: GDScript
var _coder: GDScript
var _screens: GDScript
var _notebook: Control
var _rude := PackedStringArray()
var _words := PackedStringArray()


func _run() -> void:
	_filter = load("res://scripts/core/chat_filter.gd")
	_coder = load("res://scripts/world/scheme_code.gd")
	_screens = load("res://scripts/machines/light_screen.gd")
	_game = root.get_node("Game")
	_game.scenario_mode = true
	# Свои схемы лежат в профиле, а профиль того, кто снимает эталон, не трогаем. Открытую тетрадь не переписать,
	# и у инструмента она своя.
	var ui: Node = root.get_node("UI")
	ui.schemes.free()
	_notebook = _rewrite("res://scripts/ui/scheme_book.gd", [
		["Profile.read_schemes()", 'Engine.get_meta("mine")'],
		["Profile.write_schemes(mine)", 'Engine.set_meta("mine", mine)'],
	]).new()
	ui.schemes = _notebook
	ui.add_child(_notebook)
	Engine.set_meta("mine", [])
	_rng.seed = 4242
	for list: PackedStringArray in [_filter.RU_WORD, _filter.EN_WORD, _filter.RU_PERSONAL_WORD]:
		_rude.append_array(list)
	for step: Dictionary in _notebook.PAGES:
		_words.append_array(String(step["line"]).split(" ", false))
	# О каждом испорченном коде движок пишет ошибку, а здесь их сотни.
	Engine.print_error_messages = false
	var schemes: Array = range(SCHEMES).map(func(_i: int) -> Dictionary: return _pass(_scheme()))
	Engine.print_error_messages = true
	print("Схемы из чужих рук — %d, в тетради мира — %d" % [schemes.size(), SHARED])
	_finish(CODE_OUTPUT, {"schemes": schemes, "shared": _share(), "mine": _keep()})


# ------------------------------------------------------------------ СХЕМА

func _pick(list: Variant) -> Variant:
	return list[_rng.randi_range(0, list.size() - 1)]


func _chance(most: int) -> bool:
	return _rng.randi_range(0, most) == 0


func _text() -> String:
	if _chance(1):
		return _pick(TITLES)
	var words := PackedStringArray()
	for i in _rng.randi_range(1, 24):
		words.append(_pick(_rude) if _chance(7) else _pick(_words))
	return " ".join(words)


## Страница тетради, какой её мог бы прислать друг, шутник или старая версия игры.
func _scheme() -> Dictionary:
	var s: Dictionary = _pick(_notebook.PAGES).duplicate(true)
	if _chance(9):
		return s
	for c: Array in s["cells"]:
		if _chance(3):
			_spoil(c)
	if _chance(2):
		_write(s["cells"])
	if _chance(9):
		for i in 70:
			s["cells"].append([_rng.randi_range(-1, 25), _rng.randi_range(-1, 17), IDs.I.EMBER, _pick(TAGS), i, i * 0.7])
	for i in _pick([0, 0, 2, 30]):
		s["beams"].append(range(_rng.randi_range(4, 6)).map(func(_k: int) -> int: return _rng.randi_range(-3, 30)))
	if _chance(1):
		s["title"] = _text()
	if _chance(1):
		s["line"] = _text()
	for i in _pick([0, 0, 1, 5]):
		s["steps"].append(_text())
	if _chance(1):
		s["by"] = _pick(AUTHORS) if _chance(1) else _text()
	for key: String in ["title", "line", "beams", "steps"]:
		if _chance(20):
			s.erase(key)
	if _chance(30):
		s["cells"] = []
	return s


func _spoil(c: Array) -> void:
	match _rng.randi_range(0, 6):
		0:
			c[0] = _rng.randi_range(-2, 26)
		1:
			c[1] = float(_rng.randi_range(-2, 18)) + 0.5
		2:
			c[2] = _rng.randi_range(-1, 400)
		3, 4:
			c[3] = _pick(TAGS)
		5:
			c.append_array([_rng.randi_range(-1, 7), _rng.randi_range(-1, 1 << 21)])
		6:
			c.resize(_rng.randi_range(0, 5))


## Табло со словами: буквы в ряд, иногда через пропуск или в два ряда. Бывает и цвет, которого нет.
func _write(cells: Array) -> void:
	var at := Vector2i(_rng.randi_range(0, 6), _rng.randi_range(0, 9))
	var text: String = (_pick(SIGNS) if _chance(1) else String(_pick(_rude)).to_upper())
	var gap := _rng.randi_range(1, 9)
	for i in text.length():
		var glyph: int = _screens.index_of(text[i])
		var dots: PackedByteArray = _screens.glyph(glyph) if glyph >= 0 else PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8])
		var c := at + Vector2i(i, 0)
		if i >= gap:
			c += Vector2i(1, 0) if gap % 2 == 0 else Vector2i(-gap, 1)
		cells.append([c.x, c.y, IDs.I.SCREEN, "", _screens.pack_top(dots),
				_screens.pack_rest(dots, _rng.randi_range(0, 7), _rng.randi_range(0, 1))])


# ------------------------------------------------------------------ КОД И СЛОВА

func _pass(s: Dictionary) -> Dictionary:
	var code: String = _coder.encode(s)
	var out := {"raw": s, "clean": _notebook.clean(s), "free": _notebook.tame(s, true), "plain": _notebook.tame(s, false),
			"code": code, "reads": []}
	var letters := "ABCxyz019-_ +!"
	for text: String in [code, "Держи: %s — это дверь" % code, code.left(_rng.randi_range(0, maxi(1, code.length() - 1))),
			code + "A", "murschema1:"] + range(3).map(func(_i: int) -> String:
				return _change(code, _rng.randi_range(0, maxi(0, code.length() - 1)), letters[_rng.randi_range(0, 13)])):
		out["reads"].append([text, _coder.decode(text), _coder.last_error])
	return out


func _change(code: String, at: int, letter: String) -> String:
	return code.left(at) + letter + code.substr(at + 1)


# ------------------------------------------------------------------ ТЕТРАДИ

func _names(schemes: Array) -> Array:
	return schemes.map(func(s: Dictionary) -> Array: return [s["title"], s["by"]])


## «В мир»: котики по очереди кладут схемы в тетрадь этого мира.
func _share() -> Dictionary:
	_game.world_schemes = []
	var steps: Array = []
	for i in SHARED:
		var s := _scheme()
		var by: String = _pick(AUTHORS)
		_game.share_scheme(s, by)
		steps.append([s, by, _names(_game.world_schemes)])
	return {"steps": steps, "schemes": _game.world_schemes}


## «Вставить схему по коду», новое имя и «Удалить» вперемешку.
func _keep() -> Array:
	var steps: Array = []
	var codes: Array = range(90).map(func(_i: int) -> String: return _coder.encode(_scheme()))
	codes = codes.filter(func(code: String) -> bool: return code != "")
	for i in DEEDS:
		var mine: Array = Engine.get_meta("mine")
		var number := _rng.randi_range(0, maxi(0, mine.size() - 1))
		var step: Array = []
		match _rng.randi_range(0, 9):
			0 when not mine.is_empty():
				mine.remove_at(number)
				step = ["drop", number]
			1 when not mine.is_empty():
				var name := _text()
				_notebook._rename_i = number
				_notebook.finish_rename(name)
				step = ["name", number, name]
			_:
				var code: String = _pick(codes)
				var done: bool = _notebook.paste_code(code)
				step = ["put", code, _notebook.pages()[_notebook.page]["i"] if done else -1]
		steps.append(step + [Engine.get_meta("mine").map(func(s: Dictionary) -> String: return s["title"])])
	return steps

extends SceneTree
## Настоящие покупки Atelier. Профиль вместе с кошельком — в памяти,
## каждый случай начинается с полей initial и своего запаса рыбок.

const OUTPUT := "res://engine/target/atelier_shop.bin"
const PROFILE := "memory://atelier"
const MEMORY := """
extends RefCounted
static var _text: String = ""

static func _fetch(cfg: ConfigFile, _file: String) -> Error:
	return cfg.parse(_text)

static func _store(cfg: ConfigFile, _file: String) -> Error:
	_text = cfg.encode_to_text()
	return OK

static func _read_fish(file: String) -> int:
	var cfg := ConfigFile.new()
	if _fetch(cfg, file) != OK:
		return 0
	var v: Variant = cfg.get_value("wallet", "fish", 0)
	return maxi(0, int(v)) if v is int else 0

static func _spend_fish(n: int, file: String) -> bool:
	var cfg := ConfigFile.new()
	if n <= 0 or _fetch(cfg, file) != OK:
		return false
	var have: Variant = cfg.get_value("wallet", "fish", 0)
	if not (have is int) or have < n:
		return false
	cfg.set_value("wallet", "fish", have - n)
	return _store(cfg, file) == OK
"""

var _book: GDScript
var _cases: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	var recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	_book = recorder.open("res://scripts/core/atelier.gd", {
		"extends RefCounted": MEMORY,
		"Profile.fetch(": "_fetch(", "Profile.store(": "_store(",
		"Profile.read_fish(": "_read_fish(", "Profile.spend_fish(": "_spend_fish(",
	})
	_play()
	var colors: Array = []
	for color in Atelier.PALETTE.size():
		colors.append(Atelier.shine_of_color(color))
	var data := {"cases": _cases, "shine_of_color": colors, "shine_price_all": Atelier.shine_price_all()}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не открыть ", OUTPUT, ": ", FileAccess.get_open_error())
		quit(1)
		return
	file.store_buffer(var_to_bytes(data))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok and not _cases.is_empty() else 1)


func _case(initial: Dictionary, actions: Array) -> void:
	var cfg := ConfigFile.new()
	for key: String in initial:
		cfg.set_value("wallet" if key == "fish" else Atelier.SECTION, key, initial[key])
	_book._store(cfg, PROFILE)
	var steps: Array = []
	for op: Array in actions:
		var note: String
		match op[0]:
			"spool": note = _book.buy_spool(PROFILE)
			"outfit": note = _book.buy_outfit(PROFILE)
			"shine": note = _book.buy_shine(op[1], PROFILE)
			_: assert(false, "Неизвестная покупка")
		var state: Vector2i = _book.outfit_state(PROFILE)
		var shine: int = _book.read_shine(PROFILE)
		var wardrobe: Array = []
		for cells in _book.wardrobe(PROFILE):
			wardrobe.append(Atelier.encode(cells))
		steps.append({
			"op": op, "note": note, "fish": _book._read_fish(PROFILE),
			"spools": _book.spools(PROFILE), "price": _book.spool_price(PROFILE),
			"can_buy": _book.can_buy(PROFILE), "total": _book.threads(PROFILE),
			"cap": Atelier.threads_cap(state.x), "outfits": state.x, "outfit": state.y,
			"wardrobe": wardrobe, "outfit_price": _book.outfit_price(PROFILE),
			"shine": shine, "shiny_colors": Atelier.shiny_colors(shine),
			"shine_price": _book.shine_price(PROFILE),
		})
	_cases.append({"initial": initial, "steps": steps})


func _play() -> void:
	_case({"fish": 0}, [["spool"], ["outfit"], ["shine", 1], ["shine", 0], ["shine", 6]])
	# Для каждой цены — на рыбку меньше и ровно впритык.
	# В длинной серии после предела катушек новый наряд снова открывает продажу.
	var many: Array = []
	var n := 0
	for opened in range(1, Atelier.OUTFITS + 1):
		while Atelier.threads_for(n) < Atelier.threads_cap(opened):
			for fish in [Atelier.price_for(n) - 1, Atelier.price_for(n)]:
				_case({"fish": fish, "outfits": opened, "spools": n}, [["spool"]])
			n += 1
			many.append(["spool"])
		many.append(["spool"])
		many.append(["outfit"])
	_case({"fish": 1_000_000}, many)
	# Открытие не переодевает котика. У уже надетого наряда главный рисунок — chest.
	var a := "a" + "0".repeat(55)
	var b := "0".repeat(55) + "b"
	for opened in range(1, Atelier.OUTFITS):
		var price := Atelier.OUTFIT_PRICES[opened]
		for fish in [price - 1, price]:
			_case({"fish": fish, "outfits": opened, "outfit": opened - 1,
					"chest": b, "wardrobe": [a, ""]}, [["outfit"], ["outfit"]])
	# Повтор уже купленной нитки при пустом кошельке и покупка в ином порядке.
	for owned in Atelier.SHINE_KINDS:
		var price := Atelier.shine_price_for(owned)
		var op := ["shine", owned + 1]
		_case({"fish": price - 1, "shine": (1 << owned) - 1}, [op])
		_case({"fish": price, "shine": (1 << owned) - 1}, [op, op])
	_case({"fish": Atelier.shine_price_all()}, [
		["shine", 5], ["shine", 2], ["shine", 5], ["shine", 4], ["shine", 1], ["shine", 3],
	])
	_case({"fish": 160, "chest": a}, [["shine", 4], ["outfit"], ["spool"], ["shine", 2]])
	_case({"fish": 1_000_000, "spools": n + 1, "outfits": 3, "shine": 255},
			[["spool"], ["outfit"], ["shine", 5], ["shine", 6]])

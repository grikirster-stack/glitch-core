extends SceneTree
## Эталон рисунков построек для ядра на Rust (ADR-037): что рисует _draw каждой постройки
## в случайных состояниях и на значке. Сверяет engine/examples/verify_machines.rs.
##
##   python3 -B tools/ci_tool.py res://tools/machines_reference.gd --quit-after 2

const SEED := 31337
const OUTPUT := "res://engine/target/machines.bin"
const LOOKS := 80
## Папка, где лежат постройки. Работники и таблички без своей клетки сюда не входят.
const FOLDER := "res://scripts/machines/"
const NOT_BUILDINGS := ["machine_plates", "work_carrier", "work_seller"]

## Чего в рисунке на Rust ещё нет — надписей, табличек, вывесок ярмарки, — и вопросы к миру,
## на которые отвечает эта проверка.
const SWAPS := {
	"machine_base": {"func refresh_plate() -> void:": "func refresh_plate() -> void:\n\treturn"},
	"chest": {
		"locked_to(Game.player)": "foreign",
		"if sign_lock():": "if signed:",
		"var stash: bool = false": "var stash: bool = false\nvar foreign := false\nvar signed := false",
	},
	"order_box": {"locked_to(Game.player)": "foreign", "\tcarrier.box = self\n": ""},
	"request_box": {"locked_to(Game.player)": "foreign"},
	"storage_board": {
		"var v = Game.voyage": "var v = voyage",
		"var _t: float = 0.0": "var _t: float = 0.0\nvar voyage = null",
	},
	"cat_bed": {"var c: CanvasItem = _front": "var c = Pen.pen"},
	"collector": {
		"var on: bool = emitting()": "var on: bool = shines",
		"if emitting() else C_FRAME": "if shines else C_FRAME",
		"var _emitting: bool = false": "var _emitting: bool = false\nvar shines := false",
	},
	"rainbow_core": {
		"Game.arc_need()": "need",
		"Game.core_arcs": "arcs",
		"Game.relay_active and cell == Game.core_cell": "relay",
		"var _beam: int = 0": "var _beam: int = 0\nvar need := 0\nvar arcs := 0\nvar relay := false",
	},
	"light_screen": {
		"if at(cell + Beams.DIR[d]) != null:": "if joined & (1 << d) != 0:",
		"var h: LightScreen = head()": "var h = self",
		"if h.first != 0 and place() == mini(h.cursor, group().size() - 1):": "if h.first != 0:",
		"var typed: int = 0": "var typed: int = 0\nvar joined := 0",
	},
	"cauldron": {
		"if not icon and known():": "if not icon and found:",
		"var _puff: float = 0.0": "var _puff: float = 0.0\nvar found := false",
	},
	"oven": {
		"2 if icon else sets()": "2 if icon else ready_sets",
		"var made: int = 0": "var made: int = 0\nvar ready_sets := 0",
	},
	"scoreboard": {
		"cw != null and Time.get_ticks_msec() - cw.rec_ms < 8000": "recent",
		"\tvar font: Font = ThemeDB.fallback_font": "\treturn\n\tvar font: Font = ThemeDB.fallback_font",
		"func _draw() -> void:": "var recent := false\nfunc _draw() -> void:",
	},
	"ski_rental": {"\t# Цена: число": "\treturn\n\t# Цена: число"},
	"toy_goal": {"\t# Счёт над воротами": "\treturn\n\t# Счёт над воротами"},
	"toy_hoop": {"\t# Счёт над щитом": "\treturn\n\t# Счёт над щитом"},
	"work_guard": {
		'has_meta("icon") or on_duty()': 'has_meta("icon") or duty',
		"var _side: int = 1": "var _side: int = 1\nvar duty := false",
	},
	"work_cart": {
		"icon or (state == St.WORK and not _returning())": "icon or full",
		"var _carry_n: int = 0": "var _carry_n: int = 0\nvar full := false",
	},
	"stall": {
		"1.0 if Game.is_night() else 0.75": "1.0 if night else 0.75",
		"var hearts: int = 0": "var hearts: int = 0\nvar night := false",
		"\tseller.stall = self\n": "",
	},
	"fish_pail": {
		"\tGame.fair.sites.draw_sign(self)\n": "",
		"not Game.fair.sites.has_sign(cell)": "true",
	},
}


## Перелёт, который готовят у доски склада.
class Flight:
	var board_cell := Vector2i.ZERO
	var cargo_ready := false
	var share := 0.0

	func cargo_fraction() -> float:
		return share


## Копилка соседа по ярмарке: на ней держится вывеска его двора.
class Bank:
	var yard := 0
	var wins := 0
	var pen
	var pail: GDScript

	func draw_rect(rect: Rect2, color: Color, filled := true, width := -1.0) -> void:
		pen.draw_rect(rect, color, filled, width)

	func draw_colored_polygon(points: PackedVector2Array, color: Color) -> void:
		pen.draw_colored_polygon(points, color)

	func draw_string(_font: Font, _at: Vector2, _text: String, _align: int, _width: float, _size: int, _color: Color) -> void:
		pass


var rng := RandomNumberGenerator.new()
var canvas
var scripts: Dictionary
## Постройка, которую рисуем.
var node: Node2D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В режиме --script эти классы обращаются к автозагрузкам, поэтому грузим их здесь.
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	canvas = Recorder.new()
	Recorder.pen = canvas
	rng.seed = SEED
	var paths: Array = []
	for file in DirAccess.get_files_at(FOLDER):
		if file.ends_with(".gd") and file.get_basename() not in NOT_BUILDINGS:
			paths.append(FOLDER + file)
	scripts = Recorder.open_family(paths, SWAPS)
	var kinds := _kinds()
	canvas.out.put_u16(kinds.size())
	for kind: String in kinds:
		canvas.out.put_utf8_string(kind)
		canvas.out.put_u16(LOOKS)
		for i in LOOKS:
			Recorder.clock = rng.randi_range(0, 300_000)
			_open(kinds[kind])
			node.cell = Vector2i(rng.randi_range(0, 639), rng.randi_range(0, 179))
			for value in [node.cell.x, node.cell.y, Recorder.clock * 0.001]:
				_put(value)
			if "_t" in node:
				node._t = Recorder.clock * 0.001
			_look(kind)
			canvas.end_list()
			node.free()
		# Rust рисует значок в нулевой миг: пламя огонька колышется и на нём.
		Recorder.clock = 0
		_open(kinds[kind])
		node.set_meta("icon", true)
		# Игра снимает значки днём: солнце успевает зажечь коллектор, огонёк и датчик.
		match kind:
			"Collector":
				node.shines = true
			"Ember":
				node.sunny = true
			"Sensor":
				node.on = true
		node._draw()
		if kind == "CatBed":
			node._draw_front()
		canvas.end_list()
		node.free()
	_draw_signs(Recorder)
	var ok: bool = canvas.save(OUTPUT)
	Recorder.pen = null
	print("Постройки — %d видов по %d состояний" % [kinds.size(), LOOKS])
	quit(0 if ok else 1)


## Вывески дворов Снежка и Ириски с флажками побед. Шестой флажок игра пишет числом, а шрифт у клиента свой.
func _draw_signs(Recorder: GDScript) -> void:
	var yards: RefCounted = Recorder.open("res://scripts/world/fair_yards.gd", {
		"func draw_sign(bank: FishPail) -> void:": "func draw_sign(bank) -> void:",
		"lots.find_key(bank.cell) if lots.values().has(bank.cell) else 0": "bank.yard",
		"FishPail.draw_wins(bank,": "bank.pail.draw_wins(bank.pen,",
	}).new()
	var bank := Bank.new()
	bank.pen = canvas
	bank.pail = scripts["fish_pail"]
	for yard in [1, 2]:
		for wins in 6:
			bank.yard = yard
			bank.wins = wins
			yards.draw_sign(bank)
			canvas.end_list()


## Вид постройки → файл её скрипта, по MachineBase.create.
func _kinds() -> Dictionary:
	var out := {}
	var classes := {}
	for entry in ProjectSettings.get_global_class_list():
		classes[String(entry["class"])] = String(entry["path"]).get_file().get_basename()
	var source := FileAccess.get_file_as_string(FOLDER + "machine_base.gd")
	for found in RegEx.create_from_string('"(\\w+)":\\s+m = (\\w+)\\.new\\(\\)').search_all(source):
		out[found.get_string(1)] = classes[found.get_string(2)]
	return out


func _open(file: String) -> void:
	node = scripts[file].new()


func _put(value) -> void:
	canvas.out.put_double(float(value))


## Целое от from до to: ложится в поле постройки и в файл.
func _pick(field: String, to: int, from := 0) -> int:
	var value := rng.randi_range(from, to)
	node.set(field, value)
	_put(value)
	return value


func _flag(field: String) -> bool:
	var value := rng.randf() < 0.5
	node.set(field, value)
	_put(value)
	return value


## Дробь от 0 до top. Края выпадают чаще середины.
func _share(field: String, top := 1.0) -> float:
	var value: float = [0.0, top, rng.randf_range(0.0, top), rng.randf_range(0.0, top)][rng.randi_range(0, 3)]
	node.set(field, value)
	_put(value)
	return value


func _look(kind: String) -> void:
	match kind:
		"Chest":
			_flag("stash")
			_flag("foreign")
			_flag("signed")
		"KeeperPost", "CatBed", "Bench":
			pass
		"Burner":
			_pick("dir", 7)
			_pick("color", 7)
			_flag("enabled")
			_flag("light_stop")
			var full: float = Balance.FUEL[node._burning_item()]
			_put(_share_of("burn_left", full))
			var stock := rng.randi_range(0, 6)
			node.fuel = [[IDs.I.COAL, stock]] if stock > 0 else []
			_put(stock)
		"Pharos":
			node.active = _pick("color", 7) != 0
			_flag("lens")
			var flash := rng.randf() < 0.5
			node._cooldown = Balance.PHAROS_RED_PERIOD - (0.0 if flash else 0.2)
			_put(flash)
		"Mirror":
			_pick("dir", 7)
			_flag("half")
		"Mixer":
			_pick("dir", 3)
			_pick("inputs", 7)
		"Prism":
			_pick("dir", 3)
		"Collector":
			_pick("dir", 3)
			_flag("shines")
		"Accumulator":
			_pick("dir", 3)
			_pick("color", 7)
			_put(_share_of("stored", Balance.ACCUMULATOR_CAP))
			_pick("mode", 1)
			node._emitting = rng.randf() < 0.5
			_put(node.emitting())
		"Siren":
			_share("charge", Balance.SIREN_RECHARGE)
			_flag("charging")
		"RainbowCore":
			node.need = rng.randi_range(0, 127)
			node.arcs = node.need if rng.randf() < 0.3 else rng.randi_range(0, 127)
			var marks: Array = []
			for color: int in node.ARC_COLORS:
				var bit: int = 1 << root.get_node("Game").CORE_ARC_COLOR.find(color)
				if node.need & bit:
					marks.append([color, node.arcs & bit != 0])
			_put(marks.size())
			for mark in marks:
				_put(mark[0])
				_put(mark[1])
			_flag("relay")
		"SporeBed":
			_pick("dir", 3)
			_flag("lit")
			_pick("tray", Balance.SPORE_BED_TRAY)
			_share("grow", Balance.SPORE_BED_SECONDS)
			node._sync_progress()
		"Press":
			_pick("dir", 3)
			_pick("batch", 1)
			_pick("queued", Balance.PRESS_QUEUE)
			_pick("out_buf", 6)
			node.reject = ["", node.ST_FULL, node.ST_SIDE][rng.randi_range(0, 2)]
			_put(node.status_text() in [node.ST_FULL, node.ST_SIDE])
			_share("progress")
			_share("flash")
		"Storage":
			var state := rng.randi_range(0, 2)
			_put(state)
			if state > 0:
				node.voyage = Flight.new()
				node.voyage.board_cell = node.cell if state == 2 else node.cell + Vector2i.ONE
				node.voyage.share = rng.randf()
				node.voyage.cargo_ready = rng.randf() < 0.5
				_put(node.voyage.share)
				_put(node.voyage.cargo_ready)
		"Ember":
			_pick("dir", 3)
			node.color = [1, 2, 4][rng.randi_range(0, 2)]
			_put(node.color)
			_pick("coal", 6)
			_flag("sunny")
			node.raid_stopped = rng.randf() < 0.3
			_put(node.lit())
		"ColorGlass":
			_pick("filter", 7, 1)
			_flag("_passed")
		"Shutter":
			_pick("dir", 3)
			_flag("mode")
			_flag("_held")
			_flag("_through")
		"Lever":
			_flag("on")
			_flag("_passed")
		"Button", "Plate":
			_flag("on")
		"Pylon":
			_flag("lit")
		"Scoreboard":
			_flag("recent")
		"SkiRental":
			_pick("dir", 2)
			_put(node.gear())
		"Goal":
			_flag("dir")
		"Hoop":
			_flag("dir")
			_share("_swish")
		"Sensor":
			_pick("dir", 6)
			_flag("on")
		"SignalLamp":
			_pick("lit_color", 7)
		"Piano":
			_pick("dir", 7)
			_flag("lit")
			_share("_flash")
		"Launcher":
			_flag("_cd")
		"Latch":
			_flag("on")
			_pick("color", 7, 1)
			_pick("out_dir", 7)
		"Delay":
			_pick("dir", Balance.DELAY_TICKS.size() - 1)
			_pick("out_code", 7)
		"Blinker":
			_pick("dir", Balance.BLINK_TICKS.size() - 1)
			_flag("on")
			_flag("_passed")
		"Dispenser":
			_pick("dir", 3)
			_flag("lit")
			_flag("_empty")
			_flag("_wait_id")
			_flag("gift")
			_share("_flash")
		"Neuron":
			_pick("dir", 3)
			for side in 4:
				node.weights[side] = rng.randi_range(-5, 5)
				_put(node.weights[side])
			_flag("firing")
			_pick("_in", 15)
		"WormBurrow":
			var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
			var biome := rng.randi_range(0, biomes.size() - 1)
			root.get_node("World").biome = biomes[biome]
			_put(biome)
			_pick("coat", 15)
			_pick("decor", 4)
			_flag("has_worm")
			_pick("state", 4)
			_pick("trips", 60)
			_put(node.level())
			_pick("gear", 2)
			_flag("boost")
			_flag("_hiss_t")
			_share("progress")
		"WormFeeder":
			var count := rng.randi_range(0, 10)
			_put(count)
			for k in count:
				var pie := rng.randf() < 0.5
				node.stock.append(IDs.I.PIE if pie else IDs.I.APPLE)
				_put(pie)
		"RequestBox":
			_pick("dir", 7)
			_pick("asks", 255, 1)
			_put(node.wanted())
			_put(node.ask_count())
			_flag("foreign")
		"OrderBox":
			_flag("foreign")
		"Basket", "Lumber":
			_flag("moved")
		"Cart":
			_pick("dir", 3)
			_flag("full")
			_put(_any_item("_carry_id"))
		"Pail":
			_pick("level", 4)
			_pick("fish", 60)
			_flag("locked")
			_pick("wins", 3)
		"Stall":
			_pick("hearts", 200)
			var stars: int = load("res://scripts/world/farm.gd").stars(node.hearts)
			_put(stars)
			_flag("night")
			node._draw_stand(stars)
			node._draw_stars(stars)
			return
		"Rod":
			var left := rng.randf() < 0.5
			node.water = Vector2i(-1, 0) if left else Vector2i.ZERO
			_put(left)
		"Barrel":
			_share("water", 6.0)
		"Mail":
			_flag("away")
		"Guard":
			_flag("duty")
		"Oven":
			_flag("baking")
			_pick("in_oven", 4)
			_pick("ready_sets", 6)
			_share("progress")
		"Counter":
			_pick("dir", Balance.COUNTER_BASES.size() - 1)
			_pick("value", node.base() - 1)
			_flag("carry")
			_pick("color", 7, 1)
			_pick("out_dir", 7)
		"Clockwork":
			_flag("dir")
			_pick("state", 3)
			node._draw_post()
			node._draw_cat(Vector2(16.0, 8.0) if node.dir == 0 else Vector2(-16.0, 8.0), node.home_face(),
					node.state == node.St.RUN)
			return
		"LightBud":
			_share("grow")
			node.progress = node.grow
			_flag("harvests")
			var opened: int = rng.randi_range(1, 8) if rng.randf() < 0.4 else 0
			node.bloom = opened
			var lead := rng.randi_range(0, 7)
			if lead > 0:
				node.share[lead] = 0.5
			_put(opened)
			_put(opened if opened != 0 else lead)
			_pick("lit", 7)
		"FlowerLamp":
			_pick("petal", 8)
		"Cauldron":
			_flag("brewing")
			_pick("last_hits", 3, -1)
			_flag("found")
			var gifts := rng.randi_range(0, 3)
			_put(gifts)
			for k in gifts:
				node.pot.append(_any_item(""))
				_put(node.pot[k])
			_put(_share_of("_puff", Balance.BREW_PUFF))
			_pick("_puff_hits", 3)
		"Dynamite", "AtomBomb":
			_share("fuse_left", node.fuse_time())
		"Screen":
			for y in 8:
				node.dots[y] = rng.randi_range(0, 255)
				_put(node.dots[y])
			_pick("color", 7, 1)
			_pick("joined", 15)
			_pick("first", 7)
		"Statue":
			_pick("level", 4)
	node._draw()
	if kind == "CatBed":
		node._draw_front()


## Дробь ложится в поле постройки, а в файл уйдёт её доля от top.
func _share_of(field: String, top: float) -> float:
	var value: float = [0.0, top, rng.randf_range(0.0, top), rng.randf_range(0.0, top)][rng.randi_range(0, 3)]
	node.set(field, value)
	return value / top


func _any_item(field: String) -> int:
	var id := rng.randi_range(1, IDs.I.COAL)
	if field != "":
		node.set(field, id)
	return id

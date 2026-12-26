extends "res://tools/machines_reference.gd"
## Эталон рисунка работников для ядра на Rust (ADR-037): корзина, тележка, верстак, пенёк, ящик заказа,
## удочка и пост с котиком — у места, в ходке, на стене, в камне, спит, ждёт рыбку, несёт груз, стучит
## молотком, рыбачит, обходит дозором, — знаки приказов света и таблички. А ещё рыбки, рачки и табличка
## запаса над водой. Где котик и что он делает, выбирает случай. Сверяет engine/examples/verify_worker.rs.
##
##     python3 -B tools/ci_tool.py res://tools/worker_reference.gd --quit-after 2

const CREW_OUTPUT := "res://engine/target/worker.bin"
const VIEWS := 2500
const HIRED := 400
const CRITTERS := 400
const CATS: Array[String] = ["res://scripts/core/avatar.gd", "res://scripts/entities/cat_mob.gd", "res://scripts/entities/ninja_cat.gd",
	"res://scripts/world/workers.gd", "res://scripts/entities/water_life.gd"]
## Порядок — `PLACES` в verify_worker.rs. Носильщик работает при ящике, своей постройки у него нет.
const CREW: Array[String] = ["work_basket", "work_cart", "work_bench", "work_lumber", "order_box", "work_rod",
	"work_guard"]
## Что на табличках: образцы и заказы. Построек тут нет: без экрана их значки не сняты.
const GOODS: Array[int] = [IDs.I.NONE, IDs.I.GLASS, IDs.I.COPPER_INGOT, IDs.I.IRON_INGOT, IDs.I.DOOR, IDs.I.STEEL_WALL]
const PAINT := {
	"work_rod": {
		"PixelCanvas.live(self).draw_line(": "pixels.live(Pen.pen).draw_line(",
		"PixelCanvas.draw_glyphs(": "pixels.draw_glyphs(",
		"\tstock_plate(self, ": "\tstock_plate(Pen.pen, ",
		"World.get_tile(cell.x + water.x, cell.y + water.y - n - 1) == IDs.T.ICE": "n < ice",
		"const NET_ROD: int = 4": "const NET_ROD: int = 4\nvar ice := 0\nstatic var pixels = Pen.pixels()",
	},
	"water_life": {
		"cv = PixelCanvas.live(self)": "cv = pixels.live(Pen.pen)",
		"OnScreen.view(self)": "Rect2(-1e6, -1e6, 2e6, 2e6)",
		"const FISH_PER_LAKE: int = 3": "const FISH_PER_LAKE: int = 3\nstatic var pixels = Pen.pixels()",
	},
	"workplace": {
		"not _in_view(at)": "false",
		"func in_wall(at: Vector2) -> bool:": "var wall := false\nfunc in_wall(_at: Vector2) -> bool:\n\treturn wall\n\n\n"
				+ "func _in_wall(at: Vector2) -> bool:",
		"func worker_spot() -> Dictionary:": "var stand := {}\nfunc worker_spot() -> Dictionary:\n\treturn stand\n\n\n"
				+ "func _worker_spot() -> Dictionary:",
		'label_lift(at, SLEEP_RISE, "", false)': "0.0",
		"label_lift(at, 30.0 + roundf(5.0 * k), note, walking)": "0.0",
		"var note: String = why_short()": 'var note: String = ""',
		"Workers.crew_of(self)": "[]",
	},
	"workers": {
		"Avatar.draw(canvas,": 'preload("res://engine/target/draw/avatar.gd").draw(canvas,',
	},
	"work_cart": {},
	"work_guard": {},
	"work_carrier": {"var box: OrderBox = null": "var box = null"},
	"order_box": {
		"locked_to(Game.player)": "foreign",
		"\tcarrier.box = self\n": "",
		"var carrier: WorkCarrier = null": 'var carrier: WorkCarrier = null\nstatic var glyphs = Pen.open("res://scripts/core/pixel_canvas.gd")',
		"PixelCanvas.draw_glyphs(": "glyphs.draw_glyphs(",
	},
	"cat_mob": {
		"World.add_world_node(p)": "pass",
	},
	"ninja_cat": {
		"CatMob.puff(global_position)   # появился в дыму": "pass",
		"-> NinjaCat:\n\tvar n: NinjaCat = NinjaCat.new()": ":\n\tvar n = new()",
	},
}

var lift := 0.0


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	canvas = Recorder.new()
	Recorder.pen = canvas
	rng.seed = SEED
	var paths: Array = CATS.duplicate()
	for file in DirAccess.get_files_at(FOLDER):
		if file.ends_with(".gd") and file.get_basename() not in NOT_BUILDINGS:
			paths.append(FOLDER + file)
	paths.append(FOLDER + "work_carrier.gd")
	scripts = Recorder.open_family(paths, SWAPS.merged(PAINT, true))
	var world: Node = root.get_node("World")
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	canvas.out.put_u16(VIEWS)
	for i in VIEWS:
		Recorder.clock = rng.randi_range(0, 300_000)
		var kind := i % CREW.size()
		_open(CREW[kind])
		var building := node
		if CREW[kind] == "order_box":
			_open("work_carrier")
			node.box = building
		var biome := rng.randi_range(0, biomes.size() - 1)
		world.biome = biomes[biome]
		node._t = Recorder.clock * 0.001
		for value in [kind, biome, node._t]:
			_put(value)
		if CREW[kind] == "work_rod":
			_cast()
		_employ(CREW[kind])
		_label(building, CREW[kind])
		if building != node:
			building._draw()
		node._draw()
		canvas.end_list()
		node._draw_order(canvas)
		canvas.end_list()
		var plate: Rect2 = building.plate_rect()
		if plate.has_area():
			building.draw_plate(canvas, plate, lift)
		canvas.end_list()
		if building != node:
			building.free()
		node.free()
	canvas.out.put_u16(HIRED)
	for i in HIRED:
		var biome := rng.randi_range(0, biomes.size() - 1)
		world.biome = biomes[biome]
		_put(biome)
		_hire(i)
		node._draw()
		canvas.end_list()
		node.free()
	canvas.out.put_u16(CRITTERS)
	for i in CRITTERS:
		_swim()
	var ok: bool = canvas.save(CREW_OUTPUT)
	Recorder.pen = null
	print("Работники — %d рисунков, нанятых ниндзя %d, живности %d" % [VIEWS, HIRED, CRITTERS])
	quit(0 if ok else 1)


## Рыбка или рачок, а рядом табличка запаса.
func _swim() -> void:
	_open("water_life")
	_give("_t", rng.randf_range(0.0, 300.0))
	var crab := rng.randi_range(0, 2) == 0
	var color := rng.randi_range(0, node.FISH_COLORS.size() - 1)
	var c := {"kind": "crab" if crab else "fish", "pos": Vector2(rng.randf_range(0.0, 9000.0), rng.randf_range(0.0, 2000.0)),
			"dir": [-1, 1][rng.randi_range(0, 1)], "col": node.FISH_COLORS[color], "gone": 0.0, "phase": rng.randf() * TAU}
	node.critters = [c]
	for value in [crab, c["pos"].x, c["pos"].y, c["dir"], color, c["phase"]]:
		_put(value)
	node._draw()
	canvas.end_list()
	node.free()
	var at := Vector2(rng.randf_range(0.0, 9000.0), rng.randf_range(0.0, 2000.0))
	var cap := rng.randi_range(1, 24)
	var fish := rng.randi_range(0, cap)
	for value in [at.x, at.y, fish, cap]:
		_put(value)
	scripts["work_rod"].stock_plate(canvas, at, fish, cap)
	canvas.end_list()


## Какая у удочки вода и что с поплавком. Рыбак встаёт со стороны берега, поэтому это решаем раньше.
func _cast() -> void:
	node.water = Vector2i([-3, -2, -1, 1, 2, 3][rng.randi_range(0, 5)], rng.randi_range(0, 4)) if rng.randi_range(0, 7) > 0 \
			else Vector2i.ZERO
	node.ice = rng.randi_range(0, node.water.y) if rng.randi_range(0, 2) == 0 else 0
	node.fish_cap = [0, 3, 12, 24][rng.randi_range(0, 3)]
	node.fish_n = rng.randi_range(0, node.fish_cap)
	node.fed = rng.randi_range(0, 2) == 0
	node.cast = [0, 0, 1, 2][rng.randi_range(0, 3)]
	node._splash_t = rng.randf_range(0.0, 0.6) if rng.randi_range(0, 3) == 0 else 0.0


## Ниндзя, с которого спали чары: место для него есть, и он уже в фартуке.
func _hire(number: int) -> void:
	node = scripts["ninja_cat"].create(Vector2.ZERO, number)
	root.add_child(node)
	node.set_physics_process(false)
	node.state = node.St.FREED
	_give("hired", rng.randi_range(0, 15))
	_give("facing", [-1, 1][rng.randi_range(0, 1)])
	node.vel = Vector2([0.0, rng.randf_range(-160.0, 160.0)][rng.randi_range(0, 1)], 0.0)
	_put(node.vel.x)
	_give("on_ground", rng.randf() < 0.7)
	_give("walk_anim", rng.randf_range(0.0, 200.0))
	_give("breath", rng.randf_range(0.0, 200.0))
	_give("_freed_t", rng.randf_range(0.0, 1.6))


## Что на табличке, сколько заказанного лежит и на сколько она поднята.
func _label(building: Node2D, kind: String) -> void:
	var goods: Array = []
	for k in 4:
		var id := GOODS[rng.randi_range(0, GOODS.size() - 1)]
		goods.append(IDs.I.NONE if goods.has(id) else id)
		_put(goods[k])
	match kind:
		"work_rod":
			for value in [node.water.x, node.water.y, node.ice, node.fish_n, node.fish_cap, node.fed, node.cast, node._splash_t]:
				_put(value)
		"work_cart":
			building.only = goods[0]
		"work_guard":
			_give("_ring_t", [0.0, rng.randf_range(0.0, 0.7)][rng.randi_range(0, 1)])
		"work_bench":
			building._set_queue(goods)
		"order_box":
			for k in 4:
				building.want_id[k] = goods[k]
				building.want_n[k] = rng.randi_range(1, 99)
				building.slots[k] = ItemStack.new(goods[k], rng.randi_range(1, 120)) if rng.randi_range(0, 2) > 0 else ItemStack.new()
				_put(building.want_n[k])
				_put(building.slots[k].count)
	lift = [0.0, 13.0, 15.0][rng.randi_range(0, 2)]
	_put(lift)


## Кто тут работает, чем занят, где стоит и что несёт.
func _employ(kind: String) -> void:
	_pick("dir", 3)
	_pick("worker", 16)
	_give("state", rng.randi_range(1, 5) if node.worker > 0 else node.St.EMPTY)
	_pick("why", 9)
	_pick("moved", 1)
	_pick("light_cmd", 7)
	_give("progress", [0.2, 0.5, 0.7][rng.randi_range(0, 2)])
	_give("_pet_t", [0.0, rng.randf_range(0.0, 1.6)][rng.randi_range(0, 1)])
	if "_carry_id" in node:
		_give("_carry_id", [IDs.I.NONE, rng.randi_range(1, IDs.I.COAL)][rng.randi_range(0, 1)])
	else:
		_put(0)
	# Мастер и рыбак от места не отходят, но там, где они стоят, бывает стена.
	var stays: bool = kind in ["work_bench", "work_rod"] and node.state != node.St.COME
	var busy: bool = node.state == node.St.COME or node.state == node.St.WORK and rng.randi_range(0, 5) > 0
	var away := busy and not stays
	var at: Vector2 = Vector2(rng.randi_range(-90, 90), rng.randi_range(-60, 60)) if away else node.stand_at() if stays \
			else node.HOME
	var face: int = [-1, 1][rng.randi_range(0, 1)] if away else 1
	var climb: bool = away and rng.randi_range(0, 2) == 0
	node.stand = {"at": at, "face": face, "walk": away, "smoke": false, "climb": climb}
	node.wall = busy and rng.randi_range(0, 3) == 0
	for value in [at.x, at.y, face, away, climb, node.wall]:
		_put(value)


func _give(field: String, value) -> void:
	node.set(field, value)
	_put(value)

extends "res://tools/machines_reference.gd"
## Эталон рисунка работников для ядра на Rust (ADR-037): корзина, тележка, верстак, пенёк, ящик заказа,
## удочка, пост и прилавок с котиком — у места, в ходке, на стене, в камне, спит, ждёт рыбку, несёт груз,
## стучит молотком, рыбачит, обходит дозором, продаёт, — очередь у прилавка, знаки приказов света,
## таблички и облачко помятой постройки. А ещё рыбки, рачки, табличка запаса над водой и почта: ракета,
## ящик с рыбками и доска заказов.
## Где котик и что он делает, выбирает случай.
## Сверяет engine/examples/verify_worker.rs.
##
##     python3 -B tools/ci_tool.py res://tools/worker_reference.gd --quit-after 2

const CREW_OUTPUT := "res://engine/target/worker.bin"
const VIEWS := 2500
const HIRED := 400
const CRITTERS := 400
const PADS := 400
const CATS: Array[String] = ["res://scripts/core/avatar.gd", "res://scripts/entities/cat_mob.gd", "res://scripts/entities/ninja_cat.gd",
	"res://scripts/world/workers.gd", "res://scripts/entities/water_life.gd"]
## Порядок — `PLACES` в verify_worker.rs. Носильщик работает при ящике, продавец — при прилавке, своей
## постройки у них нет.
const CREW: Array[String] = ["work_basket", "work_cart", "work_bench", "work_lumber", "order_box", "work_rod",
	"work_guard", "stall"]
const HANDS := {"order_box": "work_carrier", "stall": "work_seller"}
## Что просят у прилавка.
const WARES: Array[int] = [IDs.I.APPLE, IDs.I.CHERRY, IDs.I.FLOWER, IDs.I.LOG, IDs.I.COAL, IDs.I.STONE, IDs.I.GLASS,
	IDs.I.COPPER_INGOT, IDs.I.IRON_INGOT, IDs.I.CRYSTAL, IDs.I.PIE, IDs.I.BREAD, IDs.I.COOKIE, IDs.I.SULFUR, IDs.I.LATEX]
## Что просят края.
const PARCELS: Array[int] = [IDs.I.CRYSTAL, IDs.I.IRON_INGOT, IDs.I.GLASS, IDs.I.LOG, IDs.I.COAL, IDs.I.APPLE, IDs.I.STONE,
	IDs.I.COPPER_INGOT, IDs.I.LAMP, IDs.I.CHERRY, IDs.I.FLOWER, IDs.I.MOUSE_POTION]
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
		"func worker_spot() -> Dictionary:": "var stand := {}\nfunc worker_spot() -> Dictionary:\n\treturn stand.duplicate()\n\n\n"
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
	"work_seller": {"var stall: Stall = null": "var stall = null"},
	"stall": {
		"1.0 if Game.is_night() else 0.75": "1.0 if night else 0.75",
		"var hearts: int = 0": 'var hearts: int = 0\nvar night := false\n'
				+ 'static var glyphs = Pen.open("res://scripts/core/pixel_canvas.gd")',
		"\tseller.stall = self\n": "",
		"PixelCanvas.draw_glyphs(": "glyphs.draw_glyphs(",
		"Avatar.draw(self, ": 'preload("res://engine/target/draw/avatar.gd").draw(Pen.pen, ',
		'if _in_view(spot["at"]):': "if true:",
		"if not _in_view(edge):": "if false:",
	},
	"order_box": {
		"locked_to(Game.player)": "foreign",
		"\tcarrier.box = self\n": "",
		"var carrier: WorkCarrier = null": 'var carrier: WorkCarrier = null\nstatic var glyphs = Pen.open("res://scripts/core/pixel_canvas.gd")',
		"PixelCanvas.draw_glyphs(": "glyphs.draw_glyphs(",
	},
	"mail_pad": {
		"func _board_shown() -> bool:": "var near := false\nfunc _board_shown() -> bool:\n\treturn near and not orders.is_empty()\n\n\n"
				+ "func _seen() -> bool:",
		"PixelCanvas.draw_glyphs(": "glyphs.draw_glyphs(",
		"Biomes.draw_mark(": "lands.draw_mark(",
		"var away: bool = false": 'var away: bool = false\nstatic var glyphs = Pen.open("res://scripts/core/pixel_canvas.gd")\n'
				+ 'static var lands = Pen.open("res://scripts/world/biomes.gd")',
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
	for file: String in HANDS.values():
		paths.append(FOLDER + file + ".gd")
	scripts = Recorder.open_family(paths, SWAPS.merged(PAINT, true))
	var world: Node = root.get_node("World")
	var village: GDScript = load("res://scripts/world/village.gd")
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	canvas.out.put_u16(VIEWS)
	for i in VIEWS:
		Recorder.clock = rng.randi_range(0, 300_000)
		var kind := i % CREW.size()
		_open(CREW[kind])
		var building := node
		if HANDS.has(CREW[kind]):
			_open(HANDS[CREW[kind]])
			node.set("box" if CREW[kind] == "order_box" else "stall", building)
		var biome := rng.randi_range(0, biomes.size() - 1)
		world.biome = biomes[biome]
		village.biome = biomes[biome]
		node._t = Recorder.clock * 0.001
		for value in [kind, biome, node._t]:
			_put(value)
		if CREW[kind] == "work_rod":
			_cast()
		elif CREW[kind] == "stall":
			building._t = node._t
			_crowd(building)
		_employ(CREW[kind])
		_label(building, CREW[kind])
		if CREW[kind] == "stall":
			# Продавец — за стойкой (show_behind_parent).
			node._draw()
			building.seller.worker = node.worker
			building.seller.state = node.state
			building._draw()
		else:
			if building != node:
				building._draw()
			node._draw()
		canvas.end_list()
		node._draw_order(canvas)
		canvas.end_list()
		var plate: Rect2 = building.plate_rect()
		if i % 9 == 4:   # помята налётом; девять, чтобы попались все восемь видов
			building.draw_mend(canvas, lift)
		elif plate.has_area():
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
	canvas.out.put_u16(PADS)
	for i in PADS:
		_fly()
	var ok: bool = canvas.save(CREW_OUTPUT)
	Recorder.pen = null
	print("Работники — %d рисунков, нанятых ниндзя %d, живности %d, площадок %d" % [VIEWS, HIRED, CRITTERS, PADS])
	quit(0 if ok else 1)


## Почтовая площадка: ракета дома, в пути, взлетает или садится, в ящике рыбки, вблизи — доска.
func _fly() -> void:
	_open("mail_pad")
	_give("_t", rng.randf_range(0.0, 300.0))
	_give("away", rng.randi_range(0, 1) == 0)
	_give("_fly_t", rng.randf() if rng.randi_range(0, 2) == 0 else 0.0)
	_give("_fly_up", rng.randi_range(0, 1) == 0)
	_give("till", maxi(0, rng.randi_range(-60, 99)))
	_give("near", rng.randi_range(0, 3) > 0)
	var lands: Array = load("res://scripts/world/biomes.gd").ORDER
	node.orders = []
	var count := rng.randi_range(0, 3)
	_put(count)
	for i in count:
		var land := rng.randi_range(0, lands.size() - 1)
		var offer: Array = [PARCELS[rng.randi_range(0, PARCELS.size() - 1)], rng.randi_range(1, 57), rng.randi_range(1, 9),
				[0, 1, 8][rng.randi_range(0, 2)] | [0, 2, 4][rng.randi_range(0, 2)]]
		# Заказ другого мира. Его сосед иногда доплачивает вещами.
		var far := rng.randi_range(0, 2) == 0
		var barter: Array = [PARCELS[rng.randi_range(0, PARCELS.size() - 1)], rng.randi_range(1, 40)] \
				if far and rng.randi_range(0, 1) == 0 else []
		node.orders.append(["@glade" if far else lands[land]] + offer + [lands[land]] + barter)
		_put(land)
		for value: int in offer:
			_put(value)
		_put(int(far))
		_put(barter[0] if not barter.is_empty() else 0)
	node._draw()
	canvas.end_list()
	node.free()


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


## Очередь у прилавка на дорожке из ступенек, которая может и кончиться. Продавец встаёт с другой
## стороны, поэтому это решаем раньше.
func _crowd(stall: Node2D) -> void:
	var lane := PackedFloat32Array([8.0])
	for k in rng.randi_range(0, 11):
		lane.append(lane[k] + 16.0 * rng.randi_range(-1, 1))
	stall._lane = lane
	stall._lane_cut = lane.size() < 12
	stall.side = [-1, 1][rng.randi_range(0, 1)]
	stall.hearts = rng.randi_range(0, 40)
	stall.streak = rng.randi_range(0, 8)
	stall.night = rng.randi_range(0, 1) == 0
	for i in rng.randi_range(0, 3):
		var full := rng.randf_range(60.0, 90.0)
		stall.queue.append({"st": rng.randi_range(1, 5), "who": rng.randi_range(0, 15), "id": _ware(), "n": rng.randi_range(1, 24),
				"left": rng.randf_range(0.0, full), "full": full, "t": rng.randf_range(0.0, 1.8), "pay": rng.randi_range(1, 12),
				"x": rng.randf_range(0.0, 200.0)})
	stall.forecast = []
	for i in rng.randi_range(0, 3):
		stall.forecast.append(_ware())
	node._serving = {} if rng.randi_range(0, 3) == 0 else {"id": _ware()}


func _ware() -> int:
	return WARES[rng.randi_range(0, WARES.size() - 1)]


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
		"stall":
			for value in [building.side, building.hearts, building.streak, building.night, node._serving.get("id", 0),
					building._lane.size()] + Array(building._lane):
				_put(value)
			_put(building.queue.size())
			for c: Dictionary in building.queue:
				for field: String in ["st", "who", "id", "n", "left", "full", "t", "pay", "x"]:
					_put(c[field])
			_put(building.forecast.size())
			for id: int in building.forecast:
				_put(id)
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
	# Мастер, рыбак и продавец от места не отходят, но там, где они стоят, бывает стена.
	var stays: bool = kind in ["work_bench", "work_rod", "stall"] and node.state != node.St.COME
	var busy: bool = node.state == node.St.COME or node.state == node.St.WORK and rng.randi_range(0, 5) > 0
	var away := busy and not stays
	var at: Vector2 = Vector2(rng.randi_range(-90, 90), rng.randi_range(-60, 60)) if away else node.stand_at() if stays \
			else node.HOME
	var face: int = [-1, 1][rng.randi_range(0, 1)] if away else 1
	var climb: bool = away and rng.randi_range(0, 2) == 0
	node.stand = {"at": at, "face": face, "walk": away, "smoke": false, "climb": climb}
	if kind == "work_rod" and away:
		node.ice = 0   # по дороге котик зашёл бы в этот лёд, а рисунок стен не видит
	if kind == "stall":
		# Последние шаги дороги — за стойку, а там он лицом к очереди.
		at = node.worker_spot()["at"] if away else node.stand_at()
		face = face if away else node.stall.side
	node.wall = busy and rng.randi_range(0, 3) == 0
	for value in [at.x, at.y, face, away, climb, node.wall]:
		_put(value)


func _give(field: String, value) -> void:
	node.set(field, value)
	_put(value)

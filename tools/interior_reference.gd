extends SceneTree
## Эталон комнат домика для ядра на Rust (ADR-037): карта с этажами, лесенкой и кладовкой, вещи и окна
## по местам, картинка стен и мебели и всё, что на ней шевелится и отзывается на лапу
## (scripts/entities/house_interior.gd). Сверяет engine/examples/verify_interior.rs.
##
##   python3 -B tools/engine_check.py interior

const OUTPUT := "res://engine/target/interior.bin"
const SEED := 31337
## Домов каждого хозяина в крае. Срубы наряжаются по-разному, их больше. И домов каждого вида в Городе.
const EACH := 3
const CABINS := 5
const TOWN := 14
## После стилей из VillageHouse.STYLES — ратуша.
const HALL := 11
## Столько вещей в комнате трогают перед снимком.
const TOUCHES := 4

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В режиме --script эти классы обращаются к автозагрузкам, поэтому грузим их здесь.
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	Recorder.pen = canvas
	rng.seed = SEED
	var pixels: GDScript = Recorder.pixels()
	var script: GDScript = Recorder.open_node("res://scripts/entities/house_interior.gd", {
		"var cv = null": "var cv = null\nvar live: Callable\nvar glyphs: GDScript",
		"PixelCanvas.can_draw()": "true",
		"PixelCanvas.live(self)": "live.call(Pen.pen)",
		"PixelCanvas.draw_glyphs(self, ": "glyphs.draw_glyphs(Pen.pen, ",
		"\tPen.pen.draw_rect(Rect2(-2400.0, -1800.0, 4800.0 + float(cols) * C, 3600.0), BACKDROP)\n": "",
		"CityShop.sells(kind) and p != null": "CityShop.sells(kind)",
		"CityBoard.active()": "true",   # поручение висит в каждой ратуше
		"p.shop_buy(kind)": "pass",
		"p.sleep_on_bed(spot)": "true",
		'Profile.read_flag("secrets", key)': "false",
		'Profile.write_flag("secrets", key)': "pass",
		'Game.fish_local(2, "", 0, "secret")': "pass",
		'DailyTask.note("secret")': "pass",
		'DailyTask.note("scope")': "pass",
		"UI.open_telescope(p)": "true",
		"Game.wallet()": "7",
	})
	var village: GDScript = load("res://scripts/world/village.gd")
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	var orders: Array = []
	var homes: GDScript = load("res://scripts/entities/village_house.gd")
	for biome in biomes.size():
		village.biome = biomes[biome]
		for style in HALL + 1:
			var house: Node2D = homes.new()
			house.style = mini(style, HALL - 1)
			var count: int = CABINS if house.cabin() else EACH
			if style >= 7:
				count = TOWN if biomes[biome] == "city" else 0
			for _i in count:
				orders.append([biome, style])
			house.free()
	# Значки построек игра снимает с экрана, а его здесь нет. Вместо значка — номер предмета краской.
	var db: Node = root.get_node("DB")
	for id: int in db.item_defs:
		var badge := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
		badge.fill(Color8(id % 256, id / 256, 7))
		db.item_textures[id] = ImageTexture.create_from_image(badge)
	canvas.out.put_u16(orders.size())
	for order: Array in orders:
		village.biome = biomes[order[0]]
		root.get_node("World").biome = biomes[order[0]]
		var house: Node2D = homes.new()
		var rooms: Node2D = script.new()
		rooms.live = pixels.live
		rooms.glyphs = pixels
		_rooms(canvas, house, rooms, order[0], order[1])
		rooms.free()
		house.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Комнаты — %d домов, картинок %d" % [orders.size(), canvas._images.size()])
	quit(0 if ok else 1)


func _rooms(canvas, house: Node2D, rooms: Node2D, biome: int, style: int) -> void:
	house.style = 7 + rng.randi_range(0, 2) if style == HALL else style
	house.landmark = "hall" if style == HALL else ""
	var number := rng.randi() if rng.randf() < 0.5 else (rng.randi() << 32) ^ rng.randi()
	var budget := rng.randi_range(5, 8) if style in [7, 8, 9] else rng.randi_range(9, 18)
	house.generate(number, budget)
	# Материалы игра помнит по цвету, округлённому до байта. Здесь у каждого дома свои.
	load("res://scripts/core/pixel_canvas.gd")._materials.clear()
	rooms.build(house)
	for value in [biome, house.style, int(style == HALL), budget]:
		canvas.out.put_u8(value)
	canvas.out.put_64(number)
	_layout(canvas.out, rooms)
	# Котик потрогал пару вещей, и они ещё отзываются.
	var game: Node = root.get_node("Game")
	game.day_number = rng.randi_range(1, 60)
	game.time_of_day = rng.randf()
	rooms._t = rng.randf_range(0.0, 300.0)
	var world: Node = root.get_node("World")
	world.world_seed = rng.randi()
	var done: bool = rng.randf() < 0.4
	game.city_board_key = "%d:%d" % [world.world_seed, game.day_number] if done else ""
	canvas.out.put_64(world.world_seed)
	canvas.out.put_u8(int(done))
	canvas.out.put_u8(game.day_number)
	canvas.out.put_double(game.time_of_day)
	canvas.out.put_double(rooms._t)
	canvas.out.put_u8(TOUCHES)
	for _i in TOUCHES:
		var thing: int = rng.randi_range(0, rooms.items.size() - 1)
		var frames: int = rng.randi_range(0, 60)
		var line: String = rooms.interact(rooms.items[thing], null)
		for _frame in frames:
			rooms._process(1.0 / 60.0)
		canvas.out.put_u8(thing)
		canvas.out.put_u8(frames)
		canvas.out.put_utf8_string("" if rooms.items[thing]["kind"] == "shelf" else line)
	rooms._draw()
	canvas.end_list()


## Карта комнат: размер, клетки, дверь, лесенка, кладовка, свободные столбцы этажей, место хозяина и карты,
## вещи и окна.
func _layout(out: StreamPeerBuffer, rooms: Node2D) -> void:
	out.put_u8(rooms.cols)
	out.put_u8(rooms.rows)
	out.put_data(rooms.grid)
	for value: int in [rooms.door_c, rooms.ladder_c, rooms.store.x, rooms.store.y, rooms.host_c, rooms.floors]:
		out.put_8(value)
	for span: Vector2i in rooms.spans:
		out.put_8(span.x)
		out.put_8(span.y)
	out.put_float(rooms.position.x)
	out.put_u8(rooms.items.size())
	for it: Dictionary in rooms.items:
		out.put_utf8_string(it["kind"])
		for key in ["c", "w", "f"]:
			out.put_u8(it[key])
	out.put_u8(rooms.windows.size())
	for r: Rect2 in rooms.windows:
		for side in [r.position.x, r.position.y, r.size.x, r.size.y]:
			out.put_float(side)

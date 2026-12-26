extends SceneTree
## Эталон домиков для ядра на Rust (ADR-037): фасад каждого стиля во всех краях, то, что поверх
## него шевелится, ночные окна и уступы с приставной лестницей (scripts/entities/village_house.gd).
## Сверяет engine/examples/verify_houses.rs.
##
##   python3 -B tools/engine_check.py houses

const SEED := 31337
const OUTPUT := "res://engine/target/houses.bin"
## Домов каждого стиля в крае. Срубы наряжаются по-разному, их больше.
const EACH := 2
const CABINS := 6
## После стилей из VillageHouse.STYLES — ратуша.
const HALL := 11

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В режиме --script эти классы обращаются к автозагрузкам, поэтому грузим их здесь.
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	Recorder.pen = canvas
	rng.seed = SEED
	var pixels: GDScript = Recorder.open("res://scripts/core/pixel_canvas.gd", {
		"var target: CanvasItem": "var target",
		"static func live(canvas: CanvasItem) -> PixelCanvas:\n\tvar pc: PixelCanvas = PixelCanvas.new()":
				"static func live(canvas):\n\tvar pc = new()",
	})
	var script: GDScript = Recorder.open_node("res://scripts/entities/village_house.gd", {
		"PixelCanvas.can_draw()": "true",
		"PixelCanvas.live(self)": "live.call(Pen.pen)",
		"var lc: PixelCanvas = PixelCanvas.live(_win_glow)": "var lc = live.call(Pen.pen)",
		"var cv = null": "var cv = null\nvar live: Callable",
		"interior.build(self)": "interior.build(null)",
	})
	var village: GDScript = load("res://scripts/world/village.gd")
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	var orders: Array = []
	for biome in biomes.size():
		village.biome = biomes[biome]
		for style in HALL + 1:
			var house: Node2D = script.new()
			house.style = mini(style, HALL - 1)
			for _i in CABINS if house.cabin() else EACH:
				orders.append([biome, style])
			house.free()
	canvas.out.put_u16(orders.size())
	for order: Array in orders:
		village.biome = biomes[order[0]]
		var house: Node2D = script.new()
		house.live = pixels.live
		_house(canvas, house, order[0], order[1])
		house.free()
	var lamp: Node2D = Recorder.open_node("res://scripts/entities/village_lamp.gd", {"PixelCanvas.can_draw()": "true"}).new()
	for side in [1, -1]:
		lamp.side = side
		lamp._draw()
		canvas.end_list()
	lamp.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Домики — %d, картинок %d" % [orders.size(), canvas._images.size()])
	quit(0 if ok else 1)


func _house(canvas, house: Node2D, biome: int, style: int) -> void:
	house.style = 7 + rng.randi_range(0, 2) if style == HALL else style
	house.landmark = "hall" if style == HALL else ""
	var number := rng.randi() if rng.randf() < 0.5 else (rng.randi() << 32) ^ rng.randi()
	var budget := rng.randi_range(5, 8) if style in [7, 8, 9] else rng.randi_range(9, 18)
	house.generate(number, budget)
	# Материалы игра помнит по цвету, округлённому до байта. Здесь у каждого дома свои.
	load("res://scripts/core/pixel_canvas.gd")._materials.clear()
	house._bake_outside(house.pal)
	house._t = rng.randf_range(0.0, 300.0)
	house._spire_checked = house._t
	house._spire_left = rng.randf() < 0.5
	if style == 5:
		house.well_lid = Rect2(160.0, -96.0, 32.0, 4.0)
	root.get_node("Game").time_of_day = rng.randf()
	for value in [biome, house.style, int(style == HALL), budget, int(house._spire_left)]:
		canvas.out.put_u8(value)
	canvas.out.put_64(number)
	canvas.out.put_double(house._t)
	canvas.out.put_double(root.get_node("Game").time_of_day)
	house._draw()
	canvas.end_list()
	house._draw_window_glow()
	canvas.end_list()
	house.well_lid = Rect2()   # Крышка колодца — уступ улицы, а не дома.
	var snowy: Array = []
	var ledges: Array = house._local_ledges(snowy)
	canvas.out.put_u8(ledges.size())
	for i in ledges.size():
		canvas.out.put_u8(int(i in snowy))
		canvas.out.put_u8(ledges[i].size())
		for point: Vector2 in ledges[i]:
			canvas.out.put_float(point.x)
			canvas.out.put_float(point.y)

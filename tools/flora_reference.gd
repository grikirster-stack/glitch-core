extends SceneTree
## Эталон растений и лиан для ядра на Rust (ADR-037): картинки PixelFlora и всё, что рисует
## Plant._draw во всех краях — ростки, юные деревья и взрослые с плодами, у обрывов, когда их
## трясут, и коровку на воде.
## Сверяет engine/examples/verify_flora.rs.
##
##   python3 -B tools/ci_tool.py res://tools/flora_reference.gd --quit-after 2

const SEED := 31337
const OUTPUT := "res://engine/target/flora.bin"
const PLANTS := 9000
const VINES := 400
## Порядок — engine/src/worldgen/plants.rs, PlantKind.
const KINDS: Array[String] = ["sakura", "apple", "bush", "palm", "spruce", "mushroom", "rubber", "wheat", "nest", "cow",
		"boletus"]

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В режиме --script эти классы обращаются к автозагрузкам, поэтому грузим их здесь.
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	Recorder.pen = canvas
	rng.seed = SEED
	_plants(Recorder, canvas)
	_vines(Recorder, canvas)
	_world(canvas)
	var ok: bool = canvas.save(OUTPUT)
	print("Растения — %d, лианы — %d, картинок %d" % [PLANTS, VINES, canvas._images.size()])
	quit(0 if ok else 1)


func _plants(Recorder: GDScript, canvas) -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.game_time = 1000.0
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	# Живой пиксельный холст пишет туда же. Белку пока не переносим.
	var pixels: GDScript = Recorder.open("res://scripts/core/pixel_canvas.gd", {
		"var target: CanvasItem": "var target",
		"static func live(canvas: CanvasItem) -> PixelCanvas:\n\tvar pc: PixelCanvas = PixelCanvas.new()":
				"static func live(canvas):\n\tvar pc = new()",
	})
	var flora: GDScript = Recorder.open("res://scripts/world/pixel_flora.gd")
	var script: GDScript = Recorder.open_node("res://scripts/entities/plant.gd", {
		"PixelCanvas.can_draw()": "true",
		"PixelCanvas.live(self)": "live.call(Pen.pen)",
		"PixelFlora.draw_flower(self,": "flower.call(Pen.pen,",
		"if has_squirrel():\n\t\t\t_draw_squirrel": "if false:\n\t\t\t_draw_squirrel",
		"var cv = null": "var cv = null\nvar live: Callable\nvar flower: Callable",
	})
	for kind in KINDS:
		canvas.out.put_u8(int(script.info(kind)["max"]))
	canvas.out.put_u16(PLANTS)
	for i in PLANTS:
		var plant: Node2D = script.new()
		plant.live = pixels.live
		plant.flower = flora.draw_flower
		var biome := rng.randi_range(0, biomes.size() - 1)
		var kind := i % KINDS.size()
		world.biome = biomes[biome]
		plant.kind = KINDS[kind]
		plant.index = rng.randi_range(0, 60)
		plant.fruit = rng.randi_range(0, int(plant.info(plant.kind)["max"]))
		plant._seen = true
		plant._t = rng.randf_range(0.0, 300.0)
		plant._shake = rng.randf_range(0.0, 0.6) if rng.randf() < 0.3 else 0.0
		plant._span_rev = world.solid_rev
		plant._span = _ground()
		plant.born = -1.0 if rng.randf() < 0.6 else game.game_time - rng.randf_range(0.0, plant.info(plant.kind)["grow"])
		plant.floating = plant.kind == "cow" and rng.randf() < 0.5
		for value in [biome, kind, plant.index, plant.fruit]:
			canvas.out.put_u8(value)
		canvas.out.put_float(plant._span.x)
		canvas.out.put_float(plant._span.y)
		canvas.out.put_double(plant._t)
		canvas.out.put_double(roundf(sin(plant._t * 30.0) * plant._shake * 3.0))
		canvas.out.put_double(plant.growth())
		canvas.out.put_u8(int(plant.floating))
		plant._draw()
		canvas.end_list()
		plant.free()


## Чаще всего земля вокруг ровная, иногда корень стоит у обрыва или на одной клетке.
func _ground() -> Vector2:
	if rng.randf() < 0.05:
		return Vector2.ZERO
	return Vector2(-8.0 - 16.0 * rng.randi_range(0, 3), 8.0 + 16.0 * rng.randi_range(0, 3))


func _vines(Recorder: GDScript, canvas) -> void:
	var script: GDScript = Recorder.open_node("res://scripts/entities/liana_layer.gd")
	var layer: Node2D = script.new()
	canvas.out.put_u16(VINES)
	for i in VINES:
		var top := Vector2(rng.randi_range(0, 639) * 16.0 + 8.0, rng.randi_range(0, 170) * 16.0)
		var cells := rng.randi_range(1, 24)
		layer._t = rng.randf_range(0.0, 300.0)
		canvas.out.put_float(top.x)
		canvas.out.put_float(top.y)
		canvas.out.put_u8(cells)
		canvas.out.put_u8(i % 256)
		canvas.out.put_double(layer._t)
		layer._vine(top, cells, i % 256)
		canvas.end_list()
	layer.free()


## Готовый мир, где на пути лиан копают и ставят блоки: какие куски ещё висят и сколько земли
## под каждым растением.
func _world(canvas) -> void:
	var world: Node = root.get_node("World")
	var shadow: GDScript = load("res://scripts/core/ground_shadow.gd")
	world.blind = true
	world.biome = "meadow"
	world.generate(SEED)
	var tiles := [IDs.T.AIR, IDs.T.STONE, IDs.T.LEAVES, IDs.T.DOOR_OPEN, IDs.T.WATER, IDs.T.FOLIAGE]
	for liana: Vector3i in world.lianas:
		for step in rng.randi_range(0, 3):
			var y: int = liana.y + rng.randi_range(-1, liana.z)
			world.tiles[y * world.W + liana.x] = tiles[rng.randi_range(0, tiles.size() - 1)]
	for plant in world.plants:
		var cell: Vector2i = world.world_to_cell(plant.home_pos)
		if rng.randf() < 0.3:
			world.tiles[cell.y * world.W + cell.x + rng.randi_range(-3, 3)] = IDs.T.AIR
	canvas.out.put_data(world.tiles)
	canvas.out.put_u16(world.lianas.size())
	for i in world.lianas.size():
		var runs: Array = world.liana_runs(i)
		canvas.out.put_u8(runs.size())
		for run: Vector2i in runs:
			canvas.out.put_u8(run.x)
			canvas.out.put_u8(run.y)
	canvas.out.put_u16(world.plants.size())
	for plant in world.plants:
		var cell: Vector2i = world.world_to_cell(plant.home_pos)
		var span: Vector2 = shadow.span(cell.x, cell.y, 3)
		canvas.out.put_float(span.x)
		canvas.out.put_float(span.y)

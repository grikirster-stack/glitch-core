extends SceneTree
## Лепестки, листья и споры (ADR-037). Plant._process ведёт частицы, а прямоугольники
## из Plant._draw_petals вместо отправки в RenderingServer идут в запись.

const OUTPUT := "res://engine/target/petals.bin"
const FRAMES := 420
const DELTAS := [1.0 / 60.0, 1.0 / 30.0, 1.0 / 60.0, 1.0 / 24.0, 0.05]
const FORMS := [
	["sakura", 0, "meadow"], ["sakura", 2, "meadow"],
	["apple", 0, "meadow"], ["apple", 1, "city"],
	["spruce", 0, "snow"], ["spruce", 0, "forest"], ["spruce", 1, "forest"], ["spruce", 2, "forest"],
	["mushroom", 0, "mushroom"], ["mushroom", 1, "mushroom"], ["mushroom", 2, "mushroom"],
	["rubber", 1, "meadow"],
]

var canvas
var game: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	canvas = Recorder.new()
	Recorder.pen = canvas
	# В headless нужны настоящие центр кроны и палитра PixelFlora.tree.
	var script: GDScript = Recorder.open_node("res://scripts/entities/plant.gd", {
		"var cv = null": "var cv = null\nvar eye: Vector2\nvar on_screen: bool\nvar crop: int",
		"UI.eye()": "eye",
		"Game.flora_at(index)": "crop",
		"OnScreen.sees(self, DRAWN)": "on_screen",
		"PixelFlora.can_bake()": "true",
		"if not _petal_item.is_valid() and PixelCanvas.can_draw():": "if false:",
		"if _petal_item.is_valid():\n\t\t_draw_petals()": "_draw_petals()",
		"RenderingServer.canvas_item_clear(_petal_item)": "pass",
		"RenderingServer.canvas_item_add_rect(_petal_item, ": "Pen.pen.draw_rect(",
	})
	game = root.get_node("Game")
	var world := root.get_node("World")
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	var atelier: GDScript = load("res://scripts/core/atelier.gd")
	var dna: GDScript = load("res://scripts/core/dna.gd")
	canvas.out.put_u16(FORMS.size() * 2)
	canvas.out.put_u16(FRAMES)
	for i in FORMS.size():
		var form: Array = FORMS[i]
		world.biome = form[2]
		var patch: int = dna.from_patch(atelier.guide_cells(i % atelier.guide_count()))
		for genes in [0, dna.with_coat(patch, i)]:
			var plant: Node2D = script.new()
			plant.kind = form[0]
			plant.index = i * 6 + int(form[1])
			plant._rng.seed = 104729 * (plant.index + 1)   # Plant.create
			plant.dna = genes
			plant.position = Vector2(288, 320)
			plant._span_rev = world.solid_rev
			root.add_child(plant)
			plant.set_process(false)
			_case(plant, biomes.find(world.biome))
			plant.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Лепестки — %d деревьев по %d кадров в %s" % [FORMS.size() * 2, FRAMES, OUTPUT])
	quit(0 if ok else 1)


func _case(plant: Node2D, biome: int) -> void:
	var out: StreamPeerBuffer = canvas.out
	out.put_utf8_string(plant.kind)
	out.put_utf8_string(plant.variant())
	out.put_u8(biome)
	out.put_u16(plant.index)
	out.put_64(plant.dna)
	out.put_float(plant.position.x)
	out.put_float(plant.position.y)
	game.game_time = 500.0
	var full: int = plant.info(plant.kind)["max"]
	plant.crop = full
	for frame in FRAMES:
		var dt: float = DELTAS[frame % DELTAS.size()]
		game.game_time += dt
		# Вне экрана рядом с героем лепестки продолжают падать. С 900 пикселей
		# замирает и время дерева. Сбор вдалеке оно заметит только при возвращении.
		var distance := 0.0
		if frame >= 70 and frame < 88:
			distance = 899.75
		elif frame >= 88 and frame < 105:
			distance = 900.0
		elif frame >= 105 and frame < 120:
			distance = 1050.0
		plant.eye = plant.position + Vector2(distance, 0.0)
		plant.on_screen = distance == 0.0
		match frame:
			22, 24, 98, 337:
				plant.crop -= 1
			54, 309:
				plant.crop = full
			240:
				plant.alive = false
				plant.crop = 0
			260:
				plant.alive = true
				plant.born = game.game_time - float(plant.info(plant.kind)["grow"]) + 0.75
		var hit := frame == 15 or frame == 206 or frame == 391
		if hit:
			plant.shake()
		plant._process(dt)
		out.put_double(dt)
		out.put_double(game.game_time)
		out.put_double(plant.born)
		out.put_u8(int(plant.alive))
		out.put_u8(plant.crop)
		out.put_u8(int(hit))
		out.put_float(plant.eye.x)
		out.put_float(plant.eye.y)
		out.put_u8(int(plant.on_screen))
		out.put_double(plant._t)
		out.put_double(roundf(sin(plant._t * 30.0) * plant._shake * 3.0))
		canvas.end_list()

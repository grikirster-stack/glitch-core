extends SceneTree
## Эталон для ядра на Rust (ADR-037): всё, что стоит на улице, во дворе и в диких местах, —
## таблички, указатель, колокольчик, фонтан, мачты, канатка, мурозавр, стойки курорта, обломок в небе
## и конверт над терминалом. И где это стоит, в каком слое и в каком порядке. Сверяет
## engine/examples/verify_street.rs.
##
##   python3 -B tools/engine_check.py street

const SEED := 31337
const OUTPUT := "res://engine/target/street.bin"
const ENTITIES := "res://scripts/entities/"

var rng := RandomNumberGenerator.new()
var canvas
var recorder: GDScript


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В режиме --script эти классы обращаются к автозагрузкам, поэтому грузим их здесь.
	recorder = load("res://engine/tools/draw_recorder.gd")
	canvas = recorder.new()
	recorder.pen = canvas
	rng.seed = SEED
	_record(_inner("RuinSign", {}).new())
	_signposts()
	_record(recorder.open_node(ENTITIES + "yard_bell.gd").new())
	_masts()
	_envelopes()
	_murosaur()
	_fountain()
	_cableway()
	_ski_posts()
	_worlds()
	var ok: bool = canvas.save(OUTPUT)
	print("Улица записана, картинок %d" % canvas._images.size())
	quit(0 if ok else 1)


func _record(node: Node2D) -> void:
	node._draw()
	canvas.end_list()
	node.free()


## Табличка и обломок — классы внутри World, вырезаем их текст.
func _inner(name: String, swaps: Dictionary) -> GDScript:
	var source := FileAccess.get_file_as_string("res://scripts/autoload/world.gd").replace("\r\n", "\n")
	var body := RegEx.create_from_string("(?m)^class %s (extends Node2D):\n((?:\t.*\n|\n)+)" % name).search(source)
	var inner := "%s\n%s" % [body.get_string(1), body.get_string(2).replace("\n\t", "\n").trim_prefix("\t")]
	return recorder._compile(name, recorder._with_pen(inner), swaps)


func _signposts() -> void:
	var script: GDScript = recorder.open_node(ENTITIES + "yard_signpost.gd")
	for ways: Array in [[], [1], [-1, 1], [1, -1], [-1, -1]]:
		var post: Node2D = script.new()
		for way: int in ways:
			post.boards.append({"text": "", "dir": way, "mark": ""})
		canvas.out.put_u8(ways.size())
		for way: int in ways:
			canvas.out.put_u8(int(way > 0))
		_record(post)


func _masts() -> void:
	var script: GDScript = recorder.open_node(ENTITIES + "city_mast.gd")
	for i in 40:
		var mast: Node2D = script.new()
		mast.height = rng.randi_range(1, 30) * 16.0
		mast.shaft = i % 2 == 1
		canvas.out.put_double(mast.height)
		canvas.out.put_u8(int(mast.shaft))
		_record(mast)


## Конверт над терминалом подпрыгивает, как стучит тот, кого ищут.
func _envelopes() -> void:
	var script: GDScript = recorder.open_node("res://scripts/world/letter_marks.gd", {
		"if _seen(c):": "if true:",
		"World.cell_to_world(c)": "Vector2.ZERO",
	})
	for i in 60:
		var marks: Node2D = script.new()
		marks.cells.append(Vector2i.ZERO)
		marks._t = i * 0.02 if i < 57 else rng.randf_range(1.2, 3.0)
		canvas.out.put_double(marks._t)
		_record(marks)


func _murosaur() -> void:
	var script: GDScript = recorder.open_node(ENTITIES + "murosaur.gd", {"PixelCanvas.can_draw()": "true"})
	for part in 2:
		var bones: Node2D = script.new()
		bones.part = part
		_record(bones)


func _fountain() -> void:
	var script: GDScript = recorder.open_node(ENTITIES + "village_fountain.gd", {
		"PixelCanvas.can_draw()": "true",
		"_glow.draw_": "Pen.pen.draw_",
	})
	root.get_node("Game").time_of_day = 0.9
	for i in 200:
		var fountain: Node2D = script.new()
		fountain._t = rng.randf_range(0.0, 300.0)
		fountain._phase = int(fountain._t * 10.0)
		fountain.flowers = i % 7
		canvas.out.put_double(fountain._t)
		canvas.out.put_u8(fountain.flowers)
		# Струя, брызги и радуга: 0 — ничего, дальше виды VillageFountain.Ev по порядку.
		var shown: int = i % 5
		canvas.out.put_u8(shown)
		if shown > 0:
			fountain.play(shown - 1, fountain.flowers)
		var steps: int = rng.randi_range(0, 40)
		canvas.out.put_u8(steps)
		for step in steps:
			var delta: float = rng.randf_range(0.004, 0.1)
			canvas.out.put_double(delta)
			fountain._process(delta)
		canvas.out.put_double(fountain._t)
		fountain._draw()
		canvas.end_list()
		fountain._draw_glow()
		canvas.end_list()
		fountain.free()


func _cableway() -> void:
	var script: GDScript = recorder.open_node("res://scripts/world/cableway.gd", {
		"_front.draw_": "Pen.pen.draw_",
		"PixelCanvas.draw_glyphs(_front, ": "glyphs.draw_glyphs(Pen.pen, ",
		"PixelCanvas.can_draw()": "true",
		"if powered(cab):": "if lit:",
		"var _front: Node2D = null": 'var _front: Node2D = null\nvar lit := false\n'
				+ 'static var glyphs = Pen.open("res://scripts/core/pixel_canvas.gd")',
	})
	for i in 40:
		var line: Node2D = script.new()
		var from := Vector2i(rng.randi_range(70, 570), rng.randi_range(10, 150))   # и опоры, и гондола внутри мира
		var to := from + Vector2i(rng.randi_range(-60, 60), rng.randi_range(-20, 20))
		line.links = {from: [to], to: [from]}
		var share: float = 0.0 if i < 10 else rng.randf()
		var cab := {"id": 1, "a": from, "b": to, "f": share, "goal": from, "st": i / 2 % 2, "wait": 0.0}
		var load: int = maxi(0, rng.randi_range(-20, Balance.CABIN_CARGO))
		cab["cargo"] = [[IDs.I.COAL, load, 0]]
		line.cabins = [cab]
		line.lit = i % 2 == 1
		for value in [from.x, from.y, to.x, to.y]:
			canvas.out.put_32(value)
		for value in [int(line.lit), cab["st"], load]:
			canvas.out.put_u8(value)
		canvas.out.put_double(share)
		line._draw()
		canvas.end_list()
		line._draw_fronts()
		canvas.end_list()
		line.free()


## Стойки курорта, под которым копают и строят.
func _ski_posts() -> void:
	var world := _world("snow", SEED)
	var script: GDScript = recorder.open_node("res://scripts/world/ski_posts.gd")
	var place: Node2D = world.ski_posts
	canvas.out.put_64(SEED)
	canvas.out.put_u8(60)
	for i in 60:
		var x: int = place._x0 + world.SKI_POSTS[rng.randi_range(0, 5)]
		var y: int = place._gy - rng.randi_range(-1, world.SKI_ARCH + 1)
		var id: int = [IDs.T.AIR, IDs.T.AIR, IDs.T.STONE, IDs.T.STONE, IDs.T.PLANKS][rng.randi_range(0, 4)]
		world.set_tile(x, y, id)
		for value in [x, y, id]:
			canvas.out.put_32(value)
		var posts: Node2D = script.new()
		posts.setup(place._x0, place._gy)
		posts._shown = posts.standing()
		_record(posts)


func _world(biome: String, seed_value: int) -> Node:
	var world: Node = root.get_node("World")
	load("res://scripts/core/save.gd")._clear_world_nodes()
	# Кадров здесь нет, и двор прошлого мира сам не уйдёт.
	for old: Variant in [world.yard_bell, world.yard_signpost]:
		if is_instance_valid(old):
			old.free()
	world.blind = true
	world.biome = biome
	# Мир сам себе дом: имена на табличках — от его сида.
	root.get_node("Game").voyage.home_seed = seed_value
	world.generate(seed_value)
	return world


## Что стоит в мирах. Дома, фонари и мачты — в том порядке, в каком их поставили: крыша
## заходит на фонарь. Остальное не пересекается, порядок у него любой. Последним — обломок:
## силуэт, пока котик подходит и уходит.
func _worlds() -> void:
	var wreck_script := _inner("SkyWreck", {
		"if lit <= 0.01:": "if true:",
		"UI.eye()": "hero_at",
		"var announced: bool = false": "var announced: bool = true\nvar hero_at := Vector2.ZERO",
	})
	var places: Array = load("res://scripts/world/biomes.gd").ORDER.map(func(biome: String) -> Array: return [biome, 3])
	# Двор есть только в лугах, канатка — в городе: им по второму миру.
	places.append_array([["meadow", SEED], ["city", SEED]])
	canvas.out.put_u8(places.size())
	for place: Array in places:
		var world := _world(place[0], place[1])
		var street := PackedStringArray()
		var other := PackedStringArray()
		for node: Node in world.get_children():
			var words := "" if node.is_queued_for_deletion() else _words(node)
			if words == "":
				continue
			var at := "%d %d слой %d: " % [node.position.x, node.position.y, node.z_index]
			(street if node.z_index == 1 else other).append(at + words)
			if words == "дом" and node.well_lid.has_area():
				other.append("%d %d слой %d: крышка" % [node.well_lid.position.x, node.well_lid.position.y, node.z_index])
		other.sort()
		canvas.out.put_utf8_string(place[0])
		canvas.out.put_64(place[1])
		canvas.out.put_utf8_string("\n".join(street + other))
		_wreck(wreck_script, world.sky_cache["wreck"])


## Вид вещи и её слова. Жителей, растения и постройки сверяют другие эталоны.
func _words(node: Node) -> String:
	var script: Script = node.get_script()
	match "" if script == null else script.resource_path.get_file():
		"murosaur.gd":
			return ["скелет", "рёбра"][node.part]
		"village_house.gd":
			return "дом"
		"village_lamp.gd":
			return "фонарь %d" % node.side
		"city_mast.gd":
			return "%s %d" % ["лифт" if node.shaft else "мачта", node.height]
		"village_fountain.gd":
			return "фонтан"
		"yard_signpost.gd":
			var lines := PackedStringArray()
			for board: Dictionary in node.boards:
				lines.append(node.line_of(board))
			return "указатель " + ", ".join(lines)
		"yard_bell.gd":
			return "колокольчик"
	if "announced" in node and "recorder" in node:
		return "обломок %s" % node.title
	if "announced" in node:
		return "табличка %s | %s" % [node.title, node.notice if node.notice != "" else "Руина: «%s»" % node.title]
	return ""


func _wreck(script: GDScript, real: Node2D) -> void:
	var wreck: Node2D = script.new()
	for field: String in ["cells", "bounds", "recorder", "position", "haze"]:
		wreck.set(field, real.get(field))
	for i in 40:
		wreck.hero_at = wreck.bounds.get_center() + Vector2(rng.randf_range(-260.0, 260.0), rng.randf_range(-190.0, 190.0))
		var step := rng.randf_range(0.01, 0.2)
		wreck._process(step)
		for value: float in [wreck.hero_at.x, wreck.hero_at.y, step]:
			canvas.out.put_double(value)
		wreck._draw()
		canvas.end_list()
	wreck.free()

extends SceneTree
## Эталон рисунка котика для ядра на Rust (ADR-037): что рисует Avatar.draw на всех окрасах,
## головах, одёжке и рюкзаках в случайных позах, в том числе на санках, лыжах и доске, и куда
## ложится тень GroundShadow.
## Сверяет engine/examples/verify_cat.rs.
##
##   python3 -B tools/ci_tool.py res://tools/cat_reference.gd --quit-after 2

const SEED := 31337
const OUTPUT := "res://engine/target/cat.bin"
const SHADOWS := 6000

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	var cats := _cats(Recorder, canvas)
	_shadows(Recorder, canvas)
	var ok: bool = canvas.save(OUTPUT)
	print("Котики — %d рисунков, %d теней" % [cats, SHADOWS])
	quit(0 if ok else 1)


func _cats(Recorder: GDScript, canvas) -> int:
	var avatar: GDScript = Recorder.open("res://scripts/core/avatar.gd")
	var style: GDScript = load("res://scripts/world/biome_style.gd")
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	rng.seed = SEED
	var looks: Array[int] = []
	for coat in 16:
		for head in 4:
			for wear in 5:
				for pack in 4:
					looks.append(coat | (head + 4) << 4 | wear << 8 | pack << 12)
	# Номера шлемов скафандра и вариантов из будущих версий.
	for i in 600:
		looks.append(rng.randi_range(0, 0xFFFF))
	canvas.out.put_u16(looks.size())
	for look in looks:
		var facing := 1 if rng.randf() < 0.5 else -1
		var walk := rng.randf_range(0.0, 200.0)
		var breath := rng.randf_range(0.0, 200.0)
		var speed: float = [0.0, rng.randf_range(0.0, 0.4), rng.randf_range(0.3, 1.6)][rng.randi_range(0, 2)]
		var air := rng.randf() < 0.2
		var work := rng.randf() < 0.2
		var crouch := rng.randf() < 0.2
		var stance: int = rng.randi_range(1, 6) if rng.randf() < 0.4 else 0
		var hurt: float = rng.randf() if rng.randf() < 0.2 else 0.0
		var tint := Color(rng.randf(), rng.randf(), rng.randf())
		var share: float = rng.randf() if rng.randf() < 0.2 else 0.0
		var impostor := rng.randi_range(-6, 1)
		var biome := rng.randi_range(-3, biomes.size() - 1)
		var apron := rng.randf() < 0.15
		var apron_color := Color(rng.randf(), rng.randf(), rng.randf())

		canvas.out.put_u16(look)
		canvas.out.put_u8(1 if facing > 0 else 0)
		for value in [walk, breath, speed, hurt, share]:
			canvas.out.put_double(value)
		for flag in [air, work, crouch, apron]:
			canvas.out.put_u8(int(flag))
		for color: Color in [tint, apron_color]:
			for part in [color.r, color.g, color.b, color.a]:
				canvas.out.put_float(part)
		canvas.out.put_u8(maxi(impostor, -1) + 1)
		canvas.out.put_u8(maxi(biome, -1) + 1)
		canvas.out.put_u8(stance)

		var outfit: Dictionary = style.outfit(biomes[biome]).duplicate() if biome >= 0 else {}
		if apron:
			outfit["body"] = "apron"
			outfit["apron"] = apron_color
		var state := {"shadow": false, "flash": hurt, "breath": breath, "outfit": outfit}
		if share > 0.0:
			state["tint"] = tint
			state["tint_k"] = share
		if impostor >= 0:
			state["impostor"] = true
			state["lit"] = impostor == 1
		var lay: Dictionary = avatar.layout(look, facing, walk, breath, speed, air, work, stance)
		if crouch:
			lay = lay.duplicate()
			avatar.squash(lay)
		avatar.draw(canvas, lay, look, state)
		canvas.end_list()
	return looks.size()


func _shadows(Recorder: GDScript, canvas) -> void:
	var world: Node = root.get_node("World")
	var shadow: GDScript = Recorder.open("res://scripts/core/ground_shadow.gd")
	world.blind = true
	world.biome = "snow"
	world._generate_terrain(SEED)
	rng.seed = SEED
	# Горки, полублоки и карнизы у самой поверхности.
	var shapes := [IDs.T.SNOW_RAMP_R, IDs.T.SNOW_RAMP_L, IDs.T.SNOW_HALF, IDs.T.STONE, IDs.T.AIR, IDs.T.LEAVES]
	for x in world.W:
		for y in range(world.surface[x] - 5, world.surface[x] + 2):
			if rng.randf() < 0.2:
				world.tiles[y * world.W + x] = shapes[rng.randi_range(0, shapes.size() - 1)]
	canvas.out.put_data(world.tiles)
	canvas.out.put_u16(SHADOWS)
	for i in SHADOWS:
		var x := rng.randf_range(-8.0, world.W * 16.0 + 8.0)
		var ground: int = world.surface[clampi(int(x / 16.0), 0, world.W - 1)]
		var feet := Vector2(x, ground * 16.0 + rng.randf_range(-150.0, 30.0))
		if rng.randf() < 0.4:
			feet.y = roundf(feet.y / 16.0) * 16.0
		var grounded := rng.randf() < 0.4
		var width: float = [14.0, 14.0, 24.0, 7.0, 40.0][rng.randi_range(0, 4)]
		canvas.out.put_float(feet.x)
		canvas.out.put_float(feet.y)
		canvas.out.put_u8(int(grounded))
		canvas.out.put_float(width)
		shadow.draw(canvas, feet, grounded, width)
		canvas.end_list()

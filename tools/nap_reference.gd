extends SceneTree
## Эталон рисунка котика целиком для ядра на Rust (ADR-037): веки и «z» уставшего, котик на боку и «z Z» спящего,
## санки, лыжи и доска под лапами, наклон на горке и крыше, сальто, элитры за спиной, сложенные и раскрытые, сачок
## в лапе и пёрышко над головой. За котиками — ночные птицы всех краёв, капли и кляксы «Плюха» и звери из котла,
## и свои, и с чужой головой. Код — тот же, что рисует игру: куски scripts/entities/player.gd, вокруг которых стоят
## заглушки, и scripts/entities/bird.gd, bird_splash.gd. Сверяет engine/examples/verify_nap.rs.
##
##   python3 -B tools/ci_tool.py res://tools/nap_reference.gd --quit-after 2

const SEED := 31337
const OUTPUT := "res://engine/target/nap.bin"
const COUNT := 6000
const BIRDS := 2000
const BLOTS := 1000
const BEASTS := 6000
const PLAYER := "res://scripts/entities/player.gd"
## Рисунок ложится сюда, и от всего котика остаётся только то, что нужно лежащему и лыжнику.
const STUB := """extends Node2D
const Pen := preload("res://engine/tools/draw_recorder.gd")
var cat: Callable
var cat_fx   # в эталоне позы котик без коротких реакций на действия
var layout := {}
var sleep_anim := 0.0
var sleeping := false
var sleepy := false
var facing := 1
var look := 0
var body := Vector2(12.0, 22.0)
var width := 0.0
var on_ground := true
var gear := 0
var ski_trick := 0.0
## Горка под лапами, насколько она ниже ступней, и уклон снежной крыши.
var down := 0
var sink := 0.0
var roof := 0.0
var chest_light := 0
var feather_fall := false
var held := 0
var slash_cd := 0.0
var elytra := false
var gliding := false
var glide_pitch := 0.0
var _breath := 0.0
var _hit_flash := 0.0
var _chest_runs := []
var _hat_runs := []
const HIT_FLASH := 1.0

func tired() -> bool: return sleepy
func ride_gear() -> int: return gear
func body_layout(_ride: int) -> Dictionary: return layout
func roof_snow_dy() -> float: return roof if on_ground else 0.0
func foot_point() -> Vector2: return Vector2.ZERO
func cast(_at: Vector2, _grounded: bool, wide: float) -> void: width = wide
func has_elytra() -> bool: return elytra
func holds_flashlight() -> bool: return false
func _held_id() -> int: return held
func _draw_flashlight(_lay: Dictionary) -> void: pass

func paint() -> void:
"""
## Что из player.gd берётся целиком.
const BORROWED: Array[String] = ["shadow_in_drawing", "shadow_width", "_draw_sleepy_eyes", "_draw_zzz", "_z_glyph", "tricking",
	"ride_stance", "ride_lean", "slope_angle", "ride_xform", "_draw_ski_gear", "_draw_elytra", "_draw_net_hold",
	"_draw_feather_hold"]
const CONSTANTS: Array[String] = ["SKI_FLIP_TIME", "SKI_SPLIT_ANGLE", "RIDE_LEAN", "WING", "WING_FAR", "WING_EDGE", "NET_RING",
	"FEATHER_ROWS", "FEATHER_COLOR"]
## То же для зверей из котла. Чем зверь занят, говорят заглушки, а не мир.
const BEAST := """extends Node2D
const Pen := preload("res://engine/tools/draw_recorder.gd")
var facing := 1
var look := 0
var body := Vector2(12.0, 22.0)
var vel := Vector2.ZERO
var width := 0.0
var on_ground := true
var mix_head := 0
var roar_t := 0.0
var walk_anim := 0.0
var gear := 0
var wet := false
var clings := false
var sunk := false
var side := 0
var _breath := 0.0
var _hit_flash := 0.0
var _ball_squash := 0.0
var _ball_roll := 0.0

func ride_gear() -> int: return gear
func in_water() -> bool: return wet
func squirrel_clings() -> bool: return clings
func body_in_sand() -> bool: return sunk
func _snail_side() -> int: return side
func foot_point() -> Vector2: return Vector2.ZERO
func cast(_at: Vector2, _grounded: bool, wide: float) -> void: width = wide
func _draw_mining_fx(_pivot: Vector2) -> void: pass
"""
## Рисунки зверей в порядке `PotionMix`.
const BEAST_DRAWS: Array[String] = ["_draw_mouse", "_draw_salamander", "_draw_penguin", "_draw_mole", "_draw_snail",
	"_draw_ball", "_draw_squirrel", "_draw_lizard"]
const BEAST_PARTS: Array[String] = ["_mouse_px", "_draw_trex_body", "_draw_mix_head", "_ball_pt", "_ball_rect", "_ball_rows"]
const BEAST_CONSTANTS: Array[String] = ["MOVE_EPS", "BALL_COLOR", "BALL_R", "BALL_SQUASH_TIME", "TREX_SKIN", "TREX_SHADE",
	"TREX_BELLY", "TREX_DARK"]

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	Recorder.pen = canvas
	var avatar: GDScript = Recorder.open("res://scripts/core/avatar.gd")
	var sleeper: Node2D = _sleeper(Recorder).new()
	sleeper.cat = avatar.draw
	var world: Node = root.get_node("World")
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	rng.seed = SEED
	canvas.out.put_u16(COUNT)
	for i in COUNT:
		var biome := rng.randi_range(0, biomes.size() - 1)
		world.biome = biomes[biome]
		sleeper.look = rng.randi_range(0, 0xFFFF)
		sleeper.facing = [-1, 1][rng.randi_range(0, 1)]
		sleeper.sleepy = rng.randf() < 0.6
		sleeper.sleep_anim = [0.0, 0.0, 0.0, 1.0, rng.randf_range(0.05, 0.95)][rng.randi_range(0, 4)]
		sleeper.sleeping = rng.randf() < 0.7
		sleeper._breath = rng.randf_range(0.0, 200.0)
		sleeper._hit_flash = rng.randf() if rng.randf() < 0.2 else 0.0
		var walk := rng.randf_range(0.0, 200.0)
		var speed: float = [0.0, rng.randf_range(0.0, 1.6)][rng.randi_range(0, 1)]
		_mount(sleeper)
		sleeper.elytra = rng.randf() < 0.4
		# На крыльях летят не спящие и без санок под лапами.
		sleeper.gliding = sleeper.elytra and rng.randf() < 0.6 and sleeper.sleep_anim == 0.0
		if sleeper.gliding:
			sleeper.gear = 0
			sleeper.on_ground = false
			sleeper.down = 0
			sleeper.sink = 0.0
			sleeper.ski_trick = 0.0
		sleeper.glide_pitch = rng.randf_range(-1.1, 1.2)
		# С сачком в лапе не едут и не летят, а спускаются на пёрышке — в воздухе.
		sleeper.held = IDs.I.NET if sleeper.gear == 0 and rng.randf() < 0.4 else 0
		sleeper.slash_cd = maxf(0.0, rng.randf_range(-0.4, 0.45))
		sleeper.feather_fall = rng.randf() < 0.3
		var air: bool = sleeper.gliding or not sleeper.on_ground and rng.randf() < 0.7
		var stance: int = sleeper.ride_stance(sleeper.gear) if sleeper.sleep_anim == 0.0 else 0
		sleeper.layout = avatar.layout(sleeper.look, sleeper.facing, walk, sleeper._breath, speed, air, false, stance)
		canvas.out.put_u8(biome)
		canvas.out.put_u16(sleeper.look)
		for flag: bool in [sleeper.facing > 0, sleeper.sleepy, sleeper.sleeping, air, sleeper.on_ground]:
			canvas.out.put_u8(int(flag))
		for value: float in [walk, sleeper._breath, speed, sleeper._hit_flash, sleeper.sleep_anim, sleeper.roof, sleeper.sink]:
			canvas.out.put_double(value)
		canvas.out.put_u16(sleeper.gear)
		canvas.out.put_u8(sleeper.down + 1)
		canvas.out.put_double(sleeper.ski_trick / sleeper.SKI_FLIP_TIME if sleeper.tricking() else 0.0)
		canvas.out.put_u8(int(sleeper.elytra) + int(sleeper.gliding))
		canvas.out.put_double(sleeper.glide_pitch)
		canvas.out.put_u16(sleeper.held)
		canvas.out.put_double(sleeper.slash_cd)
		canvas.out.put_u8(int(sleeper.feather_fall))
		sleeper.width = 0.0   # тень на склоне рисует сам котик
		sleeper.paint()
		canvas.out.put_float(sleeper.width)
		canvas.end_list()
	sleeper.free()
	_draw_birds(Recorder, canvas, avatar, biomes)
	_draw_blots(Recorder, canvas)
	_draw_beasts(canvas)
	var ok: bool = canvas.save(OUTPUT)
	print("Котик со всем, что при нём, — %d рисунков, птиц %d, клякс %d, зверей %d" % [COUNT, BIRDS, BLOTS, BEASTS])
	quit(0 if ok else 1)


## Птица каждого края: дикая, в окрасе котика и силуэтом, как в альбоме.
func _draw_birds(Recorder: GDScript, canvas: RefCounted, avatar: GDScript, biomes: Array) -> void:
	var bird: GDScript = Recorder.open("res://scripts/entities/bird.gd", {"static func paint(c: CanvasItem,": "static func paint(c,"})
	canvas.out.put_u16(BIRDS)
	for i in BIRDS:
		var biome := rng.randi_range(0, biomes.size() - 1)
		var style: Dictionary = BiomeStyle.bird(biomes[biome]).duplicate()
		var kind := rng.randi_range(0, 2)
		var look := rng.randi_range(0, 0xFFFF)
		if kind == 1:
			# То же, что `Player.bird_look`, а от темноты перья бережёт клиент.
			style["body"] = avatar.cat_coat(look)["base"]
			if not bool(style.get("horns", false)):
				style["tufts"] = true
		elif kind == 2:
			for part: String in ["body", "edge", "tip", "eye", "beak"]:
				style[part] = Color(0.0, 0.0, 0.0, 0.55)
		var flap := rng.randf_range(0.0, 100.0)
		var facing: int = [-1, 1][rng.randi_range(0, 1)]
		var hurt := rng.randf() < 0.2
		var swoop := rng.randf() < 0.2
		var zoom := float(rng.randi_range(1, 2))
		var at := Vector2(rng.randi_range(-20, 20), rng.randi_range(-20, 20))
		for number: int in [biome, kind, int(facing > 0), int(hurt), int(swoop), int(zoom)]:
			canvas.out.put_u8(number)
		canvas.out.put_u16(look)
		canvas.out.put_double(flap)
		canvas.out.put_float(at.x)
		canvas.out.put_float(at.y)
		bird.paint(canvas, style, flap, facing, hurt, swoop, zoom, at)
		canvas.end_list()


## Капля и клякса рядом: на земле, на стене, на скате и на котике, свежая и та, что вот-вот высохнет.
func _draw_blots(Recorder: GDScript, canvas: RefCounted) -> void:
	var script: GDScript = Recorder.open_node("res://scripts/entities/bird_splash.gd", {"PixelCanvas.can_draw()": "true"})
	var splash: Node2D = script.new()
	var cat := Node2D.new()
	root.add_child(splash)
	root.add_child(cat)
	canvas.out.put_u16(BLOTS)
	for i in BLOTS:
		var drop: RefCounted = script.Drop.new()
		drop.at = Vector2(rng.randf_range(-40.0, 40.0), rng.randf_range(-40.0, 40.0))
		var mark: RefCounted = script.Mark.new()
		mark.attached = rng.randf() < 0.5
		mark.target = cat
		mark.at = Vector2(rng.randf_range(-40.0, 40.0), rng.randf_range(-40.0, 40.0))
		mark.local_at = mark.at
		mark.splat_at = mark.at + Vector2(rng.randf_range(-3.0, 3.0), rng.randf_range(-3.0, 3.0))
		mark.angle = [0.0, 0.0, PI * 0.5, PI * 0.25, -PI * 0.25, rng.randf_range(-1.2, 1.2)][rng.randi_range(0, 5)]
		mark.size = [1.0, 0.66, 0.80][rng.randi_range(0, 2)]
		mark.pattern = rng.randi_range(0, 400)
		mark.age = [rng.randf_range(0.0, 0.4), rng.randf_range(0.4, 56.0), rng.randf_range(56.0, 60.0)][rng.randi_range(0, 2)]
		canvas.out.put_u8(int(mark.attached))
		canvas.out.put_u16(mark.pattern)
		for value: float in [mark.angle, mark.size, mark.age]:
			canvas.out.put_double(value)
		for point: Vector2 in [drop.at, mark.at, mark.splat_at]:
			canvas.out.put_float(point.x)
			canvas.out.put_float(point.y)
		splash.drops.assign([drop])
		splash.marks.assign([mark])
		splash._draw()
		canvas.end_list()
	splash.free()
	cat.free()


## Звери из котла: стоят, бегут, прыгают, плывут, едут на пузе, держатся за ствол, стену и потолок, рычат. Половина —
## смеси, с чужой головой.
func _draw_beasts(canvas: RefCounted) -> void:
	var source := FileAccess.get_file_as_string(PLAYER).replace("\r\n", "\n")
	var beast: Node2D = _compose(source, BEAST, BEAST_CONSTANTS, BEAST_DRAWS + BEAST_PARTS).new()
	var fx: GDScript = load("res://scripts/ui/glitch_fx.gd")
	canvas.out.put_u16(BEASTS)
	for i in BEASTS:
		var kind := rng.randi_range(1, BEAST_DRAWS.size())
		var head := rng.randi_range(1, BEAST_DRAWS.size())
		beast.mix_head = head if head != kind and rng.randf() < 0.55 else 0
		# Котик — с любой головой, кроме шлемов скафандра: их игра больше не рисует.
		beast.look = rng.randi_range(0, 0xFFFF) & ~0x80 | 0x40
		beast.facing = [-1, 1][rng.randi_range(0, 1)]
		beast.on_ground = rng.randf() < 0.6
		beast.vel = Vector2([0.0, rng.randf_range(-250.0, 250.0)][rng.randi_range(0, 1)], rng.randf_range(-400.0, 400.0))
		if rng.randf() < 0.3:
			beast.vel.y = 0.0
		beast.walk_anim = rng.randf_range(0.0, 200.0)
		beast._breath = rng.randf_range(0.0, 200.0)
		beast._hit_flash = float(rng.randf() < 0.2)
		beast.roar_t = rng.randf_range(0.01, 0.9) if rng.randf() < 0.3 else 0.0
		fx.calm = rng.randf() < 0.3
		beast.gear = IDs.I.SLED if rng.randf() < 0.3 else 0
		beast.wet = rng.randf() < 0.4
		beast.clings = rng.randf() < 0.3
		beast.sunk = rng.randf() < 0.4
		beast.side = rng.randi_range(-1, 2)
		beast._ball_squash = maxf(0.0, rng.randf_range(-0.12, 0.12))
		beast._ball_roll = [0.0, rng.randf_range(0.0, TAU)][rng.randi_range(0, 1)]
		beast.body.y = 10.0 if kind == 1 else 22.0
		for number: int in [kind, beast.mix_head, beast.side + 1]:
			canvas.out.put_u8(number)
		canvas.out.put_u16(beast.look)
		for flag: bool in [beast.facing > 0, beast.on_ground, beast._hit_flash > 0.0, fx.calm, beast.gear != 0, beast.wet,
				beast.clings, beast.sunk]:
			canvas.out.put_u8(int(flag))
		for value: float in [beast.vel.x, beast.vel.y, beast.walk_anim, beast._breath, beast.roar_t, beast._ball_squash, beast._ball_roll]:
			canvas.out.put_double(value)
		beast.width = 0.0
		beast.call(BEAST_DRAWS[kind - 1])
		canvas.out.put_double(beast.width)
		canvas.end_list()
	fx.calm = false
	beast.free()


## Где котик стоит и на чём едет.
func _mount(cat: Node2D) -> void:
	cat.gear = [0, IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD][rng.randi_range(0, 3)]
	cat.on_ground = rng.randf() < 0.6
	cat.ski_trick = 0.0 if cat.on_ground else maxf(0.0, rng.randf_range(-0.2, 1.0))
	cat.down = rng.randi_range(-1, 1) if cat.on_ground else 0
	cat.sink = rng.randf_range(0.0, 8.0) if cat.on_ground and cat.down != 0 else 0.0
	cat.roof = rng.randf_range(-2.0, 2.0) if rng.randf() < 0.3 else 0.0


## Середина Player._draw — от сна до пузырьков под водой — и всё, что она зовёт ради него.
func _sleeper(Recorder: GDScript) -> GDScript:
	var source := FileAccess.get_file_as_string(PLAYER).replace("\r\n", "\n")
	var from := source.find("\tvar lie: float = sleep_anim\n")
	var to := source.find("\t# Под водой — пузырьки", from)
	assert(from > 0 and to > from, "Player._draw теперь другой")
	return _compose(source, STUB + source.substr(from, to - from) + "\n", CONSTANTS, BORROWED)


## Узел из заглушек, констант player.gd и его функций. Рисует он в запись.
func _compose(source: String, stubs: String, constants: Array[String], functions: Array[String]) -> GDScript:
	var code := stubs.replace("\r\n", "\n")
	for name in constants:
		var from := source.find("\nconst %s: " % name)
		assert(from > 0, "В player.gd нет " + name)
		var to := source.find("\n", from + 1)
		while source.substr(from, to - from).count("[") > source.substr(from, to - from).count("]"):
			to = source.find("\n", to + 1)   # список на несколько строк
		code = code.replace("extends Node2D\n", "extends Node2D\n" + source.substr(from + 1, to - from))
	for name in functions:
		var from := source.find("\nfunc %s(" % name)
		assert(from > 0, "В player.gd нет " + name)
		code += source.substr(from, source.find("\n\n\n", from) - from) + "\n"
	code = code.replace("GroundShadow.draw(self,", "cast(").replace("Avatar.draw(self,", "cat.call(Pen.pen,")
	code = code.replace("World.slope_down_dir(foot_point())", "down").replace("World.slope_sink(foot_point())", "sink")
	var brush := RegEx.create_from_string("(?<![\\w.])(draw_(?:rect|line|colored_polygon|set_transform|set_transform_matrix)\\()")
	var script := GDScript.new()
	script.source_code = brush.sub(code, "Pen.pen.$1", true)
	assert(script.reload() == OK, "Рисунок из player.gd не собрался")
	return script

extends SceneTree
## Эталон рисунка сонного котика для ядра на Rust (ADR-037): веки и «z» уставшего, котик на боку и
## «z Z» спящего. Код — тот же, что рисует игру: куски scripts/entities/player.gd, вокруг которых
## стоят заглушки. Сверяет engine/examples/verify_nap.rs.
##
##   python3 -B tools/ci_tool.py res://tools/nap_reference.gd --quit-after 2

const SEED := 31337
const OUTPUT := "res://engine/target/nap.bin"
const COUNT := 3000
const PLAYER := "res://scripts/entities/player.gd"
## Рисунок ложится сюда, и от всего котика остаётся только то, что нужно лежащему.
const STUB := """extends Node2D
const Pen := preload("res://engine/tools/draw_recorder.gd")
var cat: Callable
var layout := {}
var sleep_anim := 0.0
var sleeping := false
var sleepy := false
var facing := 1
var look := 0
var body := Vector2(12.0, 22.0)
var width := 0.0
var on_ground := true
var chest_light := 0
var feather_fall := false
var _breath := 0.0
var _hit_flash := 0.0
var _chest_runs := []
var _hat_runs := []
const HIT_FLASH := 1.0

func tired() -> bool: return sleepy
func ride_gear() -> int: return 0
func body_layout(_ride: int) -> Dictionary: return layout
func ride_xform(_ride: int) -> Transform2D: return Transform2D.IDENTITY
func ride_lean(_ride: int) -> float: return 0.0
func slope_angle() -> float: return 0.0
func tricking() -> bool: return false
func foot_point() -> Vector2: return Vector2.ZERO
func cast(_at: Vector2, _grounded: bool, wide: float) -> void: width = wide
func has_elytra() -> bool: return false
func holds_flashlight() -> bool: return false
func _held_id() -> int: return 0
func _draw_elytra(_lay: Dictionary) -> void: pass
func _draw_ski_gear(_ride: int, _angle: float, _split: bool) -> void: pass
func _draw_net_hold(_lay: Dictionary) -> void: pass
func _draw_flashlight(_lay: Dictionary) -> void: pass
func _draw_feather_hold() -> void: pass

func paint() -> void:
"""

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
		sleeper.sleep_anim = float(rng.randi_range(0, 1))
		sleeper.sleeping = rng.randf() < 0.7
		sleeper._breath = rng.randf_range(0.0, 200.0)
		sleeper._hit_flash = rng.randf() if rng.randf() < 0.2 else 0.0
		var walk := rng.randf_range(0.0, 200.0)
		var speed: float = [0.0, rng.randf_range(0.0, 1.6)][rng.randi_range(0, 1)]
		sleeper.layout = avatar.layout(sleeper.look, sleeper.facing, walk, sleeper._breath, speed, false, false)
		canvas.out.put_u8(biome)
		canvas.out.put_u16(sleeper.look)
		for flag: bool in [sleeper.facing > 0, sleeper.sleepy, sleeper.sleep_anim > 0.0, sleeper.sleeping]:
			canvas.out.put_u8(int(flag))
		for value: float in [walk, sleeper._breath, speed, sleeper._hit_flash]:
			canvas.out.put_double(value)
		sleeper.paint()
		canvas.out.put_float(sleeper.width)
		canvas.end_list()
	sleeper.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Сонный котик — %d рисунков" % COUNT)
	quit(0 if ok else 1)


## Середина Player._draw — от сна до пузырьков под водой — и всё, что она зовёт ради него.
func _sleeper(Recorder: GDScript) -> GDScript:
	var source := FileAccess.get_file_as_string(PLAYER).replace("\r\n", "\n")
	var from := source.find("\tvar lie: float = sleep_anim\n")
	var to := source.find("\t# Под водой — пузырьки", from)
	assert(from > 0 and to > from, "Player._draw теперь другой")
	var code := STUB + source.substr(from, to - from) + "\n"
	for name: String in ["shadow_in_drawing", "shadow_width", "_draw_sleepy_eyes", "_draw_zzz", "_z_glyph"]:
		from = source.find("\nfunc %s(" % name)
		assert(from > 0, "В player.gd нет " + name)
		code += source.substr(from, source.find("\n\n\n", from) - from) + "\n"
	code = code.replace("GroundShadow.draw(self,", "cast(").replace("Avatar.draw(self,", "cat.call(Pen.pen,")
	var brush := RegEx.create_from_string("(?<![\\w.])(draw_(?:rect|set_transform)\\()")
	var script := GDScript.new()
	script.source_code = brush.sub(code, "Pen.pen.$1", true)
	assert(script.reload() == OK, "Рисунок сна не собрался")
	return script

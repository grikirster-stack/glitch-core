extends SceneTree
## Эталон рисунка дикого червя для ядра на Rust (ADR-037): GiantWorm._draw и светящиеся пятнышки — во всех
## краях, ползком, в замахе, с угощением во рту, после удара, на пути в глубину, с сердечками и без. Сверяет
## engine/examples/verify_breeds.rs.
##
##   python3 -B tools/ci_tool.py res://tools/breeds_reference.gd --quit-after 2

const SEED := 9107
const OUTPUT := "res://engine/target/breeds.bin"
const WORMS := 4000
const SWAPS := {
	"cat_mob": {
		"World.add_world_node(p)": "pass",
	},
	"giant_worm": {
		"-> GiantWorm:\n\tvar w: GiantWorm = GiantWorm.new()": ":\n\tvar w = new()",
		"var cv: PixelCanvas = PixelCanvas.live(self)": "var cv = pixels.live(Pen.pen)",
		"func _draw_deco(cv: PixelCanvas,": "func _draw_deco(cv,",
		"_glow.draw_rect(": "Pen.pen.draw_rect(",
		"var _glow: Node2D = null": "var _glow: Node2D = null\nstatic var pixels = Pen.pixels()",
	},
}

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В режиме --script эти классы обращаются к автозагрузкам, поэтому грузим их здесь.
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	Recorder.pen = canvas
	rng.seed = SEED
	var world: Node = root.get_node("World")
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	var script: GDScript = Recorder.open_family(["res://scripts/entities/cat_mob.gd", "res://scripts/entities/giant_worm.gd"],
			SWAPS)["giant_worm"]
	canvas.out.put_u16(WORMS)
	for i in WORMS:
		var biome := i % biomes.size()
		world.biome = biomes[biome]
		var worm: Node2D = script.create(Vector2(rng.randf_range(100.0, 10000.0), rng.randf_range(100.0, 2700.0)), i)
		root.add_child(worm)
		worm.set_physics_process(false)
		worm.state = rng.randi_range(0, 6)
		worm.dir = Vector2.from_angle(rng.randf() * TAU) if rng.randi_range(0, 30) > 0 else Vector2.ZERO
		worm.hurt_t = [0.0, 0.0, 0.2][rng.randi_range(0, 2)]
		worm.hearts = rng.randi_range(0, 3)
		worm._t = rng.randf_range(0.0, 1.3 if worm.state == worm.St.SINK else 300.0)
		worm._path = _crawl(worm.global_position)
		for value: int in [biome, worm.state, int(worm.hurt_t > 0.0), worm.hearts]:
			canvas.out.put_u8(value)
		canvas.out.put_double(worm._t)
		canvas.out.put_u16(worm._path.size())
		for point: Vector2 in Array(worm._path) + [worm.global_position, worm.dir]:
			canvas.out.put_float(point.x)
			canvas.out.put_float(point.y)
		worm._draw()
		worm._draw_spots()
		canvas.end_list()
		worm.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Дикие черви — %d рисунков" % WORMS)
	quit(0 if ok else 1)


## След головы, старые точки в начале. Червь поворачивал, а бывает, что он только появился и ещё короткий.
func _crawl(head: Vector2) -> PackedVector2Array:
	var trail := PackedVector2Array()
	var way := Vector2.from_angle(rng.randf() * TAU)
	var at := head
	for k in [31, 31, 31, 6, 1][rng.randi_range(0, 4)]:
		trail.append(at)
		way = way.rotated(rng.randf_range(-0.5, 0.5))
		at -= way * rng.randf_range(2.7, 3.6)
	trail.reverse()
	return trail

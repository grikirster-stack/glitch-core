extends SceneTree
## Эталон салюта для ядра на Rust (ADR-037): ракеты, хлопки и след FireworkFx по случайным сидам,
## кадр за кадром. Сверяет engine/examples/verify_firework.rs.
##
##   python3 -B tools/engine_check.py firework

const SHOWS := 24
const FRAMES := 150
const FRAME := 1.0 / 60.0
const OUTPUT := "res://engine/target/firework.bin"
## Что случилось перед кадром.
enum { NOTHING, LAUNCH, BURST, TRAIL }

var _rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	var ears: Node = load("res://engine/tools/sound_spy.gd").install(self, null)
	var Fireworks: GDScript = Recorder.open_node("res://scripts/ui/firework_fx.gd")
	Recorder.pen = canvas
	var bursts := 0
	for show in SHOWS:
		_rng.seed = show
		var fx: Node2D = Fireworks.new()
		fx._rng.seed = show
		# В одних салютах ракеты летят по одной, в других небо забито: старые искры уступают новым.
		var often: float = [0.02, 0.1, 0.5][show % 3]
		for frame in FRAMES:
			var event := _rng.randi_range(LAUNCH, TRAIL) if _rng.randf() < often and frame < FRAMES - 60 else NOTHING
			var at := Vector2(_rng.randf_range(100.0, 10000.0), _rng.randf_range(100.0, 2800.0))
			var ahead := Vector2(_rng.randf_range(-300.0, 300.0), _rng.randf_range(-300.0, 300.0)) * _rng.randi_range(0, 1)
			var number := _rng.randi_range(0, 255)
			canvas.out.put_u8(event)
			for value: float in [at.x, at.y, ahead.x, ahead.y]:
				canvas.out.put_float(value)
			canvas.out.put_u8(number)
			match event:
				LAUNCH:
					fx.launch(at, number)
				BURST:
					fx.burst(at, number)
				TRAIL:
					fx.trail(at, ahead)
			fx._process(FRAME)
			var pops: PackedFloat64Array = ears.take()
			canvas.out.put_u8(pops.size())
			for value in pops:
				canvas.out.put_double(value)
			fx._draw()
			canvas.end_list()
		bursts += fx.stat_bursts
		fx.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Салют — %d показов по %d кадров, хлопков %d" % [SHOWS, FRAMES, bursts])
	quit(0 if ok else 1)

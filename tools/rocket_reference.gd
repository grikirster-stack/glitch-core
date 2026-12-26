extends SceneTree
## Эталон рисунка котолёта для ядра на Rust (ADR-037): корпус на каждой ступени сборки, дрожь и пламя
## перед стартом, подъём и облачка пара (scripts/entities/rocket.gd). Сверяет
## engine/examples/verify_rocket.rs.
##
##   python3 -B tools/engine_check.py rocket

const OUTPUT := "res://engine/target/rocket.bin"
const SEED := 31337
const FLIGHTS := 6
const DRAW_EVERY := 7


## Перелёт без мира: сборка, отсчёт и полёт сменяют друг друга.
class Plan:
	extends RefCounted
	var rocket_build := 0.0
	var countdown := -1.0
	var flight := -1.0


	func port_here() -> bool:
		return true   # земля под котолётом — дело эталона voyage


	func port_mode() -> bool:
		return false


	func planet_locked() -> bool:
		return false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	Recorder.pen = canvas
	var script: GDScript = Recorder.open_node("res://scripts/entities/rocket.gd", {
		"paint_hull(self, o, cut)": "paint_hull(Pen.pen, o, cut)",
		"cab.build_cabin(self)": "pass",
		"randf_range(": "_dice.randf_range(",
		"randf()": "_dice.randf()",
		"var _fall_t: float = 0.0": "var _fall_t: float = 0.0\nvar _dice := RandomNumberGenerator.new()",
	})
	canvas.out.put_16(FLIGHTS)
	var pictures := 0
	for number in FLIGHTS:
		var rocket: Node2D = script.new()
		var plan := Plan.new()
		rocket.voyage = plan
		rocket._dice.seed = SEED + number
		# Сначала его собирают, потом он стоит, отсчитывает и улетает.
		var frames := 240 + 30 + 60 * 5 + 90
		canvas.out.put_16(frames)
		for frame in frames:
			var time := frame / 60.0
			plan.rocket_build = minf(1.0, time / 4.0)
			plan.countdown = 9.5 - time if time >= 4.5 and time < 9.5 else -1.0
			plan.flight = time - 9.5 if time >= 9.5 else -1.0
			rocket._process(1.0 / 60.0)
			for value: float in [plan.rocket_build, plan.countdown, plan.flight]:
				canvas.out.put_double(value)
			if frame % DRAW_EVERY == number:
				rocket._draw()
				canvas.end_list()
				pictures += 1
		rocket.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Котолёт — %d рисунков" % pictures)
	quit(0 if ok else 1)

extends SceneTree
## Эталон рисунка котолёта для ядра на Rust (ADR-037): корпус на каждой ступени сборки, дрожь и пламя
## перед стартом, подъём и облачка пара (scripts/entities/rocket.gd), кабина с приборами
## (scripts/entities/rocket_cabin.gd) и экран полёта (scripts/ui/flight_fx.gd). Сверяет
## engine/examples/verify_rocket.rs.
##
##   python3 -B tools/engine_check.py rocket

const OUTPUT := "res://engine/target/rocket.bin"
const SEED := 31337
const FLIGHTS := 6
const DRAW_EVERY := 7
## Столько кадров после посадки.
const LANDS := 60
const CABINS := 60
const SPACES := 40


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


## То, что видят приборы кабины и экран полёта.
class Dials:
	extends Plan
	var fuel := 0.0
	var fueling := false
	var biome := ""
	var target := ""
	var open: Array = []
	var aboard_n := 1
	var alive_n := 1
	var loaded_for := ""
	var fort := 0
	var fort_level := 0
	var _await_snapshot := false


	func hold_on() -> bool:
		return false


	func links_mode() -> bool:
		return false


	func target_biome() -> String:
		return target


	func can_fly_to(land: String) -> bool:
		return open.has(land)


	func request_launch(_hero) -> String:
		return ""


	func flight_line(_time: float) -> String:
		return ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	Recorder.pen = canvas
	var script: GDScript = Recorder.open_node("res://scripts/entities/rocket.gd", {
		"Art.draw(self,": "Art.draw(Pen.pen,",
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
		# Сначала его собирают, потом он стоит, отсчитывает и улетает, а под конец садится.
		var frames := 240 + 30 + 60 * 5 + 90 + LANDS
		canvas.out.put_16(frames)
		for frame in frames:
			var time := frame / 60.0
			plan.rocket_build = minf(1.0, time / 4.0)
			plan.countdown = 9.5 - time if time >= 4.5 and time < 9.5 else -1.0
			plan.flight = time - 9.5 if time >= 9.5 and frame < frames - LANDS else -1.0
			if frame == frames - LANDS:
				rocket.dust()
			rocket._process(1.0 / 60.0)
			for value: float in [plan.rocket_build, plan.countdown, plan.flight]:
				canvas.out.put_double(value)
			if frame % DRAW_EVERY == number:
				rocket._draw()
				canvas.end_list()
				pictures += 1
		rocket.free()
	_draw_cabins(Recorder, canvas)
	_draw_space(Recorder, canvas)
	var ok: bool = canvas.save(OUTPUT)
	print("Котолёт — %d рисунков, кабина — %d, полёт — %d" % [pictures, CABINS, SPACES])
	quit(0 if ok else 1)


## Кабина в разные минуты: котик уже тронул пару вещей, и они ещё отзываются.
func _draw_cabins(Recorder: GDScript, canvas) -> void:
	var pixels: GDScript = Recorder.open("res://scripts/core/pixel_canvas.gd", {
		"var target: CanvasItem": "var target",
		"static func live(canvas: CanvasItem) -> PixelCanvas:\n\tvar pc: PixelCanvas = PixelCanvas.new()":
				"static func live(canvas):\n\tvar pc = new()",
	})
	var script: GDScript = Recorder.open_node("res://scripts/entities/rocket_cabin.gd", {
		"var rocket: Rocket = null": "var rocket = null\nvar live: Callable\nvar plan = null\nvar night := false",
		"rocket == null or not PixelCanvas.can_draw()": "false",
		"Pen.pen.draw_rect(Rect2(-2400.0, -1800.0, 4800.0 + float(cols) * C, 3600.0), BACKDROP)": "pass",
		"PixelCanvas.live(self)": "live.call(Pen.pen)",
		"UI.open_telescope(p, true)": "pass",
		"Game.voyage": "plan",
		"Game.player": "null",
		"Game.is_night()": "night",
	})
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var lands: Array = load("res://scripts/world/biomes.gd").ORDER
	canvas.out.put_16(CABINS)
	for number in CABINS:
		var cabin: Node2D = script.new()
		var dials := Dials.new()
		cabin.live = pixels.live
		cabin.plan = dials
		cabin.build_cabin(null)
		canvas.out.put_u8(3)
		for _i in 3:
			var thing := rng.randi_range(0, 6)
			var frames := rng.randi_range(0, 40)
			cabin.interact(cabin.items[thing], null)
			for _frame in frames:
				cabin._process(1.0 / 60.0)
			canvas.out.put_u8(thing)
			canvas.out.put_u8(frames)
		cabin._t = rng.randf_range(0.0, 500.0)
		cabin.night = rng.randf() < 0.5
		dials.countdown = rng.randf_range(0.0, 10.0) if rng.randf() < 0.5 else -1.0
		dials.flight = rng.randf_range(0.0, 3.0) if dials.countdown < 0.0 and rng.randf() < 0.3 else -1.0
		dials.fuel = [0.0, rng.randf(), 1.0][number % 3]
		dials.fueling = rng.randf() < 0.5
		dials.biome = lands[rng.randi_range(0, 7)]
		var target := rng.randi_range(-1, 7)
		dials.target = lands[target] if target >= 0 else ""
		var open := rng.randi_range(0, 255)
		dials.open = lands.filter(func(land: String) -> bool: return open >> lands.find(land) & 1 == 1)
		for value: float in [cabin._t, dials.countdown, dials.flight, dials.fuel]:
			canvas.out.put_double(value)
		for value: int in [int(cabin.night), int(dials.fueling), lands.find(dials.biome), target + 1, open]:
			canvas.out.put_u8(value)
		cabin._draw()
		canvas.end_list()
		cabin.free()


## Экран полёта: на окнах разного размера и в разные секунды, и пока темнеет, и когда светлеет.
func _draw_space(Recorder: GDScript, canvas) -> void:
	var screen: Control = Recorder.open_node("res://scripts/ui/flight_fx.gd", {
		"Art.fly(self,": "Art.fly(Pen.pen,",
	}).new()
	screen._ready()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	canvas.out.put_16(SPACES)
	for number in SPACES:
		var size := Vector2(rng.randi_range(320, 1600), rng.randi_range(240, 900))
		var time: float = rng.randf_range(0.0, 6.0) if number % 2 == 0 else [0.01, 0.5, 5.5, 5.99][number / 2 % 4]
		canvas.out.put_float(size.x)
		canvas.out.put_float(size.y)
		canvas.out.put_double(time)
		screen._draw_flight(time, size, null, Dials.new())
		canvas.end_list()
	screen.free()

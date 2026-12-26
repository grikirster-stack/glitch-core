extends SceneTree
## Эталон вида в телескоп для ядра на Rust (ADR-037): Мурра с любыми открытыми краями и письмами Первой
## семёрки, небо ночью и днём, огоньки тех, кто отозвался на сигнал, и новый мир, маршрут, метки и падающая
## звезда (scripts/ui/telescope_view.gd, scripts/ui/murra_globe.gd). Сверяет
## engine/examples/verify_telescope.rs.
##
##   python3 -B tools/engine_check.py telescope

const OUTPUT := "res://engine/target/telescope.bin"
const SEED := 31337
const VIEWS := 160
## Дугу запись не умеет: рисуем её по частям, как видеокарта.
const HELPERS := """
var plan = null
var dark := false
var calm := false
var lens_c := Vector2.ZERO
var lens_radius := 0.0
static var letters: Array = []
static var spark: GDScript = null
var voices := 0
var newborn := 0


func _arc(middle: Vector2, radius: float, from: float, to: float, count: int, color: Color, width: float) -> void:
	var last := middle + Vector2(cos(from), sin(from)) * radius
	for i in range(1, count):
		var angle := i / float(count - 1) * (to - from) + from
		var next := middle + Vector2(cos(angle), sin(angle)) * radius
		Pen.pen.draw_line(last, next, color, width)
		last = next
"""


## Котолёт, который знает только маршруты.
class Plan:
	extends RefCounted
	var biome := ""
	var target := ""
	var visited: Array = []
	var open: Array = []
	var frontier := ""


	func target_biome() -> String:
		return target


	func can_fly_to(land: String) -> bool:
		return open.has(land)


	func _frontier() -> String:
		return frontier


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	Recorder.pen = canvas
	var script: GDScript = Recorder.open_node("res://scripts/ui/telescope_view.gd", {
		"var player = null": "var player = null" + HELPERS,
		"Game.voyage": "plan",
		"return Game.is_night() or Game.daylight() < 0.35": "return dark",
		"Tech.letter_done(SevenLetters.index_of(land))": "letters.has(land)",
		"GlitchFx.calm": "calm",
		"RollCall.lit()": "voices",
		"RollCall.gathered()": "newborn > 0",
		"Game.star_song.color": "newborn",
		"RollCallFx.star(self, ": "spark.star(Pen.pen, ",
		'return _lay()["c"]': "return lens_c",
		'return float(_lay()["r"])': "return lens_radius",
		"Pen.pen.draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.02, 0.04, 0.97))": "pass",
		"\t_draw_buttons(font)\n\t_draw_info(font)\n": "",
		"draw_arc(": "_arc(",
	})
	script.spark = Recorder.open("res://scripts/entities/roll_call_fx.gd")
	var lands: Array = load("res://scripts/world/biomes.gd").ORDER
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var view: Control = script.new()
	view._ready()
	canvas.out.put_16(VIEWS)
	for number in VIEWS:
		var plan := Plan.new()
		view.plan = plan
		view.lens_c = Vector2(rng.randi_range(100, 900), rng.randi_range(100, 500))
		view.lens_radius = float(rng.randi_range(60, 260))
		view._t = rng.randf_range(0.0, 600.0)
		view.dark = rng.randf() < 0.6
		view.calm = rng.randf() < 0.2
		view.sel = rng.randi_range(0, 7)
		plan.biome = lands[rng.randi_range(0, 7)]
		var target := rng.randi_range(-1, 7)
		plan.target = lands[target] if target >= 0 else ""
		plan.frontier = lands[rng.randi_range(0, 7)]
		var visited := rng.randi_range(0, 255)
		var open := rng.randi_range(0, 255)
		plan.visited = _chosen(lands, visited)
		plan.open = _chosen(lands, open)
		var news := rng.randi_range(0, 7)
		script.letters = _chosen(["mountains", "hell", "bones"], news)
		view.voices = [0, rng.randi_range(0, 127), 127][rng.randi_range(0, 2)]
		view.newborn = rng.randi_range(1, 7) if rng.randf() < 0.4 else 0
		view._shoot = {}
		if rng.randf() < 0.5:
			var from := Vector2(rng.randf_range(-0.7, 0.2), rng.randf_range(-0.8, -0.4))
			var to := from + Vector2(rng.randf_range(0.4, 0.7), rng.randf_range(0.15, 0.35))
			view._shoot = {"from": from, "to": to, "t": rng.randf_range(0.0, 0.9)}
		canvas.out.put_float(view.lens_c.x)
		canvas.out.put_float(view.lens_c.y)
		canvas.out.put_double(view.lens_radius)
		canvas.out.put_double(view._t)
		var known := 0
		for i in lands.size():
			known |= int(view.known(i)) << i
		for value: int in [int(view.dark), int(view.calm), view.sel, lands.find(plan.biome), target + 1, visited, open, known,
				news, view.voices, view.newborn, int(not view._shoot.is_empty())]:
			canvas.out.put_u8(value)
		if not view._shoot.is_empty():
			for point: Vector2 in [view._shoot["from"], view._shoot["to"]]:
				canvas.out.put_float(point.x)
				canvas.out.put_float(point.y)
			canvas.out.put_double(view._shoot["t"])
		view._draw()
		canvas.end_list()
	view.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Телескоп — %d видов, планет %d" % [VIEWS, canvas._images.size()])
	quit(0 if ok else 1)


## Те из списка, чьи биты стоят.
func _chosen(list: Array, bits: int) -> Array:
	return list.filter(func(item: String) -> bool: return bits >> list.find(item) & 1 == 1)

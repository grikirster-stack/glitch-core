extends SceneTree
## Эталон просыпающегося котика для ядра на Rust (ADR-037): как scripts/ui/waking_cat.gd спит калачиком, глядит
## на огонёк, потягивается и прыгает за ним. Котики разные, в своих нашивках и шапках, а работа, которой они ждут,
## идёт то ровно, то рывками, то стоит. Сверяет engine/examples/verify_waking_cat.rs.
##
##   python3 -B tools/ci_tool.py res://tools/waking_cat_reference.gd --quit-after 2

const SEED := 31337
const OUTPUT := "res://engine/target/waking_cat.bin"
const CATS := 120
const FRAMES := 90

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	canvas.skips_empty = true
	Recorder.pen = canvas
	var script: GDScript = Recorder.open_node("res://scripts/ui/waking_cat.gd", {
		'const Mood = preload("res://scripts/core/cat_mood.gd")': "static var Mood = null\nstatic var Paint = null",
		"Mood.draw(self,": "Mood.draw(Pen.pen,",
		"Avatar.draw(self,": "Paint.draw(Pen.pen,",
	})
	script.Mood = Recorder.open("res://scripts/core/cat_mood.gd", {"c: CanvasItem": "c"})
	script.Paint = Recorder.open("res://scripts/core/avatar.gd", {"Atelier.draw": "Sewing.draw",
			"const SIZE: Vector2": "static var Sewing = null\nconst SIZE: Vector2"})
	script.Paint.Sewing = Recorder.open("res://scripts/core/atelier.gd")
	rng.seed = SEED
	canvas.out.put_u16(CATS)
	canvas.out.put_u16(FRAMES)
	for i in CATS:
		_watch(script.new(), canvas)
	var ok: bool = canvas.save(OUTPUT)
	print("Котик просыпается — %d раз по %d кадров" % [CATS, FRAMES])
	quit(0 if ok else 1)


## Один котик от первого кадра до последнего.
func _watch(cat: Node2D, canvas) -> void:
	cat.look = rng.randi_range(0, 0xFFFF)
	var light: int = Atelier.light_clean(rng.randi_range(0, 255)) if rng.randf() < 0.5 else 0
	var shine: int = Atelier.shine_clean(rng.randi_range(0, 255)) if rng.randf() < 0.5 else 0
	var chest := _cells(Atelier.CELLS)
	var hat := _cells(Atelier.HAT_CELLS)
	cat.chest = Atelier.runs(chest, light, shine)
	cat.hat = Atelier.hat_runs(hat, light, shine)
	GlitchCalm.calm = rng.randf() < 0.3
	canvas.out.put_u16(cat.look)
	for value: int in [light, shine, int(GlitchCalm.calm)]:
		canvas.out.put_u8(value)
	canvas.out.put_data(chest)
	canvas.out.put_data(hat)
	var done := 0.0
	# Одни ждут долго, у других всё готово почти сразу.
	var pace: float = [0.02, 0.05, 0.3][rng.randi_range(0, 2)]
	for frame in FRAMES:
		if rng.randf() < 0.6:
			done += rng.randf() * pace
		var seconds: float = [1.0 / 60.0, 1.0 / 60.0, rng.randf_range(0.0, 0.25)][rng.randi_range(0, 2)]
		cat.aim = done
		cat._process(seconds)
		canvas.out.put_double(done)
		canvas.out.put_double(seconds)
		cat._draw()
		canvas.end_list()
	cat.free()


## Вышивка: пусто, всюду одна нитка или вперемешку.
func _cells(size: int) -> PackedByteArray:
	var cells := PackedByteArray()
	cells.resize(size)
	match rng.randi_range(0, 2):
		1:
			cells.fill(rng.randi_range(1, 15))
		2:
			for i in size:
				cells[i] = maxi(rng.randi_range(-10, 15), 0)
	return cells

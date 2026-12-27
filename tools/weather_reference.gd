extends SceneTree
## Погода под HUD. Один SnowFx на все перелёты: между кадрами и сменами
## погоды он помнит и время, и положение каждой снежинки и споры.
## python3 -B tools/engine_check.py weather

const OUTPUT := "res://engine/target/weather.bin"
const SURFACE := [40, 44, 52, 55]
const SCREENS := [Vector2(1280, 720), Vector2(1920, 864), Vector2(864, 1920), Vector2(1440, 900)]
const SCALES := [1.0, 1.5, 2.0, 2.5]
const HERE := Vector2(24, 704)
## Погода файла, шаг секунд, время суток, глаз. В столбце 1 погода пропадает
## с y = 832. null — в гостях, INF — героя нет.
const STEPS := [
	["auto", 0.0, 0.30, HERE],
	["auto", 1.0 / 60.0, 0.30, HERE],
	["auto", 0.15, 0.60, HERE],
	["auto", 0.55, 0.97, HERE],
	["auto", 0.125, 0.00, Vector2(24, 831.875)],
	["auto", 0.125, 0.04, Vector2(24, 832)],
	["auto", 0.25, 0.08, Vector2(8, 831.875)],
	["auto", 0.25, 0.12, Vector2(40, 832)],
	["auto", 0.125, 0.30, null],
	["auto", 0.75, 0.30, Vector2.INF],
	["auto", 0.50, 0.30, Vector2(0, -0.5)],
	["auto", 0.25, 0.60, Vector2(-0.125, 0)],
	["auto", 0.50, 0.80, Vector2(63.875, 640)],
	["auto", 0.75, 0.90, Vector2(64, 640)],
	["auto", 2.25, 0.00, HERE],
	["auto", 1.0 / 30.0, 0.30, HERE],
	["snow", 0.05, 0.30, HERE],
	["spores", 0.05, 0.90, HERE],
	["spores", 0.75, 0.00, HERE],
	["none", 0.05, 0.00, HERE],
	["auto", 0.25, 0.60, HERE],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	Recorder.pen = canvas
	var fx: Control = Recorder.open_node("res://scripts/ui/snow_fx.gd").new()
	root.add_child(fx)
	fx.set_process(false)
	fx.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var world := root.get_node("World")
	var game := root.get_node("Game")
	var ui := root.get_node("UI")
	var biomes: GDScript = load("res://scripts/world/biomes.gd")
	var pack: GDScript = load("res://scripts/world/world_pack.gd")
	var volcano: GDScript = load("res://scripts/world/volcano.gd")
	var vent = volcano.new()
	vent.key = 1
	vent.phase = volcano.Phase.COOL
	world.volcano = vent
	var previous: PackedInt32Array = world.surface
	world.surface = PackedInt32Array(SURFACE)
	var hero = load("res://scripts/entities/player.gd").new()
	root.add_child(hero)
	var house := Node2D.new()
	var out: StreamPeerBuffer = canvas.out
	out.put_u16(SURFACE.size())
	out.put_data(PackedByteArray(SURFACE))
	out.put_u16(biomes.ORDER.size() * STEPS.size())
	var frame := 0
	for biome: String in biomes.ORDER:
		world.biome = biome
		for i in STEPS.size():
			var step: Array = STEPS[i]
			pack.data = {"world": {"weather": step[0]}}
			vent.age = Balance.VOLCANO_ERUPT + Balance.VOLCANO_COOL * (i % 5) / 4.0
			game.time_of_day = step[2]
			ui.player = null if step[3] == Vector2.INF else hero
			hero.house = house if step[3] == null else null
			var outside: bool = ui.player != null and hero.house == null
			if outside:
				hero.global_position = step[3]
			# Как у HUD, размер в точках интерфейса. При масштабе 2 экран 1280×720 даёт 640×360.
			var ui_scale: float = SCALES[(frame / SCREENS.size()) % SCALES.size()]
			fx.size = SCREENS[frame % SCREENS.size()] / ui_scale
			frame += 1
			fx._process(step[1])
			out.put_utf8_string(biome)
			out.put_utf8_string(pack.weather())
			out.put_double(step[1])
			out.put_double(game.daylight())
			out.put_double(volcano.heat())
			out.put_u8(int(outside))
			if outside:
				out.put_float(ui.eye().x)
				out.put_float(ui.eye().y)
			out.put_float(fx.size.x)
			out.put_float(fx.size.y)
			out.put_utf8_string(fx.mode)
			out.put_u8(int(fx._wanted()))
			out.put_double(fx._fade)
			if fx.visible:
				fx._draw()
			canvas.end_list()
	ui.player = null
	# До выхода из игры HUD ещё успевает спросить рельеф для миникарты.
	world.surface = previous
	world.volcano = null
	pack.data = {}
	hero.free()
	house.free()
	vent.free()
	fx.free()
	quit(0 if canvas.save(OUTPUT) else 1)

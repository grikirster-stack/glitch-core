extends SceneTree
## Белка в Ёлочном лесу. Plant._draw_squirrel сам выбирает цель, двигает
## белку и рисует её вместе с грибами на ветках и шелухой у корней.

const OUTPUT := "res://engine/target/squirrel.bin"
const TREES := [9, 1, 5]   # fir, fir_tall, fir_low. На всех трёх живёт белка.
const DELTAS := [1.0 / 60.0, 1.0 / 30.0, 1.0 / 24.0, 0.0625, 0.095, 0.0001]
## Кадры, котик относительно корня и ячейка в лапе (пусто, шишка, камень).
## Сначала полный цикл без котика. Расстояние ровно 80 проверяем и по диагонали.
const RUNS := [
	[480, null, 0],
	[12, Vector2(-81, 0), 0], [12, Vector2(-80, 0), 0],
	[66, Vector2(-79.75, 0), 0], [66, Vector2(-45, -8), 1],
	[12, Vector2.ZERO, 1], [12, Vector2(32, -12), 1],
	[12, Vector2(48, 64), 2], [66, Vector2(47.875, 64), 2],
	[66, Vector2(78, 2), 1], [12, Vector2(80, 0), 1],
	[12, Vector2(81, 0), 1], [66, null, 0],
]


class Hero:
	extends Node2D
	var inv := Inventory.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	Recorder.pen = canvas
	var script: GDScript = Recorder.open_node("res://scripts/entities/plant.gd", {
		"var cv = null": "var cv = null\nvar test_hero: Node2D\nvar frame_dt: float",
		"Game.local_player": "test_hero",
		"get_process_delta_time()": "frame_dt",
	})
	var world := root.get_node("World")
	world.biome = "forest"
	var hero := Hero.new()
	hero.inv.slots[1] = ItemStack.new(IDs.I.SEED_SPRUCE, 1)
	hero.inv.slots[2] = ItemStack.new(IDs.I.STONE, 1)
	root.add_child(hero)
	var frames := 0
	for run: Array in RUNS:
		frames += int(run[0])
	var out: StreamPeerBuffer = canvas.out
	out.put_u16(TREES.size())
	out.put_u16(frames)
	for number in TREES:
		var tree: Node2D = script.new()
		tree.kind = "spruce"
		tree.index = number
		tree.position = Vector2(288, 320)
		root.add_child(tree)
		tree.set_process(false)
		assert(tree.has_squirrel())
		out.put_u16(number)
		out.put_utf8_string(tree.variant())
		var frame := 0
		for run: Array in RUNS:
			tree.test_hero = null if run[1] == null else hero
			hero.inv.selected = run[2]
			if tree.test_hero != null:
				hero.position = tree.position + run[1]
			for i in run[0]:
				tree.frame_dt = DELTAS[frame % DELTAS.size()]
				tree._t += tree.frame_dt
				var sway := roundf(sin(tree._t * 30.0) * 1.8)
				out.put_double(tree._t)
				out.put_double(tree.frame_dt)
				out.put_double(sway)
				out.put_u8(int(tree.test_hero != null))
				if tree.test_hero != null:
					var relative := hero.global_position - tree.global_position
					out.put_float(relative.x)
					out.put_float(relative.y)
					out.put_u8(int(hero.inv.selected_stack().id == IDs.I.SEED_SPRUCE))
				tree._draw_squirrel(sway)
				canvas.end_list()
				frame += 1
		tree.free()
	hero.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Белки на елях — %d деревьев по %d кадров в %s" % [TREES.size(), frames, OUTPUT])
	quit(0 if ok else 1)

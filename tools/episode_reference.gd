extends SceneTree
## Стенд ADR-037. Вырезаем участок породы мира 31337 и устраиваем на нём шлюз.
## Порядок обхода короткой сцены одинаков для проверки Godot и для клиента Rust.

const SEED := 31337
const W := 32
const H := 18
const DIR := "res://engine/fixtures/"
var world: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	world = root.get_node("World")
	world.blind = true
	world.generate(SEED)
	# Берём породу из-под лагеря. Твёрдое дно и форма бассейна заданы сценарием.
	var rows := PackedStringArray(["%d 190 240" % SEED])
	for y in H:
		var row := ""
		for x in W:
			var floor_y := 12
			if x < 4 or x >= 20: floor_y = 11
			if x < 2 or x >= 25: floor_y = 10
			if x >= 29: floor_y = 9
			var symbol := "."
			if y >= floor_y:
				var col := 304 + x
				var old: int = world.get_tile(col, world.surface[col] + y - floor_y + 2)
				symbol = "#" if y >= 15 or (y > floor_y and old == IDs.T.STONE) else "+"
			if x == 11 and y == 11: symbol = "+"
			if x >= 12 and x < 20 and y == 11: symbol = "8"
			if (x == 10 and y == 12) or (x >= 5 and x <= 10 and y == 13): symbol = "."
			if y == 14 and x >= 4 and x <= 11: symbol = "#"
			row += symbol
		rows.append(row)
	# На время опыта изолируем прямоугольник от остального мира.
	for y in H:
		for x in W + 1:
			var ch := "#" if x == W else rows[y + 1][x]
			var i: int = y * world.W + x
			world.tiles[i] = {".": IDs.T.AIR, "+": IDs.T.DIRT, "#": IDs.T.STONE, "8": IDs.T.WATER}[ch]
			world.fluid[i] = 8 if ch == "8" else 0
	var checks := PackedStringArray()
	world.tiles[11 * world.W + 11] = IDs.T.AIR
	for step in range(1, 61):
		for y in range(H - 2, -1, -1):
			for x in W:
				var i: int = y * world.W + x
				if world.fluid[i] > 0: world._fluid_step_cell(i)
		if step in [1, 3, 10, 30, 60]:
			var levels := ""
			for y in range(11, 14):
				for x in W: levels += str(world.fluid[y * world.W + x])
			checks.append("%d %s" % [step, levels])
	if not _check("episode.txt", rows) or not _check("flow.txt", checks):
		quit(1)
		return
	print("Эпизод 31337 — снимок и пять контрольных срезов воды совпали")
	quit(0)


func _check(name: String, rows: PackedStringArray) -> bool:
	var path := DIR + name
	var expected := "\n".join(rows) + "\n"
	if OS.get_cmdline_user_args().has("--write"):
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null: return false
		file.store_string(expected)
		file.close()
	if FileAccess.get_file_as_string(path).replace("\r\n", "\n") != expected:
		printerr("Расхождение с эталоном эпизода ", path)
		return false
	return true

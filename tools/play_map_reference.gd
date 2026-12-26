extends "res://tools/load_reference.gd"
## Эталон «Играть на этой карте». Сохраняем пары настоящих файлов до и после
## Creative.play_map, в том числе у мастерских на ровном холсте.
##
##     python3 -B tools/engine_check.py play_map

const MAP_OUTPUT := "res://engine/target/play_map.bin"


func _run() -> void:
	if not TestEnv.active():
		printerr("Для проверки нужны тестовые слоты")
		quit(1)
		return
	_prepare()
	var main: Node = load("res://scripts/main.gd").new()
	var editor: Node = load("res://scripts/world/map_editor.gd").new()
	var creative: GDScript = load("res://scripts/core/creative.gd")
	var pack: GDScript = load("res://scripts/world/world_pack.gd")
	var cases: Array = []
	var slots: Array[String] = []
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	for flat in [false, true]:
		for i in biomes.size():
			var biome: String = biomes[i]
			pack.clear()
			if flat:
				var error: String = pack.apply_text(creative.canvas_text("flat", biome))
				if error != "":
					printerr(error)
					quit(1)
					return
			_save._clear_world_nodes()
			_world.biome = biome
			_world.generate(SEEDS[i % SEEDS.size()])
			_game.voyage.reset()
			_game.voyage.home_seed = _world.world_seed
			_game.creative = true
			_game.handmade = false
			_game.day_number = 7 + i
			_game.wave = 3
			_game.nights_survived = 5
			_game.game_time = 220.25 + i
			_game.set_clock(i % 4)
			_threat.reset()
			_enter()
			_hero.global_position = _world.spawn_point + Vector2(32, -40)
			_hero.set_flying(true)
			_hero.hp = 5.0
			_hero.inv.add(IDs.I.RAINBOW_CORE, 1)
			_hero.inv.add(IDs.I.STONE, 50)
			_hero.inv.selected = 4
			var landings := _landings(editor)
			if landings.is_empty():
				printerr("Не удалось подготовить высадку у сундука")
				quit(1)
				return
			var slot: String = creative.slot(3)
			_save.slot = slot
			_save.title = creative.title(3)
			var title: String = creative.play_map(_hero, main)
			if title == "":
				printerr(_save.last_error)
				quit(1)
				return
			slots.append(_save.slot)
			cases.append([FileAccess.get_file_as_bytes(_save.path_for(slot)),
					FileAccess.get_file_as_bytes(_save.path_for(_save.slot)), landings])
	editor.free()
	main.free()
	for title_slot in slots:
		_save.remove(title_slot)
	_save.remove(creative.slot(3))
	var file := FileAccess.open(MAP_OUTPUT, FileAccess.WRITE)
	file.store_buffer(var_to_bytes(cases))
	file.close()
	print("Из мастерской в обычную игру, пар файлов ", cases.size())
	quit()


## Пары «центр камеры, куда встал котик». Площадка с сундуком попадёт в оба файла.
func _landings(editor: Node) -> PackedVector2Array:
	var chest := Vector2i(40, 8)
	for dx in range(-1, 2):
		_world.set_tile(chest.x + dx, chest.y + 1, IDs.T.STONE)
	# В середине постройка, слева и справа одинаково близко до свободного пола.
	if not _machines.place_machine("Chest", chest) or not _game._stand_free(chest + Vector2i.LEFT) \
			or not _game._stand_free(chest + Vector2i.RIGHT):
		return PackedVector2Array()
	var edge := Vector2(_world.W, _world.H) * float(_world.TILE)
	var points: Array[Vector2] = [Vector2.ZERO, Vector2(edge.x, 0), Vector2(0, edge.y), edge,
			edge * 0.5, Vector2(edge.x * 0.75, 35.25), _world.spawn_point,
			_world.cell_to_world(Vector2i(1, _world.H - 1))]
	for dy in [0, -1, 1]:
		points.append(_world.cell_to_world(chest + Vector2i(0, dy)))
	for x in [0, _world.W >> 1, _world.W - 1]:
		for dy in [-3, 0, 8]:
			points.append(_world.cell_to_world(Vector2i(x, _world.surface[x] + dy)))
	var pairs := PackedVector2Array()
	for point in points:
		pairs.append(point)
		pairs.append(editor.stand_near(point))
	return pairs

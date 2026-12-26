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
					FileAccess.get_file_as_bytes(_save.path_for(_save.slot))])
	main.free()
	for title_slot in slots:
		_save.remove(title_slot)
	_save.remove(creative.slot(3))
	var file := FileAccess.open(MAP_OUTPUT, FileAccess.WRITE)
	file.store_buffer(var_to_bytes(cases))
	file.close()
	print("Из мастерской в обычную игру, пар файлов ", cases.size())
	quit()

extends ScenarioBase
## Старое сохранение и спрятанный Мурград (docs/hidden_village.md). До декабря 2026 деревня
## всегда стояла на траве; теперь по сиду она бывает в небе и в пещере. Клетки мира приходят
## из файла, а дома, жителей и таблички при загрузке ставит генератор — и в старом мире они
## вставали в толщу породы (скриншот игрока, декабрь 2026).
##  * файл без записи о месте деревни, а генератор по сиду решил «в пещере» или «в небе» —
##    после загрузки деревня там, где была: на траве, в той же клетке, жители на твёрдом,
##    под домиками пол;
##  * новый файл помнит место сам: пещера остаётся пещерой, что бы ни решил генератор;
##  * место сошлось — мир заново не строится; принудительное место (village_force) загрузка
##    за собой не оставляет;
##  * мир, записанный до появления Мурграда (улицы в нём нет вовсе): деревня приходит в него —
##    встаёт там, где её ставит генератор (трава, пещера, остров), её клетки ложатся поверх
##    мира из файла, игроку об этом сказано;
##  * таблички: у руины, что стоит в этом мире не там, где её ставит генератор, табличка из
##    породы возвращается в комнату к терминалу своей главы, тайник — со своим сундуком; руины
##    с такой главой нет — табличка прячется; табличка «Мурград →» съезжает на землю.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	var world0: int = World.world_seed
	# Генератор «решает» и пещеру, и остров на одном мире: на сиде прогона одному из них бывает
	# негде встать — тогда берём соседний мир, где встают оба.
	_seed0 = hidden_village_seed(world0)
	var force0: int = World.village_force
	_old_file()
	_new_file()
	_before_village()
	_signs()
	World.village_force = force0
	_seed0 = world0
	_make(World.V_SURFACE if force0 < 0 else force0)
	World.village_force = force0
	finish()


func _make(mode: int) -> void:
	World.village_force = mode
	World.biome = Biomes.MEADOW
	if World.tilemap:
		World.tilemap.clear()
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


## Жители, что висят в воздухе или стоят в породе, и дыры под домиками.
func _misfits() -> Array:
	var out: Array = []
	for cat in World.village_npcs:
		var at: Vector2 = (cat as Node2D).global_position
		if not World.is_solid_cell(World.world_to_cell(at + Vector2(0.0, 12.0))) \
				or World.is_solid_cell(World.world_to_cell(at + Vector2(0.0, -4.0))):
			out.append(String(cat.get("npc_name")) if cat.get("npc_name") != null else str(World.world_to_cell(at)))
	for h in World.village_houses:
		var fl: Vector2 = (h as VillageHouse).floor_left
		var left: int = int(round(fl.x / float(World.TILE)))
		var row: int = int(round(fl.y / float(World.TILE)))
		for k in 3:
			if not World.is_solid_cell(Vector2i(left + 1 + k, row)):
				out.append("дыра под домиком %s" % str(Vector2i(left + 1 + k, row)))
	return out


# ------------------------------------------------------------------ СТАРЫЙ ФАЙЛ

func _old_file() -> void:
	# Мир старой версии: деревня на траве. В файле о её месте — ни слова.
	_make(World.V_SURFACE)
	var cell0: Vector2i = World.village_cell
	var old: Dictionary = Save.gather()
	(old["world"] as Dictionary).erase("village_mode")
	ok("в старом мире деревня на траве, жители на месте", cell0.x >= 0 and _misfits().is_empty(), str(_misfits()))
	for wrong in [World.V_DEEP, World.V_SKY]:
		var name: String = "в пещере" if wrong == World.V_DEEP else "в небе"
		# Новая версия по сиду решила иначе: деревня — в пещере или в небе.
		_make(wrong)
		var moved: bool = World.village_mode == wrong and World.village_cell != cell0
		ok("генератор ставит деревню %s — не там, где она в старом мире" % name, moved
				and not World.village_fits((old["world"] as Dictionary)["tiles"]), "клетка %s, была %s" % [World.village_cell, cell0])
		var done: bool = Save.apply(old)
		ok("старый файл, генератор — %s: после загрузки деревня на траве, в той же клетке" % name, done
				and World.village_mode == World.V_SURFACE and World.village_cell == cell0,
				"режим %d, клетка %s, была %s (%s)" % [World.village_mode, World.village_cell, cell0, Save.last_error])
		ok("жители стоят на твёрдом и не в породе, под домиками пол (%s)" % name, _misfits().is_empty(), str(_misfits()))
		ok("принудительное место загрузка за собой не оставляет (%s)" % name, World.village_force == wrong)
	# Следующее сохранение место уже помнит.
	var next: Dictionary = Save.gather()
	ok("после загрузки файл пишется с местом деревни", int((next["world"] as Dictionary).get("village_mode", -1)) == World.V_SURFACE)


# ------------------------------------------------------------------ НОВЫЙ ФАЙЛ

func _new_file() -> void:
	_make(World.V_DEEP)
	var deep: Vector2i = World.village_cell
	var fresh: Dictionary = Save.gather()
	ok("новый файл помнит, что деревня в пещере", World.village_mode == World.V_DEEP
			and int((fresh["world"] as Dictionary).get("village_mode", -1)) == World.V_DEEP)
	# Генератор «решил» иначе — файл главнее.
	_make(World.V_SURFACE)
	var done: bool = Save.apply(fresh)
	ok("пещера остаётся пещерой: та же клетка, жители на месте", done and World.village_mode == World.V_DEEP
			and World.village_cell == deep and _misfits().is_empty(), "режим %d, клетка %s (%s)" % [World.village_mode,
			World.village_cell, str(_misfits())])
	# Место сошлось — мир заново не строится: узлы жителей те же.
	var cats: Array = World.village_npcs.duplicate()
	World.village_force = World.V_DEEP
	var again: bool = Save.apply(fresh)
	ok("место сошлось — мир заново не строится", again and World.village_npcs == cats and World.village_cell == deep)


# ------------------------------------------------------------------ МИР ДО МУРГРАДА

func _before_village() -> void:
	for mode in [World.V_SURFACE, World.V_DEEP, World.V_SKY]:
		var name: String = ["на траве", "в небе", "в пещере"][mode]
		# Мир старой версии: деревни в нём нет вовсе.
		World.village_skip = true
		_make(mode)
		World.village_skip = false
		var bare: Dictionary = Save.gather()
		(bare["world"] as Dictionary).erase("village_mode")
		var empty: bool = World.village_cell.x < 0 and World.village_npcs.is_empty()
		# Новая версия: деревня есть, генератор ставит её по-своему.
		_make(mode)
		var cell: Vector2i = World.village_cell
		var street: bool = World.village_fits((bare["world"] as Dictionary)["tiles"])
		var done: bool = Save.apply(bare)
		ok("мир до Мурграда, генератор — %s: деревня пришла в мир и стоит на своей улице" % name, empty and not street
				and done and World.village_mode == mode and World.village_cell == cell and World.village_fits(World.tiles)
				and _misfits().is_empty(), "режим %d, клетка %s, была бы %s; %s" % [World.village_mode, World.village_cell, cell, str(_misfits())])
		ok("игроку сказано, что в мир пришёл Мурград (%s)" % name, note_has("В этот мир пришёл Мурград"))
		var next: Dictionary = Save.gather()
		ok("дальше файл помнит место деревни и улицу (%s)" % name,
				int((next["world"] as Dictionary).get("village_mode", -1)) == mode
				and World.village_fits((next["world"] as Dictionary)["tiles"]))


# ------------------------------------------------------------------ ТАБЛИЧКИ

func _signs() -> void:
	# Спрятанная деревня далеко от лагеря — к ней ведут таблички.
	_make(World.V_DEEP)
	ok("в мире есть руины с тайниками и таблички к деревне", World.ruin_caches.size() >= 2 and World.village_signs.size() >= 1,
			"руин %d, табличек %d" % [World.ruin_caches.size(), World.village_signs.size()])
	if World.ruin_caches.size() < 2 or World.village_signs.is_empty():
		return
	# Руина стоит не там, где её ставит генератор: табличка в породе, тайник «потерян».
	var rc: Dictionary = World.ruin_caches[0]
	var chest_cell: Vector2i = rc["cell"]
	var rock: Vector2i = Vector2i(int(rc["cx"]), int(rc["floor"]) + 2)
	World.set_tile(rock.x, rock.y, IDs.T.STONE)
	rc["sign_cell"] = rock
	(rc["sign"] as Node2D).position = World.cell_to_world(rock)
	rc["cell"] = rock
	rc["chest"] = null
	var moved: int = World.refit_ruin_signs()
	var back: Vector2i = rc["sign_cell"]
	ok("табличка руины из породы вернулась в комнату, тайник — со своим сундуком", moved >= 2 and not World.is_solid_cell(back)
			and World.is_solid_cell(back + Vector2i(0, 1)) and rc["cell"] == chest_cell and rc["chest"] is Chest
			and World.world_to_cell((rc["sign"] as Node2D).global_position) == back and (rc["sign"] as Node2D).visible,
			"табличка %s, сундук %s (был %s)" % [back, rc["cell"], chest_cell])
	# Руины с такой главой в мире нет: табличка прячется.
	var lost: Dictionary = World.ruin_caches[1]
	var term: Vector2i = Vector2i(-1, -1)
	for tc in World.terminal_chapters.keys():
		if int(World.terminal_chapters[tc]) == Lore.BASE_TERMINALS + int(lost["index"]):
			term = tc
	var rock2: Vector2i = Vector2i(int(lost["cx"]), int(lost["floor"]) + 2)
	World.set_tile(rock2.x, rock2.y, IDs.T.STONE)
	lost["sign_cell"] = rock2
	(lost["sign"] as Node2D).position = World.cell_to_world(rock2)
	World.terminal_chapters.erase(term)
	World.refit_ruin_signs()
	ok("руины с такой главой в мире нет — её табличка спрятана", term.x >= 0 and not (lost["sign"] as Node2D).visible)
	# Табличка «Мурград →» в породе съезжает на землю своего столбца.
	var road: Node2D = World.village_signs[0]
	var at: Vector2i = World.world_to_cell(road.global_position)
	road.position = World.cell_to_world(at + Vector2i(0, 3))
	var fixed: int = World.refit_village_signs()
	var now: Vector2i = World.world_to_cell(road.global_position)
	ok("табличка «Мурград →» из породы съехала на землю", fixed >= 1 and now.x == at.x and not World.is_solid_cell(now)
			and World.is_solid_cell(now + Vector2i(0, 1)), "была %s, стала %s" % [at, now])

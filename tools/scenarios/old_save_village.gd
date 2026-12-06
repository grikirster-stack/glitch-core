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
##    за собой не оставляет.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	var force0: int = World.village_force
	_old_file()
	_new_file()
	World.village_force = force0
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

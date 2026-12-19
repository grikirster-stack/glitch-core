extends ScenarioBase
## Дневник сессий сервера (#1481, этап 2 #1479): игрок вошёл — дневник, вышел — строка JSON в
## файле сессий и строка в журнал. Здесь «игрок» — свой герой: вход и выход зовём сами, дела —
## настоящими путями игры (копка, блок из лапы, рецепт, разговор, гибель).
##  * запись: ник, метка, мир, вход и выход, занятия, что копал, ставил, делал, с кем говорил,
##    гибели по причинам;
##  * короткая сессия (меньше порога) не пишется;
##  * флаг --diary=off выключает, по умолчанию дневник ведётся;
##  * файл больше 2 МБ уходит в «.old».

var _dir: String = ""


func run() -> void:
	player.invuln = 1.0e9
	_dir = "user://diary_scn~%d/" % OS.get_process_id()
	await wait(0.2)
	ok("флаг: по умолчанию дневник ведётся, --diary=off — нет", ServerDiary.wanted(PackedStringArray())
			and not ServerDiary.wanted(PackedStringArray(["--server", "--diary=off"]))
			and ServerDiary.wanted(PackedStringArray(["--diary=on"])))
	var sd: ServerDiary = ServerDiary.new()
	sd.dir = _dir
	sd.world = "Тест"
	sd.min_sec = 1.0
	sd.clock = func() -> float: return Game.game_time   # сценарий идёт быстрее часов
	scene.add_child(sd)
	sd.join(player)
	await _deeds()
	await wait(2.5)
	var rec: Dictionary = sd.leave(player)
	var lines: PackedStringArray = _lines()
	var back: Variant = JSON.parse_string(lines[0]) if lines.size() == 1 else null
	ok("вышел — одна строка JSON в файле сессий: ник, метка, мир, вход и выход", back is Dictionary
			and String(back.get("who", "?")) == String(player.nick) and back.get("key") is String
			and String(back.get("world", "")) == "Тест" and int(back.get("from", 0)) > 0
			and int(back.get("to", 0)) >= int(back.get("from", 0)) and int(back.get("sec", 0)) >= 1,
			lines[0].substr(0, 200) if lines.size() > 0 else "строк %d" % lines.size())
	var did: Dictionary = back.get("did", {}) if back is Dictionary else {}
	ok("в записи — что копал, ставил и делал", (did.get("dig", {}) as Dictionary).size() == 1
			and int((did.get("place", {}) as Dictionary).get(Tr.lower(DB.item_name(IDs.I.PLANKS)), 0)) == 1
			and int((did.get("craft", {}) as Dictionary).get(Tr.lower(DB.item_name(IDs.I.BARK)), 0)) == 2, str(did))
	ok("с кем говорил и гибели по причинам", back is Dictionary
			and int((back.get("talked", {}) as Dictionary).get(Village.shown_name(Village.NEIGHBOUR), 0)) == 1
			and int((back.get("deaths", {}) as Dictionary).get("lava", 0)) == 1,
			"%s %s" % [str(back.get("talked")), str(back.get("deaths"))] if back is Dictionary else "")
	ok("занятия по секундам и места", back is Dictionary and not (back.get("activity", {}) as Dictionary).is_empty()
			and not (back.get("areas", {}) as Dictionary).is_empty() and String(rec.get("who", "?")) == String(back.get("who", "")),
			str(back.get("activity")) if back is Dictionary else "")
	ok("вышел — дневник больше не слушает события героя", PlayDiary.listeners.filter(
			func(dd) -> bool: return dd.hero == player).is_empty())
	# Заглянул на миг — не пишем.
	sd.join(player)
	var short: Dictionary = sd.leave(player)
	ok("короткая сессия не пишется", short.is_empty() and _lines().size() == 1 and sd.written == 1)
	# Большой файл уходит в «.old».
	DirAccess.make_dir_recursive_absolute(_dir)
	var big: FileAccess = FileAccess.open(sd.path(), FileAccess.WRITE)
	big.store_string("x".repeat(ServerDiary.FILE_MAX + 10))
	big.close()
	sd.min_sec = 0.0
	sd.join(player)
	await wait(0.3)
	sd.leave(player)
	ok("файл больше 2 МБ ушёл в «.old», новый начат с одной строки", FileAccess.file_exists(sd.path() + ".old")
			and _lines().size() == 1)
	sd.queue_free()
	for f_name in DirAccess.get_files_at(_dir):
		DirAccess.remove_absolute(_dir + f_name)
	DirAccess.remove_absolute(_dir)
	clear_input()
	finish()


func _lines() -> PackedStringArray:
	var text: String = FileAccess.get_file_as_string(_dir + ServerDiary.FILE)
	var out: PackedStringArray = PackedStringArray()
	for l in text.split("\n"):
		if l.strip_edges() != "":
			out.append(l)
	return out


func _deeds() -> void:
	var x: int = World.beacon_cell.x + 30
	player._break_tile(Vector2i(x, World.surface[x] + 2))
	player.inv.add(IDs.I.PLANKS, 3)
	player.inv.selected = slot_of(IDs.I.PLANKS)
	var at: Vector2i = World.world_to_cell(player.global_position)
	for dy in [-1, 0, -2]:
		var done: bool = false
		for dx in [2, -2, 3, -3]:
			var c: Vector2i = at + Vector2i(dx, dy)
			if player.place_denial(c) == "":
				player._do_place(c)
				done = true
				break
		if done:
			break
	player.inv.add(IDs.I.LOG, 2)
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.BARK), null)
	Game.village_talk(player, Village.NEIGHBOUR)
	player.death_cause = "lava"
	player.died.emit()
	await wait(0.2)

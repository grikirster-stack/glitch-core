extends ScenarioBase
## Край дня (docs/adr/0023-daily-world.md, § 9, #1048): раз в неделю, в субботу, мир дня
## начинается не в Мурграде, а в другом краю.
##  * день недели по дате; суббота с 19 декабря 2026 — край по кругу котолёта: Снег, Грибной лес,
##    Город котиков, Горы, Адский край — и снова Снег; суббота раньше круга, воскресенье и
##    обычный номер мира — Мурград;
##  * задание края дня — из выполнимых в любом краю и не такое, как вчера и завтра;
##  * сессия меню: мир края — сид мира края от номера дня, край и номер (дата); мир из файла,
##    глава, мастерская, воскресенье и случайный номер — как были; номер, набранный руками, —
##    тот же мир края, что у мира дня;
##  * под кнопкой «Мир дня» в субботу — где сегодня мир и его номер; экран помещается;
##  * настоящий путь: из игры — в меню, «Мир дня» в субботу: мир построен в краю «Снег» по сиду
##    края, номер мира — дата (котолёт, журнал, задание дня), первые строки — про мир дня и край;
##    «Сохранить и выйти в меню» — кнопка узнаёт мир и продолжает его в том же краю.

const SAT: Dictionary = {"year": 2026, "month": 12, "day": 19}
const N: int = 20261219
const PROFILE: String = "user://daily_krai_scn/profile.cfg"
const SCENE_FRAMES: int = 900
const DAY: int = 2

var _seed0: int = 0


func run() -> void:
	await wait(0.2)
	player.invuln = 1.0e9
	var slot0: String = Save.slot
	var title0: String = Save.title
	var session0: Dictionary = Net.session.duplicate()
	var profile0: Dictionary = Net.local_profile.duplicate()
	var fake0: Dictionary = DailyWorld.fake_today
	var day0: int = Game.day_number
	_seed0 = World.world_seed
	_wipe()
	_calendar()
	_tasks()
	_sessions()
	_menu_note()
	DailyWorld.fake_today = SAT
	await _real_run()
	if scene != null and is_instance_valid(scene):
		scene.seed_value = _seed0
	_wipe()
	DailyWorld.fake_today = fake0
	Net.session = session0
	Net.local_profile = profile0
	Game.day_number = day0
	Save.slot = slot0
	Save.enter_slot(slot0)
	Save.title = title0
	Save.kept_title = ""
	if UI.pause != null:
		UI.pause.close()
	get_tree().paused = false
	UI.hud.clear_notes()
	if player != null and is_instance_valid(player):
		player.invuln = 0.0
	finish()


func _slot() -> String:
	return Save.title_slot(DailyWorld.title(SAT))


func _wipe() -> void:
	for s in [_slot(), Save.DEFAULT_SLOT]:
		Save.delete_world(String(s))


# ------------------------------------------------------------------ КАЛЕНДАРЬ

func _calendar() -> void:
	ok("день недели по дате: 13 декабря 2026 — воскресенье, 19-е — суббота, 1 января 2027 — пятница",
			DailyWorld.weekday({"year": 2026, "month": 12, "day": 13}) == 0 and DailyWorld.weekday(SAT) == 6
			and DailyWorld.weekday({"year": 2027, "month": 1, "day": 1}) == 5)
	var round_trip: Array = []
	for k in DailyWorld.KRAI_ORDER.size() + 1:
		var date: Dictionary = DailyWorld.date_of(N)
		for d in 7 * k:
			date = _next_day(date)
		round_trip.append(DailyWorld.krai_of(DailyWorld.number(date)))
	ok("субботы с 19 декабря — края по кругу котолёта: Снег, Грибной лес, Город котиков, Горы, Адский край, Ёлочный лес, Костяной край, снова Снег",
			round_trip == [Biomes.SNOW, Biomes.MUSHROOM, Biomes.CITY, Biomes.MOUNTAINS, Biomes.HELL, Biomes.FOREST, Biomes.BONES,
			Biomes.SNOW], str(round_trip))
	ok("суббота раньше круга, воскресенье, пятница и обычный номер мира — Мурград",
			DailyWorld.krai_of(20261212) == "" and DailyWorld.krai_of(20261220) == "" and DailyWorld.krai_of(20261218) == ""
			and DailyWorld.krai_of(31337) == "" and DailyWorld.krai_of(4242) == "" and DailyWorld.krai_of(0) == "")


func _next_day(date: Dictionary) -> Dictionary:
	var day: int = int(date["day"]) + 1
	var month: int = int(date["month"])
	var year: int = int(date["year"])
	if day > DailyWorld.month_days(year, month):
		day = 1
		month += 1
		if month > 12:
			month = 1
			year += 1
	return {"year": year, "month": month, "day": day}


# ------------------------------------------------------------------ ЗАДАНИЕ

func _tasks() -> void:
	var date: Dictionary = SAT
	var bad: Array = []
	for k in 30:
		var n: int = DailyWorld.number(date)
		var key: String = String(DailyWorld.task_of(n)["key"])
		var before: String = String(DailyWorld.task_of(DailyWorld.number(DailyWorld.day_before(date)))["key"])
		var after: String = String(DailyWorld.task_of(DailyWorld.number(_next_day(date)))["key"])
		var city: bool = DailyWorld.krai_of(n) == Biomes.CITY
		if (city and key != "errand") or (not city and not DailyWorld.KRAI_KEYS.has(key)) or key == before or key == after:
			bad.append("%d: %s (%s/%s)" % [n, key, before, after])
		for d in 7:
			date = _next_day(date)
	ok("тридцать суббот подряд: в Городе — «выполни поручение города», в других краях — выполнимое в любом краю; не как вчера и завтра",
			bad.is_empty(), str(bad))
	ok("поручение города — задание только для Города: на лугу его не выполнить", not DailyTask.possible("errand")
			and String(DailyWorld.task_of(20270102)["key"]) == "errand" and DailyWorld.krai_of(20270102) == Biomes.CITY)
	ok("19 декабря по кругу — «труба своего дома», а в краю — «спустись на пятьдесят клеток»; 20-е — как было",
			String(DailyWorld.task_of(N)["key"]) == "deep" and String(DailyWorld.task_of(20261220)["key"]) == "shades"
			and String(DailyWorld.task_of(20261218)["key"]) == "seeds")


# ------------------------------------------------------------------ СЕССИЯ

func _sessions() -> void:
	var daily: Dictionary = MainMenu.daily_session(SAT, {}, false)
	var want_seed: int = Biomes.world_seed(N, Biomes.SNOW)
	ok("«Мир дня» в субботу: сессия края — сид мира «Снег» от номера дня, край и номер (дата)",
			int(daily["seed"]) == want_seed and String(daily.get("krai", "")) == Biomes.SNOW and int(daily.get("home", 0)) == N
			and int(daily.get("daily", 0)) == N and DailyWorld.new_in(daily) == N and want_seed != N, str(daily))
	var typed: Dictionary = DailyWorld.krai_session(MainMenu.session_for(str(N), false))
	ok("номер, набранный руками, — тот же мир края, но без задания дня", int(typed["seed"]) == want_seed
			and String(typed.get("krai", "")) == Biomes.SNOW and not typed.has("daily"), str(typed))
	var load: Dictionary = {"mode": "single", "seed": N, "load": "slot"}
	var chapter: Dictionary = {"mode": "single", "seed": N, "mission": "siege"}
	var workshop: Dictionary = {"mode": "single", "seed": N, "creative": 2}
	var sunday: Dictionary = {"mode": "single", "seed": 20261220, "daily": 20261220}
	var random: Dictionary = MainMenu.session_for("", false)
	ok("мир из файла, глава, мастерская, воскресенье и случайный номер — как были",
			DailyWorld.krai_session(load) == load and DailyWorld.krai_session(chapter) == chapter
			and DailyWorld.krai_session(workshop) == workshop and DailyWorld.krai_session(sunday) == sunday
			and DailyWorld.krai_session(random) == random)
	var host: Dictionary = DailyWorld.krai_session({"mode": "host", "seed": N})
	ok("сетевая игра на номере субботы — тот же мир края", int(host["seed"]) == want_seed
			and String(host.get("krai", "")) == Biomes.SNOW and int(host.get("home", 0)) == N, str(host))


# ------------------------------------------------------------------ МЕНЮ

func _menu_note() -> void:
	var fresh: String = MainMenu.daily_note_text(SAT, {}, false)
	var started: String = MainMenu.daily_note_text(SAT, {"day": 3}, false)
	ok("под кнопкой «Мир дня» в субботу — край, номер мира и что завтра будет другой", fresh.contains("край дня")
			and fresh.contains("«Снег»") and fresh.contains("номер %d" % N) and fresh.contains("Завтра будет другой"), fresh)
	ok("начатый мир края — как любой начатый: продолжишь со смены", started.begins_with("Сегодняшний мир уже начат"), started)
	DirAccess.make_dir_recursive_absolute(PROFILE.get_base_dir())
	DirAccess.remove_absolute(TestEnv.file(PROFILE))
	var fake0: Dictionary = DailyWorld.fake_today
	DailyWorld.fake_today = SAT
	var menu: MainMenu = load("res://scenes/menu.tscn").instantiate()
	menu.profile_path = TestEnv.file(PROFILE)
	add_child(menu)
	menu.show_screen("free")
	var page: Control = menu.screens["free"]
	ok("экран «Свободная игра» со строкой края помещается по высоте 720", menu.daily_note.text == fresh
			and page.get_combined_minimum_size().y <= 700.0, "%.0f px" % page.get_combined_minimum_size().y)
	menu.queue_free()
	DailyWorld.fake_today = fake0
	DirAccess.remove_absolute(TestEnv.file(PROFILE))


# ------------------------------------------------------------------ НАСТОЯЩИЙ ПУТЬ

func _real_run() -> void:
	var profile_file: String = Profile.default_path()
	var had_profile: bool = FileAccess.file_exists(profile_file)
	var profile_bytes: PackedByteArray = FileAccess.get_file_as_bytes(profile_file) if had_profile else PackedByteArray()
	await _through_menu()
	if had_profile:
		var file: FileAccess = FileAccess.open(profile_file, FileAccess.WRITE)
		file.store_buffer(profile_bytes)
		file.close()
	else:
		DirAccess.remove_absolute(profile_file)


func _through_menu() -> void:
	var slot: String = _slot()
	var want_seed: int = Biomes.world_seed(N, Biomes.SNOW)
	runner.carry_over()
	var old_scene: Node = scene
	scene.exit_to_menu()
	var menu: MainMenu = await _scene_of(func(sc: Node) -> bool: return sc is MainMenu)
	ok("из игры — в главное меню", menu != null and not is_instance_valid(old_scene))
	if menu == null:
		return
	await _frames(3)
	menu.free_button.pressed.emit()
	ok("в субботу кнопка зовёт в мир дня, а под ней — край", menu.daily_button.text == "Мир дня · 19 декабря"
			and menu.daily_note.text.contains("«Снег»"), "%s | %s" % [menu.daily_button.text, menu.daily_note.text])
	var menu_id: int = menu.get_instance_id()
	menu.daily_button.pressed.emit()
	var world_scene: Node = await _game_scene(menu_id)
	ok("«Мир дня» в субботу — мир построен в краю «Снег» по сиду края", world_scene != null and runner.scene == world_scene
			and World.biome == Biomes.SNOW and World.world_seed == want_seed,
			"край %s, сид %d (ждали %d)" % [World.biome, World.world_seed, want_seed])
	if world_scene == null:
		return
	scene = world_scene
	player = world_scene.get("player")
	player.invuln = 1.0e9
	await _frames(2)
	ok("номер мира — дата: котолёт в «Снегу», журнал и задание дня знают номер дня", Game.voyage.home_seed == N
			and Game.voyage.biome == Biomes.SNOW and UI.journal.world_number() == N and DailyTask.number() == N
			and String(DailyTask.task().get("key", "")) == "deep" and Save.slot == slot and Save.title == DailyWorld.title(SAT),
			"дом %d, котолёт %s, журнал %d, задание %d «%s», слот %s" % [Game.voyage.home_seed, Game.voyage.biome,
			UI.journal.world_number(), DailyTask.number(), String(DailyTask.task().get("key", "")), Save.slot])
	ok("первые строки — мир дня, край и задание дня", note_has("Мир дня 19 декабря. У всех котиков сегодня такой же!")
			and note_has("Суббота — край дня: мир начинается не в Мурграде, а в краю «Снег».")
			and note_has(DailyTask.line()), _notes())
	ok("двора с Большим деревом в краю нет: он — дома, в Мурграде", not World.yard_wanted() and not World.yard_stands())
	# --- Поиграли смену-другую, «Сохранить и выйти в меню».
	Game.day_number = DAY
	var pm: PauseMenu = UI.pause
	pm.open()
	await _frames(2)
	runner.carry_over()
	old_scene = scene
	pm.exit_button.pressed.emit()
	var info: Dictionary = Save.slot_info(slot) if Save.exists(slot) else {}
	ok("в слоте мира дня — мир края: сид края, номер мира — дата", int(info.get("seed", 0)) == want_seed
			and int(info.get("home_seed", 0)) == N, str(info))
	menu = await _scene_of(func(sc: Node) -> bool: return sc is MainMenu)
	if menu == null:
		ok("снова главное меню", false)
		return
	await _frames(3)
	menu.free_button.pressed.emit()
	ok("кнопка узнаёт начатый мир края и называет смену", menu.daily_button.text == "Мир дня · 19 декабря · смена %d" % DAY
			and not MainMenu.daily_info(SAT).is_empty(), menu.daily_button.text)
	menu_id = menu.get_instance_id()
	menu.daily_button.pressed.emit()
	world_scene = await _game_scene(menu_id)
	ok("«Мир дня» ещё раз — тот же мир края из файла", world_scene != null and World.biome == Biomes.SNOW
			and World.world_seed == want_seed and Game.voyage.home_seed == N and Game.day_number == DAY,
			"край %s, сид %d, дом %d, смена %d" % [World.biome, World.world_seed, Game.voyage.home_seed, Game.day_number])
	if world_scene == null:
		return
	scene = world_scene
	player = world_scene.get("player")
	player.invuln = 1.0e9
	await _frames(2)
	ok("из файла про край второй раз не говорят: это загрузка", not note_has("край дня") and note_has("Забег загружен"),
			_notes())


func _scene_of(cond: Callable) -> Node:
	for _i in SCENE_FRAMES:
		await get_tree().process_frame
		var sc: Node = get_tree().current_scene
		if sc != null and cond.call(sc):
			return sc
	return null


func _game_scene(menu_id: int) -> Node:
	return await _scene_of(func(sc: Node) -> bool:
			return sc.get_instance_id() != menu_id and sc.has_method("exit_to_menu") and sc.get("player") != null)


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)

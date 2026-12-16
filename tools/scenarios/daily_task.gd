extends ScenarioBase
## Задание дня (docs/adr/0023-daily-world.md, § 7; DailyWorld.TASKS, DailyTask).
##  * у каждого дня одно задание из списка, по кругу: назавтра оно всегда другое, за одиннадцать
##    дней круг проходит весь; круг не рвётся на конце месяца, в високосный день и под Новый год;
##    в субботу края (§ 9) задание про Мурград заменено выполнимым в любом краю;
##  * задание есть только у мира дня в его слоте: в обычном мире, в мире с номером-датой в
##    другом слоте и в мастерской его нет;
##  * каждое задание засчитывается своим делом — ночь, руда, тени, задание жителя, семечки,
##    глубина, Большой Мур, труба своего дома, телескоп Звездочёта, секретик в домике, котёнок с
##    крыши, — и чужое дело в счёт не идёт; с заданием «котёнок» малыш на крыше бывает в каждую
##    смену, пока задание не выполнено (#1048);
##  * выполнено — строка героям и отметка; второй раз не празднуют; наград нет;
##  * в мире, где Большому Муру негде жить, его задание заменяется на «переживи ночь», и мир
##    это помнит; так же — в мире без Мурграда задания про трубу, телескоп и секретик;
##  * отметка и счёт переживают сохранение и рейс котолёта; файл до заданий — без отметки;
##  * строки: в начале мира дня, при загрузке (со счётом) и на странице «Мир» журнала;
##  * меню: под кнопкой «Мир дня» — задание; выполнено — так и сказано; про вчерашний мир —
##    до какой смены дошёл и выполнил ли задание (не выполнил — про задание молчит);
##    страница помещается на экран;
##  * по сети (§ 8): поле daily пакета GLOBAL несёт номер задания, счёт и «выполнено»; все
##    задания в него помещаются; задания, о которых говорит клиент, — из списка.

const TODAY: Dictionary = {"year": 2026, "month": 12, "day": 13}
const YESTERDAY: Dictionary = {"year": 2026, "month": 12, "day": 12}
const PROFILE: String = "user://daily_task_scn/profile.cfg"
## Смена, до которой «дошёл» вчерашний мир дня.
const DAY: int = 5

var _menu: MainMenu = null
var _home0: int = 0
var _keep: Dictionary = {}


func run() -> void:
	await wait(0.2)
	player.invuln = 1.0e9
	_home0 = Game.voyage.home_seed
	_keep = {"slot": Save.slot, "title": Save.title, "session": Net.session.duplicate(), "fake": DailyWorld.fake_today,
			"day": Game.day_number, "nights": Game.nights_survived, "ore": Game.stats_ore, "kills": Game.stats_kills,
			"village": Game.village.duplicate(true), "key": Game.daily_key, "have": Game.daily_have, "done": Game.daily_done}
	DailyWorld.fake_today = TODAY
	_wipe()
	_calendar()
	_only_daily()
	_counters()
	_quest()
	_seeds()
	_deep()
	await _mur()
	await _roof()
	await _scope()
	await _secret()
	_kitten()
	_no_village()
	_saved()
	_lines()
	_net_field()
	_menu_lines()
	_wipe()
	DirAccess.remove_absolute(TestEnv.file(PROFILE))
	DailyWorld.fake_today = _keep["fake"]
	DailyTask._mur_seed = -1
	Net.session = _keep["session"]
	Game.voyage.home_seed = _home0
	Game.day_number = int(_keep["day"])
	Game.nights_survived = int(_keep["nights"])
	Game.stats_ore = int(_keep["ore"])
	Game.stats_kills = int(_keep["kills"])
	Game.village = _keep["village"]
	Game.daily_key = String(_keep["key"])
	Game.daily_have = int(_keep["have"])
	Game.daily_done = bool(_keep["done"])
	Save.slot = String(_keep["slot"])
	Save.enter_slot(String(_keep["slot"]))
	Save.title = String(_keep["title"])
	UI.hud.clear_notes()
	player.invuln = 0.0
	finish()


func _slot(date: Dictionary) -> String:
	return Save.title_slot(DailyWorld.title(date))


func _wipe() -> void:
	for s in [_slot(TODAY), _slot(YESTERDAY)]:
		Save.delete_world(String(s))


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)


## Следующий день после date.
func _next(date: Dictionary) -> Dictionary:
	var d: Dictionary = date.duplicate()
	d["day"] = int(d["day"]) + 1
	if int(d["day"]) > DailyWorld.month_days(int(d["year"]), int(d["month"])):
		d["day"] = 1
		d["month"] = int(d["month"]) + 1
		if int(d["month"]) > 12:
			d["month"] = 1
			d["year"] = int(d["year"]) + 1
	return d


## Ближайший день, начиная с сегодняшнего, у которого задание key.
func _day_of(key: String) -> Dictionary:
	var d: Dictionary = TODAY
	# Три круга: в субботу края (§ 9) задание про Мурград заменено — оно найдётся в другой день.
	for _i in DailyWorld.TASKS.size() * 3:
		if String(DailyWorld.task_of(DailyWorld.number(d)).get("key", "")) == key:
			return d
		d = _next(d)
	return {}


## Идущая игра становится миром дня date: номер мира — дата, слот — мира дня. Задание — с начала.
func _as_daily(date: Dictionary) -> void:
	Game.voyage.home_seed = DailyWorld.number(date)
	Save.title = DailyWorld.title(date)
	Game.daily_key = ""
	Game.daily_have = 0
	Game.daily_done = false
	Game.nights_survived = 0
	Game.stats_ore = 0
	Game.stats_kills = 0
	DailyTask._mur_seed = World.world_seed
	DailyTask._mur_ok = true
	UI.hud.clear_notes()


func _key() -> String:
	return String(DailyTask.task().get("key", ""))


# ------------------------------------------------------------------ КАЛЕНДАРЬ

func _calendar() -> void:
	var keys: Dictionary = {}
	var texts_ok: bool = true
	for t in DailyWorld.TASKS:
		keys[String(t["key"])] = true
		var text: String = String(t["text"])
		if int(t["need"]) < 1 or text == "" or text.length() > 48 or text.ends_with(".") or text[0] != text[0].to_lower():
			texts_ok = false
	ok("заданий по кругу одиннадцать и одно — субботы Города; ключи разные; цель — короткая строка, которая встаёт после «Задание дня: »",
			DailyWorld.CIRCLE == 11 and DailyWorld.TASKS.size() == 12 and keys.size() == DailyWorld.TASKS.size() and texts_ok
			and String(DailyWorld.TASKS[DailyWorld.CIRCLE]["key"]) == "errand")
	ok("13 декабря 2026 — «найди Большого Мура и погладь его», 14-го — секретик, 15-го — «переживи ночь»",
			String(DailyWorld.task_of(20261213)["key"]) == "mur" and String(DailyWorld.task_of(20261214)["key"]) == "secret"
			and String(DailyWorld.task_of(20261215)["key"]) == "night"
			and DailyWorld.task_text(DailyWorld.task_of(20261213)) == "найди Большого Мура и погладь его",
			"%s, %s, %s" % [String(DailyWorld.task_of(20261213)["key"]), String(DailyWorld.task_of(20261214)["key"]),
			String(DailyWorld.task_of(20261215)["key"])])
	# Задания про Мурград в круге не стоят подряд: день в деревне, день — в поле и под землёй.
	var village_keys: Array = ["quest", "roof", "kitten", "scope", "secret"]
	var in_row: int = 0
	for i in DailyWorld.CIRCLE:
		var here: String = String(DailyWorld.TASKS[i]["key"])
		var after: String = String(DailyWorld.TASKS[(i + 1) % DailyWorld.CIRCLE]["key"])
		if village_keys.has(here) and village_keys.has(after):
			in_row += 1
	ok("задания про Мурград в круге не идут два дня подряд", in_row == 0, "подряд %d" % in_row)
	# Четыре года подряд: назавтра задание другое; круг за любые одиннадцать дней проходит весь,
	# а в субботу края (§ 9) задание из круга заменено выполнимым в любом краю, если оно про
	# Мурград, — в другие дни задание то, что по кругу.
	var d: Dictionary = TODAY
	var same: int = 0
	var short_week: int = 0
	var off_circle: int = 0
	var last: String = ""
	var window: Array = []
	for _i in 1500:
		var n: int = DailyWorld.number(d)
		var key: String = String(DailyWorld.task_of(n)["key"])
		var circle: String = String(DailyWorld.TASKS[posmod(DailyWorld.day_index(d) - DailyWorld.day_index(DailyWorld.CYCLE_FROM),
				DailyWorld.CIRCLE)]["key"])
		var krai: String = DailyWorld.krai_of(n)
		if last == key:
			same += 1
		last = key
		if DailyWorld.KRAI_TASK.has(krai):
			if key != String(DailyWorld.KRAI_TASK[krai]):
				off_circle += 1
		elif krai != "":
			if not DailyWorld.KRAI_KEYS.has(key) or (DailyWorld.KRAI_KEYS.has(circle) and key != circle):
				off_circle += 1
		elif key != circle:
			off_circle += 1
		window.append(circle)
		if window.size() > DailyWorld.CIRCLE:
			window.pop_front()
		if window.size() == DailyWorld.CIRCLE:
			var seen: Dictionary = {}
			for k in window:
				seen[k] = true
			if seen.size() != DailyWorld.CIRCLE:
				short_week += 1
		d = _next(d)
	ok("назавтра задание всегда другое, круг за одиннадцать дней проходит весь, в субботу края — выполнимое в краю, в субботу Города — его поручение, — и через конец месяца, 29 февраля и Новый год",
			same == 0 and short_week == 0 and off_circle == 0 and DailyWorld.number(d) > 20300000,
			"повторов %d, неполных кругов %d, мимо круга %d" % [same, short_week, off_circle])
	ok("вчера считается и через начало месяца и года; 1 марта високосного года — после 29 февраля",
			DailyWorld.day_before({"year": 2027, "month": 1, "day": 1}) == {"year": 2026, "month": 12, "day": 31}
			and DailyWorld.day_before({"year": 2024, "month": 3, "day": 1}) == {"year": 2024, "month": 2, "day": 29}
			and DailyWorld.day_before({"year": 2026, "month": 3, "day": 1}) == {"year": 2026, "month": 2, "day": 28}
			and DailyWorld.day_before(TODAY) == YESTERDAY and DailyWorld.day_index(TODAY) == DailyWorld.day_index(YESTERDAY) + 1)
	ok("у числа, которое не дата, задания нет; задание находится по ключу", DailyWorld.task_of(4242).is_empty()
			and DailyWorld.task_of(31337).is_empty() and String(DailyWorld.task_by_key("deep")["key"]) == "deep"
			and DailyWorld.task_by_key("нет такого").is_empty() and DailyWorld.task_by_key("").is_empty())


# ------------------------------------------------------------------ ТОЛЬКО В МИРЕ ДНЯ

func _only_daily() -> void:
	Game.voyage.home_seed = _home0
	Save.title = ""
	var plain: bool = DailyTask.task().is_empty() and DailyTask.line() == "" and DailyTask.number() == 0
	# Номер-дата, набранный руками: мир тот же, но слот не мира дня — задания нет.
	Game.voyage.home_seed = DailyWorld.number(TODAY)
	var typed: bool = DailyTask.task().is_empty()
	Save.title = "Мой мир"
	var other_slot: bool = DailyTask.task().is_empty()
	_as_daily(TODAY)
	var daily: bool = _key() == "mur" and DailyTask.number() == 20261213
	Game.creative = true
	var workshop: bool = DailyTask.task().is_empty()
	Game.creative = false
	Game.handmade = true
	var drawn: bool = DailyTask.task().is_empty()
	Game.handmade = false
	ok("задание есть только у мира дня в его слоте: в обычном мире, в мире с номером-датой в другом слоте, в мастерской и на её карте — нет",
			plain and typed and other_slot and daily and workshop and drawn,
			"обычный %s, по номеру %s, чужой слот %s, мир дня %s, мастерская %s, карта %s" % [str(plain), str(typed),
			str(other_slot), str(daily), str(workshop), str(drawn)])
	# В мире без задания события и счёт ничего не отмечают.
	Game.voyage.home_seed = _home0
	Save.title = ""
	Game.daily_done = false
	Game.daily_have = 0
	Game.nights_survived = 3
	DailyTask.note("mur")
	DailyTask.note("seeds")
	DailyTask.check()
	ok("в обычном мире ничего не считается и не отмечается", not Game.daily_done and Game.daily_have == 0 and not note_has("Задание дня"),
			_notes())


# ------------------------------------------------------------------ СЧЁТЧИКИ ИГРЫ

func _counters() -> void:
	# Ночь.
	_as_daily(_day_of("night"))
	var fish0: int = Profile.read_fish()
	var bag0: int = _bag_total()
	DailyTask.note("mur")
	DailyTask.note("quest")
	DailyTask.check()
	var idle: bool = not Game.daily_done and Game.daily_have == 0
	Game.nights_survived = 1
	DailyTask.check()
	ok("«переживи ночь»: чужие дела в счёт не идут; ночь пережита — задание выполнено, героям сказано", _key() == "night" and idle
			and Game.daily_done and DailyTask.done() and note_has("Задание дня выполнено: переживи ночь! Расскажи друзьям"), _notes())
	ok("наград за задание нет: рыбок и вещей в рюкзаке столько же", Profile.read_fish() == fish0 and _bag_total() == bag0,
			"рыбок %d → %d, вещей %d → %d" % [fish0, Profile.read_fish(), bag0, _bag_total()])
	UI.hud.clear_notes()
	Game.nights_survived = 2
	DailyTask.check()
	DailyTask.tick(DailyTask.POLL + 0.1)
	ok("второй раз выполненное задание не празднуют", Game.daily_done and not note_has("Задание дня выполнено"), _notes())
	# Руда.
	_as_daily(_day_of("ore"))
	Game.stats_ore = 9
	DailyTask.check()
	var nine: bool = not Game.daily_done and DailyTask.line() == "Задание дня: добудь десять кусков руды — 9 из 10."
	Game.stats_ore = 14
	DailyTask.tick(DailyTask.POLL + 0.1)
	ok("«добудь десять кусков руды»: девять — ещё нет и счёт в строке, десять — выполнено (сверяет раз в секунду)", _key() == "ore"
			and nine and Game.daily_done and DailyTask.have(DailyTask.task()) == 10 and note_has("Задание дня выполнено: добудь десять кусков руды"),
			"%s | %s" % [DailyTask.line(), _notes()])
	# Тени.
	_as_daily(_day_of("shades"))
	Game.stats_kills = 4
	DailyTask.check()
	var four: bool = not Game.daily_done
	Game.stats_kills = 5
	DailyTask.check()
	ok("«рассей пять теней»: четыре — ещё нет, пять — выполнено", _key() == "shades" and four and Game.daily_done, _notes())


func _bag_total() -> int:
	var n: int = 0
	for s in player.inv.slots:
		if not s.is_empty():
			n += s.count
	return n


# ------------------------------------------------------------------ ЗАДАНИЕ ЖИТЕЛЯ

func _quest() -> void:
	_as_daily(_day_of("quest"))
	Game.village = Village.fresh_state()
	var q: Dictionary = Village.quest(0, 0)
	var item: int = int(q["item"])
	var need: int = int(q["need"])
	while player.inv.count_of(item) > 0:
		player.inv.remove_id(item, 1)
	# Принёс не всё — задание жителя не сдано.
	player.inv.add(item, need - 1)
	Game.village_talk(player, 0)
	var part: bool = not Game.daily_done and Game.daily_have == 0
	player.inv.add(item, 1)
	Game.village_talk(player, 0)
	ok("«выполни задание жителя Мурграда»: принёс не всё — ещё нет; житель принял задание — выполнено", _key() == "quest" and part
			and Game.daily_done and Game.daily_have == 1 and int(Game.village[0][0]) == 1
			and note_has("Задание дня выполнено: выполни задание жителя Мурграда"), _notes())
	# Награда жителя — его, а не задания дня: убираем её из рюкзака, как взяли.
	var r: Dictionary = Village.reward(0, 0)
	player.inv.remove_id(int(r["item"]), int(r["count"]))


# ------------------------------------------------------------------ СЕМЕЧКИ

func _seeds() -> void:
	_as_daily(_day_of("seeds"))
	var camp: Vector2i = World.beacon_cell
	var planted: int = 0
	var after_two: String = ""
	var early: bool = false
	for dx in range(40, 260):
		var x: int = camp.x - dx
		if x < 8:
			break
		var c: Vector2i = Vector2i(x, World.surface[x] - 1)
		if World.plant_denial("apple", c) != "":
			continue
		if Game.plant_seed(player, IDs.I.SEED_APPLE, c) != "":
			continue
		planted += 1
		if planted == 2:
			after_two = DailyTask.line()
			early = Game.daily_done
		if planted >= 3:
			break
	ok("«посади три семечка»: два — ещё нет и счёт в строке, третье — выполнено", _key() == "seeds" and planted == 3 and not early
			and after_two == "Задание дня: посади три семечка — 2 из 3." and Game.daily_done and Game.daily_have == 3,
			"посажено %d | %s | %s" % [planted, after_two, _notes()])


# ------------------------------------------------------------------ ГЛУБИНА

func _deep() -> void:
	_as_daily(_day_of("deep"))
	var at0: Vector2 = player.global_position
	var x: int = World.world_to_cell(at0).x
	var top: int = int(World.surface[x])
	var on_ground: int = DailyTask.depth_now()
	# Герой «спускается»: счёт читает его клетку сразу, кадр физики между шагами не идёт.
	player.global_position = World.cell_to_world(Vector2i(x, top + 49))
	DailyTask.check()
	var almost: bool = not Game.daily_done and Game.daily_have == 49
	player.global_position = World.cell_to_world(Vector2i(x, top + 20))
	DailyTask.check()
	var kept: bool = Game.daily_have == 49 and DailyTask.line() == "Задание дня: спустись на пятьдесят клеток под землю — 49 из 50."
	player.global_position = World.cell_to_world(Vector2i(x, top + 50))
	DailyTask.check()
	player.global_position = at0
	player.vel = Vector2.ZERO
	ok("«спустись на пятьдесят клеток под землю»: считается самая большая глубина героя; сорок девять — ещё нет, пятьдесят — выполнено",
			_key() == "deep" and on_ground <= 3 and almost and kept and Game.daily_done, "у лагеря %d, счёт %d | %s" % [on_ground, Game.daily_have, _notes()])


# ------------------------------------------------------------------ БОЛЬШОЙ МУР

func _mur() -> void:
	_as_daily(TODAY)
	var at: Vector2 = player.global_position + Vector2(40.0, -10.0)
	var g: GiantCat = GiantCat.create(at, 5)
	World.add_world_node(g)
	g.global_position = at
	g.set_physics_process(false)
	await wait(0.1)
	# Сердитого Мура не погладить: это не в счёт.
	g.state = GiantCat.St.ANGRY
	g.pet(player)
	var angry: bool = not Game.daily_done and Game.daily_have == 0
	g.state = GiantCat.St.WANDER
	var said: String = g.pet(player)
	ok("«найди Большого Мура и погладь его»: сердитого не погладить; погладил спокойного — выполнено", _key() == "mur" and angry
			and said.contains("Мур") and Game.daily_done and note_has("Задание дня выполнено: найди Большого Мура и погладь его"), _notes())
	g.queue_free()
	player.hp = Player.MAX_HP
	await wait(0.1)
	# Мир, где Муру негде жить: задание попроще, и мир его помнит.
	_as_daily(TODAY)
	DailyTask._mur_ok = false
	var swapped: String = _key()
	DailyTask._mur_ok = true
	ok("в мире без Большого Мура его задание заменяется на «переживи ночь», и мир это помнит", swapped == "night"
			and Game.daily_key == "night" and _key() == "night" and DailyTask.line() == "Задание дня: переживи ночь.", DailyTask.line())


# ------------------------------------------------------------------ ТРУБА СВОЕГО ДОМА

func _roof() -> void:
	_as_daily(_day_of("roof"))
	var home: VillageHouse = World.house_of(-1)
	# Сосед с трубой: труба есть не у каждого дома, у дома героя — всегда.
	var neighbour: VillageHouse = null
	for h in World.village_houses:
		var house: VillageHouse = h
		if house.owner_index() >= 0 and house.chimney_top() < INF:
			neighbour = house
			break
	ok("у дома героя есть труба, и в Мурграде есть сосед с трубой", home != null and neighbour != null
			and home.chimney_top() < INF and DailyTask.possible("roof"))
	if home == null or neighbour == null:
		return
	var at0: Vector2 = player.global_position
	# Верх стены своего дома — ещё не труба; чужая труба — не своя.
	var wall: float = home.floor_left.y - float(VillageHouse.FLOOR1_ROWS) * VillageHouse.C - VillageHouse.LEDGE_RISE
	await _land_on(wall, home.floor_left.x + home.wall_w() * 0.5)
	var on_wall: bool = player.on_ledge and player.ledge_house == home and not Game.daily_done
	await _land_on(neighbour.chimney_top(), _chimney_x(neighbour))
	var other: bool = player.on_ledge and player.ledge_house == neighbour and not Game.daily_done and Game.daily_have == 0
	await _land_on(home.chimney_top(), _chimney_x(home))
	ok("«заберись на трубу своего дома»: верх стены и чужая труба — ещё нет; встал на свою трубу — выполнено", _key() == "roof"
			and on_wall and other and player.on_ledge and player.ledge_house == home and Game.daily_done
			and note_has("Задание дня выполнено: заберись на трубу своего дома"),
			"стена %s, чужая %s | %s" % [str(on_wall), str(other), _notes()])
	player.global_position = at0
	player.vel = Vector2.ZERO
	await wait(0.3)


## Мировой x середины трубы дома.
func _chimney_x(house: VillageHouse) -> float:
	return house.floor_left.x + float(house.chimney["x"]) + float(house.chimney["w"]) * 0.5


## Поставить героя на уступ высоты y в точке x — чуть выше него, стоящим — и дождаться посадки.
func _land_on(y: float, x: float) -> void:
	player.global_position = Vector2(x, y - Player.SIZE.y * 0.5 - 0.1)
	player.vel = Vector2.ZERO
	player.on_ground = true
	player.on_ledge = false
	player.on_slope = false
	player.set("_ledge_from", -INF)
	await wait(0.3)


# ------------------------------------------------------------------ ТЕЛЕСКОП ЗВЕЗДОЧЁТА

func _scope() -> void:
	_as_daily(_day_of("scope"))
	var house: VillageHouse = World.house_of(Village.STARGAZER)
	ok("у Звездочёта есть обсерватория", house != null and DailyTask.possible("scope"))
	if house == null:
		return
	var at0: Vector2 = player.global_position
	player.call("_enter_house", house)
	await wait(0.3)
	var it: HouseInterior = house.interior
	var telescope: Dictionary = {}
	var globe: Dictionary = {}
	for x in it.items:
		if String(x["kind"]) == "telescope":
			telescope = x
		elif String(x["kind"]) == "globe":
			globe = x
	# Глобус рядом с телескопом — не телескоп.
	if not globe.is_empty():
		it.interact(globe, player)
	var idle: bool = not Game.daily_done and Game.daily_have == 0
	if not telescope.is_empty():
		player.global_position = it.item_pos(telescope)
		it.interact(telescope, player)
	await wait(0.2)
	ok("«загляни в телескоп Звездочёта»: глобус не в счёт; открыл вид в небо — выполнено", _key() == "scope" and idle
			and not telescope.is_empty() and UI.telescope.visible and Game.daily_done
			and note_has("Задание дня выполнено: загляни в телескоп Звездочёта"), _notes())
	UI.telescope.close()
	player.call("_leave_house")
	player.global_position = at0
	player.vel = Vector2.ZERO
	await wait(0.3)


# ------------------------------------------------------------------ СЕКРЕТИК В ДОМИКЕ

func _secret() -> void:
	_as_daily(_day_of("secret"))
	var house: VillageHouse = World.house_of(Village.ELDER)
	ok("у Бабушки Мурлыки есть дом с тайником", house != null and DailyTask.possible("secret"))
	if house == null:
		return
	var at0: Vector2 = player.global_position
	var fish0: int = Profile.read_fish()
	player.call("_enter_house", house)
	await wait(0.3)
	var it: HouseInterior = house.interior
	var secret: Dictionary = {}
	var other: Dictionary = {}
	for x in it.items:
		if String(x["kind"]) == "secret":
			secret = x
		elif String(x["kind"]) == "bowl" or String(x["kind"]) == "shelf":
			other = x
	if not other.is_empty():
		it.interact(other, player)
	var idle: bool = not Game.daily_done and Game.daily_have == 0
	# Тайник этого мира мог найти сценарий раньше: флажок лежит в профиле — снимаем его, а в
	# конце возвращаем профиль, каким он был.
	var found_before: bool = Profile.read_flag("secrets", it.secret_key())
	_forget_secret(it.secret_key())
	if not secret.is_empty():
		secret["done"] = false
	var said: String = it.interact(secret, player) if not secret.is_empty() else ""
	ok("«найди секретик в домике Мурграда»: миска и полка не в счёт; заглянул в тайник — выполнено", _key() == "secret" and idle
			and said.contains("Секретик") and Game.daily_done and note_has("Задание дня выполнено: найди секретик в домике Мурграда"),
			"«%s» | %s" % [said, _notes()])
	# Тот же мир с начала (сохранение стёрли, а флажок секретика в профиле остался): тайник
	# пуст, но заглянуть в него — то же дело.
	_as_daily(_day_of("secret"))
	var again: String = it.interact(secret, player) if not secret.is_empty() else ""
	ok("тайник уже пуст — заглянул, и задание всё равно выполнено; рыбок за задание нет", again.contains("уже нашёл")
			and Game.daily_done and Profile.read_fish() == fish0, "«%s», рыбок %d → %d" % [again, fish0, Profile.read_fish()])
	if not found_before:
		_forget_secret(it.secret_key())
		if not secret.is_empty():
			secret["done"] = false
	player.call("_leave_house")
	player.global_position = at0
	player.vel = Vector2.ZERO
	await wait(0.3)


# ------------------------------------------------------------------ КОТЁНОК С КРЫШИ

## «Сними котёнка с крыши и отнеси домой» (#1048): в мире дня с этим заданием малыш на крыше в
## каждую смену со второй, пока задание не выполнено; донёс домой — выполнено. Как малыша носят
## и отдают, проверяет kitten_roof.
func _kitten() -> void:
	var keep: Array = [Game.day_number, Game.time_of_day, Game.kitten_key, Game.kittens_saved, Game.kittens_in_scenario]
	# Смена, в которую обычный жребий котят не даёт.
	var quiet: int = -1
	for d in range(Balance.KITTEN_FROM_DAY, Balance.KITTEN_FROM_DAY + 60):
		if Game.kitten_order(World.world_seed, d).is_empty():
			quiet = d
			break
	Game.kittens_in_scenario = true
	Game.time_of_day = 0.3
	Game.day_number = quiet
	# Другое задание — в такую смену котят нет, как и раньше.
	_as_daily(_day_of("night"))
	Game.kitten_key = ""
	Game._tick_kitten()
	var none: bool = not is_instance_valid(Game._kitten)
	_as_daily(_day_of("kitten"))
	ok("задание «котёнок» в этом мире выполнимо: есть крыша, куда малыш сядет", _key() == "kitten" and DailyTask.possible("kitten"))
	Game.kitten_key = ""
	Game._tick_kitten()
	var k: Kitten = Game._kitten if is_instance_valid(Game._kitten) else null
	ok("в смену без котят по жребию — с этим заданием малыш на крыше; с другим заданием — нет", quiet >= 0 and none
			and k != null and DailyTask.wants("kitten"), "смена %d" % quiet)
	var other: bool = Game.daily_have == 0 and not Game.daily_done
	if k != null:
		Game.kitten_saved(k, player)
	ok("«сними котёнка с крыши»: донёс малыша домой — задание выполнено, героям сказано", other and Game.daily_done
			and not DailyTask.wants("kitten") and note_has("Задание дня выполнено: сними котёнка с крыши и отнеси домой"), _notes())
	# Выполнено — в следующую тихую смену котят снова нет: жребий как у всех.
	var next_quiet: int = -1
	for d in range(quiet + 1, quiet + 60):
		if Game.kitten_order(World.world_seed, d).is_empty():
			next_quiet = d
			break
	if k != null and is_instance_valid(k):
		k.queue_free()
	Game._kitten = null
	Game.day_number = next_quiet
	Game.kitten_key = ""
	Game._tick_kitten()
	ok("задание выполнено — в тихую смену малыша снова нет", next_quiet >= 0 and not is_instance_valid(Game._kitten),
			"смена %d" % next_quiet)
	if is_instance_valid(Game._kitten):
		Game._kitten.queue_free()
	Game._kitten = null
	Game.day_number = int(keep[0])
	Game.time_of_day = float(keep[1])
	Game.kitten_key = String(keep[2])
	Game.kittens_saved = int(keep[3])
	Game.kittens_in_scenario = bool(keep[4])


## Снять в профиле флажок «секретик найден» с ключом key.
func _forget_secret(key: String) -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, Profile.default_path())
	if cfg.has_section_key("secrets", key):
		cfg.erase_section_key("secrets", key)
		Profile.store(cfg, Profile.default_path())


## Мир без Мурграда: задания про трубу, телескоп, секретик и котёнка заменяются на «переживи ночь».
func _no_village() -> void:
	var houses: Array = World.village_houses
	World.village_houses = []
	var swapped: PackedStringArray = PackedStringArray()
	for key in ["roof", "scope", "secret", "kitten"]:
		_as_daily(_day_of(String(key)))
		swapped.append(_key())
	World.village_houses = houses
	ok("в мире без Мурграда задания про трубу, телескоп, секретик и котёнка заменяются на «переживи ночь», и мир это помнит",
			swapped == PackedStringArray(["night", "night", "night", "night"]) and Game.daily_key == "night" and _key() == "night",
			str(swapped))


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saved() -> void:
	_as_daily(_day_of("seeds"))
	DailyTask.note("seeds", 2)
	var state: Dictionary = Game.save_state()
	Game.daily_key = ""
	Game.daily_have = 0
	Game.load_state(state)
	var mid: bool = Game.daily_key == "seeds" and Game.daily_have == 2 and not Game.daily_done
	DailyTask.note("seeds")
	state = Game.save_state()
	Game.daily_done = false
	Game.daily_have = 0
	Game.load_state(state)
	var end: bool = Game.daily_done and Game.daily_have == 3
	# Файл до заданий: полей нет — задание этого мира не начато.
	for f in ["daily_key", "daily_have", "daily_done"]:
		state.erase(f)
	Game.load_state(state)
	ok("счёт и отметка переживают сохранение; в файле до заданий задание не начато", mid and end and Game.daily_key == ""
			and Game.daily_have == 0 and not Game.daily_done, "посередине %s, в конце %s" % [str(mid), str(end)])
	# Котолёт: задание — у всей игры, а не у края. Счёт летит с героями в другой мир и обратно.
	_as_daily(_day_of("seeds"))
	DailyTask.note("seeds", 2)
	var keep: Dictionary = Game.voyage._keep_global()
	Game.daily_key = ""
	Game.daily_have = 0
	Game.daily_done = true
	Game.voyage._restore_global(keep)
	ok("котолёт: задание дня и счёт летят с героями в другой край", Game.daily_key == "seeds" and Game.daily_have == 2
			and not Game.daily_done, "%s, %d" % [Game.daily_key, Game.daily_have])
	# Отметку видно и в списке сохранений: её читает меню.
	_as_daily(TODAY)
	var slot: String = _slot(TODAY)
	Save.slot = slot
	var fresh: bool = Save.save_game(slot) and String(Save.slot_info(slot)["daily_key"]) == "" and not bool(Save.slot_info(slot)["daily_done"])
	DailyTask.note("mur")
	var marked: bool = Save.save_game(slot) and String(Save.slot_info(slot)["daily_key"]) == "mur" and bool(Save.slot_info(slot)["daily_done"])
	ok("в файле мира дня — его задание и отметка: до первого счёта пусто, после — «mur» и «выполнено»", fresh and marked,
			"сначала %s, потом %s" % [str(fresh), str(marked)])
	Save.delete_world(slot)


# ------------------------------------------------------------------ СТРОКИ В МИРЕ

func _lines() -> void:
	# Новый мир дня: за приветствием — задание.
	_as_daily(TODAY)
	Net.session = {"mode": "single", "seed": 20261213, "hardcore": false, "daily": 20261213}
	scene._intro_notify()
	ok("в начале мира дня за приветствием — задание дня", note_has("Мир дня 13 декабря. У всех котиков сегодня такой же!")
			and note_has("Задание дня: найди Большого Мура и погладь его."), _notes())
	var longest: int = 0
	for t in DailyWorld.TASKS:
		longest = maxi(longest, ("Задание дня выполнено: %s! Расскажи друзьям — у них сегодня такой же мир." % String(t["text"])).length())
	ok("самая длинная строка о задании помещается в ленту", longest <= HUD.NOTE_LONG * 2, "%d знаков" % longest)
	# Загрузка: задание со счётом; выполненное — так и сказано.
	_as_daily(_day_of("seeds"))
	DailyTask.note("seeds")
	UI.hud.clear_notes()
	DailyTask.announce()
	var mid: bool = note_has("Задание дня: посади три семечка — 1 из 3.")
	DailyTask.note("seeds", 2)
	UI.hud.clear_notes()
	DailyTask.announce()
	ok("при загрузке мира дня — задание со счётом, а выполненное так и названо", mid
			and note_has("Задание дня выполнено: посади три семечка."), _notes())
	# Журнал, страница «Мир».
	var card_done: String = ""
	for row in UI.journal.world_card():
		if String(row[0]).begins_with("Задание дня"):
			card_done = "%s/%s" % [String(row[0]), String(row[1])]
	_as_daily(_day_of("ore"))
	Game.stats_ore = 4
	var card: String = ""
	for row in UI.journal.world_card():
		if String(row[0]).begins_with("Задание дня"):
			card = "%s/%s" % [String(row[0]), String(row[1])]
	Game.voyage.home_seed = _home0
	Save.title = ""
	var none: bool = true
	for row in UI.journal.world_card():
		if String(row[0]).begins_with("Задание дня"):
			none = false
	ok("страница «Мир» журнала: задание со счётом, выполненное — другим цветом; в обычном мире строки нет",
			card == "Задание дня: добудь десять кусков руды — 4 из 10./gold"
			and card_done == "Задание дня выполнено: посади три семечка./ok" and none, "%s | %s" % [card, card_done])


# ------------------------------------------------------------------ ПО СЕТИ (§ 8)

## Поле daily пакета GLOBAL: хост кладёт номер задания + 1, «выполнено» и счёт, клиент читает.
## Само поле от сети не зависит — net_bits считает задание этого мира.
func _net_field() -> void:
	_as_daily(_day_of("seeds"))
	Game.daily_have = 2
	var idx: int = DailyTask.index_of("seeds")
	var bits: int = DailyTask.net_bits()
	var open: bool = (bits & DailyTask.NET_TASK_MASK) == idx + 1 and (bits & DailyTask.NET_DONE_BIT) == 0 \
			and (bits >> DailyTask.NET_HAVE_SHIFT) == 2
	Game.daily_done = true
	var done: bool = (DailyTask.net_bits() & DailyTask.NET_DONE_BIT) != 0
	Game.voyage.home_seed = _home0
	Save.title = ""
	Game.daily_key = ""
	Game.daily_have = 0
	Game.daily_done = false
	var none: bool = DailyTask.net_bits() == 0
	ok("поле daily пакета GLOBAL: номер задания, счёт и «выполнено»; без задания — ноль", idx >= 0 and open and done and none,
			"номер %d, поле %d" % [idx, bits])
	var fits: bool = DailyWorld.TASKS.size() + 1 <= DailyTask.NET_TASK_MASK
	for t in DailyWorld.TASKS:
		if int(t["need"]) > DailyTask.NET_HAVE_MAX:
			fits = false
	var known: bool = true
	for key in DailyTask.CLIENT_KEYS:
		if DailyTask.index_of(String(key)) < 0:
			known = false
	ok("все задания помещаются в поле (номер — пять бит, счёт — десять); задания, о которых говорит клиент, — из списка",
			fits and known, "заданий %d" % DailyWorld.TASKS.size())



# ------------------------------------------------------------------ МЕНЮ

func _menu_lines() -> void:
	var task: String = "найди Большого Мура и погладь его"
	var fresh: String = MainMenu.daily_task_text(TODAY, {}, {}, false)
	var begun: String = MainMenu.daily_task_text(TODAY, {"day": 2, "daily_key": "mur", "daily_done": false}, {}, false)
	var done: String = MainMenu.daily_task_text(TODAY, {"day": 2, "daily_key": "mur", "daily_done": true}, {}, false)
	var hard: String = MainMenu.daily_task_text(TODAY, {"day": 2, "daily_key": "mur", "daily_done": true}, {}, true)
	var swapped: String = MainMenu.daily_task_text(TODAY, {"day": 2, "daily_key": "night", "daily_done": false}, {}, false)
	ok("меню: под кнопкой — задание дня; в начатом мире выполненное так и названо; «Одна жизнь» начинает с начала",
			fresh == "Задание дня: %s." % task and begun == fresh and done == "Задание дня выполнено: %s." % task and hard == fresh,
			"%s | %s | %s" % [fresh, done, hard])
	ok("меню называет то задание, которое мир помнит сам", swapped == "Задание дня: переживи ночь.", swapped)
	var won: String = MainMenu.daily_task_text(TODAY, {}, {"day": DAY, "daily_done": true}, false)
	var played: String = MainMenu.daily_task_text(TODAY, {}, {"day": DAY, "daily_done": false}, false)
	ok("про вчерашний мир: до какой смены дошёл и что задание выполнено; не выполнил — про задание молчит",
			won == "Задание дня: %s. Вчера ты дошёл до смены 5 и выполнил задание." % task
			and played == "Задание дня: %s. Вчера ты дошёл до смены 5." % task and not played.contains("не выполн"), "%s | %s" % [won, played])
	# Настоящие файлы: вчерашний мир дня со сменой и отметкой, сегодняшний — начат и выполнен.
	_as_daily(YESTERDAY)
	Game.day_number = DAY
	Game.daily_key = String(DailyWorld.task_of(DailyWorld.number(YESTERDAY))["key"])
	Game.daily_done = true
	Save.slot = _slot(YESTERDAY)
	var wrote: bool = Save.save_game(_slot(YESTERDAY))
	_as_daily(TODAY)
	Game.day_number = 2
	DailyTask.note("mur")
	Save.slot = _slot(TODAY)
	wrote = Save.save_game(_slot(TODAY)) and wrote
	DirAccess.make_dir_recursive_absolute(PROFILE.get_base_dir())
	DirAccess.remove_absolute(TestEnv.file(PROFILE))
	_menu = load("res://scenes/menu.tscn").instantiate()
	_menu.profile_path = TestEnv.file(PROFILE)
	add_child(_menu)
	_menu.show_screen("free")
	_menu.refresh_daily()
	var shown: String = _menu.daily_task_note.text
	ok("на экране «Свободная игра» вторая строка под кнопкой — задание и вчерашний мир", wrote and _menu.daily_task_note.is_visible_in_tree()
			and _menu.daily_task_note.get_index() == _menu.daily_note.get_index() + 1
			and shown == "Задание дня выполнено: %s. Вчера ты дошёл до смены 5 и выполнил задание." % task, shown)
	var page: Control = _menu.screens["free"]
	var wide: Array = []
	for c in page.find_children("*", "Control", true, false):
		if (c as Control).is_visible_in_tree() and (c as Control).size.x > _menu.size.x + 1.0:
			wide.append((c as Control).get_class())
	ok("страница с самой длинной строкой задания помещается: по высоте 720 и по ширине окна",
			page.get_combined_minimum_size().y <= 700.0 and wide.is_empty(),
			"%.0f px, шире окна: %s" % [page.get_combined_minimum_size().y, str(wide)])
	# Завтра: задание другое, а «вчера» — сегодняшний мир.
	DailyWorld.fake_today = _next(TODAY)
	_menu.refresh_daily()
	ok("наступило завтра — задание другое, а «вчера» — уже сегодняшний мир", _menu.daily_task_note.text
			== "Задание дня: найди секретик в домике Мурграда. Вчера ты дошёл до смены 2 и выполнил задание.", _menu.daily_task_note.text)
	DailyWorld.fake_today = TODAY
	_menu.queue_free()
	_menu = null

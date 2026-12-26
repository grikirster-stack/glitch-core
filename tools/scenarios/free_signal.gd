extends ScenarioBase
## Свободная игра — постоянная база (ADR-006 § 2, § 4, § 6, #315).
##
## Новый мир строится сразу: ядро запускается без горелки, руды и ночи.
## Успех пишет signal_sent и signal_sends, часы и ввод не встают, экран победы
## не открывается. Второй сигнал доходит до второй передачи.
## Сигнал ушёл — каждый житель радуется по-своему, по разу за игру; Зелёнчик о сигнале больше
## не просит.
## Метка базы рождается у капсулы. Открытие сундука её не двигает: перенос —
## кнопка «Сделать меткой базы» в окне. Чужой сундук и перенос посреди налёта
## точку этой волны не двигают.
## Старый файл: идущий сигнал продолжает свой таймер, дуги и история на месте.
## Глава кампании по-прежнему заканчивается экраном. Хардкор сигнал не кончает: одна жизнь —
## про смерть.
##
## На dbcfeb8 красный: запуск без этапов 1–3 отказывает, успех ставит WON
## и глушит часы, метки базы нет. Методы новой ветки спрашиваем через has_method,
## чтобы на базе это была проверка, а не ошибка скрипта.


const SLOT: String = "free_signal"
## Реплика жителя о сигнале не длиннее, как у версий «Кто стучит?» (knock_prologue).
const LINE_MAX: int = 140
## Чего жители о сигнале не говорят: кто стучит снизу и ответит ли — дело писем (ADR-039).
const SECRETS: Array[String] = ["котён", "кошк", "луминар", "отзов", "снизу", "спас"]


func run() -> void:
	player.invuln = 1.0e9
	await _free_launch()
	await _second_signal()
	_villagers()
	await _base_mark()
	await _old_save()
	await _campaign_and_hardcore()
	finish()


# ------------------------------------------------------------------ ЗАПУСК

## Новый мир: ядро и шесть дуг достаточны. Горелка, руда и ночь не нужны.
func _free_launch() -> void:
	var cell: Vector2i = _place_core(World.beacon_cell + Vector2i(2, 0))
	ok("ядро поставлено в новом мире", cell.x >= 0 and Game.core_placed(), str(cell))
	if cell.x < 0:
		return
	_feed_six()
	ok("шесть дуг горят", Game.core_arcs == Game.CORE_ARCS_FREE, str(Game.core_arcs))
	ok("этапы 1–3 не сданы", Game.tasks_done == 0 and Game.stats_ore == 0
			and Game.nights_survived == 0 and not Game.free_ready(),
			"руда %d, ночей %d" % [Game.stats_ore, Game.nights_survived])
	var launched: bool = Game.core_launch()
	ok("запуск без этапов 1–3", launched and Game.relay_active, Game.core_block_text())
	ok("удержание — 90 с", is_equal_approx(Game.relay_timer, Balance.RELAY_TIME),
			"%.1f" % Game.relay_timer)
	var t0: float = Game.game_time
	var day0: int = Game.day_number
	var clock0: float = Game.time_of_day
	Game.relay_timer = 0.05
	var done: bool = await wait_until(func() -> bool: return Game.signal_sends >= 1, 2.0)
	await await_frame()
	var es: EndScreen = scene.get("end_screen")
	ok("сигнал записан, мир не встал", done and Game.signal_sent and Game.signal_sends == 1
			and Game.state == Game.State.PLAYING and not Game.relay_active,
			"state=%d sends=%d" % [Game.state, Game.signal_sends])
	ok("экран победы не открылся", es == null or not es.visible,
			es.title if es != null and es.visible else "")
	ok("сутки идут после сигнала", Game.game_time > t0 + 0.02 and Game.time_of_day != clock0,
			"время %.2f → %.2f, сутки %.3f → %.3f" % [t0, Game.game_time, clock0, Game.time_of_day])
	# Ввод жив: клик копает клетку. На старом пути экран победы его съедает.
	var dig: Vector2i = find_mineable()
	ok("есть клетка под клик", dig.x >= 0, str(dig))
	if dig.x >= 0:
		var before: int = World.get_tile_v(dig)
		aim(World.cell_to_world(dig))
		press_mouse(MOUSE_BUTTON_LEFT)
		await wait(0.6)
		release_mouse(MOUSE_BUTTON_LEFT)
		ok("клик после сигнала копает", World.get_tile_v(dig) != before,
				"тайл %d → %d" % [before, World.get_tile_v(dig)])
	ok("смена не сброшена сигналом", Game.day_number == day0, "%d → %d" % [day0, Game.day_number])
	# Старый путь оставил WON: дальше сценарий не имеет смысла, но проверки метки
	# должны отчитаться. Возвращаем PLAYING, чтобы загрузка и глава не упирались в экран.
	if Game.state != Game.State.PLAYING:
		Game.set_state(Game.State.PLAYING)
		if es != null and es.has_method("hide_end"):
			es.hide_end()


## Второй сигнал в том же мире: ещё 90 с, счётчик 2, снова без экрана.
func _second_signal() -> void:
	Game.signal_sent = true
	var again: bool = Game.core_launch()
	ok("второй запуск ядра", again and Game.relay_active, Game.core_block_text())
	if not Game.relay_active:
		return
	Game.relay_timer = 0.05
	var want: int = Game.signal_sends + 1
	var done: bool = await wait_until(func() -> bool: return Game.signal_sends >= want, 2.0)
	await await_frame()
	var es: EndScreen = scene.get("end_screen")
	ok("вторая передача в том же мире", done and Game.signal_sends >= 2
			and Game.state == Game.State.PLAYING and Game.signal_sent,
			"state=%d sends=%d" % [Game.state, Game.signal_sends])
	ok("второй сигнал тоже без экрана", es == null or not es.visible)
	if Game.state != Game.State.PLAYING:
		Game.set_state(Game.State.PLAYING)
		if es != null and es.has_method("hide_end"):
			es.hide_end()


# ------------------------------------------------------------------ ЖИТЕЛИ О СИГНАЛЕ

func _villagers() -> void:
	var village0: Array = Game.village.duplicate(true)
	Game.village = Village.fresh_state()
	Game.signal_told = 0
	var bad: Array = []
	for line in Village.AFTER_SIGNAL:
		if line.length() > LINE_MAX or not fits_feed(line):
			bad.append("длинно: " + line)
		for word in SECRETS:
			if line.to_lower().contains(word):   # i18n: регистр — ищем по русским словам
				bad.append("%s: %s" % [word, line])
	ok("о сигнале говорит каждый житель, коротко и без разгадок", bad.is_empty()
			and Village.AFTER_SIGNAL.size() == Village.count(), " | ".join(PackedStringArray(bad)))
	for i in Village.count():
		_drop(int(Village.quest(i, 0)["item"]))
	Game.signal_sent = false
	var asks: String = Tr.shown(Game.village_talk(player, Village.GREENIE))
	Game.signal_sent = true
	ok("до сигнала Зелёнчик о нём просит, и радоваться ещё нечему", asks.contains("Хочу послать сигнал домой")
			and Game.signal_told == 0, asks)
	# Рыжику принесли часть того, что он просил: сначала задание.
	var ore: int = int(Village.quest(Village.SMITH, 0)["item"])
	player.inv.add(ore, 1)
	var first: String = Tr.shown(Game.village_talk(player, Village.SMITH))
	ok("принёс, что просили, — сначала задание", first.contains("Принеси ещё") and Game.signal_told == 0
			and player.inv.count_of(ore) == 0, first)
	Game.village = Village.fresh_state()
	var wrong: Array = []
	for i in Village.count():
		var said: String = Game.village_talk(player, i)
		var next: String = Tr.shown(Game.village_talk(player, i))
		if said != Village.AFTER_SIGNAL[i] or next == "" or Village.AFTER_SIGNAL.has(next) \
				or next.contains("Хочу послать сигнал"):
			wrong.append("%d: %s | %s" % [i, said, next])
	ok("каждый радуется сигналу по разу, дальше — обычный разговор, и о сигнале уже не просят", wrong.is_empty(),
			" | ".join(PackedStringArray(wrong)))
	_villagers_kept()
	Game.village = village0


## Кто уже порадовался, помнит файл и помнит перелёт; в файле до этого поля не говорил никто. В своём
## мире сервера у жителя — только его слова.
func _villagers_kept() -> void:
	var all: int = (1 << Village.count()) - 1
	var d: Dictionary = Game.save_state()
	Game.signal_told = 0
	Game.load_state(d)
	var kept: bool = Game.signal_told == all
	d.erase("signal_told")
	Game.load_state(d)
	ok("кто порадовался, хранит сохранение; старый файл — ещё никто", kept and Game.signal_told == 0, str(Game.signal_told))
	Game.signal_told = 5
	var luggage: Dictionary = Game.voyage._keep_global()
	Game.signal_told = 0
	Game.voyage._restore_global(luggage)
	ok("и перелёт", Game.signal_told == 5, str(Game.signal_told))
	Game.signal_told = 0
	Village.overrides = {Village.GREENIE: {"i": Village.GREENIE, "hello": "Бип! Тут свои слова."}}
	var own: String = Tr.shown(Game.village_talk(player, Village.GREENIE))
	Village.overrides = {}
	ok("в своём мире сервера у жителя только его слова", own.begins_with("Бип! Тут свои слова.") and Game.signal_told == 0, own)


## Убрать из рюкзака все вещи id.
func _drop(id: int) -> void:
	player.inv.remove_id(id, player.inv.count_of(id))


# ------------------------------------------------------------------ МЕТКА

## Метка рождается у капсулы. Свой сундук её принимает, чужой — нет.
## Посреди налёта перенос не двигает точку этой волны.
## На базе методов нет: это и есть красная проверка, не ошибка скрипта.
func _base_mark() -> void:
	var has_mark: bool = Game.has_method("base_mark_cell")
	var born: Vector2i = Game.base_mark_cell() if has_mark else Vector2i(-99, -99)
	ok("метка родилась у капсулы", has_mark and born == World.beacon_cell,
			"%s, капсула %s" % [born, World.beacon_cell])
	var chest: Vector2i = _place_chest(World.beacon_cell + Vector2i(4, 0))
	ok("свой сундук поставлен", chest.x >= 0, str(chest))
	if chest.x < 0:
		return
	# Путь игрока: E открывает окно и метку не двигает. Перенос — кнопка в окне.
	var box_own = World.machines.get(chest)
	var stamped: bool = box_own != null and int(box_own.get("owner_uid")) == int(player.net_uid)
	ok("поставленный сундук помнит хозяина", stamped, str(box_own.get("owner_uid") if box_own != null else "нет"))
	var opened: bool = await _player_open(chest)
	var still: Vector2i = Game.base_mark_cell() if has_mark else Vector2i(-99, -99)
	ok("окно своего сундука открылось", opened, str(UI.panel.chest if UI.panel != null else "нет панели"))
	ok("первое открытие метку не сдвинуло", still == born, "%s → %s" % [born, still])
	var again: bool = await _player_open(chest)
	still = Game.base_mark_cell() if has_mark else Vector2i(-99, -99)
	ok("повторное открытие метку не сдвинуло", again and still == born, str(still))
	ok("открытие не пишет про перенос", not _heard("Метка базы перенесена"), str(_notes()))
	var g0: int = int(Game.net_world.get("globals_now")) if Game.net_world != null else -1
	var moved: bool = await _player_mark(chest)
	var at: Vector2i = Game.base_mark_cell() if has_mark else Vector2i(-99, -99)
	ok("кнопка перенесла метку на свой сундук", moved and at == chest, str(at))
	ok("игрок услышал перенос", _heard("Метка базы перенесена"), str(_notes()))
	ok("публикация не заглушка", Game.net_world != null and Game.net_world.has_method("publish_global")
			and int(Game.net_world.get("globals_now")) > g0,
		"%d → %s" % [g0, str(Game.net_world.get("globals_now") if Game.net_world != null else "нет узла")])
	# Чужой сундук: другой uid. Одиночный герой — uid 0, чужой — 7.
	var foreign: Vector2i = _place_chest(World.beacon_cell + Vector2i(6, 0))
	var box = World.machines.get(foreign)
	if box != null:
		box.owner_uid = 7
	var denied_open: bool = await _player_open(foreign)
	var foreign_btn: bool = UI.panel != null and UI.panel.chest == box and UI.panel._mark_enabled()
	var denied: bool = await _player_mark(foreign)
	at = Game.base_mark_cell() if Game.has_method("base_mark_cell") else Vector2i(-99, -99)
	ok("чужой сундук открылся, кнопки метки нет", denied_open and not foreign_btn, str(foreign_btn))
	ok("чужой сундук метку не берёт", not denied and at == chest, str(at))
	ok("чужой сундук говорит отказом", _heard("Чужой сундук"), str(_notes()))
	# Налёт: перенос влияет на следующую волну, не на текущую.
	Game.set("raid_active", true)
	var later: Vector2i = _place_chest(World.beacon_cell + Vector2i(8, 0))
	var during: bool = await _player_mark(later)
	var now_mark: Vector2i = Game.base_mark_cell() if Game.has_method("base_mark_cell") else Vector2i(-99, -99)
	var anchor: Vector2i = Game.base_mark_anchor() if Game.has_method("base_mark_anchor") else Vector2i(-99, -99)
	ok("перенос посреди налёта принят", during and now_mark == later, str(now_mark))
	ok("волна держит прежнюю точку", Game.has_method("base_mark_anchor") and anchor == chest,
			"якорь %s, метка %s" % [anchor, now_mark])
	Game.set("raid_active", false)
	anchor = Game.base_mark_anchor() if Game.has_method("base_mark_anchor") else Vector2i(-99, -99)
	ok("после налёта точка — новая", Game.has_method("base_mark_anchor") and anchor == later,
			str(anchor))
	# F9 после переноса: метка на том сундуке, куда её поставила кнопка.
	var f9_ok: bool = false
	if UI.has_method("quick_save") and UI.has_method("quick_load"):
		var slot_now: String = Save.slot
		Save.slot = SLOT + "_f9"
		Save.remove(Save.slot)
		var saved: bool = UI.quick_save()
		Game.set("base_mark", World.beacon_cell)
		Game.set("base_mark_set", false)
		var loaded_f9: bool = saved and UI.quick_load()
		var back: Vector2i = Game.base_mark_cell() if Game.has_method("base_mark_cell") else Vector2i(-99, -99)
		f9_ok = loaded_f9 and Game.get("base_mark_set") == true and back == later
		Save.remove(Save.slot)
		Save.slot = slot_now
	ok("F9 после переноса — метка на месте", f9_ok, str(Game.base_mark_cell() if Game.has_method("base_mark_cell") else "нет"))
	# Разрушенный сундук: волна держит последнюю точку, метка возвращается к капсуле.
	Game.set("raid_active", true)
	var gone = World.machines.get(later)
	if gone != null and gone.has_method("dismantle"):
		gone.dismantle()
	await await_frame()
	anchor = Game.base_mark_anchor() if Game.has_method("base_mark_anchor") else Vector2i(-99, -99)
	now_mark = Game.base_mark_cell() if Game.has_method("base_mark_cell") else Vector2i(-99, -99)
	ok("сундук снесён — волна держит точку", Game.has_method("base_mark_anchor")
			and anchor == later and now_mark == World.beacon_cell,
			"якорь %s, метка %s" % [anchor, now_mark])
	Game.set("raid_active", false)


# ------------------------------------------------------------------ СТАРЫЙ ФАЙЛ

## Активный сигнал старого файла продолжает таймер. Дуги, счётчик и история
## не теряются. Файл без метки читается: метка рождается у капсулы.
func _old_save() -> void:
	var slot0: String = Save.slot
	Save.slot = SLOT
	Save.remove(SLOT)
	Game.core_arcs = Game.CORE_ARCS_FREE
	Game.signal_sent = true
	Game.signal_sends = 3
	Game.relay_active = true
	Game.relay_timer = 42.0
	Game.stats_ore = 17
	Game.nights_survived = 2
	Game.set_objective_stage(Game.OBJECTIVE_STAGES)
	var cell: Vector2i = Game.core_cell
	var d: Dictionary = Save.gather()
	# Старый файл метки не знает: поле вырезаем, как будто его не писали.
	var game_d: Dictionary = d.get("game", {})
	game_d.erase("base_mark")
	game_d.erase("base_mark_set")
	game_d.erase("base_mark_pending")
	d["game"] = game_d
	var blob: PackedByteArray = Save.encode(d)
	var f: FileAccess = FileAccess.open(Save.path_for(SLOT), FileAccess.WRITE)
	if f != null:
		f.store_buffer(blob)
		f.close()
	# Мир «портим», как перед F9: отсчёт сброшен, дуги погашены.
	Game.relay_active = false
	Game.relay_timer = 0.0
	Game.core_arcs = 0
	Game.signal_sent = false
	Game.signal_sends = 0
	if Game.has_method("base_mark_cell"):
		Game.set("base_mark", Vector2i(3, 3))
		Game.set("base_mark_set", true)
	var loaded: bool = Save.load_game(SLOT)
	ok("старый файл прочитан", loaded, Save.last_error)
	ok("идущий сигнал продолжает таймер", Game.relay_active and absf(Game.relay_timer - 42.0) < 0.6,
			"%.1f с, active=%s" % [Game.relay_timer, str(Game.relay_active)])
	ok("дуги и история на месте", Game.core_arcs == Game.CORE_ARCS_FREE
			and Game.signal_sent and Game.signal_sends == 3 and Game.stats_ore == 17
			and Game.nights_survived == 2 and Game.core_cell == cell,
			"дуги %d, передач %d, руда %d" % [Game.core_arcs, Game.signal_sends, Game.stats_ore])
	var mark_absent: bool = Game.get("base_mark_set") != true
	var mark_at: Vector2i = Game.base_mark_cell() if Game.has_method("base_mark_cell") else Vector2i(-99, -99)
	ok("файл без метки — метка у капсулы", Game.has_method("base_mark_cell")
			and mark_absent and mark_at == World.beacon_cell, str(mark_at))
	# Свежий файл метку пишет — на свой сундук, не на ядро.
	var wrote: bool = false
	var chest: Vector2i = _place_chest(World.beacon_cell + Vector2i(-4, 0))
	if chest.x >= 0 and player.has_method("_open_chest"):
		await _player_mark(chest)
		var written: Dictionary = Save.gather()
		var wg: Dictionary = written.get("game", {})
		wrote = wg.has("base_mark") and wg.get("base_mark") == chest
	ok("свежий файл пишет метку", wrote, str(chest))
	Save.remove(SLOT)
	Save.slot = slot0
	Game.relay_active = false
	Game.relay_timer = 0.0


# ------------------------------------------------------------------ КАМПАНИЯ И ХАРДКОР

## Кампания по-прежнему заканчивает главу экраном. Свободный успех хардкор не завершает:
## одна жизнь — про смерть.
func _campaign_and_hardcore() -> void:
	var es: EndScreen = scene.get("end_screen")
	var m = Campaign.start(scene, "postcard")
	ok("глава кампании начата", m != null and Game.in_mission(), str(m))
	if m != null and m.has_method("win"):
		m.win()
		await await_frame()
		ok("кампания заканчивается экраном", Game.state == Game.State.WON
				and es != null and es.visible and not es.can_stay,
				es.title if es != null else "нет экрана")
		Game.mission = null
		Game.set_state(Game.State.PLAYING)
		if es != null and es.has_method("hide_end"):
			es.hide_end()
	# Хардкор: смерть по-прежнему кончает забег. Сигнал — нет: мир продолжается.
	scene.set("hardcore", true)
	Game.signal_sent = false
	Game.signal_sends = 0
	Game.relay_active = true
	Game.relay_timer = 0.05
	var continued: bool = await wait_until(func() -> bool:
		return Game.signal_sends >= 1 and Game.state == Game.State.PLAYING, 2.0)
	await await_frame()
	ok("хардкор: сигнал не кончает забег", continued and Game.state == Game.State.PLAYING
			and (es == null or not es.visible),
			"state=%d sends=%d" % [Game.state, Game.signal_sends])
	scene.set("hardcore", false)
	Game.set_state(Game.State.PLAYING)
	if es != null and es.has_method("hide_end"):
		es.hide_end()


# ------------------------------------------------------------------ УТИЛИТЫ

func _place_core(cell: Vector2i) -> Vector2i:
	if World.get_tile_v(cell) != IDs.T.AIR:
		World.set_tile(cell.x, cell.y, IDs.T.AIR)
	if not MachineBase.place_machine("RainbowCore", cell):
		return Vector2i(-1, -1)
	return cell


func _place_chest(cell: Vector2i) -> Vector2i:
	if World.get_tile_v(cell) != IDs.T.AIR:
		World.set_tile(cell.x, cell.y, IDs.T.AIR)
	if World.machines.has(cell):
		return Vector2i(-1, -1)
	# Как игрок: place_machine + штамп. Прямой base_mark_move сценарий не зовёт.
	if not player.has_method("_stamp_placed"):
		return Vector2i(-1, -1)
	if not MachineBase.place_machine("Chest", cell):
		return Vector2i(-1, -1)
	player._stamp_placed("Chest", cell)
	return cell


## E по сундуку. Тап держит тот же KEY_E и сходится в _open_chest.
## true — окно открыто на этот сундук. Метку открытие не двигает.
func _player_open(cell: Vector2i) -> bool:
	if not player.has_method("_open_chest"):
		return false
	var box = World.machines.get(cell)
	if box == null or not (box is Chest):
		return false
	player._open_chest(box)
	await await_frame()
	return UI.panel != null and UI.panel.chest == box


## Кнопка «Сделать меткой базы» в уже открытом окне. На базе кнопки нет —
## это красная проверка, не ошибка скрипта.
func _player_mark(cell: Vector2i) -> bool:
	if not await _player_open(cell):
		return false
	if UI.panel == null or not UI.panel.has_method("mark_base"):
		return false
	var before: Vector2i = Game.base_mark_cell() if Game.has_method("base_mark_cell") else Vector2i(-99, -99)
	UI.panel.mark_base()
	await await_frame()
	if not Game.has_method("base_mark_cell"):
		return false
	return Game.base_mark_cell() == cell and Game.base_mark_cell() != before


func _notes() -> Array:
	var hud = UI.hud if UI.get("hud") != null else null
	if hud != null and hud.get("notes") != null:
		return hud.notes
	return []


func _heard(part: String) -> bool:
	for t in _notes():
		var s: String = String(t["text"]) if t is Dictionary else String(t)
		if s.contains(part):
			return true
	return false


func _feed_six() -> void:
	for c in [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]:
		Game.core_feed(c)

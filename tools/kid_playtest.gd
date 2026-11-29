extends SceneTree
## Бот-ребёнок и аудит интересности (ADR-005 § 12.1). Проходит главы и начало
## свободной игры как ребёнок — читает карточку «Сейчас» и делает то, что на ней
## написано, только через шов ввода героя (клавиши, мышь в мире, кнопки мыши),
## без телепортов и без прямой правки мира. Крафт — тапом по карточке «Сделай …»
## и кликом по подсвеченному рецепту. Ночью отбивается ЛКМ от того, кто рядом.
##
## Что меряет (методики — в ADR-005 § 12.1):
##   * хук — секунда первого действия и первой «новинки» (интерес-кривая Шелла);
##   * простой — сколько подряд секунд делать нечего: цель «жди», врагов рядом нет
##     (критерий 4 эпика #239: ≤ 12 с днём, ≤ 8 с ночью при живой угрозе);
##   * темп — нажатий в минуту (#239: 6–12 днём, 4–8 ночью) и паузы между новыми
##     целями на карточке (GameFlow «ясные цели», Мэлоун «любопытство»: ≤ 60 с);
##   * напряжение — секунды, когда враг ближе 112 px, по 10-секундным окнам
##     (пила «нагнетание — пик — передышка», AI Director Left 4 Dead).
##
##   Godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##         --resolution 1280x720 --script res://tools/kid_playtest.gd -- --play=dig,fire,mirror
##   --play=all — шесть глав; --play=free — свободная игра, сид 31337, первые 7 минут.
##
## Журнал — .work/kid/play/log.txt, отчёт — .work/kid/play/pace.md, кадры — там же.

const OUT: String = "res://.work/kid/play/"
const REACH: float = 5.6 * 16.0
const TILE: float = 16.0
const LMB: int = MOUSE_BUTTON_LEFT
const RMB: int = MOUSE_BUTTON_RIGHT

var ids: GDScript = null
var world: Node = null
var game: Node = null
var ui: Node = null
var scene: Node = null
var player: Node2D = null
var hud: Node = null

var _keys: Dictionary = {}
var _mouse: Vector2 = Vector2.ZERO
var _mb: Dictionary = {}
var _log: PackedStringArray = PackedStringArray()
var _shot_n: int = 0
var _part: String = ""
var _t0: float = 0.0
## Счётчики «неудобства»: упёрся при ходьбе, пришлось прокапывать дорогу, неизвестная карточка.
var stuck: int = 0
var tunnels: int = 0
var unknown: Dictionary = {}
var deaths: int = 0

# ------------------------------------------------------------------ ЗАМЕР ТЕМПА
## Враг ближе этого — герой «под давлением» (как night_autopilot, PRESSURE_PX).
const PRESSURE_PX: float = 112.0
## Цель «жди»: бот стоит в _wait_goal. Простой — ожидание без врага рядом.
var waiting: bool = false
var _last_gt: float = 0.0
var _idle_run: float = 0.0
var _pace: Dictionary = {}
var _rows: Array = []
var _prev_keys: Dictionary = {}
var _prev_mb: Dictionary = {}
var _hp_prev: float = 100.0


func _initialize() -> void:
	process_frame.connect(_on_frame)
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	ids = load("res://scripts/core/ids.gd")
	_run.call_deferred()


func _run() -> void:
	world = root.get_node("World")
	game = root.get_node("Game")
	ui = root.get_node("UI")
	hud = ui.get("hud")
	game.connect("notification", _on_note)
	var parts: PackedStringArray = PackedStringArray(["dig"])
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--play="):
			parts = a.substr(7).split(",")
	if parts.has("all"):
		parts = PackedStringArray(["dig", "fire", "mirror", "colors", "sun", "rainbow"])
	if parts.has("beamcheck"):
		await _beamcheck()
		_flush_log()
		quit(0)
		return
	for p in parts:
		_part = p
		await _play_part(p)
	_report()
	_flush_log()
	quit(0)


# ------------------------------------------------------------------ ЗАПУСК ЧАСТИ

func _play_part(p: String) -> void:
	var net: Node = root.get_node("Net")
	if p == "free":
		net.set("session", {"mode": "single", "seed": 31337, "hardcore": false})
	else:
		net.set("session", {"mode": "single", "seed": 31337, "hardcore": false, "mission": p})
	paused = false
	Engine.time_scale = 1.0
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(30)
	scene = current_scene
	player = scene.get("player")
	stuck = 0
	tunnels = 0
	deaths = 0
	_t0 = float(game.get("game_time"))
	_pace_reset()
	var inv = player.get("inv")
	if inv != null and inv.has_signal("item_first_seen"):
		inv.connect("item_first_seen", func(_id: int) -> void: _event("предмет"))
	note("=== %s: старт, карточка «%s»" % [p, card()])
	await shot("start")
	var limit: float = 420.0 if p == "free" else 240.0
	var last_card: String = ""
	var same_since: float = gt()
	while gt() - _t0 < limit:
		if _part_over():
			break
		if bool(player.get("dead")):
			deaths += 1
			note("герой погиб — ждём капсулу")
			await _wait_real(6.0)
			continue
		if _threats().size() > 0:
			await _fight()
			continue
		var c: String = card()
		if c != last_card:
			note("карточка: «%s» %d/%d" % [c, int(hud.get("card_have")), int(hud.get("card_need"))])
			_event("цель")
			if last_card != "":
				await shot(c.substr(0, 14))
			last_card = c
			same_since = gt()
		elif gt() - same_since > 60.0:
			note("ЗАСТРЯЛ на «%s» дольше 60 с" % c)
			await shot("stuck")
			same_since = gt()
		await _act(c)
		await _frames(2)
	var res: String = "?"
	var m = game.get("mission")
	if m != null and is_instance_valid(m):
		res = ["идёт", "ПОБЕДА", "ПРОВАЛ"][int(m.get("result"))]
	note("=== %s: итог %s за %.0f с игрового времени · упёрся %d раз · прокапывал дорогу %d · смертей %d" % [
		p, res, gt() - _t0, stuck, tunnels, deaths])
	_pace_close(p, res)
	await shot("end")
	_release_all()
	Engine.time_scale = 1.0


func _part_over() -> bool:
	var m = game.get("mission")
	if m != null and is_instance_valid(m):
		return int(m.get("result")) != 0
	return int(game.get("state")) == 2


## Без бота: горелка на метке главы 2, уголь — как у игрока; есть ли луч.
func _beamcheck() -> void:
	_part = "beam"
	root.get_node("Net").set("session", {"mode": "single", "seed": 31337, "hardcore": false, "mission": "fire"})
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(30)
	scene = current_scene
	player = scene.get("player")
	var mission = game.get("mission")
	var mark: Vector2i = mission.call("mark")
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	var ok: bool = mb.call("place_machine", "Burner", mark)
	await _frames(10)
	var b = world.get("machines").get(mark)
	note("поставлена %s, носик %d" % [str(ok), int(b.get("dir"))])
	b.call("add_fuel", int(ids.I.COAL), 3)
	var bm0 = world.get("beams")
	note("станционная горелка: %s" % str(world.get("machines").get(Vector2i(int(world.get("beacon_cell").x) - 1, int(world.get("beacon_cell").y)))))
	for c in world.get("machines"):
		var mm = world.get("machines")[c]
		if String(mm.get("kind")) == "Burner":
			note("горелка %s: носик %d, горит %s, emit %s" % [str(c), int(mm.get("dir")), str(mm.call("burning")), str(mm.call("beam_emit"))])
	for k in 6:
		await _frames(10)
		var bm = world.get("beams")
		note("кадр %d: горит %s, beam_emit %s, над %d, сегментов %d, клеток %d, dirty %s" % [k, str(b.call("burning")),
				str(b.call("beam_emit")), int(bm.call("color_at", mark + Vector2i(0, -1))),
				(bm.get("segments") as Array).size(), (bm.get("cells") as Dictionary).size(), str(bm.get("dirty"))])


# ------------------------------------------------------------------ МОЗГ: КАРТОЧКА → ДЕЙСТВИЕ

func _act(c: String) -> void:
	var icon: int = int(hud.get("card_icon"))
	if c.begins_with("Накопай"):
		await _dig_goal(c)
	elif c.begins_with("Сделай"):
		await _craft_goal(icon)
	elif c.begins_with("Поставь свет"):
		await _place_goal(int(ids.I.LAMP))
	elif c.begins_with("Поставь зеркало") or c.begins_with("Поставь горелку") or c.begins_with("Поставь коллектор") \
			or c.begins_with("Поставь Радужное") or c.begins_with("Поставь ядро"):
		await _place_goal(icon)
	elif c.begins_with("Положи"):
		await _fuel_goal(c)
	elif c.begins_with("Доведи луч") or c.begins_with("Сведи лучи") or c.begins_with("Направь"):
		await _turn_goal()
	elif c.begins_with("Прочитай терминал"):
		await _hold_e_goal(2.6)
	elif c.begins_with("Дождись") or c.begins_with("Переживи") or c.begins_with("Держись") \
			or c.begins_with("Удержи") or c.begins_with("Накопи ") or c.begins_with("Продержись"):
		await _wait_goal()
	elif c.begins_with("Возьми ядро"):
		await _take_core()
	elif c.contains("прожектор"):
		await _press_e_at_marker(0.15)
	else:
		if not unknown.has(c):
			unknown[c] = true
			note("не знаю, что делать с «%s» — жду" % c)
		waiting = true
		await _wait_real(1.0)
		waiting = false


# ---- «Накопай …»
func _dig_goal(c: String) -> void:
	var want: Array = []
	if c.contains("угл"):
		want = [ids.T.COAL_ORE]
	elif c.contains("камн"):
		want = [ids.T.STONE]
	elif c.contains("мед"):
		want = [ids.T.COPPER_ORE]
	elif c.contains("кристалл"):
		want = [ids.T.CRYSTAL_ORE]
	elif c.contains("хлам"):
		want = [ids.T.DIRT, ids.T.GRASS, ids.T.MOSS, ids.T.SCRAP_ORE]
	else:
		want = [ids.T.COAL_ORE, ids.T.COPPER_ORE, ids.T.IRON_ORE, ids.T.CRYSTAL_ORE]
	var near: Vector2 = card_at()
	if near == Vector2.INF:
		near = player.global_position
	var target: Vector2i = _nearest_tile(want, near, 14)
	# Как ребёнок: то, что светится рядом и достаётся рукой, — раньше дальней метки.
	var close: Vector2i = _nearest_tile(want, player.global_position, 5)
	if close.x >= 0 and world.cell_to_world(close).distance_to(player.global_position) <= REACH - 4.0:
		target = close
	if target.x < 0:
		target = _nearest_tile(want, player.global_position, 20)
	if target.x < 0:
		note("не вижу, что копать для «%s»" % c)
		await _wait_real(1.0)
		return
	await dig(target)


# ---- «Сделай …»: тап по карточке → рюкзак на рецепте → клик по подсвеченной строке.
func _craft_goal(icon: int) -> void:
	ui.call("open_craft", icon)
	await _frames(3)
	var panel = ui.get("panel")
	var rec: Dictionary = panel.get("_flash_rec")
	var list: Array = panel.call("_recipes", "hand")
	var i: int = list.find(rec)
	if i < 0:
		note("рецепт для карточки не подсветился")
		panel.call("close")
		await _wait_real(1.0)
		return
	var row: Rect2 = panel.call("_recipe_row_rect", i - int(panel.get("scroll")))
	panel.call("_click", row.get_center(), false)
	note("крафт: %s" % String(panel.get("last_feedback")))
	await _frames(4)
	panel.call("close")
	await _frames(2)


# ---- «Поставь …»
func _place_goal(item: int) -> void:
	if not await select(item):
		note("нечего ставить: %d нет в рюкзаке" % item)
		await _wait_real(1.0)
		return
	var at: Vector2 = card_at()
	var cell: Vector2i = world.world_to_cell(at) if at != Vector2.INF else _free_spot_near(player.global_position)
	cell = _placeable_near(cell)
	if cell.x < 0:
		note("некуда поставить у цели")
		await _wait_real(1.0)
		return
	var cw: Vector2 = world.cell_to_world(cell)
	# Как ребёнок с призраком блока: подходим, пока рамка не станет зелёной
	# (дотягиваемся и тело не закрывает клетку). Сначала со своей стороны, потом с другой.
	var side: float = -1.0 if player.global_position.x < cw.x else 1.0
	for off in [40.0, 24.0, 18.0, -18.0, -24.0, -40.0]:
		await walk_to(cw.x + side * off, 4.0, 5.0)
		await _frames(3)
		if cw.distance_to(player.global_position) <= REACH - 1.0 and bool(player.call("can_place_at", cell)):
			break
	aim(cw)
	_mb[RMB] = true
	_apply()
	await _frames(4)
	_mb.erase(RMB)
	_apply()
	await _frames(3)
	var placed: bool = world.get("machines").has(cell) or int(world.get_tile_v(cell)) != int(ids.T.AIR)
	note("ставлю %s в %s: %s" % [_item_name(item), str(cell), "встало" if placed else "НЕ встало"])


# ---- «Положи …»
func _fuel_goal(c: String) -> void:
	if await _nozzle_up():
		return
	var fuel: int = int(ids.I.COAL)
	if c.contains("мед"):
		fuel = int(ids.I.COPPER_ORE)
	elif c.contains("кристалл"):
		fuel = int(ids.I.CRYSTAL)
	if not await select(fuel):
		note("нет топлива %s" % _item_name(fuel))
		await _wait_real(1.0)
		return
	var at: Vector2 = card_at()
	if at == Vector2.INF:
		await _wait_real(0.5)
		return
	await walk_to(at.x + (-20.0 if player.global_position.x < at.x else 20.0), 6.0)
	aim(at)
	var sel_before: int = int(player.get("inv").selected)
	await tap_key(KEY_E, 0.35)
	await _frames(6)
	var m = world.get("machines").get(world.world_to_cell(at))
	if m != null and is_instance_valid(m):
		note("E по горелке: горит %s, топлива %d, цвет %d, носик %d" % [str(m.call("burning")),
				int(m.call("fuel_units")), int(m.get("color")), int(m.get("dir"))])
	else:
		note("E: под целью не горелка")


## Подсказка главы просит повернуть носик горелки вверх («ПКМ — носик вверх»):
## ПКМ по горелке у метки, пока луч не смотрит вверх. Как ребёнок по подсказке.
func _nozzle_up() -> bool:
	var m = game.get("mission")
	if m == null or not is_instance_valid(m) or not String(m.get("hint")).contains("носик вверх"):
		return false
	var at: Vector2 = card_at()
	if at == Vector2.INF:
		return false
	var b = world.get("machines").get(world.world_to_cell(at))
	if b == null or not is_instance_valid(b) or int(b.get("dir")) == 3:
		return false
	if at.distance_to(player.global_position) > REACH - 12.0:
		await walk_to(at.x + (-30.0 if player.global_position.x < at.x else 30.0), 8.0)
	aim(at)
	_mb[RMB] = true
	_apply()
	await _frames(3)
	_mb.erase(RMB)
	_apply()
	await _frames(4)
	note("ПКМ по горелке: носик %d" % int(b.get("dir")))
	return true


# ---- «Доведи луч / Сведи лучи / Направь …»: крутим ближайшую оптику у цели.
func _turn_goal() -> void:
	var at: Vector2 = card_at()
	var base: Vector2 = at if at != Vector2.INF else player.global_position
	var best: Vector2i = Vector2i(-1, -1)
	var bd: float = 1e9
	var machines: Dictionary = world.get("machines")
	var want_kind: String = "Mirror" if int(hud.get("card_icon")) in [int(ids.I.MIRROR), int(ids.I.MIXER)] else ""
	for c in machines:
		var m = machines[c]
		if not is_instance_valid(m) or not bool(m.get("can_turn")) or bool(m.get("permanent")):
			continue
		if want_kind != "" and String(m.get("kind")) != want_kind:
			continue
		var d: float = world.cell_to_world(c).distance_to(base)
		# На которое падает луч — его и крутим (так делает ребёнок: «где луч упирается»).
		if int(world.get("beams").call("color_at", c)) != 0:
			d -= 120.0
		if d < bd and d < 160.0:
			bd = d
			best = c
	if best.x < 0:
		await _wait_real(1.0)
		return
	var cw: Vector2 = world.cell_to_world(best)
	if cw.distance_to(player.global_position) > REACH - 12.0:
		await walk_to(cw.x + (-36.0 if player.global_position.x < cw.x else 36.0), 12.0)
	aim(cw)
	_mb[RMB] = true
	_apply()
	await _frames(3)
	_mb.erase(RMB)
	_apply()
	note("поворачиваю %s в %s" % [String(machines[best].get("kind")), str(best)])
	await _wait_real(0.5)


# ---- «Прочитай терминал»
func _hold_e_goal(secs: float) -> void:
	var at: Vector2 = card_at()
	if at == Vector2.INF:
		await _wait_real(0.5)
		return
	await walk_to(at.x, 14.0)
	aim(at)
	await tap_key(KEY_E, secs)


func _press_e_at_marker(secs: float) -> void:
	var at: Vector2 = card_at()
	if at == Vector2.INF:
		await _wait_real(0.5)
		return
	# Пустая рука: E у маяка — прожектор, а не «вставить линзу».
	var inv = player.get("inv")
	for i in int(inv.hotbar_size):
		if inv.slots[i].is_empty():
			await tap_key(KEY_1 + i if i < 9 else KEY_0, 0.08)
			break
	await walk_to(at.x + (-20.0 if player.global_position.x < at.x else 20.0), 6.0)
	aim(at)
	await tap_key(KEY_E, secs)
	note("E у маяка: %s" % card())
	await _wait_real(0.5)


# ---- «Дождись / Переживи / Продержись …»: стоим у света; враг рядом — бой.
## Время ускоряем, только пока врагов нет: бой — на скорости 1, как у ребёнка.
func _wait_goal() -> void:
	var before: String = card()
	var t: float = gt()
	waiting = true
	while card() == before and gt() - t < 120.0 and not _part_over() and not bool(player.get("dead")):
		if _lamp_off():
			Engine.time_scale = 1.0
			waiting = false
			await _press_e_at_marker_pos(_lamp_pos(), 0.15)
			waiting = true
		if _threats().size() > 0:
			Engine.time_scale = 1.0
			waiting = false
			await _fight()
			waiting = true
			continue
		Engine.time_scale = 4.0
		await _frames(10)
	waiting = false
	Engine.time_scale = 1.0


## Ночь главы «Цвета»: прожектор погашен, а маяк жёлтый — зажечь (подсказка главы).
func _lamp_off() -> bool:
	var m = game.get("mission")
	if m == null or not is_instance_valid(m) or String(m.get("id")) != "colors" or int(m.get("stage")) < 3:
		return false
	var p = m.call("_pharos")
	# 3 — жёлтый (Beams.Y). Класс Beams отсюда не трогаем: скрипт --script грузится
	# раньше автозагрузок, и ранняя компиляция Beams ломала World.beams на весь прогон.
	return p != null and int(p.get("color")) == 3 and bool(p.get("lamp_off"))


func _lamp_pos() -> Vector2:
	var m = game.get("mission")
	var p = m.call("_pharos")
	return (p as Node2D).global_position


func _press_e_at_marker_pos(at: Vector2, secs: float) -> void:
	var inv = player.get("inv")
	for i in int(inv.hotbar_size):
		if inv.slots[i].is_empty():
			await tap_key(KEY_1 + i if i < 9 else KEY_0, 0.08)
			break
	await walk_to(at.x + (-20.0 if player.global_position.x < at.x else 20.0), 6.0)
	aim(at)
	await tap_key(KEY_E, secs)
	note("E у маяка: прожектор %s" % ("погашен" if _lamp_off() else "горит"))


# ------------------------------------------------------------------ БОЙ

## Кто опасен сейчас: враг у героя (ближе 4 клеток) или у машины, которую грызёт.
func _threats() -> Array:
	var out: Array = []
	if player == null or not is_instance_valid(player):
		return out
	for n in get_nodes_in_group("phantom"):
		if not is_instance_valid(n) or not bool(n.get("alive")) or bool(n.get("harmless")):
			continue
		var d: float = (n as Node2D).global_position.distance_to(player.global_position)
		var tm = n.get("siege_target")
		if tm == null or not is_instance_valid(tm):
			tm = n.get("target_machine")
		var biting: bool = tm != null and is_instance_valid(tm) \
				and (n as Node2D).global_position.distance_to((tm as Node2D).global_position) < 40.0
		if (d < 64.0 and int(n.get("state")) != 3) or biting:
			out.append(n)
	return out


## Один заход боя: к ближайшему врагу (у машины — к машине), ЛКМ по нему.
## Хотя бы один кадр ждём всегда: иначе цикл «есть угроза — бой» крутится без кадров.
func _fight() -> void:
	await _frames(1)
	var foes: Array = _threats()
	if foes.is_empty():
		return
	var best: Node2D = null
	var bd: float = 1e9
	for f in foes:
		var d: float = (f as Node2D).global_position.distance_to(player.global_position)
		if d < bd:
			bd = d
			best = f
	if bd > REACH - 16.0:
		await walk_to(best.global_position.x, REACH * 0.4, 2.0)
	if not is_instance_valid(best):
		return
	aim(best.global_position)
	_mb[LMB] = true
	_apply()
	await _frames(3)
	_mb.erase(LMB)
	_apply()
	await _frames(3)


# ---- «Возьми ядро из сундука»: E у сундука, «Забрать всё».
func _take_core() -> void:
	var at: Vector2 = card_at()
	if at == Vector2.INF:
		await _wait_real(1.0)
		return
	await walk_to(at.x + 20.0, 12.0)
	aim(at)
	await tap_key(KEY_E, 0.2)
	await _frames(4)
	var panel = ui.get("panel")
	if bool(panel.get("visible")) and panel.get("chest") != null:
		panel.call("take_all")
		note("забрал всё из сундука")
		panel.call("close")
	await _frames(3)


# ------------------------------------------------------------------ РУКИ И НОГИ

## Копать клетку c: подойти на расстояние руки и держать ЛКМ, пока клетка не станет
## воздухом. Луч кирки сам берёт первую твёрдую по пути — как у ребёнка.
func dig(c: Vector2i) -> void:
	var cw: Vector2 = world.cell_to_world(c)
	var t: float = gt()
	var blocked_since: float = -1.0
	while int(world.get_tile_v(c)) != int(ids.T.AIR) and gt() - t < 12.0:
		# Луч кирки упёрся в то, что не копается (сталь), — ищем, откуда жилу видно.
		var dc: Vector2i = player.get("dig_cell")
		if dc.x < 0 and cw.distance_to(player.global_position) <= REACH - 14.0:
			if blocked_since < 0.0:
				blocked_since = gt()
			elif gt() - blocked_since > 0.6:
				var spot: Vector2i = _view_spot(c)
				note("цель %s, я в %s, луч кирки: %s → точка обзора %s" % [str(c),
						str(world.world_to_cell(player.global_position)), str(dc), str(spot)])
				if spot.x >= 0:
					_mb.erase(LMB)
					_apply()
					await walk_to(world.cell_to_world(spot).x, 4.0, 6.0)
					await _wait_real(0.4)
				blocked_since = -1.0
		else:
			blocked_since = -1.0
		if cw.distance_to(player.global_position) > REACH - 14.0:
			_mb.erase(LMB)
			_apply()
			await walk_to(cw.x, REACH * 0.5, 4.0)
			if cw.distance_to(player.global_position) > REACH - 14.0:
				# Цель ниже или выше: копаем вниз или прыгаем к ней.
				if cw.y > player.global_position.y:
					var below: Vector2i = world.world_to_cell(player.global_position) + Vector2i(0, 1)
					await _dig_once(below)
				else:
					await tap_key(KEY_W, 1.2)
		aim(cw)
		_mb[LMB] = true
		_apply()
		await _frames(2)
	_mb.erase(LMB)
	_apply()
	await _wait_real(0.25)
	await _collect_drops()


## Подобрать выпавшее рядом: подойти к предметам на земле в 6 клетках (магнит — 70 px).
func _collect_drops() -> void:
	for k in 4:
		var best: Node2D = null
		var bd: float = 190.0
		for n in _items():
			var d: float = (n as Node2D).global_position.distance_to(player.global_position)
			if d > 40.0 and d < bd:
				bd = d
				best = n
		if best == null:
			return
		note("иду за выпавшим (%.0f px)" % bd)
		await walk_to(best.global_position.x, 5.0, 4.0)
		await _wait_real(0.4)


## Предметы на земле: узлы с item_id (в одиночной игре группы у них нет).
func _items() -> Array:
	var out: Array = []
	for n in root.find_children("*", "Node2D", true, false):
		if is_instance_valid(n) and n.get("item_id") != null and n.get("count") != null and n != player:
			out.append(n)
	return out


## Клетка воздуха с полом, откуда луч до c не упирается в непрокопаемое (сталь).
func _view_spot(c: Vector2i) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var bd: float = 1e9
	for y in range(c.y - 4, c.y + 3):
		for x in range(c.x - 4, c.x + 5):
			var k: Vector2i = Vector2i(x, y)
			if int(world.get_tile_v(k)) != int(ids.T.AIR) or int(world.get_tile_v(k + Vector2i(0, 1))) == int(ids.T.AIR):
				continue
			var hit: Vector2i = world.call("first_solid_on_ray", world.cell_to_world(k), world.cell_to_world(c), true, true)
			if hit != c:
				continue
			var d: float = world.cell_to_world(k).distance_to(player.global_position)
			if d < bd:
				bd = d
				best = k
	return best


func _dig_once(c: Vector2i) -> void:
	var t: float = gt()
	aim(world.cell_to_world(c))
	_mb[LMB] = true
	_apply()
	while int(world.get_tile_v(c)) != int(ids.T.AIR) and gt() - t < 4.0:
		await _frames(2)
	_mb.erase(LMB)
	_apply()


## Идти к x: A/D; упёрся — прыжок; не помог — прокопать стену перед собой.
func walk_to(x: float, tol: float = 8.0, timeout: float = 15.0) -> void:
	var t: float = gt()
	var last_x: float = player.global_position.x
	var last_t: float = gt()
	var jumps: int = 0
	while absf(player.global_position.x - x) > tol and gt() - t < timeout:
		var dir: int = 1 if x > player.global_position.x else -1
		_keys[KEY_D] = dir > 0
		_keys[KEY_A] = dir < 0
		_apply()
		await _frames(2)
		if gt() - last_t > 0.3:
			if absf(player.global_position.x - last_x) < 2.0:
				stuck += 1
				jumps += 1
				if jumps <= 6:
					# Прыжок, а у стены — присоски: держим прыжок и направление; у кромки
					# отпускаем и прыгаем снова (так выбираются из ствола, campaign_light_5).
					await tap_key(KEY_W, 0.2 if jumps == 1 else 0.9)
				else:
					tunnels += 1
					var head: Vector2i = world.world_to_cell(player.global_position + Vector2(dir * 12.0, -6.0))
					var feet: Vector2i = world.world_to_cell(player.global_position + Vector2(dir * 12.0, 6.0))
					await _dig_once(head)
					await _dig_once(feet)
					jumps = 0
			else:
				jumps = 0
			last_x = player.global_position.x
			last_t = gt()
	_keys.erase(KEY_A)
	_keys.erase(KEY_D)
	_apply()


## Выбрать предмет клавишей хотбара (1…0). Нет в хотбаре — false.
func select(item: int) -> bool:
	var inv = player.get("inv")
	for i in int(inv.hotbar_size):
		var s = inv.slots[i]
		if not s.is_empty() and int(s.id) == item:
			await tap_key(KEY_1 + i if i < 9 else KEY_0, 0.08)
			return true
	return false


func tap_key(k: int, secs: float) -> void:
	_keys[k] = true
	_apply()
	await _wait_real(secs)
	_keys.erase(k)
	_apply()
	await _frames(2)


func aim(p: Vector2) -> void:
	_mouse = p
	_apply()


func _apply() -> void:
	if player == null or not is_instance_valid(player):
		return
	# Темп: новое нажатие клавиши или кнопки мыши — одно действие.
	for k in _keys:
		if bool(_keys[k]) and not bool(_prev_keys.get(k, false)):
			_input_edge()
	for b in _mb:
		if bool(_mb[b]) and not bool(_prev_mb.get(b, false)):
			_input_edge()
	_prev_keys = _keys.duplicate()
	_prev_mb = _mb.duplicate()
	player.set("test_input", {"keys": _keys.duplicate(), "mouse": _mouse, "mouse_buttons": _mb.duplicate()})


func _release_all() -> void:
	_keys.clear()
	_mb.clear()
	if player != null and is_instance_valid(player):
		player.set("test_input", {})


# ------------------------------------------------------------------ ГЛАЗА

func card() -> String:
	return String(hud.get("card_text"))


func card_at() -> Vector2:
	var a = hud.get("card_at")
	return a if a is Vector2 else Vector2.INF


## Ближайшая клетка нужного тайла около точки, до которой можно докопаться.
func _nearest_tile(want: Array, around: Vector2, radius: int) -> Vector2i:
	var c0: Vector2i = world.world_to_cell(around)
	var best: Vector2i = Vector2i(-1, -1)
	var bd: float = 1e9
	for y in range(c0.y - radius, c0.y + radius + 1):
		for x in range(c0.x - radius, c0.x + radius + 1):
			var tid: int = int(world.get_tile(x, y))
			if not want.has(tid):
				continue
			var d: float = Vector2(x - c0.x, y - c0.y).length() \
					+ 0.4 * world.cell_to_world(Vector2i(x, y)).distance_to(player.global_position) / TILE
			if d < bd:
				bd = d
				best = Vector2i(x, y)
	return best


## Клетка воздуха с твёрдым полом рядом с c (сама c, если годится).
func _placeable_near(c: Vector2i) -> Vector2i:
	var machines: Dictionary = world.get("machines")
	for r in range(0, 4):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var k: Vector2i = c + Vector2i(dx, dy)
				if int(world.get_tile_v(k)) != int(ids.T.AIR) or machines.has(k):
					continue
				return k
	return Vector2i(-1, -1)


func _free_spot_near(p: Vector2) -> Vector2i:
	return world.world_to_cell(p) + Vector2i(2, 0)


func _item_name(id: int) -> String:
	return String(root.get_node("DB").call("item_name", id))


# ------------------------------------------------------------------ ЖУРНАЛ, ВРЕМЯ, КАДРЫ

func gt() -> float:
	return float(game.get("game_time"))


func note(s: String) -> void:
	var line: String = "[%s %6.1f с] %s" % [_part, gt() - _t0, s]
	_log.append(line)
	print(line)


func shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	_shot_n += 1
	var name: String = "%s_%02d_%s.png" % [_part, _shot_n, tag.replace(" ", "_").replace("/", "_")]
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + name))


func _flush_log() -> void:
	var f: FileAccess = FileAccess.open(ProjectSettings.globalize_path(OUT + "log.txt"), FileAccess.WRITE)
	f.store_string("\n".join(_log) + "\n")
	f.close()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _wait_real(secs: float) -> void:
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(secs * 1000.0 / maxf(Engine.time_scale, 0.1)):
		await physics_frame


# ------------------------------------------------------------------ ЗАМЕР ТЕМПА

func _pace_reset() -> void:
	_pace = {"inputs": 0, "first_input": -1.0, "first_new": -1.0, "events": [], "idle_max": 0.0,
			"idle_total": 0.0, "night_idle_max": 0.0, "goal_times": [], "press": {}, "dmg": 0.0}
	_idle_run = 0.0
	_last_gt = gt()
	_hp_prev = float(player.get("hp")) if player != null else 100.0


func _input_edge() -> void:
	if _pace.is_empty():
		return
	_pace["inputs"] = int(_pace["inputs"]) + 1
	if float(_pace["first_input"]) < 0.0:
		_pace["first_input"] = gt() - _t0


## Новое для игрока: цель на карточке, первый предмет, реплика / уведомление.
func _event(kind: String) -> void:
	if _pace.is_empty():
		return
	var t: float = gt() - _t0
	(_pace["events"] as Array).append([t, kind])
	if kind == "цель":
		(_pace["goal_times"] as Array).append(t)
	if kind != "реплика" and float(_pace["first_new"]) < 0.0 and t > 0.5:
		_pace["first_new"] = t


func _on_note(_text: String, _color: Color) -> void:
	_event("реплика")


## Каждый кадр: простой (ждём без угрозы), давление по 10-секундным окнам, урон.
func _on_frame() -> void:
	if _pace.is_empty() or player == null or not is_instance_valid(player) or game == null:
		return
	var now: float = gt()
	var dt: float = maxf(0.0, now - _last_gt)
	_last_gt = now
	if dt <= 0.0 or dt > 1.0:
		return
	var near: bool = false
	for n in get_nodes_in_group("phantom"):
		if is_instance_valid(n) and bool(n.get("alive")) and not bool(n.get("harmless")) \
				and (n as Node2D).global_position.distance_to(player.global_position) < PRESSURE_PX:
			near = true
			break
	var bucket: int = int((now - _t0) / 10.0)
	var press: Dictionary = _pace["press"]
	if near:
		press[bucket] = float(press.get(bucket, 0.0)) + dt
	if waiting and not near:
		_idle_run += dt
		_pace["idle_total"] = float(_pace["idle_total"]) + dt
		_pace["idle_max"] = maxf(float(_pace["idle_max"]), _idle_run)
		if bool(game.call("is_night")):
			_pace["night_idle_max"] = maxf(float(_pace["night_idle_max"]), _idle_run)
	else:
		_idle_run = 0.0
	var hp: float = float(player.get("hp"))
	if hp < _hp_prev - 0.5:
		_pace["dmg"] = float(_pace["dmg"]) + (_hp_prev - hp)
	_hp_prev = hp


## Итог части: строка таблицы и вердикт по порогам методики.
func _pace_close(p: String, res: String) -> void:
	var dur: float = maxf(1.0, gt() - _t0)
	var goals: Array = _pace["goal_times"]
	var gap: float = 0.0
	var prev: float = 0.0
	for t in goals:
		gap = maxf(gap, float(t) - prev)
		prev = float(t)
	gap = maxf(gap, dur - prev)
	var apm: float = float(_pace["inputs"]) * 60.0 / dur
	var press: Dictionary = _pace["press"]
	var curve: String = ""
	for b in range(0, int(ceil(dur / 10.0))):
		var v: float = float(press.get(b, 0.0)) / 10.0
		curve += "▁▂▃▄▅▆▇█"[clampi(int(v * 7.99), 0, 7)] if v > 0.0 else "·"
	var row: Dictionary = {"part": p, "res": res, "dur": dur, "first_input": float(_pace["first_input"]),
			"first_new": float(_pace["first_new"]), "apm": apm, "idle_max": float(_pace["idle_max"]),
			"idle_share": float(_pace["idle_total"]) / dur, "goal_gap": gap, "goals": goals.size(),
			"events": (_pace["events"] as Array).size(), "curve": curve, "deaths": deaths,
			"dmg": float(_pace["dmg"])}
	_rows.append(row)
	note("ТЕМП %s: %.0f с · первое действие %.1f с · новое %.1f с · %.0f нажатий/мин · простой макс %.0f с (%.0f %%) · новая цель не реже %.0f с · целей %d · напряжение %s" % [
			p, dur, row["first_input"], row["first_new"], apm, row["idle_max"], 100.0 * float(row["idle_share"]),
			gap, goals.size(), curve])
	_pace = {}


## Отчёт: таблица частей и пороги (ADR-005 § 12.1).
func _report() -> void:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("| Часть | Итог | Длина, с | 1-е действие, с | 1-е новое, с | Нажатий/мин | Простой макс, с | Простой, % | Новая цель не реже, с | Урон | Напряжение (10 с) |")
	lines.append("|---|---|---|---|---|---|---|---|---|---|---|")
	for r in _rows:
		lines.append("| %s | %s | %.0f | %.1f | %.1f | %.0f | %.0f | %.0f | %.0f | %.0f | %s |" % [r["part"], r["res"],
				r["dur"], r["first_input"], r["first_new"], r["apm"], r["idle_max"], 100.0 * float(r["idle_share"]),
				r["goal_gap"], r["dmg"], r["curve"]])
	lines.append("")
	lines.append("Пороги: 1-е действие ≤ 10 с; простой ≤ 12 с днём / ≤ 8 с ночью; нажатий 6–12 в минуту днём; новая цель не реже 60 с.")
	for l in lines:
		print(l)
	var f: FileAccess = FileAccess.open(ProjectSettings.globalize_path(OUT + "pace.md"), FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(lines) + "\n")
		f.close()

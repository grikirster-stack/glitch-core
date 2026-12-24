extends SceneTree
## Кадры заводного котика (ADR-008, docs/clockwork.md):
##   * docs/img/shots/clockwork.png — три пульта: котик идёт по ленте (выполняемая клетка в
##     рамке), котик упёрся в стену («Не могу: стена», клетка ленты красная), повёрнутый пульт с
##     длинной лентой в два ряда;
##   * docs/img/shots/clockwork_hands.png — курьер: огонёк и мигалка заводят пульт, котик взял
##     уголь из сундука, поднялся на ступеньку и несёт его в огонёк наверху; у ленты —
##     табличка с образцом груза;
##   * docs/img/shots/clockwork_loops.png — блоки: котик идёт по лестнице лентой «повтори:
##     если стена — вверх, иначе — шаг», второй дошёл до стены лентой «пока — шаг» и повернул;
##   * docs/img/shots/clockwork_panel.png — окно пульта: лента курьера с двумя блоками
##     «повтори», курсор, палитра команд и блоков, пуск, кнопка «берёт» с образцом;
##   * docs/img/shots/clockwork_pick.png — выбор образца груза поверх окна: «любое» и вещи из
##     рюкзака героя.
##   * docs/img/shots/clockwork_tasks.png — задачки: журнал на «Находках», карточка пульта —
##     три задачки решены, у остальных — что попробовать;
##   * docs/img/shots/clockwork_deeds.png — дела: котик ставит забор блоками из сундука у пульта
##     (перелезает третий столб), второй докрасил коридор до стены, третий копает тоннель в
##     стене. Ленты идут по-настоящему: кадр снят, когда у каждого выполнено нужное число команд.
##   * docs/img/shots/clockwork_kick.png — мячик (этап 7): котик лентой «шаг, пни» пнул мячик в
##     ворота — над ними «ГОЛ!», мячик в сетке, над пультом лента с «пни».
##   * docs/img/shots/clockwork_cards.png — перфокарты поверх окна пульта: вкладка «этого
##     мира» с картами хозяина мира и игроков, выбрана «Лестница». Отдельный запуск — с ключом
##     --cards и миром «Заводной двор»: `-- --seed=31337 --cards --world=res://worlds/clockwork_yard.json`.
##   * docs/img/shots/clockwork_mine.png — страница тетради «Заводной шахтёр»: рычаг и мигалка пускают
##     котика, он выкопал несколько рядов, блоки и руда — в сундуке у пульта.
##   * docs/img/shots/clockwork_mine_call.png — страница «Шахтёр зовёт»: котик дошёл до коренной породы и
##     встал, датчик у сундука пустил луч к пианино и лампе. Отдельный запуск — с ключом --mine-call.
## С ключом --phone — ещё и окно на телефоне с отказом котика, в .work/shots/ (в репозиторий
## не идёт): лёжа, а при --resolution 720x1600 — стоя; за ним — тот же экран с ответом окна на
## «пуск» ленты, которую котик не понял (стоя ответ встаёт в две строки), и выбор образца; с
## --cards — список карт на телефоне.
## С ключом --out=папка кадры ложатся в неё под теми же именами, а не в docs/img/shots: так
## снимают игру на другом языке (--lang=en). Английское окно пульта в документах —
## docs/img/shots/clockwork_panel_en.png: это кадр clockwork_panel.png такого прогона.
## --ui-scale=2.5 — «Размер интерфейса» телефона: с ним окно стоя — самое узкое, как на
## настоящем экране.
##
## Классы с автозагрузками (машины) в --script не компилируются заранее — команды ленты здесь
## числами: 1 — шаг, 2 — кругом, 3 — жди, 4 — вверх, 5 — вниз, 6 — возьми, 7 — положи; блоки —
## словами (set_tape берёт и строку); состояния: 1 — идёт, 3 — отказ.
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/clockwork_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/clockwork.png"
const OUT_PANEL: String = "res://docs/img/shots/clockwork_panel.png"
const OUT_HANDS: String = "res://docs/img/shots/clockwork_hands.png"
const OUT_PICK: String = "res://docs/img/shots/clockwork_pick.png"
const OUT_LOOPS: String = "res://docs/img/shots/clockwork_loops.png"
const OUT_CARDS: String = "res://docs/img/shots/clockwork_cards.png"
const OUT_DEEDS: String = "res://docs/img/shots/clockwork_deeds.png"
const OUT_TASKS: String = "res://docs/img/shots/clockwork_tasks.png"
const OUT_KICK: String = "res://docs/img/shots/clockwork_kick.png"
const OUT_MINE: String = "res://docs/img/shots/clockwork_mine.png"
## Кадр шахтёра: снят, когда котик на столько рядов ниже пульта; ждать не дольше стольких кадров.
const MINE_ZOOM: float = 3.0
const MINE_DEEP: int = 6
const MINE_FRAMES: int = 6000
const MINE_CROP: Rect2i = Rect2i(120, 70, 1040, 560)
const OUT_MINE_CALL: String = "res://docs/img/shots/clockwork_mine_call.png"
## Кадр «Шахтёр зовёт»: под стольким рядом камня — коренная порода, забой кончается быстро.
const CALL_ROWS: int = 3
const CALL_CROP: Rect2i = Rect2i(120, 70, 1040, 440)
## Кадр мячика: полоса с воротами и пультом; гола ждать не дольше стольких кадров.
const KICK_ZOOM: float = 4.4
const KICK_CROP: Rect2i = Rect2i(0, 130, 1280, 460)
const KICK_FRAMES: int = 600
## Кадр дел: три дорожки, как в первом кадре; ждать его не дольше стольких кадров.
const DEEDS_ZOOM: float = 3.4
const DEEDS_FRAMES: int = 900
## Кадр блоков: из окна 1280×720 — полоса с двумя дорожками.
const LOOPS_ZOOM: float = 3.6
const LOOPS_CROP: Rect2i = Rect2i(0, 90, 1280, 540)
const OUT_PHONE: String = "res://.work/shots/clockwork_panel_%s.png"
const HARD_LIMIT: float = 200.0
## Кадр курьера: крупнее остальных, из окна 1280×720 — полоса с площадкой.
const HANDS_ZOOM: float = 5.0
const HANDS_CROP: Rect2i = Rect2i(0, 160, 1280, 400)
const STEP: int = 1
const TURN: int = 2
const WAIT: int = 3
const UP: int = 4
const DOWN: int = 5
const TAKE: int = 6
const PUT: int = 7

var _elapsed: float = 0.0
var world: Node = null
var game: Node = null
## Папка из ключа --out ("" — кадры ложатся по своим путям).
var _out_dir: String = ""
## «Размер интерфейса» из ключа --ui-scale (0 — как в игре по умолчанию).
var _ui_scale: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("clockwork_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out_dir = a.substr(6)
		elif a.begins_with("--ui-scale="):
			_ui_scale = float(a.substr(11))
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	_boot.call_deferred()


func _boot() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("clockwork_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	world = root.get_node("World")
	game = root.get_node("Game")
	game.set("time_of_day", 0.42)
	await _frames(30)   # иконки построек (MachineIcons) пекутся в первые кадры
	# Показ двора в начале новой игры (ViewZoom.intro) четыре секунды сам ведёт зум и камеру:
	# кадры выходили мелкими и не там. Обрываем его — дальше камеру ставит этот скрипт.
	var hero: Node2D = current_scene.get("player")
	if hero != null and hero.get("view_zoom") != null:
		hero.get("view_zoom").call("skip_intro")
	var o: Vector2i = Vector2i(world.W / 2 - 60, 10)
	for x in range(o.x - 4, o.x + 22):
		for y in range(o.y - 4, o.y + 12):
			world.set_tile(x, y, IDs.T.AIR)
	for x in range(o.x - 4, o.x + 22):
		world.set_tile(x, o.y + 1, IDs.T.STONE)
		world.set_tile(x, o.y + 5, IDs.T.STONE)
		world.set_tile(x, o.y + 9, IDs.T.STONE)
	if OS.get_cmdline_user_args().has("--cards"):
		quit(await _cards(o))
		return
	if OS.get_cmdline_user_args().has("--mine-call"):
		await _frames(20)
		var called: int = await _mine(o + Vector2i(-132, 0), current_scene.get("player"), true)
		print("clockwork_shot: %s (%d)" % [_path(OUT_MINE_CALL), called])
		quit(0 if called == OK else 1)
		return
	# 1. Котик идёт: вторая команда из пяти.
	var walk = _put(o + Vector2i(4, 0), 0, [STEP, STEP, TURN, STEP, WAIT])
	_pose(walk, Vector2i(3, 0), 1, 1, 0, 1)
	# 2. Котик упёрся в стену: «не могу».
	var r2: Vector2i = o + Vector2i(4, 4)
	world.set_tile(r2.x + 3, r2.y, IDs.T.STONE)
	world.set_tile(r2.x + 3, r2.y - 1, IDs.T.STONE)
	var stuck = _put(r2, 0, [STEP, STEP, STEP, STEP])
	_pose(stuck, Vector2i(2, 0), 1, 3, 1, 1)
	# 3. Пульт повёрнут: котик слева, лента длинная — в два ряда.
	var long = _put(o + Vector2i(10, 8), 1, [STEP, STEP, STEP, TURN, WAIT, STEP, STEP, TURN, WAIT, STEP, STEP, STEP])
	await _frames(20)
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(o + Vector2i(1, 4)) + Vector2(0.0, -4.0)
		# Пустая лапа: призрак постройки у курсора в кадр не попадает.
		var inv = player.get("inv")
		for i in inv.hotbar_size:
			if inv.slots[i].is_empty():
				inv.selected = i
				break
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(3.4, 3.4)
			cam.global_position = world.cell_to_world(o + Vector2i(8, 4))
			cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	if ui != null and _ui_scale > 0.0:
		ui.call("set_ui_scale", _ui_scale, false)
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.set("notes", [])
		hud.visible = false
	await _frames(50)
	var e1: int = _save(OUT)
	print("clockwork_shot: %s (%d)" % [_path(OUT), e1])
	# Курьер — отдельная площадка правее: камера уезжает к ней и возвращается.
	var e3: int = await _hands(o + Vector2i(44, 2), player.get("camera") if player != null else null)
	print("clockwork_shot: %s (%d)" % [_path(OUT_HANDS), e3])
	var e5: int = await _loops(o + Vector2i(-44, 2), player.get("camera") if player != null else null)
	print("clockwork_shot: %s (%d)" % [_path(OUT_LOOPS), e5])
	var e6: int = await _deeds(o + Vector2i(-88, 2), player.get("camera") if player != null else null)
	print("clockwork_shot: %s (%d)" % [_path(OUT_DEEDS), e6])
	var e8: int = await _kick(o + Vector2i(80, 2), player.get("camera") if player != null else null)
	print("clockwork_shot: %s (%d)" % [_path(OUT_KICK), e8])
	var e9: int = await _mine(o + Vector2i(-132, 0), player)
	print("clockwork_shot: %s (%d)" % [_path(OUT_MINE), e9])
	if player != null and player.get("camera") != null:
		(player.get("camera") as Camera2D).global_position = world.cell_to_world(o + Vector2i(8, 4))
		(player.get("camera") as Camera2D).reset_smoothing()
	# Окно пульта: лента курьера с двумя блоками «повтори», курсор сразу за первым.
	var e2: int = FAILED
	var e4: int = FAILED
	var e7: int = OK
	if ui != null and player != null and long != null:
		long.call("set_tape", "возьми повтори 4 шаг конец положи кругом повтори 4 шаг конец кругом")
		long.set("want_id", IDs.I.COAL)
		player.global_position = world.cell_to_world(long.cell) + Vector2(0.0, -4.0)
		await _frames(4)
		ui.call("open_clockwork", long)
		var panel: Node = ui.get("clockwork")
		panel.call("set_caret", 2)
		await _frames(20)
		e2 = _save(OUT_PANEL)
		print("clockwork_shot: %s (%d)" % [_path(OUT_PANEL), e2])
		# Выбор образца: кнопка «берёт» открывает поверх окна вещи из рюкзака героя.
		panel.call("press", "want")
		await _frames(20)
		e4 = _save(OUT_PICK)
		print("clockwork_shot: %s (%d)" % [_path(OUT_PICK), e4])
		panel.set("picking", false)
		if OS.get_cmdline_user_args().has("--phone"):
			long.set("state", 3)
			long.set("why", 1)
			long.set("cur", 2)
			ui.set("touch_on", true)
			await _frames(20)
			var tall: bool = root.size.y > root.size.x
			var kind: String = "tall" if tall else "wide"
			print("clockwork_shot: %s (%d)" % ["стоя" if tall else "лёжа", _save(OUT_PHONE % kind)])
			# Ответ окна на «пуск» ленты, которую котик не понял, — самый длинный: стоя он в две строки.
			long.call("set_tape", "повтори 2 пока если шаг конец конец конец")
			panel.call("press", "run")
			await _frames(20)
			print("clockwork_shot: ответ %s (%d)" % [kind, _save(OUT_PHONE % (kind + "_note"))])
			panel.call("press", "want")
			await _frames(20)
			print("clockwork_shot: выбор %s (%d)" % [kind, _save(OUT_PHONE % (kind + "_pick"))])
			panel.set("picking", false)
		else:
			e7 = await _tasks_page(ui, player)
			print("clockwork_shot: %s (%d)" % [_path(OUT_TASKS), e7])
	quit(0 if e1 == OK and e2 == OK and e3 == OK and e4 == OK and e5 == OK and e6 == OK and e7 == OK and e8 == OK
			and e9 == OK else 1)


## Задачки: журнал на «Находках», карточка пульта долистана до задачек; три задачки решены.
## Профиль прогона — тестовый, счёт задачек в нём включаем сами (ClockworkTasks.in_scenario).
func _tasks_page(ui: Node, player: Node2D) -> int:
	var journal: Node = ui.get("journal")
	var tasks: GDScript = load("res://scripts/core/clockwork_tasks.gd")
	if journal == null or player == null or tasks == null:
		return FAILED
	ui.get("clockwork").call("close")
	tasks.set("in_scenario", true)
	for key in ["first", "there_back", "repeat"]:
		tasks.call("note", key)
	player.get("inv").call("mark_seen", IDs.I.CLOCKWORK)
	journal.call("open")
	journal.call("show_page", "finds", IDs.I.CLOCKWORK)
	# Карточка помнит, чью прокрутку держит (первый расчёт сбрасывает её в начало), а строки
	# листаются без имени предмета: строка i карточки — это строка i - 1 прокрутки.
	journal.call("find_card", IDs.I.CLOCKWORK)
	var lines: Array = journal.call("find_lines", IDs.I.CLOCKWORK)
	for i in lines.size():
		if String(lines[i][0]).begins_with("ЗАДАЧКИ"):
			journal.set("finds_card_scroll", i - 1)
	journal.call("queue_redraw")
	await _frames(20)
	var err: int = _save(OUT_TASKS)
	journal.call("close")
	tasks.set("in_scenario", false)
	return err


## Перфокарты: пульт с лентой, окно, в нём — список карт этого мира (карты хозяина мира из
## файла мира и две карты игроков), выбрана вторая. Свои карты героя на время кадра — три
## записанные ленты; профиль прогона — тестовый.
func _cards(o: Vector2i) -> int:
	var con = _put(o + Vector2i(4, 0), 0, [])
	var player: Node2D = current_scene.get("player")
	var ui: Node = root.get_node_or_null("UI")
	if con == null or player == null or ui == null:
		return 1
	if _ui_scale > 0.0:
		ui.call("set_ui_scale", _ui_scale, false)
	var hud: Node = ui.get("hud")
	if hud != null:
		hud.visible = false
	player.global_position = world.cell_to_world(con.cell) + Vector2(-16.0, -4.0)
	game.call("add_world_card", {"tape": "повтори 4 шаг конец кругом повтори 4 шаг конец", "by": "Кира"})
	game.call("add_world_card", {"tape": "пока конец кругом шаг шаг", "by": "Тим"})
	await _frames(6)
	ui.call("open_clockwork", con)
	var panel: Node = ui.get("clockwork")
	for tape in ["шаг шаг кругом шаг шаг", "повтори 3 вверх конец шаг", "если кругом иначе шаг конец"]:
		con.call("set_tape", tape)
		panel.call("save_card", "Тестер")
	con.call("set_tape", "повтори 6 если вверх иначе шаг конец конец")
	panel.call("press", "cards")
	panel.call("press", "cards:world")
	panel.call("press", "card:1")
	await _frames(20)
	var err: int = OK
	if OS.get_cmdline_user_args().has("--phone"):
		# Телефонный кадр — в .work/shots: кадр документа остаётся снятым с ПК.
		ui.set("touch_on", true)
		panel.call("press", "cards:mine")
		panel.call("press", "card:0")
		await _frames(20)
		var tall: bool = root.size.y > root.size.x
		print("clockwork_shot: карты %s (%d)" % ["стоя" if tall else "лёжа", _save(OUT_PHONE % ("cards_tall" if tall else "cards_wide"))])
	else:
		err = _save(OUT_CARDS)
		print("clockwork_shot: %s (%d)" % [_path(OUT_CARDS), err])
	load("res://scripts/world/clockwork_cards.gd").call("save_mine", [])
	return 0 if err == OK else 1


## Блоки: наверху котик поднимается по лестнице лентой «повтори 6: если стена — вверх, иначе —
## шаг» (идёт четвёртый круг), внизу котик лентой «пока — шаг; кругом» дошёл до стены и
## повернул. Над пультами — ленты: клетки блоков залиты, команды подчёркнуты.
func _loops(at: Vector2i, cam: Camera2D) -> int:
	for x in range(at.x - 8, at.x + 20):
		for y in range(at.y - 8, at.y + 9):
			world.set_tile(x, y, IDs.T.AIR)
	# Лестница: пол, ступенька в блок, ещё ступенька.
	for x in range(at.x - 8, at.x + 20):
		world.set_tile(x, at.y + 1, IDs.T.STONE)
		world.set_tile(x, at.y + 5, IDs.T.STONE)
	for x in range(at.x + 4, at.x + 20):
		world.set_tile(x, at.y, IDs.T.STONE)
	for x in range(at.x + 7, at.x + 20):
		world.set_tile(x, at.y - 1, IDs.T.STONE)
	var climb = _put(at, 0, [])
	if climb != null:
		climb.call("set_tape", "повтори 6 если вверх иначе шаг конец конец")
		_pose(climb, Vector2i(5, -1), 1, 1, 0, 4)
		climb.set("_reps", PackedByteArray([3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
		climb.queue_redraw()
	# Коридор: стена в шестой клетке.
	var low: Vector2i = at + Vector2i(0, 4)
	world.set_tile(low.x + 7, low.y, IDs.T.STONE)
	world.set_tile(low.x + 7, low.y - 1, IDs.T.STONE)
	var walk = _put(low, 0, [])
	if walk != null:
		walk.call("set_tape", "пока шаг конец кругом")
		_pose(walk, Vector2i(6, 0), -1, 1, 0, 3)
	var zoom: Vector2 = cam.zoom if cam != null else Vector2.ONE
	if cam != null:
		cam.zoom = Vector2(LOOPS_ZOOM, LOOPS_ZOOM)
		cam.global_position = world.cell_to_world(at + Vector2i(6, 1))
		cam.reset_smoothing()
	var fogs: Array = []
	for n in current_scene.get_children():
		if n.get_script() != null and n.get_script().get_global_name() == "FogLayer" and n.visible:
			n.visible = false
			fogs.append(n)
	await _frames(40)
	var err: int = _save(OUT_LOOPS, LOOPS_CROP)
	for n in fogs:
		n.visible = true
	if cam != null:
		cam.zoom = zoom
	return err


## Дела: три дорожки. Наверху — забор лентой «повтори 5: поставь, вверх, вниз», камень — из
## сундука вплотную к пульту; посередине — коридор до стены, покрашенный лентой «пока: покрась,
## шаг; покрась»; внизу — тоннель в стене лентой «повтори 3: копай, шаг». Котики идут по лентам
## сами; кадр — когда первый влез на третий столб, второй докрасил, третий стоит в тоннеле.
func _deeds(at: Vector2i, cam: Camera2D) -> int:
	for x in range(at.x - 6, at.x + 27):
		for y in range(at.y - 6, at.y + 13):
			world.set_tile(x, y, IDs.T.AIR)
		for row in 3:
			world.set_tile(x, at.y + 1 + row * 4, IDs.T.STONE)
	var stow: GDScript = load("res://scripts/machines/workplace.gd")
	# 1. Забор: блоки — из сундука у пульта.
	var fence = _put(at + Vector2i(2, 0), 0, [])
	var fence_box = _machine("Chest", at + Vector2i(1, 0), 0)
	if fence_box != null:
		stow.call("stow", fence_box, IDs.I.STONE, 5)
	# 2. Краска: коридор до стены в девятой клетке от пульта.
	var paint_at: Vector2i = at + Vector2i(2, 4)
	world.set_tile(paint_at.x + 9, paint_at.y, IDs.T.STONE)
	world.set_tile(paint_at.x + 9, paint_at.y - 1, IDs.T.STONE)
	var painter = _put(paint_at, 0, [])
	# 3. Тоннель: стена в три блока толщиной и высотой, выкопанное — в сундук у пульта.
	var dig_at: Vector2i = at + Vector2i(2, 8)
	for x in range(dig_at.x + 2, dig_at.x + 5):
		for y in range(dig_at.y - 2, dig_at.y + 1):
			world.set_tile(x, y, IDs.T.STONE)
	var digger = _put(dig_at, 0, [])
	_machine("Chest", dig_at + Vector2i(-1, 0), 0)
	if fence == null or painter == null or digger == null:
		return FAILED
	fence.call("set_tape", "повтори 5 поставь вверх вниз конец")
	painter.call("set_tape", "пока покрась шаг конец покрась")
	digger.call("set_tape", "повтори 3 копай шаг конец")
	var zoom: Vector2 = cam.zoom if cam != null else Vector2.ONE
	if cam != null:
		cam.zoom = Vector2(DEEDS_ZOOM, DEEDS_ZOOM)
		cam.global_position = world.cell_to_world(at + Vector2i(7, 4))
		cam.reset_smoothing()
	var fogs: Array = []
	for n in current_scene.get_children():
		if n.get_script() != null and n.get_script().get_global_name() == "FogLayer" and n.visible:
			n.visible = false
			fogs.append(n)
	for m in [fence, painter, digger]:
		m.call("run")
	# Сколько команд выполнить до кадра: забор — «поставь, вверх, вниз» дважды и «поставь,
	# вверх»; тоннель — «копай, шаг» дважды. Дальше такт заморожен, как в _pose.
	var stop_at: Dictionary = {fence: 8, digger: 4}
	var ready: bool = false
	for i in DEEDS_FRAMES:
		var frozen: int = 0
		for m in stop_at:
			if int(m.get("steps")) >= int(stop_at[m]):
				m.set("_left", 1.0e6)
				frozen += 1
		if frozen == stop_at.size() and int(painter.get("state")) == 2:
			ready = true
			break
		await process_frame
	if not ready:
		push_error("clockwork_shot: дела не дошли до кадра: забор %d, краска — состояние %d, тоннель %d" % [
				int(fence.get("steps")), int(painter.get("state")), int(digger.get("steps"))])
	await _frames(40)
	var err: int = _save(OUT_DEEDS) if ready else FAILED
	for n in fogs:
		n.visible = true
	if cam != null:
		cam.zoom = zoom
	return err


## Мячик (этап 7): ворота открыты вправо, правее — мячик и пульт, котик у пульта слева и
## смотрит на ворота. Лента «шаг, пни» идёт по-настоящему: котик подходит к мячику и бьёт, мячик
## влетает в ворота. Кадр — через треть секунды после гола: над воротами «ГОЛ!», мячик в сетке.
func _kick(at: Vector2i, cam: Camera2D) -> int:
	for x in range(at.x - 6, at.x + 16):
		for y in range(at.y - 8, at.y + 4):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, at.y + 1, IDs.T.STONE)
	var goal = _machine("Goal", at + Vector2i(1, 0), 0)
	var con = _put(at + Vector2i(8, 0), 2, [])
	if goal == null or con == null:
		return FAILED
	# Мячик — во второй клетке перед котиком: «шаг» подводит котика вплотную, «пни» бьёт.
	var balls: GDScript = load("res://scripts/entities/toy_ball.gd")
	var radius: float = float(balls.get_script_constant_map()["RADIUS"])
	var spot: Vector2 = Vector2(float((at.x + 5) * world.TILE) + 8.0, float((at.y + 1) * world.TILE) - radius - 0.5)
	var ball = balls.call("create", spot, Vector2.ZERO)
	world.call("add_world_node", ball)
	ball.global_position = spot
	ball.set("vel", Vector2.ZERO)
	var zoom: Vector2 = cam.zoom if cam != null else Vector2.ONE
	if cam != null:
		cam.zoom = Vector2(KICK_ZOOM, KICK_ZOOM)
		cam.global_position = world.cell_to_world(at + Vector2i(5, -2))
		cam.reset_smoothing()
	var fogs: Array = []
	for n in current_scene.get_children():
		if n.get_script() != null and n.get_script().get_global_name() == "FogLayer" and n.visible:
			n.visible = false
			fogs.append(n)
	await _frames(20)
	con.call("set_tape", "шаг пни")
	con.call("run")
	var scored: bool = false
	for i in KICK_FRAMES:
		if int(goal.get("score")) >= 1:
			scored = true
			break
		await process_frame
	if not scored:
		push_error("clockwork_shot: гола нет — мячик в %s" % str(ball.global_position))
	await _frames(20)
	var err: int = _save(OUT_KICK, KICK_CROP) if scored else FAILED
	for n in fogs:
		n.visible = true
	if cam != null:
		cam.zoom = zoom
	ball.queue_free()
	return err


## Курьер: огонёк и мигалка заводят пульт; перед котиком сундук, за ним ступенька, наверху —
## огонёк-приёмник. Кадр — котик с углём в лапах только что поднялся на ступеньку.
func _hands(at: Vector2i, cam: Camera2D) -> int:
	for x in range(at.x - 8, at.x + 18):
		for y in range(at.y - 7, at.y + 7):
			world.set_tile(x, y, IDs.T.AIR)
	for x in range(at.x - 8, at.x + 6):
		world.set_tile(x, at.y + 1, IDs.T.STONE)
	for x in range(at.x + 6, at.x + 18):
		world.set_tile(x, at.y, IDs.T.STONE)
		world.set_tile(x, at.y + 1, IDs.T.STONE)
	var src = _machine("Ember", at, 0)
	if src != null:
		src.call("add_coal", 8)
	_machine("Blinker", at + Vector2i(1, 0), 3)
	var con = _put(at + Vector2i(2, 0), 0, [TAKE, STEP, STEP, UP, STEP, PUT, TURN, STEP, DOWN, STEP, STEP, TURN])
	_machine("Chest", at + Vector2i(4, 0), 0)
	_machine("Ember", at + Vector2i(8, -1), 3)
	_pose(con, Vector2i(4, -1), 1, 1, 0, 3)
	if con != null:
		con.set("hold_id", IDs.I.COAL)
		con.set("hold_n", 4)
		con.set("want_id", IDs.I.COAL)
		con.queue_redraw()
	var zoom: Vector2 = cam.zoom if cam != null else Vector2.ONE
	if cam != null:
		cam.zoom = Vector2(HANDS_ZOOM, HANDS_ZOOM)
		cam.global_position = world.cell_to_world(at + Vector2i(5, -1))
		cam.reset_smoothing()
	# Площадка далеко от героя: без тумана войны и затемнения вне его круга обзора.
	var fogs: Array = []
	for n in current_scene.get_children():
		if n.get_script() != null and n.get_script().get_global_name() == "FogLayer" and n.visible:
			n.visible = false
			fogs.append(n)
	await _frames(40)
	var err: int = _save(OUT_HANDS, HANDS_CROP)
	for n in fogs:
		n.visible = true
	if cam != null:
		cam.zoom = zoom
	return err


## Шахтёр: каменная плита с жилами, в ней ниша 5 на 2 — и схема из тетради построена, как её ставит
## призрак. Рычаг включён, котик копает сам; кадр — на MINE_DEEP-м ряду, такт заморожен.
## call — страница «Шахтёр зовёт»: ниша на две клетки шире, а кадр — когда котик докопал и позвал.
func _mine(at: Vector2i, player: Node2D, call: bool = false) -> int:
	var cam: Camera2D = player.get("camera") if player != null else null
	if cam == null:
		return FAILED
	for x in range(at.x - 16, at.x + 25):
		for y in range(at.y - 6, at.y + 18):
			world.set_tile(x, y, IDs.T.STONE if y >= at.y - 1 else IDs.T.AIR)
	var veins: Array = [[Vector2i(6, 4), IDs.T.COPPER_ORE], [Vector2i(-2, 6), IDs.T.IRON_ORE], [Vector2i(9, 7), IDs.T.COAL_ORE],
			[Vector2i(3, 9), IDs.T.CRYSTAL_ORE], [Vector2i(0, 3), IDs.T.COAL_ORE], [Vector2i(-5, 8), IDs.T.COPPER_ORE]]
	for v in veins:
		for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			world.set_tile(at.x + v[0].x + d.x, at.y + v[0].y + d.y, v[1])
	for x in range(at.x, at.x + (7 if call else 5)):
		for y in range(at.y, at.y + 2):
			world.set_tile(x, y, IDs.T.AIR)
	if call:
		for x in range(at.x - 16, at.x + 25):
			for y in range(at.y + 2 + CALL_ROWS, at.y + 18):
				world.set_tile(x, y, IDs.T.BEDROCK)
	var page: Dictionary = {}
	for one in load("res://scripts/ui/scheme_book.gd").get_script_constant_map()["PAGES"]:
		if String(one["title"]) == ("Шахтёр зовёт" if call else "Заводной шахтёр"):
			page = one
	player.global_position = world.cell_to_world(at + Vector2i(1, 1)) + Vector2(0.0, -4.0)
	game.set("creative", true)
	var plan = load("res://scripts/world/ghost_plan.gd").call("start", page, at + Vector2i(0, 1))
	plan.call("build_all")
	await _frames(30)
	game.set("creative", false)
	if is_instance_valid(plan):
		plan.queue_free()
	var m = world.machines.get(at + Vector2i(3, 1))
	var lever = world.machines.get(at + Vector2i(1, 0))
	if m == null or lever == null:
		push_error("clockwork_shot: схема шахтёра не встала")
		return FAILED
	if not m.call("beam_lit") and int(m.get("runs")) == 0:
		lever.call("interact", player)
	var zoom: Vector2 = cam.zoom
	cam.zoom = Vector2(MINE_ZOOM, MINE_ZOOM)
	cam.global_position = world.cell_to_world(at + Vector2i(6, 4))
	cam.reset_smoothing()
	var fogs: Array = []
	for n in current_scene.get_children():
		if n.get_script() != null and n.get_script().get_global_name() == "FogLayer" and n.visible:
			n.visible = false
			fogs.append(n)
	var ready: bool = false
	for i in MINE_FRAMES:
		if call:
			if bool(m.call("ore_waits")):
				ready = true
				break
		elif (m.get("cat") as Vector2i).y >= MINE_DEEP and int(m.get("cur")) >= 4:
			m.set("_left", 1.0e6)
			ready = true
			break
		await process_frame
	if not ready:
		push_error("clockwork_shot: шахтёр не дошёл до кадра: %s" % str(m.get("cat")))
	# Герой ехал к рычагу — туман и камера уехали за ним: ставим кадр заново.
	world.call("reveal_around", at + Vector2i(6, 4), 24)
	var ui: Node = root.get_node_or_null("UI")
	if ui != null and ui.get("hud") != null:
		ui.get("hud").visible = false
	cam.zoom = Vector2(MINE_ZOOM, MINE_ZOOM)
	cam.global_position = world.cell_to_world(at + Vector2i(6, 4))
	cam.reset_smoothing()
	await _frames(30)
	# Лампа мигает вместе с мигалкой: ждём, пока луч дойдёт.
	var lamp = world.machines.get(at + Vector2i(6, 0)) if call else null
	for i in 240:
		if lamp == null or int(lamp.get("lit_color")) != 0:
			break
		await process_frame
	var err: int = FAILED
	if ready:
		err = _save(OUT_MINE_CALL, CALL_CROP) if call else _save(OUT_MINE, MINE_CROP)
	for n in fogs:
		n.visible = true
	cam.zoom = zoom
	return err


## Постройка вида kind в клетке cell носиком dir.
func _machine(kind: String, cell: Vector2i, dir: int):
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	world.set_tile(cell.x, cell.y, IDs.T.AIR)
	if not mb.place_machine(kind, cell):
		push_error("clockwork_shot: %s не встал в %s" % [kind, str(cell)])
		return null
	var m = world.machines[cell]
	m.dir = dir
	m._on_turned()
	return m


## Поставить котика как посреди программы: клетка (смещение от пульта), сторона, состояние,
## причина отказа и клетка ленты. Такт заморожен: кадр не уезжает.
func _pose(m, at: Vector2i, face: int, state: int, why: int, cur: int) -> void:
	if m == null:
		return
	m.set("at_home", false)
	m.set("cat", at)
	m.set("face", face)
	m.set("state", state)
	m.set("why", why)
	m.set("cur", cur)
	m.set("_left", 1.0e6)
	m.queue_redraw()


## Куда ляжет кадр out: с ключом --out — в его папку под тем же именем.
func _path(out: String) -> String:
	return out if _out_dir == "" else _out_dir.path_join(out.get_file())


## Кадр в файл (_path); crop — вырезать эту часть окна (пустой — кадр целиком).
func _save(out: String, crop: Rect2i = Rect2i()) -> int:
	var img: Image = root.get_texture().get_image()
	if crop.size.x > 0 and crop.size.y > 0:
		img = img.get_region(crop.intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	var path: String = ProjectSettings.globalize_path(_path(out))
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return img.save_png(path)


func _put(cell: Vector2i, dir: int, tape: Array):
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	world.set_tile(cell.x, cell.y, IDs.T.AIR)
	if not mb.place_machine("Clockwork", cell):
		push_error("clockwork_shot: пульт не встал в %s" % str(cell))
		return null
	var m = world.machines[cell]
	m.dir = dir
	m._on_turned()
	m.call("set_tape", tape)
	return m


func _frames(n: int) -> void:
	for i in n:
		await process_frame

extends ScenarioBase
## «Обезьянка»: ребёнок жмёт всё подряд. Случайные клавиши, щелчки по любому месту любого окна, ходьба,
## копка, стройка всего, что ставится, E у всего, смена дня и ночи, сохранение и загрузка посреди дел.
## Ни одно действие не должно запереть игрока: пауза без окна, окно без выхода, котик, который не идёт.
##
## Остальные сценарии проверяют один порядок действий — тот, что задуман. Эта проба ищет порядок, о котором
## никто не подумал; ошибки скрипта ловит сам прогон (строка SCRIPT ERROR роняет CI).
##
## Клавиши и щелчки в окнах — настоящими событиями, котик — через шов ввода. Кнопки, которые уводят из
## сцены (в меню, выйти, сначала), проба не жмёт. Долгая проба руками:
##   godot --headless --fixed-fps 60 --path . -- --scenario=monkey_play --seed=7 --fuzz-ops=5000
##   … --fuzz-often — чаще сохранять и загружать: после загрузки мир сверяется целиком (Save.gather).
##   … --touch --fuzz-canvas=1600x720 — телефон лёжа.
##   … --fuzz-save=C:/копия/save_1.sav — в настоящем мире игрока (файл только читаем), а не на площадке.

const STEPS: int = 250
const SLOT: String = "monkey_play"
## Каждые столько шагов — проверка «всё закрывается, котик идёт».
const CHECK_EVERY: int = 50
const UI_KEYS: Array = [
	KEY_I, KEY_TAB, KEY_J, KEY_N, KEY_K, KEY_P, KEY_E, KEY_Q, KEY_ESCAPE, KEY_ENTER, KEY_X, KEY_G, KEY_R,
	KEY_F, KEY_H, KEY_V, KEY_C, KEY_B, KEY_M, KEY_T, KEY_Z, KEY_F5, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT,
	KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0, KEY_SPACE, KEY_BACKSPACE,
]
const HOLD_KEYS: Array = [KEY_A, KEY_D, KEY_W, KEY_S, KEY_SPACE, KEY_E, KEY_X, KEY_Q, KEY_SHIFT, KEY_G, KEY_R, KEY_F]

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var steps: int = STEPS
var items: Array = []
var trail: Array = []
var bad: Dictionary = {}
var done_kinds: Dictionary = {}
var world_file: String = ""
## Чаще сохранять и загружать (--fuzz-often): примерно каждый девятый шаг вместо каждого пятидесятого.
var often: bool = false
## Клиент чужого мира (сценарий mp_monkey): вещи, время, двор и место котика раздаёт хост.
var online: bool = false
## Что проба обещает в конце; наследник (monkey_story) дописывает своё.
var labels: Array = ["пауза без окна", "окно закрывается", "котик на месте", "котик идёт", "рюкзак цел", "сохранение цело"]


func run() -> void:
	rng.seed = int(scene.get("seed_value")) * 6151 + 29
	seed(rng.seed)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fuzz-ops="):
			steps = int(a.get_slice("=", 1))
		elif a.begins_with("--fuzz-canvas="):
			var wh: PackedStringArray = a.get_slice("=", 1).split("x")
			UI.force_canvas = Vector2(float(wh[0]), float(wh[1]))
			UI.hud._lay_sig = -1
		elif a == "--fuzz-often":
			often = true
		elif a.begins_with("--fuzz-save="):
			world_file = a.get_slice("=", 1)
	for k in DB.item_defs.keys():
		# Снятые предметы (#170) бывают только в старых сохранениях: загрузка меняет их на другие вещи.
		if int(k) != IDs.I.NONE and not DB.item_legacy(int(k)):
			items.append(int(k))
	items.sort()
	if world_file != "":
		var own_world: bool = Save.apply(Save.decode(FileAccess.get_file_as_bytes(world_file)))
		ok("мир игрока загружен", own_world, "%s; построек %d" % [Save.last_error, World.machines.size()])
		await wait(1.0)
	else:
		stand_in_corridor(3)
	Save.slot = SLOT
	_new_hands()
	if world_file == "":
		_yard()
	Game.mobs_in_scenario = true
	_prepare()
	await wait(0.3)
	for step in steps:
		var what: String = await _one_step()
		trail.append("%d %s" % [step, what])
		if trail.size() > 12:
			trail.pop_front()
		_look_around()
		if step % CHECK_EVERY == CHECK_EVERY - 1:
			await _can_play()
		if step % 250 == 0:
			print("  память: шаг %d — %d МБ, объектов %d, узлов %d, без родителя %d" % [step,
					int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0),
					int(Performance.get_monitor(Performance.OBJECT_COUNT)),
					int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
					int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))])
	await _can_play()
	for label in labels:
		ok("за %d шагов: %s" % [steps, label], not bad.has(label), str(bad.get(label, "")))
	print("  действий по видам: %s" % str(done_kinds))
	UI.force_canvas = Vector2.ZERO
	UI.hud._lay_sig = -1
	release_keys()
	clear_input()
	Save.remove(SLOT)
	_tidy()
	randomize()
	finish()


## Своё у наследника (monkey_story): подготовить мир, сделать шаг вместо обычного ("" — обычный), убрать за собой.
func _prepare() -> void:
	pass


func _own_step() -> String:
	return ""


func _tidy() -> void:
	pass


## Двор: по одной постройке каждого вида, рядами в стороне от площадки, где котик проверяет ноги.
func _yard() -> void:
	var kinds: Array = []
	for id in items:
		var place: String = DB.item_place(id)
		if place.begins_with("machine:") and not kinds.has(place.substr(8)):
			kinds.append(place.substr(8))
	var left: int = World.beacon_cell.x - 60
	var floor_y: int = World.beacon_cell.y
	var stood: int = 0
	for i in kinds.size():
		var cell: Vector2i = Vector2i(left + (i % 12) * 4, floor_y - (i / 12) * 5)
		clear_box(cell - Vector2i(1, 3), 4, 4)
		for dx in range(-1, 3):
			World.set_tile(cell.x + dx, cell.y + 1, IDs.T.STEEL)
		var m: MachineBase = put_machine(String(kinds[i]), cell, rng.randi_range(0, 3))
		if m != null:
			# Поворот, которого у постройки нет, правит загрузка: пусть будет верным сразу.
			m.load_state(m.save_state())
			stood += 1
	print("  двор: построек %d из %d видов" % [stood, kinds.size()])


# ------------------------------------------------------------------ ШАГ

func _one_step() -> String:
	var r: float = rng.randf()
	if player.dead:
		await wait(0.5)
		return _did("ждём возрождения")
	if UI.blocking():
		if r < 0.12:
			await _key(KEY_ESCAPE)
			return _did("Esc")
		if r < 0.66:
			return await _window_click()
		if r < 0.94:
			return await _tap_key()
		return await _type_text()
	var own: String = await _own_step()
	if own != "":
		return own
	if r < 0.22:
		return await _tap_key()
	if r < 0.40:
		return await _walk()
	if r < 0.62:
		return await _use_mouse(MOUSE_BUTTON_RIGHT)
	if r < 0.74:
		return await _use_mouse(MOUSE_BUTTON_LEFT)
	if r < (0.88 if not often else 0.82):
		return await _near_machine()
	if online and r < 0.97:
		return await _window_click()
	if r < (0.93 if not often else 0.86):
		_new_hands()
		return _did("новые вещи в руках")
	if r < (0.95 if not often else 0.88):
		Game.time_of_day = rng.randf()
		await wait(0.1)
		return _did("время суток %.2f" % Game.time_of_day, "время суток")
	if r < (0.97 if not often else 0.99):
		return await _save_and_load()
	return await _window_click()


func _did(text: String, kind: String = "") -> String:
	var name: String = kind if kind != "" else text
	done_kinds[name] = int(done_kinds.get(name, 0)) + 1
	return text


func _new_hands() -> void:
	for i in player.inv.size:
		if rng.randf() < 0.6:
			var id: int = int(items[rng.randi_range(0, items.size() - 1)])
			player.inv.slots[i] = ItemStack.new(id, rng.randi_range(1, DB.item_max_stack(id)))
	player.inv.changed.emit()


func _tap_key() -> String:
	var code: int = int(UI_KEYS[rng.randi_range(0, UI_KEYS.size() - 1)])
	await _key(code)
	return _did("клавиша %s" % OS.get_keycode_string(code), "клавиша")


func _key(code: int) -> void:
	for pressed in [true, false]:
		var ev: InputEventKey = InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		if code >= KEY_SPACE and code <= KEY_Z:
			ev.unicode = code
		Input.parse_input_event(ev)
		await get_tree().process_frame
		await get_tree().process_frame


func _type_text() -> String:
	for i in rng.randi_range(1, 4):
		await _key(rng.randi_range(KEY_A, KEY_Z))
	return _did("печатает буквы")


func _walk() -> String:
	var codes: Array = []
	for i in rng.randi_range(1, 3):
		codes.append(int(HOLD_KEYS[rng.randi_range(0, HOLD_KEYS.size() - 1)]))
	hold_all(codes)
	await wait(rng.randf_range(0.05, 0.7))
	release_all()
	await get_tree().process_frame
	return _did("держит %s" % str(codes.map(func(c: int) -> String: return OS.get_keycode_string(c))), "держит клавиши")


func _use_mouse(button: int) -> String:
	player.inv.selected = rng.randi_range(0, player.inv.hotbar_size - 1)
	var held: ItemStack = player.inv.slots[player.inv.selected]
	var name: String = DB.item_name(held.id) if not held.is_empty() else "пусто"
	var at: Vector2 = player.global_position + Vector2(rng.randf_range(-80.0, 80.0), rng.randf_range(-60.0, 40.0))
	aim(at)
	press_mouse(button)
	await wait(rng.randf_range(0.05, 0.5))
	release_mouse(button)
	await get_tree().process_frame
	return _did("%s: %s" % ["ПКМ" if button == MOUSE_BUTTON_RIGHT else "ЛКМ", name],
			"ПКМ" if button == MOUSE_BUTTON_RIGHT else "ЛКМ")


## Проба переставляет котика сама, а из домика, гондолы и постели переставить нельзя: сперва выйти.
func _step_out() -> void:
	if player.house != null:
		player._leave_house()
	player.riding = -1
	player.wake_up(false)


## Подойти к случайной постройке и нажать E (или подержать).
func _near_machine() -> String:
	var cells: Array = World.machines.keys()
	if online:
		cells = cells.filter(func(c: Vector2i) -> bool:
			return World.cell_to_world(c).distance_to(player.global_position) < 64.0)
	if cells.is_empty():
		return _did("построек нет")
	var m = World.machines[cells[rng.randi_range(0, cells.size() - 1)]]
	if not is_instance_valid(m):
		return _did("постройка исчезла")
	var kind: String = String(m.kind)
	if not online and rng.randf() < 0.7:
		_step_out()
		player.global_position = m.global_position + Vector2(rng.randf_range(-20.0, 20.0), -8.0)
		player.vel = Vector2.ZERO
	aim(m.global_position)
	hold(KEY_E)
	await wait(0.06 if rng.randf() < 0.8 else 1.2)
	release(KEY_E)
	await get_tree().process_frame
	return _did("E у %s" % kind, "E у постройки")


# ------------------------------------------------------------------ ОКНА

func _window_click() -> String:
	var size: Vector2 = get_viewport().get_visible_rect().size
	var at: Vector2 = Vector2(rng.randf_range(0.0, size.x), rng.randf_range(0.0, size.y))
	var button: int = MOUSE_BUTTON_LEFT if rng.randf() < 0.8 else MOUSE_BUTTON_RIGHT
	# Половина щелчков — точно по живой кнопке: наугад в мелкую кнопку почти не попасть.
	var buttons: Array = _live_buttons()
	var name: String = ""
	if not buttons.is_empty() and rng.randf() < 0.5:
		var b: BaseButton = buttons[rng.randi_range(0, buttons.size() - 1)]
		at = b.get_global_rect().get_center()
		name = String(b.get("text")) if b is Button else ""
	if _leads_away(at):
		return _did("мимо кнопки выхода")
	var mv: InputEventMouseMotion = InputEventMouseMotion.new()
	mv.position = at
	mv.global_position = at
	get_viewport().push_input(mv, true)
	for pressed in [true, false]:
		var ev: InputEventMouseButton = InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.position = at
		ev.global_position = at
		ev.shift_pressed = rng.randf() < 0.15
		if UI.touch_on:
			ev.device = InputEvent.DEVICE_ID_EMULATION
		get_viewport().push_input(ev, true)
		await get_tree().process_frame
	return _did("щелчок %s «%s» %s" % [str(at.round()), name, _windows()], "щелчок в окне")


func _live_buttons() -> Array:
	var out: Array = []
	for b in UI.find_children("*", "BaseButton", true, false):
		if (b as BaseButton).is_visible_in_tree() and not (b as BaseButton).disabled:
			out.append(b)
	return out


## Кнопки, которые уводят из сцены: в меню, выйти, начать главу сначала.
func _leads_away(at: Vector2) -> bool:
	var p: PauseMenu = UI.pause
	for b in [p.exit_button, p.quit_button, p.confirm_exit_button, p.restart_button, p.editor_button, p.play_map_button]:
		if b != null and (b as Control).is_visible_in_tree() and (b as Control).get_global_rect().has_point(at):
			return true
	return false


func _windows() -> String:
	var out: Array = []
	for pair in [["рюкзак", UI.panel], ["журнал", UI.journal], ["пауза", UI.pause], ["склад", UI.storage],
			["нейрон", UI.neuron], ["экран", UI.screen], ["пульт", UI.clockwork], ["образец", UI.sample],
			["чат", UI.chat], ["телескоп", UI.telescope], ["схемы", UI.schemes]]:
		if pair[1] != null and bool(pair[1].get("visible")):   # телескоп — слой, не CanvasItem
			out.append(pair[0])
	return "+".join(out) if not out.is_empty() else "без окон"


func _save_and_load() -> String:
	# Шкатулка теней открывается сама, когда рюкзак меняется: пусть откроется до слепка, а не после загрузки.
	player.inv.changed.emit()
	var before: Dictionary = _belongings()
	var whole: Dictionary = Save.gather()
	if not Save.save_game(SLOT):
		return _did("не сохранилось: %s" % Save.last_error, "не сохранилось")
	if rng.randf() < 0.5:
		var loaded: bool = Save.load_game(SLOT)
		var after: Dictionary = _belongings()
		if loaded:
			var lost: Array = []
			_differs("", whole, Save.gather(), lost)
			if not lost.is_empty():
				_mark("сохранение цело", "%d мест, первое %s: было %s, стало %s; все: %s" % [lost.size(), lost[0][0], lost[0][1],
						lost[0][2], ", ".join(PackedStringArray(lost.slice(0, 12).map(func(place: Array) -> String: return place[0])))])
		if loaded and after != before:
			for key in before:
				if after.get(key) != before[key]:
					_mark("сохранение цело", "%s: было %s, стало %s" % [key, str(before[key]), str(after.get(key))])
		await wait(0.2)
		if not loaded:
			_mark("рюкзак цел", "загрузка: %s" % Save.last_error)
		return _did("сохранить и загрузить")
	return _did("сохранить")


## Где два слепка мира (Save.gather) расходятся: [путь, было, стало]. Память лучей (beam_memory) не
## сверяем: защёлка прочтёт вход заново на первом такте (за ней следит logic_reload). Табличка
## рекорда канатки (rt) гаснет по настоящим часам — тоже мимо. Смотритель после загрузки начинает от своего
## поста: доля пути — мимо; нуль в счёте соседа (chronicle/base) — то же, что нет строки.
func _differs(path: String, a: Variant, b: Variant, out: Array) -> void:
	if out.size() >= 60:
		return
	if typeof(a) != typeof(b):
		out.append([path, str(a).left(200), str(b).left(200)])
	elif a is Dictionary:
		for k in a:
			if str(k) == "beam_memory" or (path == "/world/cable" and str(k) == "rt") \
					or (path.ends_with("KeeperPost") and str(k) == "progress") \
					or (path == "/game/chronicle/base" and int(a[k]) == int(b.get(k, 0))):
				continue
			if not b.has(k):
				out.append(["%s/%s" % [path, k], str(a[k]).left(200), "нет"])
			else:
				_differs("%s/%s" % [path, k], a[k], b[k], out)
		for k in b:
			if not a.has(k) and str(k) != "beam_memory":
				out.append(["%s/%s" % [path, k], "нет", str(b[k]).left(200)])
	elif a is Array and a.size() == b.size():
		for i in a.size():
			var name: String = str(a[i].get("kind", "")) if a[i] is Dictionary else ""
			_differs("%s/%d%s" % [path, i, name], a[i], b[i], out)
	elif a is float:
		if absf(a - b) > 0.01:
			out.append([path, str(a), str(b)])
	elif var_to_bytes(a) != var_to_bytes(b):
		out.append([path, str(a).left(200), str(b).left(200)])


## Чего загрузка терять не должна: постройки, вещи в рюкзаке и в сундуках, рыбки, день.
func _belongings() -> Dictionary:
	var kinds: Dictionary = {}
	var stored: Dictionary = {}
	for c in World.machines:
		var m = World.machines[c]
		if not is_instance_valid(m):
			continue
		kinds[String(m.kind)] = int(kinds.get(String(m.kind), 0)) + 1
		if m is Chest:
			for s: ItemStack in (m as Chest).slots:
				if not s.is_empty():
					stored[s.id] = int(stored.get(s.id, 0)) + s.count
	var bag: Dictionary = {}
	for s: ItemStack in player.inv.slots:
		if not s.is_empty():
			bag[s.id] = int(bag.get(s.id, 0)) + s.count
	for d: Dictionary in [kinds, stored, bag]:
		d.sort()
	return {"постройки": kinds, "сундуки": stored, "рюкзак": bag, "рыбки": Game.wallet(), "день": Game.day_number}


# ------------------------------------------------------------------ ПРОВЕРКИ

func _mark(label: String, why: String) -> void:
	if bad.has(label):
		return
	bad[label] = why
	print("  !! %s: %s; окна: %s" % [label, why, _windows()])
	for line in trail:
		print("     ", line)


func _look_around() -> void:
	if get_tree().paused and not UI.pause.visible:
		_mark("пауза без окна", "мир стоит")
		get_tree().paused = false
	if not player.global_position.is_finite():
		_mark("котик на месте", str(player.global_position))
	for s in player.inv.slots:
		if s.id != IDs.I.NONE and (s.count <= 0 or s.count > DB.item_max_stack(s.id)):
			_mark("рюкзак цел", "%s × %d" % [DB.item_name(s.id), s.count])


## Esc закрывает все окна, и после них котик слушается: идёт вправо по ровному полу.
func _can_play() -> void:
	release_all()
	release_keys()
	for i in 10:
		if not UI.blocking():
			break
		await _key(KEY_ESCAPE)
	if UI.blocking() or get_tree().paused:
		_mark("окно закрывается", "десять Esc не помогли")
		UI.pause.close()
		get_tree().paused = false
		return
	if not await wait_until(func() -> bool: return not player.dead, 20.0):
		_mark("котик идёт", "не возродился за 20 с")
		return
	_step_out()
	var base: int = stand_in_corridor(2)
	for x in range(World.beacon_cell.x + 1, World.beacon_cell.x + 14):
		for y in range(base - 4, base):
			remove_machine(Vector2i(x, y))
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, base, IDs.T.STEEL)
	player.invuln = maxf(player.invuln, 3.0)
	await wait(0.2)
	var x0: float = player.global_position.x
	hold(KEY_D)
	await wait(0.8)
	release(KEY_D)
	if absf(player.global_position.x - x0) < 16.0 and not player.dead:
		_mark("котик идёт", "за 0.8 с прошёл %.1f px, стоит в %s; %s" % [player.global_position.x - x0,
				str(player.global_position), _around()])
	player.invuln = 0.0
	await wait(0.1)


## Что вокруг котика: ряды клеток сверху вниз («█» — твёрдое, «м» — постройка) и его состояние.
func _around() -> String:
	var at: Vector2i = World.world_to_cell(player.global_position)
	var rows: Array = []
	for y in range(at.y - 3, at.y + 3):
		var row: String = ""
		for x in range(at.x - 4, at.x + 5):
			var c: Vector2i = Vector2i(x, y)
			row += "м" if World.machines.has(c) else ("█" if World.is_solid_cell(c) else "·")
		rows.append(row)
	var form: Array = []
	for check in ["is_mouse", "is_salamander", "is_penguin", "is_mole", "is_snail", "is_ball", "is_squirrel",
			"is_cow", "is_lizard", "is_goat", "is_murosaur"]:
		if player.has_method(check) and bool(player.call(check)):
			form.append(check)
	form.append("домик %s, гондола %d, спит %s, оглушён %.1f, усталость %.0f" % [str(player.house != null), player.riding,
			str(player.sleeping), player._stun, player.fatigue])
	return "скорость %s, тело %s %s, база %s, вокруг %s" % [str(player.vel), str(player.body), str(form),
			str(World.beacon_cell), " / ".join(rows)]

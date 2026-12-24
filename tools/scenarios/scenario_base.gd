class_name ScenarioBase
extends Node
## Базовый класс сценария: доступ к игроку, шву ввода, проверкам и ожиданиям.
##
## Наследник реализует run(): там сценарий жмёт клавиши через шов игрока
## (test_input) и смотрит, как на это отреагировала игра. Никаких прямых
## вызовов внутренних методов игрока — только управление, как у человека.
##
## Ожидания отсчитываются по игровому времени (сумма delta физических кадров,
## ScenarioRunner.sim_time): в headless частота кадров не гарантирована, а под
## нагрузкой физика отстаёт от часов стены — сценарий не должен от этого зависеть.

signal done

var runner: ScenarioRunner = null
var scene = null
var player: Player = null

var _keys: Dictionary = {}
var _mouse_buttons: Dictionary = {}
var _mouse: Vector2 = Vector2.ZERO


func setup(p_runner: ScenarioRunner, p_scene: Node) -> void:
	runner = p_runner
	scene = p_scene
	player = p_scene.get("player")


## Тело сценария. Наследник обязан закончить вызовом finish().
func run() -> void:
	pass


## Сценарий закончился — раннер переходит к следующему.
func finish() -> void:
	_clear_records()
	done.emit()


## Запись прогона для проверки: пишет в свою папку процесса. В user://playtest/ лежат настоящие
## записи — на этом компьютере играет ребёнок, и проверка оставляла там пустые карты пути.
func playtest_log() -> PlaytestLog:
	var log: PlaytestLog = PlaytestLog.new()
	log.dir = _records_dir()
	return log


func _records_dir() -> String:
	return "user://playtest_scenario~%d/" % OS.get_process_id()


func _clear_records() -> void:
	var dir: String = _records_dir()
	if not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + f)
	DirAccess.remove_absolute(dir)


# ------------------------------------------------------------------ ПРОВЕРКИ

## Записать результат проверки (тот же формат, что у тест-раннера).
func ok(label: String, cond: bool, extra: String = "") -> void:
	runner.ok(label, cond, extra)


## Подождать игровые секунды (часы раннера sim_time).
func wait(secs: float) -> void:
	await runner.wait(secs)


## Подождать, пока условие не станет истинным (или не выйдет игровое время).
## Под Engine.time_scale игровое время идёт быстрее — таймаут тоже в игровых секундах.
func wait_until(cond: Callable, timeout: float) -> bool:
	var t0: float = now()
	while now() - t0 < timeout:
		if cond.call():
			return true
		await wait(0.05)
	return bool(cond.call())


## Игровые часы, с — по физическим кадрам (игрок, фантомы).
## Замеры длительности в сценариях — по ним, а не по Time.get_ticks_msec().
func now() -> float:
	return runner.sim_time


## Игровые часы по кадрам отрисовки, с (машины, SceneTreeTimer, Game.game_time).
func now_proc() -> float:
	return runner.proc_time


# ------------------------------------------------------------------ ВВОД

## Зажать клавишу (через шов игрока).
func hold(code: int) -> void:
	_keys[code] = true
	_apply_input()


## Отпустить клавишу.
func release(code: int) -> void:
	_keys[code] = false
	_apply_input()


## Зажать несколько клавиш сразу.
func hold_all(codes: Array) -> void:
	for c in codes:
		_keys[int(c)] = true
	_apply_input()


## Отпустить все клавиши.
func release_all() -> void:
	_keys.clear()
	_apply_input()


## Навести «курсор» в мировую точку.
func aim(pos: Vector2) -> void:
	_mouse = pos
	_apply_input()


## Зажать кнопку мыши.
func press_mouse(btn: int) -> void:
	_mouse_buttons[btn] = true
	_apply_input()


## Отпустить кнопку мыши.
func release_mouse(btn: int) -> void:
	_mouse_buttons[btn] = false
	_apply_input()


## Полностью снять шов: игрок снова читает обычный Input.
func clear_input() -> void:
	_keys.clear()
	_mouse_buttons.clear()
	player.test_input = {}


func _apply_input() -> void:
	player.test_input = {
		"keys": _keys.duplicate(),
		"mouse": _mouse,
		"mouse_buttons": _mouse_buttons.duplicate(),
	}


# ------------------------------------------------------------------ МИР

## Расчистить коридор у базы (справа от релея) и поставить туда героя.
## Пол базы — ровная сталь, рядом нет ни стен, ни ям: сценарию не мешает рельеф.
## Возвращает ряд пола.
func stand_in_corridor(offset: int = 0) -> int:
	var bx: int = World.beacon_cell.x
	var base: int = World.beacon_cell.y + 1
	# Площадка базы выровнена на bx±17: пол там ровный, без ям и уступов.
	for x in range(bx + 1, bx + 18):
		World.set_tile(x, base - 1, IDs.T.AIR)
	var px: int = clampi(bx + 1 + offset, bx + 1, bx + 17)
	player.global_position = Vector2(float(px * World.TILE) + 8.0, float(base * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	return base


## Встать рядом с релей-ядром (радиус взаимодействия 56 px) и убрать
## постройки базы, которые мешают встать. Возвращает false, если не вышло.
func stand_next_to_beacon() -> bool:
	var bx: int = World.beacon_cell.x
	var base: int = World.beacon_cell.y + 1
	for dx in [1, -1, 2, -2, 3, -3]:
		var px: int = bx + int(dx)
		# Пол должен быть, иначе герой провалится.
		if not World.is_solid_cell(Vector2i(px, base)):
			continue
		# Убираем постройки базы над головой (панели, лампы) — сценарий не мешает.
		for y in range(base - 3, base):
			if World.get_tile_v(Vector2i(px, y)) != IDs.T.AIR:
				World.set_tile(px, y, IDs.T.AIR)
		player.global_position = Vector2(float(px * World.TILE) + 8.0, float(base * World.TILE) - 11.0)
		player.vel = Vector2.ZERO
		return true
	return false


## Поставить героя рядом с точкой, не засовывая его в стену.
func place_near(target: Vector2, offsets: Array) -> bool:
	for o in offsets:
		var p: Vector2 = target + Vector2(o)
		if not World.rect_solid(Rect2(p - Player.SIZE * 0.5, Player.SIZE)):
			player.global_position = p
			player.vel = Vector2.ZERO
			return true
	return false


## Найти тайл, который герой может выкопать: не твёрже 1.0, с дропом и в досягаемости.
## Сначала ищем тайлы в своём ряду (как «копнуть перед собой»), потом — под ногами.
func find_mineable() -> Vector2i:
	var pc: Vector2i = World.world_to_cell(player.global_position)
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: float = -1.0
	# Сначала ищем тайл в своём ряду (как «копнуть перед собой»), потом — под ногами.
	for band in [[0, -1, -2], [1, 2, 3, 4]]:
		for dy in band:
			for dx in range(-7, 8):
				var c: Vector2i = pc + Vector2i(dx, dy)
				var t: int = World.get_tile_v(c)
				if t == IDs.T.AIR:
					continue
				if DB.tile_hard(t) > 1.0:
					continue
				if DB.tile_drop(t) == IDs.I.NONE:
					continue
				var w: Vector2 = World.cell_to_world(c)
				var d: float = w.distance_to(player.global_position)
				if d > Player.REACH - 4.0:
					continue
				if d > best_d:
					best_d = d
					best = c
		if best.x >= 0:
			return best
	return best


## Создать фантома (штатным спавном директора угрозы) в нужной точке.
## Для роя создаётся вся стая, возвращается первый из неё.
func spawn_phantom_at(pos: Vector2, kind: String = "echo") -> Node:
	var made: Array = Threat.spawn_phantom(kind, pos)
	return made[0] if not made.is_empty() else null


## То же, но вся стая (рой) целиком.
func spawn_pack_at(pos: Vector2, kind: String = "swarm") -> Array:
	return Threat.spawn_phantom(kind, pos)


## Дождаться одного кадра.
func await_frame() -> void:
	await get_tree().process_frame


## Поставить героя в клетку, стоя на полу под ней.
func stand_at_cell(cell: Vector2i) -> void:
	player.global_position = Vector2(float(cell.x * World.TILE) + 8.0,
			float((cell.y + 1) * World.TILE) - 11.0)
	player.vel = Vector2.ZERO


## Найти тёмное место на поверхности: фантомы убегают из освещённых клеток,
## поэтому охотиться на героя можно только там, где темно.
func find_dark_spot(max_light: float = 0.45) -> Vector2i:
	for x in range(2, World.W - 2):
		var cell: Vector2i = Vector2i(x, World.surface[x] - 1)
		if World.is_solid_cell(cell):
			continue
		if not World.is_solid_cell(Vector2i(x, World.surface[x])):
			continue
		if World.light_at(cell) > max_light:
			continue
		return cell
	return Vector2i(-1, -1)


## Направление, в котором от героя видно (как видит фантом) и есть свободное место.
func clear_direction(dist: float) -> Vector2:
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var p: Vector2 = player.global_position + d * dist
		if World.is_solid_cell(World.world_to_cell(p)):
			continue
		if _los_clear(player.global_position, p):
			return d
	return Vector2(1, 0)


## То же, но строго: если ни в одну сторону не видно — ноль, а не «на всякий случай».
func clear_direction_strict(dist: float) -> Vector2:
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var p: Vector2 = player.global_position + d * dist
		if World.is_solid_cell(World.world_to_cell(p)):
			continue
		if _los_clear(player.global_position, p):
			return d
	return Vector2.ZERO


## Прямая видимость между точками — как у фантома.
func _los_clear(a: Vector2, b: Vector2) -> bool:
	var from: Vector2i = World.world_to_cell(a)
	var to: Vector2i = World.world_to_cell(b)
	var steps: int = maxi(absi(to.x - from.x), absi(to.y - from.y))
	if steps <= 0:
		return true
	for i in range(1, steps):
		var t: float = float(i) / float(steps)
		var cx: int = int(round(lerpf(float(from.x), float(to.x), t)))
		var cy: int = int(round(lerpf(float(from.y), float(to.y), t)))
		if World.is_solid_cell(Vector2i(cx, cy)):
			return false
	return true


# ------------------------------------------------------------------ ОБЩИЕ ПОМОЩНИКИ
# То, что раньше каждый сценарий держал своей копией: постройки, слоты, касания, мир.

## Есть ли в строках HUD такая, где встречается part.
func note_has(part: String) -> bool:
	for n in UI.hud.notes:
		if String(n.get("text", "")).contains(part):
			return true
	return false


## Строки ленты HUD по порядку: старая первой.
func note_texts() -> Array:
	var out: Array = []
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return out


## Влезает ли строка в ленту развёрнутой, без «…»: три ряда на ПК (основной кегль, до 620 px) и на
## телефоне (мелкий кегль, до HUD.TOP_NOTE_WIDE_MAX px; экран 1600 px при 250 % — 640 логических).
## Развёрнута в ленте всегда одна строка (HUD._note_featured), остальные — в один ряд: что постройка
## говорит по E длиннее трёх рядов, игрок до конца не прочтёт.
func fits_feed(text: String) -> bool:
	var hud: HUD = UI.hud
	var pc: int = hud._wrap_text(text, UI.FONT["body"], 620.0, HUD.NOTE_ROWS_FULL + 1).size()
	var phone: int = hud._wrap_text(text, UI.FONT["small"], minf(640.0 * HUD.TOP_NOTE_WIDE, HUD.TOP_NOTE_WIDE_MAX), 4).size()
	return pc <= HUD.NOTE_ROWS_FULL and phone <= 3


## Поставить постройку kind в клетку c носиком d: клетка очищается, что стояло — снимается.
func put_machine(kind: String, c: Vector2i, d: int) -> MachineBase:
	if World.machines.has(c):
		remove_machine(c)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	if not MachineBase.place_machine(kind, c):
		ok("поставлено: %s в %s" % [kind, c], false)
		return null
	var m: MachineBase = World.machines[c]
	m.dir = d
	m._on_turned()
	return m


## Снять постройку из клетки c сразу: без разбора, предметы не возвращаются.
func remove_machine(c: Vector2i) -> void:
	var m = World.machines.get(c)
	if m == null or not is_instance_valid(m):
		return
	World.machines.erase(c)
	if m.get_parent() != null:
		m.get_parent().remove_child(m)
	m.queue_free()
	World.beams.note_machines()


## Снять постройку m сразу. destroy() только ставит queue_free — до конца кадра
## клетка ещё занята, и следующий луч упирается в «снятое» зеркало.
func drop_machine(m) -> void:
	if m == null or not is_instance_valid(m):
		return
	if World.machines.get(m.cell) == m:
		World.machines.erase(m.cell)
	if World.beams != null:
		World.beams.note_machines()
	m.queue_free()


## Горелка в клетке cell: носиком dir, с топливом fuel (2 шт.).
func put_burner(cell: Vector2i, fuel: int, dir: int) -> Burner:
	if not MachineBase.place_machine("Burner", cell):
		return null
	var b: Burner = World.machines.get(cell) as Burner
	if b == null:
		return null
	while b.dir != dir:
		b.turn()
	b.add_fuel(fuel, 2)
	return b


## Воздух в прямоугольнике клеток между a и b включительно.
func clear_cells(a: Vector2i, b: Vector2i) -> void:
	for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
		for y in range(mini(a.y, b.y), maxi(a.y, b.y) + 1):
			if World.in_bounds(x, y):
				World.set_tile(x, y, IDs.T.AIR)


## Воздух в коробке w × h клеток от угла origin.
func clear_box(origin: Vector2i, w: int, h: int) -> void:
	for x in range(origin.x, origin.x + w):
		for y in range(origin.y, origin.y + h):
			if World.in_bounds(x, y):
				World.set_tile(x, y, IDs.T.AIR)


## Луч цвета color идёт по клеткам origin + step·k для всех k от a до b.
func beam_lane(origin: Vector2i, step: Vector2i, a: int, b: int, color: int) -> bool:
	for k in range(a, b + 1):
		if World.beams.color_at(origin + step * k) != color:
			return false
	return true


## Цвета луча на n клетках от origin по step — строкой, для сообщения проверки.
func beam_dump(origin: Vector2i, step: Vector2i, n: int) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for k in range(1, n + 1):
		parts.append(str(World.beams.color_at(origin + step * k)))
	return " ".join(parts)


## Настоящее событие клавиши — так UI и панель инвентаря её слышат.
func key_event(code: int) -> void:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)


## Отпустить клавиши, что нажал и не отпустил сценарий до этого (key_event только нажимает): для Input
## они зажаты до конца прогона.
func release_keys() -> void:
	for code in range(KEY_SPACE, KEY_ASCIITILDE + 1) + range(KEY_ESCAPE, KEY_F35 + 1):
		if not Input.is_key_pressed(code) and not Input.is_physical_key_pressed(code):
			continue
		var ev: InputEventKey = InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		Input.parse_input_event(ev)
	Input.flush_buffered_events()


## Касание экрана: палец index в точке pos холста.
func touch_event(index: int, pos: Vector2, pressed: bool) -> void:
	var e: InputEventScreenTouch = InputEventScreenTouch.new()
	e.index = index
	e.position = get_viewport().get_final_transform() * pos
	e.pressed = pressed
	Input.parse_input_event(e)


## Взять в руку пустой слот хотбара, если такой есть.
func select_empty_slot() -> void:
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].is_empty():
			player.inv.selected = i
			return


## Убрать растения вокруг точки мира: взмах лапой по растению рубит его, а не то, что за ним.
func clear_plants(at: Vector2, radius: float = World.PLANT_HIT_REACH + 32.0) -> void:
	for p in World.plants:
		if is_instance_valid(p) and absf((p as Plant).global_position.x - at.x) <= radius:
			(p as Plant).alive = false


## Пустой слот хотбара (рука должна быть пустой — иначе E грузит, а не разбирает).
## Все заняты — освобождает последний.
func empty_slot() -> int:
	for i in 10:
		if player.inv.get_slot(i).is_empty():
			return i
	player.inv.slots[9] = ItemStack.new()
	return 9


## Слот инвентаря, где лежит предмет id; нет такого — −1.
func slot_of(id: int) -> int:
	for i in player.inv.slots.size():
		var st: ItemStack = player.inv.slots[i]
		if not st.is_empty() and st.id == id:
			return i
	return -1


## Сколько предмета id в сундуке ch.
func chest_count(ch: Chest, id: int) -> int:
	var n: int = 0
	for s in ch.slots:
		if not s.is_empty() and s.id == id:
			n += s.count
	return n


## Сид мира для проверки: у применённого файла мира свой сид (world.seed) — по нему, как живой
## сервер без флага --seed: автор подобрал его под свои постройки. Иначе — fallback (сид прогона).
func pack_seed(fallback: int) -> int:
	if WorldPack.active() and WorldPack.world_seed() >= 0:
		return WorldPack.world_seed()
	return fallback


## Мир заново по сиду s, без сброса забега.
func regen_world(s: int) -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.generate(s)
	Game.tasks_total = World.terminals.size()


## Сколько соседних сидов пробует hidden_village_seed.
const VILLAGE_SEED_TRIES: int = 8


## Сид мира луга, где спрятанный Мурград встаёт и на острове в небе, и в пещере: from, а если
## нет — ближайший следующий. Острову или пещере бывает негде встать — тогда деревня по
## задумке проще (небо → глубина → трава, docs/hidden_village.md): на сиде 9001 пещере мешают
## руины и вентиляции на всех местах-кандидатах (так — около 6 % миров луга). Сценарии деревни
## проверяют оба места на одном мире; ни на одном из соседних места нет — сид from, и проверки
## скажут об этом. Мир после вызова — от последней пробы: сценарий строит свой.
func hidden_village_seed(from: int) -> int:
	var force0: int = World.village_force
	var biome0: String = World.biome
	var found: int = from
	for k in VILLAGE_SEED_TRIES:
		var fits: bool = true
		for mode in [World.V_SKY, World.V_DEEP]:
			World.village_force = mode
			World.biome = Biomes.MEADOW
			regen_world(from + k)
			fits = fits and World.village_mode == mode
		if fits:
			found = from + k
			break
	World.village_force = force0
	World.biome = biome0
	return found


## Другой мир: биом b по сиду s, забег с нуля, герой — на месте высадки.
func make_biome(b: String, s: int) -> void:
	World.biome = b
	regen_world(s)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


## Поставить героя вплотную к клетке cell: пол под ним — сталь, место над полом — воздух.
func stand_beside(cell: Vector2i) -> bool:
	var base: int = cell.y + 1
	for dx in [1, -1, 2, -2, 0]:
		var px: int = cell.x + int(dx)
		if not World.is_solid_cell(Vector2i(px, base)):
			World.set_tile(px, base, IDs.T.STEEL)
		for y in range(base - 3, base):
			if World.get_tile_v(Vector2i(px, y)) != IDs.T.AIR and Vector2i(px, y) != cell:
				World.set_tile(px, y, IDs.T.AIR)
		player.global_position = Vector2(float(px * World.TILE) + 8.0, float(base * World.TILE) - 11.0)
		player.vel = Vector2.ZERO
		return true
	return false


# ------------------------------------------------------------------ ПЕРЕВОД

## Есть ли в тексте кириллица: проверки перевода «русских надписей нет».
func has_cyrillic(text: String) -> bool:
	for i in text.length():
		var code: int = text.unicode_at(i)
		if code >= 0x0400 and code <= 0x04FF:
			return true
	return false


## Во сколько строк встанет текст в колонку ширины width.
func text_lines(font: Font, text: String, width: float, size: int) -> int:
	return maxi(1, int(round(font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, size).y / font.get_height(size))))

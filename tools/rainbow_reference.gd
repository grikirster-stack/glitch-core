extends "res://tools/rest_reference.gd"
## Эталон ADR-037: Радужное ядро. Комнаты и котик — как в tools/rest_reference.gd, но среди них стоят
## ядра под лучами горелок, дуг то не хватает, то горят все, а отсчёт сигнала идёт в несколько раз
## быстрее. Котик зажигает дуги, запускает сигнал, забирает и переставляет ядра, гибнет и просыпается
## у ядра, а радужный кот вылетает, гоняет теней, возвращается и пьёт свет.
## В engine/target/rainbow.bin — файлы, ввод и что вышло после каждого кадра. То же самое повторяет
## engine/examples/verify_rainbow.rs.
##
##     python3 -B tools/ci_tool.py res://tools/rainbow_reference.gd --quit-after 2

const RAINBOW_OUTPUT := "res://engine/target/rainbow.bin"
## Что игра говорит о ядре. Номер — бит в `_sparkled` и в `sparkled` из verify_play.rs.
const SPARKS: Array[String] = ["зажглась (", "ЯДРО ЗАПУЩЕНО", "Сигнал: осталось", "СИГНАЛ", "Радужный кот вышел", "Кот в ядре",
	"Кот заряжен", " из 6. Дальше ", "Отсчёт уже идёт"]
const SIDES: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]


class Stage:
	extends Node2D
	var world_fx: Node2D


## Сколько ещё кадров держать E у ядра и сколько секунд ещё звать теней.
var _press := 0
var _calls := 0


func _run() -> void:
	_seconds = 16
	_prepare()
	_use_our_steps()
	_game.fatigue_in_scenario = true
	_main = load("res://scripts/main.gd").new()
	_main.end_screen = load("res://scripts/ui/end_screen.gd").new()
	_fx = load("res://scripts/ui/world_fx.gd").new()
	current_scene.set_script(Stage)
	current_scene.world_fx = _fx
	_game.connect("notification", _hear)
	_play_rooms(RAINBOW_OUTPUT, "Радужное ядро")
	current_scene.world_fx = null   # перед выходом тени рисуются ещё раз
	_fx.free()
	_main.end_screen.free()
	_main.free()


## Сколько длится кадр, кот и ядро спрашивают у движка, а он здесь стоит.
func _use_our_steps() -> void:
	for path: String in ["res://scripts/entities/rainbow_cat.gd", "res://scripts/machines/rainbow_core.gd"]:
		var script: GDScript = load(path)
		script.source_code = script.source_code.replace("get_physics_process_delta_time()", "(1.0 / 60.0)") \
				.replace("get_process_delta_time()", "(1.0 / 60.0)")
		if script.reload() != OK:
			printerr("Не собрался ", path)
			quit(1)


func _hear(text: String, color: Color) -> void:
	super(text, color)
	for i in SPARKS.size():
		if text.contains(SPARKS[i]):
			_sparkled |= 1 << i


func _open(file: PackedByteArray) -> bool:
	_fx.cat_trail_clear()
	return super(file)


# ------------------------------------------------------------------ КОМНАТА

func _build_room(seed_value: int, biome: String, _garden: bool) -> PackedByteArray:
	super(seed_value, biome, false)
	var dusk: float = Balance.NIGHT_START
	_game.time_of_day = [0.3, dusk - 0.004, dusk - 0.001, dusk + 0.02][_rng.randi_range(0, 3)]
	_game.core_arcs = [0, 0x1F, 0x3F, 0x3F][_rng.randi_range(0, 3)]
	_game.relay_speed = _rng.randf_range(6.0, 14.0)
	_game.relay_active = _rng.randi_range(0, 2) == 0
	_game.relay_timer = _rng.randf_range(5.0, 90.0) if _game.relay_active else 0.0
	_game.signal_sends = _rng.randi_range(0, 2)
	_game.signal_sent = _game.signal_sends > 0
	_game.objective_stage = 6   # цели свободной игры в ядро ещё не перенесены, и говорить о них незачем
	for i in 2:
		_hero.inv.slots[_rng.randi_range(0, _hero.inv.hotbar_size - 1)] = ItemStack.new(IDs.I.RAINBOW_CORE, 2)
	_calls = _rng.randi_range(4, 24)
	_press = 0
	return _save.encode(_save.gather())


## Ядра на полу под горелками: в одно светит одна, в другое — сразу две или три разного цвета.
func _furnish(room: Rect2i, circuit: int) -> void:
	super(room, circuit / 5)
	for i in 4:
		var core := _inside(room)
		while not _world.is_solid_cell(core + Vector2i.DOWN) and core.y < room.end.y - 1:
			core.y += 1
		_build("RainbowCore", core)
		var sides := SIDES.slice(0, 3)   # снизу — пол
		for side in _rng.randi_range(1, 3):
			_shine(core, sides.pop_at(_rng.randi_range(0, sides.size() - 1)), room)


## Горелка в нескольких клетках от ядра, которая светит точно в него.
func _shine(core: Vector2i, side: Vector2i, room: Rect2i) -> void:
	var far := _rng.randi_range(2, 4)
	for step in range(1, far + 1):
		var c := core - side * step
		if not room.has_point(c) or _world.machines.has(c):
			return
	for step in range(1, far + 1):
		_world.set_tile(core.x - side.x * step, core.y - side.y * step, IDs.T.AIR)
	_machines.place_machine("Burner", core - side * far)
	var burner: Node = _world.machines[core - side * far]
	burner.dir = SIDES.find(side)
	burner.add_fuel(FUEL[_rng.randi_range(0, 2)], _rng.randi_range(4, 12))
	burner.enabled = _rng.randi_range(0, 3) > 0


# ------------------------------------------------------------------ ИГРА

## Теней зовут, пока хватает терпения: потом кот скучает и возвращается. Сытым и старым он становится
## сразу, а дуги гаснут и загораются по случаю: иначе всё это в комнату не уместилось бы.
func _call_shades() -> Array:
	_calls -= 1
	var cats := get_nodes_in_group("rainbow_cat")
	match _rng.randi_range(0, 9):
		0, 1, 2:
			var at := _by_core()
			if at.is_finite() and not _hero.dead:
				_hero.global_position = at
				_hero.vel = Vector2.ZERO
				return ["stand", at]
		3, 4:
			if _game.cat_state == _game.CatState.RECHARGE:
				_game.cat_charge = Balance.CAT_RECHARGE - _rng.randf_range(0.0, 0.5)
				return ["charge", _game.cat_charge]
			if not cats.is_empty():
				cats[0].age = Balance.CAT_TIME - _rng.randf_range(0.0, 2.0)
				cats[0].tail_phase = cats[0].age
				return ["age", cats[0].age]
		5, 6 when _press <= 0:
			_game.core_arcs = [0, 0, 0x1F, 0x3F, 0x3F][_rng.randi_range(0, 4)]
			return ["arcs", _game.core_arcs]
	if _calls < 0 or get_nodes_in_group("phantom").size() > 5:
		return []
	return _beckon(Vector2i(20, 9))


## Место у ядра, где котик не застрянет. INF — ядра нет или рядом тесно.
func _by_core() -> Vector2:
	if not _game.core_placed():
		return Vector2.INF
	for attempt in 20:
		var at: Vector2 = _world.cell_to_world(_game.core_cell) + Vector2(_rng.randf_range(-50.0, 50.0), _rng.randf_range(-40.0, 20.0))
		if not _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
			return at
	return Vector2.INF


## У ядра котик то нажимает E, то держит её, пока сигнал не пойдёт, и дольше.
func _decide() -> void:
	super()
	_press -= 1
	# Чуть ближе, чем достаёт E: дальше она открыла бы соседнюю постройку.
	if not _game.core_placed() or _world.cell_to_world(_game.core_cell).distance_to(_hero.global_position) > 48.0:
		return
	if _press < -20 and _rng.randi_range(0, 12) == 0:
		_press = [3, 40, 200, 200, 400][_rng.randi_range(0, 4)]
	if _press <= 0:
		return
	for key: Key in KEYS + [KEY_X]:
		_held[key] = false
	_buttons[MOUSE_BUTTON_LEFT] = false
	_buttons[MOUSE_BUTTON_RIGHT] = false
	_held[KEY_E] = true
	_aim = _world.cell_to_world(_game.core_cell)
	_hero.test_input["mouse"] = _aim


func _frame() -> void:
	super()
	_fx._advance_cat(FRAME)
	_fx._sync_column()

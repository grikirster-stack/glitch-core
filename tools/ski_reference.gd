extends "res://tools/rest_reference.gd"
## Эталон ADR-037: санки, лыжи и сноуборд. В каждом крае — комната с трассой: плато, спуск горкой или
## лесенкой, выкат, трамплин, пропасть и склон для посадки. Котик съезжает, толкается, тормозит,
## прыгает, меняет снаряжение на ходу и в полёте, садится мягко и разбивается, а табло помнит рекорды.
## В engine/target/ski.bin — файлы, ввод и что вышло после каждого кадра. То же самое повторяет
## engine/examples/verify_ski.rs.
##
##     python3 -B tools/ci_tool.py res://tools/ski_reference.gd --quit-after 2

const SKI_OUTPUT := "res://engine/target/ski.bin"
## Начало того, что игра говорит лыжнику, и место его числа в `_told`: их бывает несколько за кадр.
const CHEERS: Dictionary[String, int] = {
	"Мягкая посадка на склон с ": 1000,
	"Рекорд курорта: прыжок ": 100000,
	"Рекорд курорта: скорость ": 10000000,
}
const GEAR: Array[int] = [IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD, IDs.I.SKIS, IDs.I.SLED, IDs.I.SNOWBOARD, IDs.I.NONE, IDs.I.STONE]

## Куда по этой комнате едут: 1 — вправо.
var _way := 1
## С каких мест котик начинает: у края спуска и под потолком, откуда есть куда падать.
var _starts: Array[Vector2] = []
var _push := 0
var _push_left := 0


func _run() -> void:
	_prepare()
	_use_game_clock()
	_game.fatigue_in_scenario = true
	_main = load("res://scripts/main.gd").new()
	_main.end_screen = load("res://scripts/ui/end_screen.gd").new()
	_game.connect("notification", _hear)
	_play_rooms(SKI_OUTPUT, "Санки, лыжи и сноуборд")
	_main.end_screen.free()
	_main.free()


## Сколько прошло с рекорда, табло считает по часам процессора. Здесь — по часам мира, как в ядре.
func _use_game_clock() -> void:
	var script: GDScript = load("res://scripts/world/cableway.gd")
	_world.cableway.free()
	script.source_code = script.source_code.replace("Time.get_ticks_msec()", "int(Game.game_time * 1000.0)")
	if script.reload() != OK:
		printerr("Канатка не собралась")
		quit(1)
	_world.cableway = script.new()
	_world.add_child(_world.cableway)


## Часы встают на место после канатки, а ей они нужны раньше.
func _open(file: PackedByteArray) -> bool:
	_game.game_time = _save.decode(file)["game"]["game_time"]
	return super(file)


func _hear(text: String, color: Color) -> void:
	super(text, color)
	for start: String in CHEERS:
		if text.begins_with(start):
			_told += CHEERS[start] * text.to_int()


# ------------------------------------------------------------------ ТРАССА

func _build_room(seed_value: int, biome: String, _garden: bool) -> PackedByteArray:
	super(seed_value, biome, true)
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	for i in mini(GEAR.size(), _hero.inv.hotbar_size):
		if GEAR[i] != IDs.I.NONE:
			_hero.inv.slots[i] = ItemStack.new(GEAR[i], 1)
	return _save.encode(_save.gather())


func _plant_room(_room: Rect2i, _gap: int) -> void:
	pass


## Трасса слева направо или наоборот. Высоты столбцов копятся в `tops`, а форма верхней клетки — в `caps`.
func _furnish(room: Rect2i, _circuit: int) -> void:
	_way = [-1, 1][_rng.randi_range(0, 1)]
	var up: int = IDs.T.SNOW_RAMP_R if _way > 0 else IDs.T.SNOW_RAMP_L
	var down: int = IDs.T.SNOW_RAMP_L if _way > 0 else IDs.T.SNOW_RAMP_R
	var tops: Array[int] = []
	var caps: Array[int] = []
	var add := func(row: int, cap: int) -> void:
		tops.append(row)
		caps.append(cap)
	# Откуда начинают: столбец и ряд, над которым стоят или висят.
	var starts: Array[Vector2i] = []
	var high := room.position.y + 2
	var top := room.position.y + _rng.randi_range(3, 5)
	while tops.size() < room.size.x:
		for i in 3 if tops.is_empty() else _rng.randi_range(0, 2):
			add.call(top, IDs.T.SNOW)
		starts.append(Vector2i(tops.size() - 1, top))
		var stairs := _rng.randi_range(0, 2) == 0
		for i in _rng.randi_range(5, 8):
			if top >= room.end.y - 3:
				break
			if not stairs:
				add.call(top, down)
			else:
				# Лесенка: ступень в одну-три клетки, иногда с полублоком.
				for k in _rng.randi_range(1, 3):
					add.call(top, IDs.T.SNOW)
				if _rng.randi_range(0, 2) == 0:
					add.call(top, IDs.T.SNOW_HALF)
			if top > high + 7:
				# Пока котик падает из-под потолка, он пролетает вперёд пять клеток.
				starts.append(Vector2i(tops.size() - 6, high))
			top += 1
		for i in _rng.randi_range(1, 5):
			add.call(top, IDs.T.SNOW if i < 2 else [IDs.T.SNOW, IDs.T.SNOW, IDs.T.ICE, IDs.T.STONE][_rng.randi_range(0, 3)])
		for i in _rng.randi_range(1, 3):
			top -= 1
			add.call(top, up)
		starts.append(Vector2i(tops.size() - 4, high))
		var pit := room.end.y - _rng.randi_range(1, 2)
		for i in _rng.randi_range(2, 5):
			add.call(pit, [IDs.T.SNOW, IDs.T.STONE, IDs.T.RUBBER][_rng.randi_range(0, 2)])
		top = maxi(high + 4, top + _rng.randi_range(-3, 2))
	for i in room.size.x:
		var x := room.position.x + i if _way > 0 else room.end.x - 1 - i
		for y in range(tops[i], room.end.y):
			_world.set_tile(x, y, caps[i] if y == tops[i] else IDs.T.SNOW)
	_starts = []
	for start: Vector2i in starts:
		var x := start.x if _way > 0 else room.size.x - 1 - start.x
		_starts.append(Vector2((room.position.x + x) * 16.0 + 8.0, start.y * 16.0 - 15.0))
	_pour(room)
	for i in 2:
		_build("Scoreboard", _inside(room))
	_world.spawn_point = _world.cell_to_world(_inside(room))


## Лужи на дне: в воде котик не едет, в лаве горит.
func _pour(room: Rect2i) -> void:
	for x in range(room.position.x + 1, room.end.x - 1):
		var c := Vector2i(x, room.end.y - 3)
		if _world.get_tile_v(c) == IDs.T.AIR and _rng.randi_range(0, 2) == 0:
			var liquid: int = IDs.T.LAVA if _rng.randi_range(0, 5) == 0 else IDs.T.WATER
			for y in range(c.y, room.end.y):
				if not _world.is_solid_cell(Vector2i(x, y)):
					_world.set_tile(x, y, liquid)


# ------------------------------------------------------------------ ИГРА

## Остановился — снова наверх или в воздух над трассой. Без снаряжения — к своему мешку.
func _call_shades() -> Array:
	if _hero.dead or not _hero.on_ground or absf(_hero.vel.x) > 60.0:
		return []
	var at := _starts[_rng.randi_range(0, _starts.size() - 1)]
	for e: Node2D in _save._item_nodes():
		if not e.bag.is_empty():
			at = e.global_position
	at += Vector2(_rng.randf_range(-6.0, 6.0), _rng.randf_range(-4.0, 4.0))
	if _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
		return []
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	_hero.hp = [1.0, _hero.max_hp()][_rng.randi_range(0, 1)]
	_push = _way
	_push_left = _rng.randi_range(40, 120)
	return ["stand", at]


## Сил то много, то на один ушиб. Уставать некогда.
func _spare() -> void:
	_hero.fatigue = 0.0
	if not _hero.dead and _rng.randi_range(0, 90) == 0:
		_hero.hp = [1.0, 20.0, _hero.max_hp(), _hero.max_hp()][_rng.randi_range(0, 3)]


func _let_go() -> void:
	pass


## Держит курс по трассе, порой толкается назад, тормозит, прыгает и меняет снаряжение.
func _decide() -> void:
	_push_left -= 1
	if _push_left <= 0:
		_push_left = _rng.randi_range(10, 90)
		_push = [_way, _way, _way, 0, -_way][_rng.randi_range(0, 4)]
		_held[KEY_SHIFT] = _rng.randi_range(0, 2) == 0
	_held[KEY_D] = _push > 0
	_held[KEY_A] = _push < 0
	_held[KEY_S] = _rng.randi_range(0, 200) == 0 or _held[KEY_S] and _rng.randi_range(0, 15) > 0
	_held[KEY_W] = _rng.randi_range(0, 200) == 0 or _held[KEY_W] and _rng.randi_range(0, 9) > 0
	_held[KEY_SPACE] = _rng.randi_range(0, 60) == 0 or _held[KEY_SPACE] and _rng.randi_range(0, 9) > 0
	if _rng.randi_range(0, 100) == 0:
		_hero.inv.selected = _rng.randi_range(0, mini(GEAR.size(), _hero.inv.hotbar_size) - 1)
	_aim = _hero.global_position
	_hero.test_input["mouse"] = _aim

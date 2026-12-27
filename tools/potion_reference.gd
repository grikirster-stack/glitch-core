extends "res://tools/ski_reference.gd"
## Эталон ADR-037: зелья котла (ADR-029). В каждом крае — комната, где любому зверю есть чем заняться:
## песок с костями, озеро лавы и пруд подо льдом, снежные горки, ели, норы в клетку высотой, стены с
## потолками и резина. Котик пьёт зелья одно за другим и вперемешку, а срок то и дело вот-вот выйдет:
## в норе, в лаве, под водой, в песке, на ели и на потолке.
## В engine/target/potion.bin — файлы, ввод и что вышло после каждого кадра. То же самое повторяет
## engine/examples/verify_potion.rs.
##
##     python3 -B tools/ci_tool.py res://tools/potion_reference.gd --quit-after 2

const POTION_OUTPUT := "res://engine/target/potion.bin"
## По номерам видов `PotionMix`, потом перо, санки и кирка.
const SHELF: Array[int] = [IDs.I.MOUSE_POTION, IDs.I.FIRE_POTION, IDs.I.ICE_POTION, IDs.I.MOUNTAIN_POTION, IDs.I.MUSHROOM_POTION,
	IDs.I.CITY_POTION, IDs.I.FOREST_POTION, IDs.I.SAND_POTION, IDs.I.FEATHER, IDs.I.SLED]
const DRINKS := 9
## Начало того, что игра говорит о зельях.
const BREWS: Array[String] = ["Ты мышка!", "Ты саламандра!", "Ты пингвин!", "Ты крот!", "Ты улитка!", "Ты мячик!", "Ты белка!",
	"Ты ящерица-песчанка!", "Зелье кончилось", "Зелья смешались", "Это зелье на тебе", "Здесь зелья не смешать", "Перо с зельем",
	"Крот почуял", "Белка заметила", "Ящерица почуяла"]
const ROCK: Array[int] = [IDs.T.STONE, IDs.T.DIRT, IDs.T.STONE, IDs.T.COAL_ORE, IDs.T.IRON_ORE, IDs.T.CRYSTAL_ORE, IDs.T.FOSSIL]

var Mix: GDScript
## Где какому зверю интересно: номер вида — точки мира.
var _haunts: Dictionary[int, Array] = {}
var _firs: Array[Vector2i] = []
var _sip := 0
var _pick := 0
var _carried := false
var _brews: Array[PackedFloat64Array] = []
var _words: Array[String] = []
var _heard: Array[String] = []


func _run() -> void:
	_prepare()
	_use_game_clock()
	Mix = load("res://scripts/entities/potion_mix.gd")
	_game.fatigue_in_scenario = true
	_main = load("res://scripts/main.gd").new()
	_main.end_screen = load("res://scripts/ui/end_screen.gd").new()
	_game.connect("notification", _hear)
	_seconds = 40
	_play_rooms(POTION_OUTPUT, "Зелья котла")
	_main.end_screen.free()
	_main.free()


func _hear(text: String, color: Color) -> void:
	super(text, color)
	for start: String in BREWS:
		if text.begins_with(start):
			_heard.append(text)


func _dress(number: int) -> Dictionary:
	# Котик у инструмента один на все комнаты, и чутьё прошлой он бы помнил.
	for field: String in ["_mole_sense_t", "_lz_sense_t", "_sq_sense_t", "roar_t"]:
		_hero.set(field, 0.0)
	for field: String in ["mole_found", "lizard_found", "squirrel_found"]:
		_hero.set(field, 0)
	_heard.clear()
	return super(number)


# ------------------------------------------------------------------ КОМНАТА

func _build_room(seed_value: int, biome: String, _garden: bool) -> PackedByteArray:
	super(seed_value, biome, true)
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	for i in mini(SHELF.size(), _hero.inv.hotbar_size):
		_hero.inv.slots[i] = ItemStack.new(SHELF[i], 1 if SHELF[i] == IDs.I.SLED else 10)
	return _save.encode(_save.gather())


## Участки слева направо, на каждом — своё.
func _furnish(room: Rect2i, _circuit: int) -> void:
	_haunts = {}
	_firs = []
	var plots: Array[Callable] = [_sand, _lava, _pond, _snow, _grove, _burrow, _towers, _grove, _rubber, _sand]
	var x := room.position.x
	while x < room.end.x:
		var plot := plots[_rng.randi_range(0, plots.size() - 1)]
		var wide := mini(_rng.randi_range(6, 10), room.end.x - x)
		plot.call(Rect2i(x, room.position.y, wide, room.size.y))
		x += wide
	for i in 7:
		var c := _inside(room)
		var tile: int = [IDs.T.STONE, IDs.T.GLASS, IDs.T.SAND, IDs.T.RUBBER, IDs.T.ICE][_rng.randi_range(0, 4)]
		for k in _rng.randi_range(2, 7):
			if room.has_point(c + Vector2i(k, 0)) and _world.get_tile(c.x + k, c.y) == IDs.T.AIR:
				_world.set_tile(c.x + k, c.y, tile)
	for i in 6:
		var c := _inside(room)
		while not _world.is_solid_cell(c + Vector2i.DOWN) and c.y < room.end.y - 1:
			c.y += 1
		if _world.get_tile_v(c) == IDs.T.AIR:
			_build("CatBed" if i < 4 else "Plate", c)
	_world.spawn_point = _world.cell_to_world(_inside(room))


func _column(x: int, top: int, bottom: int, tiles: Array[int]) -> void:
	for y in range(top, bottom):
		_world.set_tile(x, y, tiles[_rng.randi_range(0, tiles.size() - 1)])


func _haunt_at(kind: int, x: int, y: int) -> void:
	if not _haunts.has(kind):
		_haunts[kind] = []
	_haunts[kind].append(_world.cell_to_world(Vector2i(x, y)))


func _sand(plot: Rect2i) -> void:
	var dunes: Array[int] = [IDs.T.SAND, IDs.T.SAND, IDs.T.SAND, IDs.T.SANDSTONE, IDs.T.FOSSIL]
	var top := plot.end.y - _rng.randi_range(4, 8)
	for x in range(plot.position.x, plot.end.x):
		top = clampi(top + _rng.randi_range(-1, 1), plot.end.y - 9, plot.end.y - 3)
		_column(x, top, plot.end.y, dunes)
		_haunt_at(Mix.TREX, x, _rng.randi_range(top - 1, plot.end.y - 1))


func _lava(plot: Rect2i) -> void:
	_pool(plot, IDs.T.LAVA, Mix.FIRE)


func _pond(plot: Rect2i) -> void:
	var top := _pool(plot, IDs.T.WATER, Mix.ICE)
	if _rng.randi_range(0, 1) == 0:
		for x in range(plot.position.x + 1, plot.end.x - 2):
			_world.set_tile(x, top - 1, IDs.T.ICE)


## Озеро между каменными берегами. Возвращает его верхний ряд.
func _pool(plot: Rect2i, liquid: int, kind: int) -> int:
	var top := plot.end.y - _rng.randi_range(4, 7)
	for x in range(plot.position.x, plot.end.x):
		var is_bank := x == plot.position.x or x == plot.end.x - 1
		_column(x, top - 1 if is_bank else plot.end.y - 1, plot.end.y, ROCK)
		if not is_bank:
			for y in range(top, plot.end.y - 1):
				_world.set_tile(x, y, liquid)
			_haunt_at(kind, x, _rng.randi_range(top - 1, plot.end.y - 2))
	return top


func _snow(plot: Rect2i) -> void:
	var top := plot.end.y - _rng.randi_range(3, 7)
	for x in range(plot.position.x, plot.end.x):
		var step := _rng.randi_range(-1, 1)
		var cap: int = {-1: IDs.T.SNOW_RAMP_R, 0: IDs.T.SNOW, 1: IDs.T.SNOW_RAMP_L}[step]
		if step < 0:
			top -= 1
		_column(x, top, plot.end.y, [IDs.T.SNOW])
		_world.set_tile(x, top, cap)
		if step > 0:
			top += 1
		top = clampi(top, plot.end.y - 8, plot.end.y - 2)
		_haunt_at(Mix.ICE, x, top - 2)


## Ели, грибы и трава. Елям нужно шесть клеток вверх.
func _grove(plot: Rect2i) -> void:
	var top := plot.end.y - _rng.randi_range(3, 5)
	for x in range(plot.position.x, plot.end.x):
		_column(x, top + 1, plot.end.y, ROCK)
		_world.set_tile(x, top, IDs.T.GRASS)
	for x in range(plot.position.x + 2, plot.end.x, _rng.randi_range(3, 5)):
		_firs.append(Vector2i(x, top))
		for k in 3:
			_haunt_at(Mix.SQUIRREL, x, top - 1 - k * 2)


## Норы в клетку высотой: котику в них тесно, а мышке в самый раз.
func _burrow(plot: Rect2i) -> void:
	var top := plot.end.y - _rng.randi_range(5, 9)
	for x in range(plot.position.x, plot.end.x):
		_column(x, top, plot.end.y, ROCK)
	for y in range(top + 1, plot.end.y - 1, 2):
		for x in range(plot.position.x, plot.end.x):
			if _rng.randi_range(0, 8) > 0:
				_world.set_tile(x, y, IDs.T.AIR)
				_haunt_at(Mix.MOUSE, x, y)


## Стены с потолками: по ним ползёт улитка и о них бьётся мячик.
func _towers(plot: Rect2i) -> void:
	var floor_y := plot.end.y - 2
	for x in range(plot.position.x, plot.end.x):
		_column(x, floor_y, plot.end.y, ROCK)
	var wall := plot.position.x + _rng.randi_range(1, plot.size.x - 2)
	var roof := floor_y - _rng.randi_range(4, 9)
	_column(wall, roof, floor_y - _rng.randi_range(0, 2), ROCK)
	for x in range(plot.position.x, plot.end.x):
		_world.set_tile(x, roof, IDs.T.STONE)
		_haunt_at(Mix.SNAIL, x, _rng.randi_range(roof + 1, floor_y - 1))
		_haunt_at(Mix.BALL, x, roof + 2)


func _rubber(plot: Rect2i) -> void:
	var top := plot.end.y - _rng.randi_range(2, 4)
	var pad: int = [IDs.T.RUBBER, IDs.T.RUBBER, IDs.T.MUSH_CAP][_rng.randi_range(0, 2)]
	for x in range(plot.position.x, plot.end.x):
		_column(x, top, plot.end.y, [pad])
		_haunt_at(Mix.BALL, x, _rng.randi_range(plot.position.y + 2, top - 1))
	_column(plot.position.x, top - 3, top, [IDs.T.RUBBER])


func _plant_room(_room: Rect2i, _gap: int) -> void:
	for at: Vector2i in _firs:
		var kind: String = ["spruce", "spruce", "spruce", "spruce", "mushroom", "boletus"][_rng.randi_range(0, 5)]
		var born: float = -2.0 if _rng.randi_range(0, 5) > 0 else _game.game_time - _rng.randf_range(0.0, 260.0)
		_world.add_planted(kind, at.x, at.y, born, 0, NICKS[0])
	_game._ensure_flora()
	for i in _game.flora.size():
		_game.flora[i] = _rng.randi_range(0, _game.flora[i])


# ------------------------------------------------------------------ ИГРА

## Раз в секунду котика переносят туда, где его зверю интересно, срок подводят к концу или зовут тень.
func _call_shades() -> Array:
	_pick = _rng.randi_range(0, 1)
	_hero.mix_pick = _pick
	if _hero.dead or _hero.sleeping:
		return []
	# Принесли, куда хотели, — теперь самое время зелью кончиться.
	var choice := 1 if _carried and _rng.randi_range(0, 2) > 0 else _rng.randi_range(0, 11)
	_carried = false
	match choice:
		0:
			return _beckon(Vector2i(16, 8)) if get_nodes_in_group("phantom").size() < 3 else []
		1:
			if _hero.form_left() > 0.0:
				var left := _rng.randf_range(0.05, 3.2)
				_hero.set_form_left(left)
				return ["left", left]
		2, 3, 4, 5, 6, 7:
			var call := _carry()
			_carried = not call.is_empty()
			return call
	return []


func _carry() -> Array:
	var kind: int = _hero.body_kind()
	if _hero.mix_head != 0 and _rng.randi_range(0, 2) == 0:
		kind = _hero.mix_head
	var places: Array = _haunts.get(kind, [])
	if places.is_empty() or _rng.randi_range(0, 5) == 0:
		places = _haunts.values()[_rng.randi_range(0, _haunts.size() - 1)]
	var at: Vector2 = places[_rng.randi_range(0, places.size() - 1)]
	at += Vector2(_rng.randf_range(-7.0, 7.0), _rng.randf_range(-3.0, 3.0))
	var box := Rect2(at - _hero.body * 0.5, _hero.body)
	if _world.rect_solid_lizard(box) if _hero.is_lizard() else _world.rect_solid_hero(box):
		return []
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	return ["stand", at]


## Сил хватает почти всегда, а бодрости — нет: спит котик уже не зверем.
func _spare() -> void:
	if _hero.dead:
		return
	if _hero.hp < 40.0 and _rng.randi_range(0, 60) > 0:
		_hero.hp = _hero.max_hp()
	if not _hero.sleeping:
		_hero.fatigue = 99.99 if _rng.randi_range(0, 1500) == 0 else 0.0


## Правая кнопка здесь пьёт зелье, а с пустого места ей ничего и не поставить.
func _let_go() -> void:
	if _world.machines.has(_world.world_to_cell(_aim)):
		_buttons[MOUSE_BUTTON_RIGHT] = false


func _decide() -> void:
	_push_left -= 1
	if _push_left <= 0:
		_push_left = _rng.randi_range(6, 70)
		_push = [-1, 0, 1, -1, 1][_rng.randi_range(0, 4)]
		_held[KEY_SHIFT] = _rng.randi_range(0, 2) == 0
	_held[KEY_D] = _push > 0
	_held[KEY_A] = _push < 0
	_held[KEY_W] = _rng.randi_range(0, 70) == 0 or _held[KEY_W] and _rng.randi_range(0, 35) > 0
	_held[KEY_S] = _rng.randi_range(0, 90) == 0 or _held[KEY_S] and _rng.randi_range(0, 25) > 0
	_held[KEY_SPACE] = _rng.randi_range(0, 60) == 0 or _held[KEY_SPACE] and _rng.randi_range(0, 14) > 0
	_held[KEY_E] = false
	_held[KEY_X] = false
	_aim = _hero.global_position + Vector2(_rng.randf_range(-60.0, 60.0), _rng.randf_range(-40.0, 40.0))
	_buttons[MOUSE_BUTTON_LEFT] = _rng.randi_range(0, 120) == 0 or _buttons[MOUSE_BUTTON_LEFT] and _rng.randi_range(0, 30) > 0
	_sip -= 1
	if _sip < -10 and _rng.randi_range(0, 300 if _hero.transformed() else 12) == 0:
		_sip = _rng.randi_range(1, 8)
		_hero.inv.selected = _rng.randi_range(0, DRINKS - 1)
	elif _sip < -6 and _rng.randi_range(0, 200) == 0:
		_hero.inv.selected = SHELF.size() - 1   # санки: на них котик едет, а мышка нет
	_buttons[MOUSE_BUTTON_RIGHT] = _sip > 0
	_hero.test_input["mouse"] = _aim


# ------------------------------------------------------------------ ОТВЕТ

func _note_frame() -> void:
	var body: int = _hero.body_kind()
	var squirrel: bool = body == Mix.SQUIRREL
	var ball: bool = body == Mix.BALL
	var out := PackedFloat64Array([body, _hero.mix_head, _hero.form_left(), int(_hero._soft_fall), _hero._snail_wall,
			int(_hero._snail_ceil), _hero._ball_squash if ball else 0.0, _hero._ball_roll if ball else 0.0,
			int(ball and _hero._ball_drop), _fir(_hero._sq_trunk), _fir(_hero._sq_branch), _hero._sq_drop_t if squirrel else 0.0,
			int(body == Mix.TREX and _hero._lz_in), _hero.roar_t, int(_hero.unseen()), _hero._mole_sense_t, _hero.mole_found,
			_hero._lz_sense_t, _hero.lizard_found, _hero._sq_sense_t, _hero.squirrel_found])
	for plant: Node2D in _hero.squirrel_seen:
		out.append(plant.index)
	_brews.append(out)
	_words.append("\n".join(_heard))
	_heard.clear()


func _fir(tree: Node2D) -> int:
	return tree.index if tree != null else -1


func _noted() -> Dictionary:
	var out := {"mix_pick": _pick, "beasts": _brews.duplicate(), "brews": _words.duplicate()}
	_brews.clear()
	_words.clear()
	return out

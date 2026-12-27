extends "res://tools/phantom_reference.gd"
## Эталон ADR-037: ночные птицы и перо. В каждом крае котик то в поле, то у дома, то в пещере, стаи прилетают одна
## за другой, а вокруг него и вокруг птиц вырастают и рушатся стены. Он сбивает птиц когтями и звёздочками, ловит
## сачком, взмахивает пером и летает сам, а перо гаснет то у земли, то высоко в небе. Среди ночи наступает день, и
## стаи улетают.
## В engine/target/birds.bin — то же, что в phantom.bin, и после каждого кадра ещё птицы, перо и слова игры.
## То же самое повторяет engine/examples/verify_birds.rs.
##
##     python3 -B tools/ci_tool.py res://tools/birds_reference.gd --quit-after 2

const BIRDS_OUTPUT := "res://engine/target/birds.bin"
## Что в лапах: перо, сачок, звёздочки, пусто, санки и лыжи — с них котик тоже взлетает.
const HELD: Array[int] = [IDs.I.FEATHER, IDs.I.NET, IDs.I.NINJA_STAR, IDs.I.NONE, IDs.I.SLED, IDs.I.SKIS]
## Как называются в ядре слова игры о птицах и пере. Полная строка — раньше своего начала.
const WORDS: Array = [
	["Прилетели ночные птицы", "стая"], ["С птицы упало перо! Возьми", "перо, как"], ["С птицы упало перо!", "перо"],
	["С птицы упали элитры!", "элитры"], ["Ты птичка!", "взмах"], ["В птичьем альбоме новая птичка", "альбом"],
	["Пёрышко опустит мягко", "пёрышко"], ["Перо погасло", "погасло"], ["Дюжина перьев!", "дюжина"]]

var _notes: Array[String] = []
var _album: GDScript
## Сколько кадров котик ещё держит те же клавиши.
var _course := 0


func _run() -> void:
	_tame_scoreboard()
	_prepare()
	_album = load("res://scripts/core/bird_album.gd")
	_spend_nights(BIRDS_OUTPUT, "Ночные птицы", 17000)


func _hear(text: String, color: Color) -> void:
	super(text, color)
	if text.contains("Посмотрели и отпустили"):
		_notes.append("сачок, как" if text.contains("взмахни") else "сачок")
	for pair: Array in WORDS:
		if text.contains(pair[0]):
			_notes.append(pair[1])
			return


# ------------------------------------------------------------------ МИР

func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.voyage.reset()
	_threat.reset()
	_threat._rng.seed = _rng.randi()
	_game.day_number = 1 + number
	_game.time_of_day = _rng.randf_range(0.7, 0.8)
	_game.game_time = _rng.randf_range(300.0, 9000.0)
	_course = 0
	_hero.vel = Vector2.ZERO
	_hero.invuln = 0.0
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	for i in HELD.size():
		if HELD[i] != IDs.I.NONE:
			_hero.inv.slots[i] = ItemStack.new(HELD[i], [11, 1, 20, 0, 1, 1][i])
	if number % 3 == 2:
		_hero.inv.slots[_hero.inv.hotbar_size + 4] = ItemStack.new(IDs.I.ELYTRA, 1)   # про дюжину перьев ему не скажут
	_hero.inv.selected = 0
	_hero.global_position = _spot()
	# Записаться можно и птичкой, и на пёрышке.
	if number % 4 == 1:
		_hero.bird_begin(6.0)
	_hero.feather_fall = number % 4 == 3
	return _save.encode(_save.gather())


func _dress(number: int) -> Dictionary:
	_hero.quiet_finds = true   # «что это и зачем» клиент говорит сам, по `bag.seen`
	_album.forget()
	_album._load()
	_album._known = {}
	_notes.clear()
	return super(number)


## Где окажется котик: на земле, высоко над ней, у стены дома или в пещере.
func _spot() -> Vector2:
	var pick := _rng.randi_range(0, 7)
	if pick == 0:
		return _world.cell_to_world(_cave())
	if pick <= 2:
		var house: Node2D = _world.village_houses[_rng.randi_range(0, _world.village_houses.size() - 1)]
		var beside: Vector2 = house.door_pos() + Vector2(_rng.randf_range(-60.0, 60.0), -_rng.randf_range(0.0, 120.0))
		if _world.get_tile_v(_world.world_to_cell(beside)) == IDs.T.AIR:
			return beside
	while true:
		var x := _rng.randi_range(40, _world.W - 41)
		var c := Vector2i(x, _world.surface[x] - (1 if pick < 6 else _rng.randi_range(10, 40)))
		if c.y > 3 and _world.get_tile_v(c) == IDs.T.AIR and _world.get_tile(x, c.y - 1) == IDs.T.AIR:
			return _world.cell_to_world(c)
	return Vector2.ZERO


## Стены вокруг котика или птицы: кольцо из камня, иногда с проёмом.
func _wall(at: Vector2) -> Array:
	var middle: Vector2i = _world.world_to_cell(at)
	var r := _rng.randi_range(1, 4)
	var cells := PackedInt32Array()
	for y in range(middle.y - r, middle.y + r + 1):
		for x in range(middle.x - r, middle.x + r + 1):
			var c := Vector2i(x, y)
			var edge: bool = maxi(absi(x - middle.x), absi(y - middle.y)) == r
			if edge and _world.in_bounds(x, y) and _world.get_tile_v(c) == IDs.T.AIR and not _world.machines.has(c) \
					and _rng.randi_range(0, 24) > 0:
				_world.set_tile(x, y, IDs.T.STONE)
				cells.append_array([x, y])
	return ["fill", IDs.T.STONE, cells]


func _order() -> Array:
	var flock := get_nodes_in_group("bird")
	match _rng.randi_range(0, 39):
		0, 1, 2, 3, 4:
			if flock.size() < 3 and _game.is_night():
				var luck := _rng.randi()
				_game.spawn_bird_flock(luck)
				_notes.clear()   # о стае, которую позвал инструмент, спрашивать нечего
				return ["flock", luck]
		5:
			var at := _spot()
			_hero.global_position = at
			_hero.vel = Vector2.ZERO
			_hero._fall_from = INF
			return ["move", at]
		6:
			return _wall(_hero.global_position)
		7:
			if not flock.is_empty():
				return _wall(flock[_rng.randi_range(0, flock.size() - 1)].global_position)
		8, 9, 10:
			# Проём в стене рядом.
			for attempt in 60:
				var c: Vector2i = _world.world_to_cell(_hero.global_position) + Vector2i(_rng.randi_range(-5, 5), _rng.randi_range(-5, 5))
				if _world.in_bounds(c.x, c.y) and _world.get_tile_v(c) == IDs.T.STONE and not _world.is_protected(c):
					_world.set_tile(c.x, c.y, IDs.T.AIR)
					return ["tile", c.x, c.y, IDs.T.AIR]
		11, 12, 13:
			# Перо скоро погаснет: на земле, под потолком или высоко в небе.
			if _hero.is_bird():
				_hero.bird_t = minf(_hero.bird_t, _rng.randf_range(0.1, 2.0))
				return ["feather", _hero.bird_t]
		14:
			_game.time_of_day = 0.3 if _game.is_night() and _rng.randi_range(0, 1) == 0 else 0.72
			return ["clock", _game.time_of_day]
	return []


# ------------------------------------------------------------------ КОТИК

## Сил много: с любой высоты он только ушибётся.
func _spare() -> void:
	if _hero.hp < 500.0:
		_hero.hp = 1000.0


func _prey() -> Node2D:
	var best: Node2D = null
	var near := 88.0
	for b: Node2D in get_nodes_in_group("bird"):
		var away := b.global_position.distance_to(_hero.global_position)
		if away < near and not b.freed:
			near = away
			best = b
	return best


func _prowl() -> void:
	var prey := _prey()
	_course -= 1
	if _course <= 0:
		_course = _rng.randi_range(15, 90)
		var way := _rng.randi_range(-1, 1)
		_held[KEY_A] = way < 0
		_held[KEY_D] = way > 0
		_held[KEY_SHIFT] = _rng.randi_range(0, 2) == 0
		var climb := _rng.randi_range(0, 5)
		_held[KEY_W] = climb < 2
		_held[KEY_S] = climb == 2
		if _rng.randi_range(0, 2) == 0:
			_hero.inv.selected = _rng.randi_range(0, HELD.size() - 1)
	_held[KEY_SPACE] = _rng.randi_range(0, 50) == 0 or (_held[KEY_SPACE] and _rng.randi_range(0, 9) > 0)
	_aim = _hero.global_position + Vector2(_rng.randf_range(-40.0, 40.0), -70.0)
	if prey != null:
		_aim = prey.global_position + Vector2(_rng.randf_range(-20.0, 20.0), _rng.randf_range(-20.0, 20.0))
	_hero.test_input["mouse"] = _aim
	# Копать тут незачем: левая кнопка — для птиц.
	_buttons[MOUSE_BUTTON_LEFT] = prey != null and (_buttons[MOUSE_BUTTON_LEFT] or _rng.randi_range(0, 9) == 0)
	# Перо гаснет само, а кнопку котик держит и дольше. У двери или сундука правая кнопка — это E.
	var waves: bool = _rng.randi_range(0, 90) == 0 or (_buttons[MOUSE_BUTTON_RIGHT] and _rng.randi_range(0, 20) > 0)
	var free: bool = _hero.is_bird() or _hero.use_target(_aim, true).is_empty()
	_buttons[MOUSE_BUTTON_RIGHT] = waves and free and HELD[_hero.inv.selected] in [IDs.I.FEATHER, IDs.I.NINJA_STAR]


## Птицы, как `Bird::numbers` ядра, перо и то, что о них сказала игра.
func _extra() -> Array:
	var flock := get_nodes_in_group("bird")
	var birds := PackedFloat64Array([flock.size()])
	for b: Node2D in flock:
		var via: Vector2 = b._via if b._via.is_finite() else Vector2.ZERO
		birds.append_array([b.global_position.x, b.global_position.y, b.vel.x, b.vel.y, b.facing, b.state, b.flap, b.hp, b.hurt_t,
				int(b.freed), b._orbit_phase, b._reach, b._swoop_in, int(b._sees), int(b._waits), int(b._caged), via.x, via.y,
				b.rng.state & 0xFFFFFF])
	_notes.sort()
	var out: Array = [birds, _hero.bird_t, _hero.feather_fall, _hero.flying, _hero.facing, _hero.on_ground, _hero.climbing,
			_hero.ski_pose(), _hero.inv.count_of(IDs.I.FEATHER), _hero.inv.count_of(IDs.I.ELYTRA), _album.has(_world.biome),
			"; ".join(_notes)]
	_notes.clear()
	return out

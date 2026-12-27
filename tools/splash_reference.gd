extends "res://tools/ninja_reference.gd"
## Эталон ADR-037: «Плюх» (ADR-025, § 12). В каждом крае котик то и дело становится птичкой и роняет капли на жителей и
## горожан, ниндзя и теней, коровок, постройки, вещи, крыши, снежные горки и в воду. Тени-воровки от кляксы бросают
## рыбок, цветные лампы гаснут. Котиком он отмывает кляксы из ведра, а землю под ними перекапывают.
## В engine/target/splash.bin — то же, что в phantom.bin, и после каждого кадра ещё капли, кляксы и слова игры.
## То же самое повторяет engine/examples/verify_splash.rs.
##
##     python3 -B tools/ci_tool.py res://tools/splash_reference.gd --quit-after 2

const SPLASH_OUTPUT := "res://engine/target/splash.bin"
## Что в быстром ряду: перья, полные вёдра, пустое и пустая лапа.
const KIT: Array[int] = [IDs.I.FEATHER, IDs.I.BUCKET_WATER, IDs.I.BUCKET_WATER, IDs.I.BUCKET_WATER, IDs.I.BUCKET_WATER,
	IDs.I.BUCKET_WATER, IDs.I.BUCKET_WATER, IDs.I.BUCKET, IDs.I.NONE, IDs.I.NONE]
const PREY: Array[String] = ["village_cat", "city_cat", "ninja", "bird_splash_cow", "bird_splash_drop", "phantom"]
const LITTER: Array[int] = [IDs.I.LOG, IDs.I.STONE, IDs.I.APPLE, IDs.I.COAL]
## Как называются в ядре слова игры о «Плюхе».
const WORDS: Array = [["Вода смыла плюх", "смыла"], ["Плюхни на неё сверху", "плюхни"], ["Прогони её", "прогони"]]

var _notes: Array[String] = []
var _album: GDScript
## Над кем птичка вьётся и сколько кадров ещё.
var _mark: Node2D = null
var _chase := 0
## Сколько кадров ещё держать правую кнопку.
var _pour := 0


func _run() -> void:
	_tame_scoreboard()
	_prepare()
	_album = load("res://scripts/core/bird_album.gd")
	_spend_nights(SPLASH_OUTPUT, "«Плюх»", 23000)


func _hear(text: String, color: Color) -> void:
	super(text, color)
	for pair: Array in WORDS:
		if text.contains(pair[0]):
			_notes.append(pair[1])


func _dress(number: int) -> Dictionary:
	_hero.quiet_finds = true   # «что это и зачем» клиент говорит сам, по `bag.seen`
	_album.forget()
	_album._load()
	_album._known = {}
	_notes.clear()
	# Кляксам у Godot счёт общий на весь запуск, а в ядре — у каждого мира свой.
	var splash := _splash()
	if splash != null:
		var before: int = splash._pattern - splash.marks.size()
		for mark: RefCounted in splash.marks:
			mark.pattern -= before
		splash._pattern -= before
	return super(number)


# ------------------------------------------------------------------ МИР

func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	super(seed_value, biome, number)
	if number % 2 == 1:
		_game.time_of_day = 0.35   # днём по улицам гуляют горожане
	var left: int = _world.beacon_cell.x + 20
	for i in 5:
		var x := left + i * 14 + _rng.randi_range(0, 6)
		_bank(Vector2i(x, _top(x) - 1))
		_lantern(Vector2i(x + 5, _top(x + 5) - 1))
	for i in 8:
		var x := left + _rng.randi_range(0, 70)
		_items.drop(LITTER[i % LITTER.size()], _rng.randi_range(1, 5), _world.cell_to_world(Vector2i(x, _top(x) - 2)))
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	for i in KIT.size():
		if KIT[i] != IDs.I.NONE:
			_hero.inv.slots[i] = ItemStack.new(KIT[i], 9 if i == 0 else 1)
	_hero.hp = 1000.0
	_mark = null
	_chase = 0
	_pour = 0
	# Записаться можно и с кляксами: на лампе и на вещи.
	var splash: GDScript = load("res://scripts/entities/bird_splash.gd")
	for m: Node2D in _world.machines.values():
		if m.kind in ["SignalLamp", "Pail"] and _rng.randi_range(0, 2) == 0:
			splash.restore(m, Vector2(_rng.randf_range(-6.0, 6.0), _rng.randf_range(-6.0, 6.0)))
	for e: Node2D in _save._item_nodes():
		if _rng.randi_range(0, 2) == 0:
			splash.restore(e, Vector2(_rng.randf_range(-5.0, 5.0), _rng.randf_range(-5.0, 5.0)))
	return _save.encode(_save.gather())


## Огонёк светит в цветную лампу.
func _lantern(at: Vector2i) -> void:
	_build("Ember", at)
	_build("SignalLamp", at + Vector2i(2, 0))
	var ember: Node = _world.machines.get(at)
	if ember != null and ember.kind == "Ember":
		ember.dir = 0
		ember.color = 1 << _rng.randi_range(0, 2)
		ember.coal = 8
		ember.raid_stopped = false
	var lamp: Node = _world.machines.get(at + Vector2i(2, 0))
	if lamp != null:
		lamp.permanent = false


func _order() -> Array:
	match _rng.randi_range(0, 15):
		0, 1, 2, 3:
			return super()
		4, 5, 6:
			var full := func(m: Node2D) -> bool: return m.kind == "Pail" and m.owner_uid == 0 and m.fish > 0
			var pails: Array = _world.machines.values().filter(full)
			if not pails.is_empty() and get_nodes_in_group("phantom").size() < 6:
				return _lure(pails[_rng.randi_range(0, pails.size() - 1)].cell)
		7, 8, 9, 10:
			return _hover()
		11:
			var c: Vector2i = _world.world_to_cell(_hero.global_position) + Vector2i(_rng.randi_range(-6, 6), 0)
			var kind: int = [IDs.T.SNOW_RAMP_R, IDs.T.SNOW_RAMP_L, IDs.T.SNOW_HALF, IDs.T.SNOW][_rng.randi_range(0, 3)]
			return _fill(Rect2i(Vector2i(c.x, _top(c.x) - 1), Vector2i(_rng.randi_range(1, 4), 1)), kind)
		12:
			# Земля под кляксой меняется, и клякса с ней исчезает.
			var stains := _stains().filter(func(mark: RefCounted) -> bool: return not mark.attached and mark.tile.x >= 0)
			if not stains.is_empty():
				var c: Vector2i = stains[_rng.randi_range(0, stains.size() - 1)].tile
				return _fill(Rect2i(c, Vector2i.ONE), IDs.T.AIR if _rng.randi_range(0, 1) == 0 else IDs.T.WATER)
	return []


func _splash() -> Node2D:
	return get_first_node_in_group("bird_splash_fx")


func _stains() -> Array:
	return _splash().marks if _splash() != null else []


## Котик оказывается над тем, кого можно испачкать, или над крышей.
func _hover() -> Array:
	var at := Vector2.ZERO
	if _rng.randi_range(0, 3) == 0:
		var house: Node2D = _world.village_houses[_rng.randi_range(0, _world.village_houses.size() - 1)]
		at = house.door_pos() + Vector2(_rng.randf_range(-60.0, 60.0), -_rng.randf_range(100.0, 160.0))
		_mark = null
	else:
		_mark = _someone()
		if _mark == null:
			return []
		at = _mark.global_position + Vector2(_rng.randf_range(-40.0, 40.0), -_rng.randf_range(30.0, 100.0))
	var c: Vector2i = _world.world_to_cell(at)
	if not _world.in_bounds(c.x, c.y) or _world.get_tile_v(c) != IDs.T.AIR:
		return []
	_chase = 120
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	_hero._fall_from = INF
	return ["move", at]


func _someone() -> Node2D:
	var all: Array = get_nodes_in_group(PREY[_rng.randi_range(0, PREY.size() - 1)])
	if _rng.randi_range(0, 3) == 0:
		all = _world.machines.values()
	all = all.filter(func(node: Node2D) -> bool: return not node.is_queued_for_deletion())
	return null if all.is_empty() else all[_rng.randi_range(0, all.size() - 1)]


# ------------------------------------------------------------------ КОТИК

## Сил много: с любой высоты он только ушибётся.
func _spare() -> void:
	if _hero.hp < 500.0:
		_hero.hp = 1000.0


func _prowl() -> void:
	_held[KEY_SHIFT] = false
	_held[KEY_SPACE] = false
	# Q то нажимают, то держат дольше перезарядки: одно нажатие — одна капля.
	_held[KEY_Q] = _rng.randi_range(0, 9) == 0 or (_held[KEY_Q] and _rng.randi_range(0, 11) > 0)
	_buttons[MOUSE_BUTTON_LEFT] = false
	if _hero.is_bird():
		_stalk()
	else:
		_held[KEY_Q] = _held[KEY_Q] and _rng.randi_range(0, 30) > 0
		_tidy()


## Птичка держится над тем, кого выбрала, то выше, то ниже.
func _stalk() -> void:
	_chase -= 1
	if _chase <= 0 or not is_instance_valid(_mark) or _mark.is_queued_for_deletion():
		_chase = _rng.randi_range(40, 200)
		_mark = _someone() if _rng.randi_range(0, 2) > 0 else null
	var goal := _hero.global_position + Vector2(_rng.randf_range(-60.0, 60.0), _rng.randf_range(-20.0, 20.0))
	if _mark != null and _mark.global_position.distance_to(goal) < 900.0:
		goal = _mark.global_position + Vector2(0.0, -float(30 + _chase % 60))
	var gap := goal - _hero.global_position
	_held[KEY_A] = gap.x < -5.0
	_held[KEY_D] = gap.x > 5.0
	_held[KEY_W] = gap.y < -5.0
	_held[KEY_S] = gap.y > 5.0
	_aim = _hero.global_position + Vector2(20.0, -70.0)
	_hero.test_input["mouse"] = _aim
	_buttons[MOUSE_BUTTON_RIGHT] = _pour > 0 or _rng.randi_range(0, 60) == 0
	_pour -= 1


## Котик отмывает кляксы рядом, черпает воду и снова взмахивает пером.
func _tidy() -> void:
	if _rng.randi_range(0, 40) == 0:
		var way := _rng.randi_range(-1, 1)
		_held[KEY_A] = way < 0
		_held[KEY_D] = way > 0
	_held[KEY_W] = false
	_held[KEY_S] = false
	_pour -= 1
	if _pour > 0:
		return
	_buttons[MOUSE_BUTTON_RIGHT] = false
	if _pour > -4:
		return   # отпустил, чтобы нажать заново
	var near := _stains().filter(func(mark: RefCounted) -> bool:
		return mark.point().distance_to(_hero.global_position) < 100.0)
	var full := range(1, 7).filter(func(i: int) -> bool: return _hero.inv.slots[i].id == IDs.I.BUCKET_WATER)
	if not near.is_empty() and not full.is_empty() and _rng.randi_range(0, 2) > 0:
		_hero.inv.selected = full[0]
		_aim = near[_rng.randi_range(0, near.size() - 1)].point() - Vector2(0.0, 16.0 * _rng.randi_range(0, 1))
	elif _rng.randi_range(0, 200) == 0:
		_hero.inv.selected = 0
		_aim = _hero.global_position + Vector2(_rng.randf_range(-40.0, 40.0), -70.0)
	elif _rng.randi_range(0, 8) == 0:
		_hero.inv.selected = _rng.randi_range(1, 7)
		_aim = _hero.global_position + Vector2(_rng.randf_range(-60.0, 60.0), _rng.randf_range(-20.0, 50.0))
	else:
		return
	_hero.test_input["mouse"] = _aim
	# У двери или сундука правая кнопка — это E, а её здесь не жмут.
	_buttons[MOUSE_BUTTON_RIGHT] = _hero.use_target(_aim, true).is_empty()
	_pour = _rng.randi_range(2, 12)


## Капли и кляксы, как `GameWorld::splash_numbers` ядра, перезарядка птички и то, что сказала игра.
func _extra() -> Array:
	var numbers := PackedFloat64Array([0.0, 0.0])
	var splash := _splash()
	if splash != null:
		numbers = PackedFloat64Array([splash.drops.size(), splash.marks.size()])
		for drop: RefCounted in splash.drops:
			numbers.append_array([drop.at.x, drop.at.y, drop.velocity.x, drop.velocity.y, drop.age, drop.scan_left])
		for mark: RefCounted in splash.marks:
			var at: Vector2 = Vector2.ZERO if splash._mark_gone(mark) else mark.point()
			numbers.append_array([at.x, at.y, mark.angle, mark.size, mark.pattern, mark.age])
	_notes.sort()
	var out: Array = [numbers, _hero.bird_t, _hero._bird_splash_cd, _hero._bird_splash_tuck, _hero.facing,
			_hero.inv.count_of(IDs.I.BUCKET_WATER), "; ".join(_notes)]
	_notes.clear()
	return out

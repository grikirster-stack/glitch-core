extends "res://tools/flask_reference.gd"
## Эталон ADR-037: мячик, баскетбольный мяч, ворота, кольцо и соседи, которые с ними играют (ADR-022). В нечётных комнатах —
## стадион: ворота, кольца, плитки, резина, вода и лава, лучи сквозь ворота. Котик бросает мячики в цель и куда попало,
## пинает их на бегу, головой и лапой, набивает, забирает, крутит ворота и обнуляет счёт. В чётных — улица: мячик кладут у
## жителей и горожан, а они бегут к нему, пасуют котику и друг другу. Мячики лежат и на крышах домов.
## В engine/target/toy.bin — то же, что в flask.bin, и после каждого кадра ещё мячики, соседи и что сказано о голах. То же
## самое повторяет engine/examples/verify_toy.rs.
##
##     python3 -B tools/ci_tool.py res://tools/toy_reference.gd --quit-after 2

const TOY_OUTPUT := "res://engine/target/toy.bin"
## Начало того, что игра говорит о мячике.
const GOAL_WORDS: Array[String] = ["Гол!", "Попал!", "Мячик подлетел", "Счёт этих ворот", "Счёт этого кольца"]
const TOYS: Array[String] = ["Goal", "Hoop"]

var Toy: GDScript
## Мячики, которые уже летели к началу кадра: брошенные на нём двинутся со следующего.
var _flying_balls: Array = []
var _balls: Array[PackedFloat64Array] = []
var _folk: Array[PackedFloat64Array] = []
var _cheered: Array[String] = []
var _cheers: Array[String] = []
var _press := 0


func _run() -> void:
	_play_toys(TOY_OUTPUT, "Мячик, ворота и кольцо")


func _play_toys(output: String, title: String) -> void:
	_prepare()
	_use_game_clock()
	Mix = load("res://scripts/entities/potion_mix.gd")
	Flask = load("res://scripts/entities/water_flask.gd")
	Magic = load("res://scripts/entities/npc_spell.gd")
	Toy = load("res://scripts/entities/toy_ball.gd")
	_game.fatigue_in_scenario = true
	_main = load("res://scripts/main.gd").new()
	_main.end_screen = load("res://scripts/ui/end_screen.gd").new()
	_game.connect("notification", _hear)
	_seconds = 40
	_play_rooms(output, title)
	_main.end_screen.free()
	_main.free()


func _hear(text: String, color: Color) -> void:
	super(text, color)
	for start: String in GOAL_WORDS:
		if text.begins_with(start):
			_cheered.append(text)


func _dress(number: int) -> Dictionary:
	for ball: Node in _all_balls():
		ball.free()
	_cheered.clear()
	return super(number)


func _all_balls() -> Array:
	return get_nodes_in_group("toy_ball")


# ------------------------------------------------------------------ МИР

func _build_room(seed_value: int, biome: String, _garden: bool) -> PackedByteArray:
	super(seed_value, biome, true)
	var slots: Array = _hero.inv.slots
	for i in slots.size():
		slots[i] = ItemStack.new()
	var shelf: Array[int] = [IDs.I.BALL, IDs.I.BASKETBALL, IDs.I.BALL, IDs.I.BASKETBALL, FLASKS[_rng.randi_range(0, 7)],
		POTIONS[_rng.randi_range(0, 7)], POTIONS[0], IDs.I.APPLE]
	for i in shelf.size():
		slots[i] = ItemStack.new(shelf[i], 10)
	if _rng.randi_range(0, 1) == 0:
		# Рюкзак почти полон: мячик в нём то помещается, то нет.
		for i in range(shelf.size(), slots.size()):
			slots[i] = ItemStack.new(IDs.I.APPLE, 50)
	if _is_street():
		for cat: Node2D in _cats():
			_line_street(cat)
	return _save.encode(_save.gather())


## На улице соседа кое-где стоят плитка, ворота или кольцо: мячик в них соседи не трогают.
func _line_street(cat: Node2D) -> void:
	if _rng.randi_range(0, 3) > 0:
		return
	var c: Vector2i = _world.world_to_cell(cat.global_position + Vector2(_rng.randf_range(-120.0, 120.0), 4.0))
	if _stands(c) and not _world.machines.has(c):
		_build(["Plate", "Goal", "Hoop"][_rng.randi_range(0, 2)], c)


func _furnish(room: Rect2i, circuit: int) -> void:
	super(room, circuit)
	for i in 14:
		var c := _inside(room)
		while not _world.is_solid_cell(c + Vector2i.DOWN) and c.y < room.end.y - 1:
			c.y += 1
		if _world.get_tile_v(c) != IDs.T.AIR or _world.machines.has(c):
			continue
		_build(TOYS[i % 2], c)
		# Огонёк светит сквозь ворота, а за ними — лампа.
		for side: int in [-2, 2]:
			var beside := c + Vector2i(side, 0)
			if _world.get_tile_v(beside) == IDs.T.AIR and not _world.machines.has(beside):
				_build("Ember" if side < 0 else "SignalLamp", beside)
				if side < 0:
					_world.machines[beside].dir = 0
					_world.machines[beside].coal = 8


# ------------------------------------------------------------------ ИГРА

## Раз в секунду котика переносят к мячику, к воротам или к соседу, а в рюкзаке то густо, то пусто.
func _call_shades() -> Array:
	var call := super()
	if _rng.randi_range(0, 5) == 0:
		var slot := _rng.randi_range(0, 3)
		var stack := ItemStack.new([IDs.I.BALL, IDs.I.BASKETBALL][slot % 2], _rng.randi_range(1, 10))
		_hero.inv.slots[slot] = stack
		_acts.append(["bag", slot, stack.id, stack.count])
	return call


func _carry() -> Array:
	var spots: Array = _all_balls().map(func(ball: Node2D) -> Vector2: return ball.global_position)
	if _rng.randi_range(0, 2) > 0:
		spots = _toys().map(func(m: Node2D) -> Vector2: return m.global_position)
	if spots.is_empty() or _is_street() and _rng.randi_range(0, 2) > 0:
		return super()
	var at: Vector2 = spots[_rng.randi_range(0, spots.size() - 1)]
	at += Vector2(_rng.randf_range(-110.0, 110.0), _rng.randf_range(-70.0, -4.0))
	if _world.rect_solid_hero(Rect2(at - _hero.body * 0.5, _hero.body)):
		return []
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	return ["stand", at]


func _toys() -> Array:
	return _world.machines.values().filter(func(m: Node2D) -> bool: return TOYS.has(m.kind))


## Мячик в лапе бросают куда угодно, а крутить без него можно только то, что крутится.
func _let_go() -> void:
	var pointed: Node = _world.machines.get(_world.world_to_cell(_aim))
	if pointed != null and not pointed.can_turn:
		_buttons[MOUSE_BUTTON_RIGHT] = false


## Ближний к котику из этих узлов, не дальше стольких точек.
func _near(nodes: Array, reach: float) -> Node2D:
	var best: Node2D = null
	for node: Node2D in nodes:
		var away: float = node.global_position.distance_to(_hero.global_position)
		if away < reach:
			best = node
			reach = away
	return best


func _decide() -> void:
	super()
	_hero._void_e_prev = true   # E мимо всего открыла бы рюкзак
	if _sip < -4 and _rng.randi_range(0, 50) == 0:
		_sip = _rng.randi_range(1, 8)
	if _sip > 0 and _rng.randi_range(0, 3) > 0 and _hero.inv.selected > 3:
		_hero.inv.selected = _rng.randi_range(0, 3)
	_buttons[MOUSE_BUTTON_RIGHT] = _sip > 0
	var ball := _near(_all_balls(), 120.0)
	var toy := _near(_toys(), 260.0)
	_press -= 1
	match _rng.randi_range(0, 9):
		0, 1, 2, 3:
			if toy != null:
				# В кольцо целят в его середину и рядом, в ворота — в створ.
				var spot: Vector2 = toy.ring_center() if toy.kind == "Hoop" else toy.global_position + Vector2(0.0, -14.0)
				_aim = spot + Vector2(_rng.randf_range(-24.0, 24.0), _rng.randf_range(-24.0, 24.0))
		4, 5, 6:
			if ball != null:
				_aim = ball.global_position + Vector2(_rng.randf_range(-24.0, 24.0), _rng.randf_range(-24.0, 24.0))
		7:
			_aim = _hero.global_position + Vector2(_rng.randf_range(-7.0, 7.0), _rng.randf_range(-7.0, 7.0))
	_buttons[MOUSE_BUTTON_LEFT] = ball != null and (_rng.randi_range(0, 14) == 0 or _buttons[MOUSE_BUTTON_LEFT] and _rng.randi_range(0, 5) > 0)
	if _press < -20 and _rng.randi_range(0, 40) == 0:
		_press = _rng.randi_range(1, 70)
	_held[KEY_E] = _press > 0 and (ball != null or toy != null) and _may_touch()
	for m: Node2D in _world.machines.values():
		# Кадры физики здесь стоят, а по ним постройки узнают новое нажатие.
		for mark: String in ["_interact_frame", "_lamp_frame"]:
			if mark in m:
				m.set(mark, m.get(mark) - 1)
	_hero.test_input["mouse"] = _aim


## Рядом нет никого, кто ответил бы на E чем-то другим: двери, соседа, фонтана, терминала, чужой постройки.
func _may_touch() -> bool:
	var at: Vector2 = _hero.global_position
	for terminal: Vector2i in _world.terminals:
		if _world.cell_to_world(terminal).distance_to(at) < 90.0:
			return false
	var strange: Array = _world.machines.values().filter(func(m: Node2D) -> bool: return m.kind not in TOYS + TOUCHABLE)
	return _world.house_door_near(at, 90.0) == null and _world.fountain_near(at, 120.0) == null and _near(strange + _cats(), 90.0) == null


func _whole_frame() -> Array:
	_flying_balls = _all_balls()
	for m: Node2D in _toys():
		if m.kind == "Goal":
			m._physics_process(FRAME)
	return super()


## Мячики скачут после склянок, а кольца смотрят на них последними: приоритет физики у них ниже.
func _haunt(stars: Array, flasks: Array) -> void:
	super(stars, flasks)
	for ball: Node2D in _all_balls():
		if ball.is_queued_for_deletion():
			ball.free()   # забрали или лёг вещью: в игре он исчез бы к концу кадра
		elif ball in _flying_balls:
			ball._physics_process(FRAME)
	for m: Node2D in _toys():
		if m.kind == "Hoop":
			m._physics_process(FRAME)


# ------------------------------------------------------------------ ОТВЕТ

func _note_frame() -> void:
	super()
	var balls := PackedFloat64Array()
	for ball: Node2D in _all_balls():
		balls.append_array([ball.global_position.x, ball.global_position.y, ball.vel.x, ball.vel.y, ball._spin, int(ball.grounded),
				int(ball.afloat), ball.juggles, ball._still, ball.item_id(), ball.paint])
	_balls.append(balls)
	var folk := PackedFloat64Array()
	for cat: Node2D in _cats():
		var chaser: RefCounted = cat.chaser
		var waits: bool = chaser.state == chaser.St.RUN or chaser.state == chaser.St.READY
		folk.append_array([cat.position.x, cat.facing, cat.walk_anim, chaser.state, chaser._lain if waits else 0.0, chaser._rest_t,
				chaser.zone_lo, chaser.zone_hi])
	_folk.append(folk)
	_cheers.append("\n".join(_cheered))
	_cheered.clear()


func _noted() -> Dictionary:
	var out := super()
	out.merge({"balls": _balls.duplicate(), "folk": _folk.duplicate(), "cheers": _cheers.duplicate()})
	for list: Variant in [_balls, _folk, _cheers]:
		list.clear()
	return out

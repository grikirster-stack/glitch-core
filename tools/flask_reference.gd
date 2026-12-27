extends "res://tools/potion_reference.gd"
## Эталон ADR-037: склянки, чары на жителях, рык и чих, «Расколдунчик» (ADR-029 §§ 19, 24–27). В чётных комнатах —
## вода, лава, лёд, заряды и тени: котик бросает склянки, превращается, рычит и чихает. В нечётных — улица Мурграда или
## Города: там он обливает жителей, а они смешиваются, смеются и отвечают на рык. То и дело склянка друга достаётся и
## ему самому, и он ест «Расколдунчик».
## В engine/target/flask.bin — то же, что в potion.bin, и после каждого кадра ещё склянки, чары и реплики жителей. То же
## самое повторяет engine/examples/verify_flask.rs.
##
##     python3 -B tools/ci_tool.py res://tools/flask_reference.gd --quit-after 2

const FLASK_OUTPUT := "res://engine/target/flask.bin"
const POTIONS: Array[int] = [IDs.I.MOUSE_POTION, IDs.I.FIRE_POTION, IDs.I.ICE_POTION, IDs.I.MOUNTAIN_POTION, IDs.I.MUSHROOM_POTION,
	IDs.I.CITY_POTION, IDs.I.FOREST_POTION, IDs.I.SAND_POTION]
const FLASKS: Array[int] = [IDs.I.FLASK_MOUSE, IDs.I.FLASK_FIRE, IDs.I.FLASK_ICE, IDs.I.FLASK_MOUNTAIN, IDs.I.FLASK_MUSHROOM,
	IDs.I.FLASK_CITY, IDs.I.FLASK_FOREST, IDs.I.FLASK_SAND]
## Порода для «Расколдунчика» по порядку `PotionMix.CURES`.
const ROCKS: Array[int] = [IDs.I.CLAY, IDs.I.STONE, IDs.I.SAND, IDs.I.SNOW]
## Начало того, что игра говорит о розыгрыше.
const PRANKS: Array[String] = ["Розыгрыш", "Чтобы расколдоваться", "Ням! Чары", "Сначала выберись из лавы"]
## И о фитилях, на которые чихнули, по порядку ответов в сверке.
const FUSES: Array[String] = ["Фитиль горит!", "Фитиль потушен.", "Здесь взрывать нельзя", "У Большого дерева взрывать"]


## Тот, кто бросил склянку.
class Friend:
	extends Node2D
	var nick := ""


var Flask: GDScript
var Magic: GDScript
var _number := 0
var _acts: Array = []
var _flying: Array[PackedFloat64Array] = []
var _spells: Array[PackedFloat64Array] = []
var _talks: Array[String] = []
var _fused := PackedByteArray()
var _answer := 0


func _run() -> void:
	_prepare()
	_use_game_clock()
	Mix = load("res://scripts/entities/potion_mix.gd")
	Flask = load("res://scripts/entities/water_flask.gd")
	Magic = load("res://scripts/entities/npc_spell.gd")
	_game.fatigue_in_scenario = true
	_main = load("res://scripts/main.gd").new()
	_main.end_screen = load("res://scripts/ui/end_screen.gd").new()
	_game.connect("notification", _hear)
	_seconds = 40
	_play_rooms(FLASK_OUTPUT, "Склянки, чары, рык и чих")
	_main.end_screen.free()
	_main.free()


func _hear(text: String, color: Color) -> void:
	super(text, color)
	for start: String in PRANKS:
		if text.begins_with(start):
			_heard.append(text)
	for i in FUSES.size():
		if text.begins_with(FUSES[i]):
			_answer = i + 1


## Счёт склянок и реплик у Godot общий на весь запуск, а в ядре — у каждого мира свой. Склянка, которую бросили под
## конец прошлой комнаты, в этой уже не летит. Пушка на крыльце в ядре нет.
func _dress(number: int) -> Dictionary:
	for flask in get_nodes_in_group("water_flask"):
		flask.free()
	Flask._next_id = 1
	for count: String in ["turns", "laughs", "heard", "blessed"]:
		Magic.set(count, 0)
	_world.yard_neighbour = null
	return super(number)


# ------------------------------------------------------------------ МИР

func _build_room(seed_value: int, biome: String, _garden: bool) -> PackedByteArray:
	_number += 1
	super(seed_value, biome, true)
	var slots: Array = _hero.inv.slots
	for i in slots.size():
		slots[i] = ItemStack.new()
	# Голоса — у огня, льда и песка, поэтому они есть всегда.
	var shelf: Array[int] = [IDs.I.FLASK_WATER, IDs.I.FLASK_WATER, FLASKS[_rng.randi_range(0, 7)], FLASKS[_rng.randi_range(0, 7)],
		FLASKS[_rng.randi_range(0, 7)], POTIONS[[1, 2][_rng.randi_range(0, 1)]], POTIONS[7], POTIONS[_rng.randi_range(0, 7)],
		IDs.I.CURE_CANDY, IDs.I.APPLE]
	for i in shelf.size():
		slots[i] = ItemStack.new(shelf[i], 20)
	for i in ROCKS.size():
		if _rng.randi_range(0, 2) == 0:
			slots[shelf.size() + i] = ItemStack.new(ROCKS[i], _rng.randi_range(1, 6))
	if _is_street():
		var cat: Node2D = _world.village_npcs[_rng.randi_range(0, _world.village_npcs.size() - 1)]
		_hero.global_position = cat.global_position
		_game.time_of_day = [0.3, 0.45, 0.8][_rng.randi_range(0, 2)]
	return _save.encode(_save.gather())


func _is_street() -> bool:
	return _number % 2 == 0


func _furnish(room: Rect2i, circuit: int) -> void:
	super(room, circuit)
	# Ледяные стенки и потолки: их плавит огненный чих.
	for i in 8:
		var c := _inside(room)
		for y in _rng.randi_range(1, 4):
			if room.has_point(c + Vector2i(0, y)) and _world.get_tile(c.x, c.y + y) == IDs.T.AIR:
				_world.set_tile(c.x, c.y + y, IDs.T.ICE)
	for i in 14:
		var c := _inside(room)
		while not _world.is_solid_cell(c + Vector2i.DOWN) and c.y < room.end.y - 1:
			c.y += 1
		if _world.get_tile_v(c) == IDs.T.AIR:
			_build("Dynamite", c)
			var charge: Node = _world.machines.get(c)
			if charge != null and charge.kind == "Dynamite" and _rng.randi_range(0, 3) == 0:
				charge.ignite(0, _rng.randf_range(4.0, 24.0))


## Каждый второй пруд кто-то заселил: его чих не морозит.
func _pond(plot: Rect2i) -> void:
	super(plot)
	var c := Vector2i(plot.get_center().x, plot.end.y - 3)
	if _world.get_tile_v(c) == IDs.T.WATER and _rng.randi_range(0, 1) == 0:
		var body: Dictionary = _fishery.body_at(c)
		if not body.is_empty() and int(body["wild"]) < 0:
			body["owner"] = 7
			body["fish"] = 3.0


# ------------------------------------------------------------------ ИГРА

## Раз в секунду — то же, что с зельями, а ещё чьи-то чары вот-вот пройдут или друг обольёт котика.
func _call_shades() -> Array:
	var call := super()
	if _rng.randi_range(0, 4) == 0 and call.is_empty() and get_nodes_in_group("phantom").size() < 3:
		call = _beckon(Vector2i(16, 8))
	if _rng.randi_range(0, 3) == 0:
		_splash()
	for i in _cats().size():
		var spell: Node2D = _cats()[i].spell
		if spell != null and _rng.randi_range(0, 9) == 0:
			spell.left = _rng.randf_range(0.1, 4.0)
			_acts.append(["fade", i, spell.left])
	return call


## Друг, который бросил бы склянку, играет за другим экраном: здесь брызги прилетают сами.
func _splash() -> void:
	var kind := _rng.randi_range(1, Mix.COUNT)
	var friend := Friend.new()
	friend.nick = NICKS[_rng.randi_range(0, 2)]
	_heard.clear()
	_ears.take()
	var fresh: bool = not _hero.cursed()
	var hit: bool = _hero.splashed(Mix.potion_of(kind), friend)
	var act: Array = ["douse", kind, friend.nick, hit, "\n".join(_heard), _ears.take(), 0, []]
	if hit and fresh:
		# Породу решает случай: из чего он выбирал, видно по сорока выборам подряд.
		var cure: int = _hero.cure_item
		var pool := {cure: true}
		for i in 40:
			_hero._pick_cure()
			pool[_hero.cure_item] = true
		_hero.cure_item = cure
		act[6] = cure
		act[7] = ROCKS.filter(func(id: int) -> bool: return pool.has(id))
	_heard.clear()
	friend.free()
	_acts.append(act)


## На улице котик ходит от жителя к жителю.
func _carry() -> Array:
	if not _is_street():
		return super()
	var cats := _cats().filter(func(cat: Node2D) -> bool: return cat.visible)
	var at: Vector2 = cats[_rng.randi_range(0, cats.size() - 1)].global_position
	at += Vector2(_rng.randf_range(-90.0, 90.0), _rng.randf_range(-30.0, 0.0))
	if _world.rect_solid_hero(Rect2(at - _hero.body * 0.5, _hero.body)):
		return []
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	return ["stand", at]


func _cats() -> Array:
	return _world.village_npcs + _citizens()


func _decide() -> void:
	super()
	_held[KEY_Q] = _rng.randi_range(0, 50) == 0 or _held.get(KEY_Q, false) and _rng.randi_range(0, 12) > 0
	if _sip < -4 and _rng.randi_range(0, 40) == 0:
		_sip = _rng.randi_range(1, 8)
		_hero.inv.selected = _rng.randi_range(0, 9)
	_buttons[MOUSE_BUTTON_RIGHT] = _sip > 0
	_aim = _hero.global_position + Vector2(_rng.randf_range(-190.0, 190.0), _rng.randf_range(-110.0, 60.0))
	if _is_street() and _rng.randi_range(0, 3) > 0:
		var near := _cats().filter(func(cat: Node2D) -> bool:
			return cat.visible and cat.global_position.distance_to(_hero.global_position) < 260.0)
		if not near.is_empty():
			_aim = near[_rng.randi_range(0, near.size() - 1)].global_position + Vector2(_rng.randf_range(-20.0, 20.0), -4.0)
	elif _rng.randi_range(0, 40) == 0:
		_aim = _hero.global_position + Vector2(0.0, -6.0)   # не показал, куда: бросает перед собой
	_hero.test_input["mouse"] = _aim


# ------------------------------------------------------------------ ОТВЕТ

func _note_frame() -> void:
	super()
	var flying := PackedFloat64Array()
	for flask: Node2D in get_nodes_in_group("water_flask"):
		flying.append_array([flask.global_position.x, flask.global_position.y, flask.vel.x, flask.vel.y, flask.life, flask._spin,
				flask.net_id, Mix.kind_of(flask.potion)])
	_flying.append(flying)
	var spells := PackedFloat64Array()
	var talks: Array[String] = []
	var cats := _cats()
	for i in cats.size():
		var spell: Node2D = cats[i].spell
		if spell != null:
			spells.append_array([i, spell.body_kind, spell.head_kind, spell.left, spell.doll.roar_t, _wait(spell._laugh_t),
					_wait(spell._answer_t), spell._lines])
		if cats[i].say_t > 0.0:
			talks.append("%d %s %s" % [i, _bits(cats[i].say_t), " ".join(cats[i]._say_lines)])
	_spells.append(spells)
	_talks.append("\n".join(talks))
	_fused.append(_answer)
	_answer = 0


## Сколько ещё ждать. Дождались — уже неважно, на сколько.
func _wait(left: float) -> float:
	return left if left >= 0.0 else -1.0


func _noted() -> Dictionary:
	# Из чего было лекарство, Godot помнит и пишет в файл и после чар, но больше туда не заглядывает.
	if not _hero.cursed():
		_hero.cure_item = 0
	var out := super()
	out.merge({"acts": _acts.duplicate(), "flasks": _flying.duplicate(), "spells": _spells.duplicate(), "talks": _talks.duplicate(),
			"fused": _fused.duplicate()})
	for list: Variant in [_acts, _flying, _spells, _talks]:
		list.clear()
	_fused.clear()
	return out


extends "res://tools/ninja_reference.gd"
## Эталон ADR-041: двое котиков в одном мире. Ночи — как в tools/ninja_reference.gd, но рядом с котиком
## ходит, копает, бьёт теней и бросает звёздочки его друг. Кого ловить теням и ниндзя, кому достанутся
## вещи с земли, на кого обернутся жители и сколько теней выйдет на двоих, решает игра. Котики то и дело
## зовут друг друга на перекличку, а кто замахнётся на друга, вреда ему не сделает.
## В engine/target/mates.bin — то же, что в ninja.bin, но ввод и ответы записаны у каждого котика свои, а
## в файле мира друг лежит в разделе players, как в сохранении сетевой игры. То же самое повторяет
## engine/examples/verify_mates.rs.
##
##     python3 -B tools/ci_tool.py res://tools/mates_reference.gd --quit-after 2

const MATES_OUTPUT := "res://engine/target/mates.bin"
## Номер профиля друга.
const PAL := 77
## Всё, что инструмент помнит о котике, которым управляет.
const OWN: Array[StringName] = [&"_hero", &"_held", &"_buttons", &"_aim", &"_drag", &"_aim_left", &"_style"]

## То же о друге, пока ход у хозяина мира.
var _pal := {}
## Карту вокруг товарищей открывает он.
var _net_world: Node
var _chronicle: GDScript
## Перекличка и удар по своему, как у хоста. Слать ему некому.
var _net: Node
var _team: Node
var _team_words: Array[String] = []


func _run() -> void:
	_prepare()
	_chronicle = load("res://scripts/world/chronicle.gd")
	_chronicle.guests_offline = true   # записывает, кто играл, как в сетевой игре
	_net = root.get_node("Net")
	_net.local_profile.erase("nick")   # котик без имени в неё не попадёт
	_spend_nights(MATES_OUTPUT, "Ночь на двоих", 9000)


## Передать ход другому котику: своим для инструмента теперь будет он.
func _swap() -> void:
	for part: StringName in OWN:
		var other: Variant = _pal[part]
		_pal[part] = get(part)
		set(part, other)


## Друг входит в мир вместе с хозяином.
func _enter() -> void:
	if not _pal.is_empty():
		_pal[&"_hero"].free()
		_net_world.free()
		_team.free()
	super()
	var friend: Node2D = load("res://scripts/entities/player.gd").new()
	root.add_child(friend)
	friend.set_physics_process(false)
	friend.add_to_group("player")
	friend.net_uid = PAL
	friend.peer_id = 2
	_game.players = [_hero, friend]
	_pal = {&"_hero": friend, &"_held": {}, &"_buttons": {}, &"_aim": Vector2.ZERO, &"_drag": Vector2.ZERO, &"_aim_left": 0,
			&"_style": Style.STANDS}
	_net_world = load("res://scripts/net/net_world.gd").new()
	var Team: GDScript = load("res://scripts/net/net_team.gd")
	_team = Team.new()
	Team.instance = _team
	_team.main = current_scene
	_team._begin()
	_team._scan_t = INF   # маски двойников раздаёт сеть, а её здесь нет


## Друг стоит в нескольких шагах от хозяина.
func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	var data: Dictionary = _save.decode(super(seed_value, biome, number))
	var x: int = _world.world_to_cell(_hero.global_position).x + [-12, 5, 9, -7][number % 4]
	_swap()
	_hero.global_position = _world.cell_to_world(Vector2i(x, _top(x) - 1))
	_hero.vel = Vector2.ZERO
	_hero.hp = 90.0
	_hero.invuln = 0.0
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	_hero.inv.slots[0] = ItemStack.new(IDs.I.CLAW_PICK_IRON, 1)
	_hero.inv.slots[1] = ItemStack.new(IDs.I.NINJA_STAR, 30) if number % 2 > 0 else ItemStack.new()
	_hero.inv.selected = 0
	data["players"] = {PAL: _save.hero_entry(_hero)}
	_swap()
	return _save.encode(data)


func _open(file: PackedByteArray) -> bool:
	if not super(file):
		return false
	_chronicle._clock = 0.0
	_chronicle._tick_t = 0.0
	var entry: Dictionary = _save.decode(file)["players"][PAL]
	_swap()
	_hero.apply_skills(Skills.unpack(_rng.randi() & 0xFCFF))
	_hero.load_state(entry["state"])
	_swap()
	return true


func _dress(number: int) -> Dictionary:
	var night := super(number)
	_swap()
	var pal := super(number + 1)
	pal["uid"] = PAL
	pal["skills"] = Skills.pack(_hero.skills)
	_swap()
	night["pals"] = [pal]
	return night


func _look_around() -> void:
	super()
	_net_world._explore_others()


func _gather() -> Dictionary:
	var data := super()
	data["players"] = {PAL: _save.hero_entry(_pal[&"_hero"])}
	return data


# ------------------------------------------------------------------ НОЧЬ

func _take_over() -> void:
	super()
	_swap()
	super()
	_swap()


## Приказ касается то хозяина, то друга. А иногда друг прибегает к хозяину.
func _order() -> Array:
	if _rng.randi_range(0, 11) == 0:
		var friend: Node2D = _pal[&"_hero"]
		friend.global_position = _hero.global_position + Vector2(_rng.randf_range(-24.0, 24.0), -4.0)
		friend.vel = Vector2.ZERO
		friend._fall_from = INF
		return ["pal", ["move", friend.global_position]]
	if _rng.randi_range(0, 1) == 0:
		return super()
	_swap()
	var order := super()
	_swap()
	return ["pal", order] if not order.is_empty() and order[0] == "move" else order


func _steer() -> Array:
	var asked := super()
	_swap()
	asked += super()
	_swap()
	return asked


func _move_hero() -> void:
	super()
	_swap()
	super()
	_swap()


## Жители оглядываются на героя экрана, а экран у каждого игрока свой. В ядре мир один на всех, и смотрят
## они на ближайшего.
func _move_folk() -> void:
	var ui: Node = root.get_node("UI")
	for cat: Node2D in _world.village_npcs + _citizens():
		ui.player = _hero
		var friend: Node2D = _pal[&"_hero"]
		if friend.global_position.distance_squared_to(cat.global_position) < _hero.global_position.distance_squared_to(cat.global_position):
			ui.player = friend
		cat._process(FRAME)
	ui.player = _hero
	_world.water_life._process(FRAME)
	ui.player = null


## Зовут и отзываются котики невпопад, а рядом с другом то и дело замахиваются на него.
func _prowl() -> void:
	super()
	_held[KEY_G] = _rng.randi_range(0, 240) == 0 or (_held.get(KEY_G, false) and _rng.randi_range(0, 5) > 0)
	var friend: Node2D = _game.players[int(_hero == _game.players[0])]
	if _rng.randi_range(0, 40) == 0 and friend.global_position.distance_to(_hero.global_position) < 70.0:
		_aim = friend.global_position + Vector2(_rng.randf_range(-20.0, 20.0), _rng.randf_range(-20.0, 20.0))
		_buttons[MOUSE_BUTTON_LEFT] = true
		_aim_left = 20
		_hero.test_input["mouse"] = _aim


## Команда в кадре физики последняя: лапа, которая уже ударила тень, по другу не попадёт.
func _haunt(stars: Array, flasks: Array) -> void:
	super(stars, flasks)
	_net.role = _net.Role.HOST
	for cat: Node2D in _game.players:
		_net.peers[cat.peer_id] = {"slot": cat.peer_id - 1, "nick": cat.nick if cat.nick != "" else "Котик"}
	_team._physics_process(FRAME)
	_net.peers = {}
	_net.role = _net.Role.OFFLINE


func _hear(text: String, color: Color) -> void:
	super(text, color)
	if text.contains("ерекличка") or text.begins_with("Свой: "):
		_team_words.append(text)


## Сколько секунд ещё ждут ответа, у каждого — сколько горит огонёк, скоро ли можно звать и какого он цвета, а в
## конце — что об этом сказано.
func _extra() -> Array:
	var out: Array = [_team.window_left]
	for cat: Node2D in _game.players:
		out.append_array([cat.rollcall_t, _team.cooldown_left(cat), _team.lamp_state(cat)])
	_team_words.sort()
	out.append("\n".join(_team_words))
	_team_words.clear()
	return out


func _report() -> Array:
	var told := super()
	_swap()
	told += super()
	_swap()
	return told


func _hero_line() -> String:
	var line := super()
	_swap()
	line += "\n" + super()
	_swap()
	return line

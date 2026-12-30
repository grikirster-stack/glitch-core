extends "res://tools/mail_reference.gd"
## Эталон ADR-037: ярмарка соседей (ADR-034). В каждом крае — запертый двор с площадками, прилавками, садом и
## работниками, а снаружи — дворы Снежка и Ириски и копилка котика под открытым небом. Рассветы идут один за
## другим: смены закрываются, соседи торгуют, растут, зовут на вражду и отвечают на вызов. Котик вступает в ярмарку,
## меняет дело, зовёт, мирится, меняет пшеницу, хозяйничает лапами в чужом дворе и плюхает на вывески.
## В чётных комнатах ночь вражды: к копилке крадётся лазутчик, на неё то светит красный луч, то нет, рядом ходит
## заводной сторож, а котик и его заводной лазутчик снимают рыбок с крючков соседа.
## В engine/target/fair.bin — то же, что в mail.bin, после каждого кадра ещё лазутчики и вылазки в числах, а после
## каждой секунды — книга ярмарки и места. Повторяет это engine/examples/verify_fair.rs.
##
##     python3 -B tools/ci_tool.py res://tools/fair_reference.gd --quit-after 2

const FAIR_OUTPUT := "res://engine/target/fair.bin"
const FAIR_SECONDS := 60
## Столько секунд длится каждая ночь вражды: лазутчик успевает дойти, стащить рыбку и скрыться.
const FAIR_NIGHT := 30
const FAIR_SPEAKERS: Array[String] = ["neighbor_fair.gd", "fair_spy.gd", "fair_heist.gd", "bird_splash.gd"]
const FEATHERS := 5
const STONES := 6
## Готовые ленты пульта: сторож ходит туда и обратно, лазутчик снимает рыбок.
const GUARD_TAPE := 1
const HEIST_TAPE := 2

var _fair_book: GDScript
var _nights: Array = []
var _room := 0
var _second := 0
## Копилка под открытым небом, рычаг её замка, пульт сторожа и пульт у двора соперника. `(-1, -1)` — их нет.
var _bank := NOWHERE
var _lever := NOWHERE
var _guard := NOWHERE
var _thief := NOWHERE
## Сколько кадров котик ещё птичка над вывеской и сколько ещё тычет лапой в чужом дворе.
var _plop := 0
var _poke := 0

const NOWHERE := Vector2i(-1, -1)


func _run() -> void:
	_seconds = FAIR_SECONDS
	# Лишние рыбки прилавок и рыбак отдают в кошелёк. В сценариях он закрыт, а в зачёт ярмарки они идут всё равно.
	_pay_hero("stall", "Game.give_fish(hero, to_hero, \"\", 0, \"stall\")", "to_hero > 0 and is_instance_valid(hero)")
	_pay_hero("work_rod", "Game.give_fish(_owner_hero(), caught - paid, \"\", 0, \"fisher\")",
			"is_instance_valid(_owner_hero())")
	_prepare()
	_open_farm()
	_meet_worlds()
	_fair_book = load("res://scripts/world/neighbor_fair.gd")
	# Сосед ворчит не чаще раза в восемь секунд по часам процессора, а кадры здесь идут быстрее.
	var splash: GDScript = load("res://scripts/entities/bird_splash.gd")
	splash.source_code = splash.source_code.replace("Time.get_ticks_msec()", "int(Game.game_time * 1000.0)")
	splash.reload()
	_play_rooms(FAIR_OUTPUT, "Ярмарка соседей")
	_leave_worlds()


func _pay_hero(script_name: String, payment: String, paid: String) -> void:
	var script: GDScript = load("res://scripts/machines/%s.gd" % script_name)
	assert(payment in script.source_code)
	script.source_code = script.source_code.replace(payment, paid)
	script.reload()


func _hear(text: String, color: Color) -> void:
	for call: Dictionary in get_stack():
		if String(call["source"]).get_file() in FAIR_SPEAKERS:
			_heard.append(text)
			return
	super(text, color)


# ------------------------------------------------------------------ МИР

func _is_night_room() -> bool:
	return _room % 2 == 0


func _build_room(seed_value: int, biome: String, garden: bool) -> PackedByteArray:
	_game.fair = _fair_book.new()
	var splash: GDScript = load("res://scripts/entities/bird_splash.gd")
	splash._gulls_ms = 0
	splash.clear_world()
	if splash.current() != null:
		splash.current()._pattern = 0   # кляксам у Godot счёт общий на весь запуск, а в ядре у каждого мира свой
	_room += 1
	_second = 0
	_plop = 0
	_poke = 0
	return super(seed_value, biome, garden)


func _pack_bag() -> void:
	super()
	_hero.inv.slots[FEATHERS] = ItemStack.new(IDs.I.FEATHER, 9)
	_hero.inv.slots[STONES] = ItemStack.new(IDs.I.STONE, 20)
	_hero.inv.slots[12] = ItemStack.new(IDs.I.WHEAT, _rng.randi_range(0, 9))
	_bank = NOWHERE
	_lever = NOWHERE
	_guard = NOWHERE
	_thief = NOWHERE
	_game.fair_rule = 0 if _room % 4 == 0 else 1
	if _is_night_room():
		_game.day_number = _rng.randi_range(4, 9)
		_game.time_of_day = 0.665
	if _room % 4 == 3:
		return   # двор войдёт сам, когда принесёт три рыбки, или по кнопке
	var reply: Dictionary = _game.fair.command(_hero, _fair_book.Act.JOIN)
	if not reply["ok"]:
		print("Комната %d: %s" % [_room, reply["text"]])
		return
	_tune_books()
	if _is_night_room():
		_declare(1 + _room / 4 % 2)
		_step_outside()


func _my_book() -> Dictionary:
	return _game.fair._yards.get(_game.fair._members.get(0, 0), {})


## Книги, какими они бывают через несколько смен.
func _tune_books() -> void:
	for y: Dictionary in _game.fair._yards.values():
		y["ready"] = _rng.randi_range(0, 4) > 0
		y["cash"] = [_rng.randi_range(0, 6), _rng.randi_range(0, 6), _rng.randi_range(0, 6), _rng.randi_range(0, 4)]
		y["flags"] = _rng.randi_range(0, 7)
		for i in _rng.randi_range(0, 3):
			y["history"].append(_rng.randi_range(0, 30))
	for rival in [1, 2]:
		if _rng.randi_range(0, 1) == 0:
			_game.fair._yards[rival]["behind"] = 1   # ещё одна такая смена — и сосед достроится
		_rival(rival).fish = _rng.randi_range(4, 20)


func _rival(id: int) -> Node2D:
	return _world.machines[_game.fair.sites.lots[id]]


## Вражда уже идёт, и сосед повесил на копилку замок.
func _declare(rival: int) -> void:
	var y := _my_book()
	y["phase"] = _fair_book.Phase.PLAY
	y["target"] = rival
	y["rounds"] = _rng.randi_range(0, 1)
	y["wins"] = _rng.randi_range(0, y["rounds"])
	y["losses"] = y["rounds"] - y["wins"]
	if y["rounds"] > 0:
		y["sum"] = [_rng.randi_range(0, 30), _rng.randi_range(0, 30)]
	if _rng.randi_range(0, 1) == 0:
		y["wise"] = _rng.randi_range(1, 2)
	_game.fair.sites.build_lock(rival)
	_rival(rival).fish = 20
	# Пульт заводного котика — за краем двора соперника, дорога от него ровная.
	var lot: Vector2i = _game.fair.sites.lots[rival]
	for d in range(13, 20):
		for up in 5:
			if not _world.machines.has(lot + Vector2i(-d, -up)):
				_world.set_tile(lot.x - d, lot.y - up, IDs.T.AIR)
		_world.set_tile(lot.x - d, lot.y + 1, IDs.T.STONE)
	_thief = _wind_up(lot + Vector2i(-15, 0), HEIST_TAPE)


## Копилка под открытым небом: до неё есть дорога с улицы. К ней — огонёк с рычагом и заводной сторож.
func _step_outside() -> void:
	for attempt in 400:
		var x: int = _world.beacon_cell.x + _rng.randi_range(-70, 70)
		if x < 12 or x >= _world.W - 12:
			continue
		var c := Vector2i(x, _world.surface[x] - 1)
		var flat: bool = range(-3, 4).all(func(dx: int) -> bool: return _stands(c + Vector2i(dx, 0)) \
				and not _world.machines.has(c + Vector2i(dx, 0)) and _game.fair.sites.site_at(c + Vector2i(dx, 0)) == 0)
		if not flat or not _machines.place_machine("Pail", c):
			continue
		var pail: Node2D = _world.machines[c]
		pail.stamp(_hero)
		pail.owner_uid = 0
		pail.fish = 28
		pail.level = 1
		_bank = c
		if _machines.place_machine("Ember", c + Vector2i(3, 0)) and _machines.place_machine("Lever", c + Vector2i(1, 0)):
			var ember: Node2D = _world.machines[c + Vector2i(3, 0)]
			ember.dir = 2
			ember.color = 1
			ember.coal = 8
			_lever = c + Vector2i(1, 0)
			_world.machines[_lever].set_on(_rng.randi_range(0, 2) == 0)
		_guard = _wind_up(c + Vector2i(-3, 0), GUARD_TAPE)
		return


func _wind_up(c: Vector2i, tape: int) -> Vector2i:
	if not _machines.place_machine("Clockwork", c):
		return NOWHERE
	var desk: Node2D = _world.machines[c]
	desk.dir = 0
	desk._on_turned()
	desk.set_starter(tape)
	return c


# ------------------------------------------------------------------ СМЕНА

func _call_shades() -> Array:
	var call := super()
	_nights = []
	_second += 1
	return call


func _happen() -> Array:
	return _night_life() if _is_night_room() else _day_life()


func _day_life() -> Array:
	match _rng.randi_range(0, 9):
		0, 1, 2:
			return _attend()
		3:
			return _call_on(1 + _rng.randi_range(0, 1))
		4:
			return _hover()
	return super._happen()


## Ночь вражды. Рассвет — раз в [FAIR_NIGHT] секунд, а сразу за ним снова темно.
func _night_life() -> Array:
	if _acts.is_empty() and _second % FAIR_NIGHT == FAIR_NIGHT - 1:
		_game.time_of_day = 0.0395
		return ["clock", _game.time_of_day]
	if _acts.is_empty() and _second > 1 and _second % FAIR_NIGHT == 1:
		_game.time_of_day = 0.665 if _rng.randi_range(0, 1) == 0 else 0.705
		return ["clock", _game.time_of_day]
	var rival: int = _my_book().get("target", 0)
	match _rng.randi_range(0, 17):
		0, 1, 2, 3, 4, 5:
			if rival in [1, 2]:
				return _call_on(rival)
		6, 7:
			return _land(_bank + Vector2i(_rng.randi_range(-9, 9), -_rng.randi_range(0, 1)), _bank)
		8:
			for spy: Node2D in get_nodes_in_group("phantom"):
				if spy.spy > 0:
					var at: Vector2 = spy.global_position
					if not _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
						_hero.global_position = at
						_hero.vel = Vector2.ZERO
						return ["stand", at]
		9, 10:
			if _world.machines.has(_lever):
				var lever: Node2D = _world.machines[_lever]
				lever.set_on(not lever.on)
				return ["press", _world.machines.values().find(lever)]
		11, 12:
			return _send_cat(_guard)
		13, 14, 15:
			return _send_cat(_thief)
		16:
			return _attend()
	return []


## Дело на ярмарке: строка-кнопка доски или что попало.
func _attend() -> Array:
	var act := _rng.randi_range(1, 6)
	act += int(act > 1)   # выйти с ярмарки нельзя
	var target := _rng.randi_range(0, 2 if act == _fair_book.Act.FOCUS else 4)
	if _rng.randi_range(0, 3) > 0:
		var deals: Array = []
		var farm: Dictionary = _game.farm.duplicate(true)
		for section: Dictionary in _board.build(_hero)["sections"]:
			for row: Dictionary in section["rows"]:
				if row.get("action", {}).has("act") and row["action"]["act"] <= _fair_book.Act.TRADE:
					deals.append(row["action"])
		_game.farm = farm
		if not deals.is_empty():
			var deal: Dictionary = deals[_rng.randi_range(0, deals.size() - 1)]
			act = deal["act"]
			target = deal.get("target", 0)
	if _is_night_room() and act == _fair_book.Act.PEACE:
		return []   # ночью вражды мириться рано
	var reply: Dictionary = _game.fair.command(_hero, act, target)
	return ["fair", act, target, int(reply["ok"]), _tr.shown(reply["text"])]


## К копилке соседа или куда придётся в его дворе.
func _call_on(id: int) -> Array:
	if not _game.fair.sites.lots.has(id):
		return []
	var lot: Vector2i = _game.fair.sites.lots[id]
	var near := _is_night_room() and _rng.randi_range(0, 5) > 0
	var act := _land(lot + Vector2i(_rng.randi_range(-1, 1) if near else _rng.randi_range(-11, 11), 0), lot)
	if not near:
		_poke = 50
	return act


func _land(c: Vector2i, mark: Vector2i) -> Array:
	var at: Vector2 = _world.cell_to_world(c) + Vector2(0.0, -3.5)
	if mark == NOWHERE or not _world.in_bounds(c.x, c.y) \
			or _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
		return []
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	_mark = _world.machines.get(mark)
	_plan = "visit"
	_plan_left = 60
	_plop = 0
	_aim = _world.cell_to_world(mark)
	return ["stand", at]


## Над вывеской двора: птичкой с неё не промахнуться.
func _hover() -> Array:
	var id := 1 + _rng.randi_range(0, 1)
	if not _game.fair.sites.lots.has(id):
		return []
	var side: float = -36.0 if id == 1 else 36.0
	var at: Vector2 = _rival(id).global_position + Vector2(side + _rng.randf_range(-50.0, 50.0), -_rng.randf_range(110.0, 150.0))
	if _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
		return []
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	_plop = 60
	return ["stand", at]


## Пустить заводного котика по ленте или вернуть к пульту (`_ask` из clockwork_reference.gd).
func _send_cat(c: Vector2i) -> Array:
	if not _world.machines.has(c):
		return []
	var desk: Node2D = _world.machines[c]
	var runs: bool = desk.state == desk.St.RUN
	if runs and _rng.randi_range(0, 3) > 0:
		return []
	var home := runs or _rng.randi_range(0, 3) == 0
	var said: String = desk.net_cmd(_hero, desk.ACT_HOME if home else desk.ACT_RUN, 0)
	return ["console", c, "home" if home else "run", _tr.shown(said), PackedFloat64Array()]


func _note_frame() -> void:
	super()
	var out := PackedFloat64Array()
	for uid: int in _game.fair.spy.jobs:
		var job: Dictionary = _game.fair.spy.jobs[uid]
		out.append_array([uid, job["rival"], job["held"], job["state"], job["t"], job["calm"]])
	out.append(-1.0)
	for uid: int in _game.fair.heist.runs:
		var run: Dictionary = _game.fair.heist.runs[uid]
		out.append_array([uid, run["rival"], run["n"], run["t"], int(run["fresh"]), int(run["toy"])])
	for rival: int in [1, 2]:
		out.append(_game.fair.heist._red.get(rival, 0.0))
	_nights.append(out)


func _noted() -> Dictionary:
	var out := super()
	var farm: Dictionary = _game.farm.duplicate(true)
	var board: Dictionary = _board.build(_hero)
	_game.farm = farm
	out["nights"] = _nights
	out["fair"] = _game.fair.save_state()
	out["door"] = board.has("rivalry_enabled") and not board["rivalry_enabled"]
	out["ranks"] = PackedStringArray(board.get("rivalry", []).map(func(rank: Dictionary) -> String:
		return "%d «%s» %d %d %d %d" % [rank["id"], rank["name"], rank["place"], rank["score"], rank["count"], int(rank["self"])]))
	return out


# ------------------------------------------------------------------ КОТИК

func _decide() -> void:
	super()
	_plop -= 1
	_poke -= 1
	_held[KEY_Q] = false
	_buttons[MOUSE_BUTTON_LEFT] = false
	if _plop > 0:
		_hero.inv.selected = FEATHERS
		_held[KEY_E] = false
		_held[KEY_X] = false
		_buttons[MOUSE_BUTTON_RIGHT] = not _hero.is_bird() and _plop % 8 < 3
		_held[KEY_Q] = _hero.is_bird() and _plop % 20 < 3
	elif _poke > 0:
		if _poke % 25 == 0 or _aim.distance_to(_hero.global_position) > 80.0:
			_aim = _hero.global_position + Vector2(_rng.randf_range(-3.0, 3.0), _rng.randf_range(-2.0, 2.0)) * 16.0
			_hero.test_input["mouse"] = _aim
		_hero.inv.selected = STONES
		_held[KEY_E] = false
		_buttons[MOUSE_BUTTON_LEFT] = _poke > 25
		_buttons[MOUSE_BUTTON_RIGHT] = _poke <= 25 and _poke % 8 < 3


## Рыбку с крючка снимают в темноте, но иногда лапа тянется и к горящему замку.
func _is_visit() -> bool:
	var visits := super()
	var target: Dictionary = _hero.interact_target()
	if target.get("kind", "") != "heist":
		return visits
	return not target["node"].locked or _rng.randi_range(0, 60) == 0

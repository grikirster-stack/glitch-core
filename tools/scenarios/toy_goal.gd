extends ScenarioBase
## Ворота для мячика (ToyGoal, docs/adr/0022-toy-ball.md, этап 2).
##  * предмет: ставится постройкой, делается из досок и резинового блока, продаётся в лавке
##    игрушек, у него есть описание и шаги;
##  * воротам нужно место: клетка и две пустые над ней; с предметом в лапе их ставят сами;
##  * мячик влетел спереди — гол: счёт над воротами, «ГОЛ!», героям рядом говорят, кто забил;
##    мячик лежит в сетке, потом ворота выкатывают его обратно на поле — второй раз он не в счёт;
##  * сзади и сверху сетка не пускает: мячик отскакивает, счёт прежний;
##  * повернули — ворота открыты в другую сторону, гол считается оттуда;
##  * подсказка называет счёт, E обнуляет его;
##  * счёт переживает сохранение; запись сети несёт счёт и номер гола — клиент празднует,
##    когда номер сменился, а не когда вошёл в мир;
##  * ворота и схемы: луч гаснет в сетке, а пока висит «ГОЛ!» — идёт сквозь ворота: счётчик за
##    ними считает голы; нажимная плитка нажата, пока на ней лежит мячик.
## Зал вырезан в камне под землёй: ни рельефа, ни деревьев.

const HALL_W: int = 40
const HALL_H: int = 10
## Клетка ворот: столбец от левой стены зала.
const GOAL_DX: int = 20

var _x0: int = 0
var _floor: int = 0
var _nick0: String = ""


func run() -> void:
	await wait(0.3)
	var low: int = 0
	_x0 = World.W / 2 + 70
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 30, World.H - 8)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	_nick0 = player.nick
	player.nick = "Аня"
	player.invuln = 1.0e9
	_item()
	await _place_by_hand()
	var goal: ToyGoal = _put_goal()
	if goal == null:
		ok("ворота встали", false)
	else:
		await _front(goal)
		await _back_and_top(goal)
		await _turned(goal)
		await _reset(goal)
		await _saved(goal)
		_net()
		await _schemes()
		await _plate()
	_cleanup()
	player.nick = _nick0
	player.invuln = 0.0
	clear_input()
	finish()


func _goal_cell() -> Vector2i:
	return Vector2i(_x0 + GOAL_DX, _floor - 1)


func _put_goal() -> ToyGoal:
	var c: Vector2i = _goal_cell()
	if World.machines.has(c):
		remove_machine(c)
	MachineBase.place_machine("Goal", c)
	return World.machines.get(c) as ToyGoal


func _cleanup() -> void:
	for b in get_tree().get_nodes_in_group(ToyBall.GROUP):
		b.queue_free()
	for c in World.machines.keys():
		if c.x >= _x0 and c.x < _x0 + HALL_W and c.y <= _floor and c.y >= _floor - HALL_H:
			remove_machine(c)
	for id in [IDs.I.GOAL, IDs.I.BALL, IDs.I.PLANKS, IDs.I.RUBBER]:
		while player.inv.count_of(id) > 0:
			player.inv.remove_id(id, 1)


## Мячик на полу зала в dx px от ворот, со скоростью v.
func _ball(goal: ToyGoal, dx: float, v: Vector2, lift: float = 0.0) -> ToyBall:
	var at: Vector2 = Vector2(goal.global_position.x + dx, float(_floor * World.TILE) - ToyBall.RADIUS - 0.5 - lift)
	var ball: ToyBall = ToyBall.create(at, v)
	World.add_world_node(ball)
	ball.global_position = at
	ball.vel = v
	return ball


func _clear_balls() -> void:
	for b in get_tree().get_nodes_in_group(ToyBall.GROUP):
		b.queue_free()


# ------------------------------------------------------------------ ПРЕДМЕТ

func _item() -> void:
	var id: int = IDs.I.GOAL
	ok("ворота — предмет-постройка: в стопке, ставятся на землю", DB.item_defs.has(id) and DB.item_place(id) == "machine:Goal"
			and DB.item_max_stack(id) >= 2 and MachineBase.machine_item_id("Goal") == id, DB.item_place(id))
	ok("у них есть описание, шаги и строка «где взять»", ItemNotes.about(id) != "" and ItemNotes.howto(id).size() >= 3
			and ItemNotes.how_to_get(id).contains("доски") and ItemNotes.how_to_get(id).contains("резинов"), ItemNotes.how_to_get(id))
	var rec: Dictionary = {}
	for r in DB.recipes:
		if int(r["out"]) == id:
			rec = r
	ok("рецепт: три доски и резиновый блок, лапками", not rec.is_empty() and String(rec["station"]) == "hand"
			and (rec["in"] as Dictionary) == {IDs.I.PLANKS: 3, IDs.I.RUBBER: 1} and int(rec["amount"]) == 1 and CraftCats.OF.has(id), str(rec))
	var deal: Array = CityShop.deal_of(id)
	ok("лавка игрушек Города котиков продаёт ворота", deal.size() == 4 and String(deal[3]) == "counter_toys" and int(deal[2]) > 0,
			str(deal))


# ------------------------------------------------------------------ ПОСТАВИТЬ САМОМУ

func _place_by_hand() -> void:
	var c: Vector2i = _goal_cell()
	ok("воротам нужно место: клетка и две пустые над ней", ToyGoal.room_ok(c))
	World.set_tile(c.x, c.y - 2, IDs.T.STONE)
	ok("камень во второй клетке над ними — места нет", not ToyGoal.room_ok(c))
	clear_input()
	player.global_position = Vector2(float((c.x - 2) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.GOAL, 1)
	player.inv.selected = slot
	UI.hud.clear_notes()
	aim(World.cell_to_world(c))
	await wait(0.15)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	ok("тесно — ворота не встали, и сказано почему", not World.machines.has(c) and player.inv.count_of(IDs.I.GOAL) == 1
			and note_has("Воротам нужно место"), _notes())
	World.set_tile(c.x, c.y - 2, IDs.T.AIR)
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("место есть — правая кнопка мыши ставит ворота, предмет потрачен", World.machines.get(c) is ToyGoal
			and player.inv.count_of(IDs.I.GOAL) == 0)
	clear_input()


# ------------------------------------------------------------------ ГОЛ

func _front(goal: ToyGoal) -> void:
	_clear_balls()
	# Котик — у левой стены зала: мячику на пути он не мешает, а про гол услышит.
	clear_input()
	player.global_position = Vector2(float((_x0 + 2) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait(0.3)
	UI.hud.clear_notes()
	ok("новые ворота открыты вправо, счёт ноль", goal.open_side() == 1 and goal.score == 0)
	var ball: ToyBall = _ball(goal, 70.0, Vector2(-220.0, 0.0))
	ball.last_toucher = player
	var scored: bool = await wait_until(func() -> bool: return goal.score == 1, 3.0)
	ok("мячик влетел спереди — гол: счёт один, над воротами «ГОЛ!»", scored and goal._flash > 0.0 and goal.goal_seq == 1,
			"счёт %d" % goal.score)
	ok("героям рядом говорят, кто забил и какой счёт", note_has("Гол! Удар — Аня. В этих воротах уже 1."), _notes())
	await wait(0.4)
	ok("мячик лежит в сетке: из ворот не выкатывается", goal.mouth().has_point(ball.global_position) and absf(ball.vel.x) < 1.0,
			"%s" % str(ball.global_position - goal.global_position))
	var out: bool = await wait_until(func() -> bool:
		return ball.global_position.x > goal.mouth().end.x + 8.0, Balance.GOAL_HOLD + 2.0)
	ok("потом ворота выкатывают его обратно на поле", out and not goal.mouth().has_point(ball.global_position),
			"%.0f px от ворот" % (ball.global_position.x - goal.global_position.x))
	await wait(1.0)
	ok("выкатившийся мячик второй раз не в счёт", goal.score == 1, "счёт %d" % goal.score)


func _back_and_top(goal: ToyGoal) -> void:
	_clear_balls()
	var ball: ToyBall = _ball(goal, -70.0, Vector2(220.0, 0.0))
	await wait(1.0)
	ok("сзади сетка не пускает: мячик отскочил, счёт прежний", goal.score == 1 and ball.global_position.x < goal.mouth().position.x,
			"счёт %d, мячик в %.0f px" % [goal.score, ball.global_position.x - goal.global_position.x])
	_clear_balls()
	var top: ToyBall = _ball(goal, 0.0, Vector2.ZERO, float((ToyGoal.TALL + 2) * World.TILE))
	var landed: bool = await wait_until(func() -> bool: return top.grounded and top.vel.length() < 2.0, 6.0)
	ok("сверху тоже: мячик отскочил от перекладины и лёг за воротами, счёт прежний", landed and goal.score == 1
			and not goal.mouth().has_point(top.global_position) and top.global_position.x < goal.mouth().position.x,
			"счёт %d, мячик %s" % [goal.score, str(top.global_position - goal.global_position)])


func _turned(goal: ToyGoal) -> void:
	_clear_balls()
	goal.turn()
	ok("повернули — ворота открыты влево", goal.open_side() == -1 and goal.dir == 1)
	var wrong: ToyBall = _ball(goal, 70.0, Vector2(-220.0, 0.0))
	await wait(1.0)
	ok("с прежней стороны теперь сетка: гола нет", goal.score == 1 and wrong.global_position.x > goal.mouth().end.x)
	_clear_balls()
	_ball(goal, -70.0, Vector2(220.0, 0.0))
	ok("слева — гол, счёт два", await wait_until(func() -> bool: return goal.score == 2, 3.0), "счёт %d" % goal.score)
	await wait(Balance.GOAL_HOLD + 0.6)


# ------------------------------------------------------------------ СЧЁТ

func _reset(goal: ToyGoal) -> void:
	_clear_balls()
	clear_input()
	player.global_position = goal.global_position + Vector2(-22.0, 8.0 - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	player.inv.selected = empty_slot()
	aim(goal.global_position)
	await wait(0.5)
	var tg: Dictionary = player.interact_target()
	ok("у ворот подсказка называет счёт и что сделает E", tg.get("node") == goal
			and String(UI.hud.hint_text).begins_with("Ворота · забито 2 · [E] — обнулить счёт"), "«%s»" % UI.hud.hint_text)
	UI.hud.clear_notes()
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.2)
	ok("E — счёт обнулён, герою сказано", goal.score == 0 and note_has("Счёт этих ворот обнулён"), _notes())
	clear_input()


func _saved(goal: ToyGoal) -> void:
	goal.score = 7
	var data: Dictionary = Save.decode(Save.encode(Save.gather()))
	var recs: Array = (data.get("machines", []) as Array).filter(func(r) -> bool: return String(r.get("kind", "")) == "Goal")
	ok("в файле ворота со счётом и стороной", recs.size() == 1 and int(recs[0].get("score", -1)) == 7 and int(recs[0].get("dir", -1)) == 1,
			str(recs))
	goal.score = 0
	Save.apply(data)
	await wait(0.4)
	var again: ToyGoal = World.machines.get(_goal_cell()) as ToyGoal
	ok("после загрузки ворота на месте: счёт семь, открыты влево", again != null and again.score == 7 and again.open_side() == -1)


func _net() -> void:
	var host: ToyGoal = World.machines.get(_goal_cell()) as ToyGoal
	if host == null:
		ok("ворота для записи сети есть", false)
		return
	var row: PackedByteArray = host.net_state()
	var client: ToyGoal = ToyGoal.new()
	var read: int = client.apply_net_state(row)
	ok("запись сети несёт счёт и сторону; вошедший в мир клиент гол не празднует", read == row.size() and client.score == 7
			and client.dir == 1 and client._flash <= 0.0, "байт %d, счёт %d" % [row.size(), client.score])
	host.score = 8
	host.goal_seq = (host.goal_seq + 1) & 0xFF
	client.apply_net_state(host.net_state())
	ok("номер гола сменился — у клиента «ГОЛ!» и новый счёт", client.score == 8 and client._flash > 0.0)
	client.free()


# ------------------------------------------------------------------ ВОРОТА И СХЕМЫ

## Огонёк светит в ворота, за воротами — счётчик: луч идёт сквозь ворота, только пока над ними
## висит «ГОЛ!».
func _schemes() -> void:
	_clear_balls()
	remove_machine(_goal_cell())
	var c: Vector2i = Vector2i(_x0 + 30, _floor - 1)
	var ember: Ember = put_machine("Ember", c - Vector2i(3, 0), 0) as Ember
	var goal: ToyGoal = put_machine("Goal", c, 0) as ToyGoal
	var counter: BeamCounter = put_machine("Counter", c + Vector2i(3, 0), 0) as BeamCounter
	if ember == null or goal == null or counter == null:
		ok("огонёк, ворота и счётчик встали в ряд", false)
		return
	ember.add_coal(4)
	await _settle()
	await _settle()
	ok("гола нет — луч огонька гаснет в сетке, счётчик молчит", World.beams.color_at(c - Vector2i(1, 0)) != 0
			and World.beams.color_at(c + Vector2i(1, 0)) == 0 and counter.value == 0 and not goal.pulsing(),
			"до ворот %d, за воротами %d" % [World.beams.color_at(c - Vector2i(1, 0)), World.beams.color_at(c + Vector2i(1, 0))])
	_ball(goal, 70.0, Vector2(-220.0, 0.0))
	var scored: bool = await wait_until(func() -> bool: return goal.score == 1, 3.0)
	var lit: bool = await wait_until(func() -> bool: return World.beams.color_at(c + Vector2i(1, 0)) != 0, 1.0)
	ok("гол — пока висит «ГОЛ!», луч идёт сквозь ворота", scored and lit and goal.pulsing(),
			"за воротами %d" % World.beams.color_at(c + Vector2i(1, 0)))
	ok("счётчик за воротами считает гол", await wait_until(func() -> bool: return counter.value == 1, 2.0), "на счётчике %d" % counter.value)
	var dark: bool = await wait_until(func() -> bool:
		return not goal.pulsing() and World.beams.color_at(c + Vector2i(1, 0)) == 0, Balance.GOAL_FLASH + 2.0)
	ok("«ГОЛ!» погас — луч снова гаснет в сетке, на счётчике по-прежнему один", dark and counter.value == 1,
			"за воротами %d, на счётчике %d" % [World.beams.color_at(c + Vector2i(1, 0)), counter.value])
	_clear_balls()
	_ball(goal, 70.0, Vector2(-220.0, 0.0))
	ok("второй гол — на счётчике два, как и над воротами", await wait_until(func() -> bool:
		return goal.score == 2 and counter.value == 2, 4.0), "ворота %d, счётчик %d" % [goal.score, counter.value])
	await wait(Balance.GOAL_FLASH + 0.4)
	_clear_balls()
	for dx in [-3, 0, 3]:
		remove_machine(c + Vector2i(dx, 0))
	await _settle()


## Нажимная плитка нажата, пока на ней лежит мячик.
func _plate() -> void:
	_clear_balls()
	var c: Vector2i = Vector2i(_x0 + 30, _floor - 1)
	var plate: PressurePlate = put_machine("Plate", c, 0) as PressurePlate
	if plate == null:
		ok("плитка встала", false)
		return
	await wait(0.4)
	ok("пустая плитка не нажата", not plate.on)
	var at: Vector2 = Vector2(World.cell_to_world(c).x, float(_floor * World.TILE) - ToyBall.RADIUS - 0.5)
	var ball: ToyBall = ToyBall.create(at, Vector2.ZERO)
	World.add_world_node(ball)
	ball.global_position = at
	ok("мячик лежит на плитке — она нажата", await wait_until(func() -> bool: return plate.on, 1.5))
	await wait(1.0)
	ok("и остаётся нажатой, пока он лежит: уснувший мячик тоже давит", plate.on and ball.grounded)
	ball.queue_free()
	ok("мячик убрали — плитка отпущена", await wait_until(func() -> bool: return not plate.on, 1.5))
	remove_machine(c)


func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.12)


func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)

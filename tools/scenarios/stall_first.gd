extends ScenarioBase
## Первый прилавок (запись ребёнка 21.12.2026: поставил ночью, за 17 с до рассвета, и потом
## ещё раз — ни одной продажи). Игра без подсказок сценария: таймеры прилавка — настоящие.
##  * поставил ночью — строка, что покупатель придёт утром; переставил — строка не повторяется;
##  * рассвело — первый покупатель просит то, что уже есть в рюкзаке, и строка зовёт отдать;
##  * E — первая продажа; цена заказа та же, что в плане дня;
##  * после первой продажи план дня идёт как есть;
##  * в рюкзаке нет ничего подходящего — заказ по плану; заказ плана уже есть — не меняется;
##  * до первой продажи второй покупатель не просит то, что обещано первому;
##  * поставил днём — строка, что покупатель уже идёт.

const STONES: int = 20

var _row: int = 0
var _bx: int = 0
var _uid: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	_rules()
	await _night_then_sale()
	await _plan_stays()
	await _two_waiting()
	_day_note()
	_cleanup()
	finish()


func _fresh() -> void:
	remove_machine(Vector2i(_bx + 6, _row))
	Game.farm.clear()
	player.remove_meta("stall_first_taught")
	UI.hud.clear_notes()
	for g in Farm.goods(World.biome, Farm.STARS_MAX):
		player.inv.remove_id(int(g[0]), player.inv.count_of(int(g[0])))


func _put() -> Stall:
	var stall: Stall = put_machine("Stall", Vector2i(_bx + 6, _row), 0) as Stall
	stall.stamp(player)
	return stall


func _farm() -> Dictionary:
	return Farm.state(_uid)


func _rules() -> void:
	var stone: Callable = func(id: int) -> int: return STONES if id == IDs.I.STONE else 0
	var none: Callable = func(_id: int) -> int: return 0
	var short: Callable = func(id: int) -> int: return 7 if id == IDs.I.STONE else 0
	ok("правило: просят то, что есть; мало или пусто — ничего", Farm.carried_order(Biomes.MEADOW, 1, 1, stone) == [IDs.I.STONE, 8, 1]
			and Farm.carried_order(Biomes.MEADOW, 1, 1, none).is_empty() and Farm.carried_order(Biomes.MEADOW, 1, 1, short).is_empty())
	var both: Callable = func(id: int) -> int: return 8 if id == IDs.I.LOG else (40 if id == IDs.I.STONE else 0)
	ok("правило: просят то, чего много, а не последнее", Farm.carried_order(Biomes.MEADOW, 1, 1, both)[0] == IDs.I.STONE)


func _night_then_sale() -> void:
	_fresh()
	Game.time_of_day = 0.02
	var stall: Stall = _put()
	ok("поставил ночью — сказано, что покупатель придёт утром", note_has("Утром придёт первый"))
	UI.hud.clear_notes()
	remove_machine(stall.cell)
	stall = _put()
	ok("переставил — строка не повторяется", not note_has("Утром придёт первый"))
	player.inv.add(IDs.I.STONE, STONES)
	await wait(0.7)
	ok("ночью никто не приходит", stall.why == Stall.Why.NIGHT and stall.queue.is_empty())
	Game.time_of_day = 0.05
	await wait(0.7)
	# В плане дня камня нет вовсе: каждый просит уголь.
	var plan: Array = _farm()["plan"]
	for k in plan.size():
		plan[k] = [IDs.I.COAL, 5, 1]
	UI.hud.clear_notes()
	var came: bool = await wait_until(func() -> bool: return not stall.queue.is_empty(), float(Balance.STALL_FIRST[1]) + 2.0)
	var c: Dictionary = stall.queue[0] if came else {}
	ok("рассвело — первый просит то, что в рюкзаке, по цене плана", came and int(c["id"]) == IDs.I.STONE and int(c["n"]) == 8
			and int(c["price"]) == 1, str(c))
	ok("строка зовёт отдать: «У тебя это есть»", note_has("У тебя это есть"))
	if not came:
		return
	await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.WAIT, Balance.STALL_ARRIVE + 1.0)
	stall.interact(player)
	ok("E — первая продажа: камни ушли, рыбка и сердечко есть", int(c["st"]) == Stall.Cs.HAPPY and int(_farm()["sold"]) == 1
			and int(_farm()["hearts"]) == 1 and player.inv.count_of(IDs.I.STONE) == STONES - 8 and note_has("Первая покупка"))
	stall._next_t = 0.05
	await wait_until(func() -> bool: return int(_farm()["came"]) == 2, 3.0)
	var second: Dictionary = stall.queue[stall.queue.size() - 1]
	ok("после первой продажи — по плану дня, хотя камни ещё есть", int(second["id"]) == IDs.I.COAL
			and player.inv.count_of(IDs.I.STONE) >= 8, str(second))


func _arrive_first(plan_id: int, plan_n: int) -> Dictionary:
	var stall: Stall = _put()
	stall._next_t = 999.0
	await wait(0.7)
	var plan: Array = _farm()["plan"]
	for k in plan.size():
		plan[k] = [plan_id, plan_n, 1]
	stall._next_t = 0.05
	await wait_until(func() -> bool: return not stall.queue.is_empty(), 3.0)
	return stall.queue[0] if not stall.queue.is_empty() else {}


func _plan_stays() -> void:
	Game.time_of_day = 0.2
	_fresh()
	var c: Dictionary = await _arrive_first(IDs.I.COAL, 5)
	ok("в рюкзаке нет товара — заказ по плану, без «у тебя это есть»", int(c.get("id", 0)) == IDs.I.COAL
			and not note_has("У тебя это есть") and note_has("У прилавка"), str(c))
	_fresh()
	player.inv.add(IDs.I.COAL, 5)
	player.inv.add(IDs.I.STONE, STONES)
	c = await _arrive_first(IDs.I.COAL, 5)
	ok("заказ плана уже в рюкзаке — не меняется", int(c.get("id", 0)) == IDs.I.COAL and note_has("У тебя это есть"), str(c))


func _two_waiting() -> void:
	_fresh()
	player.inv.add(IDs.I.STONE, 12)
	var c: Dictionary = await _arrive_first(IDs.I.COAL, 5)
	var stall: Stall = World.machines.get(Vector2i(_bx + 6, _row)) as Stall
	stall._next_t = 0.05
	await wait_until(func() -> bool: return stall.queue.size() == 2, 3.0)
	ok("двенадцать камней обещаны первому — второй просит своё", int(c.get("id", 0)) == IDs.I.STONE and stall.queue.size() == 2
			and int(stall.queue[1]["id"]) == IDs.I.COAL, str(stall.queue))


func _day_note() -> void:
	_fresh()
	_put()
	ok("поставил днём — сказано, что покупатель уже идёт", note_has("Первый покупатель уже идёт"))
	_fresh()
	_farm()["sold"] = 1
	_put()
	ok("уже торговал — строки нет", not note_has("Первый покупатель уже идёт"))


func _cleanup() -> void:
	_fresh()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()

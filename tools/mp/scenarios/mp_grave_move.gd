extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_grave_move (#1528): могилку по сети переносят только свою, а «в лапах» видят все.
##
##  * у Ани (клиент) рядом своя могилка и могилка хозяина игры. X по чужой — не берётся,
##    Ане сказано почему;
##  * X по своей — могилка в лапах: у хоста в записи ник Ани и могилка едет над прокси, у
##    клиента — над его героем, плашка говорит, как её поставить;
##  * X по земле в стороне — могилка там и у хоста, и у клиента, «в лапах» больше нет;
##  * хозяин игры X по могилке Ани — не берёт: в игре по сети только свою;
##  * землю под могилкой хозяина игры выкопали — она на дне ямы и у хоста, и у клиента (#1516);
##  * телефон клиента: «Забрать» и тап по земле доходят до хоста одним нажатием X шва —
##    могилка в лапах и обратно не встаёт, тап по земле ставит её;
##  * Аня снова взяла могилку и вышла из игры — могилка встала там, где Аня была.

const WAIT: float = 8.0
const STEPS: Array = ["deny", "lift", "put", "host", "dig", "again"]
const DIG: int = 2   ## столько клеток выкапываем под могилкой хозяина игры


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var fc: Vector2i = flat_cell()
	if p0 == null or fc.x < 0:
		ok("прокси клиента и ровное место есть", false, str(fc))
		await barrier("plan")
		for b in STEPS:
			await barrier(b)
		finish()
		return
	p0.invuln = 1.0e9
	player.invuln = 1.0e9
	World.set_graves([])
	ok("Аня на ровном месте", await teleport_proxy(p0, _stand(fc)))
	var mine: Vector2i = fc + Vector2i(1, 0)
	var other: Vector2i = fc + Vector2i(3, 0)
	var spot: Vector2i = fc + Vector2i(5, 0)
	World.add_grave(Graves.make(World.cell_to_world(mine), String(p0.nick), 0, Game.day_number, "fall"))
	World.add_grave(Graves.make(World.cell_to_world(other), player.grave_nick(), 1, Game.day_number, "fall"))
	share_put("plan", {"mine": mine, "other": other, "spot": spot})
	await barrier("plan")
	# X Ани по могилке хозяина игры.
	await barrier("deny")
	ok("хост: X Ани по могилке хозяина игры — не взята", not World.graves[1].has("lift")
			and not World.graves[0].has("lift"), str(World.graves))
	# X Ани по своей.
	await barrier("lift")
	var lifted: bool = await wait_until(func() -> bool:
		return String(World.graves[0].get("lift", "")) == String(p0.nick), WAIT)
	var node: Node2D = World.grave_node(0)
	ok("хост: X Ани по своей могилке — в лапах у Ани, могилка едет над прокси", lifted and node != null
			and node.global_position.distance_to(p0.global_position + Vector2(0.0, -18.0)) < 4.0, str(World.graves[0]))
	# X Ани по земле.
	await barrier("put")
	ok("хост: X Ани по земле — могилка на новом месте", not World.graves[0].has("lift")
			and int(World.graves[0]["x"]) == spot.x and int(World.graves[0]["y"]) == spot.y, str(World.graves[0]))
	# Хозяин игры — X по могилке Ани.
	player.global_position = _stand(spot + Vector2i(-1, 0))
	player.vel = Vector2.ZERO
	await wait(0.3)
	aim(World.grave_node(0).global_position + Vector2(0.0, -8.0))
	await wait(0.1)
	await tap(KEY_X)
	await wait(0.2)
	ok("хозяин игры X по могилке Ани — не взял: в игре по сети только свою", not World.graves[0].has("lift")
			and notes_with("переносят только свою") >= 1, "заметок %d" % notes_with("переносят только свою"))
	player.global_position = _stand(fc + Vector2i(-2, 0))
	player.vel = Vector2.ZERO
	await barrier("host")
	# Под могилкой хозяина игры выкопали землю. Дно — каменное: своих пещер под ним нет.
	for dx in [-1, 0, 1]:
		World.set_tile(other.x + dx, other.y + DIG + 1, IDs.T.STONE)
	for dy in range(1, DIG + 1):
		World.set_tile(other.x, other.y + dy, IDs.T.AIR)
	ok("хост: землю под могилкой выкопали — она на дне ямы", await wait_until(
			_on_floor.bind(other + Vector2i(0, DIG)), WAIT), str(World.graves[1]))
	await barrier("dig")
	# Аня снова берёт могилку и выходит из игры.
	var last: Vector2i = World.world_to_cell(p0.global_position)
	await barrier("again", -1, 60.0)
	ok("хост: Аня снова взяла могилку", String(World.graves[0].get("lift", "")) == String(p0.nick), str(World.graves[0]))
	await wait_exit([0], 20.0)
	var left: bool = await wait_until(func() -> bool: return Net.peers.size() == 1, 25.0)
	ok("хост: Аня ушла с могилкой в лапах — могилка встала там, где Аня была", left
			and not World.graves[0].has("lift") and absi(int(World.graves[0]["x"]) - last.x) <= 1
			and int(World.graves[0]["y"]) == fc.y, str(World.graves[0]))
	World.set_graves([])
	share_clear(["plan"])
	finish()


## Могилка хозяина игры (1) стоит в клетке c и уже долетела.
func _on_floor(c: Vector2i) -> bool:
	var n: Node2D = World.grave_node(1)
	return World.graves.size() == 2 and int(World.graves[1]["x"]) == c.x and int(World.graves[1]["y"]) == c.y \
			and n != null and absf(n.global_position.y - float((c.y + 1) * World.TILE)) < 0.5


func _stand(c: Vector2i) -> Vector2:
	return Vector2(float(c.x * World.TILE) + 8.0, float((c.y + 1) * World.TILE) - 11.5)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("spot"):
		ok("c0: план получен", false)
		for b in STEPS:
			await barrier(b)
		finish()
		return
	var mine: Vector2i = plan["mine"]
	var other: Vector2i = plan["other"]
	var spot: Vector2i = plan["spot"]
	var me: String = player.grave_nick()
	var synced: bool = await wait_until(func() -> bool: return World.graves.size() == 2, WAIT)
	ok("c0: обе могилки пришли с хоста", synced)
	# X по могилке хозяина игры.
	aim(World.cell_to_world(other))
	await wait(0.2)
	await tap(KEY_X)
	var told: bool = await wait_until(func() -> bool: return notes_with("переносят только свою") >= 1, WAIT)
	ok("c0: X по могилке хозяина игры — сказано, что по сети переносят только свою", told)
	await barrier("deny")
	# X по своей.
	aim(World.cell_to_world(mine))
	await wait(0.2)
	await tap(KEY_X)
	var held: bool = await wait_until(_in_paws.bind(me), WAIT)
	await wait(0.3)
	ok("c0: своя могилка в лапах — едет над героем, плашка говорит, как поставить", held
			and UI.hud.hint_text == HUD.HINT_GRAVE_CARRY, UI.hud.hint_text)
	await barrier("lift")
	# X по земле в стороне.
	aim(World.cell_to_world(spot))
	await wait(0.2)
	await tap(KEY_X)
	var put: bool = await wait_until(_stands_at.bind(spot), WAIT)
	ok("c0: X по земле — могилка на новом месте и у клиента, «в лапах» больше нет", put,
			str(World.graves[0]) if not World.graves.is_empty() else "")
	await barrier("put")
	await barrier("host")
	await barrier("dig")
	ok("c0: землю под могилкой хозяина игры выкопали — и у клиента она на дне", await wait_until(
			_on_floor.bind(other + Vector2i(0, DIG)), WAIT),
			str(World.graves[1]) if World.graves.size() == 2 else "")
	# Телефон: плашка «Забрать» и тап по земле шлют хосту X над клеткой (TouchControls._x_at).
	# Нажатие одно: второе поставило бы могилку обратно, едва она оказалась в лапах.
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	ok("c0: сенсорное управление на месте", tc != null)
	if tc != null:
		clear_input()
		tc.set_enabled(true)
		await wait(0.3)
		tc._x_at(player, spot, true)
		var again: bool = await wait_until(_lifted.bind(me), WAIT)
		await wait(1.0)
		ok("c0: телефон — «Забрать» дошло до хоста одним нажатием: могилка в лапах и обратно не встала",
				again and _lifted(me), str(World.graves[0]) if not World.graves.is_empty() else "")
		tc._x_at(player, mine, true)
		var back: bool = await wait_until(_stands_at.bind(mine), WAIT)
		await wait(1.0)
		ok("c0: телефон — тап по земле поставил могилку, и она стоит", back and _stands_at(mine),
				str(World.graves[0]) if not World.graves.is_empty() else "")
		# Снова в лапы — и выйти из игры.
		tc._x_at(player, mine, true)
		var third: bool = await wait_until(_lifted.bind(me), WAIT)
		ok("c0: могилка снова в лапах", third)
		tc.set_enabled(false)
	await barrier("again")
	finish()


## Клиент: могилка 0 в лапах у героя с ником me и едет над своим героем.
func _in_paws(me: String) -> bool:
	var n: Node2D = World.grave_node(0)
	return World.graves.size() == 2 and String(World.graves[0].get("lift", "")) == me and n != null \
			and n.global_position.distance_to(player.global_position + Vector2(0.0, -18.0)) < 4.0


## Клиент: могилка 0 стоит в клетке c, её никто не несёт.
func _stands_at(c: Vector2i) -> bool:
	return World.graves.size() == 2 and not World.graves[0].has("lift") and int(World.graves[0]["x"]) == c.x \
			and int(World.graves[0]["y"]) == c.y


## Клиент: могилку 0 несёт герой с ником me.
func _lifted(me: String) -> bool:
	return World.graves.size() == 2 and String(World.graves[0].get("lift", "")) == me

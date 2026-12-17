extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_bakery: пекарня по сети (#1203, docs/cats.md «Пекарня»).
##
## Всё считает хост. Хост ставит у героя клиента печку и даёт ему муку и уголь. Клиент берёт
## муку в лапу — его подсказка у печки зовёт печь хлеб (лапа своего героя); E клиента у хоста
## переводит печку на хлеб: выбранную ячейку прокси хост знает из пакета ввода. Клиент видит,
## что печка печёт хлеб (второй байт записи сети печки), и получает хлеб. Потом — кокос в лапе:
## печка переходит на печенье, клиенту приходит горсть.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "oven", "bread", "cookie_set", "cookie", "done"]


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _give(p: Player, items: Dictionary) -> void:
	for s in p.inv.slots:
		s.take(s.count)
	for id in items:
		p.inv.add(int(id), int(items[id]))


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var spot: Vector2i = flat_cell()
	if p0 == null or spot.x < 0:
		ok("прокси клиента и ровная площадка есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	p0.invuln = 1.0e9
	ok("клиент у места печки", await teleport_proxy(p0, World.cell_to_world(spot)))
	var oven_c: Vector2i = spot + Vector2i(2, 0)
	World.set_tile(oven_c.x, oven_c.y, IDs.T.AIR)
	MachineBase.place_machine("Oven", oven_c)
	var oven: Oven = World.machines.get(oven_c) as Oven
	share_put("plan", {"oven": [oven_c.x, oven_c.y]})
	await barrier("plan")

	# --- 1. Мука в лапе клиента — хлеб.
	_give(p0, {IDs.I.FLOUR: Balance.BREAD_FLOUR, IDs.I.COAL: Balance.BREAD_COAL})
	await barrier("oven")
	await barrier("bread", -1, 60.0)
	ok("хост: E клиента с мукой в лапе перевёл печку на хлеб — хлеб у клиента", oven != null and oven.bake == Oven.BREAD
			and oven.made == 1 and p0.inv.count_of(IDs.I.BREAD) == 1 and p0.inv.count_of(IDs.I.FLOUR) == 0
			and p0.inv.count_of(IDs.I.COAL) == 0, "печёт %d, испечено %d, хлеба у клиента %d" % [oven.bake if oven != null else -1,
			oven.made if oven != null else -1, p0.inv.count_of(IDs.I.BREAD)])

	# --- 2. Кокос в лапе клиента — печенье.
	_give(p0, {IDs.I.FLOUR: Balance.COOKIE_FLOUR, IDs.I.COCONUT: Balance.COOKIE_COCONUT, IDs.I.COAL: Balance.COOKIE_COAL})
	await barrier("cookie_set")
	await barrier("cookie", -1, 60.0)
	ok("хост: кокос в лапе клиента — печка печёт печенье, у клиента горсть", oven != null and oven.bake == Oven.COOKIE
			and oven.made == 2 and p0.inv.count_of(IDs.I.COOKIE) == Balance.COOKIE_OUT,
			"печенья у клиента %d" % p0.inv.count_of(IDs.I.COOKIE))
	await barrier("done", -1, 40.0)
	share_clear(["plan"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)


func _select(id: int) -> void:
	for k in player.inv.hotbar_size:
		if int(player.inv.slots[k].id) == id and not player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


## Лапой — предмет id, прицел — на печку; ждём подсказку hint и жмём E.
func _bake_with(oven_c: Vector2i, id: int, hint: String) -> bool:
	_select(id)
	aim(World.cell_to_world(oven_c))
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with(hint), 6.0)
	UI.hud.clear_notes()
	await _press_e()
	return hinted


func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("oven"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var oven_c: Vector2i = Vector2i(int(plan["oven"][0]), int(plan["oven"][1]))
	ok("c0: печка пришла клиенту", await wait_until(func() -> bool: return World.machines.get(oven_c) is Oven, WAIT))
	var oven: Oven = World.machines.get(oven_c) as Oven

	# --- 1. Хлеб.
	await barrier("oven", -1, 40.0)
	var packed: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FLOUR) == Balance.BREAD_FLOUR and player.inv.count_of(IDs.I.COAL) == Balance.BREAD_COAL, WAIT)
	var hinted: bool = await _bake_with(oven_c, IDs.I.FLOUR, "[E] — хлеб: мука × %d, уголь" % Balance.BREAD_FLOUR)
	ok("c0: мука в лапе — подсказка у печки зовёт печь хлеб", packed and hinted, "«%s»" % UI.hud.hint_text)
	var hot: bool = await wait_until(func() -> bool:
		return oven != null and oven.baking and oven.bake == Oven.BREAD and oven.in_oven == Oven.BREAD, WAIT)
	ok("c0: E — печка у клиента печёт хлеб, подсказка и строка о нём", hot and note_has("Заложено! Хлеб испечётся")
			and await wait_until(func() -> bool: return String(UI.hud.hint_text).contains("Хлеб печётся"), 4.0),
			"«%s»" % UI.hud.hint_text)
	var bread: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.BREAD) == 1, Balance.OVEN_BAKE_TIME + 8.0)
	ok("c0: хлеб испёкся и попал в рюкзак клиента", bread, "хлеба %d" % player.inv.count_of(IDs.I.BREAD))
	await barrier("bread")

	# --- 2. Печенье.
	await barrier("cookie_set", -1, 40.0)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.COCONUT) == Balance.COOKIE_COCONUT, WAIT)
	var asked: bool = await _bake_with(oven_c, IDs.I.COCONUT, "[E] — печенье: мука, кокос, уголь")
	var turned: bool = await wait_until(func() -> bool: return oven != null and oven.bake == Oven.COOKIE, WAIT)
	ok("c0: кокос в лапе — подсказка про печенье, печка у клиента перешла на него", got and asked and turned,
			"«%s»" % UI.hud.hint_text)
	var cookies: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.COOKIE) == Balance.COOKIE_OUT,
			Balance.OVEN_BAKE_TIME + 8.0)
	ok("c0: горсть печенья — в рюкзаке клиента", cookies, "печенья %d" % player.inv.count_of(IDs.I.COOKIE))
	await barrier("cookie")
	clear_input()
	await barrier("done")
	finish()

extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_basketball: баскетбол по сети (docs/adr/0022-toy-ball.md, этап 7; #1533).
##
## Всё считает хост. Он ставит кольцо в шести клетках от героя клиента и кладёт ему в рюкзак мяч.
## Клиент показывает на кольцо и бросает правой кнопкой мыши: у хоста мяч летит дугой и падает в
## кольцо — попадание считает хост. Клиент видит мяч-марионетку — баскетбольный (флаг строки
## Msg.MOBS), счёт над щитом и «ПОПАЛ!» (по номеру попадания в записи постройки); ему сказано, кто
## бросил. Потом хост ставит героя клиента к кольцу, клиент жмёт E — счёт обнуляет хост, клиент
## видит ноль.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "placed", "scored", "near", "reset", "done"]


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _hoop_at(c: Vector2i) -> ToyHoop:
	return World.machines.get(c) as ToyHoop


func _balls() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group(ToyBall.GROUP):
		if is_instance_valid(n) and not n.is_queued_for_deletion():
			out.append(n)
	return out


func _ball() -> ToyBall:
	var all: Array = _balls()
	return all[0] if not all.is_empty() else null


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
	# Кольцо — в шести клетках левее героя клиента и смотрит вправо, на него.
	var cell: Vector2i = spot + Vector2i(-2, 0)
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot + Vector2i(4, 0))))
	var placed: bool = ToyHoop.room_ok(cell) and MachineBase.place_machine("Hoop", cell)
	var hoop: ToyHoop = _hoop_at(cell)
	ok("хост: кольцо встало в шести клетках от героя клиента", placed and hoop != null and hoop.open_side() == 1)
	if hoop == null:
		await _skip(BARS)
		finish()
		return
	while p0.inv.count_of(IDs.I.BASKETBALL) > 0:
		p0.inv.remove_id(IDs.I.BASKETBALL, 1)
	p0.inv.add(IDs.I.BASKETBALL, 1)
	share_put("plan", {"cell": [cell.x, cell.y]})
	await barrier("plan")
	await barrier("placed", -1, 40.0)

	# --- 1. Клиент показывает на кольцо и бросает: попадание считает хост.
	var scored: bool = await wait_until(func() -> bool: return hoop.score == 1, 15.0)
	var ball: ToyBall = _ball()
	ok("хост: клиент показал на кольцо и бросил — мяч упал в кольцо, счёт один", scored and hoop.hit_seq == 1
			and p0.balls_thrown == 1 and p0.inv.count_of(IDs.I.BASKETBALL) == 0,
			"счёт %d, бросков %d, мячей в рюкзаке %d" % [hoop.score, p0.balls_thrown, p0.inv.count_of(IDs.I.BASKETBALL)])
	ok("хост: мяч в мире — баскетбольный, считает его хост, бросил герой клиента", ball != null and ball.basket
			and not ball.net_puppet and ball.paint == 0 and ball.last_toucher == p0)
	await barrier("scored", -1, 40.0)

	# --- 2. Клиент обнуляет счёт клавишей E: мяч убран, герой клиента стоит у кольца.
	for b in _balls():
		(b as Node).queue_free()
	ok("клиент у кольца", await teleport_proxy(p0, World.cell_to_world(cell + Vector2i(2, 0))))
	await barrier("near", -1, 40.0)
	await barrier("reset", -1, 40.0)
	ok("хост: E клиента у кольца обнулил счёт", hoop.score == 0, "счёт %d" % hoop.score)
	World.machines.erase(cell)
	hoop.queue_free()
	await barrier("done", -1, 40.0)
	share_clear(["plan"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("cell"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var cell: Vector2i = Vector2i(int(plan["cell"][0]), int(plan["cell"][1]))
	UI.hud.clear_notes()
	var seen: bool = await wait_until(func() -> bool: return _hoop_at(cell) != null, WAIT)
	var hoop: ToyHoop = _hoop_at(cell)
	ok("c0: кольцо хоста видно клиенту, счёт ноль, смотрит вправо", seen and hoop != null and hoop.score == 0 and hoop.open_side() == 1)
	if hoop == null:
		await _skip(BARS.slice(1))
		finish()
		return
	# Первая запись постройки дошла: дальше смена номера попадания — это попадание, а не вход в мир.
	await wait_until(func() -> bool: return hoop._seq_seen >= 0, WAIT)
	ok("c0: мяч от хоста — в рюкзаке", await wait_until(func() -> bool: return player.inv.count_of(IDs.I.BASKETBALL) == 1, WAIT))
	var slot: int = slot_of(IDs.I.BASKETBALL)
	if slot < 0 or slot >= player.inv.hotbar_size:
		ok("c0: мяч лежит в хотбаре", false, "ячейка %d" % slot)
		await _skip(BARS.slice(1))
		finish()
		return
	await barrier("placed")

	# --- 1. Бросок в кольцо.
	player.inv.selected = slot
	await wait(0.3)
	aim(hoop.ring_center())
	var told: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == HUD.HINT_THROW_BASKET, WAIT)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	var thrown: bool = await wait_until(func() -> bool:
		return _balls().size() == 1 and player.inv.count_of(IDs.I.BASKETBALL) == 0, WAIT)
	var ball: ToyBall = _ball()
	ok("c0: с мячом в лапе подсказка говорит, как бросать; бросил — мяч в мире, в рюкзаке его нет", told and thrown and ball != null,
			"«%s», мячей %d, в рюкзаке %d" % [UI.hud.hint_text, _balls().size(), player.inv.count_of(IDs.I.BASKETBALL)])
	ok("c0: у клиента мяч — марионетка, и она баскетбольная: флаг дошёл в строке хоста", ball != null and ball.net_puppet
			and await wait_until(func() -> bool: return is_instance_valid(ball) and ball.basket, WAIT)
			and ball.item_id() == IDs.I.BASKETBALL)
	var flashed: bool = await wait_until(func() -> bool: return hoop._flash > 0.0, WAIT)
	ok("c0: попал — над щитом «ПОПАЛ!», счёт один", flashed and await wait_until(func() -> bool: return hoop.score == 1, 4.0),
			"счёт %d" % hoop.score)
	ok("c0: клиенту сказано, кто бросил и какой счёт", await wait_until(func() -> bool: return note_has("Попал! Бросок"), 4.0)
			and note_has("В этом кольце уже 1."), _notes())
	await barrier("scored")

	# --- 2. E у кольца: счёт обнуляет хост.
	await barrier("near", -1, 40.0)
	await wait(Balance.HOOP_FLASH + 0.3)
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(hoop.global_position)
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("Кольцо · попаданий 1"), WAIT)
	UI.hud.clear_notes()
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	var zero: bool = await wait_until(func() -> bool: return hoop.score == 0, WAIT)
	ok("c0: у кольца подсказка называет счёт; E — счёт ноль и у клиента, ему сказано", hinted and zero
			and await wait_until(func() -> bool: return note_has("Счёт этого кольца обнулён"), 4.0),
			"«%s», счёт %d | %s" % [UI.hud.hint_text, hoop.score, _notes()])
	await barrier("reset")
	await barrier("done", -1, 40.0)
	finish()


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)

extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_mail (docs/workers.md § 5, этап 4 хозяйства): почтовая ракета героя клиента.
##
## Почту считает хост: заказы, спрос, полёт. Хост ставит клиенту площадку с сундуком и кладёт
## в сундук заказанные брёвна и уголь на старт. Клиент видит доску заказов (первый — готов) и
## по E слышит, что просит край. Рассвет: ракета улетает — клиент видит взлёт и «в пути»;
## следующий рассвет: ракета вернулась, письмо хозяину, рыбки в ящике; E клиента забирает их
## в его кошелёк.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "seen", "away", "back", "taken", "done"]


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
	Game.farm.clear()
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	var uid: int = WormPets.uid_of(p0)
	var pad_c: Vector2i = spot + Vector2i(1, 0)
	var chest_c: Vector2i = spot + Vector2i(2, 0)
	MachineBase.place_machine("Mail", pad_c)
	MachineBase.place_machine("Chest", chest_c)
	var pad: MailPad = World.machines.get(pad_c) as MailPad
	var chest: Chest = World.machines.get(chest_c) as Chest
	pad.stamp(p0)
	await wait(0.8)
	Mail.state(uid)["orders"] = [[Biomes.SNOW, IDs.I.LOG, 30, 4], [Biomes.HELL, IDs.I.LAMP, 7, 4], [Biomes.CITY, IDs.I.FLOWER, 30, 4]]
	chest.receive_item(IDs.I.LOG, 30)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	await wait(0.8)
	ok("хост: площадка клиента готова — три заказа, первый лежит в сундуке", pad.is_owner(p0) and pad.why == MailPad.Why.READY
			and pad.orders.size() == 3 and (int(pad.orders[0][4]) & MailPad.OF_READY) != 0, str(pad.orders))
	share_put("plan", {"pad": [pad_c.x, pad_c.y]})
	await barrier("plan")
	await barrier("seen", -1, 40.0)

	# --- Рассвет: ракета улетает.
	Game.day_number += 1
	var gone: bool = await wait_until(func() -> bool: return bool(Mail.state(uid)["away"]), WAIT)
	ok("хост: на рассвете ракета клиента улетела с брёвнами", gone and chest.is_empty() and int(Mail.state(uid)["due"]) == 4,
			"везёт %d" % int(Mail.state(uid)["due"]))
	await barrier("away", -1, 40.0)

	# --- Следующий рассвет: вернулась с рыбками.
	Game.day_number += 1
	var back: bool = await wait_until(func() -> bool: return not bool(Mail.state(uid)["away"]) and int(Mail.state(uid)["till"]) == 4, WAIT)
	ok("хост: ракета вернулась — рыбки в почтовом ящике", back, "в ящике %d" % int(Mail.state(uid)["till"]))
	await barrier("back", -1, 40.0)
	await barrier("taken", -1, 40.0)
	ok("хост: клиент забрал рыбки из ящика", int(Mail.state(uid)["till"]) == 0)
	await barrier("done")
	Game.farm.clear()
	share_clear(["plan"])
	finish()


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("pad"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var pad_c: Vector2i = Vector2i(int(plan["pad"][0]), int(plan["pad"][1]))
	ok("c0: площадка пришла клиенту", await wait_until(func() -> bool: return World.machines.get(pad_c) is MailPad, WAIT))
	var pad: MailPad = World.machines.get(pad_c) as MailPad
	if pad == null:
		await _skip(BARS.slice(1))
		finish()
		return
	var seen: bool = await wait_until(func() -> bool: return pad.orders.size() == 3 and pad.mine(player), WAIT)
	ok("c0: доска заказов пришла с хоста: Снегу — брёвна, уже в сундуке", seen and String(pad.orders[0][0]) == Biomes.SNOW
			and int(pad.orders[0][1]) == IDs.I.LOG and int(pad.orders[0][2]) == 30 and int(pad.orders[0][3]) == 4
			and (int(pad.orders[0][4]) & MailPad.OF_READY) != 0 and (int(pad.orders[1][4]) & MailPad.OF_READY) == 0, str(pad.orders))
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(World.cell_to_world(pad_c))
	var at_pad: bool = await wait_until(func() -> bool: return _targets(pad_c), 3.0)
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("[E] — почта"), 3.0)
	await _press_e()
	var told: bool = await wait_until(func() -> bool: return note_has("Снегу нужно: Бревно × 30"), WAIT)
	ok("c0: цель E — площадка, E говорит, что просит край", at_pad and hinted and told and note_has("уже лежит в сундуке"),
			"«%s»" % UI.hud.hint_text)
	await barrier("seen")

	# --- Улетела.
	await barrier("away", -1, 40.0)
	var away: bool = await wait_until(func() -> bool: return pad.away, WAIT)
	ok("c0: ракета улетела — у клиента взлёт, «в пути» и строка хозяину", away and note_has("Ракета улетела: Снегу — Бревно × 30")
			and await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("[E] — ракета в пути"), 3.0),
			"«%s»" % UI.hud.hint_text)

	# --- Вернулась.
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	await barrier("back", -1, 40.0)
	var back: bool = await wait_until(func() -> bool: return not pad.away and pad.till == 4, WAIT)
	var hint_take: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("[E] — забрать рыбки из ящика: 4"), 3.0)
	ok("c0: ракета вернулась — письмо из Снега, рыбки в ящике, подсказка зовёт забрать", back and hint_take
			and note_has("Письмо из Снега"), "«%s»" % UI.hud.hint_text)
	await _press_e()
	var paid: bool = await wait_until(func() -> bool: return Profile.read_fish() == fish0 + 4 and pad.till == 0, WAIT)
	ok("c0: E забирает рыбки в свой кошелёк", paid, "рыбок %d → %d, в ящике %d" % [fish0, Profile.read_fish(), pad.till])
	Game.fish_in_scenario = false
	await barrier("taken")
	clear_input()
	await barrier("done")
	finish()


func _targets(c: Vector2i) -> bool:
	var tg: Dictionary = player.interact_target()
	return String(tg.get("kind", "")) == Player.ET_STALL and tg.get("cell", Vector2i(-1, -1)) == c


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)

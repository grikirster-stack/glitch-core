extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_mail (docs/workers.md § 5, этап 4 хозяйства): почтовая ракета героя клиента.
##
## Почту считает хост: заказы, спрос, полёт. Хост ставит клиенту площадку с сундуком и кладёт
## в сундук заказанные брёвна и уголь на старт. Клиент видит доску заказов (первый — готов) и
## по E слышит, что просит край. Рассвет: ракета улетает — клиент видит взлёт и «в пути»;
## следующий рассвет: ракета вернулась, письмо хозяину, рыбки в ящике; E клиента забирает их
## в его кошелёк. Полный ящик удерживает остаток и не посылает новый груз.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const WAIT: float = 10.0
const JOIN_WAIT: float = 150.0
const LOAD_WAIT: float = 35.0
const BARS: Array[String] = ["plan", "seen", "away", "back", "taken", "queued", "forecast", "full", "cleared", "done"]


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var joined: bool = await wait_players(1 + clients, JOIN_WAIT)
	ok("хост + клиент вошли", joined)
	if not joined or not await barrier("in", clients, LOAD_WAIT):
		finish()
		return
	ok("прокси клиента с вводом", await wait_proxies(clients, WAIT))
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
	# С полным ящиком возврат не начислит ни одной рыбки. Личная таблица всё равно должна обновиться.
	var own_uid: int = WormPets.uid_of(player)
	ok("оба почтовых хозяйства вступили в ярмарку", Game.fair.command(player, Fair.Act.JOIN)["ok"]
			and Game.fair.command(p0, Fair.Act.JOIN)["ok"])
	var own_id: int = Game.fair.view(player).get("id", 0)
	var guest_id: int = Game.fair.view(p0).get("id", 0)
	ok("начали мирную вражду до возврата ракеты", Game.fair.command(player, Fair.Act.INVITE, guest_id)["ok"]
			and Game.fair.command(p0, Fair.Act.ACCEPT, own_id)["ok"])
	var mailbox: Dictionary = Mail.state(uid)
	mailbox["orders"] = [[Biomes.SNOW, IDs.I.LOG, 30, 5]]
	mailbox["demand"][IDs.I.LOG] = 1.0
	chest.receive_item(IDs.I.LOG, 30)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)
	pad._refresh()   # настоящий старт с сегодняшнего рассвета
	Game.fair.record(own_uid, "fish", 3)
	Game.fair.record(own_uid, "pay", 1)
	mailbox["till"] = Balance.MAIL_TILL
	mailbox["orders"] = [[Biomes.SNOW, IDs.I.LOG, 30, 4]]
	chest.receive_item(IDs.I.LOG, 30)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	Game.fair.mail_view_changed(uid)
	var current_host: Dictionary = Game.fair.view(player)
	var current_guest: Dictionary = Game.fair.view_for_peer(p0.peer_id)
	ok("рейс на завтра виден только владельцу, денег в раунде пока нет",
			current_guest.get("mail_return") == Vector2i(5, 0) and not current_guest.has("mail_waiting")
			and current_guest.get("cash", []) == [0, 0, 0, 0] and not current_host.has("mail_return")
			and current_host.get("rows", []).all(func(row: Dictionary) -> bool: return not row.has("mail_return")),
			str([mailbox["day"], Game.day_number, mailbox["due"], current_guest.get("mail_return")]))
	await barrier("queued", clients, 40.0)
	await barrier("forecast", clients, 40.0)
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)
	var full: bool = await wait_until(func() -> bool: return pad.till == Balance.MAIL_TILL and not pad.away, WAIT)
	ok("хост: пять рыбок отложены, готовый груз и уголь не тронуты", full and mailbox.get("waiting", 0) == 5
			and chest_count(chest, IDs.I.LOG) == 30 and chest_count(chest, IDs.I.COAL) == Balance.MAIL_FUEL)
	var own: Dictionary = Game.fair.view(player)
	var guest: Dictionary = Game.fair.view(p0)
	ok("остаток виден только владельцу и ещё ничего не начислил", guest.get("mail_waiting", 0) == 5
			and not guest.has("mail_return") and guest.get("cash", []) == [0, 0, 0, 0]
			and Game.fair.view_for_peer(p0.peer_id) == guest
			and not own.has("mail_waiting") and own.get("rows", []).all(func(row: Dictionary) -> bool:
				return not row.has("mail_waiting")))
	await barrier("full", clients, 40.0)
	await barrier("cleared", clients, 40.0)
	ok("хост: после двух выдач ящик пуст, в зачёт ушли пять рыбок ровно один раз",
			int(mailbox["till"]) == 0 and mailbox.get("waiting", -1) == 0
			and Game.fair.view(p0).get("cash", []) == [0, 0, 5, 0])
	await barrier("done")
	Game.farm.clear()
	share_clear(["plan"])
	finish()


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	var loaded: bool = await wait_until(func() -> bool: return Game.net_world != null and Game.net_world.is_joined, LOAD_WAIT)
	ok("клиент получил мир хоста", loaded)
	if not loaded or not await barrier("in", -1, LOAD_WAIT):
		finish()
		return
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
	await barrier("taken")
	await barrier("queued", -1, 40.0)
	ok("c0: до возврата виден рейс на завтра и путь к полному ящику, но не очки",
			await wait_until(_fair_mail_forecast.bind(pad_c), WAIT))
	await barrier("forecast")
	await barrier("full", -1, 40.0)
	var full: bool = await wait_until(func() -> bool: return pad.till == Balance.MAIL_TILL and not pad.away, WAIT)
	ok("c0: полный ящик виден в журнале по обычной сетевой записи", full
			and String(FarmBoard._mail(pad)["rows"][0]["text"]).contains("ящик полон"))
	var route: bool = await wait_until(_fair_mail_state.bind(pad_c, false), WAIT)
	ok("c0: возврат без начисления дал личный маршрут до почтовой площадки", route)
	await _press_e()
	var refill: bool = await wait_until(func() -> bool:
		return Profile.read_fish() == fish0 + 4 + Balance.MAIL_TILL and pad.till == 5, WAIT)
	ok("c0: первый сбор освобождает ящик, оставшиеся пять сразу появляются", refill)
	ok("c0: после выдачи план сменился на текущие очки", await wait_until(_fair_mail_state.bind(pad_c, true), WAIT))
	await _press_e()
	ok("c0: остаток получен один раз", await wait_until(func() -> bool:
		return Profile.read_fish() == fish0 + 4 + Balance.MAIL_TILL + 5 and pad.till == 0, WAIT))
	Game.fish_in_scenario = false
	await barrier("cleared")
	clear_input()
	await barrier("done")
	finish()


func _fair_mail_forecast(cell: Vector2i) -> bool:
	var view: Dictionary = Game.fair.view(player)
	if view.get("mail_return") != Vector2i(5, 0) or view.has("mail_waiting") or view.get("cash", []) != [0, 0, 0, 0]:
		return false
	var readout: bool = false
	var route: bool = false
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			readout = readout or row["text"] == "Рейс на рассвете: 5 рыбок; сейчас влезет 0."
			route = route or (row["cell"] == cell and row["text"] == "Освободи почтовый ящик до рассвета.")
	return readout and route


func _fair_mail_state(cell: Vector2i, collected: bool) -> bool:
	var view: Dictionary = Game.fair.view(player)
	if view.has("mail_return"):
		return false
	if collected:
		return not view.has("mail_waiting") and view.get("cash", []) == [0, 0, 5, 0] and not _fair_mail_tip(cell)
	return view.get("mail_waiting", 0) == 5 and view.get("cash", []) == [0, 0, 0, 0] and _fair_mail_tip(cell)


func _fair_mail_tip(cell: Vector2i) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if row["cell"] == cell and String(row["text"]).begins_with("Забери рыбок из ящика: до 5"):
				return true
	return false


func _targets(c: Vector2i) -> bool:
	var tg: Dictionary = player.interact_target()
	return String(tg.get("kind", "")) == Player.ET_STALL and tg.get("cell", Vector2i(-1, -1)) == c


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)

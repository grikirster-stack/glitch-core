extends "res://tools/mp/scenarios/mp_coop_base.gd"

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const JOIN_WAIT: float = 180.0
const LOAD_WAIT: float = 40.0


func run_host() -> void:
	if not await _guest_ready("хост и гость вошли", "loaded"):
		finish()
		return
	var synced: bool = await wait_proxies(1, 15.0)
	ok("прокси гостя готов", synced)
	if not synced:
		finish()
		return
	var guest: Player = hero_of(0)
	var uid: int = WormPets.uid_of(guest)
	var own: int = WormPets.uid_of(player)
	ok("хост записался", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	ok("гость не участвует без согласия", Game.fair.view(guest).is_empty())
	var wheat: int = guest.inv.count_of(IDs.I.WHEAT)
	var apples: int = guest.inv.count_of(IDs.I.APPLE)
	guest.inv.add(IDs.I.WHEAT, 4)
	var pond := {"wild": -1, "owner": own}
	ok("пруд хоста закрыт при хозяине, озеро открыто", own > 0 and NetLapse.pond_locked(pond, uid)
			and not NetLapse.pond_locked(pond, own) and not NetLapse.pond_locked({"wild": 1}, uid))
	await barrier("in")
	await barrier("joined")
	ok("двойной тап обменял один раз и только у гостя", guest.inv.count_of(IDs.I.WHEAT) == wheat + 2
			and guest.inv.count_of(IDs.I.APPLE) == apples + 1 and not Game.fair.view(player)["traded"])
	var other: int = Game.fair.view(guest).get("id", 0)
	ok("хост видит отдельный двор гостя", other > 3 and Game.fair.view(player)["rows"].size() == 4)
	ok("приглашение гостя", Game.fair.command(player, Fair.Act.INVITE, other)["ok"])
	ok("сам себе принять нельзя", not Game.fair.command(player, Fair.Act.ACCEPT, other)["ok"])
	await barrier("invited")
	await barrier("accepted")

	ok("дуэль доступна двум мирным хозяйствам", Game.fair.view(player)["raid_mode"] == Fair.RaidMode.SAFE
			and Game.fair.view(guest)["raid_mode"] == Fair.RaidMode.SAFE)
	ok("гость подтвердил, обмен закрыт", Game.fair.view(player)["phase"] == Fair.Phase.READY
			and not Game.fair.command(player, Fair.Act.TRADE)["ok"])
	for i in 3:
		if i > 0:
			Game.fair.record(own, "fish", 4)
			Game.fair.record(uid, "stall", 6)
			Farm.note(uid, "pay", 1)
		Game.day_number += 1
		Game.fair.dawn(Game.day_number)
	var mine: Dictionary = Game.fair.view(player)
	ok("хост проиграл 0–2, флажок только у гостя", mine["result"] == Fair.Result.LOST
			and mine["losses"] == 2 and mine["flags"] == 0 and Game.fair.view(guest).get("flags") == 1, str(mine))
	await barrier("result")
	await barrier("rematch")
	ok("гость предложил реванш", Game.fair.command(player, Fair.Act.ACCEPT, other)["ok"])
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))["game"]
	var common: Dictionary = Save.gather_join()
	var personal: Dictionary = Save.gather_join(guest.peer_id)
	ok("в общем снимке нет данных участников", not common["game"].has("network_fair") and not common.has("fair_view"))
	ok("в снимке гостя только его таблица", not personal["game"].has("network_fair")
			and personal.get("fair_view") == Game.fair.view(guest) and personal.get("fair_view") != Game.fair.view(player))
	Game.fair = Fair.new()
	Game.fair.sites.restore(saved["fair_sites"])
	Game.fair.restore(saved["network_fair"])
	ok("пара и флажок загружены из файла мира", Game.fair.view(guest).get("id") == other
			and Game.fair.view(guest).get("flags") == 1 and Game.fair.view(player).get("phase") == Fair.Phase.READY
			and Game.fair.sites.lots.size() == 2)
	Game.fair.disconnect_hero(guest)
	ok("после отключения по старому номеру таблица недоступна", Game.fair.view_for_peer(guest.peer_id).is_empty())
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)
	Game.fair.record(uid, "stall", 5)
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)
	ok("смена без хозяина засчитана, пара не распалась", Game.fair.view(guest).get("wins") == 1
			and Game.fair.view(player).get("losses") == 1 and Game.fair.runs_shop(uid))
	Game.fair.reconnect(guest)
	ok("снова тот же двор", Game.fair.view(guest).get("id") == other and not Game.fair.runs_shop(uid))
	await barrier("back")
	await barrier("read_score")

	# Хост позади 0–1: мир сейчас — это сдача (NeighborFair.forfeits). Гостю победа и второй флажок.
	ok("хост позади 0–1 сдаётся: ему поражение, гостю победа и второй флажок", Fair.forfeits(Game.fair.view(player))
			and Game.fair.command(player, Fair.Act.PEACE, other)["ok"] and Game.fair.view(player)["result"] == Fair.Result.LOST
			and Game.fair.view(guest)["result"] == Fair.Result.WON and Game.fair.view(guest)["flags"] == 2,
			"флажков у гостя %d" % int(Game.fair.view(guest)["flags"]))
	ok("хост может предложить новую дуэль", Game.fair.command(player, Fair.Act.INVITE, other)["ok"])
	await barrier("declined")
	ok("гость отклонил вызов — хосту строка в ленте", await wait_until(func() -> bool:
		return notes_with("Вызов отклонён · ") >= 1, 6.0), "строк %d" % notes_with("Вызов"))
	ok("отказ не записывает мир или поражение", Game.fair.view(player)["phase"] == Fair.Phase.FREE
			and Game.fair.view(player)["result"] == Fair.Result.NONE and Game.fair.view(guest)["flags"] == 2)
	await _alarm_and_raid(guest, other)
	if not await _guest_ready("гость снова на связи", "returned"):
		finish()
		return
	ok("вернулся тот же игрок", await wait_proxies(1, 15.0))
	ok("хост снова видит хозяина", not Game.fair.runs_shop(uid))
	await barrier("done", 1, 45.0)
	ok("просьба гостя выйти ничего не изменила: вражда идёт, в таблице четверо", Game.fair.view(player)["phase"] == Fair.Phase.READY
			and Game.fair.view(player)["rows"].size() == 4, "дворов %d" % Game.fair.view(player)["rows"].size())
	finish()


## Рукопожатие и применение снимка проверяются раздельно: первый запуск бывает долгим.
func _guest_ready(label: String, phase: String) -> bool:
	var joined: bool = await wait_players(1 + clients, JOIN_WAIT)
	ok(label, joined)
	if not joined:
		return false
	return await barrier(phase, clients, LOAD_WAIT)


func _next_day(skipped: bool = false) -> void:
	Game.day_number += 1
	Game.fair.dawn(Game.day_number, skipped)


func _raid_row(hero: Player, id: int) -> Dictionary:
	for row in Game.fair.view(hero).get("rows", []):
		if row["id"] == id:
			return row
	return {}


func _saved_yard(id: int) -> Dictionary:
	for yard in Game.fair.save_state().get("yards", []):
		if yard["id"] == id:
			return yard
	return {}


func _enable_raids(guest: Player, other: int, bank: FishPail) -> void:
	ok("хост принимает риск на свой двор отдельной командой", Game.fair.command(player, Fair.Act.RAID_MODE, 1)["ok"]
			and Game.fair.view(player)["raid_mode"] == Fair.RaidMode.QUEUED)
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))["game"]["network_fair"]
	var loaded := Fair.new()
	loaded.restore(saved)
	ok("очередь включения переживает сохранение", loaded.view(player).get("raid_mode") == Fair.RaidMode.QUEUED)
	for yard in saved["yards"]:
		yard.erase("raid_mode")
		yard.erase("raid_rest")
	loaded.restore(saved)
	ok("прежние дворы сохраняют результаты и мирный режим", loaded.view(player).get("raid_mode") == Fair.RaidMode.SAFE
			and loaded.view(guest).get("raid_mode") == Fair.RaidMode.SAFE and loaded.view(guest).get("flags") == 2
			and not loaded.view(guest).get("raid_rest", false))
	_next_day(true)
	ok("пропущенный рассвет не открывает налёты", Game.fair.view(player)["raid_mode"] == Fair.RaidMode.QUEUED)
	_next_day()
	ok("после сыгранного рассвета хост согласен", Game.fair.view(player)["raid_mode"] == Fair.RaidMode.ON)
	Game.fair.disconnect_hero(guest)
	Game.time_of_day = Balance.NIGHT_START + 0.01
	var row: Dictionary = _raid_row(player, other)
	ok("чужого согласия нет: ни адреса копилки, ни налёта", row.get("away") == true
			and row.get("bank") == Vector2i(-1, -1) and not row.has("raid_mode")
			and not Game.fair.command(player, Fair.Act.RAID, other)["ok"] and bank.fish == 9)
	Game.fair.reconnect(guest)
	Game.time_of_day = 0.3
	await barrier("raid_choice")
	await barrier("raid_opted")
	ok("согласие гостя ещё ждёт рассвета", Game.fair.view(guest)["raid_mode"] == Fair.RaidMode.QUEUED)
	_next_day()
	ok("оба разрешили налёты", Game.fair.view(guest)["raid_mode"] == Fair.RaidMode.ON)


func _offline_sale(bank: FishPail) -> void:
	var uid: int = bank.owner_uid
	var at := bank.cell + Vector2i(2, 0)
	MachineBase.place_machine("Stall", at)
	MachineBase.place_machine("Chest", at + Vector2i.RIGHT)
	var shop: Stall = World.machines[at]
	var box: Chest = World.machines[at + Vector2i.RIGHT]
	box.owner_uid = uid
	shop.owner_uid = uid
	shop.seller.follow_stall()
	shop.seller.worker = 2
	shop.seller.paid_day = Game.day_number
	shop.seller._settle()
	Workers.forget_places()
	Workplace.stow(box, IDs.I.APPLE, 3)
	shop._refresh()
	var st: Dictionary = Farm.state(uid)
	st["streak"] = Balance.STALL_STREAK[0]
	st["half"] = 1
	# Цена 3 × 1,5 плюс полрыбки с прошлой продажи. Нужно пять свободных мест.
	var before: int = bank.fish
	bank.put(bank.room() - 4)
	var order: Dictionary = shop._arrive(IDs.I.APPLE, 3, 3)
	order["st"] = Stall.Cs.WAIT
	ok("без хозяина не отдаём товар за часть цены", not shop.seller_sell(order) and bank.room() == 4
			and st["half"] == 1 and st["streak"] == Balance.STALL_STREAK[0] and shop.goods(IDs.I.APPLE) == 3)
	bank.take(1)
	order = shop._arrive(IDs.I.APPLE, 3, 3)
	order["st"] = Stall.Cs.WAIT
	ok("вся выручка досталась отсутствующему хозяину", shop.seller_sell(order) and bank.room() == 0
			and order["pay"] == 5 and st["half"] == 0 and shop.goods(IDs.I.APPLE) == 0)
	shop.seller.worker = 0
	bank.take(bank.fish - before)


func _alarm_and_raid(guest: Player, other: int) -> void:
	var uid: int = WormPets.uid_of(guest)
	var own: int = WormPets.uid_of(player)
	var c := flat_cell()
	for entry in [["Pail", c], ["Pail", c + Vector2i.RIGHT], ["Guard", c + Vector2i.LEFT]]:
		MachineBase.place_machine(entry[0], entry[1])
	var bank: FishPail = World.machines[c]
	bank.stamp(guest)
	bank.put(9)
	var dest: FishPail = World.machines[c + Vector2i.RIGHT]
	dest.stamp(player)
	var guard: WorkGuard = World.machines[c + Vector2i.LEFT]
	guard.stamp(guest)
	Workers.forget_places()
	player.global_position = bank.global_position

	await _enable_raids(guest, other, bank)
	Game.time_of_day = Balance.NIGHT_START + 0.01
	ok("у хозяина на глазах напасть нельзя", not Game.fair.command(player, Fair.Act.RAID, other)["ok"])
	await barrier("check")
	ok("гость отключился, его двор остался", await wait_until(func() -> bool:
		return hero_of(0) == null and Game.fair.runs_shop(uid), 20.0))
	Game.time_of_day = 0.3
	_offline_sale(bank)
	ok("днём нападать нельзя", not Game.fair.command(player, Fair.Act.RAID, other)["ok"])
	Game.time_of_day = Balance.NIGHT_START + 0.01
	guard.worker = 1
	guard._settle()
	guard.paid_day = Game.day_number
	ok("дежурный сторож отогнал вора", not Game.fair.command(player, Fair.Act.RAID, other)["ok"])
	guard.worker = 0
	ok("вор подошёл", Game.fair.command(player, Fair.Act.RAID, other)["ok"])
	player.global_position += Vector2(6 * World.TILE, 0)
	Game.fair.tick(8.0)
	ok("ушёл от копилки — деньги остались", bank.fish == 9 and dest.fish == 0)
	player.global_position = bank.global_position

	ok("начатая попытка отменяется выключением режима", Game.fair.command(player, Fair.Act.RAID, other)["ok"]
			and Game.fair.command(player, Fair.Act.RAID_MODE, 0)["ok"])
	Game.fair.tick(8.0)
	# Вражды нет. Вызов соседа (NeighborFair._bot_calls) — только предложение, он ничего не запирает.
	ok("после отмены никто не теряет рыбок, адрес закрыт", bank.fish == 9 and dest.fish == 0
			and _raid_row(player, other).get("bank") == Vector2i(-1, -1) and Fair._free(Game.fair.view(player)))
	ok("нельзя повторно включить режим этой ночью", Game.fair.command(player, Fair.Act.RAID_MODE, 1)["ok"]
			and not Game.fair.command(player, Fair.Act.RAID, other)["ok"])
	_next_day()
	Game.time_of_day = Balance.NIGHT_START + 0.01
	guard.worker = 0
	bank.take(6)
	ok("при резерве в три рыбки налёта нет даже у копилки", not Game.fair.command(player, Fair.Act.RAID, other)["ok"]
			and _raid_row(player, other).get("bank") == Vector2i(-1, -1) and bank.fish == 3 and dest.fish == 0)
	bank.put(6)
	var scores: Array = Game.fair.view(player)["history"]
	var cash: Array = Game.fair.view(player)["cash"]
	var victim_before: Dictionary = Farm.ledger(uid, Game.day_number).duplicate(true)
	var victim_score: Dictionary = _saved_yard(other)
	ok("ночной налёт на двор без хозяина", Game.fair.command(player, Fair.Act.RAID, other)["ok"])
	Game.fair.tick(7.1)
	ok("деньги переведены один раз, вражда началась", bank.fish == 6 and dest.fish == 3
			and Game.fair.view(player)["phase"] == Fair.Phase.READY and not Game.fair.command(player, Fair.Act.RAID, other)["ok"])

	var victim_led: Dictionary = Farm.ledger(uid, Game.day_number)
	ok("потеря от налёта учтена один раз в чистом итоге, не приписана теням",
			victim_led["now"][Farm.LED_LOST] == victim_before["now"][Farm.LED_LOST]
			and int(victim_led["raid_now"]) == int(victim_before["raid_now"]) + 3
			and Farm.led_net(victim_led, "now") == Farm.led_net(victim_before, "now") - 3)
	var victim_after: Dictionary = _saved_yard(other)
	ok("налёт не меняет зачёт ни у нападавшего, ни у хозяина", Game.fair.view(player)["cash"] == cash
			and not victim_after.is_empty() and not victim_score.is_empty()
			and victim_after["cash"] == victim_score["cash"] and victim_after["history"] == victim_score["history"]
			and Game.fair.view(player)["history"] == scores)
	# Отдельная площадка над полем. У копилки могут быть дома с запретом взрыва.
	var base := Vector2i(12, 12)
	while base.x < World.W - 12 and Blast.refusal_pack(base + Vector2i(4, -1), Balance.BOMB_RADIUS + 1, uid) != "":
		base.x += 8
	for x in range(base.x - 2, base.x + 7):
		World.set_tile(x, base.y + 3, IDs.T.PLANKS)
	player.global_position = World.cell_to_world(base + Vector2i(2, 2))
	NetLapse.friends[uid] = [own]
	var sensors: Array = []
	var charges: Array = []
	for kind in ["Dynamite", "AtomBomb"]:
		MachineBase.place_machine("Ember", base)
		World.machines[base].add_coal(4)
		MachineBase.place_machine("Sensor", base + Vector2i.RIGHT)
		var sensor: BeamSensor = World.machines[base + Vector2i.RIGHT]
		sensors.append(sensor)
		sensor.placed_by = uid
		sensor.dir = BeamSensor.MODE_STRANGER
		ok("свой игрок не открывает луч", not sensor.triggered_now())
		var probe := BeamSensor.new()
		probe.apply_net_state(sensor.net_state())
		ok("пятый режим передаётся по сети", probe.dir == BeamSensor.MODE_STRANGER)
		probe.free()
		MachineBase.place_machine(kind, base + Vector2i(4, 0))
		var charge: Dynamite = World.machines[base + Vector2i(4, 0)]
		charge.placed_by = uid
		ok("взрыв в разрешённом месте", Blast.refusal_pack(charge.cell, charge.radius(), uid).is_empty())
		charges.append(charge)
		base.y -= 2
	await wait_until(func() -> bool: return charges[0].lit(), 0.4)
	ok("друг не зажёг заряды", charges[0].lights == 0 and charges[1].lights == 0)
	NetLapse.friends.erase(uid)
	ok("условие чужого игрока включилось", sensors[0].triggered_now() and sensors[1].triggered_now(), str([own, uid, player.global_position, sensors[1].global_position]))
	ok("оба фитиля зажёг луч от датчика чужого игрока", await wait_until(func() -> bool:
		return charges[0].lit() and charges[1].lit(), 1.8), str([base, player.global_position, sensors[0].on, sensors[0]._passed, charges[0].beam_on, charges[1].beam_on, sensors[1].on]))
	for charge in charges:
		charge.snuff()
	await wait_until(func() -> bool: return charges[0].lit(), 0.35)
	ok("постоянный свет повторно не поджигает", charges[0].lights == 1 and charges[1].lights == 1)
	ok("сходил в налёт — сразу запретить налёты нельзя", not Game.fair.command(player, Fair.Act.RAID_MODE, 0)["ok"]
			and Game.fair.view(player)["raid_mode"] == Fair.RaidMode.ON)
	var state: Dictionary = Save.decode(Save.encode(Save.gather()))["game"]["network_fair"]
	var sites: Dictionary = Game.fair.sites.lots
	Game.fair = Fair.new()
	Game.fair.sites.restore(sites)
	Game.fair.restore(state)
	player.global_position = bank.global_position

	ok("после загрузки сохраняются согласие и лимит налётов", Game.fair.runs_shop(uid)
			and Game.fair.view(player)["raid_mode"] == Fair.RaidMode.ON
			and uid in Game.fair.save_state()["raided"] and not Game.fair.command(player, Fair.Act.RAID, other)["ok"])
	ok("передышка пережила загрузку и не раскрыта сопернику", _saved_yard(other).get("raid_rest") == true
			and not _raid_row(player, other).has("raid_rest") and not Game.fair.view(player).get("raid_rest", false))
	# Пока стартует новый процесс гостя, не закрывать его первую смену вражды.
	Game.time_of_day = 0.2
	relaunch(0)


func _seen(key: String, value: int) -> bool:
	return await wait_until(func() -> bool: return Game.fair.view(player).get(key, -1) == value, 8.0)


func _fair_button(journal: JournalPanel, act: int, target: int) -> Rect2:
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for item in journal.farm_placed():
			var rect: Rect2 = item["rect"]
			var action: Dictionary = journal.farm_row_at(rect.get_center()).get("action", {})
			if action.get("act") == act and action.get("target") == target:
				return rect
	return Rect2()


func _tap_journal(journal: JournalPanel, position: Vector2, swipe: bool = false) -> void:
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.position = position
	tap.pressed = true
	journal._gui_input(tap)
	if swipe:
		var drag := InputEventScreenDrag.new()
		drag.position = position
		drag.relative = Vector2(0, -36)
		journal._gui_input(drag)
	tap.pressed = false
	journal._gui_input(tap)


func _accept_raid_risk_on_phone() -> void:
	var journal: JournalPanel = UI.journal
	var touch: bool = UI.touch_on
	var canvas: Vector2 = UI.force_canvas
	var scale: float = UI.ui_scale
	var language: String = Tr.language()
	UI.touch_on = true
	UI.force_canvas = Vector2(1600, 720)
	UI.ui_scale = 1.5
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	var fits: bool = true
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		journal.refresh_board()
		var rect: Rect2 = _fair_button(journal, Fair.Act.RAID_MODE, 1)
		fits = fits and rect.size.y >= 44.0 and journal._block("rows").grow(0.5).encloses(rect)
	ok("в журнале 1600×720, 150 % настройка доступна на всех языках", fits)
	Tr.set_language(language, false)
	journal.refresh_board()
	var button: Rect2 = _fair_button(journal, Fair.Act.RAID_MODE, 1)
	if button.has_area():
		_tap_journal(journal, button.get_center(), true)
	ok("смахивание не открывает налёты", InvOps.pending_count() == 0 and Game.fair.view(player)["raid_mode"] == Fair.RaidMode.SAFE)
	button = _fair_button(journal, Fair.Act.RAID_MODE, 1)
	if button.has_area():
		_tap_journal(journal, button.get_center())
	ok("только тап включает режим со следующего рассвета", await _seen("raid_mode", Fair.RaidMode.QUEUED))
	journal.refresh_board()
	button = _fair_button(journal, Fair.Act.RAID_MODE, 0)
	if button.has_area():
		_tap_journal(journal, button.get_center())
	ok("гость отменил ещё не вступившее в силу согласие", await _seen("raid_mode", Fair.RaidMode.SAFE))
	journal.refresh_board()
	button = _fair_button(journal, Fair.Act.RAID_MODE, 1)
	if button.has_area():
		_tap_journal(journal, button.get_center())
	ok("гость снова разрешил налёты", await _seen("raid_mode", Fair.RaidMode.QUEUED))
	journal.close()
	UI.touch_on = touch
	UI.force_canvas = canvas
	UI.ui_scale = scale


func run_client(_i: int) -> void:
	# Сценарий запускается после рукопожатия, раньше применения серверного снимка.
	var loaded: bool = await wait_until(func() -> bool:
		return Game.net_world != null and Game.net_world.is_joined, LOAD_WAIT)
	ok("клиент применил снимок мира хоста", loaded)
	if not loaded:
		finish()
		return
	if is_rejoin():
		await _return_to_farm()
		return
	if not await barrier("loaded", clients, LOAD_WAIT):
		finish()
		return
	await barrier("in")
	ok("гость до входа не видит таблицу", Game.fair.view(player).is_empty())
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.JOIN})
	ok("гость получил двор", await _seen("id", 4))
	ok("у гостя появились оба двора с копилками", await wait_until(func() -> bool:
		var lots: Dictionary = Game.fair.sites.lots
		return lots.size() == 2 and World.machines.get(lots[1]) is FishPail and World.machines.get(lots[2]) is FishPail, 4.0))
	ok("два соперника и два бота на доске", FarmBoard.build(player).get("rivalry", []).size() == 4)
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.TRADE})
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.TRADE})
	ok("гость получил обмен и новый рюкзак", await wait_until(func() -> bool:
		return Game.fair.view(player).get("traded", false) and InvOps.pending_count() == 0 and player.inv.count_of(IDs.I.APPLE) > 0, 8.0))
	await barrier("joined")
	await barrier("invited")
	ok("до согласия только приглашение", await _seen("phase", Fair.Phase.OFFER))
	var journal: JournalPanel = UI.journal
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	journal.refresh_board()
	var mail: Rect2 = _fair_button(journal, Fair.Act.FOCUS, 2)
	if mail.has_area():
		_tap_journal(journal, mail.get_center())
	ok("гость одним тапом поменял пруд на почту только на завтра", mail.has_area() and await _seen("next", 2)
			and Game.fair.view(player)["focus"] == 0)
	journal.refresh_board()
	var stall: Rect2 = _fair_button(journal, Fair.Act.FOCUS, 1)
	if stall.has_area():
		_tap_journal(journal, stall.get_center())
	journal.close()
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.ACCEPT, "target": 3})
	ok("принял и выбрал прилавок", await _seen("phase", Fair.Phase.READY) and await _seen("next", 1))
	await barrier("accepted")
	await barrier("result")
	ok("у гостя зеркальный результат 2–0", await _seen("result", Fair.Result.WON) and await _seen("flags", 1)
			and Game.fair.view(player)["history"] == [21, 21])
	# Рассвет гостю приносит пакет часов, таблицу — FAIR: карточка утра собирает строку из обоих.
	ok("на карточке утра у гостя — итог вражды", await wait_until(func() -> bool:
		return FarmBoard.recap_line(player) == "Вражда выиграна! Победы 2–0", 6.0), FarmBoard.recap_line(player))
	var ranks: Array = FarmBoard.build(player).get("rivalry", [])
	ok("гость видит свой результат, чужих книг и uid нет", ranks.size() == 4 and ranks[0]["self"]
			and not Game.fair.view(player)["rows"][0].has("cash") and not str(Game.fair.view(player)).contains("uid"))
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.INVITE, "target": 3})
	ok("реванш отправлен", await _seen("phase", Fair.Phase.SENT))
	await barrier("rematch")
	await barrier("back")
	ok("после возвращения видны раунд и место", await _seen("phase", Fair.Phase.PLAY) and await _seen("wins", 1)
			and Game.fair.sites.lots.size() == 2)

	await barrier("read_score")
	ok("гость получил приглашение в мирном режиме", await _seen("phase", Fair.Phase.OFFER))
	ok("хост сдался при 0–1 — гостю строка о победе и второй флажок", await wait_until(func() -> bool:
		return notes_with("сдаётся. Флажок — тебе.") >= 1, 8.0) and await _seen("flags", 2),
			"строк %d, флажков %d" % [notes_with("Вражда выиграна"), int(Game.fair.view(player).get("flags", -1))])
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.PEACE, "target": 3})
	ok("гость отказался без записи о вражде", await _seen("phase", Fair.Phase.FREE) and await _seen("result", Fair.Result.NONE))
	await barrier("declined")
	await barrier("raid_choice")
	await _accept_raid_risk_on_phone()
	await barrier("raid_opted")
	ok("режим гостя заработал только со сменой", await _seen("raid_mode", Fair.RaidMode.ON))
	await barrier("check")
	finish()


func _return_to_farm() -> void:
	var initial: Dictionary = Game.fair.view(player)
	ok("сразу после входа видны двор и флажки", initial.get("id") == 4 and initial.get("flags") == 2
			and Game.fair.sites.lots.size() == 2)
	if not await barrier("returned", 1, LOAD_WAIT):
		finish()
		return
	ok("хозяин увидел результат налёта", await _seen("taken", 3))
	ok("на доске вернувшегося клиента налёт и общий расход не названы тенями", await wait_until(func() -> bool:
		var ledger: Dictionary = Farm.ledger_of(player)
		var raid_day: int = Game.fair.view(player).get("raid_day", -1)
		var day: int = ledger["day"]
		if day < raid_day or raid_day < 0 or day > raid_day + 1:
			return false
		var part: String = "now" if day == raid_day else "was"
		return FarmBoard.led_line(ledger, part).contains("потери в копилках −3"), 10.0))

	ok("возвращение сохранило согласие и вражду", await _seen("raid_mode", Fair.RaidMode.ON)
			and await _seen("phase", Fair.Phase.READY))
	ok("перезаход сразу показывает передышку хозяину", initial.get("raid_rest") == true)
	_check_rest_on_phone()
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.RAID_MODE, "target": 0})
	ok("выключение налётов не отменяет дуэль", await _seen("raid_mode", Fair.RaidMode.SAFE)
			and Game.fair.view(player)["phase"] == Fair.Phase.READY)
	var reply: Array = []
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.LEAVE}, func(said: bool, text: String) -> void:
		reply.append_array([said, text]))
	ok("выйти с ярмарки нельзя: хост отказал и сказал почему", await wait_until(func() -> bool:
		return reply.size() == 2, 8.0) and not reply[0] and String(reply[1]).contains("Ярмарка — насовсем"), str(reply))
	ok("таблица и вражда гостя на месте", Game.fair.view(player).get("phase") == Fair.Phase.READY)
	await barrier("done")
	finish()


func _check_rest_on_phone() -> void:
	var journal: JournalPanel = UI.journal
	var language: String = Tr.language()
	var touch: bool = UI.touch_on
	var canvas: Vector2 = UI.force_canvas
	var scale: float = UI.ui_scale
	var fails: PackedStringArray = []
	UI.touch_on = true
	UI.ui_scale = 1.5
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	for screen in [Vector2(1600, 720), Vector2(720, 1600)]:
		UI.force_canvas = screen
		for lang in Tr.languages():
			Tr.set_language(lang, false)
			journal.refresh_board()
			var hint: String = Tr.s("Передышка после налёта: копилки под защитой до конца полной смены.")
			if not _rest_hint_fits(journal, hint):
				fails.append("%s %s" % [str(screen), lang])
	journal.close()
	UI.touch_on = touch
	UI.ui_scale = scale
	UI.force_canvas = canvas
	Tr.set_language(language, false)
	ok("передышка читается при 150 % на телефоне на шести языках", fails.is_empty(), ", ".join(fails))


func _rest_hint_fits(journal: JournalPanel, hint: String) -> bool:
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var line: Dictionary = journal._farm_lines[placed["i"]]
			if line["kind"] == "hint" and line["row"]["text"] == hint:
				return journal._block("rows").grow(0.5).encloses(placed["rect"])
	return false

extends "res://tools/mp/scenarios/mp_players_base.gd"

const Fair = preload("res://scripts/world/neighbor_fair.gd")


func run_host() -> void:
	ok("хост и гость вошли", await wait_players(1 + clients, 45.0))
	ok("прокси гостя готов", await wait_proxies(1, 10.0))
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
	await barrier("leave")
	await barrier("done")
	ok("выход гостя снимает вражду", Game.fair.view(player)["phase"] == Fair.Phase.FREE
			and Game.fair.view(player)["rows"].size() == 3)
	finish()


func _seen(key: String, value: int) -> bool:
	return await wait_until(func() -> bool: return Game.fair.view(player).get(key, -1) == value, 8.0)


func run_client(_i: int) -> void:
	await barrier("in")
	ok("гость до входа не видит таблицу", Game.fair.view(player).is_empty())
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.JOIN})
	ok("гость получил двор", await _seen("id", 4))
	ok("два соперника и два бота на доске", FarmBoard.build(player).get("rivalry", []).size() == 4)
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.TRADE})
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.TRADE})
	ok("гость получил обмен и новый рюкзак", await wait_until(func() -> bool:
		return Game.fair.view(player).get("traded", false) and InvOps.pending_count() == 0 and player.inv.count_of(IDs.I.APPLE) > 0, 8.0))
	await barrier("joined")
	await barrier("invited")
	ok("до согласия только приглашение", await _seen("phase", Fair.Phase.OFFER))
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.FOCUS, "target": 1})
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.ACCEPT, "target": 3})
	ok("принял и выбрал прилавок", await _seen("phase", Fair.Phase.READY) and await _seen("next", 1))
	await barrier("accepted")
	await barrier("result")
	ok("у гостя зеркальный результат 2–0", await _seen("result", Fair.Result.WON) and await _seen("flags", 1)
			and Game.fair.view(player)["history"] == [21, 21])
	var ranks: Array = FarmBoard.build(player).get("rivalry", [])
	ok("гость видит свой результат, чужих книг и uid нет", ranks.size() == 4 and ranks[0]["self"]
			and not Game.fair.view(player)["rows"][0].has("cash") and not str(Game.fair.view(player)).contains("uid"))
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.INVITE, "target": 3})
	ok("реванш отправлен", await _seen("phase", Fair.Phase.SENT))
	await barrier("rematch")
	await barrier("leave")
	ok("хост подтвердил", await _seen("phase", Fair.Phase.READY))
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.LEAVE})
	ok("после выхода таблица очищена", await wait_until(func() -> bool: return Game.fair.view(player).is_empty(), 8.0))
	await barrier("done")
	finish()

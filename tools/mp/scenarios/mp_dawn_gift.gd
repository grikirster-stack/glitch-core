extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_dawn_gift: подарок рассвета по сети (Perks, docs/adr/0021-dawn-gift.md).
##
## Подарки героя считает хост. Владельцу героя маска и «подарок ждёт» приходят двумя байтами
## пакета OWN, три карточки он считает сам — от сида мира, своего ключа и маски, как и хост.
## Выбор уходит хосту командой InvOp.UNLOCK: хост сверяет карточку с тремя предложенными.
##
##  * рассвет у хоста: подарок ждёт и его героя, и героя клиента; у клиента — та же тройка
##    карточек, что насчитал хост, и строка «подарок ждёт»;
##  * клиент выбирает карточку на странице паузы (мир под ней идёт): подарок появляется у
##    героя на хосте и приходит клиенту; у хоста — свой подарок, чужой выбор его не трогает;
##  * карточку, которой в подарке нет, хост не выдаёт;
##  * подарок действует по обе стороны: вещь летит к герою клиента издалека (подбор считает
##    хост), а прыгает клиент выше сам — и хост его не одёргивает;
##  * правила срока (ADR-021, § 8) держит хост: подарок взят только что — следующий рассвет
##    нового не приносит; срок подарка вышел — он уходит, клиент видит это по маске и ему сказано;
##  * восьмой подарок, «Огнеупорные усы» (§ 9), доходит до клиента в маске — в прежний байт он
##    не влезал; героя клиента в лаве хост жжёт вдвое слабее, а клиенту сказано про усы.

const WAIT: float = 8.0
const BARS: Array[String] = ["placed", "ctrl", "dawn", "took", "cheat0", "cheat", "granted", "jumped", "gone", "whiskers",
		"lava", "done"]
## Вещь лежит дальше обычного притяжения, но ближе, чем тянет «Магнитный хвост».
const FAR: float = ItemEntity.MAGNET_DIST + 30.0

var _replied: bool = false
var _reply_ok: bool = false
var _reply_text: String = ""


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _dawn_now() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)


func _bit(id: String) -> int:
	return 1 << Perks.index_of(id)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var slot: String = Save.net_auto_slot(String(Net.session.get("session_name", "")))
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await _skip(BARS)
		finish()
		return
	Game.gifts_in_scenario = true
	# Ровное место под открытым небом: герой клиента — на нём, хост — в стороне (вещь летит
	# к ближнему герою).
	var spot: Vector2i = flat_cell()
	var stand: Vector2 = surface_stand(World.beacon_cell.x + 25)
	if spot.x >= 0:
		stand = Vector2(float(spot.x * World.TILE) + 8.0, float((spot.y + 1) * World.TILE) - 11.0)
	player.global_position = surface_stand(World.world_to_cell(stand).x - 30)
	player.vel = Vector2.ZERO
	ok("герой клиента на ровном месте", await teleport_proxy(p0, stand, 6.0))
	var have0: int = p0.inv.count_of(IDs.I.CRYSTAL)
	var e: ItemEntity = ItemEntity.drop(IDs.I.CRYSTAL, 1, stand + Vector2(FAR, 0.0))
	e.vel = Vector2.ZERO
	await wait(1.5)
	ok("хост: без подарка вещь в %d px от героя клиента лежит" % int(FAR), is_instance_valid(e) and not e.magnet
			and p0.inv.count_of(IDs.I.CRYSTAL) == have0 and p0.perks == 0 and not p0.gift_pending)
	await barrier("placed")
	await barrier("ctrl", -1, 40.0)

	# --- 1. Рассвет: подарок ждёт обоих.
	Game.day_number = 1
	_dawn_now()
	ok("хост: на рассвете подарок ждёт и своего героя, и героя клиента", player.gift_pending and p0.gift_pending
			and Game.day_number == 2)
	var cards: Array = Array(p0.gift_offer())
	share_put("offer", cards)
	await barrier("dawn")

	# --- 2. Клиент выбрал.
	await barrier("took", -1, 40.0)
	var took = share_get("took")
	ok("хост: герою клиента выдан подарок, который он выбрал, — и только он", took is int and p0.perks == 1 << int(took)
			and cards.has(int(took)) and not p0.gift_pending, "маска %d, выбрано %s" % [p0.perks, str(took)])
	ok("хост: выбор клиента подарок хоста не трогает — его подарок всё ждёт", player.gift_pending and player.perks == 0)
	var mine: int = player.gift_offer()[0]
	ok("хост: свой подарок берёт сам", player.gift_take(mine) == "" and player.perks == 1 << mine and p0.perks == 1 << int(took))
	# Не чаще раза в десять минут: подарки взяты только что — следующий рассвет нового не приносит.
	_dawn_now()
	ok("хост: подарки взяты только что — на следующем рассвете нового нет ни у кого", not player.gift_pending
			and not p0.gift_pending and p0.gift_wait() > Perks.GAP - 120.0 and p0.gift_left(int(took)) == Perks.LIFE - 1,
			"ждать ещё %.0f с, подарку осталось %d" % [p0.gift_wait(), p0.gift_left(int(took))])

	# --- 3. Карточку не из подарка хост не выдаёт.
	p0.gift_pending = true
	await barrier("cheat0")
	await barrier("cheat", -1, 40.0)
	ok("хост: карточка, которой в подарке нет, герою не выдана", Perks.count(p0.perks) == 1 and p0.gift_pending,
			"маска %d" % p0.perks)

	# --- 4. Подарок действует: вещь летит к герою клиента (считает хост), прыгает он сам.
	p0.gift_pending = false
	p0.call("_set_perks", p0.perks | _bit(Perks.MAGNET) | _bit(Perks.SPRING))
	await barrier("granted")
	ok("хост: «Магнитный хвост» героя клиента — вещь из %d px летит к нему в рюкзак" % int(FAR),
			await wait_until(func() -> bool: return p0.inv.count_of(IDs.I.CRYSTAL) == have0 + 1, WAIT),
			"кристаллов %d (было %d)" % [p0.inv.count_of(IDs.I.CRYSTAL), have0])
	var corr0: int = int(np()._st[p0.peer_id]["corr_n"])
	await barrier("jumped", -1, 40.0)
	ok("хост: высокий прыжок героя клиента принят — ни одной поправки позиции",
			int(np()._st[p0.peer_id]["corr_n"]) == corr0, "поправок %d" % (int(np()._st[p0.peer_id]["corr_n"]) - corr0))
	# --- 5. Срок вышел: «Пружинные лапки» героя клиента уходят на рассвете.
	var spring_i: int = Perks.index_of(Perks.SPRING)
	p0.perk_until[spring_i] = p0.gift_dawns + 1
	_dawn_now()
	# Подарок, который клиент выбрал сам, мог оказаться теми же «Пружинными лапками»: тогда ушёл он.
	ok("хост: срок подарка героя клиента вышел — на рассвете подарок ушёл, остальные с ним", (p0.perks & _bit(Perks.SPRING)) == 0
			and (p0.perks & _bit(Perks.MAGNET)) != 0 and (int(took) == spring_i or (p0.perks & (1 << int(took))) != 0),
			"маска %d, выбран был %d" % [p0.perks, int(took)])
	await barrier("gone", -1, 40.0)

	# --- 6. «Огнеупорные усы» (§ 9): восьмой подарок доходит до клиента, лава жжёт его героя слабее.
	p0.call("_set_perks", p0.perks | _bit(Perks.FIREPROOF))
	await barrier("whiskers", -1, 40.0)
	var tub: Vector2i = World.world_to_cell(p0.global_position)
	p0.hp = p0.max_hp()
	p0.invuln = 0.0
	World.set_tile(tub.x - 1, tub.y, IDs.T.STONE)
	World.set_tile(tub.x + 1, tub.y, IDs.T.STONE)
	World.set_tile(tub.x, tub.y, IDs.T.LAVA)
	var hp0: float = p0.hp
	var waited: float = 0.0
	while waited < 4.0 and p0.hp >= hp0 - 0.01:
		await wait(0.02)
		waited += 0.02
	var bite: float = hp0 - p0.hp
	ok("хост: героя клиента с «Огнеупорными усами» лава жжёт вдвое слабее — порция %.1f, а не %.0f" % [
			Balance.LAVA_BITE * Perks.LAVA_K, Balance.LAVA_BITE], is_equal_approx(bite, Balance.LAVA_BITE * Perks.LAVA_K),
			"порция %.2f за %.2f с" % [bite, waited])
	await barrier("lava", -1, 40.0)
	World.set_tile(tub.x, tub.y, IDs.T.AIR)
	World.set_tile(tub.x - 1, tub.y, IDs.T.AIR)
	World.set_tile(tub.x + 1, tub.y, IDs.T.AIR)
	p0.hp = p0.max_hp()
	await barrier("done")
	if is_instance_valid(e):
		e.queue_free()
	share_clear(["offer", "took"])
	Game.gifts_in_scenario = false
	player.call("_set_perks", 0)
	player.gift_pending = false
	player.gift_fresh = false
	Save.remove(slot)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("placed")
	await wait(0.5)
	var crystals0: int = player.inv.count_of(IDs.I.CRYSTAL)
	var plain: float = await _jump_height()
	await barrier("ctrl", -1, 40.0)

	# --- 1. Рассвет у хоста: подарок ждёт.
	await barrier("dawn")
	ok("c%d: подарок ждёт — пришло пакетом своего героя" % i, await wait_until(func() -> bool: return player.gift_pending, WAIT))
	var cards: Array = Array(player.gift_offer())
	var host_cards = share_get("offer")
	ok("c%d: три карточки у клиента — те же, что насчитал хост" % i, host_cards is Array and cards == host_cards
			and cards.size() == Perks.CARDS, "%s против %s" % [str(cards), str(host_cards)])
	ok("c%d: строка зовёт выбрать" % i, await wait_until(func() -> bool: return note_has("Подарок рассвета ждёт"), WAIT))
	if cards.is_empty():
		await _skip(BARS.slice(3))
		finish()
		return

	# --- 2. Страница паузы и выбор.
	var pm: PauseMenu = UI.pause
	pm.show_gift(true)
	ok("c%d: страница подарка открыта, мир под ней идёт" % i, pm.visible and pm.gift_box.visible and not get_tree().paused
			and (pm.gift_cards[0]["name"] as Label).text == Perks.name_of(int(cards[0])))
	var pick: int = int(cards[0])
	ok("c%d: карточка нажата — страница закрыта, просьба ушла хосту" % i, pm.choose_gift(0) and not pm.visible)
	ok("c%d: подарок пришёл от хоста — он с котиком и больше не ждёт" % i, await wait_until(func() -> bool:
		return player.perks == 1 << pick and not player.gift_pending, WAIT), "маска %d" % player.perks)
	ok("c%d: строка называет подарок" % i, await wait_until(func() -> bool:
		return note_has("Подарок рассвета: «%s»" % Perks.name_of(pick)), WAIT))
	share_put("took", pick)
	await barrier("took", -1, 40.0)

	# --- 3. Карточка не из подарка.
	await barrier("cheat0")
	ok("c%d: хост объявил ещё подарок" % i, await wait_until(func() -> bool: return player.gift_pending, WAIT))
	var offered: PackedInt32Array = player.gift_offer()
	var alien: int = -1
	for k in Perks.LIST.size():
		if not offered.has(k) and (player.perks & (1 << k)) == 0:
			alien = k
			break
	var mask0: int = player.perks
	_replied = false
	InvOps.send(NetCodec.InvOp.UNLOCK, {"node": alien}, _on_reply)
	ok("c%d: на карточку не из подарка хост отвечает отказом" % i, await wait_until(func() -> bool: return _replied, WAIT)
			and not _reply_ok and _reply_text.contains("Такой карточки"), "«%s»" % _reply_text)
	await wait(0.5)
	ok("c%d: и подарков не прибавилось" % i, player.perks == mask0 and player.gift_pending, "маска %d" % player.perks)
	await barrier("cheat", -1, 40.0)

	# --- 4. Подарок действует по обе стороны.
	await barrier("granted")
	var both: int = _bit(Perks.MAGNET) | _bit(Perks.SPRING)
	ok("c%d: подарки, выданные хостом, пришли" % i, await wait_until(func() -> bool: return (player.perks & both) == both, WAIT),
			"маска %d" % player.perks)
	ok("c%d: вещь, что лежала в %d px, прилетела в рюкзак" % [i, int(FAR)], await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.CRYSTAL) == crystals0 + 1, WAIT),
			"кристаллов %d (было %d)" % [player.inv.count_of(IDs.I.CRYSTAL), crystals0])
	var epoch0: int = player.net_epoch
	var spring: float = await _jump_height()
	await wait(0.6)
	ok("c%d: «Пружинные лапки» — прыжок выше на клетку, и хост не вернул героя назад" % i,
			spring - plain > float(World.TILE) * 0.9 and player.net_epoch == epoch0,
			"%.1f против %.1f px" % [spring, plain])
	# Сроки клиент считает сам: по его счёту «Магнитному хвосту» осталось два рассвета — после
	# рассвета у хоста останется один, и клиент скажет себе об этом сам.
	var magnet_i: int = Perks.index_of(Perks.MAGNET)
	player.perk_until[magnet_i] = player.gift_dawns + 2
	UI.hud.clear_notes()
	await barrier("jumped", -1, 40.0)
	# --- 5. Срок подарка вышел у хоста: клиент видит это по маске, и ему сказано.
	ok("c%d: срок «Пружинных лапок» вышел — подарок ушёл, клиенту сказано" % i, await wait_until(func() -> bool:
		return (player.perks & _bit(Perks.SPRING)) == 0 and note_has("Подарок «%s» ушёл с рассветом" % Perks.name_of(Perks.index_of(Perks.SPRING))), WAIT)
			and (player.perks & _bit(Perks.MAGNET)) != 0, "маска %d" % player.perks)
	ok("c%d: подарку остался один рассвет — клиент сказал себе об этом сам" % i, await wait_until(func() -> bool:
		return note_has("Подарок «%s» с котиком до следующего рассвета." % Perks.name_of(magnet_i)), WAIT)
			and player.gift_left(magnet_i) == 1, "осталось %d | %s" % [player.gift_left(magnet_i), _notes()])
	await barrier("gone", -1, 40.0)

	# --- 6. Восьмой подарок: в прежний байт пакета он не влезал.
	var whiskers: int = Perks.index_of(Perks.FIREPROOF)
	ok("c%d: «Огнеупорные усы» — восьмой подарок — пришли в маске с хоста, клиенту сказано" % i, await wait_until(func() -> bool:
		return (player.perks & _bit(Perks.FIREPROOF)) != 0 and note_has("Подарок рассвета: «%s»" % Perks.name_of(whiskers)), WAIT)
			and whiskers == 7 and (player.perks & _bit(Perks.MAGNET)) != 0, "маска %d | %s" % [player.perks, _notes()])
	UI.hud.clear_notes()
	await barrier("whiskers", -1, 40.0)
	ok("c%d: в лаве клиенту сказано про усы, а не «Горячо!»" % i, await wait_until(func() -> bool:
		return note_has("Огнеупорные усы: лава жжёт вдвое слабее"), WAIT) and not note_has("Горячо! Выпрыгивай"), _notes())
	ok("c%d: ожог считает хост — здоровье убывает и у клиента" % i, await wait_until(func() -> bool:
		return player.hp < player.max_hp() - 1.0, WAIT), "здоровье %.1f" % player.hp)
	await barrier("lava", -1, 40.0)
	await barrier("done")
	finish()


func _on_reply(ok_reply: bool, text: String) -> void:
	_replied = true
	_reply_ok = ok_reply
	_reply_text = text


## Прыжок с места: насколько поднялся центр своего героя, px.
func _jump_height() -> float:
	clear_input()
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.2)
	var y0: float = player.global_position.y
	var top: float = y0
	hold(KEY_SPACE)
	for k in 70:
		await wait(0.016)
		top = minf(top, player.global_position.y)
		if k == 3:
			release(KEY_SPACE)
	clear_input()
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	return y0 - top


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)

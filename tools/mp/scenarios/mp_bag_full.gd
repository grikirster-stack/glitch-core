extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_bag_full (#760): рюкзак клиента полон, рядом лежит добыча.
##
## Жалоба игроков сервера: «рюкзак переполнен, разгрузились, вернулись — части добычи нет».
## Подбор считает хост: добыча тянется к прокси, в полный рюкзак не лезет и падает у ног —
## раз в секунду, пока герой рядом. Раньше она при этом старела и через пять минут
## рассыпалась, даже когда герой стоял над ней. Теперь не влезшее ждёт без срока
## (ItemEntity.keep); клиенту это уходит флагом записи предмета.
##
## Проверки. Хост: полный рюкзак добычу не берёт, срок с неё снят, пять минут и больше она
## цела; герой вернулся с местом в рюкзаке — подобрана. Клиент: добыча у ног видна (прогноз
## подбора не прячет её насовсем), не мигает и не пропадает; герой ушёл — она видна там же,
## где лежит у хоста; вернулся — кристаллы в рюкзаке. Уходит и возвращается герой
## перестановкой прокси (как возрождение): рельеф у места высадки сценарию не указ.

const ITEM: int = IDs.I.CRYSTAL
const WATCH: float = 6.0
const STEPS: Array = ["dropped", "aged", "watched", "left", "back", "done"]


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		for name in STEPS:
			await barrier(name)
		finish()
		return
	var sx: int = World.world_to_cell(World.spawn_point).x
	var stand: Vector2 = vent_free_spot(sx + 18, 1)
	ok("клиент на ровном месте", await teleport_proxy(p0, stand))
	# Рюкзак как в настоящей игре без навыка: открыто 18 ячеек, все заняты.
	p0.inv.set_open(Skills.BAG_BASE)
	for i in p0.inv.size:
		p0.inv.slots[i] = ItemStack.new(IDs.I.STONE, DB.item_max_stack(IDs.I.STONE)) if i < p0.inv.open else ItemStack.new()
	p0.inv.changed.emit()
	await wait(0.6)
	var e: ItemEntity = ItemEntity.drop(ITEM, 5, p0.global_position + Vector2(30.0, -4.0))
	await barrier("dropped")
	var kept: bool = await wait_until(func() -> bool: return is_instance_valid(e) and not e.despawn, 5.0)
	ok("хост: полный рюкзак добычу не взял — срок жизни с неё снят", kept and e.count == 5 and p0.inv.count_of(ITEM) == 0)
	# Пять минут и ещё одна: герой стоит рядом.
	if is_instance_valid(e):
		e.age = ItemEntity.LIFETIME + 60.0
	await barrier("aged")
	await wait(WATCH)
	ok("хост: прошло больше пяти минут — добыча цела", is_instance_valid(e) and not e.is_queued_for_deletion() and e.count == 5)
	await barrier("watched")
	# Герой уходит разгружаться: далеко за радиус притяжения.
	ok("хост: герой ушёл от добычи", await teleport_proxy(p0, vent_free_spot(sx + 40, 1)))
	await wait(1.5)
	var lies: Vector2 = e.global_position if is_instance_valid(e) else Vector2.ZERO
	share_put("spot", {"pos": lies})
	ok("хост: добыча осталась лежать, где лежала", is_instance_valid(e) and lies.distance_to(stand) < 48.0
			and lies.distance_to(p0.global_position) > ItemEntity.MAGNET_DIST + 30.0,
			"до места %.0f px, до героя %.0f px" % [lies.distance_to(stand), lies.distance_to(p0.global_position)])
	await barrier("left")
	# Разгрузился: в рюкзаке появилась ячейка. Возвращается к добыче.
	p0.inv.slots[12] = ItemStack.new()
	p0.inv.changed.emit()
	ok("хост: герой вернулся", await teleport_proxy(p0, stand))
	await barrier("back")
	var got: bool = await wait_until(func() -> bool: return p0.inv.count_of(ITEM) == 5, 8.0)
	ok("хост: вернулся с местом в рюкзаке — добыча подобрана вся", got, "кристаллов %d" % p0.inv.count_of(ITEM))
	await barrier("done")
	share_clear(["spot"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("dropped")
	ok("c0: добыча у клиента появилась", await wait_until(func() -> bool: return _puppet() != null, 5.0))
	await barrier("aged")
	var shown: int = 0
	var frames: int = 0
	var blinked: bool = false
	var t0: float = now()
	while now() - t0 < WATCH - 1.0:
		await get_tree().physics_frame
		frames += 1
		var e: ItemEntity = _puppet()
		if e == null:
			continue
		if e.visible:
			shown += 1
		blinked = blinked or e.is_warning()
	var e1: ItemEntity = _puppet()
	ok("c0: добыча у ног при полном рюкзаке видна", float(shown) / float(maxi(1, frames)) > 0.8,
			"видна %d кадров из %d" % [shown, frames])
	ok("c0: она ждёт хозяина — срок снят и у клиента, не мигает",
			e1 != null and not e1.despawn and not blinked and e1.count == 5,
			"узел %s, мигала %s" % [e1 != null, blinked])
	await barrier("watched")
	# Хост увёл героя разгружаться: ждём, пока добыча останется далеко позади.
	var far: bool = await wait_until(func() -> bool:
		var e: ItemEntity = _puppet()
		return e != null and e.global_position.distance_to(player.global_position) > ItemEntity.MAGNET_DIST + 60.0, 8.0)
	await wait(1.0)
	var e2: ItemEntity = _puppet()
	var seen_at: Vector2 = e2.global_position if e2 != null else Vector2.ZERO
	var seen: bool = e2 != null and e2.visible
	await barrier("left")
	var spot = share_get("spot")
	var where: Vector2 = spot["pos"] if spot is Dictionary else Vector2.ZERO
	ok("c0: ушёл от добычи — она видна там же, где лежит у хоста",
			far and seen and seen_at.distance_to(where) < 24.0, "до места хоста %.0f px" % seen_at.distance_to(where))
	await barrier("back")
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(ITEM) == 5, 8.0)
	ok("c0: вернулся — кристаллы в рюкзаке", got, "кристаллов %d" % player.inv.count_of(ITEM))
	ok("c0: на земле её больше нет", await wait_until(func() -> bool: return _puppet() == null, 3.0))
	await barrier("done")
	finish()


func _puppet() -> ItemEntity:
	for n in get_tree().get_nodes_in_group(ItemEntity.NET_GROUP):
		if n is ItemEntity and n.item_id == ITEM and not n.is_queued_for_deletion():
			return n
	return null

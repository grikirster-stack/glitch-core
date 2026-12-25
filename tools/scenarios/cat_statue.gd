extends ScenarioBase
## Памятник самому себе (CatStatue, #1872): то, на что стоит копить рыбки.
##  * предмет, рецепт из камня и меди лапками, описание и шаги; тесно — не встаёт и сказано почему;
##  * E у своего — бронза, серебро, золото, радуга за рыбки из кошелька: списано ровно по цене,
##    не хватает — ничего не списано и сказано сколько нужно; сразу второй раз не отлить — рыбки целы;
##  * памятник похож на хозяина и переодевается за ним; серебряный и дальше — вдвое больше котика;
##  * готовый свой — потереть нос, рыбки не тратятся; чужой — потереть, но не отлить и не снять, а
##    хозяину в счёт; чаще чем раз в три секунды — не в счёт;
##  * снял — все рыбки в кошельке; отлитый не ломается, пустой постамент — ломается;
##  * хозяин не вернулся в срок — памятник ничей: снял его другой, рыбки другому;
##  * сохранение помнит ступень, вид, рыбки и счёт; запись сети — тоже, но сколько вложено — нет;
##    откат мира к записи, где памятник ещё стоял, второй раз рыбки не отдаёт;
##  * карточка «Сейчас»: рыбок мало — молчит; хватает — камень, медь, сделать, поставить, отлить,
##    перелить; всё отлито — молчит;
##  * рыбок вдвое больше цены — карточка зовёт, не дожидаясь застоя: раз в день, три раза; дело сдвинулось —
##    минута заново; под землёй, ночью и с последними рыбками — молчит.

const STRANGER: int = 424242

var _c: Vector2i = Vector2i.ZERO
var _look0: int = 0


func run() -> void:
	await wait(0.3)
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	Game.fish_in_scenario = true
	_look0 = player.look
	var row: int = stand_in_corridor(3) - 1
	_c = Vector2i(World.beacon_cell.x + 5, row)
	clear_cells(_c + Vector2i(-2, -5), _c + Vector2i(4, 0))
	_items()
	await _by_hand()
	var m: CatStatue = World.machines.get(_c) as CatStatue
	if m == null:
		ok("памятник встал", false)
	else:
		await _cast_all(m)
		_wear(m)
		await _rub(m)
		_tough(m)
		_saved(m)
		await _take(m)
		_rollback()
		await _lapsed()
	_card()
	_early()
	player.look = _look0
	_purse(0)
	Game.fish_in_scenario = false
	player.invuln = 0.0
	clear_input()
	finish()


func _purse(n: int) -> void:
	Profile.spend_fish(Game.wallet())
	if n > 0:
		Profile.add_fish(n)


func _items() -> void:
	var id: int = IDs.I.STATUE
	ok("памятник — предмет-постройка с описанием и шагами", DB.item_place(id) == "machine:Statue"
			and MachineBase.machine_item_id("Statue") == id and ItemNotes.about(id) != "" and ItemNotes.howto(id).size() >= 3)
	var rec: Dictionary = DB.find_recipe_for(id)
	ok("постамент делают лапками: восемь камней и два медных слитка", String(rec.get("station", "")) == "hand"
			and rec.get("in", {}) == {IDs.I.STONE: 8, IDs.I.COPPER_INGOT: 2} and CraftCats.OF.has(id), str(rec))
	var rising: bool = true
	for lv in range(2, CatStatue.max_level() + 1):
		rising = rising and CatStatue.price_of(lv) > CatStatue.price_of(lv - 1)
	ok("ступеней четыре, каждая дороже прошлой", CatStatue.max_level() == 4 and CatStatue.CAST_HINTS.size() == 4 and rising)


func _by_hand() -> void:
	player.inv.slots[empty_slot()] = ItemStack.new(IDs.I.STATUE, 1)
	player.inv.selected = slot_of(IDs.I.STATUE)
	World.set_tile(_c.x, _c.y - 3, IDs.T.STONE)
	UI.hud.clear_notes()
	await _place()
	ok("тесно — не встал, и сказано почему", not World.machines.has(_c) and note_has("Памятнику нужно место"), str(note_texts()))
	World.set_tile(_c.x, _c.y - 3, IDs.T.AIR)
	await _place()
	var m: CatStatue = World.machines.get(_c) as CatStatue
	ok("место есть — постамент стоит, он мой и пустой", m != null and m.mine(player) and m.level == 0 and m.paid == 0)


func _place() -> void:
	aim(World.cell_to_world(_c))
	await wait(0.15)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)


func _press_e() -> void:
	select_empty_slot()
	aim(World.cell_to_world(_c))
	await wait(0.15)
	hold(KEY_E)
	await wait(0.1)
	release(KEY_E)
	await wait(0.1)


func _cast_all(m: CatStatue) -> void:
	_purse(CatStatue.price_of(1) - 1)
	UI.hud.clear_notes()
	await _press_e()
	ok("не хватает рыбки — не отлит, кошелёк цел, сказано сколько нужно", m.level == 0
			and Game.wallet() == CatStatue.price_of(1) - 1 and note_has("Нужно 40 рыбок, а у тебя 39"), str(note_texts()))
	ok("подсказка у постамента называет цену", UI.hud.hint_text.contains("40 рыбок"), UI.hud.hint_text)
	_purse(CatStatue.total_price() + 10)
	for lv in range(1, CatStatue.max_level() + 1):
		var before: int = Game.wallet()
		await _press_e()
		ok("ступень %d: списано ровно %d" % [lv, CatStatue.price_of(lv)], m.level == lv
				and before - Game.wallet() == CatStatue.price_of(lv), "ступень %d, списано %d" % [m.level, before - Game.wallet()])
		if lv == 1:
			UI.hud.clear_notes()
			before = Game.wallet()
			await _press_e()
			ok("металл ещё не остыл — вторая ступень не отлита, рыбки вернулись", m.level == 1 and Game.wallet() == before
					and note_has("остывает"), str(note_texts()))
			ok("бронзовый — в рост котика", m.size_now() == 1.0)
		await wait(CatStatue.COOL_SEC + 0.1)
	ok("в памятник вложено всё, что списано", m.paid == CatStatue.total_price() and Game.wallet() == 10, "%d, %d" % [m.paid, Game.wallet()])
	ok("радужный — вдвое больше котика", m.size_now() == 2.0)


func _wear(m: CatStatue) -> void:
	player.look = _look0 ^ 1
	m._dress()
	ok("котик сменил вид — памятник тоже", m.look == player.look)
	player.look = _look0
	m._dress()


func _rub(m: CatStatue) -> void:
	UI.hud.clear_notes()
	var before: int = Game.wallet()
	await _press_e()
	ok("готовый свой: E трёт нос — рыбки целы, в счёт гостей не идёт", Game.wallet() == before and m.rubs == 0
			and not note_texts().is_empty(), str(note_texts()))
	var mine: int = m.owner_uid
	m.owner_uid = STRANGER
	m.owner_nick = "Боря"
	m.level = 1
	# Подсказку HUD обновляет не каждый кадр: на занятом компьютере 0,2 с ей не хватало.
	await wait_until(func() -> bool: return UI.hud.hint_text.contains("Боря"), 3.0)
	ok("чужой: подсказка говорит, чей он, и зовёт потереть нос", UI.hud.hint_text.contains("Боря")
			and UI.hud.hint_text.contains("нос"), UI.hud.hint_text)
	await _press_e()
	await _press_e()
	ok("потёр чужому — в счёт один раз, ступень прежняя, рыбки целы", m.rubs == 1 and m.level == 1 and Game.wallet() == before,
			"счёт %d" % m.rubs)
	ok("чужой не отлить и не снять", not m.cast(player, 2, 0) and m.pickup_denied_for(player) != "")
	m.owner_uid = mine
	m.owner_nick = player.nick
	m.level = CatStatue.max_level()


func _tough(m: CatStatue) -> void:
	m.take_damage(1.0e6)
	ok("отлитый памятник не ломается", World.machines.get(_c) == m and not m._destroyed)
	var at: Vector2i = _c + Vector2i(3, 0)
	MachineBase.place_machine("Statue", at)
	var bare: CatStatue = World.machines.get(at) as CatStatue
	if bare != null:
		bare.take_damage(1.0e6)
	ok("пустой постамент ломается, как любая постройка", bare != null and not World.machines.has(at))
	remove_machine(at)
	# Обломки постройки — предмет на земле: карточка позвала бы его подобрать.
	for e in Save._item_nodes():
		if int((e as ItemEntity).item_id) == IDs.I.STATUE:
			e.queue_free()


func _saved(m: CatStatue) -> void:
	m.rubs = 7
	var state: Dictionary = m.save_state()
	var twin: CatStatue = CatStatue.new()
	twin.load_state(state.duplicate(true))
	ok("сохранение помнит ступень, вид, хозяина, рыбки и счёт", twin.level == m.level and twin.look == m.look
			and twin.owner_uid == m.owner_uid and twin.paid == m.paid and twin.rubs == 7 and twin.owner_nick == m.owner_nick, str(state))
	twin.load_state({"level": 99, "statue_paid": 1 << 30, "rubs": -4, "look": -1})
	ok("мусор в файле не даёт лишних рыбок", twin.level == CatStatue.max_level() and twin.paid <= CatStatue.total_price() and twin.rubs == 0)
	ok("клиенту не говорят, сколько вложено", not MachineBase.for_client(state.duplicate(true)).has("statue_paid"))
	var shadow: CatStatue = CatStatue.new()
	shadow.kind = "Statue"
	var used: int = shadow.apply_net_state(m.net_state())
	ok("запись сети несёт ступень, вид, счёт и метку хозяина", used == m.net_state().size() and shadow.level == m.level
			and shadow.look == m.look and shadow.rubs == 7 and shadow.owner_uid == Chest.owner_tag(m.owner_uid))
	twin.free()
	shadow.free()


func _take(m: CatStatue) -> void:
	var before: int = Game.wallet()
	select_empty_slot()
	aim(World.cell_to_world(_c))
	await wait(0.15)
	hold(KEY_X)
	await wait(0.2)
	release(KEY_X)
	var gone: bool = await wait_until(func() -> bool: return not World.machines.has(_c), 3.0)
	ok("снял [X] — постамент в рюкзаке, все рыбки в кошельке", gone and player.inv.count_of(IDs.I.STATUE) == 1
			and Game.wallet() == before + CatStatue.total_price(), "было %d, стало %d" % [before, Game.wallet()])


## Мир откатился к записи, где памятник ещё стоял: рыбки за него уже в кошельке.
func _rollback() -> void:
	var key: String = "statue_%d" % NetCodec.cell_idx(_c)
	MachineBase.place_machine("Statue", _c)
	var m: CatStatue = World.machines.get(_c) as CatStatue
	m.stamp(player)
	m.level = CatStatue.max_level()
	m.paid = CatStatue.total_price()
	Game.restore_cash({})
	ok("откат мира не отдаёт рыбки второй раз", m.paid == 0 and int(Game.fish_draws.get(key, 0)) == CatStatue.total_price(), str(m.paid))
	remove_machine(_c)


func _lapsed() -> void:
	MachineBase.place_machine("Statue", _c)
	var m: CatStatue = World.machines.get(_c) as CatStatue
	m.owner_uid = STRANGER
	m.owner_nick = "Боря"
	m.level = 1
	m.paid = CatStatue.price_of(1)
	NetLapse._free(m)
	ok("хозяин не вернулся в срок — памятник ничей, снять можно", m.owner_uid == -1 and not m.mine(player) and m.pickup_denied_for(player) == "")
	var before: int = Game.wallet()
	player._dismantle(m)
	await wait(0.1)
	ok("рыбки ничьего памятника — тому, кто снял", Game.wallet() == before + CatStatue.price_of(1), "+%d" % (Game.wallet() - before))
	while player.inv.count_of(IDs.I.STATUE) > 0:
		player.inv.remove_id(IDs.I.STATUE, 1)


# ------------------------------------------------------------------ КАРТОЧКА

func _card() -> void:
	var item: int = IDs.I.STATUE
	for id in [IDs.I.STONE, IDs.I.COPPER_INGOT, IDs.I.COPPER_ORE]:
		while player.inv.count_of(id) > 0:
			player.inv.remove_id(id, player.inv.count_of(id))
	_purse(CatStatue.price_of(1) - 1)
	ok("рыбок не хватает на бронзу — карточка о памятнике молчит", FarmGoal._has_place(player, item))
	_purse(CatStatue.price_of(1))
	var step: Dictionary = FarmGoal._first_step(player, item)
	ok("хватает — «Накопай камня»", not FarmGoal._has_place(player, item) and step.get("text") == "Накопай камня"
			and int(step.get("need", 0)) == 8, str(step))
	player.inv.add(IDs.I.STONE, 8)
	step = FarmGoal._first_step(player, item)
	ok("камень есть — медь", String(step.get("text", "")) == "Добудь медную руду", str(step))
	player.inv.add(IDs.I.COPPER_INGOT, 2)
	step = FarmGoal._first_step(player, item)
	ok("всё есть — «Сделай памятник»", String(step.get("text", "")) == "Сделай памятник", str(step))
	player.inv.add(item, 1)
	step = FarmGoal._first_step(player, item)
	ok("сделан — «Поставь памятник у базы»", String(step.get("text", "")) == "Поставь памятник у базы", str(step))
	MachineBase.place_machine("Statue", _c)
	var m: CatStatue = World.machines.get(_c) as CatStatue
	m.stamp(player)
	var last: int = int(step["done"])
	for lv in CatStatue.max_level():
		m.level = lv
		_purse(CatStatue.price_of(lv + 1) - 1)
		var silent: bool = FarmGoal._has_place(player, item)
		_purse(CatStatue.price_of(lv + 1))
		step = FarmGoal._first_step(player, item)
		ok("ступень %d: не хватает — молчит, хватает — «%s»" % [lv + 1, FarmGoal.CAST[lv]], silent
				and not FarmGoal._has_place(player, item) and step.get("text") == FarmGoal.CAST[lv] and int(step["done"]) > last, str(step))
		last = int(step["done"])
	m.level = CatStatue.max_level()
	_purse(500)
	ok("всё отлито — карточка молчит", FarmGoal._has_place(player, item))
	remove_machine(_c)
	for id in [item, IDs.I.STONE, IDs.I.COPPER_INGOT]:
		while player.inv.count_of(id) > 0:
			player.inv.remove_id(id, player.inv.count_of(id))


## Вне очереди (FarmGoal.early): на сервере 25.12.2026 в кошельке лежало 354 рыбки, потрачено ноль.
func _early() -> void:
	var here: Vector2 = player.global_position
	var time0: float = Game.game_time
	var day0: int = Game.day_number
	var x: int = World.world_to_cell(here).x
	player.global_position = World.cell_to_world(Vector2i(x, World.surface[x] - 1))
	Game.time_of_day = 0.3
	FarmGoal.reset()
	_purse(CatStatue.price_of(1) * FarmGoal.STATUE_SPARE - 1)
	ok("рыбок в обрез — вне очереди не зовёт", not _call(), str(FarmGoal.early(player)))
	_purse(354)
	ok("меньше минуты — молчит", FarmGoal.early(player).is_empty())
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	Game.time_of_day = 0.9
	ok("ночью — молчит", Game.is_night() and FarmGoal.early(player).is_empty())
	Game.time_of_day = 0.3
	player.global_position = World.cell_to_world(Vector2i(x, World.surface[x] + FarmGoal.EARLY_DEEP + 2))
	ok("под землёй — молчит", FarmGoal.early(player).is_empty())
	player.global_position = World.cell_to_world(Vector2i(x, World.surface[x] - 1))
	var step: Dictionary = FarmGoal.early(player)
	ok("354 рыбки, день, трава — «Рыбок хватает на памятник»", step.get("title") == "Рыбок хватает на памятник"
			and step.get("item") == IDs.I.STATUE, str(step))
	Game.game_time += FarmGoal.EARLY_SEC - 5.0
	player.inv.add(IDs.I.STONE, 8)
	step = FarmGoal.early(player)
	Game.game_time += FarmGoal.EARLY_SEC - 5.0
	ok("накопал камня — минута заново", not step.is_empty() and not FarmGoal.early(player).is_empty(), str(step))
	Game.game_time += 10.0
	ok("дело встало — через минуту карточка о своём", FarmGoal.early(player).is_empty())
	ok("в тот же день второй раз не зовёт", not _call())
	var times: int = 1
	for i in 5:
		Game.day_number += 1
		if _call():
			times += 1
		Game.game_time += FarmGoal.EARLY_SEC + 1.0
		FarmGoal.early(player)
	ok("не больше трёх раз", times == FarmGoal.STATUE_TIMES, str(times))
	player.inv.remove_id(IDs.I.STONE, 8)
	FarmGoal.reset()
	Game.day_number = day0
	Game.game_time = time0
	player.global_position = here


## Подождать минуту и спросить карточку вне очереди: зовёт ли к памятнику.
func _call() -> bool:
	FarmGoal.early(player)
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	return FarmGoal.early(player).get("item", IDs.I.NONE) == IDs.I.STATUE

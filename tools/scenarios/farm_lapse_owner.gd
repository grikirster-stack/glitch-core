extends ScenarioBase
## Заброшенная ферма: хозяйство ушедшего работает на хозяина (docs/adr/0018-farmilka-calls.md,
## § 3.5; docs/come-back.md, «Заброшенная ферма»; #969). Замок на сундуке ушедшей хозяйки уже
## закрывал его от чужих лап и чужих построек (farm_lapse, farm_lapse_lock). Здесь — то, что
## доставалось гостю через её собственное хозяйство, которое работает и без неё. Считает
## выделенный сервер; здесь — без второго процесса (NetLapse.forced), по сети — mp_lapse.
##  * вещь, которую её постройка положила на землю без неё (раздатчик бросил, груз тележки и
##    заводного котика не влез обратно в сундук, добыча работника не влезла), ждёт хозяйку:
##    срока уборки нет, берёт её только она — гостю в лапы не идёт, на вещи замочек, гостю —
##    строка, один раз; чужая кормушка её не берёт, кормушка хозяйки — берёт; такая же вещь
##    гостя, упавшая рядом, с ней не сливается — у каждой кучки свой хозяин; клиенту о замке
##    говорит запись предмета (хозяйке — запись без замка), uid хозяйки клиентам не идёт;
##  * хозяйка вернулась в мир — вещь всё равно её; срок вышел, хозяйство стало общим, своя
##    игра по сети — вещь обычная;
##  * её работники и печка кладут добычу только в её сундуки и в ничьи: чужой сундук, что стоит
##    ближе, пропускают; мастер не смотрит на чужой ящик заказа и не берёт из чужого сундука;
##    хозяину пропущенного сундука — строка, один раз;
##  * её червь носит в её ящик червя и ест из её кормушки: чужие, поставленные ближе, нора
##    пропускает;
##  * настройки её ящиков червя и заказа гость не меняет: ни командой окна, ни поворотом;
##    окно показывает ряды выключенными; и при ней тоже (Ф1 эпика #1516) — отказ без «её нет в
##    мире», а сама она свои ящики настраивает;
##  * при хозяйке её мастер видит заказ гостя, как раньше, но припасы из сундука гостя не берёт:
##    сундук чужой (Ф1);
##  * счёт на бумаге (мир спал без игроков) идёт по тем же правилам: в мире не было никого.

const ANNA: int = 7201
const BORIS: int = 7202
const T0: int = 1900000000
const DAY: int = NetLapse.DAY_SEC
const WAITS: String = "Эта вещь — из хозяйства котика Аня: она ждёт его, взять её может только он."
const SKIPPED: String = "Корзина котика Аня работает только с его постройками, пока его нет в мире. Твоя постройка рядом (сундук) не в счёт."
const SETTINGS: String = "Это ящик котика Аня, а его сейчас нет в мире: настройки менять нельзя."
const SETTINGS_HERE: String = "Это ящик котика Аня: настройки меняет только он."


## Игрок «в мире»: при хозяйке её хозяйство работает со всеми, как раньше; её сундуки и ящики —
## заперты для чужих и при ней (Ф1).
class Guest:
	extends Node2D
	var net_uid: int = 0
	var nick: String = ""
	var server_ghost: bool = false


var _row: int = 0
var _bx: int = 0
var _uid0: int = 0
var _nick0: String = ""
var _parked0: Dictionary = {}
var _chron0: Array = []
var _time0: float = 0.0
var _cells: Array = []
var _anna: Guest = null


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_time0 = Game.time_of_day
	Game.time_of_day = 0.3
	_row = stand_in_corridor(0) - 1
	_bx = World.beacon_cell.x
	_uid0 = int(player.net_uid)
	_nick0 = String(player.nick)
	_parked0 = Net.parked.duplicate(true)
	_chron0 = Chronicle.list.duplicate(true)
	Game.farm.clear()
	NetLapse.reset()
	NetLapse.forced = true
	Away.now_override = T0
	# Аня вышла из мира в час T0; в мире — Борис.
	Net.parked[ANNA] = {"nick": "Аня", "state": {}}
	NetLapse.touch(ANNA)
	player.net_uid = BORIS
	player.nick = "Борис"
	await wait(0.3)
	await _ground()
	await _pile()
	_cargo()
	_stow()
	_bench()
	_oven()
	_burrow()
	await _settings()
	_paper()
	_cleanup()
	finish()


func _c(dx: int, dy: int = 0) -> Vector2i:
	return Vector2i(_bx + dx, _row + dy)


## Постройка в клетке c: ставит герой с uid хозяина (как Player._place_selected), uid 0 — ставит
## мир: ни хозяина, ни отметки «кто поставил».
func _place(kind: String, c: Vector2i, uid: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, c, d)
	if m != null and uid > 0:
		var was: int = int(player.net_uid)
		var nick: String = String(player.nick)
		player.net_uid = uid
		player.nick = "Аня" if uid == ANNA else "Борис"
		player._stamp_placed(kind, c)
		player.net_uid = was
		player.nick = nick
		if kind == "Chest":
			(m as Chest).lock = 30   # замок со значками: без него сундук открыт всем (symbol_lock)
	if not _cells.has(c):
		_cells.append(c)
	return m


func _drop(at: Array) -> void:
	for c in at:
		var m = World.machines.get(c)
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		if m is Workplace:
			(m as Workplace).worker = 0
		if m is WormFeeder:
			(m as WormFeeder).stock.clear()
		remove_machine(c)
		_cells.erase(c)


## Аня входит в мир и выходит из него. Пока она в списке игроков, кадров не ждём: «гостья» — не
## герой, рисовать её нечем.
func _anna_in() -> void:
	_anna = Guest.new()
	_anna.net_uid = ANNA
	Game.players.append(_anna)


func _anna_out() -> void:
	Game.players.erase(_anna)
	_anna.free()
	_anna = null


## Сколько строк ленты со словами part.
func _notes(part: String) -> int:
	var n: int = 0
	for row in UI.hud.notes:
		if String(row.get("text", "")).contains(part):
			n += 1
	return n


## Предметы id на земле (живые).
func _items(id: int) -> Array:
	var out: Array = []
	for e in Save._item_nodes():
		if e.item_id == id and not e.is_queued_for_deletion():
			out.append(e)
	return out


func _clear_items() -> void:
	for e in Save._item_nodes():
		e._unregister()
		e.queue_free()


## Забить сундук доверху камнем: класть в запертый сундук можно всем — так гость и добивался,
## чтобы груз хозяйки ложился на землю.
func _fill(chest: Chest) -> void:
	for s in chest.slots:
		s.take(s.count)
	for k in Chest.CAP:
		chest.slots[k] = ItemStack.new(IDs.I.STONE, DB.item_max_stack(IDs.I.STONE))


# ------------------------------------------------------------------ ВЕЩЬ НА ЗЕМЛЕ ЖДЁТ ХОЗЯЙКУ

func _ground() -> void:
	# Сундук Ани с яблоками, её раздатчик бросает вправо. Борис стоит там, куда падает яблоко.
	# (Всё, что падает и летит, — на ровном полу базы: клетки 1…17 от релея.)
	var chest: Chest = _place("Chest", _c(5), ANNA) as Chest
	chest.receive_item(IDs.I.APPLE, 6)
	var hers: Dispenser = _place("Dispenser", _c(6), ANNA, 0) as Dispenser
	player.inv.remove_id(IDs.I.APPLE, player.inv.count_of(IDs.I.APPLE))
	player.global_position = World.cell_to_world(_c(8))
	player.vel = Vector2.ZERO
	select_empty_slot()
	await wait(0.2)
	var told0: int = _notes(WAITS)
	NetLapse._told.clear()
	var got: int = hers.dispense()
	var e: ItemEntity = hers._last
	ok("раздатчик Ани бросил яблоко из её сундука и без неё — и вещь ждёт Аню: срока уборки нет",
			got == IDs.I.APPLE and e != null and e.kept_for == ANNA and e.kept() and e.kept_from(player) and not e.despawn
			and is_inf(e.time_left()), "выдал %d, ждёт %d" % [got, e.kept_for if e != null else -1])
	await wait(1.5)
	var near: float = e.global_position.distance_to(player.global_position) if is_instance_valid(e) else -1.0
	ok("Борис стоит рядом — яблоко лежит, в лапы ему не идёт", is_instance_valid(e) and not e.is_queued_for_deletion()
			and e.grounded and not e.magnet and near >= 0.0 and near < ItemEntity.MAGNET_DIST
			and player.inv.count_of(IDs.I.APPLE) == 0, "до яблока %.0f px, яблок у Бориса %d" % [near, player.inv.count_of(IDs.I.APPLE)])
	ok("ему сказано почему — один раз", _notes(WAITS) == told0 + 1 and Tr.shown(NetLapse.waiting_text(ANNA)) == WAITS,
			"строк %d: «%s»" % [_notes(WAITS) - told0, Tr.shown(NetLapse.waiting_text(ANNA))])
	# Раздатчик ждёт, пока прежнее яблоко заберут: из сундука «вытекает» по одной вещи вида.
	var again: int = hers.dispense()
	ok("пока яблоко лежит, раздатчик второго не бросает: из запертого сундука на землю выходит одна вещь вида",
			again == IDs.I.NONE and hers.waiting() and chest_count(chest, IDs.I.APPLE) == 5, "выдал %d" % again)
	# Запись сети: клиент знает о замке, а чья вещь — нет. Самой хозяйке запись идёт без замка.
	var rec: PackedByteArray = e.net_record()
	var twin: ItemEntity = ItemEntity.new()
	var read: bool = twin.net_apply(rec, [])
	var locked_twin: bool = read and twin.net_kept and twin.kept_for == 0
	var own_rec: PackedByteArray = e.net_record(true)
	twin.net_apply(own_rec, [])
	ok("запись предмета несёт «ждёт другого игрока» — клиент такую вещь не притягивает; хозяйке запись идёт без замка; длина прежняя",
			locked_twin and (int(rec[11]) & ItemEntity.NIF_KEPT) != 0 and rec.size() == ItemEntity.NET_RECORD_BYTES
			and not twin.net_kept and (int(own_rec[11]) & ItemEntity.NIF_KEPT) == 0 and own_rec.size() == rec.size())
	twin.free()
	var in_file: int = 0
	var in_join: int = 0
	for row in Save._items_state():
		if int(row.get("kept_for", 0)) == ANNA and not bool(row.get("despawn", true)):
			in_file += 1
	for row in Save.gather_join()["items"]:
		if row is Dictionary and row.has("kept_for"):
			in_join += 1
	ok("в файл мира идёт, чья вещь; клиентам в снимке входа — нет (uid — ключ к герою)", in_file == 1 and in_join == 0,
			"в файле %d, в снимке входа %d" % [in_file, in_join])
	# Из файла вещь возвращается хозяйской (запись кладём в стороне, чтобы кучки не слились).
	var before: Array = _items(IDs.I.APPLE)
	for row in Save._items_state():
		if int(row.get("kept_for", 0)) == ANNA:
			var copy: Dictionary = row.duplicate(true)
			copy["pos"] = Vector2(row["pos"]) + Vector2(96.0, 0.0)
			Save._place_items([copy])
	var loaded: ItemEntity = null
	for it in _items(IDs.I.APPLE):
		if not before.has(it):
			loaded = it
	ok("после загрузки мира вещь по-прежнему ждёт хозяйку: срока уборки нет, гостю не идёт", loaded != null
			and loaded.kept_for == ANNA and not loaded.despawn and loaded.kept_from(player) and loaded._registered)
	if loaded != null:
		loaded._unregister()
		loaded.queue_free()
	# Кормушка: чужая лакомство не берёт, кормушка Ани — берёт (так червя кормят без хозяйки).
	var at: Vector2i = World.world_to_cell(e.global_position)
	var feeder: WormFeeder = _place("WormFeeder", at, BORIS) as WormFeeder
	feeder.set_process(false)
	feeder._pick_ground()
	var left_alone: bool = feeder.stock.size() == 0 and is_instance_valid(e) and not e.is_queued_for_deletion() and not e.gives_to(feeder)
	feeder.placed_by = 0
	var unknown: bool = e.gives_to(feeder)
	feeder.placed_by = ANNA
	feeder._pick_ground()
	ok("кормушка Бориса яблоко не берёт; кормушка Ани берёт и помнит сундук-поставщик; кормушке без отметки вещь тоже отдаётся",
			left_alone and unknown and feeder.stock.size() == 1 and feeder.supplier == chest.cell
			and (not is_instance_valid(e) or e.is_queued_for_deletion()), "в кормушке %d" % feeder.stock.size())
	await wait(0.2)
	_drop([at])
	# Хозяйка вернулась в мир — вещь всё равно её: гость, дождавшийся её входа, ничего не получит.
	hers._wait_id = IDs.I.NONE
	hers._cd = 0.0
	got = hers.dispense()
	e = hers._last
	_anna_in()
	var hers_still: bool = e != null and e.kept_for == ANNA and e.kept() and e.kept_from(player) and not e.kept_from(_anna) \
			and NetLapse.keeps(ANNA) and NetLapse.online(ANNA)
	var rec_in: PackedByteArray = e.net_record()
	_anna_out()
	ok("Аня вошла в мир — вещь ждёт её, а не того, кто стоит ближе: Борису она по-прежнему не идёт", got == IDs.I.APPLE
			and hers_still and (int(rec_in[11]) & ItemEntity.NIF_KEPT) != 0)
	# Сама хозяйка забирает своё.
	await wait(0.6)
	ok("яблоко пролежало у ног Бориса и при ней", is_instance_valid(e) and not e.is_queued_for_deletion()
			and player.inv.count_of(IDs.I.APPLE) == 0)
	player.net_uid = ANNA
	var taken: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.APPLE) >= 1, 3.0)
	player.net_uid = BORIS
	ok("хозяйка подошла — яблоко у неё в лапах", taken and _items(IDs.I.APPLE).is_empty(),
			"яблок %d, на земле %d" % [player.inv.count_of(IDs.I.APPLE), _items(IDs.I.APPLE).size()])
	player.inv.remove_id(IDs.I.APPLE, player.inv.count_of(IDs.I.APPLE))
	# Срок вышел: вещь больше никого не ждёт — даже до проверки сроков.
	hers._wait_id = IDs.I.NONE
	hers._cd = 0.0
	got = hers.dispense()
	e = hers._last
	Away.now_override = T0 + 101 * DAY
	var late: bool = e != null and e.kept_for == ANNA and not e.kept() and not e.kept_from(player)
	Away.now_override = T0 + 99 * DAY
	var still: bool = e != null and e.kept()
	NetLapse.days = 0
	Away.now_override = T0 + 3000 * DAY
	var never: bool = e != null and e.kept()
	NetLapse.days = Balance.FARM_LAPSE_DAYS
	Away.now_override = T0
	ok("срок вышел — вещь берёт любой; за день до срока и при сроке «никогда» она ждёт", got == IDs.I.APPLE and late and still and never)
	ItemEntity.release_owner(ANNA)
	ok("хозяйство стало общим — вещи на земле больше ничьи", e != null and e.kept_for == 0 and not e.kept())
	_clear_items()
	# Своя игра по сети и одиночная: вещь как вещь.
	NetLapse.forced = false
	hers._wait_id = IDs.I.NONE
	hers._cd = 0.0
	got = hers.dispense()
	e = hers._last
	NetLapse.forced = true
	ok("своя игра по сети — раздатчик бросает обычную вещь", got == IDs.I.APPLE and e != null and e.kept_for == 0 and e.despawn)
	_clear_items()
	await wait(0.2)
	_drop([_c(5), _c(6)])


## Такая же вещь гостя рядом с вещью хозяйки: у каждой кучки свой хозяин — они не сливаются.
func _pile() -> void:
	player.global_position = World.cell_to_world(_c(2))
	player.vel = Vector2.ZERO
	await wait(0.2)
	var spot: Vector2 = World.cell_to_world(_c(12))
	var hers: ItemEntity = ItemEntity.drop(IDs.I.COAL, 2, spot)
	hers.wait_for(ANNA)
	hers.vel = Vector2.ZERO
	await wait(0.8)
	var his: ItemEntity = ItemEntity.drop(IDs.I.COAL, 3, spot + Vector2(10.0, 0.0))
	his.vel = Vector2.ZERO
	await wait(0.8)
	ok("уголь гостя упал рядом с углём, что ждёт хозяйку: кучки две — её уголь остался её, его уголь — его",
			_piles(IDs.I.COAL) == [[2, ANNA], [3, 0]] and is_instance_valid(his) and his.despawn and not hers.despawn,
			str(_piles(IDs.I.COAL)))
	# Раздатчик и кормушка видят обе кучки клетки: и ничью, и ту, что ждёт хозяйку.
	var seen: Array = ItemEntity.lying(World.world_to_cell(hers.global_position), IDs.I.COAL)
	ok("обе кучки — в реестре лежащих вещей: раздатчик ждёт, пока заберут любую", seen.has(hers)
			and (seen.has(his) or ItemEntity.lying(World.world_to_cell(his.global_position), IDs.I.COAL).has(his)),
			"в клетке %d" % seen.size())
	# Ещё вещь хозяйки туда же — вливается в её кучку, а не в чужую.
	var more: ItemEntity = ItemEntity.drop(IDs.I.COAL, 4, spot + Vector2(-6.0, 0.0))
	more.wait_for(ANNA)
	more.vel = Vector2.ZERO
	await wait(0.8)
	ok("вторая вещь хозяйки вливается в её кучку", _piles(IDs.I.COAL) == [[3, 0], [6, ANNA]], str(_piles(IDs.I.COAL)))
	# Хозяйство стало общим: её кучка — ничья и сливается с лежащей рядом.
	ItemEntity.release_owner(ANNA)
	await wait(0.2)
	ok("хозяйство стало общим — её кучка ничья и слилась с соседней", _piles(IDs.I.COAL) == [[9, 0]], str(_piles(IDs.I.COAL)))
	_clear_items()
	await wait(0.1)
	# Наоборот: лежала ничья кучка, к ней упала вещь хозяйки — ничьей она от этого не становится.
	his = ItemEntity.drop(IDs.I.COAL, 3, spot)
	his.vel = Vector2.ZERO
	await wait(0.8)
	hers = ItemEntity.drop(IDs.I.COAL, 2, spot + Vector2(10.0, 0.0))
	hers.wait_for(ANNA)
	hers.vel = Vector2.ZERO
	await wait(0.8)
	ok("вещь хозяйки упала к ничьей кучке — в неё не влилась и ждёт хозяйку", _piles(IDs.I.COAL) == [[2, ANNA], [3, 0]]
			and is_instance_valid(hers) and hers.kept(), str(_piles(IDs.I.COAL)))
	_clear_items()
	await wait(0.1)


## Кучки предмета id на земле: [[сколько, кого ждёт], …] по порядку.
func _piles(id: int) -> Array:
	var out: Array = []
	for e in _items(id):
		out.append([int(e.count), int(e.kept_for)])
	out.sort()
	return out


# ------------------------------------------------------------------ ГРУЗ, КОТОРЫЙ НЕ ВЛЕЗ ОБРАТНО

func _cargo() -> void:
	# Сундук Ани — её тележка: сундук набили доверху, пока тележка ездила.
	var chest: Chest = _place("Chest", _c(40), ANNA) as Chest
	var cart: WorkCart = _place("Cart", _c(41), ANNA, 0) as WorkCart
	cart.set_process(false)
	_fill(chest)
	cart._carry_id = IDs.I.COAL
	cart._carry_n = 3
	cart._finish_trip()
	var coal: Array = _items(IDs.I.COAL)
	ok("сундук Ани набит доверху — груз её тележки лёг на землю и ждёт её", coal.size() == 1 and int(coal[0].count) == 3
			and int(coal[0].kept_for) == ANNA and coal[0].kept() and cart._carry_n == 0, "кучек %d" % coal.size())
	_clear_items()
	# Заводной котик без отметки (поставлен до неё) берёт из сундука Ани — груз всё равно её.
	var console: ClockworkConsole = _place("Clockwork", _c(42), 0) as ClockworkConsole
	console.set_process(false)
	console.hold_id = IDs.I.APPLE
	console.hold_n = 2
	console.hold_from = chest.cell
	console._unload()
	var apples: Array = _items(IDs.I.APPLE)
	ok("груз заводного котика из сундука Ани не влез обратно — ждёт Аню, чей бы ни был пульт", apples.size() == 1
			and int(apples[0].count) == 2 and int(apples[0].kept_for) == ANNA and not bool(apples[0].despawn)
			and NetLapse.keeper_of(console) == 0 and console.hold_n == 0, "кучек %d" % apples.size())
	_clear_items()
	# Добыча работника: корзина Ани, сундук рядом полон.
	var basket: WorkBasket = _place("Basket", _c(39), ANNA) as WorkBasket
	basket.set_process(false)
	basket._carry_id = IDs.I.CHERRY
	basket._carry_n = 4
	basket._finish_trip()
	var fruit: Array = _items(IDs.I.CHERRY)
	ok("добыча корзины Ани не влезла в сундук — ждёт Аню", fruit.size() == 1 and int(fruit[0].count) == 4
			and int(fruit[0].kept_for) == ANNA, "кучек %d" % fruit.size())
	_clear_items()
	# Корзина Бориса (он в мире): добыча на земле обычная.
	var his: WorkBasket = _place("Basket", _c(38), BORIS) as WorkBasket
	his.set_process(false)
	his._carry_id = IDs.I.CHERRY
	his._carry_n = 4
	his._finish_trip()
	fruit = _items(IDs.I.CHERRY)
	ok("добыча корзины Бориса, который в мире, — обычная вещь", fruit.size() == 1 and int(fruit[0].kept_for) == 0
			and bool(fruit[0].despawn), "кучек %d" % fruit.size())
	_clear_items()
	_drop([_c(38), _c(39), _c(40), _c(41), _c(42)])


# ------------------------------------------------------------------ ДОБЫЧА — В СВОИ СУНДУКИ

func _stow() -> void:
	# Корзина Ани; вплотную — сундук Бориса, дальше — сундук Ани, ещё дальше — ничей.
	var basket: WorkBasket = _place("Basket", _c(50), ANNA) as WorkBasket
	basket.set_process(false)
	var his: Chest = _place("Chest", _c(51), BORIS) as Chest
	var hers: Chest = _place("Chest", _c(53), ANNA) as Chest
	var free: Chest = _place("Chest", _c(46), 0) as Chest
	var told0: int = _notes(SKIPPED)
	NetLapse._told.clear()
	ok("корзина Ани без неё: сундук Бориса ей чужой, её собственный и ничей — нет",
			NetLapse.stranger_to(basket, his) and not NetLapse.stranger_to(basket, hers) and not NetLapse.stranger_to(basket, free)
			and Workplace.chests_near(basket.cell) == [his, hers, free] and basket.chests() == [hers, free]
			and basket.linked_chest() == hers, "сундуков у корзины %d" % basket.chests().size())
	basket._carry_id = IDs.I.CHERRY
	basket._carry_n = 4
	basket._finish_trip()
	ok("добыча идёт в сундук Ани, а не в ближний сундук Бориса", chest_count(hers, IDs.I.CHERRY) == 4 and his.is_empty()
			and free.is_empty() and _items(IDs.I.CHERRY).is_empty(), "у Ани %d, у Бориса %d" % [chest_count(hers, IDs.I.CHERRY),
			chest_count(his, IDs.I.CHERRY)])
	ok("Борису сказано, почему в его сундук не кладут, — один раз", _notes(SKIPPED) == told0 + 1
			and Tr.shown(NetLapse.skipped_text(ANNA, "Basket", "Chest")) == SKIPPED, "строк %d: «%s»" % [_notes(SKIPPED) - told0,
			Tr.shown(NetLapse.skipped_text(ANNA, "Basket", "Chest"))])
	# Сундук Ани полон — добыча идёт в ничей, а не Борису.
	_fill(hers)
	basket._carry_id = IDs.I.CHERRY
	basket._carry_n = 2
	basket._finish_trip()
	ok("сундук Ани полон — добыча идёт в ничей сундук", chest_count(free, IDs.I.CHERRY) == 2 and his.is_empty())
	# Рядом только сундук Бориса: корзине сундука нет.
	_drop([_c(53), _c(46)])
	ok("рядом только сундук Бориса — у корзины Ани сундука нет: работник ждёт", basket.linked_chest() == null
			and basket.work_why() == Workplace.Why.NO_CHEST and basket.setup_problem() == "поставь сундук рядом"
			and basket.chest_for(IDs.I.CHERRY) == null)
	# Хозяйка в мире — как раньше: кладёт в ближний.
	_anna_in()
	var open: bool = basket.chests() == [his] and basket.linked_chest() == his and not NetLapse.stranger_to(basket, his)
	_anna_out()
	ok("Аня в мире — её корзина кладёт и в сундук Бориса, как раньше", open)
	# Корзина Бориса у сундука Ани: класть в него можно — это его дело.
	var mine: WorkBasket = _place("Basket", _c(55), BORIS) as WorkBasket
	mine.set_process(false)
	var her2: Chest = _place("Chest", _c(56), ANNA) as Chest
	ok("корзина Бориса (он в мире) кладёт в любой сундук рядом, и в запертый сундук Ани тоже", mine.linked_chest() == her2
			and mine.chests().has(his) and not NetLapse.stranger_to(mine, her2))
	# Своя игра по сети.
	NetLapse.forced = false
	var home: bool = basket.linked_chest() == his and basket.chests().has(his) and not NetLapse.stranger_to(basket, his)
	NetLapse.forced = true
	ok("своя игра по сети — правила нет", home)
	_drop([_c(50), _c(51), _c(55), _c(56)])
	_clear_items()


# ------------------------------------------------------------------ МАСТЕР

func _bench() -> void:
	var bench: WorkBench = _place("Bench", _c(60), ANNA) as WorkBench
	bench.set_process(false)
	var hers: Chest = _place("Chest", _c(61), ANNA) as Chest
	hers.receive_item(IDs.I.SAND, 6)
	var his: Chest = _place("Chest", _c(59), BORIS) as Chest
	his.receive_item(IDs.I.SAND, 9)
	var order: OrderBox = _place("OrderBox", _c(60, -1), BORIS) as OrderBox
	order.set_order(0, IDs.I.GLASS)
	ok("мастер Ани без неё берёт припасы только из её сундука: сундук Бориса рядом не в счёт", bench.stores() == [hers]
			and bench._count_near(IDs.I.SAND) == 6, "песка под рукой %d" % bench._count_near(IDs.I.SAND))
	ok("и на ящик заказа Бориса не смотрит: его заказ мастеру не указ", order.ordered(IDs.I.GLASS)
			and bench.order_boxes(IDs.I.GLASS).is_empty() and bench.order_left(IDs.I.GLASS) == -1 and not bench.chests().has(order))
	_anna_in()
	var open: bool = bench.order_boxes(IDs.I.GLASS) == [order] and bench.order_left(IDs.I.GLASS) > 0
	var his_store: bool = bench.stores().has(his)
	_anna_out()
	ok("Аня в мире — мастер видит заказ Бориса, как раньше, а припасов из его сундука не берёт: сундук чужой (Ф1)",
			open and not his_store, "заказ %s, сундук Бориса в припасах %s" % [open, his_store])
	_drop([_c(59), _c(60), _c(61), _c(60, -1)])


# ------------------------------------------------------------------ ПЕЧКА

func _oven() -> void:
	var oven: Oven = _place("Oven", _c(64), ANNA) as Oven
	oven.set_process(false)
	var his: Chest = _place("Chest", _c(65), BORIS) as Chest
	var hers: Chest = _place("Chest", _c(67), ANNA) as Chest
	oven._finish()
	ok("пирог из печки Ани без неё идёт в её сундук, а не в ближний сундук Бориса", chest_count(hers, IDs.I.PIE) == 1
			and his.is_empty() and NetLapse.keeper_of(oven) == ANNA)
	_drop([_c(67)])
	oven._finish()
	var pies: Array = _items(IDs.I.PIE)
	ok("рядом только сундук Бориса — пирог ложится у печки и ждёт Аню", his.is_empty() and pies.size() == 1
			and int(pies[0].kept_for) == ANNA and pies[0].kept(), "пирогов на земле %d" % pies.size())
	_clear_items()
	_anna_in()
	oven._finish()
	_anna_out()
	ok("Аня в мире — пирог идёт в ближний сундук, как раньше", chest_count(his, IDs.I.PIE) == 1)
	_drop([_c(64), _c(65)])
	_clear_items()


# ------------------------------------------------------------------ ЧЕРВЬ

func _burrow() -> void:
	var home: WormBurrow = _place("WormBurrow", _c(70), ANNA) as WormBurrow
	home.set_process(false)
	var his_box: RequestBox = _place("RequestBox", _c(71), BORIS) as RequestBox
	var her_box: RequestBox = _place("RequestBox", _c(73), ANNA) as RequestBox
	var his_feeder: WormFeeder = _place("WormFeeder", _c(69), BORIS) as WormFeeder
	his_feeder.set_process(false)
	var her_feeder: WormFeeder = _place("WormFeeder", _c(67), ANNA) as WormFeeder
	her_feeder.set_process(false)
	ok("нора Ани без неё: червь носит в её ящик червя и ест из её кормушки — чужие, что стоят ближе, нора пропускает",
			home.owner_uid == ANNA and home.linked_box() == her_box and home.linked_feeder() == her_feeder
			and NetLapse.stranger_to(home, his_box) and NetLapse.stranger_to(home, his_feeder))
	home._put(IDs.I.COAL, 5)
	ok("груз червя лёг в ящик Ани", chest_count(her_box, IDs.I.COAL) == 5 and his_box.is_empty())
	_drop([_c(73), _c(67)])
	ok("рядом только чужие ящик и кормушка — у норы их нет: червь ждёт, а не работает на гостя", home.linked_box() == null
			and home.linked_feeder() == null)
	home._put(IDs.I.COAL, 5)
	var coal: Array = _items(IDs.I.COAL)
	ok("груз, который некуда положить, ждёт Аню у норы", his_box.is_empty() and coal.size() == 1 and int(coal[0].kept_for) == ANNA,
			"кучек %d" % coal.size())
	_clear_items()
	_anna_in()
	var open: bool = home.linked_box() == his_box and home.linked_feeder() == his_feeder
	_anna_out()
	ok("Аня в мире — нора берёт ближний ящик и ближнюю кормушку, как раньше", open)
	# Кормушка без отметки (поставлена до неё) и ничей ящик — не чужие.
	his_feeder.placed_by = 0
	his_box.owner_uid = -1
	ok("ящик, ставший ничьим, и кормушка без отметки — не чужие", home.linked_box() == his_box and home.linked_feeder() == his_feeder)
	_drop([_c(69), _c(70), _c(71)])


# ------------------------------------------------------------------ НАСТРОЙКИ ЗАПЕРТЫХ ЯЩИКОВ

func _settings() -> void:
	var box: RequestBox = _place("RequestBox", _c(4), ANNA) as RequestBox
	box.asks = 1
	box.dir = 0
	box.keep = 20
	var order: OrderBox = _place("OrderBox", _c(6), ANNA) as OrderBox
	order.set_order(0, IDs.I.GLASS)
	var want0: int = order.want_n[0]
	player.inv.remove_id(IDs.I.STONE, player.inv.count_of(IDs.I.STONE))
	player.inv.add(IDs.I.STONE, 1)
	ok("ящик червя и ящик заказа Ани заперты для Бориса: настройки менять нельзя", box.locked_to(player)
			and box.settings_denied(player) == SETTINGS and order.settings_denied(player) == SETTINGS, box.settings_denied(player))
	# Ответ окна — ключ или Tr.pack (его хост шлёт клиенту): сверяем то, что увидит читающий.
	var said_ask: String = Tr.shown(box.net_cmd(player, RequestBox.ACT_ASK, 2))
	var said_keep: String = Tr.shown(box.net_cmd(player, RequestBox.ACT_KEEP, 1))
	ok("команда окна «что носить» и «держать» от гостя не выполняется: ответ — почему", said_ask == SETTINGS and said_keep == SETTINGS
			and box.asks == 1 and box.keep == 20, "носит %d, держать %d" % [box.asks, box.keep])
	var said_pick: String = Tr.shown(order.net_cmd(player, OrderBox.ACT_PICK + 1, slot_of(IDs.I.STONE)))
	var said_more: String = Tr.shown(order.net_cmd(player, OrderBox.ACT_MORE, 0))
	var said_less: String = Tr.shown(order.net_cmd(player, OrderBox.ACT_LESS, 0))
	ok("заказы в ящике заказа гость не ставит, не прибавляет и не снимает", said_pick == SETTINGS and said_more == SETTINGS
			and said_less == SETTINGS and order.want_id[0] == IDs.I.GLASS and order.want_n[0] == want0
			and order.want_id[1] == IDs.I.NONE, "заказ %d × %d" % [order.want_id[0], order.want_n[0]])
	# Поворот правой кнопкой меняет образец груза — тоже настройка.
	player.global_position = World.cell_to_world(_c(3))
	player.vel = Vector2.ZERO
	select_empty_slot()
	await wait(0.2)
	var told0: int = _notes(SETTINGS)
	player._do_place(box.cell, true)
	ok("поворот ящика червя гостем не меняет образец; ему сказано почему", box.dir == 0 and box.asks == 1
			and _notes(SETTINGS) == told0 + 1, "образец %d, строк %d" % [box.dir, _notes(SETTINGS) - told0])
	# Окно: ряды выключены, нажатие отвечает строкой и команду не шлёт.
	UI.panel.open_chest(player, box)
	await wait(0.1)
	UI.panel.last_feedback = ""
	UI.panel.pick_ask(3)
	var no_ask: bool = UI.panel.last_feedback == SETTINGS and box.asks == 1
	UI.panel.last_feedback = ""
	UI.panel.step_num(true)
	ok("окно ящика червя: выбор груза и «держать» отказывают сразу, теми же словами", UI.panel._chest_locked() and no_ask
			and UI.panel.last_feedback == SETTINGS and box.keep == 20, "«%s»" % UI.panel.last_feedback)
	UI.panel.close()
	await wait(0.1)
	UI.panel.open_chest(player, order)
	await wait(0.1)
	UI.panel.last_feedback = ""
	UI.panel.pick_order(1)
	var no_pick: bool = UI.panel.last_feedback == SETTINGS
	UI.panel.last_feedback = ""
	UI.panel.step_num(false)
	ok("окно ящика заказа: ячейка заказа и число отказывают сразу", no_pick and UI.panel.last_feedback == SETTINGS
			and order.want_n[0] == want0, "«%s»" % UI.panel.last_feedback)
	UI.panel.close()
	await wait(0.1)
	# Срок близко — отказ называет его, как у сундука.
	Away.now_override = T0 + 97 * DAY
	ok("срок близко — отказ говорит, через сколько дней ящик станет общим",
			box.settings_denied(player) == SETTINGS + " Через 3 дня он станет общим.", box.settings_denied(player))
	Away.now_override = T0
	# Хозяйка в мире — ящики всё равно её (решение владельца 19.12.2026, #984, п. 1; эпик #1516, Ф1):
	# настройки меняет только она, гостю — отказ без «её нет в мире».
	_anna_in()
	var here_denied: String = box.settings_denied(player)
	var here_ask: String = Tr.shown(box.net_cmd(player, RequestBox.ACT_ASK, 2))
	var here_more: String = Tr.shown(order.net_cmd(player, OrderBox.ACT_MORE, 0))
	player._do_place(box.cell, true)
	_anna_out()
	ok("Аня в мире — её ящики гость всё равно не настраивает: отказ без «её нет в мире»", here_denied == SETTINGS_HERE
			and here_ask == SETTINGS_HERE and here_more == SETTINGS_HERE and box.asks == 1 and order.want_n[0] == want0
			and box.dir == 0 and box.settings_denied(player) == SETTINGS,
			"«%s» | «%s» | «%s», образец %d" % [here_denied, here_ask, here_more, box.dir])
	# Сама хозяйка свои ящики настраивает — и при себе, и как раньше.
	player.net_uid = ANNA
	var own_ask: String = Tr.shown(box.net_cmd(player, RequestBox.ACT_ASK, 2))
	var own_more: String = Tr.shown(order.net_cmd(player, OrderBox.ACT_MORE, 0))
	player.net_uid = BORIS
	ok("хозяйка свои ящики настраивает сама", own_ask.begins_with("Червь носит") and own_more.begins_with("Заказ")
			and order.want_n[0] > want0, "«%s» | «%s»" % [own_ask, own_more])
	# Свой ящик и своя игра.
	box.owner_uid = BORIS
	var own: String = box.settings_denied(player)
	box.owner_uid = ANNA
	NetLapse.forced = false
	var home: String = box.settings_denied(player)
	NetLapse.forced = true
	ok("свой ящик и своя игра по сети — без отказа", own == "" and home == "")
	player.inv.remove_id(IDs.I.STONE, player.inv.count_of(IDs.I.STONE))
	_drop([_c(4), _c(6)])


# ------------------------------------------------------------------ СЧЁТ НА БУМАГЕ

func _paper() -> void:
	# Мир спал без игроков; первым вошла сама Аня — и счёт идёт уже при ней. Но спал мир без неё.
	var basket: WorkBasket = _place("Basket", _c(80), ANNA) as WorkBasket
	basket.set_process(false)
	var his: Chest = _place("Chest", _c(81), BORIS) as Chest
	var hers: Chest = _place("Chest", _c(83), ANNA) as Chest
	_anna_in()
	var live: bool = NetLapse.online(ANNA) and basket.linked_chest() == his
	Game.on_paper = true
	Workplace.paper_chests.clear()
	var paper: bool = not NetLapse.online(ANNA) and NetLapse.gone(ANNA) and basket.linked_chest() == hers
	var told: int = NetLapse._told.size()
	NetLapse._told.clear()
	basket.chests()
	var silent: bool = NetLapse._told.is_empty()
	Game.on_paper = false
	Workplace.paper_chests.clear()
	_anna_out()
	ok("счёт на бумаге: мир спал без игроков — корзина Ани клала в её сундук, хотя счёт идёт уже при ней; на бумаге никому ничего не говорят",
			live and paper and silent, "при ней %s, на бумаге %s, строк до счёта %d" % [live, paper, told])
	_drop([_c(80), _c(81), _c(83)])


func _cleanup() -> void:
	_clear_items()
	_drop(_cells.duplicate())
	if _anna != null:
		_anna_out()
	player.net_uid = _uid0
	player.nick = _nick0
	Net.parked = _parked0
	NetLapse.forced = false
	NetLapse.days = Balance.FARM_LAPSE_DAYS
	NetLapse.reset()
	Away.now_override = -1
	Game.on_paper = false
	Game.farm.clear()
	Game.workers_waiting.clear()
	Chronicle.list = _chron0
	Game.time_of_day = _time0
	player.invuln = 0.0
	clear_input()

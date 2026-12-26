extends ScenarioBase
## Подарочный режим раздатчика (Ф3, #984; docs/adr/0018-farmilka-calls.md, § 3.5; docs/logic.md).
## Решение владельца 19.12.2026: «У раздатчика отдельный режим подарков. Подарок можно взять без
## хозяина. У обычного раздатчика сохраняется защита, чтобы нельзя было забрать угощение из
## кормушки». Считает выделенный сервер; здесь — без второго процесса (NetLapse.forced).
##  * обычный раздатчик ушедшей хозяйки бросает яблоко из её сундука — яблоко ждёт её: гостю в
##    лапы не идёт, её кормушка берёт, кормушка гостя — нет;
##  * гость с цветком в лапе у её раздатчика: цель и подсказка есть, а цветок не вешается —
##    отказ с её ником, цветок остался в лапе;
##  * хозяйка вешает цветок: он уходит из лапы, раздатчик дарит — плашка, запись сети той же
##    длины, сохранение; без неё брошенное яблоко берёт гость, кормушка гостя — тоже;
##  * ещё раз E с цветком — цветок вернулся в рюкзак, раздатчик снова обычный: яблоко ждёт хозяйку;
##  * друг хозяйства (Ф2) вешает и снимает цветок, как хозяйка;
##  * раздатчик, о котором неизвестно, чей он, цветок берёт от любого, но из сундука хозяйки не
##    дарит: брошенное ждёт её;
##  * сняли подарочный раздатчик — цветок падает рядом и возвращается в рюкзак;
##  * срок хозяйки вышел — цветок вешает любой; своя игра по сети и одиночная — тоже.

const ANNA: int = 7301
const BORIS: int = 7302
const T0: int = 1900000000
const DAY: int = NetLapse.DAY_SEC
const DENIED: String = "Это раздатчик котика Аня: дарить из него или нет, решает он."
const HINT_GIFT: String = "Дарит вещь любому · [E] — повернуть носик"
const HINT_PLAIN: String = "Бросает вещь по лучу · [E] — повернуть носик"

var _row: int = 0
var _bx: int = 0
var _uid0: int = 0
var _nick0: String = ""
var _parked0: Dictionary = {}
var _chron0: Array = []
var _time0: float = 0.0
var _pos0: Vector2 = Vector2.ZERO
var _cells: Array = []
var _thrown: Array = []
## Сколько каких предметов было в рюкзаке до сценария: лишнее уходит обратно.
var _had: Dictionary = {}


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_time0 = Game.time_of_day
	Game.time_of_day = 0.3
	_row = stand_in_corridor(0) - 1
	_bx = World.beacon_cell.x
	_pos0 = player.global_position
	_uid0 = int(player.net_uid)
	_nick0 = String(player.nick)
	_parked0 = Net.parked.duplicate(true)
	_chron0 = Chronicle.list.duplicate(true)
	for id in [IDs.I.FLOWER, IDs.I.APPLE, MachineBase.machine_item_id("Dispenser")]:
		_had[id] = player.inv.count_of(id)
	Game.farm.clear()
	NetLapse.reset()
	NetLapse.forced = true
	Away.now_override = T0
	await wait(0.3)
	_build()
	_plain()
	await _guest_flower()
	await _owner_flower()
	await _gift_taken()
	_flower_off()
	_friend()
	_unknown()
	await _dismantled()
	_lapsed_and_own_game()
	_cleanup()
	finish()


func _c(dx: int, dy: int = 0) -> Vector2i:
	return Vector2i(_bx + dx, _row + dy)


## Постройка в клетке c: ставит герой с uid хозяина (как Player._do_place), uid 0 — ставит мир:
## ни хозяина, ни отметки «кто поставил».
func _place(kind: String, c: Vector2i, uid: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, c, 0)
	if m != null and uid > 0:
		_as(uid)
		player._stamp_placed(kind, c)
		_as(BORIS)
		if kind == "Chest":
			(m as Chest).lock = 30   # замок со значками: без него сундук открыт всем (symbol_lock)
	if not _cells.has(c):
		_cells.append(c)
	return m


## Герой сценария — этот игрок: хозяйка «в мире», пока герой — она.
func _as(uid: int) -> void:
	player.net_uid = uid
	player.nick = "Аня" if uid == ANNA else "Борис"


## Сколько строк ленты со словами part.
func _notes(part: String) -> int:
	var n: int = 0
	for row in UI.hud.notes:
		if String(row.get("text", "")).contains(part):
			n += 1
	return n


## Раздатчик хозяйки бросил вещь: она же (null — не бросил). Брошенное запоминаем — уберём.
func _throw(d: Dispenser) -> ItemEntity:
	d._wait_id = IDs.I.NONE
	d._last = null
	if d.dispense() == IDs.I.NONE:
		return null
	_thrown.append(d._last)
	return d._last


## Убрать брошенное, пока его никто не поднял: следующий бросок не ждёт прежнего.
func _sweep() -> void:
	for e in _thrown:
		if is_instance_valid(e) and not e.is_queued_for_deletion():
			e.queue_free()
	_thrown.clear()


func _disp() -> Dispenser:
	return World.machines.get(_c(4)) as Dispenser


## Кормушка героя uid вне мира: только чтобы спросить, отдаст ли вещь себя такой кормушке.
func _feeder_of(uid: int) -> WormFeeder:
	var f: WormFeeder = WormFeeder.new()
	f.placed_by = uid
	return f


## Цветок в лапу: стопка из трёх в свободной ячейке хотбара.
func _take_flowers() -> void:
	var slot: int = slot_of(IDs.I.FLOWER)
	if slot < 0 or slot >= player.inv.hotbar_size:
		slot = empty_slot()
		player.inv.slots[slot] = ItemStack.new(IDs.I.FLOWER, 3)
	player.inv.selected = slot


# ------------------------------------------------------------------ ХОЗЯЙСТВО

## Сундук Ани с яблоками, справа вплотную — её раздатчик носиком вправо. Аня вышла из мира.
func _build() -> void:
	var chest: Chest = _place("Chest", _c(3), ANNA) as Chest
	chest.receive_item(IDs.I.APPLE, 12)
	_place("Dispenser", _c(4), ANNA)
	Net.parked[ANNA] = {"nick": "Аня", "state": {}}
	NetLapse.touch(ANNA)
	_as(BORIS)
	var d: Dispenser = _disp()
	ok("хозяйство Ани: сундук с яблоками и её раздатчик, цветка на нём нет", d != null and d.placed_by == ANNA
			and chest.owner_uid == ANNA and not d.gift and d.logic_hint() == HINT_PLAIN, d.logic_hint() if d != null else "")


# ------------------------------------------------------------------ ОБЫЧНЫЙ РАЗДАТЧИК

func _plain() -> void:
	var e: ItemEntity = _throw(_disp())
	var hers: WormFeeder = _feeder_of(ANNA)
	var his: WormFeeder = _feeder_of(BORIS)
	ok("обычный раздатчик без хозяйки: яблоко ждёт её — гостю в лапы не идёт, её кормушка берёт, кормушка гостя — нет",
			e != null and e.kept_for == ANNA and e.kept() and e.kept_from(player) and e.gives_to(hers) and not e.gives_to(his),
			"ждёт %d" % (e.kept_for if e != null else -1))
	hers.free()
	his.free()
	_sweep()


# ------------------------------------------------------------------ ЦВЕТОК ГОСТЯ

func _guest_flower() -> void:
	var d: Dispenser = _disp()
	_take_flowers()
	player.global_position = World.cell_to_world(_c(5)) + Vector2(0.0, -3.0)
	player.vel = Vector2.ZERO
	aim(d.global_position)
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	var hint: String = String(UI.hud.hint_text)
	var flowers: int = player.inv.count_of(IDs.I.FLOWER)
	var told0: int = _notes(DENIED)
	player._do_interact(0.016, true)
	ok("гость с цветком у раздатчика Ани: цель «цветок», плашка зовёт — а цветок не вешается: отказ с её ником",
			String(tg.get("kind", "")) == player.ET_GIFT and hint == "[E] — цветок на раздатчик: дарить всем" and not d.gift
			and player.inv.count_of(IDs.I.FLOWER) == flowers and _notes(DENIED) == told0 + 1
			and Tr.shown(NetLapse.gift_denied_pack(d, player)) == DENIED, "«%s», цветков %d" % [hint, player.inv.count_of(IDs.I.FLOWER)])
	var parked: Variant = Net.parked.get(ANNA)
	Net.parked.erase(ANNA)
	var blind: String = Tr.shown(NetLapse.gift_denied_pack(d, player))
	Net.parked[ANNA] = parked
	ok("ник хозяйки неизвестен — «это чужой раздатчик»", blind == "Это чужой раздатчик: дарить из него или нет, решает хозяин.", blind)


# ------------------------------------------------------------------ ЦВЕТОК ХОЗЯЙКИ

func _owner_flower() -> void:
	var d: Dispenser = _disp()
	var plain_len: int = d.net_state().size()
	_as(ANNA)
	var flowers: int = player.inv.count_of(IDs.I.FLOWER)
	var told0: int = _notes("Раздатчик с цветком дарит")
	player._do_interact(0.016, true)
	await wait(0.3)
	var hint: String = String(UI.hud.hint_text)
	_as(BORIS)
	ok("хозяйка вешает цветок: он ушёл из лапы, раздатчик дарит, ей сказано", d.gift
			and player.inv.count_of(IDs.I.FLOWER) == flowers - 1 and _notes("Раздатчик с цветком дарит") == told0 + 1
			and d.logic_hint() == HINT_GIFT, "цветков %d → %d" % [flowers, player.inv.count_of(IDs.I.FLOWER)])
	ok("с цветком в лапе у подарочного раздатчика плашка зовёт снять цветок", hint == "[E] — снять цветок: не дарить гостям", hint)
	var twin: Dispenser = Dispenser.new()
	twin.apply_net_state(d.net_state())
	var copy: Dispenser = Dispenser.new()
	copy.load_state(d.save_state())
	var blank: Dispenser = Dispenser.new()
	ok("режим идёт клиенту в записи сети той же длины и пишется в сохранение; у обычного раздатчика ключа нет",
			twin.gift and d.net_state().size() == plain_len and copy.gift and bool(d.save_state().get("gift", false))
			and not blank.save_state().has("gift") and twin.logic_hint() == HINT_GIFT, "длина %d" % d.net_state().size())
	twin.free()
	copy.free()
	blank.free()


# ------------------------------------------------------------------ ПОДАРОК БЕЗ ХОЗЯЙКИ

func _gift_taken() -> void:
	var d: Dispenser = _disp()
	var apples: int = player.inv.count_of(IDs.I.APPLE)
	var his: WormFeeder = _feeder_of(BORIS)
	player.global_position = World.cell_to_world(_c(6)) + Vector2(0.0, -3.0)
	var e: ItemEntity = _throw(d)
	var free_now: bool = e != null and e.kept_for == 0 and not e.kept() and not e.kept_from(player) and e.gives_to(his)
	his.free()
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.APPLE) == apples + 1, 4.0)
	ok("подарочный раздатчик без хозяйки: яблоко никого не ждёт — гость его поднял, кормушка гостя взяла бы тоже",
			free_now and got and not NetLapse.online(ANNA), "яблок %d → %d" % [apples, player.inv.count_of(IDs.I.APPLE)])
	_thrown.clear()


# ------------------------------------------------------------------ ЦВЕТОК СНЯТ

func _flower_off() -> void:
	var d: Dispenser = _disp()
	player.global_position = World.cell_to_world(_c(5)) + Vector2(0.0, -3.0)
	player.building_cell = d.cell
	_take_flowers()
	_as(ANNA)
	var flowers: int = player.inv.count_of(IDs.I.FLOWER)
	var told0: int = _notes("Цветок снят")
	player._do_interact(0.016, true)
	_as(BORIS)
	var e: ItemEntity = _throw(d)
	ok("ещё раз E с цветком — цветок вернулся в рюкзак, раздатчик обычный: яблоко снова ждёт хозяйку", not d.gift
			and player.inv.count_of(IDs.I.FLOWER) == flowers + 1 and _notes("Цветок снят") == told0 + 1
			and d.logic_hint() == HINT_PLAIN and e != null and e.kept_for == ANNA and e.kept_from(player),
			"цветков %d → %d" % [flowers, player.inv.count_of(IDs.I.FLOWER)])
	_sweep()


# ------------------------------------------------------------------ ДРУГ ХОЗЯЙСТВА

func _friend() -> void:
	var d: Dispenser = _disp()
	NetLapse.friends = {ANNA: [BORIS]}
	var allowed: bool = NetLapse.gift_denied_pack(d, player) == ""
	d.tie_gift(player)
	var on: bool = d.gift
	d.tie_gift(player)
	var off: bool = not d.gift
	NetLapse.friends = {}
	ok("друг хозяйства вешает и снимает цветок, как хозяйка; перестали делить — снова отказ", allowed and on and off
			and Tr.shown(NetLapse.gift_denied_pack(d, player)) == DENIED)


# ------------------------------------------------------------------ РАЗДАТЧИК БЕЗ ОТМЕТКИ

## Раздатчик мира (или сборки старше отметки «кто поставил») над сундуком Ани: цветок на него
## вешает любой, но вещи хозяйки он от этого не дарит.
func _unknown() -> void:
	var old: Dispenser = _place("Dispenser", _c(3, -1), 0) as Dispenser
	var free_to_tie: bool = NetLapse.gift_denied_pack(old, player) == ""
	old.tie_gift(player)
	var e: ItemEntity = _throw(old)
	ok("раздатчик без отметки берёт цветок от гостя, но из сундука Ани не дарит: яблоко ждёт её", free_to_tie and old.gift
			and not old.gifts_from(World.machines.get(_c(3))) and e != null and e.kept_for == ANNA and e.kept_from(player),
			"ждёт %d" % (e.kept_for if e != null else -1))
	_sweep()
	old.tie_gift(player)
	remove_machine(_c(3, -1))
	_cells.erase(_c(3, -1))


# ------------------------------------------------------------------ СНЯЛИ РАЗДАТЧИК

func _dismantled() -> void:
	var mine: Dispenser = _place("Dispenser", _c(8), BORIS) as Dispenser
	player.global_position = World.cell_to_world(_c(7)) + Vector2(0.0, -3.0)
	_take_flowers()
	var flowers: int = player.inv.count_of(IDs.I.FLOWER)
	mine.tie_gift(player)
	var tied: bool = mine.gift and player.inv.count_of(IDs.I.FLOWER) == flowers - 1
	var took: bool = player._try_pickup(_c(8))
	_cells.erase(_c(8))
	var back: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FLOWER) == flowers, 4.0)
	ok("сняли свой подарочный раздатчик — цветок упал рядом и вернулся в рюкзак", tied and took
			and World.machines.get(_c(8)) == null and back, "цветков %d → %d" % [flowers, player.inv.count_of(IDs.I.FLOWER)])


# ------------------------------------------------------------------ СРОК И СВОЯ ИГРА

func _lapsed_and_own_game() -> void:
	var d: Dispenser = _disp()
	NetLapse.forced = false
	var own_game: bool = NetLapse.gift_denied_pack(d, player) == ""
	NetLapse.forced = true
	Away.now_override = T0 + 101 * DAY
	var lapsed: bool = NetLapse.gift_denied_pack(d, player) == ""
	_take_flowers()
	d.tie_gift(player)
	ok("своя игра по сети и одиночная — цветок вешает любой; срок хозяйки вышел — тоже", own_game and lapsed and d.gift)


func _cleanup() -> void:
	_sweep()
	for c in _cells.duplicate():
		var m = World.machines.get(c)
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		if m is Dispenser:
			(m as Dispenser).gift = false
		remove_machine(c)
	_cells.clear()
	for id in _had:
		var extra: int = player.inv.count_of(int(id)) - int(_had[id])
		if extra > 0:
			player.inv.remove_id(int(id), extra)
	player.net_uid = _uid0
	player.nick = _nick0
	player.global_position = _pos0
	Net.parked = _parked0
	NetLapse.forced = false
	NetLapse.days = Balance.FARM_LAPSE_DAYS
	NetLapse.reset()
	Away.now_override = -1
	Game.farm.clear()
	Game.workers_waiting.clear()
	Chronicle.list = _chron0
	Game.time_of_day = _time0
	player.invuln = 0.0
	clear_input()

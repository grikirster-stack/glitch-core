extends ScenarioBase
## Чужую постройку не снять (Ф5, #984; docs/adr/0018-farmilka-calls.md, § 3.5; docs/come-back.md,
## «Заброшенная ферма»). Решение владельца 19.12.2026: «Защищаем чужие постройки от демонтажа.
## При этом можно строить рядом». Считает выделенный сервер; здесь — без второго процесса
## (NetLapse.forced), по сети — mp_farm_guard.
##  * Аня вышла из мира: её раздатчик, горелку, зеркало, росток света, пустую нору и корзину без
##    работника Борис не снимает — ни [X], ни удержанием E; отказ словами, с её ником; плашки
##    «Забрать» нет; у пустого сундука — замок сундука (Ф1);
##  * Аня в мире — то же: постройки не снять, а сундук заперт для чужих и при ней (Ф1);
##  * ничей прокат Ани Борис занимает — кататься можно, унести нельзя;
##  * своё и ничьё (постройку мира) Борис снимает, как раньше; ставит своё вплотную к постройкам
##    Ани — строить рядом можно;
##  * прокси героя клиента целится в чужую постройку, как клиент, и по концу удержания E говорит,
##    почему нет; причины, которые клиент видит сам (чужой прилавок, запертый сундук), — не его;
##  * хозяйки нет, до общего хозяйства меньше десяти дней — отказ называет срок; срок вышел —
##    снимает любой: и сундук (стал ничьим), и раздатчик (поставившей нет дольше срока);
##    вернулась — её постройки без хозяина снова её, а сундуки остаются общими;
##  * кто ставил постройки без хозяина, того мир держит в реестре сроков — иначе они охранялись бы
##    вечно; реестр, переполненный старыми записями, его не теряет;
##  * своя игра по сети и одиночная — правила прежние.

const ANNA: int = 7201
const BORIS: int = 7202
const VERA: int = 7203
const T0: int = 1900000000
const DAY: int = NetLapse.DAY_SEC
const GUARD: String = "Это постройка котика Аня: забрать её может только он."
const LOCKED: String = "Это сундук котика Аня, а его сейчас нет в мире: забрать его нельзя."
const LOCKED_HERE: String = "Это сундук котика Аня: забрать его нельзя."


## Игрок «в мире»: хозяйка, которая сейчас тут.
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
var _pos0: Vector2 = Vector2.ZERO
var _cells: Array = []
var _anna: Guest = null
## Сколько каких предметов было в рюкзаке до сценария: забранное уходит обратно.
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
	for kind in ["Dispenser", "Burner", "Mirror", "Chest", "SkiRental"]:
		var item: int = MachineBase.machine_item_id(kind)
		_had[item] = player.inv.count_of(item)
	Game.farm.clear()
	NetLapse.reset()
	NetLapse.forced = true
	Away.now_override = T0
	await wait(0.3)
	_build()
	_away()
	_with_owner()
	_rental()
	await _own_and_nearby()
	_proxy()
	_soon()
	_after()
	_registry()
	_cleanup()
	finish()


func _c(dx: int, dy: int = 0) -> Vector2i:
	return Vector2i(_bx + dx, _row + dy)


## Постройка в клетке c: ставит герой с uid хозяина (как Player._do_place), uid 0 — ставит мир:
## ни хозяина, ни отметки «кто поставил».
func _place(kind: String, c: Vector2i, uid: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, c, 0)
	if m != null and uid > 0:
		var was: int = int(player.net_uid)
		var nick: String = String(player.nick)
		player.net_uid = uid
		player.nick = {ANNA: "Аня", BORIS: "Борис", VERA: "Вера"}.get(uid, "")
		player._stamp_placed(kind, c)
		player.net_uid = was
		player.nick = nick
		if kind == "Chest":
			(m as Chest).lock = 30   # замок со значками: без него сундук открыт всем (symbol_lock)
	if not _cells.has(c):
		_cells.append(c)
	return m


## Аня входит в мир и выходит из него.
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


func _m(dx: int) -> MachineBase:
	return World.machines.get(_c(dx)) as MachineBase


func _shown(dx: int) -> String:
	var m: MachineBase = _m(dx)
	return Tr.shown(m.pickup_denied_for(player)) if m != null else "(пусто)"


# ------------------------------------------------------------------ ХОЗЯЙСТВО

## Хозяйство Ани в коридоре базы: раздатчик, горелка, зеркало, пустой сундук, нора без червя,
## корзина без работника, росток света, прилавок и прокат. Своё зеркало Бориса и зеркало мира.
func _build() -> void:
	_place("Dispenser", _c(3), ANNA)
	_place("Burner", _c(4), ANNA)
	_place("Prism", _c(5), ANNA)
	_place("Chest", _c(6), ANNA)
	_place("WormBurrow", _c(7), ANNA)
	_place("Basket", _c(8), ANNA)
	_place("LightBud", _c(9), ANNA)
	var stall: Stall = _place("Stall", _c(10), ANNA) as Stall
	if stall != null:
		stall.set_process(false)
	_place("SkiRental", _c(12), ANNA)
	_place("Mirror", _c(14), BORIS)
	_place("Mirror", _c(15), 0)
	# Аня вышла из мира в час T0; в мире — Борис.
	Net.parked[ANNA] = {"nick": "Аня", "state": {}}
	NetLapse.touch(ANNA)
	player.net_uid = BORIS
	player.nick = "Борис"
	var disp: MachineBase = _m(3)
	ok("хозяйство Ани поставлено: раздатчик помнит, кто его поставил, сундук и нора — чьи они",
			disp != null and disp.placed_by == ANNA and NetLapse.builder_of(disp) == ANNA
			and NetLapse.builder_of(_m(6)) == ANNA and NetLapse.builder_of(_m(7)) == ANNA
			and NetLapse.builder_of(_m(15)) == 0, "раздатчик %d" % (disp.placed_by if disp != null else -1))


# ------------------------------------------------------------------ ХОЗЯЙКИ НЕТ

func _away() -> void:
	var said: Array = []
	var held: Array = []
	var plates: Array = []
	for dx in [3, 4, 5, 7, 8, 9]:
		said.append(_shown(dx))
		held.append(player._can_dismantle(_m(dx)))
		plates.append(UI.hud._can_show_pickup(_m(dx)))
	ok("Ани нет в мире: раздатчик, горелку, зеркало, нору, корзину и росток Борис не снимает — отказ с её ником",
			said.all(func(s) -> bool: return String(s) == GUARD) and not held.has(true), str(said))
	ok("плашки «Забрать» у чужих построек нет", not plates.has(true), str(plates))
	ok("у пустого сундука — замок сундука (Ф1)", _shown(6) == LOCKED, _shown(6))
	# [X]: постройка стоит, в рюкзак ничего не пришло, в ленте — почему.
	var disp_item: int = MachineBase.machine_item_id("Dispenser")
	var before: int = player.inv.count_of(disp_item)
	var told0: int = _notes(GUARD)
	var handled: bool = player._try_pickup(_c(3))
	ok("[X] у чужого раздатчика: он на месте, в рюкзаке его нет, в ленте — почему", handled and _m(3) is Dispenser
			and player.inv.count_of(disp_item) == before and _notes(GUARD) == told0 + 1, "строк %d" % (_notes(GUARD) - told0))
	# Удержание E: у своего героя цели разбора нет вовсе.
	var pos0: Vector2 = player.global_position
	player.global_position = World.cell_to_world(_c(5))
	player.inv.selected = empty_slot()
	var tg: Dictionary = player._target_at(_c(5), player.global_position)
	var near: Dictionary = player._dismantle_target(player.global_position)
	player.global_position = pos0
	ok("удержание E чужую призму не разбирает: цели разбора нет", String(tg.get("kind", "")) != player.ET_DISMANTLE
			and near.get("node") != _m(5), "цель «%s»" % String(tg.get("kind", "")))
	# Ник неизвестен — отказ без ника.
	var parked: Variant = Net.parked.get(ANNA)
	Net.parked.erase(ANNA)
	var blind: String = _shown(3)
	Net.parked[ANNA] = parked
	ok("ник хозяйки неизвестен — «это чужая постройка»", blind == "Это чужая постройка: забрать её может только хозяин.", blind)
	# Своя игра по сети и одиночная — как раньше.
	NetLapse.forced = false
	var own_game: bool = _shown(3) == "" and _shown(5) == "" and player._can_dismantle(_m(5)) and _shown(6) == ""
	NetLapse.forced = true
	ok("своя игра по сети и одиночная — правила прежние: снимает любой", own_game)


# ------------------------------------------------------------------ ХОЗЯЙКА В МИРЕ

func _with_owner() -> void:
	_anna_in()
	var chest: Chest = _m(6) as Chest
	var locked: bool = NetLapse.locked(chest, player)
	var chest_said: String = _shown(6)
	var disp_said: String = _shown(3)
	var can: bool = player._can_dismantle(chest) or player._can_dismantle(_m(3))
	var days: int = NetLapse.days_left_of(ANNA)
	_anna_out()
	ok("Аня в мире: раздатчик не снять — тот же отказ без срока; сундук заперт и при ней (Ф1) — не унести",
			locked and chest_said == LOCKED_HERE and disp_said == GUARD and not can and days == 0,
			"%s | %s" % [chest_said, disp_said])


# ------------------------------------------------------------------ ПРОКАТ

## Прокат Ани без неё ничей: Борис его занимает и катается бесплатно, а унести не может.
func _rental() -> void:
	var rental: SkiRental = _m(12) as SkiRental
	if rental == null:
		ok("прокат Ани стоит", false)
		return
	var claimed: String = rental.claim(player)
	ok("ничей прокат Ани Борис занял — он теперь его, а унести нельзя: поставила его Аня",
			claimed == "" and rental.mine(player) and _shown(12) == GUARD and not player._can_dismantle(rental),
			"«%s» | «%s»" % [claimed, _shown(12)])


# ------------------------------------------------------------------ СВОЁ, НИЧЬЁ, РЯДОМ

func _own_and_nearby() -> void:
	var mirror_item: int = MachineBase.machine_item_id("Mirror")
	var before: int = player.inv.count_of(mirror_item)
	var mine_free: bool = _shown(14) == "" and _shown(15) == "" and player._can_dismantle(_m(14)) \
			and UI.hud._can_show_pickup(_m(14))
	var took_own: bool = player._try_pickup(_c(14))
	var took_world: bool = player._try_pickup(_c(15))
	await wait(0.1)
	ok("своё зеркало и зеркало мира Борис снимает, как раньше", mine_free and took_own and took_world
			and _m(14) == null and _m(15) == null and player.inv.count_of(mirror_item) == before + 2,
			"зеркал %d → %d" % [before, player.inv.count_of(mirror_item)])
	_cells.erase(_c(14))
	_cells.erase(_c(15))
	# Строить рядом можно: зеркало — в клетку вплотную к раздатчику Ани.
	var slot: int = slot_of(mirror_item)
	if slot >= 0 and slot < player.inv.hotbar_size:
		player.inv.selected = slot
	else:
		player.inv.selected = empty_slot()
		player.inv.slots[player.inv.selected] = ItemStack.new(mirror_item, 1)
	var why: String = player.place_denial(_c(2))
	player._do_place(_c(2), true)
	var placed: MachineBase = _m(2)
	if placed != null:
		_cells.append(_c(2))
	ok("Борис ставит своё зеркало вплотную к раздатчику Ани — строить рядом можно", why == "" and placed is Mirror
			and placed.placed_by == BORIS and _m(3) is Dispenser, "«%s»" % why)


# ------------------------------------------------------------------ ПРОКСИ КЛИЕНТА

## Клиенту не говорят, кто поставил постройку: он целится в чужую призму и копит удержание E,
## как у своего. Прокси на хосте целится туда же и по концу удержания отказывает.
func _proxy() -> void:
	var prism: MachineBase = _m(5)
	var role0: int = player.net_role
	var pos0: Vector2 = player.global_position
	player.inv.selected = empty_slot()
	player.net_role = Player.NetRole.PROXY
	var said: String = Tr.shown(player._held_refusal_of(prism))
	var own: String = player._held_refusal_of(_m(2))
	var stall: String = player._held_refusal_of(_m(10))
	var chest: String = player._held_refusal_of(_m(6))
	player.global_position = prism.global_position
	player.building_cell = prism.cell
	var tg: Dictionary = player.interact_target()
	var near: Dictionary = player._dismantle_target(player.global_position)
	player._e_used = false
	player._dismantle_t = 0.0
	var steps: int = 0
	while not player._e_used and steps < 40:
		player._do_interact(0.05, steps == 0)
		steps += 1
	var stays: bool = _m(5) == prism and is_instance_valid(prism)
	player.net_role = role0
	player.global_position = pos0
	player._e_used = false
	player._dismantle_t = 0.0
	player.task_progress = 0.0
	ok("прокси: чужая призма — цель разбора, как у клиента; по концу удержания — отказ, призма на месте",
			said == GUARD and tg.get("node") == prism and String(tg.get("kind", "")) == player.ET_DISMANTLE
			and near.get("node") == prism and stays and steps <= 20, "«%s», шагов %d" % [said, steps])
	ok("прокси: своё — не отказ; чужой прилавок и запертый сундук клиент видит сам — не сюда",
			own == "" and stall == "" and chest == "")


# ------------------------------------------------------------------ СРОК

func _soon() -> void:
	Away.now_override = T0 + 97 * DAY
	var said: String = _shown(3)
	Away.now_override = T0 + 89 * DAY
	var early: String = _shown(3)
	_anna_in()
	Away.now_override = T0 + 97 * DAY
	var with_owner: String = _shown(3)
	_anna_out()
	ok("до общего хозяйства три дня — отказ называет срок; девяносто дней и хозяйка в мире — без срока",
			said == GUARD + " Через 3 дня она станет общей." and early == GUARD and with_owner == GUARD,
			"%s | %s | %s" % [said, early, with_owner])


func _after() -> void:
	Away.now_override = T0 + 101 * DAY
	var freed: int = NetLapse.sweep()
	var chest: Chest = _m(6) as Chest
	var free_now: bool = freed == 1 and chest != null and chest.owner_uid < 0 and _shown(3) == "" and _shown(6) == "" \
			and _shown(5) == "" and not NetLapse.dismantle_barred(_m(4), player)
	var chest_item: int = MachineBase.machine_item_id("Chest")
	var disp_item: int = MachineBase.machine_item_id("Dispenser")
	var chests: int = player.inv.count_of(chest_item)
	var disps: int = player.inv.count_of(disp_item)
	player.inv.selected = empty_slot()
	player._try_pickup(_c(6))
	player._try_pickup(_c(3))
	ok("101 день без Ани: хозяйство общее — сундук и раздатчик Борис уносит", free_now and _m(6) == null and _m(3) == null
			and player.inv.count_of(chest_item) == chests + 1 and player.inv.count_of(disp_item) == disps + 1,
			"освободилось %d, сундуков %d → %d" % [freed, chests, player.inv.count_of(chest_item)])
	_cells.erase(_c(6))
	_cells.erase(_c(3))
	# Аня вернулась: что осталось без хозяина (горелка, зеркало) — снова её; бывшее с хозяином
	# (нора, корзина) — общее.
	_anna_in()
	NetLapse.sweep_before(ANNA)
	var back_burner: String = _shown(4)
	var back_burrow: String = _shown(7)
	_anna_out()
	NetLapse.touch(ANNA)
	ok("Аня вернулась: горелку и зеркало снова снимает только она, нора и корзина остались общими",
			back_burner == GUARD and _shown(5) == GUARD and back_burrow == "" and _shown(8) == "",
			"%s | %s" % [back_burner, back_burrow])


# ------------------------------------------------------------------ РЕЕСТР СРОКОВ

## Вера ставила только зеркало (постройку без хозяина), и мир о ней ничего не знал: проверка
## сроков заносит её в реестр с этой минуты, а переполненный реестр её не теряет.
func _registry() -> void:
	var now: int = T0 + 120 * DAY
	Away.now_override = now
	_place("Mirror", _c(16), VERA)
	NetLapse.seen.erase(VERA)
	var unknown: bool = NetLapse.dismantle_barred(_m(16), player)
	NetLapse.sweep()
	ok("поставившая только зеркало попала в реестр сроков с этой минуты, зеркало охраняется", unknown
			and int(NetLapse.seen.get(VERA, 0)) == now and NetLapse.dismantle_barred(_m(16), player))
	for k in NetLapse.SEEN_MAX + 40:
		NetLapse.seen[900000 + k] = now + 3600
	Away.now_override = now + 7200
	NetLapse.sweep()
	var kept: bool = NetLapse.seen.has(VERA) and NetLapse.seen.size() <= NetLapse.SEEN_MAX + 4
	for k in NetLapse.SEEN_MAX + 40:
		NetLapse.seen.erase(900000 + k)
	ok("реестр переполнен старыми записями — Вера в нём осталась: её зеркало стоит", kept, "записей %d" % NetLapse.seen.size())
	Away.now_override = now + 101 * DAY
	ok("срок Веры вышел — её зеркало снимает любой", not NetLapse.dismantle_barred(_m(16), player) and _shown(16) == "")


func _cleanup() -> void:
	for c in _cells.duplicate():
		var m = World.machines.get(c)
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		remove_machine(c)
	_cells.clear()
	if _anna != null:
		_anna_out()
	for item in _had:
		var extra: int = player.inv.count_of(int(item)) - int(_had[item])
		if extra > 0:
			player.inv.remove_id(int(item), extra)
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

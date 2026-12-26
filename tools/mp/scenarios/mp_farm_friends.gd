extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_farm_friends (Ф2 эпика #1516, #984; docs/adr/0018-farmilka-calls.md, § 3.5): друзья хозяйства
## на выделенном сервере — хост и два игрока, кнопки страницы «Котики в игре».
##
##  * Аня в паузе на странице «Котики в игре» жмёт у Бориса «Делить хозяйство» — у хоста Борис в
##    её друзьях, у неё кнопка стала «Не делить хозяйство»;
##  * у Бориса сундук Ани на экране без замка (слово хоста Msg.FRIENDS), ему строка в ленте, уголь
##    из её сундука он берёт;
##  * Аня ушла — Борис берёт и без неё;
##  * Аня вернулась и жмёт «Не делить хозяйство» — у Бориса замок на месте сразу, хост отказывает
##    словами «Это сундук котика Аня: положить можно, взять — нет»;
##  * Аня снова делит, Борис ушёл — на её странице он строкой «Борис · не в игре», и убрать его из
##    друзей можно и так.
## Один и тот же сундук проверяем вручную и раздатчиком Бориса: до доверия, при хозяйке,
## без неё и после отзыва. Остальные машины, вещи на земле и сохранение — farm_friends.

const WAIT: float = 12.0
const JOIN_WAIT: float = 100.0
const VISIT_FLAG: String = "--ff-visit="
const SHARED: String = "Хозяйство общее с котиком Борис: он берёт из твоих сундуков, а твои работники без тебя кладут и в его."
const UNSHARED: String = "Хозяйство больше не общее с котиком Борис."
const LOCKED_HERE: String = "На сундуке котика Аня замок: угадай три значка — и он откроется."
const S1: int = 20
const S2: int = 21


func client_args(i: int) -> PackedStringArray:
	var a: PackedStringArray = super(i)
	a.append("%s%d" % [VISIT_FLAG, int(_launches.get(i, 1)) - 1])
	return a


## Клиент: который это его вход (0 — первый).
static func visit() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(VISIT_FLAG):
			return int(a.substr(VISIT_FLAG.length()))
	return 0


static func _coal(ch: Chest) -> int:
	var n: int = 0
	for s in ch.slots:
		if s.id == IDs.I.COAL:
			n += s.count
	return n


## Импульс на хосте: проверяем доступ самой машины и запас того же сундука.
func _check_dispenser_access(chest: Chest, dispenser: Dispenser, allowed: bool, phase: String) -> void:
	var before: int = _coal(chest)
	var issued: int = dispenser.dispense()
	var after: int = _coal(chest)
	var drop: ItemEntity = dispenser._last if issued != IDs.I.NONE else null
	var result: bool = issued == IDs.I.NONE and dispenser._locked and after == before
	if allowed:
		result = issued == IDs.I.COAL and after == before - 1 and is_instance_valid(drop) \
				and drop.get_meta(Dispenser.FROM_CHEST, Vector2i(-1, -1)) == chest.cell
	ok("хост: раздатчик Бориса — %s" % phase, result, "угля %d → %d, выдал %d" % [before, after, issued])
	# Не даём предыдущему броску попасть в рюкзак или помешать следующему импульсу.
	if is_instance_valid(drop):
		drop.queue_free()


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, JOIN_WAIT))
	ok("прокси клиентов с вводом", await wait_proxies(clients, 20.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	var at: Vector2i = flat_cell()
	if p0 == null or p1 == null or at.x < 0:
		ok("прокси Ани и Бориса, ровная площадка", false)
		finish()
		return
	NetLapse.reset()
	var anna: int = client_uid(0)
	var boris: int = client_uid(1)
	var full_c: Vector2i = at + Vector2i(2, 0)
	MachineBase.place_machine("Chest", full_c)
	var full: Chest = World.machines.get(full_c) as Chest
	if full == null:
		ok("сундук Ани поставлен", false)
		finish()
		return
	full.owner_uid = anna
	full.lock = 30   # замок со значками: без него сундук открыт всем (mp_symbol_lock)
	full.receive_item(IDs.I.COAL, 5)
	var dispenser_cell: Vector2i = full_c + Vector2i.UP
	World.set_tile(dispenser_cell.x, dispenser_cell.y, IDs.T.AIR)
	MachineBase.place_machine("Dispenser", dispenser_cell)
	var dispenser: Dispenser = World.machines.get(dispenser_cell) as Dispenser
	if dispenser == null:
		ok("раздатчик у сундука поставлен", false)
		finish()
		return
	dispenser.placed_by = boris
	ok("Аня и Борис у её сундука", await teleport_proxy(p0, World.cell_to_world(at))
			and await teleport_proxy(p1, World.cell_to_world(at + Vector2i(3, 0))))
	ok("хост: при Ане её сундук для Бориса заперт", NetLapse.active() and NetLapse.online(anna)
			and NetLapse.locked(full, p1) and not NetLapse.locked(full, p0))
	_check_dispenser_access(full, dispenser, false, "чужой сундук заперт и при Ане")
	share_put("plan", {"full": full_c})
	await barrier("built")
	await barrier("seen0")   # Борис увидел замок раньше, чем Аня нажала кнопку

	# --- Аня делит хозяйство с Борисом кнопкой в паузе.
	await barrier("shared", -1, 60.0)
	ok("хост: Борис — в друзьях хозяйства Ани, сундук ему открыт", NetLapse.friends_of(anna) == [boris]
			and not NetLapse.locked(full, p1), str(NetLapse.friends))
	await barrier("taken", -1, 60.0)
	ok("хост: при Ане Борис взял уголь из её сундука", NetLapse.online(anna) and _coal(full) == 4,
			"угля %d" % _coal(full))
	_check_dispenser_access(full, dispenser, true, "берёт из доверенного сундука при Ане")
	await barrier("machine_here", clients)

	# --- Аня ушла: друг берёт и без неё.
	ok("Аня вышла, Борис в мире", await wait_until(func() -> bool: return Net.peers.size() == clients, 20.0),
			"пиров %d" % Net.peers.size())
	await barrier("away", 1)
	await barrier("away_done", 1, 60.0)
	ok("хост: Ани нет в мире — Борис всё равно взял уголь", not NetLapse.online(anna) and _coal(full) == 2,
			"угля %d" % _coal(full))
	_check_dispenser_access(full, dispenser, true, "берёт из того же сундука без Ани")

	# --- Аня вернулась и больше не делит.
	relaunch(0)
	ok("Аня вошла снова", await wait_players(1 + clients, JOIN_WAIT))
	# Число явно: пока Аня получает мир, Net.peers может на миг её не знать — тогда «все вошедшие»
	# означало бы одного Бориса, и хост ушёл бы вперёд без неё.
	ok("барьер «back»: Аня получила мир, Борис ждёт", await barrier("back", clients, JOIN_WAIT))
	await barrier("unshared", -1, 60.0)
	ok("хост: Аня больше не делит — сундук снова заперт для Бориса", NetLapse.friends_of(anna).is_empty()
			and NetLapse.locked(full, p1), str(NetLapse.friends))
	await barrier("locked", -1, 60.0)
	ok("хост: после отзыва ручной доступ закрыт, запас не изменился", _coal(full) == 1, "угля %d" % _coal(full))
	_check_dispenser_access(full, dispenser, false, "после отзыва доверия больше не берёт")

	# --- Снова делит, Борис ушёл — убрать его из друзей можно и без него.
	await barrier("shared2", -1, 60.0)
	ok("хост: Борис снова в друзьях", NetLapse.friends_of(anna) == [boris])
	ok("Борис вышел, Аня в мире", await wait_until(func() -> bool: return Net.peers.size() == clients, 20.0),
			"пиров %d" % Net.peers.size())
	await barrier("gone", 1)
	await barrier("gone_done", 1, 60.0)
	ok("хост: ушедшего Бориса Аня убрала из друзей", NetLapse.friends_of(anna).is_empty(), str(NetLapse.friends))
	NetLapse.reset()
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	if i == 0:
		if visit() == 0:
			await _anna_first()
		else:
			await _anna_back()
		return
	await _boris()


## Аня, первый вход: делит хозяйство с Борисом кнопкой в паузе и уходит.
func _anna_first() -> void:
	await barrier("in")
	await barrier("built")
	await barrier("seen0")
	ok("c0: хост сказал, что на сервере есть друзья хозяйства", await wait_until(func() -> bool:
		return NetLapse.net_friends_on, WAIT))
	var r: Dictionary = await _cat_row("Борис")
	ok("c0: у Бориса на странице «Котики в игре» — кнопка «Делить хозяйство»", not r.is_empty()
			and r["farm"] != null and (r["farm"] as Button).text == "Делить хозяйство", str(r))
	var plate: Control = UI.pause.title_label.get_parent().get_parent() as Control
	var tall: float = plate.get_combined_minimum_size().y if plate != null else INF
	ok("c0: страница с кнопками хозяйства не выше колонки паузы (%.0f px)" % PauseMenu.DESIGN_H, tall <= PauseMenu.DESIGN_H,
			"%.0f px" % tall)
	if not r.is_empty() and r["farm"] != null:
		(r["farm"] as Button).pressed.emit()
	ok("c0: ответ хоста — строкой под списком", await wait_until(func() -> bool:
		return UI.pause.cats_note.text == SHARED, WAIT), UI.pause.cats_note.text)
	ok("c0: Борис в её списке, кнопка стала «Не делить хозяйство»", await wait_until(func() -> bool:
		UI.pause.refresh_cats()
		var row: Dictionary = _row_now("Борис")
		return not NetLapse.net_mine.is_empty() and not row.is_empty() and row["farm"] != null \
				and (row["farm"] as Button).text == "Не делить хозяйство", WAIT), str(NetLapse.net_mine))
	UI.pause.close()
	await barrier("shared")
	await barrier("taken")
	await barrier("machine_here")
	finish()


## Аня вернулась: больше не делит, снова делит, убирает ушедшего Бориса.
func _anna_back() -> void:
	# Сначала мир хоста и Борис в списке игроков: страница «Котики в игре» без них пуста.
	ok("c0: вернулась — мир хоста получен, Борис в списке игроков", await wait_until(func() -> bool:
		if Game.net_world == null or not Game.net_world.is_joined:
			return false
		for e in Net.roster():
			if String(e.get("nick", "")) == "Борис":
				return true
		return false, JOIN_WAIT))
	await barrier("back", -1, JOIN_WAIT)
	var r: Dictionary = await _cat_row("Борис")
	ok("c0: вернулась — у Бориса кнопка «Не делить хозяйство»: список помнит хост", not r.is_empty()
			and r["farm"] != null and (r["farm"] as Button).text == "Не делить хозяйство", str(r))
	if not r.is_empty() and r["farm"] != null:
		(r["farm"] as Button).pressed.emit()
	ok("c0: больше не делит — ответ хоста", await wait_until(func() -> bool:
		return UI.pause.cats_note.text == UNSHARED, WAIT), UI.pause.cats_note.text)
	UI.pause.close()
	await barrier("unshared")
	await barrier("locked")
	r = await _cat_row("Борис")
	if not r.is_empty() and r["farm"] != null:
		(r["farm"] as Button).pressed.emit()
	ok("c0: снова делит", await wait_until(func() -> bool: return UI.pause.cats_note.text == SHARED, WAIT),
			UI.pause.cats_note.text)
	await barrier("shared2")
	# Борис ушёл: на странице он строкой «Борис · не в игре» — с кнопкой «Не делить хозяйство».
	ok("c0: Борис вышел", await wait_until(func() -> bool:
		for e in Net.roster():
			if String(e.get("nick", "")) == "Борис":
				return false
		return true, 20.0))
	await barrier("gone")
	# Лямбда меняет не переменную, а ячейку массива: присвоение внутри неё наружу не выходит.
	var held: Array = [{}]
	var found: bool = await wait_until(func() -> bool:
		UI.pause.refresh_cats()
		held[0] = _row_now("Борис")
		return not (held[0] as Dictionary).is_empty() and bool((held[0] as Dictionary).get("away", false)), WAIT)
	var away: Dictionary = held[0]
	ok("c0: ушедший друг — строкой «не в игре» с кнопкой «Не делить хозяйство»", found and away["farm"] != null
			and (away["farm"] as Button).text == "Не делить хозяйство", str(away))
	if found and away["farm"] != null:
		(away["farm"] as Button).pressed.emit()
	ok("c0: и без него из друзей он убран", await wait_until(func() -> bool:
		return UI.pause.cats_note.text == UNSHARED and NetLapse.net_mine.is_empty(), WAIT), UI.pause.cats_note.text)
	UI.pause.close()
	await barrier("gone_done")
	finish()


## Борис: сундук Ани открыт и закрыт по её кнопке.
func _boris() -> void:
	await barrier("in")
	await barrier("built")
	await wait_until(func() -> bool: return share_get("plan") is Dictionary, WAIT)
	var plan = share_get("plan")
	var full: Chest = World.machines.get(plan["full"]) as Chest if plan is Dictionary else null
	ok("c1: сундук Ани виден, заперт: она ни с кем не делит", full != null and await wait_until(func() -> bool:
		return full.net_guard, WAIT) and full.locked_to(player))
	player.invuln = 1.0e9
	var coal0: int = player.inv.count_of(IDs.I.COAL)
	var before_share: Array = await _move(full, NetCodec.Box.CHEST, 0, NetCodec.Box.INV, S1, 1)
	ok("c1: до доверия при Ане взять уголь нельзя", not bool(before_share[0])
			and String(before_share[1]) == LOCKED_HERE and player.inv.count_of(IDs.I.COAL) == coal0,
			String(before_share[1]))
	await barrier("seen0")
	await barrier("shared", -1, 60.0)
	ok("c1: хост сказал, что Аня делит с ним хозяйство, — её сундук без замка", full != null
			and await wait_until(func() -> bool: return NetLapse.shares_with_me(full.owner_uid), WAIT)
			and not full.locked_to(player))
	ok("c1: и строкой в ленте", await wait_until(func() -> bool:
		return notes_with("Котик Аня делит с тобой хозяйство: бери из его сундуков.") >= 1, WAIT), str(notes.slice(-3)))
	var first: Array = await _move(full, NetCodec.Box.CHEST, 0, NetCodec.Box.INV, S1, 1)
	ok("c1: уголь из её сундука берётся", bool(first[0]) and await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.COAL) == coal0 + 1, WAIT), String(first[1]))
	await barrier("taken")
	await barrier("machine_here")
	await barrier("away", -1, 60.0)
	var second: Array = await _move(full, NetCodec.Box.CHEST, 0, NetCodec.Box.INV, S2, 1)
	ok("c1: Ани нет в мире — друг берёт и без неё", bool(second[0]) and not full.locked_to(player)
			and await wait_until(func() -> bool: return player.inv.count_of(IDs.I.COAL) == coal0 + 2, WAIT), String(second[1]))
	await barrier("away_done")
	await barrier("back", -1, 200.0)
	await barrier("unshared", -1, 60.0)
	ok("c1: Аня больше не делит — замок у него на экране сразу", await wait_until(func() -> bool:
		return not NetLapse.shares_with_me(full.owner_uid), WAIT) and full.locked_to(player))
	ok("c1: и строкой в ленте", await wait_until(func() -> bool:
		return notes_with("Котик Аня больше не делит с тобой хозяйство.") >= 1, WAIT), str(notes.slice(-3)))
	var late: Array = await _move(full, NetCodec.Box.CHEST, 0, NetCodec.Box.INV, S1, 1)
	ok("c1: взять — отказ хоста без «её нет в мире»", not bool(late[0]) and String(late[1]) == LOCKED_HERE, String(late[1]))
	await barrier("locked")
	await barrier("shared2", -1, 60.0)
	finish()


## Строка котика nick на открытой странице «Котики в игре» (страницу открывает сама).
func _cat_row(nick: String) -> Dictionary:
	if not UI.pause.cats_box.visible:
		UI.pause.show_cats()
	var held: Array = [{}]
	await wait_until(func() -> bool:
		UI.pause.refresh_cats()
		held[0] = _row_now(nick)
		return not (held[0] as Dictionary).is_empty() and (held[0] as Dictionary).get("farm") != null, WAIT)
	return held[0]


func _row_now(nick: String) -> Dictionary:
	if UI.pause == null:
		return {}
	for r in UI.pause.cat_rows:
		if String(r.get("nick", "")) == nick:
			return r
	return {}


## Команда хосту и её ответ: [получилось, текст].
func _send(op: int, args: Dictionary) -> Array:
	var done: Array = [false, false, ""]
	InvOps.send(op, args, func(okk: bool, text: String) -> void:
		done[0] = true
		done[1] = okk
		done[2] = text)
	await wait_until(func() -> bool: return bool(done[0]), WAIT)
	return [bool(done[1]), String(done[2])]


## Переложить n угля между сундуком ch и рюкзаком.
func _move(ch: Chest, from: int, fslot: int, to: int, tslot: int, n: int) -> Array:
	return await _send(NetCodec.InvOp.MOVE, {"from": from, "fslot": fslot, "to": to, "tslot": tslot, "id": IDs.I.COAL,
			"n": n, "flags": 0, "cell": InvOps.cell_of(ch)})

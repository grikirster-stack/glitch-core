extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_lapse (docs/adr/0018-farmilka-calls.md, § 3.3 и § 3.5, этап С2): заброшенная ферма в
## сетевом мире — выделенный сервер и два игрока, часы сервера подменены.
##
##  * у Ани в мире сундук с углём, пустой сундук и копилка; и пока она в мире, её сундук для
##    Бориса заперт (решение владельца 19.12.2026, #984, п. 1; эпик #1516, Ф1): запись сети несёт
##    «сундук хозяйский», плашка — «чужой сундук», хост отказывает с её ником, без «её нет в мире»;
##    сама Аня из своего сундука берёт;
##  * Аня вышла: сервер запомнил час. На пятидесятый день она заходит и выходит — срок идёт
##    заново;
##  * сто первый день от первого ухода (пятьдесят первый от второго): сундук Ани заперт для
##    Бориса — взять, забрать всё и унести пустой сундук нельзя, положить можно; у открытого
##    сундука и у отказа — слова хозяина игры;
##  * о замке клиент знает заранее, из записи сети сундука: плашка говорит о нём до открытия,
##    кнопки «Забрать» нет, окно отказывает сразу — команда хосту не уходит;
##  * раздатчик, который Борис сам ставит к запертому сундуку, ничего из него не выдаёт: сервер
##    помнит, кто поставил постройку; Борис видит причину в подсказке раздатчика и в ленте;
##  * вещь, что ждёт хозяйку, берёт только она, даже когда гость стоит ближе: ей запись
##    предмета идёт без замка, гостю — с замком (#969);
##  * хозяйство ушедшей работает на неё: её раздатчик бросает уголь из её сундука — он лежит
##    рядом с Борисом и ждёт Аню: в лапы не идёт, запись предмета несёт замок, в ленте —
##    почему; что носить червю в её ящик запроса, Борис не меняет — отказ хоста с её ником;
##  * сто сорок девятый день: до общего хозяйства день — плашка, окно и отказ называют срок;
##  * сто пятьдесят первый день: срок вышел — сундуки и копилка ничьи. В файле мира — когда кого
##    видели и чьё хозяйство стало общим; в снимке входа этого нет. Борис берёт уголь, уносит
##    сундук и копилку; у него на экране постройки ничьи, в хронике мира — запись;
##  * Аня возвращается: герой и рюкзак на месте, карточка говорит, что хозяйство стало общим.
## Счёт сроков, остальные постройки и сосед мира — в одиночном сценарии farm_lapse.

const WAIT: float = 12.0
## Вход клиента: процесс игры на занятой машине поднимается до сорока секунд, а сценарий стоит
## на том, что хозяйка вошла и вышла вовремя, — ждём с запасом.
const JOIN_WAIT: float = 100.0
const T0: int = 1900000000
const DAY: int = NetLapse.DAY_SEC
const SLOT: String = "mp_test_lapse"
const VISIT_FLAG: String = "--lapse-visit="
## Ячейки рюкзака Бориса под уголь из сундука (стартовый набор их не занимает).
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


func _has(rows: Array, part: String) -> bool:
	for row in rows:
		if String(row[0]).contains(part):
			return true
	return false


## Хозяева построек в клетках at, как их видит этот процесс (клетка пуста — её в списке нет).
static func _owners_at(at: Array) -> Array:
	var out: Array = []
	for c in at:
		var m = World.machines.get(c)
		if m != null and is_instance_valid(m):
			out.append(int(m.get("owner_uid")))
	return out


static func _chronicle_has(part: String) -> bool:
	for rec in Chronicle.list:
		if Chronicle.body(rec).contains(part):
			return true
	return false


## Клиент: предмет id на земле, о котором хост сказал «ждёт другого игрока» (null — такого нет).
func _waiting_item(id: int) -> ItemEntity:
	var e: ItemEntity = _net_item(id)
	return e if e != null and e.net_kept else null


## Клиент: предмет id от хоста (null — такого нет).
func _net_item(id: int) -> ItemEntity:
	for e in get_tree().get_nodes_in_group(ItemEntity.NET_GROUP):
		if is_instance_valid(e) and not e.is_queued_for_deletion() and e.net_id != 0 and e.item_id == id:
			return e
	return null


static func _coal(ch: Chest) -> int:
	var n: int = 0
	for s in ch.slots:
		if s.id == IDs.I.COAL:
			n += s.count
	return n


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
	Away.now_override = T0
	Chronicle.list = []
	Game.time_of_day = 0.3
	var uid: int = client_uid(0)
	var full_c: Vector2i = at + Vector2i(2, 0)
	var empty_c: Vector2i = at + Vector2i(4, 0)
	var pail_c: Vector2i = at + Vector2i(6, 0)
	MachineBase.place_machine("Chest", full_c)
	MachineBase.place_machine("Chest", empty_c)
	MachineBase.place_machine("Pail", pail_c)
	var full: Chest = World.machines.get(full_c) as Chest
	var empty: Chest = World.machines.get(empty_c) as Chest
	var pail: FishPail = World.machines.get(pail_c) as FishPail
	if full == null or empty == null or pail == null:
		ok("сундуки и копилка Ани поставлены", false)
		finish()
		return
	full.owner_uid = uid
	full.receive_item(IDs.I.COAL, 5)
	empty.owner_uid = uid
	pail.stamp(p0)
	pail.put(6)
	p0.inv.add(IDs.I.GLASS, 3)
	# Борису — раздатчик: он поставит его над сундуком Ани, когда тот будет заперт.
	var disp_c: Vector2i = full_c + Vector2i(0, -1)
	World.set_tile(disp_c.x, disp_c.y, IDs.T.AIR)
	p1.inv.add(IDs.I.DISPENSER, 1)
	ok("Аня у своего хозяйства, Борис — между её сундуками", await teleport_proxy(p0, World.cell_to_world(at))
			and await teleport_proxy(p1, World.cell_to_world(at + Vector2i(3, 0))))
	share_put("plan", {"full": full_c, "empty": empty_c, "pail": pail_c, "disp": disp_c})
	await barrier("built")

	# --- Вещь, что ждёт хозяйку (#969): лежит ближе к Борису, а берёт её только Аня. Ей самой
	# запись предмета идёт без замка, Борису — с замком.
	var gift: ItemEntity = ItemEntity.drop(IDs.I.WORM_SCALE, 2, World.cell_to_world(full_c))
	gift.vel = Vector2.ZERO
	gift.wait_for(uid)
	gift.pickup_delay = 600.0   # пока клиенты смотрят на неё, никто её не берёт
	ok("хост: вещь ждёт Аню — Борису она чужая, Ане своя", gift.kept() and gift.kept_from(p1) and not gift.kept_from(p0))
	await barrier("kept")
	gift.pickup_delay = 0.0
	ok("хост: вещь лежала ближе к Борису, а досталась Ане", await wait_until(func() -> bool:
		return p0.inv.count_of(IDs.I.WORM_SCALE) == 2, WAIT) and p1.inv.count_of(IDs.I.WORM_SCALE) == 0,
			"у Ани %d, у Бориса %d" % [p0.inv.count_of(IDs.I.WORM_SCALE), p1.inv.count_of(IDs.I.WORM_SCALE)])

	# --- Хозяйка в мире: её сундук всё равно её (Ф1) — Борис из него не берёт, сама Аня берёт.
	var coal_b: int = p1.inv.count_of(IDs.I.COAL)
	ok("хост: Аня в мире, а её сундук для Бориса заперт; ей самой — открыт", NetLapse.online(uid) and NetLapse.locked(full, p1)
			and not NetLapse.locked(full, p0))
	await barrier("open_take")
	ok("хост: Аня в мире — Борис из её сундука ничего не взял, а сама Аня взяла уголь", _coal(full) == 4
			and p1.inv.count_of(IDs.I.COAL) == coal_b, "в сундуке %d, у Бориса %d → %d" % [_coal(full), coal_b, p1.inv.count_of(IDs.I.COAL)])

	# --- Аня вышла: сервер запомнил час.
	ok("Аня вышла, Борис в мире", await wait_until(func() -> bool: return Net.peers.size() == clients, 20.0),
			"пиров %d" % Net.peers.size())
	ok("хост: выделенный сервер считает сроки сам; час ухода Ани записан, её сундук заперт для Бориса", NetLapse.active()
			and not NetLapse.forced and int(NetLapse.seen.get(uid, 0)) == T0 and NetLapse.locked(full, p1))

	# --- Пятидесятый день: она заходит и выходит — срок идёт заново.
	Away.now_override = T0 + 50 * DAY
	relaunch(0)
	ok("Аня зашла на пятидесятый день", await wait_players(1 + clients, JOIN_WAIT))
	await barrier("v1", -1, JOIN_WAIT)
	ok("Аня снова вышла", await wait_until(func() -> bool: return Net.peers.size() == clients, 20.0))
	ok("хост: срок Ани идёт от последнего входа", int(NetLapse.seen.get(uid, 0)) == T0 + 50 * DAY and full.owner_uid == uid)

	# --- Сто первый день от первого ухода: срок не вышел, сундук заперт.
	Away.now_override = T0 + 101 * DAY
	ok("хост: 101-й день (51-й от её последнего входа) — срок не вышел", NetLapse.sweep() == 0 and full.owner_uid == uid
			and empty.owner_uid == uid and pail.owner_uid == uid)
	await barrier("d101", 1)
	# Борис поставил раздатчик над запертым сундуком: импульс — и ничего.
	await barrier("disp", 1, 120.0)
	var disp: Dispenser = World.machines.get(disp_c) as Dispenser
	ok("хост: раздатчик Бориса стоит у сундука Ани, и сервер помнит, кто его поставил", disp != null
			and disp.placed_by == client_uid(1) and NetLapse.locked_for(full, disp),
			"поставил %d" % (disp.placed_by if disp != null else -1))
	var given: int = disp.dispense() if disp != null else -1
	ok("хост: из запертого сундука раздатчик Бориса ничего не выдал", given == IDs.I.NONE and _coal(full) == 5
			and disp != null and disp._locked, "выдал %d, угля %d" % [given, _coal(full)])
	await barrier("disp_done", 1)

	# --- Хозяйство ушедшей работает на неё (#969). Её раздатчик (справа от сундука, носиком
	# вправо — туда, где стоит Борис) бросает уголь из её сундука: вещь ждёт Аню. И ящик запроса
	# над площадкой: что носить червю, гость не меняет.
	var own_c: Vector2i = full_c + Vector2i(1, 0)
	var box_c: Vector2i = at + Vector2i(0, -2)
	World.set_tile(box_c.x, box_c.y, IDs.T.AIR)
	MachineBase.place_machine("Dispenser", own_c)
	MachineBase.place_machine("RequestBox", box_c)
	var own: Dispenser = World.machines.get(own_c) as Dispenser
	var box: RequestBox = World.machines.get(box_c) as RequestBox
	if own == null or box == null:
		ok("раздатчик и ящик запроса Ани поставлены", false)
		finish()
		return
	own.placed_by = uid
	box.owner_uid = uid
	var coal1: int = p1.inv.count_of(IDs.I.COAL)
	var thrown: int = own.dispense()
	var lying: ItemEntity = own._last
	ok("хост: раздатчик Ани бросил уголь из её сундука и без неё — вещь ждёт Аню", thrown == IDs.I.COAL and lying != null
			and lying.kept_for == uid and lying.kept() and lying.kept_from(p1) and not lying.despawn, "выдал %d" % thrown)
	share_put("own", {"box": box_c})
	await barrier("own", 1)
	await barrier("own_done", 1, 60.0)
	ok("хост: Борис стоял рядом — уголь лежит, в лапы ему не ушёл", is_instance_valid(lying) and not lying.is_queued_for_deletion()
			and lying.grounded and p1.inv.count_of(IDs.I.COAL) == coal1
			and lying.global_position.distance_to(p1.global_position) < ItemEntity.MAGNET_DIST,
			"угля у Бориса %d → %d" % [coal1, p1.inv.count_of(IDs.I.COAL)])
	ok("хост: ящик запроса Ани носит то же, что она выбрала", box.asks == 1 and box.keep == 0, "носит %d" % box.asks)
	# Убрать за собой: дальше сценарий считает уголь в сундуке.
	if is_instance_valid(lying):
		lying.queue_free()
	full.receive_item(IDs.I.COAL, 1)
	own.dismantle()
	box.dismantle()
	await barrier("d101_done", 1, 60.0)
	ok("хост: из запертого сундука ничего не ушло, а положенное Борисом легло", _coal(full) == 5 and World.machines.get(empty_c) == empty
			and World.machines.get(pail_c) == pail, "угля в сундуке %d" % _coal(full))
	Away.now_override = T0 + 149 * DAY
	ok("хост: 149-й день — у Ани прошло 99, всё её; до общего хозяйства день", NetLapse.sweep() == 0 and full.owner_uid == uid
			and NetLapse.days_left(full) == 1, "осталось дней %d" % NetLapse.days_left(full))
	await barrier("d149", 1)
	await barrier("d149_done", 1, 60.0)
	ok("хост: и за день до срока из сундука ничего не ушло", _coal(full) == 5, "угля %d" % _coal(full))

	# --- Сто пятьдесят первый: срок вышел.
	Away.now_override = T0 + 151 * DAY
	ok("хост: 151-й день — хозяйство Ани стало общим: сундуки и копилка ничьи", NetLapse.sweep() == 1 and full.owner_uid < 0
			and empty.owner_uid < 0 and pail.owner_uid < 0 and not NetLapse.locked(full, p1))
	Save.remove(SLOT)
	var saved: bool = Save.save_game(SLOT)
	var file: Dictionary = Save.decode(FileAccess.get_file_as_bytes(Save.path_for(SLOT))) if saved else {}
	var lapse: Dictionary = file.get("lapse", {})
	var note: Dictionary = (lapse.get("freed", {}) as Dictionary).get(uid, {})
	ok("хост: в файле мира — когда кого видели и чьё хозяйство стало общим", saved
			and int((lapse.get("seen", {}) as Dictionary).get(uid, 0)) == T0 + 50 * DAY and int(note.get("n", 0)) == 3
			and (lapse.get("cells", PackedInt32Array()) as PackedInt32Array).size() == 3, str(lapse))
	var join: Dictionary = Save.gather_join()
	var marks: Array = [0, 0]
	for rec in file.get("machines", []):
		if rec is Dictionary and int(rec.get("by", 0)) == client_uid(1):
			marks[0] += 1
	for rec in join.get("machines", []):
		if rec is Dictionary and rec.has("by"):
			marks[1] += 1
	ok("хост: в снимок входа сроки не идут — там uid игроков", not join.has("lapse"))
	ok("хост: кто поставил раздатчик — в файле мира есть, в снимке входа нет", int(marks[0]) == 1 and int(marks[1]) == 0, str(marks))
	Save.remove(SLOT)
	await barrier("d151", 1)
	await barrier("d151_done", 1, 60.0)
	ok("хост: Борис взял уголь, унёс пустой сундук и копилку", _coal(full) == 4 and World.machines.get(empty_c) == null
			and World.machines.get(pail_c) == null and p1.inv.count_of(IDs.I.CHEST) >= 1 and p1.inv.count_of(IDs.I.FISH_PAIL) >= 1,
			"угля %d" % _coal(full))

	# --- Аня возвращается.
	relaunch(0)
	ok("Аня вошла снова", await wait_players(1 + clients, JOIN_WAIT))
	await barrier("back", -1, JOIN_WAIT)
	ok("хост: карточка Ане ушла, запись о хозяйстве прочитана", coop()._away_due.is_empty() and not NetLapse.freed.has(uid))
	Away.now_override = -1
	NetLapse.reset()
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	if i == 0:
		await _anna()
		return
	await barrier("in")
	await barrier("built")
	await wait_until(func() -> bool: return share_get("plan") is Dictionary, WAIT)
	var plan = share_get("plan")
	if not (plan is Dictionary):
		ok("c1: план от хоста", false)
		finish()
		return
	var full_c: Vector2i = plan["full"]
	var empty_c: Vector2i = plan["empty"]
	var pail_c: Vector2i = plan["pail"]
	ok("c1: сундуки и копилка Ани видны", await wait_until(func() -> bool:
		return _owners_at([full_c, empty_c, pail_c]).size() == 3, WAIT))
	var full: Chest = World.machines.get(full_c) as Chest
	player.invuln = 1.0e9

	# --- Вещь, что ждёт Аню: у Бориса на экране она с замком и в лапы не идёт.
	ok("c1: вещь, что ждёт Аню, у Бориса с замком", await wait_until(func() -> bool:
		return _waiting_item(IDs.I.WORM_SCALE) != null, WAIT) and _waiting_item(IDs.I.WORM_SCALE).kept_here())
	await barrier("kept")

	# --- Хозяйка в мире: её сундук всё равно заперт для Бориса (Ф1), только без «её нет в мире».
	var coal0: int = player.inv.count_of(IDs.I.COAL)   # уголь есть и в стартовом наборе
	ok("c1: Аня в мире — запись сети говорит «сундук хозяйский», а не «её нет в мире»; Борису он заперт",
			await wait_until(func() -> bool: return full.net_guard and not full.net_locked, WAIT) and full.locked_to(player)
			and full.net_days == 0, "хозяйский %s, её нет %s" % [full.net_guard, full.net_locked])
	aim(full.global_position)
	await wait(0.4)
	ok("c1: плашка при хозяйке — «чужой сундук»", String(UI.hud.hint_text) == "Заперт: чужой сундук · [E] — открыть",
			"«%s»" % UI.hud.hint_text)
	var first: Array = await _move(full, NetCodec.Box.CHEST, 0, NetCodec.Box.INV, S1, 1)
	ok("c1: Аня в мире — взять из её сундука всё равно нельзя: отказ хоста с её ником, без «её нет в мире»",
			not bool(first[0]) and String(first[1]) == "Это сундук котика Аня: положить можно, взять — нет."
			and player.inv.count_of(IDs.I.COAL) == coal0, String(first[1]))
	await barrier("open_take")
	await barrier("v1", -1, 200.0)

	# --- Сто первый день: Ани нет — её сундук заперт.
	await barrier("d101", -1, 200.0)
	# О замке клиент знает из записи сети сундука — раньше, чем тронул его.
	var empty: Chest = World.machines.get(empty_c) as Chest
	ok("c1: запись сети сундуков Ани говорит о замке; срок не близко", await wait_until(func() -> bool:
		return full.net_locked and empty != null and empty.net_locked, WAIT) and full.locked_to(player) and full.net_days == 0,
			"заперт %s, дней %d" % [full.net_locked, full.net_days])
	aim(full.global_position)
	await wait(0.4)
	ok("c1: плашка у запертого сундука говорит о замке до того, как его открыли",
			String(UI.hud.hint_text) == "Заперт: хозяина нет в мире · [E] — открыть", "«%s»" % UI.hud.hint_text)
	ok("c1: кнопки «Забрать» у запертого пустого сундука нет", empty != null and not UI.hud._can_show_pickup(empty)
			and empty.pickup_denied() == "Хозяина этого сундука сейчас нет в мире: забрать его нельзя.",
			empty.pickup_denied() if empty != null else "")
	var take: Array = await _move(full, NetCodec.Box.CHEST, 0, NetCodec.Box.INV, S2, 1)
	ok("c1: Ани нет в мире — взять из её сундука нельзя, отказ называет хозяйку", not bool(take[0])
			and String(take[1]) == "Это сундук котика Аня, а его сейчас нет в мире: положить можно, взять — нет.", String(take[1]))
	var all: Array = await _send(NetCodec.InvOp.TAKE_ALL, {"cell": InvOps.cell_of(full)})
	ok("c1: «Забрать всё» — тоже отказ", not bool(all[0]) and String(all[1]).contains("взять — нет"), String(all[1]))
	var put: Array = await _move(full, NetCodec.Box.INV, _slot_with(IDs.I.COAL), NetCodec.Box.CHEST, 6, 1)
	ok("c1: положить в её сундук можно", bool(put[0])
			and await wait_until(func() -> bool: return player.inv.count_of(IDs.I.COAL) == coal0 - 1, WAIT), String(put[1]))
	var chests: int = player.inv.count_of(IDs.I.CHEST)
	await _press_x(World.cell_to_world(empty_c))
	ok("c1: её пустой сундук не унести — отказ словами", await wait_until(func() -> bool:
		return notes_with("нет в мире: забрать его нельзя") >= 1, WAIT) and player.inv.count_of(IDs.I.CHEST) == chests
			and World.machines.get(empty_c) is Chest, str(notes.slice(-3)))
	# E у запертого сундука: окно открывается, а строка говорит, что взять нельзя.
	aim(full.global_position)
	await wait(0.2)
	hold(KEY_E)
	var opened: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest != null, WAIT)
	release(KEY_E)
	clear_input()
	ok("c1: сундук открывается, строка говорит: положить можно, взять — нет", opened and await wait_until(func() -> bool:
		return notes_with("положить можно, взять — нет") >= 1, WAIT), str(notes.slice(-3)))
	# Окно знает о замке само: отказ — сразу, команда хосту не уходит.
	var local_all: int = UI.panel.take_all()
	var said_all: String = UI.panel.last_feedback
	UI.panel._click_chest(0, false)
	ok("c1: окно запертого сундука — заголовок с замком; «Забрать всё» и «взять в лапу» отказывают сразу, без хоста",
			UI.panel._chest_locked() and UI.panel._chest_caption().contains("заперт") and local_all == 0
			and said_all == "Хозяина этого сундука сейчас нет в мире: положить можно, взять — нет."
			and UI.panel.held.is_empty() and InvOps.pending_count() == 0,
			"«%s» | «%s», ждёт ответа %d" % [UI.panel._chest_caption(), said_all, InvOps.pending_count()])
	UI.panel.close()
	await wait(0.3)
	# Раздатчик к запертому сундуку: Борис ставит его сам — сервер помнит, чей он.
	var disp_c: Vector2i = plan["disp"]
	ok("c1: раздатчик пришёл в рюкзак", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.DISPENSER) >= 1, WAIT))
	ok("c1: Борис поставил раздатчик над сундуком Ани", await _place(IDs.I.DISPENSER, disp_c),
			str(World.machines.get(disp_c)))
	await barrier("disp", -1, 60.0)
	await barrier("disp_done", -1, 60.0)
	aim(World.cell_to_world(disp_c))
	await wait(0.4)
	ok("c1: раздатчик говорит, почему молчит, — подсказкой", await wait_until(func() -> bool:
		return String(UI.hud.hint_text).begins_with("Сундук рядом заперт: он чужой"), WAIT), "«%s»" % UI.hud.hint_text)
	ok("c1: и строкой в ленте — тому, кто его поставил", await wait_until(func() -> bool:
		return notes_with("Раздатчик: сундук котика Аня заперт, пока его нет в мире, — из него не берёт.") >= 1, WAIT),
			str(notes.slice(-3)))

	# --- Хозяйство Ани работает на неё: её раздатчик бросил уголь — он лежит рядом и ждёт Аню.
	await barrier("own", -1, 60.0)
	var coal2: int = player.inv.count_of(IDs.I.COAL)
	ok("c1: уголь из раздатчика Ани лежит рядом; запись предмета говорит: ждёт хозяина", await wait_until(func() -> bool:
		return _waiting_item(IDs.I.COAL) != null and _waiting_item(IDs.I.COAL).grounded, WAIT))
	await wait(1.5)
	var lying: ItemEntity = _waiting_item(IDs.I.COAL)
	ok("c1: в лапы он не идёт — лежит, виден, угля в рюкзаке столько же", lying != null and lying.visible and not lying.magnet
			and lying.kept_here() and player.inv.count_of(IDs.I.COAL) == coal2
			and lying.global_position.distance_to(player.global_position) < ItemEntity.MAGNET_DIST,
			"угля %d → %d" % [coal2, player.inv.count_of(IDs.I.COAL)])
	ok("c1: в ленте — почему", await wait_until(func() -> bool:
		return notes_with("Эта вещь — из хозяйства котика Аня: она ждёт его, взять её может только он.") >= 1, WAIT),
			str(notes.slice(-3)))
	# Ящик запроса Ани: что носить червю, гость не меняет.
	var own = share_get("own")
	var box_c: Vector2i = own["box"] if own is Dictionary else Vector2i(-1, -1)
	ok("c1: ящик запроса Ани заперт — клиент знает это из записи сети", await wait_until(func() -> bool:
		var b = World.machines.get(box_c)
		return b is RequestBox and (b as RequestBox).net_locked, WAIT))
	var box: RequestBox = World.machines.get(box_c) as RequestBox
	ok("c1: окно ящика откажет само: настройки менять нельзя", box != null
			and box.settings_denied(player) == "Хозяина этого ящика сейчас нет в мире: настройки менять нельзя.",
			box.settings_denied(player) if box != null else "")
	var ask: Array = await _send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(box_c), "act": RequestBox.ACT_ASK, "arg": 2})
	ok("c1: команда «что носить» от гостя — отказ хоста, с ником хозяйки",
			String(ask[1]) == "Это ящик котика Аня, а его сейчас нет в мире: настройки менять нельзя.", String(ask[1]))
	await barrier("own_done")
	await barrier("d101_done")

	# --- Сто сорок девятый день: до общего хозяйства день — сундук говорит об этом.
	await barrier("d149", -1, 200.0)
	ok("c1: срок пришёл в записи сети сундука", await wait_until(func() -> bool: return full.net_days == 1, WAIT)
			and full.net_locked, "дней %d" % full.net_days)
	aim(full.global_position)
	await wait(0.4)
	ok("c1: плашка и окно называют срок", String(UI.hud.hint_text) == "Заперт, через 1 день станет общим · [E] — открыть"
			and full.locked_line() == "Хозяина этого сундука сейчас нет в мире: положить можно, взять — нет. Через 1 день он станет общим.",
			"«%s» | «%s»" % [UI.hud.hint_text, full.locked_line()])
	var late: Array = await _move(full, NetCodec.Box.CHEST, 0, NetCodec.Box.INV, S2, 1)
	ok("c1: отказ хоста — с ником хозяйки и сроком", not bool(late[0]) and String(late[1])
			== "Это сундук котика Аня, а его сейчас нет в мире: положить можно, взять — нет. Через 1 день он станет общим.",
			String(late[1]))
	await barrier("d149_done")

	# --- Сто пятьдесят первый: хозяйство общее.
	await barrier("d151", -1, 200.0)
	ok("c1: постройки Ани у него на экране ничьи", await wait_until(func() -> bool:
		return _owners_at([full_c, empty_c, pail_c]) == [-1, -1, -1], WAIT), str(_owners_at([full_c, empty_c, pail_c])))
	ok("c1: в ленте — строка: ферму можно разобрать", await wait_until(func() -> bool:
		return notes_with("Хозяйство котика Аня стало общим: его можно разобрать") >= 1, WAIT), str(notes.slice(-3)))
	ok("c1: в хронике мира — запись о ничьей ферме", await wait_until(func() -> bool:
		return _chronicle_has("Хозяйство котика Аня стало общим — построек: 3"), WAIT), str(Chronicle.lines()))
	var free: Array = await _move(full, NetCodec.Box.CHEST, 0, NetCodec.Box.INV, S2, 1)
	ok("c1: уголь из ничьего сундука берётся", bool(free[0])
			and await wait_until(func() -> bool: return player.inv.count_of(IDs.I.COAL) == coal0, WAIT), String(free[1]))
	await _press_x(World.cell_to_world(empty_c))
	ok("c1: пустой сундук уносится [X]", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.CHEST) == chests + 1 and World.machines.get(empty_c) == null, WAIT),
			"сундуков %d → %d" % [chests, player.inv.count_of(IDs.I.CHEST)])
	var pails: int = player.inv.count_of(IDs.I.FISH_PAIL)
	await _press_x(World.cell_to_world(pail_c))
	ok("c1: копилка уносится [X]", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FISH_PAIL) == pails + 1 and World.machines.get(pail_c) == null, WAIT),
			"копилок %d → %d" % [pails, player.inv.count_of(IDs.I.FISH_PAIL)])
	await barrier("d151_done")
	await barrier("back", -1, 200.0)
	ok("c1: Борис никуда не уходил — карточки ему нет", coop().away_rows.is_empty())
	finish()


## Аня: первый вход — строит и уходит; второй (пятидесятый день) — заходит и уходит; третий —
## возвращается после срока.
func _anna() -> void:
	match visit():
		0:
			await barrier("in")
			await barrier("built")
			# Вещь, что ждёт её саму: у неё на экране — без замка.
			ok("c0: вещь, что ждёт саму Аню, у неё на экране без замка", await wait_until(func() -> bool:
				return _net_item(IDs.I.WORM_SCALE) != null, WAIT) and not _net_item(IDs.I.WORM_SCALE).net_kept
					and not _net_item(IDs.I.WORM_SCALE).kept_here())
			# Свой сундук при себе: у Ани на экране он открыт — запись говорит «хозяйский», а он её.
			var plan = share_get("plan")
			var full: Chest = World.machines.get(plan["full"]) as Chest if plan is Dictionary else null
			ok("c0: свой сундук у Ани на экране открыт: «хозяйский», а хозяйка — она", full != null
					and await wait_until(func() -> bool: return full.net_guard, WAIT) and not full.locked_to(player)
					and full.pickup_denied() == "")
			var coal_a: int = player.inv.count_of(IDs.I.COAL)
			var mine: Array = await _move(full, NetCodec.Box.CHEST, 0, NetCodec.Box.INV, S1, 1) if full != null else [false, ""]
			ok("c0: из своего сундука Аня берёт", bool(mine[0]) and await wait_until(func() -> bool:
				return player.inv.count_of(IDs.I.COAL) == coal_a + 1, WAIT), String(mine[1]))
			await barrier("kept")
			await barrier("open_take")
			finish()
		1:
			await barrier("v1", -1, 120.0)
			finish()
		_:
			await _back()


func _back() -> void:
	var got: bool = await wait_until(func() -> bool: return not coop().away_rows.is_empty(), WAIT)
	var rows: Array = coop().away_rows
	ok("c0: хост прислал карточку вернувшейся", got, str(rows))
	ok("c0: сколько её не было — от последнего входа", got and String(rows[0][0]) == "С возвращением! Тебя не было 101 дн.",
			str(rows[0]) if got else "")
	ok("c0: хозяйство стало общим, герой и рюкзак на месте", _has(rows, "Тебя не было больше 100 дней — твоё хозяйство стало общим")
			and _has(rows, "Герой и рюкзак — на месте"), str(rows))
	ok("c0: рюкзак и правда на месте — стекло, что лежало в нём до ухода", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.GLASS) >= 3, WAIT), "стекла %d" % player.inv.count_of(IDs.I.GLASS))
	var shown: bool = got and UI.pause != null and UI.pause.show_away(rows)
	ok("c0: карточка «С возвращением!» открывается", shown and UI.pause.visible and UI.pause.away_box.visible)
	if UI.pause != null:
		UI.pause.close()
	await barrier("back")
	finish()


# ------------------------------------------------------------------ КОМАНДЫ КЛИЕНТА

## Команда хосту и её ответ: [получилось, текст].
func _send(op: int, args: Dictionary) -> Array:
	var done: Array = [false, false, ""]
	InvOps.send(op, args, func(okk: bool, text: String) -> void:
		done[0] = true
		done[1] = okk
		done[2] = text)
	await wait_until(func() -> bool: return bool(done[0]), WAIT)
	return [bool(done[1]), String(done[2])]


## Первая ячейка рюкзака с предметом id (−1 — нет такой).
func _slot_with(id: int) -> int:
	for k in player.inv.slots.size():
		if not player.inv.slots[k].is_empty() and player.inv.slots[k].id == id:
			return k
	return -1


## Переложить n угля между сундуком ch и рюкзаком.
func _move(ch: Chest, from: int, fslot: int, to: int, tslot: int, n: int) -> Array:
	return await _send(NetCodec.InvOp.MOVE, {"from": from, "fslot": fslot, "to": to, "tslot": tslot, "id": IDs.I.COAL,
			"n": n, "flags": 0, "cell": InvOps.cell_of(ch)})


## Поставить предмет item из хотбара в клетку c: выбрать, навести, ПКМ. true — постройка встала.
func _place(item: int, c: Vector2i) -> bool:
	var slot: int = -1
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].id == item and not player.inv.slots[k].is_empty():
			slot = k
			break
	if slot < 0:
		return false
	player.inv.selected = slot
	await wait(0.3)
	aim(World.cell_to_world(c))
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var placed: bool = await wait_until(func() -> bool:
		var m = World.machines.get(c)
		return m != null and is_instance_valid(m), WAIT)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	return placed


## [X] по постройке в точке at.
func _press_x(at: Vector2) -> void:
	aim(at)
	await wait(0.2)
	hold(KEY_X)
	await wait(0.4)
	release(KEY_X)
	await wait(0.2)

extends ScenarioBase
## Заброшенная ферма в сетевом мире (docs/adr/0018-farmilka-calls.md, § 3.3 и § 3.5, этап С2;
## docs/come-back.md, «В сетевом мире») — то, что считает выделенный сервер, без второго процесса:
##  * сундук и ящики хозяйки заперты для чужого — и пока её нет в мире, и при ней (Ф1 эпика
##    #1516): взять и забрать сам сундук нельзя, ей самой — можно; свой сундук, ничей сундук и своя
##    игра по сети — без замка;
##  * 99 дней без хозяйки — всё её; на сто первый хозяйство общее: сундуки, ящики, копилка,
##    рабочее место, нора, прилавок, площадка почты и росток света — ничьи, работник ушёл ждать
##    хозяйку, червь вернулся к диким, замка нет, копилку снимает любой — рыбки ему;
##  * хозяйка, вошедшая на пятидесятый день, сдвигает срок: отсчёт идёт от последнего входа;
##  * вошла с опозданием — хозяйство уже общее: срок идёт и пока пустой мир спит;
##  * хроника мира пишет о ничьей ферме; сосед получает её в просьбе к голове — что и где, без
##    ников; забрали постройки — фермы в списке нет;
##  * вернувшейся — карточка: сколько её не было, что хозяйство стало общим, что герой и рюкзак
##    на месте и что котик-работник её ждёт; один раз;
##  * сроки пишутся в сохранение мира и читаются обратно; мир, записанный до реестра, никого не
##    выселяет задним числом: срок идёт от отметки ухода, а нет её — с загрузки;
##  * сервер отмечает на диске, что он жив; простоял выключенным — это время хозяевам в срок
##    не идёт, а короткий перезапуск простоем не считается;
##  * срок задаёт флаг сервера --farm-lapse=ДНЕЙ: тридцать дней — тридцать, ноль — никогда.
## Сама сеть (команды сундука клиента, файл мира, вход и выход) — в mp_lapse.

const ANNA: int = 7001
const BORIS: int = 7002
const VERA: int = 7003
const T0: int = 1900000000
const DAY: int = NetLapse.DAY_SEC


## Игрок «в мире»: у хозяйки, которая сейчас тут, сундук открыт.
class Guest:
	extends Node2D
	var net_uid: int = 0
	var nick: String = ""
	var server_ghost: bool = false


var _row: int = 0
var _bx: int = 0
var _uid0: int = 0
var _nick0: String = ""
var _chron0: Array = []
var _time0: float = 0.0
var _keeper0: Vector2i = Vector2i(-1, -1)
var _parked0: Dictionary = {}
var _cells: Array = []


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_time0 = Game.time_of_day
	Game.time_of_day = 0.3
	_row = stand_in_corridor(0) - 1
	_bx = World.beacon_cell.x
	_uid0 = int(player.net_uid)
	_nick0 = String(player.nick)
	_chron0 = Chronicle.list.duplicate(true)
	_keeper0 = World.keeper_cell
	_parked0 = Net.parked.duplicate(true)
	Chronicle.list = []
	Game.farm.clear()
	Game.workers_waiting.clear()
	NetLapse.reset()
	NetLapse.forced = true
	Away.now_override = T0
	await wait(0.3)
	_build()
	_lock()
	_term()
	_late()
	_keeper()
	_card()
	_saved()
	_downtime()
	_flag()
	_cleanup()
	finish()


func _at(dx: int) -> Vector2i:
	return Vector2i(_bx + dx, _row)


## Постройка хозяина uid в клетке dx от маяка: ставит свой герой, метка — его.
func _place(kind: String, dx: int, uid: int) -> MachineBase:
	var was: int = int(player.net_uid)
	player.net_uid = uid
	var m: MachineBase = put_machine(kind, _at(dx), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = uid
		if kind == "Chest":
			(m as Chest).lock = 30   # замок со значками: без него сундук открыт всем (symbol_lock)
	player.net_uid = was
	_cells.append(_at(dx))
	return m


func _owner(dx: int) -> int:
	return NetLapse.owner_of(World.machines.get(_at(dx)))


func _has(rows: Array, part: String) -> bool:
	for row in rows:
		if String(row[0]).contains(part):
			return true
	return false


# ------------------------------------------------------------------ ХОЗЯЙСТВО АНИ

func _build() -> void:
	player.nick = "Аня"
	var chest: Chest = _place("Chest", 3, ANNA) as Chest
	chest.receive_item(IDs.I.COAL, 5)
	_place("Chest", 4, ANNA)                       # пустой сундук
	(_place("RequestBox", 5, ANNA) as RequestBox).put(IDs.I.STONE, 4)
	_place("OrderBox", 6, ANNA)
	(_place("Pail", 8, ANNA) as FishPail).fish = 6
	var basket: Workplace = _place("Basket", 10, ANNA) as Workplace
	player.net_uid = ANNA
	basket.hire(player, 3)
	_place("WormFeeder", 12, ANNA)
	var burrow: WormBurrow = _place("WormBurrow", 13, ANNA) as WormBurrow
	burrow.adopt(player, 1)
	var stall: Stall = _place("Stall", 15, ANNA) as Stall
	stall.set_process(false)
	_place("Mail", 17, ANNA)
	_place("LightBud", 19, ANNA)
	# Сундук Веры и сундук Бориса — рядом; ничей — тоже.
	(_place("Chest", 22, VERA) as Chest).receive_item(IDs.I.IRON_ORE, 7)
	(_place("Chest", 24, BORIS) as Chest).receive_item(IDs.I.SAND, 2)
	var free: Chest = put_machine("Chest", _at(26), 0) as Chest
	free.receive_item(IDs.I.STONE, 1)
	_cells.append(_at(26))
	ok("хозяйство Ани поставлено: десять её построек (кормушка — ничья), работник нанят, червь в норе", NetLapse._owners().get(ANNA, []).size() == 10
			and basket.worker > 0 and burrow.has_worm, "построек %d" % NetLapse._owners().get(ANNA, []).size())
	# Аня и Вера выходят из мира (NetCoop._on_left): сервер запомнил час; в мире остаётся Борис.
	Net.parked[ANNA] = {"nick": "Аня", "state": {}}
	NetLapse.touch(ANNA)
	NetLapse.touch(VERA)
	player.net_uid = BORIS
	player.nick = "Борис"


# ------------------------------------------------------------------ ЗАМОК

func _lock() -> void:
	var chest: Chest = World.machines.get(_at(3)) as Chest
	var empty: Chest = World.machines.get(_at(4)) as Chest
	var box: Chest = World.machines.get(_at(5)) as Chest
	ok("хозяйки нет в мире — её сундук, пустой сундук и ящик червя заперты для Бориса", NetLapse.locked(chest, player)
			and NetLapse.locked(empty, player) and NetLapse.locked(box, player))
	ok("запертый пустой сундук не забрать: отказ называет хозяйку", Tr.shown(empty.pickup_denied_for(player))
			== "Это сундук котика Аня, а его сейчас нет в мире: забрать его нельзя." and not player._can_dismantle(empty),
			Tr.shown(empty.pickup_denied_for(player)))
	ok("у сундука — слова: положить можно, взять — нет", NetLapse.locked_text(ANNA)
			== "Это сундук котика Аня, а его сейчас нет в мире: положить можно, взять — нет.", NetLapse.locked_text(ANNA))
	# Команды сундука клиента решает хост (InvOps): взять, переложить внутри, обменять — нельзя.
	var take: Dictionary = {"flags": 0, "id": IDs.I.COAL}
	var swap: Dictionary = {"flags": NetCodec.MOVE_SWAP, "id": IDs.I.STONE}
	ok("команда «взять из сундука» — отказ, «положить» — можно, обмен стопки на лежащую — отказ",
			InvOps._takes_from_locked(player, chest, NetCodec.Box.CHEST, NetCodec.Box.INV, 0, take)
			and not InvOps._takes_from_locked(player, chest, NetCodec.Box.INV, NetCodec.Box.CHEST, 3, take)
			and InvOps._takes_from_locked(player, chest, NetCodec.Box.INV, NetCodec.Box.CHEST, 0, swap)
			and not InvOps._takes_from_locked(player, chest, NetCodec.Box.INV, NetCodec.Box.CHEST, 5, swap))
	ok("свой сундук и ничей — без замка", not NetLapse.locked(World.machines.get(_at(24)), player)
			and not NetLapse.locked(World.machines.get(_at(26)), player)
			and (World.machines.get(_at(24)) as Chest).pickup_denied_for(player) == "")
	# Хозяйка в мире — сундук под замком и ящик всё равно заперты для Бориса: вход хозяйки сам по себе
	# гостю права брать не даёт. Ей самой — открыты.
	var anna: Guest = Guest.new()
	anna.net_uid = ANNA
	Game.players.append(anna)
	var shut_with_owner: bool = NetLapse.locked(chest, player) and NetLapse.locked(empty, player) and NetLapse.locked(box, player) \
			and NetLapse.online(ANNA) and NetLapse.days_away(ANNA) == 0
	var open_to_owner: bool = not NetLapse.locked(chest, anna) and not NetLapse.locked(box, anna)
	var said: String = NetLapse.locked_text(ANNA)
	var said_pickup: String = Tr.shown(empty.pickup_denied_for(player))
	Game.players.erase(anna)
	anna.free()
	ok("хозяйка в мире — её сундук и ящик всё равно заперты для Бориса, а ей самой открыты", shut_with_owner and open_to_owner
			and NetLapse.locked(chest, player))
	ok("при хозяйке слова о замке — без «его сейчас нет в мире»", said == "Это сундук котика Аня: положить можно, взять — нет."
			and said_pickup == "Это сундук котика Аня: забрать его нельзя.", "%s | %s" % [said, said_pickup])
	NetLapse.forced = false
	ok("своя игра по сети и одиночная — замка нет", not NetLapse.locked(chest, player) and empty.pickup_denied_for(player) == "")
	NetLapse.forced = true


# ------------------------------------------------------------------ СРОК

func _term() -> void:
	var pail: FishPail = World.machines.get(_at(8)) as FishPail
	var basket: Workplace = World.machines.get(_at(10)) as Workplace
	var burrow: WormBurrow = World.machines.get(_at(13)) as WormBurrow
	# Вера заходит на пятидесятый день и выходит: её срок идёт заново.
	Away.now_override = T0 + 50 * DAY
	var vera: Guest = Guest.new()
	vera.net_uid = VERA
	Game.players.append(vera)
	NetLapse.sweep_before(VERA)
	Game.players.erase(vera)
	vera.free()
	NetLapse.touch(VERA)
	ok("Вера зашла на пятидесятый день — сервер запомнил этот день", int(NetLapse.seen.get(VERA, 0)) == T0 + 50 * DAY
			and int(NetLapse.seen.get(ANNA, 0)) == T0)
	# Девяносто девять дней без Ани.
	Away.now_override = T0 + 99 * DAY
	ok("99 дней без хозяйки: срок не вышел — всё её, сундук заперт", NetLapse.sweep() == 0 and _owner(3) == ANNA
			and _owner(8) == ANNA and NetLapse.days_away(ANNA) == 99 and NetLapse.locked(World.machines.get(_at(3)), player)
			and basket.worker > 0 and burrow.has_worm)
	Away.now_override = T0 + 100 * DAY
	ok("ровно сто дней — ещё её", NetLapse.sweep() == 0 and _owner(3) == ANNA)
	# Сто первый день.
	Away.now_override = T0 + 101 * DAY
	var freed: int = NetLapse.sweep()
	var owners: Array = []
	for dx in [3, 4, 5, 6, 8, 10, 13, 15, 17, 19]:
		owners.append(_owner(dx))
	ok("101 день: хозяйство Ани стало общим — сундуки, ящики, копилка, место, нора, прилавок, почта и росток ничьи",
			freed == 1 and owners.all(func(uid) -> bool: return int(uid) < 0), "освободилось хозяйств %d, хозяева %s" % [freed, str(owners)])
	ok("вещи остались на месте: уголь в сундуке, камень в ящике, рыбки в копилке", (World.machines.get(_at(3)) as Chest).slots[0].count == 5
			and not (World.machines.get(_at(5)) as Chest).is_empty() and pail.fish == 6)
	ok("работник ушёл ждать хозяйку, червь вернулся к диким, покупателей у прилавка нет", basket.worker == 0
			and Workers.waiting_of(ANNA).size() == 1 and not burrow.has_worm
			and (World.machines.get(_at(15)) as Stall).queue.is_empty(), "ждут хозяйку: %d" % Workers.waiting_of(ANNA).size())
	ok("ник хозяйки с построек снят", String(pail.owner_nick) == "" and String(basket.owner_nick) == ""
			and String(burrow.owner_nick) == "")
	ok("замка больше нет: сундук открыт и забирается, копилку, место, нору, прилавок и почту снимет любой",
			not NetLapse.locked(World.machines.get(_at(3)), player)
			and (World.machines.get(_at(4)) as Chest).pickup_denied_for(player) == "" and player._can_dismantle(World.machines.get(_at(4)))
			and [8, 10, 13, 15, 17].all(func(dx) -> bool: return (World.machines.get(_at(dx)) as MachineBase).pickup_denied_for(player) == ""))
	ok("чужое, чей срок не вышел, не тронуто: сундук Веры — её (51 день), сундук Бориса — его", _owner(22) == VERA
			and _owner(24) == BORIS and NetLapse.locked(World.machines.get(_at(22)), player))
	# Копилку снимает Борис: рыбки — ему.
	Game.fish_in_scenario = true
	var purse: int = Profile.read_fish()
	pail.loot(player)
	var got: int = Profile.read_fish() - purse
	Profile.spend_fish(got)
	Game.fish_in_scenario = false
	ok("ничью копилку снимает Борис — шесть рыбок ему", got == 6 and pail.fish == 0, "рыбок %d" % got)
	ok("второй проход ничего не меняет", NetLapse.sweep() == 0 and NetLapse.freed.size() == 1)
	# Хроника мира.
	var rec: Dictionary = Chronicle.list[Chronicle.list.size() - 1] if not Chronicle.list.is_empty() else {}
	ok("хроника мира пишет о ничьей ферме", Chronicle.body(rec).contains("Хозяйство котика Аня стало общим — построек: 10"),
			Chronicle.body(rec))
	ok("тем, кто в мире, — строка в ленту: ферму можно разобрать",
			note_has("Хозяйство котика Аня стало общим: его можно разобрать и построить своё."))
	# Срок Веры — от её последнего входа.
	Away.now_override = T0 + 149 * DAY
	ok("149-й день: Вера заходила на пятидесятый — у неё прошло 99, сундук её", NetLapse.sweep() == 0 and _owner(22) == VERA
			and NetLapse.days_away(VERA) == 99)
	Away.now_override = T0 + 151 * DAY
	ok("151-й день: и её срок вышел — сундук общий", NetLapse.sweep() == 1 and _owner(22) < 0
			and not NetLapse.locked(World.machines.get(_at(22)), player))


# ------------------------------------------------------------------ ОПОЗДАВШИЙ

func _late() -> void:
	# Мир спал: проверить срок было некому. Хозяин входит на сто двадцатый день — опоздал.
	var late: int = 7010
	var chest: Chest = _place("Chest", 28, late) as Chest
	NetLapse.seen[late] = Away.now() - 120 * DAY
	var hero: Guest = Guest.new()
	hero.net_uid = late
	Game.players.append(hero)
	NetLapse.sweep_before(late)
	ok("хозяин вошёл в спавший мир с опозданием — хозяйство уже общее, а его самого сервер запомнил", chest.owner_uid < 0
			and NetLapse.freed.has(late) and int(NetLapse.seen.get(late, 0)) == Away.now())
	# Другой хозяин вошёл вовремя: его сундук — его, срок идёт заново.
	var fine: int = 7011
	var kept: Chest = _place("Chest", 29, fine) as Chest
	NetLapse.seen[fine] = Away.now() - 60 * DAY
	hero.net_uid = fine
	NetLapse.sweep_before(fine)
	ok("хозяин вошёл на шестидесятый день — сундук его, срок идёт заново", kept.owner_uid == fine
			and not NetLapse.freed.has(fine) and int(NetLapse.seen.get(fine, 0)) == Away.now())
	Game.players.erase(hero)
	hero.free()
	NetLapse.take_note(late)
	kept.owner_uid = -1
	NetLapse.seen.erase(fine)
	# Постройка старше реестра: о хозяине мир ничего не знает — срок с этой минуты.
	var old: Chest = _place("Chest", 30, 7012) as Chest
	ok("хозяин, о котором мир ничего не знает, — срок с этой минуты", NetLapse.sweep() == 0 and old.owner_uid == 7012
			and int(NetLapse.seen.get(7012, 0)) == Away.now())
	old.owner_uid = -1
	NetLapse.seen.erase(7012)


# ------------------------------------------------------------------ СОСЕД МИРА

func _keeper() -> void:
	World.keeper_cell = _at(-40)
	var spots: Array = NetLapse.spots(World.keeper_cell)
	var first: Dictionary = spots[0] if not spots.is_empty() else {}
	ok("сосед видит ничью ферму: одна на всех, что стоит и где от поста", spots.size() == 1 and int(first.get("n", 0)) == 12
			and String(first.get("what", "")) == "сундук ×4, копилка, корзина, нора червя и другое" and int(first.get("dx", 0)) > 40, str(spots))
	var ask: Dictionary = KeeperHead.ask({"name": "Попрыгун", "prompt": "", "palette": ["STONE"]}, 1, [])
	var free: Array = (ask.get("world", {}) as Dictionary).get("free", [])
	var line: Dictionary = free[0] if not free.is_empty() else {}
	ok("в просьбе к голове — что и где, без ников", free.size() == 1 and String(line.get("where", "")).contains("вправо")
			and String(line.get("where", "")).ends_with("от поста") and not JSON.stringify(ask).contains("Аня"), str(free))
	# Забрали сундук и поставили свой — клетка уходит из памяти.
	var gone: Chest = World.machines.get(_at(4)) as Chest
	gone.owner_uid = BORIS
	remove_machine(_at(3))
	_cells.erase(_at(3))
	var after: Array = NetLapse.spots(World.keeper_cell)
	ok("сундук забрали, другой стал чьим-то — в ферме на две постройки меньше", after.size() == 1 and int(after[0]["n"]) == 10
			and not NetLapse.cells.has(_at(3)) and not NetLapse.cells.has(_at(4)), str(after))
	gone.owner_uid = -1


# ------------------------------------------------------------------ ХОЗЯЙКА ВЕРНУЛАСЬ

func _card() -> void:
	player.net_uid = ANNA
	player.nick = "Аня"
	var note: Dictionary = NetLapse.freed.get(ANNA, {})
	var rows: Array = NetAway.rows(player, {})
	ok("вернувшейся — карточка: сколько её не было и что хозяйство стало общим", rows.size() == 4
			and String(rows[0][0]) == "С возвращением! Тебя не было 151 дн."
			and _has(rows, "Тебя не было больше 100 дней — твоё хозяйство стало общим"), str(rows))
	ok("герой и рюкзак на месте, котик-работник ждёт", _has(rows, "Герой и рюкзак — на месте")
			and _has(rows, "Котики-работники тебя ждут: поставь рабочее место — придут. Их: 1."), str(rows))
	ok("запись о хозяйстве: когда стало общим, когда её видели, сколько построек", int(note.get("n", 0)) == 10
			and int(note.get("at", 0)) == T0 + 101 * DAY and int(note.get("seen", 0)) == T0, str(note))
	ok("сказано один раз: во второй вход карточки нет", NetAway.rows(player, {}).is_empty() and not NetLapse.freed.has(ANNA))
	ok("строки влезают в пакет карточки", rows.size() <= Away.ROWS_MAX + 1
			and rows.all(func(row) -> bool: return String(row[0]).to_utf8_buffer().size() <= 255))
	# Поставила новое рабочее место — котик пришёл.
	var basket: Workplace = _place("Basket", 32, ANNA) as Workplace
	ok("поставила новое место — её котик пришёл", basket.worker > 0 and Workers.waiting_of(ANNA).is_empty())
	basket.worker = 0


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saved() -> void:
	NetLapse.seen[BORIS] = T0 + 151 * DAY
	NetLapse.freed[VERA] = {"at": T0 + 151 * DAY, "seen": T0 + 50 * DAY, "n": 1}
	var file: Dictionary = bytes_to_var(var_to_bytes(NetLapse.to_save()))
	var seen: Dictionary = NetLapse.seen.duplicate()
	var cells: int = NetLapse.cells.size()
	NetLapse.reset()
	var empty: bool = NetLapse.to_save().is_empty()
	NetLapse.from_save(file)
	ok("сроки, записи о ставших общими хозяйствах и клетки ничьих построек пишутся в сохранение и читаются обратно",
			empty and NetLapse.seen == seen and NetLapse.cells.size() == cells and cells > 0
			and int((NetLapse.freed.get(VERA, {}) as Dictionary).get("n", 0)) == 1, "хозяев %d, клеток %d" % [NetLapse.seen.size(), cells])
	# Мир записан до реестра: у Бориса отметка ухода (этап С1) — срок от неё; у хозяина без записи — с загрузки.
	var legacy: Chest = _place("Chest", 34, 7020) as Chest
	Away.now_override = T0 + 200 * DAY
	NetLapse.from_save(null, {BORIS: {"nick": "Борис", "away": {"at": T0 + 180 * DAY, "day": 3}}})
	ok("мир, записанный до реестра: срок — от отметки ухода, а нет её — с загрузки; никто не выселен задним числом",
			int(NetLapse.seen.get(BORIS, 0)) == T0 + 180 * DAY and int(NetLapse.seen.get(7020, 0)) == T0 + 200 * DAY
			and NetLapse.sweep() == 0 and legacy.owner_uid == 7020 and _owner(24) == BORIS)
	NetLapse.forced = false
	NetLapse.from_save(file)
	Away.now_override = T0 + 400 * DAY
	ok("своя игра сроков не считает: реестр читается, но никого не выселяет", NetLapse.sweep() == 0 and _owner(24) == BORIS
			and not NetLapse.seen.is_empty())


# ------------------------------------------------------------------ СЕРВЕР СТОЯЛ

func _downtime() -> void:
	var owner: int = 7030
	var path: String = NetLapse.alive_path("farm_lapse_test")
	NetLapse.forced = true
	NetLapse.reset()
	Away.now_override = T0
	var chest: Chest = _place("Chest", 36, owner) as Chest
	NetLapse.touch(owner)
	NetLapse.alive_file = path
	NetLapse._alive_at = 0
	NetLapse.beat()
	var first: int = NetLapse.alive_stamp(path)
	Away.now_override = T0 + 100
	NetLapse.beat()
	ok("сервер отмечает на диске, что он жив, — не чаще раза в пять минут", first == T0 and NetLapse.alive_stamp(path) == T0,
			"отметка %d" % NetLapse.alive_stamp(path))
	# Сервер жил ещё шестьдесят дней, потом его выключили на пятьдесят.
	Away.now_override = T0 + 60 * DAY
	NetLapse.beat()
	Away.now_override = T0 + 110 * DAY
	var down: int = NetLapse.skip_downtime(NetLapse.alive_stamp(path))
	ok("сервер стоял пятьдесят дней — войти было нельзя, и хозяевам в срок они не идут", down == 50 * DAY
			and int(NetLapse.seen.get(owner, 0)) == T0 + 50 * DAY and NetLapse.sweep() == 0 and chest.owner_uid == owner,
			"простой %d дн." % int(down / DAY))
	ok("короткий перезапуск простоем не считается; нет отметки — тоже", NetLapse.skip_downtime(Away.now() - 600) == 0
			and NetLapse.skip_downtime(0) == 0 and int(NetLapse.seen.get(owner, 0)) == T0 + 50 * DAY)
	Away.now_override = T0 + 151 * DAY
	ok("дальше срок идёт как обычно: сто дней работы сервера без хозяина — хозяйство общее", NetLapse.sweep() == 1
			and chest.owner_uid < 0)
	NetLapse.forced = false
	NetLapse.beat(true)
	ok("своя игра отметку не ведёт", NetLapse.alive_stamp(path) == T0 + 60 * DAY)
	NetLapse.alive_file = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# ------------------------------------------------------------------ СРОК ФЛАГОМ СЕРВЕРА

func _flag() -> void:
	ok("срок из флагов сервера: число дней, ноль — никогда; мусор и без флага — сто дней; предел — десять лет",
			NetLapse.days_from(PackedStringArray(["--server", "--farm-lapse=30"])) == 30
			and NetLapse.days_from(PackedStringArray(["--farm-lapse=0"])) == 0
			and NetLapse.days_from(PackedStringArray(["--farm-lapse=месяц"])) == Balance.FARM_LAPSE_DAYS
			and NetLapse.days_from(PackedStringArray()) == Balance.FARM_LAPSE_DAYS
			and NetLapse.days_from(PackedStringArray(["--farm-lapse=99999"])) == NetLapse.DAYS_MAX)
	NetLapse.forced = true
	NetLapse.reset()
	Away.now_override = T0
	var chest: Chest = _place("Chest", 38, 7040) as Chest
	var forever: Chest = _place("Chest", 39, 7041) as Chest
	NetLapse.touch(7040)
	NetLapse.days = 30
	Away.now_override = T0 + 30 * DAY
	var kept: bool = NetLapse.sweep() == 0 and chest.owner_uid == 7040
	Away.now_override = T0 + 31 * DAY
	ok("срок тридцать дней: на тридцатый день сундук его, на тридцать первый — общий", kept and NetLapse.sweep() == 1
			and chest.owner_uid < 0 and NetLapse.rule_text() == "хозяйство становится общим через 30 дн. без хозяина")
	NetLapse.touch(7041)
	NetLapse.days = 0
	Away.now_override = T0 + 3000 * DAY
	NetLapse.sweep_before(7042)
	ok("срок ноль — никогда: и через три тысячи дней сундук его, а для чужого заперт", NetLapse.sweep() == 0
			and forever.owner_uid == 7041 and NetLapse.locked(forever, player) and not NetLapse.lapses()
			and NetLapse.rule_text() == "хозяйство ушедшего остаётся его навсегда")
	NetLapse.days = Balance.FARM_LAPSE_DAYS
	NetLapse.forced = false


func _cleanup() -> void:
	for c in _cells:
		var m = World.machines.get(c)
		if m == null or not is_instance_valid(m):
			continue
		if m is WormBurrow:
			(m as WormBurrow).clear()
		if m is Workplace:
			(m as Workplace).worker = 0
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		remove_machine(c)
	player.net_uid = _uid0
	player.nick = _nick0
	World.keeper_cell = _keeper0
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

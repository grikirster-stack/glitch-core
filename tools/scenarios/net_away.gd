extends ScenarioBase
## Сетевой мир помнит уход игрока (docs/adr/0018-farmilka-calls.md, § 3, этап С1;
## docs/come-back.md, «В сетевом мире») — то, что считает хост, без второго процесса:
##  * мир сервера отдыхает, пока в нём никого нет, не больше двенадцати смен между входами
##    игроков: второй перезапуск пустого сервера ничего не добавляет, остаток запаса — столько
##    и отдыхает; своя игра запаса не ведёт;
##  * игрок вошёл в спавший мир — мир доходит по часам один раз, запас снова полный, а что
##    выросло, ждёт первого вошедшего (ServerKeeper.wake);
##  * отметка ухода: что лежало в сундуках, ящике червя и копилках игрока, рейсы его червей;
##  * вернулся — карточка: сколько не было, что прибавилось, рейсы, копилка «было и стало», кто
##    зовёт и кто заходил; чужие постройки не считаются; ничего не случилось или вышел на пять
##    минут — карточки нет; что выросло в мире, говорится один раз;
##  * сосед мира (ADR-016, этап В8): что он поставил, выкопал и построил со смены ухода — три
##    самых больших счёта, постройки устава, сколько своих (без придуманных моделью названий),
##    новая шахта; у кого хозяйства нет — отметка «когда ушёл» и карточка только о мире, а
##    «что выросло» остаётся первому вошедшему с хозяйством; строка не длиннее пакета;
##  * история «Кто стучит?» шла без него — в карточке одна строка: что сложено, что названо, пел ли котёнок; не
##    двигалась или отметка старой сборки — строки нет; длинная уступает старое, а не режется;
##  * копилку того, кого нет в мире, тени не трогают;
##  * запись сети прилавка несёт «заказ лежит в сундуке» — доска клиента не зовёт хозяина зря;
##  * запас отдыха мира пишется в сохранение, пока он не ноль.
## Набег дикого червя на ящик ушедшего — в сценарии worm_raid; сама сеть — в mp_away.

const UID: int = 7777
const T0: int = 1900000000

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _uid0: int = 0
var _dedicated0: bool = false
var _chron0: Array = []
var _time0: float = 0.0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_time0 = Game.time_of_day
	Game.time_of_day = 0.3
	_base = stand_in_corridor(0)
	_row = _base - 1
	_bx = World.beacon_cell.x
	_uid0 = int(player.net_uid)
	_dedicated0 = Net.dedicated
	_chron0 = Chronicle.list.duplicate(true)
	Game.farm.clear()
	Game.workers_waiting.clear()
	await wait(0.3)
	_budget()
	_wake()
	_card()
	_keeper_card()
	_tale_row()
	_pail()
	_stall_bit()
	_saved()
	_cleanup()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = int(player.net_uid)
	return m


func _has(rows: Array, part: String) -> bool:
	for row in rows:
		if String(row[0]).contains(part):
			return true
	return false


# ------------------------------------------------------------------ МИР СЕРВЕРА ОТДЫХАЕТ

func _budget() -> void:
	var cap: float = float(Balance.AWAY_MAX_DAYS) * Balance.DAY_LENGTH
	Net.dedicated = true
	Away.now_override = T0
	Game.rest_used = 0.0
	var first: Array = Away.welcome(T0 - 3600)
	var rested: float = Away.rested
	ok("сервер простоял час: мир отдохнул не больше двенадцати смен, запас отдыха израсходован", not first.is_empty()
			and is_equal_approx(rested, minf(3600.0, cap)) and is_equal_approx(Game.rest_used, rested)
			and Away.rest_left() <= cap - rested + 0.5, "отдых %.0f с, запас израсходован %.0f с" % [rested, Game.rest_used])
	Game.rest_used = cap
	var again: Array = Away.welcome(T0 - 3600)
	ok("сервер перезапустили снова, игроков не было — второй раз мир не отдыхает", again.is_empty() and Away.rested == 0.0
			and is_equal_approx(Game.rest_used, cap), "отдых %.0f с" % Away.rested)
	Game.rest_used = cap - 480.0
	Away.welcome(T0 - 3600)
	ok("остаток запаса — столько мир и отдыхает", absf(Away.rested - 480.0) < 0.5 and Away.rest_left() < 0.5,
			"отдых %.0f с, осталось %.0f с" % [Away.rested, Away.rest_left()])
	Net.dedicated = false
	Game.rest_used = 0.0
	Away.welcome(T0 - 3600)
	ok("своя игра запаса не ведёт: отдых — как раньше", is_equal_approx(Away.rested, minf(3600.0, cap))
			and Game.rest_used == 0.0, "отдых %.0f с, запас %.0f с" % [Away.rested, Game.rest_used])


func _wake() -> void:
	Net.dedicated = true
	Game.rest_used = 600.0
	NetAway.woke = {}
	var keeper: ServerKeeper = ServerKeeper.new()
	keeper._slept_unix = T0 - 1800
	keeper.wake()
	var dawns: int = int(floor(1800.0 / Balance.DAY_LENGTH))
	ok("игрок вошёл в мир, который спал полчаса: мир дошёл по часам, запас отдыха снова полный",
			is_equal_approx(Away.rested, 1800.0) and Game.rest_used == 0.0 and keeper._slept_unix == 0,
			"отдых %.0f с, запас %.0f с" % [Away.rested, Game.rest_used])
	ok("что выросло, пока мир спал, ждёт первого вошедшего", int(NetAway.woke.get("dawns", -1)) == dawns
			and NetAway.woke_at == T0, "рассветов %d из %d" % [int(NetAway.woke.get("dawns", -1)), dawns])
	var clock: float = Game.game_time
	Away.rested = 0.0
	keeper.wake()
	ok("мир не спал — вход игрока ничего не растит", Away.rested == 0.0 and is_equal_approx(Game.game_time, clock))
	keeper.free()
	NetAway.woke = {}
	Net.dedicated = false


# ------------------------------------------------------------------ ОТМЕТКА И КАРТОЧКА

func _card() -> void:
	player.net_uid = UID
	Away.now_override = T0
	var chest: Chest = _place("Chest", 3) as Chest
	chest.receive_item(IDs.I.COAL, 5)
	var pail: FishPail = _place("Pail", 5) as FishPail
	pail.fish = 6
	var feeder: WormFeeder = _place("WormFeeder", 8) as WormFeeder
	var burrow: WormBurrow = _place("WormBurrow", 9) as WormBurrow
	var box: RequestBox = _place("RequestBox", 10) as RequestBox
	burrow.adopt(player, 0)
	feeder.receive_item(IDs.I.APPLE, 3)
	burrow._settle()
	var who: String = burrow.worm_name()
	var key: String = "%d,%d" % [burrow.cell.x, burrow.cell.y]
	var mark: Dictionary = NetAway.mark(UID)
	ok("отметка ухода: что лежит в сундуках и копилках игрока, рейсы его червей, час и смена",
			mark.get("items") == {IDs.I.COAL: 5} and int(mark.get("fish", -1)) == 6 and mark.get("trips") == {key: burrow.trips}
			and int(mark.get("at", 0)) == T0 and int(mark.get("day", 0)) == Game.day_number, str(mark))
	var bare: Dictionary = NetAway.mark(UID + 5)
	ok("у кого в мире ничего нет — в отметке только когда ушёл; у героя без uid отметки нет",
			int(bare.get("at", 0)) == T0 and int(bare.get("day", 0)) == Game.day_number
			and (bare.get("items", {1: 1}) as Dictionary).is_empty() and int(bare.get("fish", -1)) == 0
			and NetAway.mark(0).is_empty() and NetAway.clean(bare) == bare, str(bare))
	ok("отметка из файла чистится: мусор — пусто, числа — в разумных пределах", NetAway.clean("x").is_empty()
			and NetAway.clean({"at": 0}).is_empty() and NetAway.clean(mark) == mark
			and int(NetAway.clean({"at": 5, "fish": -3, "items": {999999: 4}}).get("fish", -1)) == 0
			and (NetAway.clean({"at": 5, "items": {999999: 4}}).get("items", {1: 1}) as Dictionary).is_empty())
	# Час спустя ничего не изменилось и никто не заходил: говорить не о чем.
	Away.now_override = T0 + 3600
	Chronicle.list = []
	ok("за час ничего не случилось — карточки нет", NetAway.rows(player, mark).is_empty())
	# Хозяйство поработало: груз в сундуке и ящике червя, два рейса, рыбки на зарплату.
	chest.receive_item(IDs.I.COAL, 12)
	chest.receive_item(IDs.I.APPLE, 3)
	box.put(IDs.I.COAL, 8)
	burrow.trips += 2
	pail.fish = 4
	feeder.stock.clear()
	burrow._settle()
	burrow._try_leave()
	Chronicle.guest("Борис")
	# Чужой сундук рядом в счёт не идёт.
	var alien: Chest = put_machine("Chest", Vector2i(_bx + 12, _row), 0) as Chest
	alien.owner_uid = UID + 1
	alien.receive_item(IDs.I.IRON_ORE, 50)
	var rows: Array = NetAway.rows(player, mark)
	ok("вернулся через час: приветствие говорит, сколько не было", not rows.is_empty()
			and String(rows[0][0]) == "С возвращением! Тебя не было 1 ч.", str(rows[0] if not rows.is_empty() else []))
	ok("что прибавилось в его сундуках и ящике червя — чужой сундук не в счёт",
			_has(rows, "В сундуках прибавилось: уголь × 20, яблоко × 3.") and not _has(rows, "железная руда"), str(rows))
	ok("рейсы червя и копилка «было и стало»", _has(rows, "%s сходил в рейсы: 2." % who)
			and _has(rows, "В копилках было рыбок: 6, стало: 4."), str(rows))
	ok("кто зовёт и кто заходил", burrow.why == WormBurrow.Why.HUNGRY and _has(rows, "Зовёт %s · червь — голоден" % who)
			and _has(rows, "Заходили: Борис."), str(rows))
	ok("строк не больше, чем влезает в карточку, и каждая — не длиннее пакета", rows.size() <= Away.ROWS_MAX + 1
			and rows.all(func(row) -> bool: return String(row[0]).to_utf8_buffer().size() <= 255))
	_abroad("сундуки, рейсы, копилка, кто зовёт", mark, ["Борис"])
	# Вышел на пять минут — не уходил.
	Away.now_override = T0 + 300
	ok("вышел на пять минут — карточки нет", NetAway.rows(player, mark).is_empty())
	Away.now_override = T0 + 2 * 86400 + 60
	ok("не было двое суток — срок в днях", String(NetAway.rows(player, mark)[0][0]) == "С возвращением! Тебя не было 2 дн.")
	# Мир спал и дошёл по часам: что выросло — первому вошедшему, один раз.
	Away.now_override = T0 + 3600
	NetAway.note_woke({"grown": 3, "water": 2})
	var first: Array = NetAway.rows(player, mark)
	var second: Array = NetAway.rows(player, mark)
	ok("мир спал — что выросло, сказано первому вошедшему и только ему", _has(first, "Выросло растений: 3.")
			and _has(first, "Дождь налил в бочки вёдер: 2.") and not _has(second, "Выросло растений") and NetAway.woke.is_empty())
	NetAway.note_woke({"grown": 3})
	Away.now_override = T0 + 3600 + NetAway.WOKE_KEEP + 1
	ok("никто с хозяйством не вошёл сразу — новость о спавшем мире устарела", not _has(NetAway.rows(player, mark), "Выросло растений"))
	Away.now_override = T0 + 3600
	ok("отметки нет — карточки нет", NetAway.rows(player, {}).is_empty() and NetAway.rows(null, mark).is_empty())


# ------------------------------------------------------------------ СОСЕД МИРА (ADR-016, В8)

## Что сделал сосед мира, пока игрока не было, — по хронике со смены его ухода. Хроника — своя:
## три записи (до ухода, в смену ухода и после), устав мира — с именем соседа.
func _keeper_card() -> void:
	var pack0: Dictionary = WorldPack.data
	var day0: int = Game.day_number
	Game.day_number = 10
	WorldPack.data = {"keeper": {"name": "Попрыгун"}}
	Away.now_override = T0
	player.net_uid = UID + 5   # у этого игрока в мире ничего нет
	var bare: Dictionary = NetAway.mark(UID + 5)
	Chronicle.list = [
		{"a": 7, "b": 9, "who": ["Кира"], "n": {"fix": 50, "dig": 9}, "ev": [["lib", "Старая беседка", "", 1]]},
		{"a": 10, "b": 12, "who": ["Кира", "Тим"], "n": {"fix": 120, "dig": 40, "chop": 3, "fuel": 7},
				"ev": [["lib", "Беседка", "", 1], ["own", "Звездолёт", "", 1], ["mine", "", "", 3]]},
		{"a": 13, "b": 13, "who": ["Тим"], "n": {"fix": 5, "tidy": 2}, "ev": [["lib", "Горка", "", 1], ["own", "", "", 2]]},
	]
	Away.now_override = T0 + 3600
	NetAway.note_woke({"grown": 3})
	var rows: Array = NetAway.rows(player, bare)
	ok("хозяйства нет, а карточка есть: приветствие и мир — строк о хозяйстве нет", not rows.is_empty()
			and String(rows[0][0]) == "С возвращением! Тебя не было 1 ч." and not _has(rows, "В сундуках")
			and not _has(rows, "В копилках") and not _has(rows, "рейсы"), str(rows))
	ok("сосед: три самых больших счёта со смены ухода — запись, начатая раньше, не в счёт",
			_has(rows, "Попрыгун за это время — поставлено блоков: 125, выкопано в шахте: 40, подкинуто угля: 7.")
			and not _has(rows, "срублено") and not _has(rows, "убрано"), str(rows))
	ok("сосед: новые постройки устава и сколько своих — без названий, которые придумала модель",
			_has(rows, "Новые постройки: «Беседка», «Горка». Придумано и построено своих построек: 3.")
			and not _has(rows, "Старая беседка") and not _has(rows, "Звездолёт"), str(rows))
	ok("сосед: новая шахта; кто заходил — после строк соседа", _has(rows, "открыта новая рядом, уже 3-я.")
			and String(rows[rows.size() - 1][0]) == "Заходили: Кира, Тим.", str(rows))
	ok("что выросло, пока мир спал, игроку без хозяйства не сказано — новость ждёт хозяина",
			not _has(rows, "Выросло растений") and int(NetAway.woke.get("grown", 0)) == 3, str(NetAway.woke))
	ok("строки соседа — не длиннее пакета", rows.all(func(row) -> bool: return String(row[0]).to_utf8_buffer().size() <= 255))
	Chronicle.list[2]["ev"] = [["lib", "Смотровая вышка", "", 1]]
	_abroad("сосед мира и кто заходил", bare, ["Кира", "Тим"])
	# Тот, у кого хозяйство есть: сначала оно, потом мир; новость о спавшем мире — ему.
	player.net_uid = UID
	var farm_mark: Dictionary = NetAway.mark(UID)
	farm_mark["at"] = T0
	var farm: Array = NetAway.rows(player, farm_mark)
	var at_work: int = -1
	var at_grown: int = -1
	for k in farm.size():
		if String(farm[k][0]).begins_with("Попрыгун за это время"):
			at_work = k
		if String(farm[k][0]).begins_with("Выросло растений"):
			at_grown = k
	ok("у хозяина: что выросло — ему, строки соседа — после строк мира", at_grown > 0 and at_work > at_grown
			and NetAway.woke.is_empty(), str(farm))
	# Названия построек длинные — строка убавляет их, пока не влезет в пакет.
	player.net_uid = UID + 5
	var long_names: Array = []
	for k in 5:
		long_names.append(["lib", "Очень длинная постройка %d" % k, "", 1])
	Chronicle.list = [{"a": 10, "b": 10, "who": [], "n": {}, "ev": long_names + [["own", "", "", 4]]}]
	var long_rows: Array = NetAway.rows(player, bare)
	var built: String = ""
	for row in long_rows:
		if String(row[0]).begins_with("Новые постройки"):
			built = String(row[0])
	ok("длинные названия построек: сколько влезло, остальные — числом; строка не длиннее пакета",
			built.contains(" и ещё ") and built.to_utf8_buffer().size() <= 255 and built.ends_with("построено своих построек: 4."),
			"%d Б: %s" % [built.to_utf8_buffer().size(), built])
	# Соседа в мире нет и никто не заходил: игроку без хозяйства говорить не о чем.
	WorldPack.data = {}
	Chronicle.list = [{"a": 10, "b": 10, "who": [], "n": {"fix": 9}, "ev": []}]
	ok("соседа нет, гостей нет, хозяйства нет — карточки нет", NetAway.rows(player, bare).is_empty())
	Away.now_override = T0 + 300
	WorldPack.data = {"keeper": {"name": "Попрыгун"}}
	ok("вышел на пять минут — карточки нет и о мире", NetAway.rows(player, bare).is_empty())
	WorldPack.data = pack0
	Game.day_number = day0
	NetAway.woke = {}
	Chronicle.list = []
	player.net_uid = UID
	Away.now_override = T0


# ------------------------------------------------------------------ ИСТОРИЯ БЕЗ НЕГО (ADR-039)

func _tale_row() -> void:
	var pages0: Array = Tech.read_chapters.duplicate()
	var song0: Dictionary = Game.star_song.save_state()
	var heard0: int = Game.signal_heard
	var state0: int = Game.knock.state
	var song: StarEchoSong = Game.star_song
	player.net_uid = UID + 5
	Away.now_override = T0
	Tech.read_chapters.clear()
	song.load_state({}, false)
	Game.signal_heard = 0
	Game.knock.state = Knock.St.CALLED
	var mark: Dictionary = NetAway.mark(UID + 5)
	Away.now_override = T0 + 3600
	ok("история не двигалась — карточки об этом нет", NetAway.clean(mark) == mark and NetAway.rows(player, mark).is_empty(), str(mark))
	ok("новичку до первого ответа рассказывать нечего: на стук зовёт карточка", NetAway.tale_so_far() == "")
	Game.knock.state = Knock.St.DONE
	ok("новичку: на стук уже ответили", Tr.shown(NetAway.tale_so_far())
			== "Кто стучит? Снизу стучали, и твои друзья ответили. Всё записано в журнале (J).", Tr.shown(NetAway.tale_so_far()))
	_fold(0)
	song.load_state({"color": 1, "beats": 2, "worked": StarEchoSong.ALL_WORK}, false)
	var rows: Array = NetAway.rows(player, mark)
	ok("без него ответили на стук, сложили письмо и дали имя роще — одна строка словами хроники", rows.size() == 2
			and String(rows[1][0]) == "Кто стучит? На стук снизу ответили. Сложено: «Письмо из Снега». За озером выросла роща «Лу-лу».", str(rows))
	ok("новичку: письмо и роща — тоже одной строкой", Tr.shown(NetAway.tale_so_far())
			== "Кто стучит? Писем Первой семёрки сложено: 1 из 7. За озером растёт роща «Лу-лу». Всё записано в журнале (J).",
			Tr.shown(NetAway.tale_so_far()))
	_abroad("история без него", mark)
	var old: Dictionary = mark.duplicate(true)
	old.erase("tale")
	var broken: Dictionary = mark.duplicate(true)
	broken["tale"] = [1, "два"]
	ok("отметка старой сборки и кривая — строки об истории нет", NetAway.rows(player, old).is_empty()
			and not NetAway.clean(broken).has("tale") and NetAway.rows(player, broken).is_empty())
	# Ушёл уже после этого: в карточке только новое.
	Away.now_override = T0
	mark = NetAway.mark(UID + 5)
	Away.now_override = T0 + 3600
	ok("вернулся, а дальше никто не ходил — карточки нет", NetAway.rows(player, mark).is_empty())
	_fold(1)
	_fold(2)
	song.learn(song.next_shape(), 2, StarEchoSong.compose(2, 1, 2))
	rows = NetAway.rows(player, mark)
	ok("о том, что было при нём, не повторяем: два письма по имени и одно имя", rows.size() == 2 and String(rows[1][0])
			== "Кто стучит? Сложено: «Письмо из Грибного леса», «Письмо из Города котиков». Новых имён за озером: 1.", str(rows))
	for land in range(3, SevenLetters.LANDS.size()):
		_fold(land)
	for mask in [4, 3, 6, 5, 7]:
		song.learn(song.next_shape(), mask, StarEchoSong.compose(mask, 1, 2))
	Game.signal_heard = RollCall.ALL | RollCall.SANG
	song.plant(1)
	rows = NetAway.rows(player, mark)
	ok("вся история без него: писем шесть — счётом, а в конце песня и семечко", rows.size() == 2 and String(rows[1][0])
			== "Кто стучит? Сложено писем: 6. Новых имён за озером: 6. Котёнок запел сам. В новом мире посажено семечко.", str(rows))
	ok("новичку вся история — не длиннее реплики", Tr.shown(NetAway.tale_so_far()).length() <= 140 and Tr.shown(NetAway.tale_so_far()).contains("7 из 7"),
			Tr.shown(NetAway.tale_so_far()))
	mark["tale"] = [0, 0, 0, 0, 0]
	var long: String = String(NetAway.rows(player, mark)[1][0])
	ok("не влезло в пакет — уступило самое давнее, а конец цел", long.to_utf8_buffer().size() <= 255
			and not long.contains("На стук") and long.ends_with("В новом мире посажено семечко."), "%d Б: %s" % [long.to_utf8_buffer().size(), long])
	Tech.read_chapters.assign(pages0)
	song.load_state(song0, false)
	Game.signal_heard = heard0
	Game.knock.state = state0
	player.net_uid = UID
	Away.now_override = T0


## Карточка хоста по сети: по-русски — та же, а друг с игрой на английском читает её по-английски (ADR-013, Л3к).
## nicks — ники: их не переводят.
func _abroad(what: String, was: Dictionary, nicks: Array = []) -> void:
	var here: Array = NetAway.rows(player, was)
	var sent: Array = NetCodec.decode_coop(NetCodec.encode_coop_away(NetAway.packs(player, was))).get("rows", [])
	var same: bool = NetAway.filled(sent, player) == here
	Tr.set_language("en", false)
	var read: Array = NetAway.filled(sent, player)
	Tr.set_language(Tr.SOURCE, false)
	var russian: PackedStringArray = PackedStringArray()
	for row in read:
		var line: String = String(row[0])
		for nick in nicks:
			line = line.replace(String(nick), "")
		if has_cyrillic(line):
			russian.append(line)
	ok("карточка по сети (%s): у друга с игрой на английском — по-английски" % what, same and russian.is_empty()
			and read.size() == here.size() and read.size() > 1, "%s | %s" % [str(read), " | ".join(russian)])


## Письмо из края land сложено.
func _fold(land: int) -> void:
	for part in SevenLetters.PARTS:
		Tech.read_chapters.append(SevenLetters.page(land, part))


# ------------------------------------------------------------------ ОТСУТСТВИЕ НИЧЕГО НЕ СТОИТ

func _pail() -> void:
	var pail: FishPail = World.machines.get(Vector2i(_bx + 5, _row)) as FishPail
	pail.fish = 4
	pail.robbed = 0
	Game.time_of_day = Balance.NIGHT_START + 0.05
	var mine: bool = pail.can_be_robbed()
	pail.owner_uid = UID + 1   # хозяин — другой игрок, и в мире его нет
	ok("ночь: копилку того, кого нет в мире, тени не трогают — у того, кто здесь, могут", mine and not pail.can_be_robbed()
			and not pail.rob() and pail.fish == 4, "своя: %s, рыбок %d" % [str(mine), pail.fish])
	pail.owner_uid = UID
	Game.time_of_day = 0.3


func _stall_bit() -> void:
	var stall: Stall = _place("Stall", 14) as Stall
	stall.set_process(false)
	stall.why = Stall.Why.OPEN
	stall.queue = [{"st": Stall.Cs.WAIT, "who": 0, "id": IDs.I.COAL, "n": 5, "price": 1, "left": 40.0, "full": 70.0,
			"t": 0.2, "pay": 0, "x": 24.0, "goods": true}]
	var twin: Stall = MachineBase.create("Stall") as Stall
	twin.apply_net_state(stall.net_state())
	var with_goods: bool = twin.queue.size() == 1 and int(twin.queue[0]["st"]) == Stall.Cs.WAIT and bool(twin.queue[0]["goods"])
	stall.queue[0]["goods"] = false
	twin.apply_net_state(stall.net_state())
	ok("запись сети прилавка говорит клиенту, лежит ли заказ покупателя в сундуке", with_goods and twin.queue.size() == 1
			and int(twin.queue[0]["st"]) == Stall.Cs.WAIT and not bool(twin.queue[0]["goods"]))
	twin.free()
	stall.queue = []


func _saved() -> void:
	Game.rest_used = 0.0
	var clean: bool = not Game.save_state().has("rest_used")
	Game.rest_used = 1234.0
	var d: Dictionary = Game.save_state()
	Game.rest_used = 0.0
	Game.load_state(d)
	ok("запас отдыха мира пишется в сохранение, пока не ноль, и читается обратно", clean
			and is_equal_approx(float(d.get("rest_used", 0.0)), 1234.0) and is_equal_approx(Game.rest_used, 1234.0),
			"в файле %s, после загрузки %.0f" % [str(d.get("rest_used", "нет")), Game.rest_used])
	Game.rest_used = 0.0


func _cleanup() -> void:
	for dx in [3, 5, 8, 9, 10, 12, 14]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m == null or not is_instance_valid(m):
			continue
		if m is WormBurrow:
			(m as WormBurrow).clear()
		if m is WormFeeder:
			(m as WormFeeder).stock.clear()
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		remove_machine(Vector2i(_bx + dx, _row))
	player.net_uid = _uid0
	Net.dedicated = _dedicated0
	Away.now_override = -1
	Away.report = []
	Away.rested = 0.0
	Away.got = {}
	NetAway.woke = {}
	Game.rest_used = 0.0
	Game.farm.clear()
	Game.workers_waiting.clear()
	Chronicle.list = _chron0
	Game.time_of_day = _time0
	player.invuln = 0.0
	clear_input()

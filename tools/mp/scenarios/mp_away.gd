extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_away (docs/adr/0018-farmilka-calls.md, § 3, этап С1): сетевой мир помнит уход игрока.
##
##  * у Ани в мире сундук с углём и копилка с рыбками; она выходит — в её записи (Net.parked)
##    отметка ухода: что лежало в сундуке и копилке и в котором часу;
##  * пока её нет, в мире играет Борис: ночью тени её копилку не трогают; хозяйство
##    «наработало» — в сундуке прибавилось угля; сложено письмо Первой семёрки; отметка лежит и в файле мира;
##  * час спустя Аня входит снова: хост шлёт ей карточку — сколько её не было, что прибавилось, что нового в
##    истории и кто заходил; первая строка — в ленте; карточка «С возвращением!» открывается, а мир в
##    сети не встаёт; Борису, который никуда не уходил, карточка не приходит;
##  * потом уходит Борис — хозяйства у него нет, но мир его помнит (ADR-016, этап В8): в его
##    записи отметка «когда ушёл»; два часа спустя он входит снова — карточка о мире: сколько его
##    не было и кто заходил, строк о хозяйстве в ней нет.
## Счёт карточки и запас отдыха мира сервера — в одиночном сценарии net_away.

const WAIT: float = 12.0
const T0: int = 1900000000
const SLOT: String = "mp_test_away"


func _has(rows: Array, part: String) -> bool:
	for row in rows:
		if String(row[0]).contains(part):
			return true
	return false


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 60.0))
	ok("прокси клиентов с вводом", await wait_proxies(clients, 15.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси Ани", false)
		finish()
		return
	Game.time_of_day = 0.3
	var at: Vector2i = flat_cell()
	ok("Аня на ровной площадке", at.x >= 0 and await teleport_proxy(p0, World.cell_to_world(at)))
	var chest_c: Vector2i = at + Vector2i(2, 0)
	var pail_c: Vector2i = at + Vector2i(-2, 0)
	MachineBase.place_machine("Chest", chest_c)
	MachineBase.place_machine("Pail", pail_c)
	var chest: Chest = World.machines.get(chest_c) as Chest
	var pail: FishPail = World.machines.get(pail_c) as FishPail
	if chest == null or pail == null:
		ok("сундук и копилка Ани поставлены", false)
		finish()
		return
	var uid: int = client_uid(0)
	chest.owner_uid = uid
	chest.receive_item(IDs.I.COAL, 5)
	pail.stamp(p0)
	pail.put(6)
	Away.now_override = T0
	NetAway.woke = {}
	await wait(0.5)
	await barrier("built")

	# --- Аня выходит: отметка ухода в её записи.
	ok("Аня вышла, Борис в мире", await wait_until(func() -> bool: return Net.peers.size() == clients, 20.0),
			"пиров %d" % Net.peers.size())
	var mark: Dictionary = (Net.parked.get(uid, {}) as Dictionary).get("away", {})
	ok("хост: в записи Ани — отметка ухода: уголь в сундуке, рыбки в копилке, час", mark.get("items") == {IDs.I.COAL: 5}
			and int(mark.get("fish", -1)) == 6 and int(mark.get("at", 0)) == T0, str(mark))

	# --- Пока её нет: ночь при Борисе, хозяйство наработало, отметка в файле мира.
	Game.time_of_day = Balance.NIGHT_START + 0.05
	ok("хост: ночь, хозяйки нет — тени её копилку не трогают", not pail.can_be_robbed() and not pail.rob() and pail.fish == 6,
			"рыбок %d" % pail.fish)
	Game.time_of_day = 0.3
	chest.receive_item(IDs.I.COAL, 12)
	chest.raid_stopped = true   # тени помяли её сундук — он её и позовёт
	var pages0: Array = Tech.read_chapters.duplicate()
	for part in SevenLetters.PARTS:
		Tech.read_chapter(SevenLetters.page(0, part))   # история по сети общая и идёт без неё (ADR-039)
	Chronicle.guest("Борис")
	Save.remove(SLOT)
	var saved: bool = Save.save_game(SLOT)
	var file: Dictionary = Save.decode(FileAccess.get_file_as_bytes(Save.path_for(SLOT))) if saved else {}
	var in_file: Dictionary = ((file.get("players", {}) as Dictionary).get(uid, {}) as Dictionary).get("away", {})
	ok("хост: отметка ухода лежит в файле мира — перезапуск сервера её не теряет", saved
			and in_file.get("items") == {IDs.I.COAL: 5} and int(in_file.get("at", 0)) == T0, str(in_file))
	Save.remove(SLOT)

	# --- Час спустя Аня возвращается.
	Away.now_override = T0 + 3600
	relaunch(0)
	ok("Аня вошла снова", await wait_players(1 + clients, 45.0))
	await barrier("back", -1, 60.0)
	ok("хост: карточка Ане ушла, её герой вернулся из парковки", coop()._away_due.is_empty() and not Net.parked.has(uid))

	# --- Уходит Борис: хозяйства у него нет, а мир его помнит (ADR-016, этап В8).
	var p1: Player = hero_of(1)
	if p1 != null:
		p1.inv.add(IDs.I.APPLE, 1)   # что-то в мире сделал — героя хранят
	await barrier("leave")
	ok("Борис вышел, Аня в мире", await wait_until(func() -> bool: return Net.peers.size() == clients, 20.0),
			"пиров %d" % Net.peers.size())
	var uid1: int = client_uid(1)
	var mark1: Dictionary = (Net.parked.get(uid1, {}) as Dictionary).get("away", {})
	ok("хост: хозяйства у Бориса нет, а отметка ухода есть — когда ушёл", int(mark1.get("at", 0)) == T0 + 3600
			and (mark1.get("items", {0: 1}) as Dictionary).is_empty() and int(mark1.get("fish", -1)) == 0, str(mark1))
	Chronicle.guest("Аня")
	Away.now_override = T0 + 3 * 3600
	relaunch(1)
	ok("Борис вошёл снова", await wait_players(1 + clients, 45.0))
	await barrier("back2", -1, 60.0)
	ok("хост: карточка Борису ушла, его герой вернулся из парковки", coop()._away_due.is_empty() and not Net.parked.has(uid1))
	Away.now_override = -1
	NetAway.woke = {}
	Tech.read_chapters.assign(pages0)
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	if is_rejoin():
		await _back(i)
		return
	await barrier("in")
	await barrier("built")
	if i == 0:
		finish()   # Аня выходит из мира
		return
	# Борис играет, пока Аня не вернётся.
	await barrier("back", -1, 120.0)
	ok("c1: Борис не уходил — карточки ему нет", coop().away_rows.is_empty() and notes_with("С возвращением") == 0)
	await barrier("leave")
	finish()   # Борис выходит из мира — хозяйства у него нет


func _back(i: int) -> void:
	if i == 1:
		await _back_bare()
		return
	var got: bool = await wait_until(func() -> bool: return not coop().away_rows.is_empty() and NetCoop.away_ready(), WAIT)
	var rows: Array = NetAway.filled(coop().away_rows, player)
	ok("c%d: хост прислал карточку «пока тебя не было»" % i, got, str(rows))
	ok("c%d: приветствие говорит, сколько её не было" % i, got and String(rows[0][0]) == "С возвращением! Тебя не было 1 ч.",
			str(rows[0]) if got else "")
	ok("c%d: что прибавилось в её сундуке и кто заходил" % i, _has(rows, "В сундуках прибавилось: уголь × 12.")
			and _has(rows, "Заходили:") and _has(rows, "Борис"), str(rows))
	ok("c%d: письмо сложили без неё — в карточке и это" % i, _has(rows, "Кто стучит? Сложено: «Письмо из Снега»."), str(rows))
	ok("c%d: копилку не тронули — строки о ней нет" % i, not _has(rows, "В копилках"))
	ok("c%d: помятый сундук зовёт её — это видно с её устройства" % i, _has(rows, "Зовёт Сундук — помяли тени: почини камнем."), str(rows))
	Tr.set_language("en", false)
	var english: Array = NetAway.filled(coop().away_rows, player)
	Tr.set_language(Tr.SOURCE, false)
	ok("c%d: хост говорит по-русски, а с игрой на английском карточка — по-английски" % i, got and english.size() == rows.size()
			and english.all(func(row) -> bool: return not has_cyrillic(String(row[0]).replace("Борис", "").replace("Хост", ""))), str(english))
	ok("c%d: первая строка — в ленте" % i, notes_with("С возвращением! Тебя не было") == 1, str(notes))
	var shown: bool = got and UI.pause != null and UI.pause.show_away(rows)
	ok("c%d: карточка «С возвращением!» открывается, мир в сети не встаёт" % i, shown and UI.pause.visible
			and UI.pause.away_box.visible and not get_tree().paused)
	if UI.pause != null:
		UI.pause.close()
	await barrier("back")
	# Борис уходит и возвращается — Аня в мире.
	await barrier("leave")
	await barrier("back2", -1, 120.0)
	finish()


## Борис вернулся: хозяйства у него в мире нет — карточка о мире (ADR-016, этап В8).
func _back_bare() -> void:
	var got: bool = await wait_until(func() -> bool: return not coop().away_rows.is_empty() and NetCoop.away_ready(), WAIT)
	var rows: Array = NetAway.filled(coop().away_rows, player)
	ok("c1: хозяйства нет, а карточка пришла — сколько не было и кто заходил", got
			and String(rows[0][0]) == "С возвращением! Тебя не было 2 ч." and _has(rows, "Заходили:") and _has(rows, "Аня"),
			str(rows))
	ok("c1: строк о хозяйстве в карточке нет, а о письме, которое сложили при нём, — тоже", got and not _has(rows, "В сундуках")
			and not _has(rows, "В копилках") and not _has(rows, "Зовёт") and not _has(rows, "Кто стучит?"), str(rows))
	await barrier("back2")
	finish()

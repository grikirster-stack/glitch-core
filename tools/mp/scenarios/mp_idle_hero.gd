extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_idle_hero (#803): героя, который ничего не сделал, сервер не хранит.
##
## На живом сервере в сохранении дома лежало 246 героев, а игрок среди них был один: каждая
## проверка после обновления входила в мир как игрок с новым ключом героя, а «сервер»
## выделенного сервера писал в файл самого себя — запись на запуск.
##
##  * правило (NetCoop.untouched): стоит, где появился, в рюкзаке ровно стартовый набор, ни
##    одной гибели. Сдвинулся, погибал, взял лишнее, потратил своё — уже герой;
##  * Аня вошла и вышла — в парковке её нет; Борис отошёл и взял песок — ждёт;
##  * «сервер» в файл не идёт; его записи из файлов прежних версий узнаются по имени и месту
##    над миром (NetCoop.ghost_entry);
##  * загрузка файла прежней версии: герой без дел и «сервер» не берутся, Борис на месте;
##  * Аня входит снова — такой же новичок: один стартовый набор, у лагеря.

const SLOT: String = "mp_test_idle"
const WAIT: float = 8.0
const MARK: int = IDs.I.SAND


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 60.0))
	ok("прокси клиентов с вводом", await wait_proxies(clients, 15.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	if p0 == null or p1 == null:
		ok("прокси клиентов на месте", false)
		finish()
		return
	await wait(0.6)   # новички встали на землю у точки появления

	# --- Правило.
	var fresh: Dictionary = Save.hero_entry(p0)
	ok("новичок у точки появления со стартовым рюкзаком — «ничего не сделал»", NetCoop.untouched(fresh),
			"%s, до точки появления %.0f px" % [str(fresh["state"]["pos"]),
			(fresh["state"]["pos"] as Vector2).distance_to(World.spawn_point)])
	var walked: Dictionary = fresh.duplicate(true)
	walked["state"]["pos"] = (fresh["state"]["pos"] as Vector2) + Vector2(3.0 * float(World.TILE), 0.0)
	var fell: Dictionary = fresh.duplicate(true)
	fell["stats"] = {"deaths": 1}
	var down: Dictionary = fresh.duplicate(true)
	down["dead"] = true
	var richer: Dictionary = fresh.duplicate(true)
	(richer["state"]["inv"] as Array).append([MARK, 1])
	var poorer: Dictionary = fresh.duplicate(true)
	for s in poorer["state"]["inv"]:
		if int(s[0]) == IDs.I.LAMP:
			s[1] = int(s[1]) - 1
	ok("отошёл на три клетки, погибал, лежит без сил, взял лишнее, потратил своё — уже герой",
			not NetCoop.untouched(walked) and not NetCoop.untouched(fell) and not NetCoop.untouched(down)
			and not NetCoop.untouched(richer) and not NetCoop.untouched(poorer))
	var ghost: Dictionary = {"nick": Net.SERVER_NICK, "look": 0, "dead": false, "stats": {"deaths": 0},
			"state": {"pos": Player.ghost_pos(), "inv": [[IDs.I.SCRAP, 99]]}}
	var namesake: Dictionary = walked.duplicate(true)
	namesake["nick"] = Net.SERVER_NICK
	ok("запись «сервера» прежних версий узнаётся по имени и месту над миром; игрок с таким ником на земле — герой",
			NetCoop.ghost_entry(ghost) and not NetCoop.ghost_entry(namesake) and not NetCoop.ghost_entry(fresh)
			and not NetCoop.untouched(ghost))

	# --- Аня стоит, Борис отошёл и взял песок; оба выходят.
	var sx: int = World.world_to_cell(World.spawn_point).x
	ok("Борис отошёл от лагеря", await teleport_proxy(p1, surface_stand(sx + 12)))
	p1.inv.add(MARK, 3)
	await wait(0.5)
	await barrier("leave")
	ok("оба вышли", await wait_until(func() -> bool: return Net.peers.size() == 1, 12.0))
	ok("Аня ничего не сделала — в парковке её нет; Борис ждёт", not Net.parked.has(client_uid(0))
			and Net.parked.has(client_uid(1)) and Net.parked.size() == 1, str(Net.parked.keys()))

	# --- Файл: герой хоста — в файле; «сервер» выделенного сервера — нет.
	Save.remove(SLOT)
	var host_uid: int = int(Net.local_profile["uid"])
	ok("хост сохранил игру", Save.save_game(SLOT), Save.last_error)
	var d: Dictionary = Save.decode(FileAccess.get_file_as_bytes(Save.path_for(SLOT)))
	var players: Dictionary = d.get("players", {})
	ok("в файле: хост и Борис, Ани нет", players.size() == 2 and players.has(host_uid)
			and players.has(client_uid(1)), str(players.keys()))
	player.server_ghost = true
	var saved_ghost: bool = Save.save_game(SLOT)
	player.server_ghost = false
	var d2: Dictionary = Save.decode(FileAccess.get_file_as_bytes(Save.path_for(SLOT)))
	var players2: Dictionary = d2.get("players", {})
	ok("«сервер» выделенного сервера в файл не идёт: в файле один Борис", saved_ghost and players2.size() == 1
			and players2.has(client_uid(1)), str(players2.keys()))

	# --- Файл прежней версии: в нём лежат герой проверки и «сервер» прошлого запуска.
	var check: Dictionary = fresh.duplicate(true)
	check["nick"] = "Release check"
	players2[7001] = check
	players2[7002] = ghost
	d2["players"] = players2
	var f: FileAccess = FileAccess.open(Save.path_for(SLOT), FileAccess.WRITE)
	f.store_buffer(Save.encode(d2))
	f.close()
	var loaded: bool = Save.load_net(SLOT)
	ok("загрузка файла прежней версии: герой без дел и «сервер» не взяты (%d), Борис на месте" % Save.last_idle_dropped,
			loaded and Save.last_idle_dropped == 2 and Net.parked.size() == 1 and Net.parked.has(client_uid(1))
			and _count_in((Net.parked[client_uid(1)] as Dictionary).get("state", {}), MARK) == 3,
			"%s, в парковке %s" % [Save.last_error, str(Net.parked.keys())])

	# --- Аня входит снова: такой же новичок.
	relaunch(0)
	ok("Аня вошла снова", await wait_players(2, 45.0))
	await wait_until(func() -> bool: return hero_of(0) != null, 10.0)
	var back: Player = hero_of(0)   # лямбда захватывает копию переменной — присваиваем снаружи
	await wait(0.6)
	ok("Аня — снова новичок: один стартовый набор, у лагеря", back != null and back.inv.count_of(IDs.I.LAMP) == 3
			and NetCoop.untouched(Save.hero_entry(back)),
			"ламп %d" % (back.inv.count_of(IDs.I.LAMP) if back != null else -1))
	await barrier("back", 1)
	Save.remove(SLOT)
	finish()


## Сколько предмета id в записи Player.save_state().
static func _count_in(state, id: int) -> int:
	var n: int = 0
	for s in (state as Dictionary).get("inv", []):
		if s is Array and int(s[0]) == id:
			n += int(s[1])
	return n


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	if is_rejoin():
		ok("c%d: вернулась новичком: стартовый набор один" % i, await wait_until(func() -> bool:
			return player.inv.count_of(IDs.I.LAMP) == 3, WAIT), "ламп %d" % player.inv.count_of(IDs.I.LAMP))
		await barrier("back")
		finish()
		return
	await barrier("in")
	await barrier("leave")
	finish()

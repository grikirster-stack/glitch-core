extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_fair_server: ярмарка на выделенном сервере (--server, docs/server.md). У сервера своего
## героя нет — оба участника клиенты, как на наших мирах созвездия. `mp_neighbor_fair` проверяет
## ярмарку там, где хост играет сам: запись, вызов и налёт от клиента к клиенту он не видит.
##  * двор клиента впервые сам принёс три рыбки — на рассвете сервер говорит ему строку о ярмарке,
##    у кнопки «Включить ярмарку» в журнале клиента подпись (ярмарку видно новичку, #1516);
##  * сам сервер в ярмарку не записывается; первая запись клиента заводит дворы Снежка и Ириски,
##    и рыбак Снежка уже на месте;
##  * оба клиента видят четыре двора; вызов и согласие идут между двумя клиентами;
##  * смены закрывает сервер: каждому — строка о начале вражды и о каждой её смене, счёт зеркальный,
##    флажок победителю;
##  * оба клиента две смены впереди Снежка — сервер сам достраивает его пруд, клиенты видят
##    выросший пруд, строку о росте и «пруд больше» в журнале; Ириску тоже обгоняли — сервер
##    сажает её сад, клиенты видят его, строку и «сад больше»;
##  * сервер в созвездии: клиенты видят в журнале лучшие дворы ярмарки соседнего мира;
##  * Борис проиграл вражду Снежку — флажок Снежка оба клиента видят на вывеске его двора, флажок
##    Ани — над её копилкой; вернувшийся Борис видит их сразу;
##  * у Ани три смены вровень со Снежком — на рассвете сервера Снежок зовёт её сам: строка в ленте
##    клиента, в журнале «Отклонить»; Аня отклоняет — вражды нет (сосед вызывает сам, #1516);
##  * оба разрешают налёты; один выходит — его двор идёт в зачёт без хозяина; у его копилки
##    хлопает заряд — налёт второго сорван, двор для него закрыт до рассвета (ловушка, #1516);
##  * следующей ночью у копилки вышедшего стоит настоящая схема «Охрана двора»: второй встал на
##    краю круга датчика «ЧУЖОЙ», волна заряда до него не достала — двор всё равно закрыт до
##    рассвета, ему строка «тебя заметил датчик» (ловушку не спугнуть, #1516);
##    новой ночью второй уносит из его копилки три рыбки в свою;
##  * первый раунд этой вражды сыгран без него; вернувшийся сразу видит свой двор, согласие, кто и сколько
##    унёс, а в ленте — строку о налёте и вражде и счёт раундов (сам он ни о том, ни о другом не слышал);
##  * кто вышел и кто вернулся, второму игроку говорят по имени, а самому вошедшему — нет;
##    книги ярмарки — в файле мира сервера, в общем снимке входа их нет.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const CONNECT_WAIT: float = 90.0
## Папка созвездия сценария: сервер в созвездии, у соседнего мира своя ярмарка (#1516).
const REALM_DIR: String = "user://mp_fair_realm/"
## Сколько клиент ждёт у барьера, пока сервер занят долгим: налёт идёт семь секунд, второй
## запуск клиента на занятой машине — до полутора минут.
const LONG_WAIT: float = 150.0


# ------------------------------------------------------------------ СЕРВЕР

func run_host() -> void:
	var connected: bool = await wait_players(1 + clients, CONNECT_WAIT)
	ok("сервер и два клиента на связи", connected)
	if not connected:
		finish()
		return
	var synced: bool = await wait_proxies(clients, 15.0)
	ok("прокси обоих клиентов готовы", synced)
	if not synced:
		finish()
		return
	var ghost: Player = scene.get("player") as Player
	ok("сам сервер в ярмарку не записывается", ghost != null and ghost.server_ghost
			and not Game.fair.command(ghost, Fair.Act.JOIN)["ok"] and not Game.fair.has_members())
	# Ярмарку видно новичку (#1516): двор Ани впервые сам принёс три рыбки — итог смены на рассвете
	# сервер говорит ей вместе со строкой о ярмарке, один раз.
	var first: Player = hero_of(0)
	var first_uid: int = WormPets.uid_of(first)
	Game.farm[first_uid] = Farm.fresh()
	Farm.note(first_uid, "fish", 3)
	Game.shift_in_scenario = true
	Game.day_number += 1
	Game._farm_tell(Game._farm_shifts())
	var again: Array = Game._farm_shifts().filter(func(said: Array) -> bool:
		return Tr.shown(String(said[1])).contains("Твой двор зарабатывает сам"))
	ok("двор клиента впервые сам принёс три рыбки — сервер сказал ему о ярмарке, отметил это и не повторяет",
			Farm.state(first_uid)["fair_told"] and again.is_empty())
	Game.shift_in_scenario = false
	await barrier("told")
	await barrier("in")
	await barrier("joined")
	var anya: Player = hero_of(0)
	var boris: Player = hero_of(1)
	var uid_a: int = WormPets.uid_of(anya)
	var uid_b: int = WormPets.uid_of(boris)
	var id_a: int = Game.fair.view(anya).get("id", 0)
	var id_b: int = Game.fair.view(boris).get("id", 0)
	var lots: Dictionary = Game.fair.sites.lots
	var pond: Vector2i = lots.get(Fair.ANGLER, Vector2i(-1, -1))
	var rod = World.machines.get(pond + Fair.Sites.ROD)
	ok("первая запись клиента завела дворы Снежка и Ириски, рыбак Снежка на месте", lots.size() == 2
			and World.machines.get(pond) is FishPail and World.machines.get(lots.get(Fair.MERCHANT, Vector2i(-1, -1))) is FishPail
			and rod is WorkRod and int(rod.worker) > 0, str(lots))
	ok("у каждого клиента свой двор, на сервере их четыре", id_a > Fair.MERCHANT and id_b > Fair.MERCHANT and id_a != id_b
			and Game.fair.view(anya).get("rows", []).size() == 4, "%d и %d" % [id_a, id_b])
	await barrier("invited")
	await barrier("accepted")
	ok("пара из двух клиентов сложилась на сервере", Game.fair.view(anya).get("phase") == Fair.Phase.READY
			and Game.fair.view(boris).get("phase") == Fair.Phase.READY and Game.fair.view(anya).get("target") == id_b)
	# Первый рассвет начинает спор, два следующих закрывают смены с выплатами работников.
	for shift in 3:
		if shift > 0:
			Game.fair.record(uid_a, "fish", 5)
			Game.fair.record(uid_a, "pay", 1)
			Game.fair.record(uid_b, "stall", 3)
			Game.fair.record(uid_b, "pay", 1)
		_next_day()
	var a_view: Dictionary = Game.fair.view(anya)
	var b_view: Dictionary = Game.fair.view(boris)
	ok("сервер закрыл две смены 18–6: победа и флажок у Ани", a_view.get("result") == Fair.Result.WON and a_view.get("flags") == 1
			and a_view.get("history") == [18, 18] and b_view.get("result") == Fair.Result.LOST and b_view.get("flags") == 0
			and b_view.get("history") == [6, 6], "%s / %s" % [str(a_view.get("history")), str(b_view.get("history"))])
	await barrier("result")
	# Соперник растёт (#1516): оба клиента две смены подряд впереди Снежка — сервер достроил его
	# пруд сам, на рассвете; клиенты видят это по миру.
	ok("клиенты обгоняли Снежка две смены — сервер достроил его пруд", Game.fair.sites.pond_deep())
	ok("и Ириску обгоняли — сервер посадил её сад", Game.fair.sites.shop_grown())
	_realm_on()
	ok("сервер в созвездии кладёт в личную таблицу лучшие дворы соседнего мира",
			Game.fair.view(anya).get("realm", []) == [{"world": "Космосклон", "rows": [["Вера", 27, 1]]}],
			str(Game.fair.view(anya).get("realm")))
	await barrier("grown")
	await barrier("bot_invited")
	ok("Борис вызвал Снежка: бот согласен сразу, Борис подтвердил", Game.fair.view(boris).get("phase") == Fair.Phase.READY
			and Game.fair.view(boris).get("target") == Fair.ANGLER)
	# Флажки в мире (#1516): Борис две смены ни с чем против 18 очков Снежка — флажок Снежку.
	for shift in 3:
		if shift > 0:
			Game.fair.record(Fair.Sites.FISHER_UID, "fish", 5)
			Game.fair.record(Fair.Sites.FISHER_UID, "pay", 1)
		_next_day()
	ok("Снежок выиграл вражду у Бориса: флажок Снежку; флажки мира — по меткам хозяев, без uid",
			Game.fair.view(boris).get("result") == Fair.Result.LOST and Game.fair.flags_of(Fair.Sites.FISHER_UID) == 1
			and Game.fair.world_flags() == {Chest.owner_tag(Fair.Sites.FISHER_UID): 1, Chest.owner_tag(uid_a): 1},
			str(Game.fair.world_flags()))
	await barrier("bot_feud")
	# Сосед вызывает сам (#1516): у Ани и Снежка по три смены вровень — на рассвете Снежок зовёт её.
	_even_with_snow(id_a, id_b)
	Game.fair.record(uid_a, "fish", 5)
	Game.fair.record(uid_a, "pay", 1)
	Game.fair.record(Fair.Sites.FISHER_UID, "fish", 5)
	Game.fair.record(Fair.Sites.FISHER_UID, "pay", 1)
	_next_day()
	ok("на рассвете сервера Снежок позвал Аню на вражду, Бориса — нет", Game.fair.view(anya).get("phase") == Fair.Phase.OFFER
			and Game.fair.view(anya).get("target") == Fair.ANGLER and Game.fair.view(anya).get("called", false)
			and Game.fair.view(boris).get("phase") == Fair.Phase.FREE, str(Game.fair.view(anya).get("history")))
	await barrier("bot_called")
	await barrier("bot_declined")
	ok("Аня отклонила вызов Снежка: вражды нет, флажков не прибавилось", Game.fair.view(anya).get("phase") == Fair.Phase.FREE
			and Game.fair.view(anya).get("result") == Fair.Result.NONE and Game.fair.view(anya).get("flags") == 1)
	await barrier("raid_opted")
	_next_day()
	# Копилка Бориса с девятью рыбками. Пустая копилка Ани — в стороне, на своей полке: на
	# выделенном сервере свои постройки у чужой копилки закрывают налёт (NeighborFair._camped).
	var c: Vector2i = flat_cell()
	MachineBase.place_machine("Pail", c)
	var far: Vector2i = c + Vector2i(24, -6)
	World.set_tile(far.x, far.y, IDs.T.AIR)
	World.set_tile(far.x, far.y + 1, IDs.T.PLANKS)
	MachineBase.place_machine("Pail", far)
	var bank: FishPail = World.machines[c]
	bank.stamp(boris)
	bank.put(9)
	var dest: FishPail = World.machines[far]
	dest.stamp(anya)
	Workers.forget_places()
	await barrier("pails")
	ok("оба клиента разрешили налёты: режим включился с рассвета", Game.fair.view(anya).get("raid_mode") == Fair.RaidMode.ON
			and Game.fair.view(boris).get("raid_mode") == Fair.RaidMode.ON)
	ok("Борис вышел, его двор остался за ним", await wait_until(func() -> bool:
		return hero_of(1) == null and Game.fair.runs_shop(uid_b), 30.0))
	# Смена без хозяина: на сервере остался другой игрок, время идёт.
	Game.fair.record(uid_b, "stall", 4)
	Game.fair.record(uid_b, "pay", 1)
	_next_day()
	var away: Dictionary = _row(anya, id_b)
	ok("смена без хозяина засчитана, Аня видит двор Бориса «нет в сети»", away.get("away") == true
			and away.get("history", []).back() == 9, str(away))
	Game.time_of_day = Balance.NIGHT_START + 0.01
	ok("сервер поставил Аню у копилки Бориса", await teleport_proxy(anya, bank.global_position, 6.0))
	# Ловушка (#1516): Аня начала налёт — у копилки Бориса хлопает заряд. Волна срывает налёт, и до
	# рассвета его двор для Ани закрыт; новой ночью налёт идёт, как шёл.
	await barrier("trap_set", 1)
	ok("Аня начала налёт на двор Бориса", await wait_until(func() -> bool: return Game.fair._raiding.has(uid_a), 12.0))
	Blast.wave(bank.cell + Vector2i(2, -1), Balance.DYNAMITE_RADIUS, false)
	var sprung: bool = await wait_until(func() -> bool:
		return Game.fair._trap_hit(uid_a, id_b) and Game.fair._raiding.is_empty(), 6.0)
	ok("волна у копилки сорвала налёт: рыбки на месте, вражды нет, двор для Ани закрыт до рассвета", sprung
			and bank.fish == 9 and dest.fish == 0 and Game.fair.view(anya).get("phase") == Fair.Phase.FREE
			and _row(anya, id_b).get("bank") == Vector2i(-1, -1))
	await barrier("trapped", 1)
	await _scare_night(anya, uid_a, uid_b, id_b)
	_next_day()
	Game.time_of_day = Balance.NIGHT_START + 0.01
	ok("новая ночь: запрет снят, сервер снова поставил Аню у копилки", not Game.fair._trap_hit(uid_a, id_b)
			and await teleport_proxy(anya, bank.global_position, 6.0))
	await barrier("alone", 1)
	ok("клиент унёс три рыбки из копилки отсутствующего в свою", await wait_until(func() -> bool:
		return bank.fish == 6 and dest.fish == 3, Fair.RAID_SECONDS + 8.0), "в копилке %d, у Ани %d" % [bank.fish, dest.fish])
	await barrier("raided", 1)
	Game.time_of_day = 0.3
	_next_day()
	Game.fair.record(uid_a, "fish", 5)
	Game.fair.record(uid_a, "pay", 1)
	_next_day()
	ok("первый раунд вражды сыгран без Бориса: 1–0 у Ани", Game.fair.view(anya).get("phase") == Fair.Phase.PLAY
			and Game.fair.view(anya).get("wins") == 1 and Game.fair.view(anya).get("rounds") == 1, str(Game.fair.view(anya).get("history")))
	relaunch(1)
	var back: bool = await wait_players(1 + clients, CONNECT_WAIT) and await wait_proxies(clients, 15.0)
	ok("Борис вернулся на сервер, двор снова при хозяине", back and not Game.fair.runs_shop(uid_b))
	await barrier("back", -1, 60.0)
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))["game"]
	ok("книги ярмарки — в файле мира сервера, в общем снимке входа их нет", saved.has("network_fair") and saved.has("fair_sites")
			and not Save.gather_join()["game"].has("network_fair"))
	await barrier("done", -1, 60.0)
	_realm_off()
	finish()


## Ловушку не спугнуть (#1516). Новой ночью у второй копилки Бориса стоит настоящая схема «Охрана
## двора»: огонёк светит в датчик «ЧУЖОЙ», за датчиком на луче — заряд. Сервер ставит Аню на край
## круга датчика: до заряда девять клеток, волна динамита достаёт на 5,6. Раньше заряд хлопал
## впустую, и двор оставался открыт. Теперь двор закрыт до рассвета: датчик её видел.
func _scare_night(anya: Player, uid_a: int, uid_b: int, id_b: int) -> void:
	_next_day()
	Game.time_of_day = Balance.NIGHT_START + 0.01
	var site: Vector2i = _blast_site(uid_b, anya.global_position)
	ok("нашлась площадка, где сервер разрешает Борису взрыв", site.x >= 0)
	if site.x < 0:
		await barrier("scared", 1)
		return
	for x in range(site.x - 10, site.x + 10):
		for y in range(site.y - 8, site.y + 1):
			World.set_tile(x, y, IDs.T.AIR)
		for y in range(site.y + 1, site.y + 5):
			World.set_tile(x, y, IDs.T.STONE)
	var parts: Dictionary = {}
	for row in [["Pail", 0], ["Burner", 2], ["Sensor", 4], ["Dynamite", 6]]:
		var at: Vector2i = site + Vector2i(int(row[1]), 0)
		MachineBase.place_machine(String(row[0]), at)
		var part: MachineBase = World.machines.get(at)
		if part == null:
			ok("схема «Охрана двора» встала: %s в %s" % [row[0], str(at)], false)
			await barrier("scared", 1)
			return
		part.placed_by = uid_b
		parts[row[0]] = part
	var shelf_bank: FishPail = parts["Pail"]
	shelf_bank.owner_uid = uid_b
	var burner: Burner = parts["Burner"]
	while burner.dir != 0:
		burner.turn()
	burner.add_fuel(IDs.I.COAL, 2)
	var sensor: BeamSensor = parts["Sensor"]
	sensor.dir = BeamSensor.MODE_STRANGER
	sensor._on_turned()
	var charge: Dynamite = parts["Dynamite"]
	var charge_cell: Vector2i = charge.cell
	Workers.forget_places()
	await wait(0.8)
	ok("чужих у второй копилки Бориса нет: датчик луч не пускает, заряд тихий", is_instance_valid(charge) and not charge.lit()
			and not sensor.on and not Game.fair._trap_hit(uid_a, id_b))
	var edge: Vector2 = sensor.global_position + Vector2(-(Balance.SENSOR_RANGE - 1.0) * World.TILE, 0.0)
	# Мягкая посадка после волны прошлой ночи ещё идёт: новая волна её подняла бы.
	var soft: float = anya.blast_soft
	var placed: bool = await teleport_proxy(anya, edge, 6.0)
	var lit: bool = await wait_until(func() -> bool:
		return not World.machines.has(charge_cell) or (charge.lit() and charge.by_beam), 4.0)
	ok("сервер поставил Аню на край круга датчика — луч зажёг фитиль заряда Бориса", placed and lit)
	var boom: bool = await wait_until(func() -> bool: return not World.machines.has(charge_cell), Balance.DYNAMITE_FUSE + 4.0)
	var shut: bool = await wait_until(func() -> bool: return Game.fair._trap_hit(uid_a, id_b), 3.0)
	ok("заряд хлопнул, волна до Ани не достала — двор Бориса всё равно закрыт для неё до рассвета", boom and shut
			and anya.blast_soft <= soft and _row(anya, id_b).get("bank") == Vector2i(-1, -1),
			"мягкая посадка %.1f → %.1f с" % [soft, anya.blast_soft])
	await barrier("scared", 1)
	for part in [shelf_bank, burner, sensor]:
		if is_instance_valid(part):
			part.dismantle()
	Workers.forget_places()


## Клетка над землёй, где сервер разрешает игроку uid взрыв динамита и откуда до точки avoid не
## ближе сорока клеток: там встают вторая копилка и схема.
func _blast_site(uid: int, avoid: Vector2) -> Vector2i:
	var bx: int = World.beacon_cell.x
	for side in [1, -1]:
		for k in range(8, 60):
			var x0: int = bx + side * k * 5
			if x0 < 16 or x0 >= World.W - 16:
				continue
			var at := Vector2i(x0, World.surface[x0] - 1)
			if absf(World.cell_to_world(at).x - avoid.x) < 40.0 * World.TILE:
				continue
			var free: bool = _site_clear(at) and _alone(at, uid)
			for dx in [-8, -4, 0, 4, 8]:
				if not free or Blast.refusal_pack(at + Vector2i(dx, 0), Balance.DYNAMITE_RADIUS, uid) != "":
					free = false
					break
			if free:
				return at
	return Vector2i(-1, -1)


## Рядом с площадкой нет построек другого игрока: у чужой копилки они закрывают ему двор сами (Fair._camped).
## На сиде 20261228 так и вышло — раньше, чем датчик увидел Аню, и сказано ей было другое.
func _alone(at: Vector2i, uid: int) -> bool:
	var reach: int = Fair.camp_reach()
	for c: Vector2i in World.machines:
		var builder: int = NetLapse.builder_of(World.machines[c])
		if builder > 0 and builder != uid and absi(c.x - at.x) <= reach and absi(c.y - at.y) <= reach:
			return false
	return true


## Площадке схемы не мешают вода, лава и чужие постройки: на сиде 2718 в её строке стояла вода
## озера, и постройка схемы не вставала.
func _site_clear(at: Vector2i) -> bool:
	for x in range(at.x - 12, at.x + 12):
		for y in range(at.y - 9, at.y + 6):
			var t: int = World.get_tile(x, y)
			if t == IDs.T.WATER or t == IDs.T.LAVA or World.machines.has(Vector2i(x, y)):
				return false
	return true


## Таблица созвездия (#1516): сервер — мир «Мурград» в папке созвездия, рядом карточка
## «Космосклона», где на ярмарке лучший двор у Веры.
func _realm_on() -> void:
	Links.configure(REALM_DIR, "Мурград")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(REALM_DIR + "worlds"))
	var card: Dictionary = {"id": "kosmo", "name": "Космосклон", "biome": Biomes.MEADOW, "port": 24652, "addrs": [],
			"t": Time.get_unix_time_from_system(), "players": 0, "max": 40, "proto": Net.PROTO, "dock": false,
			"fair": [["Вера", 27, 1]]}
	var f: FileAccess = FileAccess.open(REALM_DIR + "worlds/kosmo.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(card))
	f.close()
	Links.neighbors(true)


func _realm_off() -> void:
	Links.configure("", "")
	var worlds: String = ProjectSettings.globalize_path(REALM_DIR + "worlds")
	var d: DirAccess = DirAccess.open(worlds)
	if d != null:
		for fn in d.get_files():
			d.remove(fn)
	DirAccess.remove_absolute(worlds)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(REALM_DIR))


## Аня и Снежок вровень: у обоих по две смены 18, Аня свободна и без передышки; Борис и Ириска
## далеко — им сосед не позвонит.
func _even_with_snow(id_a: int, id_b: int) -> void:
	var yards: Dictionary = Game.fair._yards
	var anya: Dictionary = yards[id_a]
	anya["history"] = [18, 18]
	anya["phase"] = Fair.Phase.FREE
	anya["target"] = 0
	anya["result"] = Fair.Result.NONE
	for key in ["calm", "called", "beat"]:
		anya.erase(key)
	yards[id_b]["history"] = [0, 0]
	yards[Fair.ANGLER]["history"] = [18, 18]
	yards[Fair.MERCHANT]["history"] = [45, 45]


func _next_day() -> void:
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)


## Строка двора id в таблице героя.
func _row(hero: Player, id: int) -> Dictionary:
	for row in Game.fair.view(hero).get("rows", []):
		if int(row["id"]) == id:
			return row
	return {}


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	if is_rejoin():
		await _return()
		return
	if i == 0:
		ok("клиенту — строка о ярмарке: двор зарабатывает сам", await wait_until(func() -> bool:
			return notes_with("Твой двор зарабатывает сам") >= 1, 10.0))
	UI.journal.open()
	UI.journal.show_page(JournalPanel.PAGE_FARM)
	UI.journal.refresh_board()
	ok("до записи у «Включить ярмарку» в журнале клиента подпись", UI.journal._block("rivalry_invite").has_area()
			and UI.journal._block("rivalry_toggle").has_area())
	UI.journal.close()
	await barrier("told")
	await barrier("in")
	ok("до записи таблицы нет", Game.fair.view(player).is_empty())
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.JOIN})
	ok("клиент записался: свой двор и два двора соседей на карте", await wait_until(func() -> bool:
		return int(Game.fair.view(player).get("id", 0)) > Fair.MERCHANT and Game.fair.sites.lots.size() == 2, 10.0))
	await barrier("joined")
	ok("на доске четыре двора: два игрока и два бота", await wait_until(func() -> bool:
		return FarmBoard.build(player).get("rivalry", []).size() == 4, 12.0))
	var rival: int = _rival_id()
	if i == 0:
		InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.INVITE, "target": rival})
		ok("Аня вызвала Бориса и ждёт ответа", await _seen("phase", Fair.Phase.SENT))
	await barrier("invited")
	if i == 1:
		ok("Борису пришёл вызов — в таблице и строкой, и в ней сказано, кто зовёт", await _seen("phase", Fair.Phase.OFFER)
				and await wait_until(func() -> bool: return notes_with("Аня вызывает тебя на вражду!") == 1, 6.0), str(notes))
		InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.ACCEPT, "target": rival})
	ok("вызов принят: оба видят пару", await _seen("phase", Fair.Phase.READY))
	await barrier("accepted")
	await barrier("result")
	if i == 0:
		ok("у Ани победа 2–0 и флажок", await _seen("result", Fair.Result.WON) and await _seen("flags", 1)
				and Game.fair.view(player).get("history") == [18, 18], str(Game.fair.view(player).get("history")))
	else:
		ok("у Бориса зеркально: поражение 0–2, флажка нет", await _seen("result", Fair.Result.LOST)
				and Game.fair.view(player).get("flags") == 0 and Game.fair.view(player).get("history") == [6, 6])
	ok("о каждой смене вражды сервер сказал строкой", await wait_until(func() -> bool:
		return notes_with("Вражда · очки") >= 1 and notes_with("Флажок — ") >= 1, 6.0), "строк %d" % notes_with("Вражда"))
	# На рассвете после согласия — строка о начале вражды, соперник назван ником (ADR-034, «Рекорд двора»).
	var foe: String = String(_own_row(rival).get("nick", "?"))
	ok("о начале вражды сервер сказал обоим: «Вражда началась · соперник»", notes_with("Вражда началась · %s." % foe) == 1,
			"%s: строк %d" % [foe, notes_with("Вражда началась")])
	await barrier("grown")
	ok("клиент видит выросший пруд Снежка: строка «Снежок не сдаётся», в журнале «пруд больше»", await wait_until(func() -> bool:
		return Game.fair.sites.pond_deep() and _board_name_has("пруд больше") and notes_with("Снежок не сдаётся") >= 1, 10.0))
	ok("клиент видит сад Ириски: строка «Ириска не сдаётся», в журнале «сад больше»", await wait_until(func() -> bool:
		return Game.fair.sites.shop_grown() and _board_name_has("сад больше") and notes_with("Ириска не сдаётся") >= 1, 10.0))
	ok("в журнале клиента — лучшие дворы ярмарки в других мирах", await wait_until(func() -> bool:
		return FarmBoard.realm_lines(Game.fair.view(player)) == ["Космосклон — Вера 27"], 12.0),
		str(FarmBoard.realm_lines(Game.fair.view(player))))
	if i == 1:
		InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.INVITE, "target": Fair.ANGLER})
		ok("Борис вызвал Снежка: бот согласен сразу", await _seen("phase", Fair.Phase.OFFER))
		InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.ACCEPT, "target": Fair.ANGLER})
		ok("Борис подтвердил вражду со Снежком", await _seen("phase", Fair.Phase.READY))
	UI.hud.clear_notes()
	await barrier("bot_invited")
	await barrier("bot_feud")
	ok("флажок Снежка клиент видит на вывеске его двора", await wait_until(func() -> bool:
		return _sign_wins() == 1, 12.0), "флажков %d" % _sign_wins())
	if i == 1:
		ok("Борису — итог вражды: проиграна, «Флажок — сопернику»", await wait_until(func() -> bool:
			return notes_with("Вражда проиграна") >= 1 and notes_with("Флажок — сопернику") >= 1, 6.0))
	else:
		ok("свой флажок клиент видит по метке хозяина", Game.fair.flags_of(Chest.owner_tag(int(Net.local_profile.get("uid", 0)))) == 1)
	await barrier("bot_called")
	if i == 0:
		ok("Ане — вызов Снежка: строка в ленте, в журнале «Снежок вызывает тебя на вражду.» и «Отклонить»",
				await wait_until(_snow_called, 10.0), _peace_name(Fair.ANGLER))
		InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.PEACE, "target": Fair.ANGLER})
		ok("Аня отклонила вызов", await _seen("phase", Fair.Phase.FREE))
	else:
		ok("Борису сосед не звонил", Game.fair.view(player).get("phase") == Fair.Phase.FREE
				and notes_with("Снежок вызывает тебя на вражду") == 0)
	await barrier("bot_declined")
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.RAID_MODE, "target": 1})
	ok("клиент разрешил налёты у себя: включатся с рассвета", await _seen("raid_mode", Fair.RaidMode.QUEUED))
	await barrier("raid_opted")
	await barrier("pails")
	ok("налёты включены", await _seen("raid_mode", Fair.RaidMode.ON))
	ok("флажки над копилками: у Ани один — за победу над Борисом, у Бориса нет", await wait_until(func() -> bool:
		return _pail_wins(i == 0) == 1 and _pail_wins(i != 0) == 0, 8.0),
		"у Ани %d, у Бориса %d" % [_pail_wins(i == 0), _pail_wins(i != 0)])
	if i == 1:
		finish()   # Борис выходит: его двор остаётся на сервере
		return
	await barrier("trap_set", -1, LONG_WAIT)
	UI.hud.clear_notes()
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.RAID, "target": rival})
	var told: bool = await wait_until(func() -> bool:
		return notes_with("Ловушка! Взрывная волна сорвала налёт.") >= 1, 20.0)
	var closed: bool = await wait_until(func() -> bool:
		return _own_row(rival).get("bank", Vector2i(0, 0)) == Vector2i(-1, -1), 10.0)
	ok("Ане — ловушка: строка в ленте, адрес копилки Бориса закрыт", told and closed, str(_own_row(rival)))
	await barrier("trapped", -1, LONG_WAIT)
	var spotted: bool = await wait_until(func() -> bool:
		return notes_with("Ловушка! Тебя заметил датчик у чужой копилки") >= 1, LONG_WAIT)
	var shut_again: bool = await wait_until(func() -> bool:
		return _own_row(rival).get("bank", Vector2i(0, 0)) == Vector2i(-1, -1), 10.0)
	ok("Ане — «тебя заметил датчик»: волна её не накрывала, а адрес копилки Бориса закрыт", spotted and shut_again,
			str(_own_row(rival)))
	await barrier("scared", -1, LONG_WAIT)
	await barrier("alone", -1, LONG_WAIT)
	ok("Аня видит: Бориса нет в сети, адрес его копилки открыт", await wait_until(func() -> bool:
		var row: Dictionary = _own_row(rival)
		return row.get("away") == true and row.get("bank", Vector2i(-1, -1)) != Vector2i(-1, -1), 14.0), str(_own_row(rival)))
	ok("о том, что Борис вышел, Ане сказали по имени, один раз", notes_with("Борис выходит из игры.") == 1, str(notes))
	var entered: int = notes_with("Борис входит в игру.")   # в начале он мог войти и раньше Ани
	InvOps.send(NetCodec.InvOp.FAIR, {"act": Fair.Act.RAID, "target": rival})
	ok("налёт удался: у Ани началась вражда с Борисом", await wait_until(func() -> bool:
		return Game.fair.view(player).get("phase") == Fair.Phase.READY, Fair.RAID_SECONDS + 10.0))
	await barrier("raided")
	await barrier("back", -1, LONG_WAIT)
	ok("и о том, что вернулся, — тоже", notes_with("Борис входит в игру.") == entered + 1, str(notes))
	await barrier("done", -1, 60.0)
	finish()


## Второй запуск Бориса: вернулся на тот же сервер с тем же профилем.
func _return() -> void:
	await barrier("back", -1, 60.0)
	var seen: Dictionary = Game.fair.view(player)
	ok("вернувшийся сразу видит свой двор, дворы соседей и своё согласие на налёты", int(seen.get("id", 0)) > Fair.MERCHANT
			and seen.get("raid_mode") == Fair.RaidMode.ON and Game.fair.sites.lots.size() == 2, str(seen).left(220))
	ok("в таблице — кто и сколько унёс, вражда началась и у хозяина", await _seen("taken", 3)
			and String(Game.fair.view(player).get("raider", "")) == "Аня" and await _seen("phase", Fair.Phase.PLAY),
			"%s · %s" % [str(Game.fair.view(player).get("raider")), str(Game.fair.view(player).get("taken"))])
	ok("вернувшемуся — строка в ленте: налёт, кто и сколько унёс, идёт вражда — один раз", await wait_until(func() -> bool:
		return notes_with("Пока тебя не было — налёт · Аня · из копилки унесено 3. Идёт вражда") == 1, 10.0),
		"строк о налёте %d" % notes_with("Пока тебя не было — налёт"))
	ok("вернувшемуся — и счёт раунда, сыгранного без него, один раз", notes_with("Вражда · пока тебя не было: победы 0–1.") == 1,
			" | ".join(PackedStringArray(notes)))
	ok("о нём самом и об Ане, которая уже здесь, вернувшемуся «входит в игру» не говорят", notes_with("входит в игру") == 0,
			str(notes))
	ok("вернувшемуся видны флажки: над копилкой Ани один, на вывеске Снежка один", await wait_until(func() -> bool:
		return _pail_wins(false) == 1 and _pail_wins(true) == 0 and _sign_wins() == 1, 8.0),
		"у Ани %d, у Снежка %d" % [_pail_wins(false), _sign_wins()])
	await barrier("done", -1, 60.0)
	finish()


func _seen(key: String, value: int) -> bool:
	return await wait_until(func() -> bool: return Game.fair.view(player).get(key, -1) == value, 10.0)


## Номер двора второго игрока в своей таблице.
func _rival_id() -> int:
	var mine: int = int(Game.fair.view(player).get("id", 0))
	for row in Game.fair.view(player).get("rows", []):
		if int(row["id"]) > Fair.MERCHANT and int(row["id"]) != mine:
			return int(row["id"])
	return 0


## Вызов Снежка дошёл до клиента: строка в ленте, открытый вызов в таблице, в журнале — кто зовёт и
## «Отклонить».
func _snow_called() -> bool:
	return notes_with("Снежок вызывает тебя на вражду!") >= 1 and Game.fair.view(player).get("called", false) \
			and _board_text_has("Снежок вызывает тебя на вражду.") and _peace_name(Fair.ANGLER) == "Отклонить"


func _board_text_has(part: String) -> bool:
	for section in FarmBoard.build(player).get("sections", []):
		for row in section["rows"]:
			if String(row["text"]).contains(part):
				return true
	return false


## Подпись кнопки мира с соперником target в журнале клиента: «Отклонить», «Отменить» или «Помириться».
func _peace_name(target: int) -> String:
	for section in FarmBoard.build(player).get("sections", []):
		for row in section["rows"]:
			var action: Dictionary = row.get("action", {})
			if int(action.get("act", -1)) == Fair.Act.PEACE and int(action.get("target", -1)) == target:
				return String(row["name"])
	return ""


func _board_name_has(part: String) -> bool:
	for section in FarmBoard.build(player).get("sections", []):
		for row in section["rows"]:
			if String(row["name"]).contains(part):
				return true
	return false


## Флажки над копилкой игрока (не двора бота): своей (own) или чужой; -1 — такой копилки нет.
func _pail_wins(own: bool) -> int:
	for m in World.machines.values():
		if m is FishPail and m.owner_uid >= 0 and not Game.fair.sites.has_sign(m.cell) and m.mine(player) == own:
			return m.wins
	return -1


## Флажки на вывеске двора Снежка, как их рисует клиент; -1 — копилки двора у клиента нет.
func _sign_wins() -> int:
	var sign = World.machines.get(Game.fair.sites.lots.get(Fair.ANGLER, Vector2i(-1, -1)))
	return sign.wins if sign is FishPail else -1


func _own_row(id: int) -> Dictionary:
	for row in Game.fair.view(player).get("rows", []):
		if int(row["id"]) == id:
			return row
	return {}

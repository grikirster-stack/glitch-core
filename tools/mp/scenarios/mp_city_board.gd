extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_city_board: поручение города по сети (#1023, docs/adr/0028-city-board.md).
##
## Поручение одно на мир и на смену, считает его хост. Какое оно сегодня, клиент знает сам —
## по номеру мира и смене; «выполнено» и счёт приходят ему в пакете GLOBAL. Рюкзак героя — у
## хоста: клиент у стола с печатью шлёт команду InvOp.ERRAND, хост забирает, что просили, и
## кладёт награду. Салют вечером хост рисует у всех.
##
## Хост поднимает мир Города и только потом пускает клиента. Проверки:
##  * клиент входит в ратушу, читает доску — поручение то же, что у хоста;
##  * у стола без вещей — хост отказывает и говорит, сколько есть; счёт не растёт;
##  * хост кладёт вещи в рюкзак героя клиента; клиент сдаёт — вещи ушли, награда пришла,
##    ему сказано, что вечером салют; хост засчитал; клиенту «выполнено» и счёт пришли сами,
##    подсказка у стола сменилась;
##  * второй раз стол ничего не берёт;
##  * хост ставит вечер — салют над ратушей видят оба, герою клиента сказано.

const WAIT: float = 8.0
const BARS: Array[String] = ["plan", "inside", "empty", "stocked", "handed", "again", "watch", "salute", "done"]


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)


func _item(it: HouseInterior, kind: String) -> Dictionary:
	for x in it.items:
		if String(x["kind"]) == kind:
			return x
	return {}


## До вещи — шагом: скачок по карте дома хост принял бы за подделку и вернул бы к двери.
func _walk_to(x: float) -> void:
	var key: int = KEY_D if x > player.global_position.x else KEY_A
	hold(key)
	await wait_until(func() -> bool: return absf(player.global_position.x - x) < 5.0, 8.0)
	release(key)
	await wait(0.4)


## Герою сказано, что печать поставлена: что дали, что вечером салют и какое у него звание.
func _stamp_said(o: Dictionary) -> bool:
	return note_has("Шлёп! Печать ратуши: поручение выполнено. Тебе — %s." % CityBoard.give_text(o)) \
			and note_has("Вечером над ратушей будет салют!") and note_has("Теперь ты — гость города!")


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.CITY, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var hall: VillageHouse = World.town_hall
	if p0 == null or hall == null or not CityBoard.active():
		ok("прокси клиента и ратуша есть, поручения в городе идут", false)
		await _skip(BARS)
		await _home(seed0)
		return
	var o: Dictionary = CityBoard.order()
	var ask_id: int = int(o["ask"][0])
	var ask_n: int = int(o["ask"][1])
	var give_id: int = int(o["give"][0])
	p0.inv.remove_id(ask_id, p0.inv.count_of(ask_id))
	var give0: int = p0.inv.count_of(give_id)
	p0.invuln = 1.0e9
	var door: Vector2 = hall.door_pos() + Vector2(0.0, 5.0)
	# Хост — в стороне от ратуши.
	player.global_position = surface_stand(World.world_to_cell(door).x + 24)
	player.vel = Vector2.ZERO
	ok("клиент у двери ратуши", await teleport_proxy(p0, door, 6.0))
	await barrier("plan")

	# --- 1. Клиент в ратуше, у стола без вещей.
	await barrier("inside", -1, 40.0)
	ok("хост: герой клиента в ратуше — бит ввода дошёл", await wait_until(func() -> bool: return p0.net_inside, WAIT)
			and CityBoard.hall_of(p0) == hall)
	await barrier("empty", -1, 60.0)
	ok("хост: сдавать нечего — поручение не засчитано", Game.city_board_done == 0 and CityBoard.open()
			and p0.inv.count_of(give_id) == give0)

	# --- 2. Вещи в рюкзаке героя клиента: клиент сдаёт.
	p0.inv.add(ask_id, ask_n)
	await barrier("stocked")
	await barrier("handed", -1, 40.0)
	ok("хост: поручение засчитано — вещи из рюкзака героя клиента ушли, награда в нём", Game.city_board_done == 1
			and CityBoard.done_today() and p0.inv.count_of(ask_id) == 0 and p0.inv.count_of(give_id) == give0 + int(o["give"][1]),
			"счёт %d, осталось %d, награды %d → %d" % [Game.city_board_done, p0.inv.count_of(ask_id), give0, p0.inv.count_of(give_id)])

	# --- 3. Второй раз за смену.
	p0.inv.add(ask_id, ask_n)
	await barrier("again", -1, 40.0)
	ok("хост: второй раз за смену ничего не взято", Game.city_board_done == 1 and p0.inv.count_of(ask_id) == ask_n
			and p0.inv.count_of(give_id) == give0 + int(o["give"][1]))
	p0.inv.remove_id(ask_id, ask_n)

	# --- 4. Вечер: салют. Клиент уже смотрит — вечер наступает после барьера.
	await barrier("watch", -1, 40.0)
	Game.time_of_day = Balance.NIGHT_START + 0.01
	ok("хост: вечером той же смены — салют над ратушей", await wait_until(func() -> bool:
		return Game.city_salute_key == CityBoard.key(), WAIT))
	await barrier("salute", -1, 40.0)
	await barrier("done", -1, 40.0)
	await wait_exit([0], 20.0)
	await _home(seed0)


## Вернуть хосту обычный мир: следующий сценарий в этом процессе ждёт Мурград.
func _home(seed0: int) -> void:
	Net.session["biome"] = Biomes.MEADOW
	Game.time_of_day = 0.3
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: мир хоста получен — Город котиков" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.CITY, World.biome)
	await barrier("in")
	await barrier("plan")
	var hall: VillageHouse = World.town_hall
	if hall == null or not CityBoard.active():
		ok("c%d: ратуша есть и у клиента, поручения идут" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	var o: Dictionary = CityBoard.order()
	var ask_id: int = int(o["ask"][0])
	var ask_n: int = int(o["ask"][1])
	var give_id: int = int(o["give"][0])

	# --- 1. В ратушу; доска; стол без вещей.
	await wait(0.3)
	ok("c%d: дверь ратуши говорит, что просит город" % i,
			UI.hud.hint_text == "[E] — в ратушу: поручение города — %s" % CityBoard.ask_text(), "«%s»" % UI.hud.hint_text)
	await _press_e()
	ok("c%d: E у двери — в ратуше" % i, await wait_until(func() -> bool:
		return player.house == hall and hall.interior != null, WAIT))
	await barrier("inside", -1, 40.0)
	var it: HouseInterior = hall.interior
	var board: Dictionary = _item(it, "board") if it != null else {}
	var desk: Dictionary = _item(it, "desk") if it != null else {}
	if board.is_empty() or desk.is_empty():
		ok("c%d: доска и стол с печатью в зале есть" % i, false)
		await _skip(BARS.slice(2))
		finish()
		return
	await _walk_to(it.item_pos(board).x)
	UI.hud.clear_notes()
	var board_hint: String = UI.hud.hint_text
	await _press_e()
	ok("c%d: доска показывает поручение — клиент читает его сам, оно то же, что у хоста" % i,
			board_hint == "[E] — почитать, что просит город" and note_has("Поручение города. %s" % String(o["line"]))
			and note_has("Принеси к столу с печатью: %s." % CityBoard.ask_text()), "«%s» | %s" % [board_hint, _notes()])
	await _walk_to(it.item_pos(desk).x)
	UI.hud.clear_notes()
	var desk_hint: String = UI.hud.hint_text
	var have0: int = player.inv.count_of(ask_id)
	await _press_e()
	ok("c%d: у стола без вещей — хост отказал и сказал, сколько есть" % i,
			desk_hint == "[E] — сдать поручение города: %s" % CityBoard.ask_text() and await wait_until(func() -> bool:
				return note_has("Поручение города — %s, а у тебя %d." % [CityBoard.ask_text(), have0]), WAIT) and have0 == 0,
			"«%s» | %s" % [desk_hint, _notes()])
	await barrier("empty", -1, 60.0)

	# --- 2. Хост положил вещи: сдаём.
	await barrier("stocked")
	ok("c%d: вещи от хоста — в рюкзаке" % i, await wait_until(func() -> bool: return player.inv.count_of(ask_id) == ask_n, WAIT),
			"%d из %d" % [player.inv.count_of(ask_id), ask_n])
	var give0: int = player.inv.count_of(give_id)
	UI.hud.clear_notes()
	await _press_e()
	ok("c%d: сдал — вещи ушли, награда пришла от хоста" % i, await wait_until(func() -> bool:
		return player.inv.count_of(ask_id) == 0 and player.inv.count_of(give_id) == give0 + int(o["give"][1]), WAIT),
			"осталось %d, награды %d → %d" % [player.inv.count_of(ask_id), give0, player.inv.count_of(give_id)])
	ok("c%d: ему сказано: печать, что дали, вечером салют, он — гость города" % i,
			await wait_until(func() -> bool: return _stamp_said(o), WAIT), _notes())
	ok("c%d: «выполнено» и счёт пришли в пакете хоста — подсказка у стола сменилась" % i, await wait_until(func() -> bool:
		return CityBoard.done_today() and Game.city_board_done == 1 and UI.hud.hint_text == "[E] — поставить печать ратуши", WAIT),
			"выполнено %s, счёт %d, «%s»" % [str(CityBoard.done_today()), Game.city_board_done, UI.hud.hint_text])
	await barrier("handed", -1, 40.0)

	# --- 3. Второй раз за смену.
	ok("c%d: вещи от хоста — снова в рюкзаке" % i, await wait_until(func() -> bool: return player.inv.count_of(ask_id) == ask_n, WAIT))
	UI.hud.clear_notes()
	await _press_e()
	ok("c%d: второй раз стол ничего не берёт — хост говорит, что город своё получил" % i, await wait_until(func() -> bool:
		return note_has("Сегодня город уже получил, что просил."), WAIT) and player.inv.count_of(ask_id) == ask_n, _notes())
	await barrier("again", -1, 40.0)

	# --- 4. Вечер: салют хоста виден и клиенту.
	var shots0: int = UI.fireworks.stat_launches
	UI.hud.clear_notes()
	await barrier("watch", -1, 40.0)
	# Строка о салюте приходит первой и живёт недолго: замечаем её, пока считаем ракеты.
	var seen: Dictionary = {"told": false}
	var all: bool = await wait_until(func() -> bool:
		if note_has("Салют над ратушей! Город благодарит за выполненное поручение."):
			seen["told"] = true
		return UI.fireworks.stat_launches - shots0 >= CityBoard.SALUTE_SHOTS and bool(seen["told"]), 14.0)
	ok("c%d: салют над ратушей — все ракеты хоста взлетели и у клиента" % i,
			all or UI.fireworks.stat_launches - shots0 >= CityBoard.SALUTE_SHOTS,
			"ракет %d из %d" % [UI.fireworks.stat_launches - shots0, CityBoard.SALUTE_SHOTS])
	ok("c%d: герою клиента сказано, за что салют" % i, bool(seen["told"]), _notes())
	await barrier("salute", -1, 40.0)
	await barrier("done", -1, 40.0)
	finish()

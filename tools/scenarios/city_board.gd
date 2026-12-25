extends ScenarioBase
## Доска ратуши: поручение города на смену (#1023, docs/adr/0028-city-board.md; docs/city.md,
## «Доска ратуши»). У ратуши не было дела: доска листала объявления, стол с печатью был мебелью.
##  * таблица поручений: вещи есть в игре, просят одно, дают другое; награду не продать
##    покупателям дороже, чем то, что сдал;
##  * какое поручение сегодня — решают номер мира и смена: по кругу, все разные;
##  * на лугу ратуши нет — поручений нет; в мастерской доска листает только объявления;
##  * в Городе дверь ратуши говорит, что просит город; на доске поручение — первым листком,
##    дальше объявления; над доской и столом висят листки «что принести» и «что дадут»;
##  * стол с печатью: нечего сдать — сказано, сколько не хватает, ничего не взято;
##  * принёс — вещи ушли, награда в рюкзаке, печать, звание «гость города», счёт в журнале;
##  * второй раз за смену стол ничего не берёт, доска и дверь говорят, что поручение выполнено;
##  * вечером той же смены над ратушей салют — один раз; без выполненного поручения его нет;
##    сдал ночью — салют сразу;
##  * новая смена — новое поручение; рюкзак полон — награда лежит за дверью ратуши;
##  * счёт и «сегодня выполнено» переживают сохранение; в файле до поручений — нули;
##  * сдают только в ратуше: на улице стол «далеко», герою клиента хост засчитывает по месту;
##    опоздавшая команда (на доске уже другое поручение) не проходит; клиенту «выполнено» и
##    счёт приходят в пакете GLOBAL.

var _seed0: int = 0
var _day0: int = 1
var _time0: float = 0.3


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	_day0 = Game.day_number
	_time0 = Game.time_of_day
	await wait(0.2)
	_table()
	_no_resale()
	_circle()
	_meadow()
	make_biome(Biomes.CITY, Biomes.world_seed(_seed0, Biomes.CITY))
	Game.time_of_day = 0.3
	await wait(0.3)
	var hall: VillageHouse = World.town_hall
	ok("в Городе стоит ратуша, и поручения в нём есть", hall != null and CityBoard.active() and CityBoard.hall() == hall)
	if hall != null:
		await _door(hall)
		await _board(hall)
		await _no_goods(hall)
		await _no_salute()
		await _hand_in(hall)
		await _again(hall)
		await _salute()
		await _next_day(hall)
		await _full_bag(hall)
		_saved()
		await _host_side(hall)
		_net_bits()
		await _workshop(hall)
	clear_input()
	Game.creative = false
	Game.day_number = _day0
	make_biome(Biomes.MEADOW, _seed0)
	Game.time_of_day = _time0
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ ТАБЛИЦА

func _table() -> void:
	var bad: Array = []
	for o in CityBoard.ORDERS:
		var ask: Array = o["ask"]
		var give: Array = o["give"]
		for pair in [ask, give]:
			var id: int = int(pair[0])
			if not DB.item_defs.has(id) or int(pair[1]) < 1 or int(pair[1]) > DB.item_max_stack(id):
				bad.append("%s: %s" % [String(o["line"]), str(pair)])
		if int(ask[0]) == int(give[0]) or String(o["line"]).length() < 12:
			bad.append("%s: просят и дают одно" % String(o["line"]))
	ok("таблица поручений: вещи есть в игре, стопка помещается в ячейку, просят одно — дают другое",
			bad.is_empty() and CityBoard.ORDERS.size() >= 6 and CityBoard.ORDERS.size() <= 255, "; ".join(bad))
	ok("звания города: ни одного поручения — звания нет; одно — гость, пять — друг, пятнадцать — почётный горожанин",
			CityBoard.rank(0) == "" and CityBoard.rank(1) == "гость города" and CityBoard.rank(4) == "гость города"
			and CityBoard.rank(5) == "друг города" and CityBoard.rank(15) == "почётный горожанин", CityBoard.rank(15))


## Лучшая цена штуки предмета id у покупателей прилавка игрока (с полной серией) и у почты.
## 0 — его не покупают.
func _sale(id: int) -> float:
	var best: float = 0.0
	for f in Farm.GOODS:
		if int(f[0]) == id:
			best = maxf(best, float(f[2]) * 2.0 / float(f[1]))
	for biome in Mail.GOODS:
		for m in Mail.GOODS[biome]:
			if int(m[0]) == id:
				best = maxf(best, float(m[2]) * Balance.MAIL_DEMAND_MAX / float(m[1]))
	return best


## Халявы через покупателей нет: если то, что сдал, берут у прилавка или на почте, награду
## не продать дороже. (Цену труда — «награда дешевле того, что просят» — сверяет ревизия
## экономики, tools/economy_audit.py.)
func _no_resale() -> void:
	var bad: Array = []
	var checked: int = 0
	for o in CityBoard.ORDERS:
		var paid: float = _sale(int(o["ask"][0])) * float(o["ask"][1])
		var got: float = _sale(int(o["give"][0])) * float(o["give"][1])
		if paid <= 0.0:
			continue
		checked += 1
		if got > paid + 0.001:
			bad.append("%s: сдал на %.2f рыбки, награду продал за %.2f" % [CityBoard.ask_text(o), paid, got])
	ok("халявы нет: награду не продать покупателям и почте дороже, чем то, что сдал", bad.is_empty() and checked >= 4,
			"сверено %d; %s" % [checked, "; ".join(bad)])


func _circle() -> void:
	var n: int = CityBoard.ORDERS.size()
	var seen: Dictionary = {}
	for day in range(1, n + 1):
		seen[CityBoard.index_of(4242, day)] = true
	var shifted: bool = false
	for s in range(4243, 4243 + n):
		if CityBoard.index_of(s, 1) != CityBoard.index_of(4242, 1):
			shifted = true
	ok("поручения идут по кругу: за круг — все разные, потом снова первое; у другого мира круг начинается с другого",
			seen.size() == n and CityBoard.index_of(4242, 1) == CityBoard.index_of(4242, n + 1)
			and CityBoard.index_of(4242, 2) != CityBoard.index_of(4242, 1) and shifted
			and CityBoard.index_of(-4242, 3) >= 0 and CityBoard.index_of(-4242, 3) < n)


func _meadow() -> void:
	ok("на лугу ратуши нет — поручений города нет, в журнале о них ни строки", World.town_hall == null
			and not CityBoard.active() and not CityBoard.open() and CityBoard.card_rows().is_empty()
			and not _card().contains("Поручени"), _card())
	var res: Dictionary = CityBoard.hand_in(player)
	ok("сдать поручение на лугу нельзя: ничего не взято", not bool(res["ok"]) and Game.city_board_done == 0)


# ------------------------------------------------------------------ ДВЕРЬ И ДОСКА

func _door(hall: VillageHouse) -> void:
	Game.day_number = 1
	player.global_position = hall.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	var want: String = "[E] — в ратушу: поручение города — %s" % CityBoard.ask_text()
	ok("дверь ратуши говорит, что просит город", UI.hud.hint_text == want and CityBoard.open(), "«%s», ждали «%s»" % [UI.hud.hint_text, want])


func _board(hall: VillageHouse) -> void:
	var it: HouseInterior = await _enter(hall)
	if it == null:
		ok("вошёл в ратушу", false)
		return
	UI.hud.clear_notes()
	var hint: String = await _stand_at(it, "board")
	await _press_e()
	var o: Dictionary = CityBoard.order()
	var first: bool = note_has("Поручение города. %s" % String(o["line"])) and note_has("Принеси к столу с печатью: %s." % CityBoard.ask_text())
	ok("доска ратуши: подсказка — про поручение, первым листком — оно: что принести и что дадут",
			hint == "[E] — почитать, что просит город" and first and note_has("Взамен — %s." % CityBoard.give_text()), _notes())
	UI.hud.clear_notes()
	await _press_e()
	var second: bool = note_has(String(HouseInterior.HALL_NOTES[0]))
	for i in HouseInterior.HALL_NOTES.size() - 1:
		await _press_e()
	UI.hud.clear_notes()
	await _press_e()
	ok("дальше доска листает объявления, а после них снова показывает поручение", second and note_has("Поручение города."), _notes())
	ok("в журнале сказано, что просит город и куда нести",
			_card().contains("Поручение города: %s — к столу с печатью в ратуше" % CityBoard.ask_text()), _card())
	await _leave(it)


# ------------------------------------------------------------------ СТОЛ С ПЕЧАТЬЮ

func _no_goods(hall: VillageHouse) -> void:
	var it: HouseInterior = await _enter(hall)
	if it == null:
		return
	var o: Dictionary = CityBoard.order()
	var ask_id: int = int(o["ask"][0])
	var give_id: int = int(o["give"][0])
	player.inv.remove_id(ask_id, player.inv.count_of(ask_id))
	player.inv.add(ask_id, int(o["ask"][1]) - 1)
	var give0: int = player.inv.count_of(give_id)
	UI.hud.clear_notes()
	var hint: String = await _stand_at(it, "desk")
	await _press_e()
	ok("стол с печатью: не хватает одной вещи — ничего не взято, сказано, сколько есть",
			hint == "[E] — сдать поручение города: %s" % CityBoard.ask_text() and player.inv.count_of(ask_id) == int(o["ask"][1]) - 1
			and player.inv.count_of(give_id) == give0 and Game.city_board_done == 0 and not CityBoard.done_today()
			and note_has("Поручение города — %s, а у тебя %d." % [CityBoard.ask_text(), int(o["ask"][1]) - 1]), "«%s» | %s" % [hint, _notes()])
	await _leave(it)


## Поручение не выполнено — вечером салюта нет.
func _no_salute() -> void:
	var shots0: int = UI.fireworks.stat_launches
	Game.time_of_day = Balance.NIGHT_START + 0.01
	await wait(1.5)
	ok("поручение не выполнено — вечером салюта нет", UI.fireworks.stat_launches == shots0 and Game.city_salute_key == "")
	Game.time_of_day = 0.3
	await wait(0.2)


func _hand_in(hall: VillageHouse) -> void:
	var it: HouseInterior = await _enter(hall)
	if it == null:
		return
	var o: Dictionary = CityBoard.order()
	var ask_id: int = int(o["ask"][0])
	var give_id: int = int(o["give"][0])
	player.inv.remove_id(ask_id, player.inv.count_of(ask_id))
	player.inv.add(ask_id, int(o["ask"][1]) + 2)
	var give0: int = player.inv.count_of(give_id)
	var fish0: int = Profile.read_fish()
	# Мир дня в субботу Города (ADR-023, § 9): задание дня — «выполни поручение города».
	var sat: Dictionary = {"year": 2027, "month": 1, "day": 2}
	var daily0: Array = [Game.voyage.home_seed, Save.title, Game.daily_key, Game.daily_have, Game.daily_done]
	Game.voyage.home_seed = DailyWorld.number(sat)
	Save.title = DailyWorld.title(sat)
	Game.daily_key = ""
	Game.daily_have = 0
	Game.daily_done = false
	var errand_day: bool = String(DailyTask.task().get("key", "")) == "errand" and not Game.daily_done
	UI.hud.clear_notes()
	await _stand_at(it, "desk")
	await _press_e()
	ok("мир дня в субботу Города: задание — «выполни поручение города»; печать — и оно выполнено", errand_day
			and Game.daily_done and note_has("Задание дня выполнено: выполни поручение города"), _notes())
	Game.voyage.home_seed = int(daily0[0])
	Save.title = String(daily0[1])
	Game.daily_key = String(daily0[2])
	Game.daily_have = int(daily0[3])
	Game.daily_done = bool(daily0[4])
	ok("принёс, что просили: вещи ушли, лишнее осталось, награда в рюкзаке", player.inv.count_of(ask_id) == 2
			and player.inv.count_of(give_id) == give0 + int(o["give"][1]) and Profile.read_fish() == fish0,
			"осталось %d, награды %d → %d" % [player.inv.count_of(ask_id), give0, player.inv.count_of(give_id)])
	ok("печать поставлена: сказано, что дали и что вечером салют, герой — гость города", Game.city_board_done == 1
			and CityBoard.done_today() and note_has("Шлёп! Печать ратуши: поручение выполнено. Тебе — %s." % CityBoard.give_text(o))
			and note_has("Вечером над ратушей будет салют!") and note_has("Теперь ты — гость города!"), _notes())
	ok("в журнале: поручение выполнено и счёт со званием", _card().contains("Поручение города выполнено")
			and _card().contains("Поручений города выполнено: 1 — гость города"), _card())
	player.inv.remove_id(ask_id, 2)
	await _leave(it)


func _again(hall: VillageHouse) -> void:
	var o: Dictionary = CityBoard.order()
	var ask_id: int = int(o["ask"][0])
	var give_id: int = int(o["give"][0])
	player.global_position = hall.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	var door_hint: String = UI.hud.hint_text
	var it: HouseInterior = await _enter(hall)
	if it == null:
		return
	player.inv.add(ask_id, int(o["ask"][1]))
	var give0: int = player.inv.count_of(give_id)
	UI.hud.clear_notes()
	var hint: String = await _stand_at(it, "desk")
	await _press_e()
	ok("второй раз за смену стол ничего не берёт: вещи целы, награды нет, счёт прежний",
			hint == "[E] — поставить печать ратуши" and player.inv.count_of(ask_id) == int(o["ask"][1])
			and player.inv.count_of(give_id) == give0 and Game.city_board_done == 1
			and note_has("Сегодня город уже получил, что просил."), "«%s» | %s" % [hint, _notes()])
	it.set("_board_i", -1)
	UI.hud.clear_notes()
	await _stand_at(it, "board")
	await _press_e()
	ok("доска и дверь говорят, что поручение выполнено", note_has("Поручение города выполнено — спасибо!")
			and door_hint == "[E] — в ратушу: зал, кабинет и часы в башне", "дверь «%s» | %s" % [door_hint, _notes()])
	player.inv.remove_id(ask_id, int(o["ask"][1]))
	await _leave(it)


# ------------------------------------------------------------------ САЛЮТ

func _salute() -> void:
	var hall: VillageHouse = World.town_hall
	player.global_position = hall.door_pos() + Vector2(-40.0, 5.0)
	player.vel = Vector2.ZERO
	UI.hud.clear_notes()
	var shots0: int = UI.fireworks.stat_launches
	Game.time_of_day = Balance.NIGHT_START + 0.01
	var all: bool = await wait_until(func() -> bool:
		return UI.fireworks.stat_launches - shots0 >= CityBoard.SALUTE_SHOTS, CityBoard.SALUTE_GAP * float(CityBoard.SALUTE_SHOTS) + 3.0)
	var told: bool = note_has("Салют над ратушей! Город благодарит за выполненное поручение.")
	await wait(1.5)
	var shots: int = UI.fireworks.stat_launches - shots0
	var first: Vector2 = CityBoard.salute_point(0)
	var last: Vector2 = CityBoard.salute_point(CityBoard.SALUTE_SHOTS - 1)
	var top: float = hall.door_pos().y - first.y + FireworkFx.rise()
	var above: float = get_viewport().get_visible_rect().size.y * 0.5 / ViewZoom.DEFAULT
	ok("вечером той же смены над ратушей салют: ракеты веером над дверью, хлопки в кадре, героям сказано", all and told
			and shots == CityBoard.SALUTE_SHOTS and top > 80.0 and top + FireworkFx.BURST_SPEED / FireworkFx.SPARK_DRAG <= above and absf(first.x - last.x) > 100.0
			and absf((first.x + last.x) * 0.5 - hall.door_pos().x) < 1.0, "ракет %d; %s" % [shots, _notes()])
	Game.time_of_day = Balance.NIGHT_START + 0.05
	await wait(1.5)
	ok("салют — один раз за смену", UI.fireworks.stat_launches - shots0 == CityBoard.SALUTE_SHOTS
			and Game.city_salute_key == Game.city_board_key)
	Game.time_of_day = 0.3
	await wait(0.2)


# ------------------------------------------------------------------ НОВАЯ СМЕНА

func _next_day(hall: VillageHouse) -> void:
	var before: int = CityBoard.today()
	Game.day_number += 1
	await wait(0.2)
	var it: HouseInterior = await _enter(hall)
	if it == null:
		return
	it.set("_board_i", -1)
	UI.hud.clear_notes()
	await _stand_at(it, "board")
	await _press_e()
	var o: Dictionary = CityBoard.order()
	ok("новая смена — новое поручение: доска показывает его, счёт прежний", CityBoard.today() != before and CityBoard.open()
			and note_has("Поручение города. %s" % String(o["line"])) and Game.city_board_done == 1, _notes())
	await _leave(it)


func _full_bag(hall: VillageHouse) -> void:
	var it: HouseInterior = await _enter(hall)
	if it == null:
		return
	var o: Dictionary = CityBoard.order()
	var ask_id: int = int(o["ask"][0])
	var give_id: int = int(o["give"][0])
	player.inv.remove_id(ask_id, player.inv.count_of(ask_id))
	player.inv.remove_id(give_id, player.inv.count_of(give_id))
	# Рюкзак под завязку: то, что просят, лежит в первой свободной ячейке полной стопкой — сдал
	# часть, ячейка осталась занята; остальные ячейки — камень.
	var filled: Array = []
	var put: bool = false
	for i in mini(player.inv.open, player.inv.size):
		if not player.inv.slots[i].is_empty():
			continue
		if not put:
			player.inv.slots[i].id = ask_id
			player.inv.slots[i].count = int(o["ask"][1]) + 1
			put = true
		else:
			player.inv.slots[i].id = IDs.I.SCRAP
			player.inv.slots[i].count = DB.item_max_stack(IDs.I.SCRAP)
		filled.append(i)
	player.inv.changed.emit()
	UI.hud.clear_notes()
	await _stand_at(it, "desk")
	await _press_e()
	await wait(0.4)
	var lying: ItemEntity = _ground(give_id)
	ok("рюкзак полон: поручение принято, награда лежит за дверью ратуши, об этом сказано", put and CityBoard.done_today()
			and Game.city_board_done == 2 and lying != null and lying.global_position.distance_to(hall.door_pos()) < 28.0
			and note_has("Рюкзак полон: награда лежит за дверью ратуши."),
			"до двери %.0f px; %s" % [lying.global_position.distance_to(hall.door_pos()) if lying != null else -1.0, _notes()])
	if lying != null:
		lying.queue_free()
	for i in filled:
		player.inv.slots[i].id = IDs.I.NONE
		player.inv.slots[i].count = 0
	player.inv.changed.emit()
	# Под утро — ночь той же смены ещё идёт: салют не ждёт следующего вечера.
	var day: int = Game.day_number
	var shots0: int = UI.fireworks.stat_launches
	Game.time_of_day = Balance.NIGHT_END * 0.1
	var fired: bool = await wait_until(func() -> bool:
		return UI.fireworks.stat_launches - shots0 >= CityBoard.SALUTE_SHOTS, 5.0)
	Game.time_of_day = 0.3
	ok("поручение выполнено, а на дворе ночь той же смены — салют сразу", fired and Game.day_number == day
			and Game.city_salute_key == Game.city_board_key, "ракет %d" % (UI.fireworks.stat_launches - shots0))
	await _leave(it)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saved() -> void:
	var key0: String = Game.city_board_key
	var done0: int = Game.city_board_done
	var state: Dictionary = Game.save_state()
	Game.city_board_key = ""
	Game.city_board_done = 0
	Game.load_state(state)
	var kept: bool = Game.city_board_key == key0 and Game.city_board_done == done0 and done0 == 2 and CityBoard.done_today()
	for f in ["city_board_key", "city_board_done", "city_salute_key"]:
		state.erase(f)
	Game.load_state(state)
	ok("счёт поручений и «сегодня выполнено» переживают сохранение; в файле до поручений — нули", kept
			and Game.city_board_key == "" and Game.city_board_done == 0 and Game.city_salute_key == "" and CityBoard.open())


# ------------------------------------------------------------------ КТО СЧИТАЕТ

## Сдают только в ратуше. Свой герой — в доме, в который вошёл; герой клиента (у хоста он «в
## гостях» по биту ввода) — по месту.
func _host_side(hall: VillageHouse) -> void:
	Game.day_number += 1
	var o: Dictionary = CityBoard.order()
	var ask_id: int = int(o["ask"][0])
	var give_id: int = int(o["give"][0])
	player.inv.remove_id(ask_id, player.inv.count_of(ask_id))
	player.inv.add(ask_id, int(o["ask"][1]) * 2)
	var give0: int = player.inv.count_of(give_id)
	player.global_position = hall.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	var street: Dictionary = CityBoard.hand_in(player)
	var it: HouseInterior = await _enter(hall)
	if it == null:
		return
	var spot: Vector2 = player.global_position
	var late: Dictionary = CityBoard.hand_in(player, (CityBoard.today() + 1) % CityBoard.ORDERS.size())
	await _leave(it)
	ok("на улице стол «далеко», опоздавшая команда — на доске уже другое поручение — не проходит: ничего не взято",
			not bool(street["ok"]) and String(street["text"]).contains("сдают в ратуше") and not bool(late["ok"])
			and String(late["text"]).contains("другое поручение") and player.inv.count_of(ask_id) == int(o["ask"][1]) * 2
			and Game.city_board_done == 0, "улица %s, опоздал %s" % [street, late])
	# Герой клиента у хоста: дом он не «открывал» — хост запоминает ратушу, когда герой в неё
	# вошёл (Player.net_set_inside, #1037); в небе над городом дома нет.
	player.global_position = spot + Vector2(0.0, -900.0)
	player.net_set_inside(true, player.global_position)
	var far: Dictionary = CityBoard.hand_in(player, CityBoard.today())
	player.net_set_inside(false, player.global_position)
	player.global_position = spot
	player.net_set_inside(true, spot)
	var proxy: Dictionary = CityBoard.hand_in(player, CityBoard.today())
	player.net_set_inside(false, spot)
	player.global_position = hall.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	ok("герою клиента хост засчитывает по дому, в который тот вошёл: в ратуше — да, в небе над городом — нет", not bool(far["ok"])
			and bool(proxy["ok"]) and player.inv.count_of(ask_id) == int(o["ask"][1])
			and player.inv.count_of(give_id) == give0 + int(o["give"][1]) and Game.city_board_done == 1,
			"в небе %s, в ратуше %s" % [far, proxy])
	player.inv.remove_id(ask_id, player.inv.count_of(ask_id))
	await wait(0.2)


## Клиенту счёт и «сегодня выполнено» приходят одним полем пакета GLOBAL.
func _net_bits() -> void:
	var key0: String = Game.city_board_key
	var done0: int = Game.city_board_done
	var bits: int = CityBoard.net_bits()
	var frame: Dictionary = NetCodec.decode_global(NetCodec.encode_global({"city": bits, "day": Game.day_number}))
	Game.city_board_key = ""
	Game.city_board_done = 0
	CityBoard.net_apply(int(frame.get("city", 0)))
	var got: bool = Game.city_board_done == done0 and CityBoard.done_today() and done0 >= 1
	CityBoard.net_apply(done0)
	var cleared: bool = not CityBoard.done_today() and Game.city_board_done == done0
	Game.city_board_key = key0
	ok("пакет GLOBAL несёт клиенту счёт поручений и «сегодня выполнено»; бит снят — поручение снова открыто", got and cleared,
			"поле %d" % bits)


# ------------------------------------------------------------------ МАСТЕРСКАЯ

func _workshop(hall: VillageHouse) -> void:
	Game.day_number += 1
	var it: HouseInterior = await _enter(hall)
	if it == null:
		return
	Game.creative = true
	it.set("_board_i", -1)
	UI.hud.clear_notes()
	var hint: String = await _stand_at(it, "board")
	await _press_e()
	var board: bool = hint == "[E] — почитать объявления" and note_has(String(HouseInterior.HALL_NOTES[0]))
	UI.hud.clear_notes()
	var desk_hint: String = await _stand_at(it, "desk")
	await _press_e()
	ok("в мастерской поручений нет: доска листает объявления, стол ставит печать на листок", board
			and desk_hint == "[E] — поставить печать ратуши" and note_has("На листке — печать ратуши") and not CityBoard.active(),
			"«%s», «%s» | %s" % [hint, desk_hint, _notes()])
	Game.creative = false
	await _leave(it)


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _item_of(it: HouseInterior, kind: String) -> Dictionary:
	for x in it.items:
		if String(x["kind"]) == kind:
			return x
	return {}


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.25)


func _enter(h: VillageHouse) -> HouseInterior:
	player.global_position = h.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.25)
	await _press_e()
	return h.interior if player.house == h else null


func _leave(it: HouseInterior) -> void:
	player.global_position = it.door_spawn()
	player.vel = Vector2.ZERO
	await wait(0.25)
	await _press_e()


## Встать у вещи kind (подсказка — та, что видит игрок).
func _stand_at(it: HouseInterior, kind: String) -> String:
	var x: Dictionary = _item_of(it, kind)
	if x.is_empty():
		return ""
	player.global_position = it.item_pos(x)
	player.vel = Vector2.ZERO
	await wait(0.25)
	return UI.hud.hint_text


## Лежащий в мире предмет id (null — такого нет).
func _ground(id: int) -> ItemEntity:
	var found: Array = []
	_collect(get_tree().root, found)
	for e in found:
		if int(e.item_id) == id:
			return e
	return null


func _collect(node: Node, out: Array) -> void:
	if node is ItemEntity:
		if not node.is_queued_for_deletion():
			out.append(node)
		return
	for c in node.get_children():
		_collect(c, out)


## Строки карточки мира в журнале, где говорится о поручениях города.
func _card() -> String:
	var out: PackedStringArray = PackedStringArray()
	for row in UI.journal.world_card():
		if String(row[0]).contains("Поручени"):
			out.append(String(row[0]))
	return " | ".join(out)


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)

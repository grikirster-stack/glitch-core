extends ScenarioBase
## Хозяйство, этап 3 (docs/workers.md § 4): рыбалка — рыба в озере как живой запас.
##  * рецепт удочки — с первым медным слитком;
##  * закон роста: быстрее всего в наполовину полном озере, в пустом рыбы не прибавляется;
##    один рыбак на озере в 12 рыб ловит 4 за смену, двое — столько же на двоих, трое — меньше;
##  * дикие озёра мира заселены на две трети; свой пруд — по рыбе на две клетки воды, не больше
##    24, мельче шести клеток рыбу не держит и заводится пустым;
##  * удочка у воды: E — закинуть; рано — леска смотана, вовремя — рыбка, поздно — сорвалась;
##    отошёл — смотана; рыбы меньше двух — не клюёт;
##  * работник у удочки: без копилки ждёт, с копилкой ловит и кладёт рыбки в неё; копилка
##    полно, рыбы мало, воды нет — ждёт и говорит почему;
##  * рыбка лапками — из того же запаса озера;
##  * сохранение и запись сети читаются обратно; подсказки влезают в плашку.

var _base: int = 0
var _row: int = 0
var _bx: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	Game.workers_waiting.clear()
	Game.farm.clear()
	Game.waters_key = ""
	# Первая подсказка «закинул удочку» говорится раз за игру: герой сценариев общий.
	player.remove_meta("rod_taught")
	await wait(0.3)
	_recipe()
	_law()
	_two_farms()
	_waters()
	await _hero()
	await _worker()
	_by_hand()
	_net_and_save()
	_hints()
	_cleanup()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


## Пруд в полу коридора: w клеток в ширину, две в глубину, полный воды.
func _dig_pond(dx: int, w: int) -> void:
	for x in range(_bx + dx, _bx + dx + w):
		for y in [_base, _base + 1]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
		World.set_tile(x, _base + 2, IDs.T.STONE)
	for y in [_base, _base + 1]:
		World.set_tile(_bx + dx - 1, y, IDs.T.STONE)
		World.set_tile(_bx + dx + w, y, IDs.T.STONE)


func _rod() -> WorkRod:
	return World.machines.get(Vector2i(_bx + 5, _row)) as WorkRod


# ------------------------------------------------------------------ РЕЦЕПТ И ЗАКОН

func _recipe() -> void:
	var r: Dictionary = DB.find_recipe_for(IDs.I.WORK_ROD)
	var had: bool = player.inv.has_seen(IDs.I.COPPER_INGOT)
	player.inv.seen_items.erase(IDs.I.COPPER_INGOT)
	player.inv.seen_items.erase(IDs.I.WORK_ROD)
	ok("рецепт удочки закрыт, пока не было медного слитка", not r.is_empty() and not DB.recipe_unlocked(r, player))
	player.inv.mark_seen(IDs.I.COPPER_INGOT)
	ok("медный слиток открывает удочку", DB.recipe_unlocked(r, player))
	if not had:
		player.inv.seen_items.erase(IDs.I.COPPER_INGOT)


## Сравнение по модели роста и лова, не реальные выплаты этого сценария.
func _two_farms() -> void:
	var cap: int = Balance.FISH_LAKE_CAP
	var separate: float = 2.0 * float(_simulate(cap, 1, 20)[1]) - 2.0 * Balance.WORKER_PAY
	var shared: float = float(_simulate(cap, 2, 20)[1]) - 2.0 * Balance.WORKER_PAY
	ok("после зарплат два отдельных озера выгоднее одного общего на тех же двух рыбаков",
			separate >= 5.5 and shared >= 1.5 and separate - shared >= 3.5,
			"один пруд %.1f → два пруда %.1f рыбок за смену (модель)" % [shared, separate])


## Смен cycles на озере в cap рыб с n рыбаками: запас в конце и улов за последнюю смену.
func _simulate(cap: int, n: int, cycles: int) -> Array:
	var fish: float = float(cap) * Balance.FISH_LAKE_START
	var day: float = Balance.DAY_LENGTH * (Balance.NIGHT_START - Balance.NIGHT_END)
	var caught: float = 0.0
	var step: float = 1.0
	for c in cycles:
		caught = 0.0
		var t: float = 0.0
		while t < Balance.DAY_LENGTH:
			fish = minf(float(cap), fish + Fishery.growth(fish, cap, step))
			if t < day and fish >= Balance.FISH_MIN:
				var take: float = minf(fish - Balance.FISH_MIN + 0.001, Balance.ROD_SHARE * float(n) * fish * step / day)
				fish -= take
				caught += take
			t += step
	return [fish, caught]


func _law() -> void:
	var cap: int = Balance.FISH_LAKE_CAP
	var half: float = Fishery.growth(float(cap) * 0.5, cap, Balance.DAY_LENGTH)
	ok("рыба растёт быстрее всего в наполовину полном озере, в пустом и в полном — нет",
			half > Fishery.growth(float(cap) * 0.2, cap, Balance.DAY_LENGTH)
			and half > Fishery.growth(float(cap) * 0.85, cap, Balance.DAY_LENGTH)
			and Fishery.growth(0.0, cap, 240.0) == 0.0 and Fishery.growth(float(cap), cap, 240.0) == 0.0, "%.2f за смену" % half)
	var one: Array = _simulate(cap, 1, 40)
	var two: Array = _simulate(cap, 2, 40)
	var three: Array = _simulate(cap, 3, 40)
	ok("один рыбак на озере в %d рыб: запас около 8, улов около 4 за смену" % cap, absf(float(one[0]) - 8.0) < 1.2
			and absf(float(one[1]) - 4.0) < 0.5, "запас %.1f, улов %.1f" % [float(one[0]), float(one[1])])
	ok("двое ловят столько же на двоих, запас вдвое меньше", absf(float(two[1]) - float(one[1])) < 0.6
			and float(two[0]) < float(one[0]) * 0.7, "запас %.1f, улов %.1f" % [float(two[0]), float(two[1])])
	ok("трое ловят меньше, чем один: озеро выбрано", float(three[1]) < float(one[1]) * 0.8 and float(three[0]) < 3.5,
			"запас %.1f, улов %.1f" % [float(three[0]), float(three[1])])
	var pond: Array = _simulate(Balance.FISH_POND_CAP, 1, 40)
	ok("самый большой свой пруд с одним рыбаком — около 8 рыбок за смену", absf(float(pond[1]) - 8.0) < 0.8,
			"%.1f" % float(pond[1]))
	ok("равновесие по формуле: 8, 4 и 0 рыб", is_equal_approx(Fishery.balance_stock(cap, 1), 8.0)
			and is_equal_approx(Fishery.balance_stock(cap, 2), 4.0) and Fishery.balance_stock(cap, 3) == 0.0)
	ok("рыбак ловит рыбу тем дольше, чем её меньше; у героя клюёт скорее в полном озере",
			Fishery.worker_trip(8.0) < Fishery.worker_trip(4.0) and absf(Fishery.worker_trip(8.0) - 37.2) < 0.5
			and Fishery.bite_time(12.0, 0.5) < Fishery.bite_time(3.0, 0.5)
			and Fishery.bite_time(100.0, 0.0) >= float(Balance.ROD_BITE[0]) * 0.69
			and Fishery.bite_time(1.0, 1.0) <= float(Balance.ROD_BITE[1]) * 1.31, "%.1f с" % Fishery.worker_trip(8.0))
	ok("пруд: рыба на две клетки воды, не больше %d; мельче %d клеток — ни одной; дикое озеро — %d" % [
			Balance.FISH_POND_CAP, Balance.POND_MIN_CELLS, cap], Fishery.capacity(5, false) == 0 and Fishery.capacity(6, false) == 3
			and Fishery.capacity(48, false) == 24 and Fishery.capacity(150, false) == 24 and Fishery.capacity(40, true) == cap
			and Fishery.capacity(4, true) == 0)


# ------------------------------------------------------------------ ВОДОЁМЫ

func _waters() -> void:
	Fishery.ensure()
	var seeded: bool = Game.waters.size() == World.lakes.size()
	# Рыба растёт каждую секунду игры: к проверке её чуть больше, чем при заселении. Лужа двора
	# у Большого дерева (ADR-012, этап Д3а) — последняя запись: она заселена целиком.
	var start: float = float(Balance.FISH_LAKE_CAP) * Balance.FISH_LAKE_START
	for e in Game.waters:
		var want: float = float(Fishery.lake_cap(int(e["wild"]))) if Fishery.is_puddle(int(e["wild"])) else start
		if int(e["wild"]) < 0 or float(e["fish"]) < want - 0.01 or float(e["fish"]) > want + 0.5:
			seeded = false
	ok("дикие озёра мира заселены на две трети, лужа двора — целиком (водоёмов %d)" % World.lakes.size(), seeded,
			str(Game.waters.size()))
	if not World.lakes.is_empty():
		var l: Array = World.lakes[0]
		var wc: Vector2i = Vector2i(int(l[0]) + int(l[1]) / 2, int(l[2]))
		# В снежном мире сверху лёд: вода — рядом ниже.
		for dy in 3:
			if World.get_tile_v(wc) != IDs.T.WATER:
				wc.y += 1
		var body: Dictionary = Fishery.body_at(wc)
		ok("клетка воды дикого озера — его запись: предел %d" % Balance.FISH_LAKE_CAP, not body.is_empty()
				and int(body["wild"]) == 0 and int(body["cap"]) == Balance.FISH_LAKE_CAP and Fishery.count(body) == 8,
				str(body))
		ok("озеро узнаётся и с берега", Fishery.lake_index(Vector2i(int(l[0]) - 2, int(l[2]) - 1), 3) == 0
				and Fishery.lake_index(Vector2i(int(l[0]) - 30, int(l[2])), 3) != 0)
	var before: int = Game.waters.size()
	_dig_pond(6, 4)
	var pond: Dictionary = Fishery.body_at(Vector2i(_bx + 6, _base))
	ok("свой пруд из 8 клеток воды: новая запись, пустой, предел 4 рыбы", Game.waters.size() == before + 1
			and int(pond["wild"]) == -1 and int(pond["cells"]) == 8 and int(pond["cap"]) == 4 and float(pond["fish"]) == 0.0,
			str(pond))
	ok("тот же пруд с другой клетки — та же запись", Fishery.body_at(Vector2i(_bx + 9, _base + 1)) == pond
			and Game.waters.size() == before + 1)
	ok("в суше водоёма нет", Fishery.body_at(Vector2i(_bx + 3, _row)).is_empty())
	ok("мальки: в пруд помещается не больше предела", Fishery.add(pond, 9) == 4 and Fishery.count(pond) == 4)
	# Якорную клетку вычерпали — запись пруда та же.
	var anchor: Vector2i = pond["cell"]
	World.set_fluid(anchor, 0)
	var again: Dictionary = Fishery.body_at(Vector2i(_bx + 9, _base + 1))
	ok("якорную клетку вычерпали — пруд тот же, рыба на месте", again == pond and Game.waters.size() == before + 1
			and int(again["cells"]) == 7 and Fishery.count(again) == 3, str(again))
	World.set_fluid(anchor, World.FLUID_MAX)
	Fishery.body_at(anchor)["fish"] = 4.0
	# Рост: в пустом — ничего, подкормленный — вдвое.
	var lone: Dictionary = {"cell": Vector2i(-5, -5), "wild": -1, "fish": 0.0, "cap": 8, "cells": 16, "fed": 0.0}
	var slow: Dictionary = {"cell": Vector2i(-6, -5), "wild": -1, "fish": 2.0, "cap": 8, "cells": 16, "fed": 0.0}
	var fed: Dictionary = {"cell": Vector2i(-7, -5), "wild": -1, "fish": 2.0, "cap": 8, "cells": 16, "fed": 999.0}
	Game.waters.append_array([lone, slow, fed])
	Fishery.tick(60.0)
	var g1: float = float(slow["fish"]) - 2.0
	var g2: float = float(fed["fish"]) - 2.0
	ok("пустой пруд не оживает сам (и запись о нём не хранится), подкормленный растёт вдвое быстрее",
			float(lone["fish"]) == 0.0 and not Game.waters.has(lone) and g1 > 0.3 and absf(g2 - g1 * 2.0) < 0.01,
			"%.2f и %.2f за минуту" % [g1, g2])
	for e in [slow, fed]:
		Game.waters.erase(e)


# ------------------------------------------------------------------ ГЕРОЙ

func _hero() -> void:
	var rod: WorkRod = _place("Rod", 5) as WorkRod
	await wait(0.3)
	rod._look()
	ok("удочка на берегу: вода справа внизу, запас пруда — в подсказке", rod.water == Vector2i(1, 1) and rod.fish_cap == 4
			and rod.fish_n == 4 and rod.logic_hint() == "[E] — закинуть удочку: рыбы 4 из 4", "%s «%s»" % [str(rod.water), rod.logic_hint()])
	# Настоящая клавиша E: цель — рабочее место, E закидывает.
	player.global_position = World.cell_to_world(Vector2i(_bx + 4, _row))
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(rod.global_position)
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	ok("E у свободной удочки закидывает её: поплавок на воде, герою сказано ждать", String(tg.get("kind", "")) == Player.ET_WORKPLACE
			and rod.cast == WorkRod.Cast.CAST and note_has("Удочка заброшена") and rod.logic_hint().begins_with("Жди"),
			"заброс %d «%s»" % [rod.cast, rod.logic_hint()])
	rod.interact(player)
	ok("E раньше поклёвки — леска смотана", rod.cast == WorkRod.Cast.IDLE and note_has("Рано!"))
	# Вовремя: клюёт — E — рыбка.
	Game.fish_in_scenario = true
	var f0: int = Profile.read_fish()
	rod.interact(player)
	rod._cast_t = 0.05
	var bite: bool = await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.BITE, 2.0)
	ok("клюёт: подсказка зовёт тянуть", bite and rod.logic_hint() == "[E] — клюёт! Тяни!", rod.logic_hint())
	rod.interact(player)
	ok("E, пока клюёт, — рыбка в кошельке, в пруду на одну меньше", rod.cast == WorkRod.Cast.IDLE and rod.fish_n == 3
			and Profile.read_fish() == f0 + 1 and note_has("Рыбка поймана"), "рыб %d, рыбок %d → %d" % [rod.fish_n, f0, Profile.read_fish()])
	Game.fish_in_scenario = false
	# Поздно: сорвалась.
	rod.interact(player)
	rod._cast_t = 0.05
	await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.BITE, 2.0)
	rod._cast_t = 0.1
	var lost: bool = await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.IDLE, 2.0)
	ok("не успел — сорвалась, рыба осталась в пруду", lost and rod.fish_n == 3 and note_has("Сорвалась"))
	# Отошёл — леска смотана.
	rod.interact(player)
	var home: Vector2 = player.global_position
	player.global_position = home + Vector2(float((Balance.ROD_HERO_CELLS + 4) * World.TILE), 0.0)
	var reeled: bool = await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.IDLE, 2.0)
	ok("отошёл от удочки — леска смотана", reeled)
	player.global_position = home
	player.vel = Vector2.ZERO
	# Рыбы меньше двух — не клюёт.
	rod.body()["fish"] = 1.6
	rod.interact(player)
	ok("рыбы меньше двух — не клюёт: последним надо размножиться", rod.cast == WorkRod.Cast.IDLE and note_has("Не клюёт")
			and rod.logic_hint().begins_with("Не клюёт: рыбы 1 из 4"), rod.logic_hint())
	rod.body()["fish"] = 4.0
	rod._look()
	aim(player.global_position + Vector2(0.0, -60.0))


# ------------------------------------------------------------------ РАБОТНИК

func _worker() -> void:
	var rod: WorkRod = _rod()
	ok("расколдованный котик остаётся рыбаком у удочки", Workers.try_hire(player, rod.global_position).contains("ловит рыбу")
			and rod.worker > 0)
	await wait(2.5)
	ok("без копилки рыбак ждёт и говорит почему", rod.state == Workplace.St.IDLE and rod.why == Workplace.Why.NO_CHEST
			and rod.status_line().contains("копилку"), rod.status_line())
	var pail: FishPail = _place("Pail", 3) as FishPail
	var went: bool = await wait_until(func() -> bool: return rod.state == Workplace.St.WORK, 4.0)
	ok("с копилкой рыбак закидывает удочку: ловит одну рыбу %.0f с при четырёх в пруду" % Fishery.worker_trip(4.0), went
			and is_equal_approx(rod._trip, Fishery.worker_trip(4.0) * Balance.PLAY_LIGHT / (Balance.DAY_LENGTH * (Balance.NIGHT_START - Balance.NIGHT_END))) and rod.trip_cells == Vector2i(1, 1), "%.1f с" % rod._trip)
	# Ускоряем ходку: середина — клюнуло, конец — рыбка в копилке.
	rod._timer = rod._trip * 0.51
	var hooked: bool = await wait_until(func() -> bool: return rod._carry == 1, 3.0)
	ok("клюнуло: рыба из запаса пруда у рыбака", hooked and rod.fish_n == 3, "рыб %d" % rod.fish_n)
	rod._timer = 0.1
	var stored: bool = await wait_until(func() -> bool: return pail.fish == 1, 3.0)
	ok("улов — в копилке, счёт за смену — 1", stored and rod.moved == 1 and rod.logic_hint().contains("за смену 1"),
			"в копилке %d, %s" % [pail.fish, rod.logic_hint()])
	# Последняя ходка дня пересекает границу сна. Уже пойманное не исчезает.
	var phase: float = Game.time_of_day
	rod._start_trip()
	rod._midway()
	var loadable: Dictionary = rod.save_state()
	Game.time_of_day = Balance.NIGHT_START + 0.01
	rod._process(0.01)
	rod._process(0.01)
	ok("перед сном улов оплачен ровно один раз", pail.fish == 2 and rod._carry == 0)
	Game.time_of_day = phase
	pail.fish = 1
	rod.load_state(loadable)
	rod._process(0.01)
	rod._process(0.01)
	ok("загрузка посреди ходки сохраняет ровно один улов", pail.fish == 2 and not rod.save_state().has("caught"))
	# Причины простоя.
	pail.fish = Balance.PAIL_CAP
	await wait_until(func() -> bool: return rod.state == Workplace.St.IDLE and rod.why == Workplace.Why.CHEST_FULL, 5.0)
	ok("копилка полна — рыбак ждёт и говорит почему", rod.why == Workplace.Why.CHEST_FULL and rod.status_line().contains("копилка полна"),
			rod.status_line())
	pail.fish = 0
	rod.body()["fish"] = 1.2
	await wait_until(func() -> bool: return rod.why == Workplace.Why.NOTHING, 5.0)
	ok("рыбы мало — рыбак ждёт, пока подрастёт", rod.why == Workplace.Why.NOTHING and rod.status_line().contains("рыбы мало"),
			rod.status_line())
	for x in range(_bx + 6, _bx + 10):
		for y in [_base, _base + 1]:
			World.set_fluid(Vector2i(x, y), 0)
	await wait_until(func() -> bool: return rod.why == Workplace.Why.NO_SOURCE, 6.0)
	ok("воду вычерпали — рыбак ждёт: рядом нет воды", rod.why == Workplace.Why.NO_SOURCE and rod.water == Vector2i.ZERO
			and rod.status_line().contains("нет воды"), rod.status_line())
	_dig_pond(6, 4)
	rod._look()
	rod.body()["fish"] = 4.0


# ------------------------------------------------------------------ ЛАПКАМИ

func _by_hand() -> void:
	if World.lakes.is_empty():
		ok("озёр в этом мире нет — ловить лапками негде", Fishery.catch_by_hand(player)["ok"] == false)
		return
	var l: Array = World.lakes[0]
	var home: Vector2 = player.global_position
	player.global_position = World.cell_to_world(Vector2i(int(l[0]) + int(l[1]) / 2, int(l[2])))
	var body: Dictionary = Fishery.wild(0)
	body["fish"] = 2.5
	var a: Dictionary = Fishery.catch_by_hand(player)
	var b: Dictionary = Fishery.catch_by_hand(player)
	ok("рыбка лапками — из запаса озера: поймал одну, последнюю озеро уже не отдаёт", bool(a["ok"])
			and Tr.shown(String(a["text"])).contains("рыбы 1 из %d" % Balance.FISH_LAKE_CAP) and not bool(b["ok"])
			and Tr.shown(String(b["text"])).contains("почти не осталось") and Fishery.count(body) == 1, "%s | %s" % [str(a), str(b)])
	player.global_position = home
	ok("вдали от озера лапками не поймать", Fishery.catch_by_hand(player)["ok"] == false
			and String(Fishery.catch_by_hand(player)["text"]) == "")
	body["fish"] = float(Balance.FISH_LAKE_CAP) * Balance.FISH_LAKE_START


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _net_and_save() -> void:
	var rod: WorkRod = _rod()
	rod.cast = WorkRod.Cast.BITE
	var twin: WorkRod = MachineBase.create("Rod") as WorkRod
	var used: int = twin.apply_net_state(rod.net_state())
	ok("запись сети удочки читается обратно: работник, заброс, запас, где вода", used == rod.net_state().size()
			and twin.worker == rod.worker and twin.cast == WorkRod.Cast.BITE and twin.fish_n == rod.fish_n
			and twin.fish_cap == rod.fish_cap and twin.water == rod.water, "прочитано %d из %d" % [used, rod.net_state().size()])
	rod.cast = WorkRod.Cast.IDLE
	rod.fish_n -= 1
	twin.apply_net_state(rod.net_state())
	ok("клиент видит всплеск, когда рыбу поймали", twin._splash_t > 0.0 and twin.cast == WorkRod.Cast.IDLE)
	rod.fish_n += 1
	twin.free()
	var left: WorkRod = MachineBase.create("Rod") as WorkRod
	left.water = Vector2i(-3, 4)
	var mirror: WorkRod = MachineBase.create("Rod") as WorkRod
	mirror.apply_net_state(left.net_state())
	ok("вода слева и глубоко доходит до клиента", mirror.water == Vector2i(-3, 4))
	left.free()
	mirror.free()
	var saved: Dictionary = Game.save_state()
	var back: Array = Fishery.clean(saved.get("waters", []))
	ok("рыба в озёрах и прудах пишется в сохранение мира", back.size() == Game.waters.size() and back.size() >= 1
			and String(saved.get("waters_key", "")) == Game.waters_key and Game.waters_key != ""
			and is_equal_approx(float(back[back.size() - 1]["fish"]), float(Game.waters[Game.waters.size() - 1]["fish"])),
			"записей %d" % back.size())
	ok("мусор в файле рыбу не ломает", Fishery.clean("нет").is_empty() and Fishery.clean([{"cell": 5}, "x"]).is_empty()
			and float(Fishery.clean([{"cell": Vector2i(1, 1), "fish": 99.0, "cap": 999}])[0]["fish"]) == float(Balance.FISH_POND_CAP))


# ------------------------------------------------------------------ ПОДСКАЗКИ

func _hints() -> void:
	var worst: Array[String] = []
	var probe: WorkRod = MachineBase.create("Rod") as WorkRod
	worst.append(probe.logic_hint())
	probe.water = Vector2i(1, 1)
	worst.append(probe.logic_hint())
	probe.fish_cap = Balance.FISH_POND_CAP
	worst.append(probe.logic_hint())
	ok("пустой пруд зовёт выпустить рыбок, а не ждать", probe.logic_hint().contains("выпустить двух рыбок"), probe.logic_hint())
	worst.append(tr("Рыбы нет. [E] — выпустить двух из копилки"))
	probe.fish_n = 1
	worst.append(probe.logic_hint())
	probe.fish_n = Balance.FISH_POND_CAP
	for c in [WorkRod.Cast.IDLE, WorkRod.Cast.CAST, WorkRod.Cast.BITE]:
		probe.cast = int(c)
		worst.append(probe.logic_hint())
	var longest: int = 0
	for i in Workers.NAMES.size():
		if Workers.NAMES[i].length() > Workers.NAMES[longest].length():
			longest = i
	probe.worker = longest + 1
	probe.moved = 9999
	probe.state = Workplace.St.IDLE
	for w in [Workplace.Why.NO_CHEST, Workplace.Why.CHEST_FULL, Workplace.Why.NO_SOURCE, Workplace.Why.NOTHING]:
		probe.why = int(w)
		worst.append(probe.logic_hint())
	probe.free()
	var cut: Array[String] = []
	for h in worst:
		var full: String = h + " · [X] — забрать"
		if UI.hud._fit_text(full, UI.FONT["body"], 584.0) != full:
			cut.append(full)
	ok("подсказки удочки (%d) влезают в плашку ПК целиком" % worst.size(), cut.is_empty(), " | ".join(cut))
	# Пустой пруд: E объясняет, откуда взять рыбу. Кошелёк общий на все сценарии прогона, а с двумя
	# рыбками в нём E выпустит их в пруд — поэтому на время проверки он пуст.
	var purse: int = Game.wallet()
	if purse > 0:
		Profile.spend_fish(purse, "", Game.fish_account())
	var rod: WorkRod = _rod()
	var kept: float = float(rod.body()["fish"])
	var hired: int = rod.worker
	rod.worker = 0
	rod.body()["fish"] = 0.4
	rod._look()
	rod.interact(player)
	ok("E у удочки над пустой водой говорит, как завести рыбу", rod.cast == WorkRod.Cast.IDLE and note_has(Tr.shown(WorkRod.STOCK_HOW)),
			"до проверки в кошельке было %d" % purse)
	if purse > 0:
		Profile.add_fish(purse, "", Game.fish_account())
	rod.body()["fish"] = kept
	rod.worker = hired
	rod._look()
	ok("описание удочки — в подсказке предмета", ItemNotes.about(IDs.I.WORK_ROD).contains("у воды"))


func _cleanup() -> void:
	for dx in [3, 5]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m != null and is_instance_valid(m):
			if m is Workplace:
				(m as Workplace).worker = 0
			if m is FishPail:
				(m as FishPail).fish = 0
			remove_machine(Vector2i(_bx + dx, _row))
	for x in range(_bx + 6, _bx + 10):
		for y in [_base, _base + 1]:
			World.set_fluid(Vector2i(x, y), 0)
	Game.workers_waiting.clear()
	Game.waters_key = ""
	Game.waters = []
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()

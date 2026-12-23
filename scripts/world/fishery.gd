class_name Fishery
extends RefCounted
## Хозяйство, этап 3 (docs/workers.md § 4): рыба в озере — живой запас. Она размножается
## сама, быстрее всего в наполовину полном озере, и не размножается в пустом: выловил всё —
## ждёшь долго, оставил расти — ловишь каждый день. Озеро общее для всех, кто у него рыбачит.
##
## Запас водоёма — в Game.waters (пишется в сохранение мира): дикое озеро мира (World.lakes)
## держит FISH_LAKE_CAP рыб, свой пруд — по рыбе на FISH_CELLS_PER клеток воды, не больше
## FISH_POND_CAP. Водоём мельче POND_MIN_CELLS клеток рыбу не держит. Считает хост.
##
## Закон роста — логистический: прирост за смену = FISH_GROWTH × рыб × (1 − рыб / предел).
## Рыбак берёт за день долю ROD_SHARE того, что есть, поэтому в озере на 12 рыб один рыбак
## держит запас на 8 и ловит 4 за смену, двое — те же 4 на двоих, а трое выбирают озеро до дна.

## Сколько клеток воды просматриваем, узнавая водоём (хватает на пруд с запасом).
const FILL_MAX: int = 160
## Сетка «моря»: водоём больше FILL_MAX клеток делится на участки такой ширины.
const SEA_GRID: int = 64
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## Ключ мира, для которого заселены озёра: новый мир (другой сид или край) — заселяем заново.
static func _key() -> String:
	return "%d:%s" % [World.world_seed, World.biome]


## Заселить дикие озёра нового мира (хост): в каждом — FISH_LAKE_START от предела. Лужа двора
## у Большого дерева (ADR-012, этап Д3а) заселена целиком: первую рыбку ловят в первую минуту.
static func ensure() -> void:
	if Game.waters_key == _key():
		return
	Game.waters_key = _key()
	Game.waters = []
	for i in World.lakes.size():
		var l: Array = World.lakes[i]
		var cap: int = lake_cap(i)
		var puddle: bool = is_puddle(i)
		Game.waters.append({"cell": Vector2i(int(l[0]) + int(l[1]) / 2, int(l[2])), "wild": i,
				"fish": float(cap) if puddle else float(cap) * Balance.FISH_LAKE_START, "cap": cap,
				"cells": int(l[1]) * int(l[3]) if puddle else FILL_MAX, "fed": 0.0, "owner": -1})


## Дикий водоём номер i в World.lakes — лужа двора, а не озеро: у её записи пятое поле — свой
## предел рыбы (HomeYard.pond_lake).
static func is_puddle(i: int) -> bool:
	return i >= 0 and i < World.lakes.size() and (World.lakes[i] as Array).size() > 4


## Сколько рыбы держит дикий водоём номер i: озеро — FISH_LAKE_CAP, лужа двора — свой предел.
static func lake_cap(i: int) -> int:
	if i < 0 or i >= World.lakes.size():
		return 0
	return int(World.lakes[i][4]) if is_puddle(i) else Balance.FISH_LAKE_CAP


## Записи из файла: только известные поля и разумные числа.
static func clean(v) -> Array:
	var out: Array = []
	if not (v is Array):
		return out
	for e in v:
		if not (e is Dictionary) or not (e.get("cell") is Vector2i) or out.size() >= 256:
			continue
		var cap: int = clampi(int(e.get("cap", 0)), 0, Balance.FISH_POND_CAP)
		# Рыбы бывает больше предела: пруд обмелел, а лишняя ещё не ушла (tick).
		# Хозяин своего пруда (owner_of): файл до хозяев прудов — пруд ничей.
		out.append({"cell": e["cell"], "wild": int(e.get("wild", -1)), "fish": clampf(float(e.get("fish", 0.0)), 0.0, float(Balance.FISH_POND_CAP)),
				"cap": cap, "cells": clampi(int(e.get("cells", 0)), 0, FILL_MAX), "fed": maxf(0.0, float(e.get("fed", 0.0))),
				"owner": maxi(-1, int(e.get("owner", -1)))})
		var pool = e.get("pool")
		if pool is Rect2i and (pool as Rect2i).has_area() and int(e.get("wild", -1)) >= 0:
			out[out.size() - 1]["pool"] = pool
	return out


## Где сейчас вода дикого озера i: его чаша или воронка, куда её сбросил атомный взрыв (поле
## "pool" записи, moved). [левый край, ширина, уровень воды, глубина].
static func place(i: int) -> Array:
	if Game.waters_key == _key():
		for e in Game.waters:
			if int(e["wild"]) == i and e.has("pool"):
				var pool: Rect2i = e["pool"]
				return [pool.position.x, pool.size.x, pool.position.y, pool.size.y]
	return World.lakes[i].slice(0, 4)


## Атомный взрыв перенёс воду водоёмов: была в клетках from, стала в клетках to (снизу вверх).
## Рыба и хозяин остаются при ней — иначе водоём на дне воронки был бы новым и пустым.
static func moved(from: Dictionary[Vector2i, int], to: Array[Vector2i]) -> void:
	ensure()
	if to.is_empty():
		return
	var pool := Rect2i(to[0], Vector2i.ONE)
	for c: Vector2i in to:
		pool = pool.merge(Rect2i(c, Vector2i.ONE))
	for e in Game.waters:
		var i: int = int(e["wild"])
		if i < 0:
			if from.has(e["cell"]):
				e["cell"] = to[0]
			continue
		var zones: Array[Rect2i] = _zones(i)
		if zones.is_empty():
			continue
		for c: Vector2i in from:
			if zones[0].has_point(c) or zones[1].has_point(c):
				e["pool"] = pool
				e["cell"] = to[0]
				if is_instance_valid(World.water_life):
					World.water_life.follow(i, to)
				break


## Где вода считается озером i: его чаша (с запасом в клетку по краям и ко дну) и, если взрыв
## сбросил воду ниже, — новое место (place).
static func _zones(i: int) -> Array[Rect2i]:
	if i < 0 or i >= World.lakes.size():
		return []
	var l: Array = World.lakes[i]
	var now: Array = place(i)
	return [Rect2i(int(l[0]) - 1, int(l[2]) - 1, int(l[1]) + 2, int(l[3]) + 4),
			Rect2i(int(now[0]), int(now[2]), int(now[1]), int(now[3]))]


## Дикое озеро, в котором (или у берега которого, не дальше margin клеток) стоит клетка c: его
## номер в World.lakes или −1.
static func lake_index(c: Vector2i, margin: int = 0) -> int:
	for i in World.lakes.size():
		for zone: Rect2i in _zones(i):
			if zone.grow(margin).has_point(c):
				return i
	return -1


## Запись дикого озера номер i ({} — такого нет).
static func wild(i: int) -> Dictionary:
	ensure()
	if i < 0:
		return {}
	for e in Game.waters:
		if int(e["wild"]) == i:
			return e
	return {}


## Водоём клетки c (хост): запись Game.waters с обновлёнными «клеток воды» и пределом рыбы.
## {} — в клетке не вода. Нового водоёма ещё нет в списке — заводится пустым: свой пруд
## заселяют мальками.
static func body_at(c: Vector2i) -> Dictionary:
	ensure()
	# Счёт на бумаге (AwayFarm): вода в это время не течёт и ведром её не носят — водоём клетки
	# помнится на весь счёт. Рыбак спрашивает о нём по нескольку раз на рыбку, а каждый вопрос —
	# заливка до FILL_MAX клеток.
	if Game.on_paper and paper_bodies.has(c):
		return paper_bodies[c]
	var found: Dictionary = _body_at(c)
	if Game.on_paper:
		paper_bodies[c] = found
	return found


static var paper_bodies: Dictionary = {}


static func _body_at(c: Vector2i) -> Dictionary:
	if World.get_tile_v(c) != IDs.T.WATER:
		return {}
	# Заливка по соседям: клетки водоёма, не больше FILL_MAX.
	var seen: Dictionary = {c: true}
	var queue: Array[Vector2i] = [c]
	var head: int = 0
	while head < queue.size() and queue.size() < FILL_MAX:
		var at: Vector2i = queue[head]
		head += 1
		for d in DIRS:
			var n: Vector2i = at + d
			if seen.has(n) or World.get_tile_v(n) != IDs.T.WATER:
				continue
			seen[n] = true
			queue.append(n)
			if queue.size() >= FILL_MAX:
				break
	# Клетки считаем по объёму воды, а не по мокрым клеткам: тонкая плёнка на широком дне —
	# не пруд (иначе два ведра, разлитые по восьми клеткам, давали бы место четырём рыбам).
	var sea_size: bool = queue.size() >= FILL_MAX
	var volume: int = 0
	for q in queue:
		volume += World.fluid_level(q)
	var cells: int = FILL_MAX if sea_size else int(volume / World.FLUID_MAX)
	var found: Dictionary = {}
	# Дикое озеро: любая клетка заливки в его чаше.
	for e in Game.waters:
		if int(e["wild"]) < 0:
			continue
		var zones: Array[Rect2i] = _zones(int(e["wild"]))
		if zones.is_empty():
			continue
		# Воду озера перенёс взрыв (moved): озеро — та вода, где его якорь. Лужица, что откололась
		# рядом в воронке, — не озеро: по её двум клеткам предел рыбы стал бы нулём, и запас пропал.
		if e.has("pool") and World.get_tile_v(e["cell"]) == IDs.T.WATER:
			if seen.has(e["cell"]):
				found = e
				break
			continue
		for q in queue:
			if zones[0].has_point(q) or zones[1].has_point(q):
				found = e
				break
		if not found.is_empty():
			break
	if found.is_empty():
		# «Море» (воды больше, чем просматриваем) делится на участки: якорь — узел сетки.
		var sea: bool = sea_size
		var anchor: Vector2i = Vector2i(int(c.x / SEA_GRID) * SEA_GRID, 0) if sea else c
		for e in Game.waters:
			if int(e["wild"]) >= 0:
				continue
			if (sea and e["cell"] == anchor) or (not sea and seen.has(e["cell"])):
				found = e
				break
		if found.is_empty() and not sea:
			# Якорную клетку вычерпали — тот же пруд, якорь переезжает.
			for e in Game.waters:
				if int(e["wild"]) >= 0 or World.get_tile_v(e["cell"]) == IDs.T.WATER:
					continue
				for d in DIRS:
					if seen.has(Vector2i(e["cell"]) + d) or seen.has(Vector2i(e["cell"]) + d * 2):
						found = e
						break
				if not found.is_empty():
					break
		if found.is_empty():
			found = {"cell": anchor, "wild": -1, "fish": 0.0, "cap": 0, "cells": 0, "fed": 0.0, "owner": -1}
			Game.waters.append(found)
		if not sea:
			found["cell"] = c if not seen.has(found["cell"]) else found["cell"]
	var cap: int = _cap_of(int(found["wild"]), cells, sea_size)
	# В чаше озера откололась лужица (у берега копали, вода стекла в ямку): рыба осталась в озере, а
	# лужица — просто лужица. Прежде запас всего озера обрезался по её пределу — нулю, и навсегда:
	# в пустой воде расти нечему (сохранение ребёнка, 23.12.2026: две удочки у мёртвого озера).
	if int(found["wild"]) >= 0 and cap <= 0:
		return {"cell": c, "wild": -1, "fish": 0.0, "cap": 0, "cells": cells, "fed": 0.0, "owner": -1}
	found["cells"] = cells
	found["cap"] = cap
	return found


## Предел рыбы водоёма из cells клеток воды: wild — номер дикого водоёма (−1 — свой пруд), sea —
## «море». Лужа двора мельче POND_MIN_CELLS, но рыбу держит — свою, пока в ней есть вода.
static func _cap_of(wild: int, cells: int, sea: bool) -> int:
	if is_puddle(wild):
		return lake_cap(wild) if cells > 0 else 0
	return capacity(cells, wild >= 0 or sea)


## Сколько рыбы держит водоём из cells клеток воды: дикое озеро и море — FISH_LAKE_CAP,
## свой пруд — по рыбе на FISH_CELLS_PER клеток, не больше FISH_POND_CAP; мелкий — нисколько.
static func capacity(cells: int, wild_water: bool) -> int:
	if cells < Balance.POND_MIN_CELLS:
		return 0
	if wild_water:
		return Balance.FISH_LAKE_CAP
	return mini(Balance.FISH_POND_CAP, int(cells / Balance.FISH_CELLS_PER))


## Сколько рыб видно в водоёме (целых).
static func count(body: Dictionary) -> int:
	if body.is_empty():
		return 0
	# Пруд обмелел — лишняя рыба вот-вот уйдёт (tick): она уже не в счёт.
	var n: int = int(floor(float(body.get("fish", 0.0)) + 0.001))
	return mini(n, int(body.get("cap", n)))


## Клюёт ли: рыбы не меньше FISH_MIN (последних не поймать — им надо размножиться).
static func bites(body: Dictionary) -> bool:
	return not body.is_empty() and int(body.get("cap", 1)) > 0 and float(body["fish"]) >= Balance.FISH_MIN


## Выловить одну рыбу (хост). false — не клюёт.
static func take(body: Dictionary) -> bool:
	if not bites(body):
		return false
	body["fish"] = float(body["fish"]) - 1.0
	return true


# ------------------------------------------------------------------ ХОЗЯИН ПРУДА

## Свой пруд — постройка хозяина (docs/workers.md § 4): хозяин — тот, кто выпустил мальков в
## пустой пруд, то есть оживил его. В сети удочки хозяина и его друзей могут ловить в нём
## независимо от присутствия хозяина (NetLapse.pond_locked). Пруд
## опустел — запись уходит (tick), и хозяином станет тот, кто оживит его снова. Дикие озёра,
## «море» и лужа двора — ничьи. Пруды из файла до хозяев прудов ничьи, пока не опустеют.

## Хозяин своего пруда body (−1 — ничей).
static func owner_of(body: Dictionary) -> int:
	if body.is_empty() or int(body.get("wild", -1)) >= 0:
		return -1
	return int(body.get("owner", -1))


## Герой uid выпустил мальков в пустой пруд body (хост): пруд — его. Ожил он раньше — хозяин
## прежний: мальки в чужой пруд — подарок, а не покупка.
static func claim(body: Dictionary, uid: int) -> void:
	if body.is_empty() or int(body.get("wild", -1)) >= 0 or uid <= 0 or owner_of(body) > 0:
		return
	body["owner"] = uid


## Хозяева своих прудов, где рыба есть: uid → true (NetLapse.sweep: хозяйство давно ушедшего).
static func owners() -> Dictionary:
	var out: Dictionary = {}
	for e in Game.waters:
		var uid: int = owner_of(e)
		if uid > 0:
			out[uid] = true
	return out


## Хозяйство хозяина uid стало общим (NetLapse.release): его пруды — ничьи. Сколько их было.
static func release_owner(uid: int) -> int:
	var n: int = 0
	for e in Game.waters:
		if uid > 0 and owner_of(e) == uid:
			e["owner"] = -1
			n += 1
	return n


## Выпустить n рыб в водоём (мальки). Возвращает, сколько поместилось.
static func add(body: Dictionary, n: int) -> int:
	if body.is_empty():
		return 0
	var room: int = maxi(0, int(floor(float(body["cap"]) - float(body["fish"]))))
	var put: int = clampi(n, 0, room)
	body["fish"] = float(body["fish"]) + float(put)
	return put


## Прирост рыбы за dt секунд при запасе fish и пределе cap (логистический закон).
static func growth(fish: float, cap: int, dt: float) -> float:
	if cap <= 0 or fish <= 0.0:
		return 0.0
	return Balance.FISH_GROWTH * fish * (1.0 - fish / float(cap)) * dt / Balance.DAY_LENGTH


## Рост рыбы во всех водоёмах (хост, раз в секунду-другую). Подкормленный пруд растёт вдвое.
static func tick(dt: float) -> void:
	ensure()
	for i in range(Game.waters.size() - 1, -1, -1):
		var e: Dictionary = Game.waters[i]
		# Пустой пруд или лужа записи не стоят: понадобится — заведётся заново.
		if int(e["wild"]) < 0 and float(e["fish"]) <= 0.0:
			Game.waters.remove_at(i)
			continue
		var cap: int = int(e["cap"])
		if int(e["wild"]) >= 0:
			# Старые сохранения: озеру записан предел отколовшейся лужицы.
			if cap <= 0:
				cap = lake_cap(int(e["wild"]))
				e["cap"] = cap
			# Дикое озеро не умирает: выловили всех — приплывут новые, а дальше размножатся сами.
			if cap > 0 and float(e["fish"]) < 1.0:
				e["fish"] = float(e["fish"]) + Balance.FISH_COME * dt / Balance.DAY_LENGTH
		# Пруд обмелел (копали рядом, вычерпали) — лишняя рыба уходит не разом: успей долить воды.
		if float(e["fish"]) > float(cap):
			e["fish"] = maxf(float(cap), float(e["fish"]) - float(Balance.FISH_POND_CAP) * dt / Balance.DAY_LENGTH)
			continue
		if cap <= 0:
			continue
		var k: float = Balance.POND_FEED_K if float(e["fed"]) > 0.0 else 1.0
		e["fed"] = maxf(0.0, float(e["fed"]) - dt)
		e["fish"] = minf(float(cap), float(e["fish"]) + growth(float(e["fish"]), cap, dt) * k)


## Сколько секунд рыбак ловит одну рыбу при запасе fish: за световой день — доля ROD_SHARE
## того, что есть.
static func worker_trip(fish: float) -> float:
	var day: float = Balance.DAY_LENGTH * (Balance.NIGHT_START - Balance.NIGHT_END)
	return clampf(day / maxf(0.01, Balance.ROD_SHARE * fish), float(Balance.ROD_TRIP[0]), float(Balance.ROD_TRIP[1]))


## Через сколько секунд клюнет у героя: чем больше рыбы, тем скорее (k — случай 0…1).
static func bite_time(fish: float, k: float) -> float:
	var base: float = clampf(Balance.ROD_BITE_K / maxf(1.0, fish), float(Balance.ROD_BITE[0]), float(Balance.ROD_BITE[1]))
	return base * lerpf(0.7, 1.3, clampf(k, 0.0, 1.0))


## Запас, на котором держится озеро, если на нём n рыбаков (равновесие закона роста и лова).
static func balance_stock(cap: int, n: int) -> float:
	return maxf(0.0, float(cap) * (1.0 - Balance.ROD_SHARE * float(n) / Balance.FISH_GROWTH))


## Сколько рыбок за смену ловят n рыбаков в водоёме с пределом cap, когда запас установился. Меньше
## FISH_MIN не клюёт — тогда ловят ровно прирост у этого порога. Те же формулы — в economy_audit.py.
static func shift_catch(cap: int, n: int) -> float:
	if cap <= 0 or n <= 0:
		return 0.0
	var stock: float = balance_stock(cap, n)
	if stock < Balance.FISH_MIN:
		return maxf(0.0, Balance.FISH_GROWTH * Balance.FISH_MIN * (1.0 - Balance.FISH_MIN / float(cap)))
	return Balance.ROD_SHARE * float(n) * stock


## Сколько вёдер воды долить в свой пруд с пределом cap, чтобы рыбак приносил хозяину хотя бы рыбку
## за смену сверх зарплаты (0 — хватает). Пруд в шесть клеток держит три рыбы: улов — рыбка за смену,
## и её же берёт рыбак. Двор у такого пруда в нуле всегда, а журнал показывал зелёный огонёк.
static func buckets_short(cap: int) -> int:
	var need: int = cap
	while need < Balance.FISH_POND_CAP and shift_catch(need, 1) < float(Balance.WORKER_PAY) + 0.999:
		need += 1
	return (need - cap) * Balance.FISH_CELLS_PER


## Лишний ли последний из n рыбаков одного водоёма: улов с ним вырос меньше, чем его зарплата.
static func spare_fisher(cap: int, n: int) -> bool:
	return n > 1 and shift_catch(cap, n) - shift_catch(cap, n - 1) < float(Balance.WORKER_PAY)


## «рыбы 8 из 12».
static func stock_text(fish: int, cap: int) -> String:
	return Tr.s("рыбы %d из %d") % [fish, cap]


## То же для Tr.pack: переведёт тот, кому строку покажут.
static func stock_word(fish: int, cap: int) -> String:
	return Tr.pack("рыбы %d из %d", [fish, cap])


## Герой hero поймал рыбку или рачка лапками в диком озере рядом (хост): она из того же
## запаса. Итог: {"ok": поймал ли, "text": что сказать}.
static func catch_by_hand(hero) -> Dictionary:
	if hero == null or not is_instance_valid(hero):
		return {"ok": false, "text": ""}
	var li: int = lake_index(World.world_to_cell(hero.global_position), 3)
	var body: Dictionary = wild(li)
	if body.is_empty():
		return {"ok": false, "text": ""}
	var puddle: bool = is_puddle(li)
	if not take(body):
		if puddle:
			return {"ok": false, "text": PUDDLE_WAIT}
		return {"ok": false, "text": "Рыбы в озере почти не осталось — дай ей подрасти."}   # i18n: таблица — ключ, переводит показ
	Game.give_fish(hero, 1, "", 0, "catch")
	return {"ok": true, "text": left_pack(count(body), int(body["cap"]), puddle)}


## Лужа двора (ADR-012, этап Д3а): последние две рыбки ловить нельзя — им надо подрасти.
const PUDDLE_WAIT: String = "Последняя рыбка в луже ещё маленькая — пусть подрастёт. Загляни попозже!"   # i18n: таблица — ключ, переводит показ


## «В озере осталось: рыбы 8 из 12.» (у лужи двора — «В луже осталось…») — Tr.pack: рыбку
## лапами ловит и герой клиента (InvOp.FISH), строку переведёт он сам.
static func left_pack(fish: int, cap: int, puddle: bool = false) -> String:
	if puddle:
		return Tr.pack("В луже осталось: %s.", [stock_word(fish, cap)])
	return Tr.pack("В озере осталось: %s.", [stock_word(fish, cap)])

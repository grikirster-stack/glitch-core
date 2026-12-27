class_name SchemeAdvice
extends RefCounted
## Какая схема пригодится сейчас (docs/logic.md, «Схемы хозяйства»). Тетрадь длинная, и ребёнок не
## угадает, что двору поможет страница 12: в 18 дневниках игры (23.12.2026) нет ни одного огонька, хотя
## стояли три удочки, копилки и ящик заказа. Советник смотрит на постройки героя и называет страницу и
## причину: рыбы мало — «Пруд дышит», копилку обокрали — «Копилка под замком».
##
## Советы видны в тетради («Сейчас пригодится», SchemeBook) и одной строкой в ленте (tick). Схема уже
## стоит — совета нет. Ничего не считает за хоста: клиент смотрит на то, что ему прислали.

## Столько советов показывает тетрадь: больше — снова длинный список.
const MAX_PICKS: int = 3
## Датчик охраны или пульт ближе стольких клеток — место уже под присмотром.
const NEAR: int = 10
## Глубже стольких клеток от поверхности заводному шахтёру есть что копать.
const DEEP: int = 25
## Столько камня для груза стоит поручить котику: одна установка приносит 34–39 (сценарий clockwork_mine).
const CARGO_STONE: int = 30
## Сундук с заказанным товаром не дальше стольких клеток от ящика: есть что возить.
const HAUL_NEAR: int = 24
## Лента: как часто смотреть на двор, сколько совет должен продержаться, пауза между советами и
## сколько молчать в начале игры, с.
const LOOK_EVERY: float = 5.0
const HOLD: float = 20.0
const GAP: float = 300.0
const QUIET_START: float = 60.0
## Страницы, которые советуют, — ключи SchemeBook.PAGES (на язык игрока — GhostPlan.title_shown).
const POND: String = "Пруд дышит"   # i18n: нет
const LOCK: String = "Копилка под замком"   # i18n: нет
const FULL: String = "Копилка полна"   # i18n: нет
const ORDER: String = "Заказ зовёт"   # i18n: нет
const HAUL: String = "Заводной подвоз"   # i18n: нет
const BAKE: String = "Заводная пекарня"   # i18n: нет
const RACE: String = "Соперник впереди"   # i18n: нет
const MINER: String = "Заводной шахтёр"   # i18n: нет
const CALL: String = "Шахтёр зовёт"   # i18n: нет
const FEED: String = "Червь сыт"   # i18n: нет
const BURN: String = "Горелка на ночь"   # i18n: нет
const NIGHT: String = "Ночная смена"   # i18n: нет
const ANSWER: String = "Отзовись!"   # i18n: нет
const C_TIP: Color = Color(1.0, 0.86, 0.45)

## Сценарий включает строку в ленте сам: чужие проверки ленты её не ждут.
static var in_scenario: bool = false
## Страницы, о которых уже сказано в ленте за этот запуск.
static var told: Dictionary = {}
static var _look_t: float = 0.0
static var _hold_t: float = 0.0
static var _gap_t: float = QUIET_START
static var _title: String = ""


## Советы герою hero, важные первыми: {title, page, why, cell, loud}. title — ключ страницы, why —
## готовая строка на языке игрока, cell — постройка, к которой схему стоит пристроить (−1, −1 — нет),
## loud — сказать и в ленте.
static func picks(hero) -> Array:
	var out: Array = []
	if hero == null or not is_instance_valid(hero) or Game.creative or Game.editing or Game.in_mission():
		return out
	var yard: Dictionary = _yard(hero)
	_pond(out, yard)
	_lock(out, yard, hero)
	_full(out, yard)
	_order(out, yard, hero)
	_bake(out, yard, hero)
	_race(out, yard, hero)
	_call(out, yard, hero)
	_feed(out, yard)
	_burn(out, yard, hero)
	_miner(out, yard, hero)
	_night(out, yard)
	_answer(out, yard, hero)
	return out.slice(0, MAX_PICKS)


## Свои постройки, на которые смотрят советы: вид → список.
static func _yard(hero) -> Dictionary:
	var out: Dictionary = {}
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or not (m is MachineBase):
			continue
		var kind: String = String((m as MachineBase).kind)
		if kind in ["Rod", "Pail", "OrderBox", "Bench", "Stall", "WormBurrow"]:
			# Ничья копилка — «своя» каждому: это чужой двор на карте, а не хозяйство героя.
			if int(m.get("owner_uid")) < 0 or not m.mine(hero):
				continue
		elif not (kind in ["Clockwork", "Accumulator", "Burner", "Oven", "SignalLamp"]):
			continue
		if not out.has(kind):
			out[kind] = []
		(out[kind] as Array).append(m)
	return out


static func _add(out: Array, title: String, why: String, cell: Vector2i, loud: bool = true) -> void:
	var page: int = page_of(title)
	if page >= 0 and open_to_build(SchemeBook.PAGES[page]):
		out.append({"title": title, "page": page, "why": why, "cell": cell, "loud": loud})


## Номер встроенной страницы по названию (−1 — такой нет).
static func page_of(title: String) -> int:
	for i in SchemeBook.PAGES.size():
		if String(SchemeBook.PAGES[i]["title"]) == title:
			return i
	return -1


## Можно ли собрать схему: блок под закрытым чертежом советовать рано.
static func open_to_build(s: Dictionary) -> bool:
	for id in SchemeBook.need_of(s):
		if Game.blueprint_name(int(id)) != "" and not Game.has_blueprint(int(id)):
			return false
	return true


## Стоит ли вплотную к клетке c датчик режима mode.
static func _sensed(c: Vector2i, mode: int) -> bool:
	for d in BeamSensor.SIDES:
		var m = World.machines.get(c + d)
		if m is BeamSensor and (m as BeamSensor).dir == mode:
			return true
	return false


## Рыбы осталась треть: рыбаки выбирают пруд быстрее, чем он растёт. Условие — как у подсказки самой
## удочки: одному рыбаку в здоровом пруду схема ничего не даёт (ADR-0036), и её не советуют.
static func _pond(out: Array, yard: Dictionary) -> void:
	for m in yard.get("Rod", []):
		var rod: WorkRod = m
		if rod.advice() != "":
			_add(out, POND, Tr.s("Рыбы в пруду мало: %d из %d. Пусть подрастёт.") % [rod.fish_n, rod.fish_cap], rod.cell)
			return


## Из копилки таскают рыбок, а замка нет.
static func _lock(out: Array, yard: Dictionary, hero) -> void:
	var pails: Array = yard.get("Pail", [])
	if pails.is_empty():
		return
	var worst: FishPail = null
	for m in pails:
		var pail: FishPail = m
		if _guarded(pail):
			continue
		if worst == null or pail.robbed > worst.robbed or (pail.robbed == worst.robbed and pail.fish > worst.fish):
			worst = pail
	if worst == null:
		return
	var led: Dictionary = Farm.ledger_of(hero)
	var lost: int = maxi(worst.robbed, maxi(Farm.led_losses(led, "now"), Farm.led_losses(led, "was")))
	if lost > 0:
		_add(out, LOCK, Tr.s("Из копилки унесли рыбок: %d. Замок отдаст меньше.") % lost, worst.cell)


## Копилка под лучом или рядом датчик охраны — своя схема у неё уже есть.
static func _guarded(pail: FishPail) -> bool:
	if pail.locked:
		return true
	for dy in range(-NEAR, NEAR + 1):
		for dx in range(-NEAR, NEAR + 1):
			var m = World.machines.get(pail.cell + Vector2i(dx, dy))
			if m is BeamSensor and (m as BeamSensor).dir in [2, BeamSensor.MODE_STRANGER]:
				return true
	return false


static func _full(out: Array, yard: Dictionary) -> void:
	for m in yard.get("Pail", []):
		var pail: FishPail = m
		if pail.sense_full() and not _sensed(pail.cell, BeamSensor.MODE_BOX):
			_add(out, FULL, Tr.s("Копилка полна: новый улов класть некуда."), pail.cell)
			return


## Заказ не набран: верстак делает заказанное — зовём к нему работника; товар лежит в сундуке рядом, а
## носильщика у ящика нет — вещи возит заводной котик. В мире ребёнка 24.12.2026 тетрадь советовала котика
## трём ящикам с яблоками и вишней, у каждого — свой носильщик.
static func _order(out: Array, yard: Dictionary, hero) -> void:
	for m in yard.get("OrderBox", []):
		var box: OrderBox = m
		if not box.sense_low() or _sensed(box.cell, BeamSensor.MODE_LOW):
			continue
		var benches: Array = yard.get("Bench", [])
		if not benches.is_empty() and _asks(box, func(id: int) -> bool: return not WorkBench.recipe_for(id, hero).is_empty()):
			_add(out, ORDER, Tr.s("Заказ не набран. Луч позовёт работника к верстаку."), (benches[0] as Workplace).cell)
			return
		if box.carrier.worker <= 0 and _asks(box, func(id: int) -> bool: return _stocked(box, id, hero)):
			_add(out, HAUL, Tr.s("Заказ не набран. Пусть вещи возит заводной котик."), box.cell)
			return


## Заказаны пироги, печка своя, а пульта заводного котика рядом нет — плоды в неё носит сам хозяин.
## Готовые пироги лежат в сундуке — их дело возить, а не печь (HAUL).
static func _bake(out: Array, yard: Dictionary, hero) -> void:
	var pies: Callable = func(id: int) -> bool:
		return id in [IDs.I.PIE, IDs.I.APPLE_PIE]
	var asked: bool = false
	for m in yard.get("OrderBox", []):
		var box: OrderBox = m
		if box.sense_low() and _asks(box, func(id: int) -> bool: return pies.call(id) and not _stocked(box, id, hero)):
			asked = true
			break
	if not asked:
		return
	for m in yard.get("Oven", []):
		var oven: Oven = m
		if not GhostPlan.own(oven, hero):
			continue
		var served: bool = false
		for c in yard.get("Clockwork", []):
			var d: Vector2i = ((c as ClockworkConsole).cell - oven.cell).abs()
			served = served or maxi(d.x, d.y) <= NEAR
		if not served:
			_add(out, BAKE, Tr.s("Пироги не набраны. Плоды в печку отнесёт заводной котик."), oven.cell)
			return


## Есть ли в ящике ненабранная строка хозяина, для которой верно fits(id вещи).
static func _asks(box: OrderBox, fits: Callable) -> bool:
	for k in OrderBox.ROWS:
		if box.own_row(k) and box.have(box.want_id[k]) < box.want_n[k] and fits.call(box.want_id[k]):
			return true
	return false


## Лежит ли вещь id в своём сундуке недалеко от ящика box.
static func _stocked(box: OrderBox, id: int, hero) -> bool:
	for c: Vector2i in World.machines:
		var src := World.machines[c] as Chest
		if src == null or not is_instance_valid(src) or src.owner_uid < 0 or not src.calls_to(hero):
			continue
		if maxi(absi(c.x - box.cell.x), absi(c.y - box.cell.y)) <= HAUL_NEAR and Voyage._in_box(src, id) > 0:
			return true
	return false


static func _race(out: Array, yard: Dictionary, hero) -> void:
	var stalls: Array = yard.get("Stall", [])
	var uid: int = WormPets.uid_of(hero)
	if stalls.is_empty() or not Game.fair.takes_part(uid) or not Game.fair.behind(uid):
		return
	for m in World.machines.values():
		if m is BeamSensor and (m as BeamSensor).dir == BeamSensor.MODE_RACE and (m as BeamSensor).placed_by == uid:
			return
	_add(out, RACE, Tr.s("Ты отстаёшь на ярмарке. Луч позовёт продавца сразу."), (stalls[0] as Stall).cell)


## Свой заводной шахтёр докопал и стоит, а датчика у его сундука нет: герой об этом не узнает.
static func _call(out: Array, yard: Dictionary, hero) -> void:
	var uid: int = WormPets.uid_of(hero)
	for m in yard.get("Clockwork", []):
		var pult: ClockworkConsole = m
		if (pult.placed_by > 0 and pult.placed_by != uid) or not pult.ore_waits():
			continue
		var box: Chest = pult.supply()
		if box.kind == "Chest" and not _sensed(box.cell, BeamSensor.MODE_BOX):
			_add(out, CALL, Tr.s("Заводной котик докопал: забери руду. Датчик позовёт сам."), box.cell)
			return


## Свой червь спит голодный, а раздатчика у его кормушки нет.
static func _feed(out: Array, yard: Dictionary) -> void:
	for m in yard.get("WormBurrow", []):
		var home: WormBurrow = m
		if not home.has_worm or home.state != WormBurrow.St.SLEEP or home.why != WormBurrow.Why.HUNGRY:
			continue
		var bowl: WormFeeder = home.linked_feeder()
		if bowl == null or _served(bowl.cell):
			continue
		_add(out, FEED, Tr.s("Червь спит голодный. Лакомства даст раздатчик."), bowl.cell)
		return


## Есть ли у клетки c раздатчик: его сундук пуст — это забота хозяина, а не новой схемы.
static func _served(c: Vector2i) -> bool:
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			if World.machines.get(c + Vector2i(dx, dy)) is Dispenser:
				return true
	return false


## Своя горелка днём под небом жжёт топливо, а луч её никому не нужен.
static func _burn(out: Array, yard: Dictionary, hero) -> void:
	if Game.is_night():
		return
	for m in yard.get("Burner", []):
		var b: Burner = m
		if b.burning() and GhostPlan.own(b, hero) and Ember.sky_over(b.cell) and _shines_idle(b):
			_add(out, BURN, Tr.s("Горелка жжёт топливо и днём. Луч огонька включит её на ночь."), b.cell)
			return


## Луч горелки никуда не ведёт: на первой же преграде нет ни постройки, ни двери.
static func _shines_idle(b: Burner) -> bool:
	var at: Vector2i = b.cell
	for _k in Balance.BEAM_LEN:
		at += Beams.DIR[b.dir & 7]
		if not World.in_bounds(at.x, at.y):
			return true
		if World.machines.has(at) or World.get_tile(at.x, at.y) == IDs.T.LIGHT_DOOR \
				or World.get_tile(at.x, at.y) == IDs.T.LIGHT_DOOR_OPEN:
			return false
		if World.is_solid_cell(at):
			return true
	return true


## Герой глубоко под землёй, а пульта рядом нет.
static func _miner(out: Array, yard: Dictionary, hero) -> void:
	var at: Vector2i = World.world_to_cell(hero.global_position)
	if at.x < 0 or at.x >= World.surface.size() or at.y - World.surface[at.x] < DEEP:
		return
	for m in yard.get("Clockwork", []):
		var d: Vector2i = ((m as MachineBase).cell - at).abs()
		if maxi(d.x, d.y) <= NEAR * 2:
			return
	var stone: int = Game.voyage.cargo_to_dig(IDs.I.STONE) if Game.voyage != null else 0
	_add(out, MINER, Tr.s("На груз не хватает камня: %d. Котик накопает его сам.") % stone if stone >= CARGO_STONE
			else Tr.s("Ты глубоко: тут много руды, и котик накопает её сам."), Vector2i(-1, -1))


## Верстак с работником ночью стоит. Совет тихий: ночная смена — на любителя.
static func _night(out: Array, yard: Dictionary) -> void:
	for m in yard.get("Bench", []):
		var bench: Workplace = m
		if bench.worker <= 0:
			continue
		for a in yard.get("Accumulator", []):
			var d: Vector2i = ((a as MachineBase).cell - bench.cell).abs()
			if maxi(d.x, d.y) <= NEAR:
				return
		_add(out, NIGHT, Tr.s("Ночью верстак стоит. Накопленное солнце его разбудит."), bench.cell, false)
		return


## Снизу стучат, и у героя стоит своя цветная лампа, а позвать ею он не пробовал. Лампа между двух пианино —
## схема уже стоит и ждёт вечера. Совет тихий: это история, а не дело двора, и карточка «Сейчас» о ней не
## говорит.
static func _answer(out: Array, yard: Dictionary, hero) -> void:
	if not Game.knock.lamp_waits():
		return
	var uid: int = WormPets.uid_of(hero)
	var mine: bool = false
	for m in yard.get("SignalLamp", []):
		var lamp: SignalLamp = m
		if lamp.placed_by > 0 and lamp.placed_by != uid:
			continue
		if World.machines.get(lamp.cell + Vector2i.LEFT) is MeowPiano \
				and World.machines.get(lamp.cell + Vector2i.RIGHT) is MeowPiano:
			return
		mine = true
	if mine:
		_add(out, ANSWER, Tr.s("Снизу слышат стук. А видят ли они свет? Мигни лампой!"), Vector2i(-1, -1), false)


# ------------------------------------------------------------------ ЛЕНТА

## Совет продержался — одна строка в ленте: что не так, какая схема поможет и где она. О каждой
## странице — раз за запуск, между советами — не меньше GAP.
static func tick(delta: float) -> void:
	_gap_t = maxf(0.0, _gap_t - delta)
	_look_t -= delta
	if _look_t > 0.0:
		return
	var step: float = LOOK_EVERY - _look_t
	_look_t = LOOK_EVERY
	if _gap_t > 0.0 or (Game.scenario_mode and not in_scenario) or UI.blocking() or GhostPlan.any():
		return
	var found: Dictionary = {}
	for e in picks(Game.player):
		if bool(e["loud"]) and not told.has(String(e["title"])):
			found = e
			break
	if found.is_empty() or String(found["title"]) != _title:
		_title = String(found.get("title", ""))
		_hold_t = 0.0
		return
	_hold_t += step
	if _hold_t < HOLD:
		return
	told[_title] = true
	_gap_t = GAP
	_hold_t = 0.0
	Game.notify(tip_line(found), C_TIP)


## Строка ленты для совета e.
static func tip_line(e: Dictionary) -> String:
	var where: String = Tr.s("Журнал → «Тетрадь схем»") if UI.touch_on else Tr.s("тетрадь схем, [N]")
	return "%s %s" % [String(e["why"]), Tr.s("Поможет схема «%s»: %s") % [GhostPlan.title_shown(String(e["title"])), where]]


## Новая игра: сказанное забыто.
static func reset() -> void:
	told.clear()
	_title = ""
	_look_t = 0.0
	_hold_t = 0.0
	_gap_t = QUIET_START

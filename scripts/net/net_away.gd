class_name NetAway
extends RefCounted
## Пока тебя не было — в сетевом мире (docs/adr/0018-farmilka-calls.md, § 3, этап С1;
## docs/come-back.md, «В сетевом мире»).
##
## Мир на сервере идёт и без тебя: пока в нём кто-то есть — как обычно, пока никого — стоит и
## при первом входе доходит по часам (ServerKeeper.wake, Away). Вошедшему сервер говорит, что
## за это время сделало ЕГО хозяйство и кто заходил, — карточкой «С возвращением!», той же, что
## в одиночной игре (PauseMenu.show_away).
##
## Считается разницей. Игрок выходит — в запись его героя (Net.parked, раздел players
## сохранения) кладётся отметка: что лежало в его сундуках и копилках, сколько рейсов сделали
## его черви. Вернулся — сравниваем с тем, что есть. В итог попадает и работа при других
## игроках, и смены «на бумаге», а второго счёта хозяйства нет.
##
## Отсутствие ничего не стоит: копилку ушедшего тени не трогают (FishPail.can_be_robbed), его
## ящик запроса дикие черви не грызут (WormRaids). Срок работы хозяйства задаёт запас,
## который хозяин оставил: рыбки в копилке, лакомства в кормушке, место в сундуках.
##
## Строки собирает хост и шлёт вошедшему готовыми (CoopEv.AWAY): на языке хоста — как и всё,
## что постройки говорят своему хозяину.

## Видов вещей в отметке, не больше (самые многочисленные): запись героя не должна расти.
const ITEMS_MAX: int = 64
## Зовов в карточке: остальные покажет колокольчик.
const CALLS_SHOWN: int = 2
## Ников в строке «Заходили».
const GUESTS_SHOWN: int = 4

## Мир только что дошёл по часам (ServerKeeper.wake, загрузка мира сервером): итог Away.apply —
## его увидит первый вошедший, один раз. Никто с хозяйством не вошёл за WOKE_KEEP секунд —
## новость устарела: следующему о ней не говорим.
static var woke: Dictionary = {}
static var woke_at: int = 0
const WOKE_KEEP: int = 120


## Мир дошёл по часам: запомнить итог для первого вошедшего.
static func note_woke(got: Dictionary) -> void:
	woke = got.duplicate(true)
	woke_at = Away.now()


## Что есть у хозяйств всех игроков сейчас — одним проходом по постройкам мира:
## {uid: {"items": {предмет: число} в его сундуках и ящиках заказа и запроса, "fish": рыбок в
## копилках, "trips": {"x,y" норы: рейсов её червя}, "farm": есть ли у него хозяйство — копилка,
## нора или рабочее место}}.
static func holdings_all() -> Dictionary:
	var out: Dictionary = {}
	var seen: Dictionary = {}
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or seen.has(m.get_instance_id()):
			continue
		seen[m.get_instance_id()] = true
		var owner = m.get("owner_uid")
		if owner == null or int(owner) <= 0:
			continue
		var uid: int = int(owner)
		if not out.has(uid):
			out[uid] = blank()
		var have: Dictionary = out[uid]
		if m is Chest:
			var items: Dictionary = have["items"]
			for s in (m as Chest).slots:
				if not s.is_empty():
					items[int(s.id)] = int(items.get(int(s.id), 0)) + int(s.count)
		elif m is FishPail:
			have["fish"] = int(have["fish"]) + (m as FishPail).fish
			have["farm"] = true
		elif m is WormBurrow:
			var b: WormBurrow = m
			have["farm"] = true
			if b.has_worm:
				have["trips"]["%d,%d" % [b.cell.x, b.cell.y]] = b.trips
		elif m is Workplace:
			have["farm"] = true
	return out


static func blank() -> Dictionary:
	return {"items": {}, "fish": 0, "trips": {}, "farm": false}


## То же для одного игрока.
static func holdings(uid: int) -> Dictionary:
	return holdings_all().get(uid, blank())


## Отметка ухода игрока uid — в запись его героя под ключом "away". all — итог holdings_all,
## если он уже посчитан (сохранение мира отмечает всех, кто в игре, одним проходом). Пусто —
## у игрока ничего нет: отмечать нечего, и карточки по возвращении не будет.
static func mark(uid: int, all: Dictionary = {}) -> Dictionary:
	if uid == 0:
		return {}
	var have: Dictionary = (all if not all.is_empty() else holdings_all()).get(uid, blank())
	var items: Dictionary = have["items"]
	if items.is_empty() and int(have["fish"]) == 0 and not bool(have["farm"]):
		return {}
	if items.size() > ITEMS_MAX:
		var top: Dictionary = {}
		for id in Away._sorted(items).slice(0, ITEMS_MAX):
			top[id] = items[id]
		items = top
	return {"at": Away.now(), "day": Game.day_number, "items": items, "fish": int(have["fish"]), "trips": have["trips"]}


## Отметка из файла или из записи героя: только известные поля и разумные числа ({} — нет).
static func clean(v) -> Dictionary:
	if not (v is Dictionary) or int((v as Dictionary).get("at", 0)) <= 0:
		return {}
	var out: Dictionary = {"at": int(v["at"]), "day": maxi(1, int(v.get("day", 1))), "items": {}, "fish": 0, "trips": {}}
	out["fish"] = clampi(int(v.get("fish", 0)), 0, 99999)
	var items = v.get("items", {})
	if items is Dictionary:
		for id in items:
			if DB.item_defs.has(int(id)) and (out["items"] as Dictionary).size() < ITEMS_MAX:
				out["items"][int(id)] = clampi(int(items[id]), 0, 999999)
	var trips = v.get("trips", {})
	if trips is Dictionary:
		for key in trips:
			if (out["trips"] as Dictionary).size() < 16:
				out["trips"][String(key)] = clampi(int(trips[key]), 0, 999999)
	return out


## «5 мин», «3 ч», «2 дн» — сколько игрока не было (без точки: её ставит фраза).
static func span_text(seconds: float) -> String:
	if seconds < 3600.0:
		return Tr.s("%d мин") % maxi(1, int(seconds / 60.0))
	if seconds < 86400.0:
		return Tr.s("%d ч") % int(seconds / 3600.0)
	return Tr.s("%d дн") % int(seconds / 86400.0)


## Строки карточки вернувшемуся герою hero по отметке его ухода was: [[текст, значок], …],
## первая — приветствие. Пусто — показывать нечего: отметки нет, уходил меньше чем на
## Balance.AWAY_MIN или за это время ничего не случилось.
static func rows(hero, was: Dictionary) -> Array:
	var world: Dictionary = woke if absi(Away.now() - woke_at) <= WOKE_KEEP else {}
	woke = {}
	was = clean(was)
	if hero == null or not is_instance_valid(hero):
		return []
	var uid: int = WormPets.uid_of(hero)
	# Его не было дольше срока — хозяйство стало общим (NetLapse, этап С2): карточка об этом.
	var gone: Dictionary = NetLapse.take_note(uid)
	if not gone.is_empty():
		return lapse_rows(uid, gone, int(was.get("at", 0)))
	if was.is_empty():
		return []
	var away: float = float(Away.now() - int(was["at"]))
	if away < Balance.AWAY_MIN:
		return []
	var have: Dictionary = holdings(uid)
	var out: Array = [[Tr.s("С возвращением! Тебя не было %s.") % span_text(away), IDs.I.NONE]]
	# Что прибавилось в его сундуках и ящиках.
	var goods: Dictionary = {}
	for id in have["items"]:
		var more: int = int(have["items"][id]) - int((was["items"] as Dictionary).get(id, 0))
		if more > 0:
			goods[id] = more
	if not goods.is_empty():
		out.append([Tr.s("В сундуках прибавилось: %s.") % Away._listed(goods), Away._top(goods)])
	# Рейсы его червей.
	var trips: int = 0
	var busy: Array = []
	for key in have["trips"]:
		var done: int = int(have["trips"][key]) - int((was["trips"] as Dictionary).get(key, 0))
		if done > 0:
			trips += done
			busy.append(key)
	if trips > 0:
		var who: String = _worm_name(String(busy[0])) if busy.size() == 1 else ""
		out.append([(Tr.s("%s сходил в рейсы: %d.") % [who, trips]) if who != "" else Tr.s("Черви сходили в рейсы: %d.") % trips,
				IDs.I.WORM_BURROW])
	# Копилки: сколько оставил и сколько есть — зарплата, улов рыбаков и выручка продавца вместе.
	if int(have["fish"]) != int(was["fish"]):
		out.append([Tr.s("В копилках было рыбок: %d, стало: %d.") % [int(was["fish"]), int(have["fish"])], IDs.I.FISH_PAIL])
	# Кто зовёт: первые строки «?» его доски; остальных покажет колокольчик.
	var calls: Array = FarmBoard.build(hero).get("calls", [])
	for c in calls.slice(0, CALLS_SHOWN):
		out.append([Tr.s("Зовёт %s — %s.") % [String(c["name"]), String(c["text"])], int(c["icon"])])
	if calls.size() > CALLS_SHOWN:
		out.append([Tr.s("И ещё зовут: %d — колокольчик покажет, кто и где.") % (calls.size() - CALLS_SHOWN), IDs.I.NONE])
	# Мир спал и дошёл по часам: что выросло — первому вошедшему.
	out.append_array(Away.world_lines(world))
	# Кто заходил, пока его не было.
	var guests: Array = visitors(int(was["day"]), Chronicle.clean_text(Chronicle.nick_of(hero), Chronicle.NICK_MAX))
	if not guests.is_empty():
		out.append([Tr.s("Заходили: %s.") % Chronicle.names(guests, GUESTS_SHOWN), IDs.I.NONE])
	if out.size() == 1:
		return []
	return out.slice(0, Away.ROWS_MAX + 1)


## Карточка хозяину uid, чьё хозяйство стало общим, пока его не было (gone — запись
## NetLapse.freed, left — когда он ушёл по отметке ухода; 0 — отметки нет). Что прибавилось в
## сундуках, тут не считаем: сундуки уже не его.
static func lapse_rows(uid: int, gone: Dictionary, left: int = 0) -> Array:
	var since: int = left if left > 0 else int(gone.get("seen", 0))
	var out: Array = [[Tr.s("С возвращением! Тебя не было %s.") % span_text(float(Away.now() - since)), IDs.I.NONE]
			if since > 0 else [Tr.s("С возвращением!"), IDs.I.NONE]]
	out.append([Tr.s("Тебя не было больше %d дней — твоё хозяйство стало общим: его могли разобрать другие котики.")
			% Balance.FARM_LAPSE_DAYS, IDs.I.CHEST])
	out.append([Tr.s("Герой и рюкзак — на месте. Построишь новое — оно снова будет твоим."), IDs.I.NONE])
	var cats: int = Workers.waiting_of(uid).size()
	if cats > 0:
		out.append([Tr.s("Котики-работники тебя ждут: поставь рабочее место — придут. Их: %d.") % cats, IDs.I.WORK_BASKET])
	return out


## Имя червя из норы по ключу "x,y" ("" — норы уже нет).
static func _worm_name(key: String) -> String:
	var parts: PackedStringArray = key.split(",")
	if parts.size() != 2:
		return ""
	var b: WormBurrow = World.machines.get(Vector2i(int(parts[0]), int(parts[1]))) as WormBurrow
	return b.worm_name() if b != null and is_instance_valid(b) and b.has_worm else ""


## Кто играл в мире со смены day (по хронике мира), кроме самого игрока me.
static func visitors(day: int, me: String) -> Array:
	var out: Array = []
	for rec in Chronicle.list:
		if not (rec is Dictionary) or int((rec as Dictionary).get("b", 0)) < day:
			continue
		for nick in (rec as Dictionary).get("who", []):
			if String(nick) != me and not out.has(String(nick)):
				out.append(String(nick))
	return out

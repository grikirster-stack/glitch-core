class_name YardFeast
extends RefCounted
## Праздник двора (docs/workers.md § 3): трата рыбок, которая не кончается. Лавка, навыки, ателье и учёба
## работников покупаются один раз, а развитый двор приносит втрое больше лап героя (docs/economy.md,
## «Двор целиком») — и рыбки снова лежат. Праздник покупают строкой доски хозяйства раз в смену: над
## двором салют, работники радуются. С каждым праздником ракет больше.
##
## Силы, очков ярмарки и рыбок он не даёт: иначе богатый двор обгонял бы соседей кошельком.

## Команда доски (InvOp.NEURON): клетка в ней не смотрится, как у учёбы (Workplace.ACT_TEACH).
const ACT_FEAST: int = 0xF2
## Ракет в первом празднике; с каждым следующим — на одну больше, до SHOTS_MAX.
const SHOTS_MIN: int = 5
const SHOTS_MAX: int = 15
const SHOT_GAP: float = 0.45
const COLOR: Color = Color(1.0, 0.86, 0.45)
## Сколько раз за игру напомнить о празднике (раз в день, пока не было ни одного).
const TIPS: int = 3


## Сколько рыбок должно лежать в копилках: на праздник и на рассвет каждому работнику.
static func need(uid: int) -> int:
	return Balance.YARD_FEAST_PRICE + Workers.wages(uid)


## Сколько ракет в празднике номер n.
static func shots(n: int) -> int:
	return clampi(SHOTS_MIN - 1 + n, SHOTS_MIN, SHOTS_MAX)


## Сколько праздников было у хозяйства uid и был ли сегодняшний (знает хост: у клиента — 0 и false).
static func held(uid: int) -> int:
	return int((Game.farm[uid] as Dictionary).get("feasts", 0)) if Game.farm.has(uid) else 0


static func today(uid: int) -> bool:
	return Game.farm.has(uid) and int((Game.farm[uid] as Dictionary).get("feast_day", -1)) == Game.day_number


## Позвать ли на праздник: учёба важнее, поэтому сначала — первая звезда хоть у одного работника.
static func ripe(places: Array) -> bool:
	return places.any(func(m) -> bool: return (m as Workplace).worker > 0 and (m as Workplace).skill > 0)


## Устроить праздник двора героя p (хост). Плата — из всех копилок, рыбки на рассвет остаются.
## Итог {"ok", "text"}: строка — ключ или Tr.pack, переведёт тот, кто прочтёт.
static func hold(p) -> Dictionary:
	var res: Dictionary = {"ok": false, "text": ""}
	if not Net.is_authority() or p == null or not is_instance_valid(p):
		return res
	var mine: Array = Workers.places().filter(func(m) -> bool:
		return (m as Workplace).worker > 0 and (m as Workplace).is_owner(p))
	if mine.is_empty():
		return res
	var uid: int = (mine[0] as Workplace).owner_uid
	if today(uid):
		res["text"] = "Праздник сегодня уже был. Следующий — на рассвете."   # i18n: таблица — ключ, переводит показ
		return res
	var have: int = FishPail.treasury(uid)
	if have < need(uid) or not FishPail.pay_all(uid, Balance.YARD_FEAST_PRICE):
		res["text"] = Tr.pack("На праздник мало рыбок: в копилках %d, а нужно %d — вместе с зарплатой на рассвете.", [have, need(uid)])
		return res
	var st: Dictionary = Farm.state(uid)
	st["feasts"] = mini(int(st.get("feasts", 0)) + 1, 9999)
	st["feast_day"] = Game.day_number
	_salute(mine, shots(int(st["feasts"])))
	PlayDiary.act(p, "feast", 0)
	res["ok"] = true
	res["text"] = Tr.pack("Праздник двора! Над крышами салют, котики поют. Праздников уже: %d.", [int(st["feasts"])])
	_tell_others(p)
	return res


## Ракеты по одной над рабочими местами по кругу; с каждой котики радуются. Ведёт их копилка: снимут
## её посреди праздника — салют кончится.
static func _salute(mine: Array, count: int) -> void:
	var pails: Array = FishPail.of_owner((mine[0] as Workplace).owner_uid)
	if pails.is_empty():
		return
	var run: Tween = (pails[0] as FishPail).create_tween()
	for shot in count:
		run.tween_callback(_shot.bind(mine, shot))
		run.tween_interval(SHOT_GAP)


static func _shot(mine: Array, shot: int) -> void:
	var alive: Array = mine.filter(func(m) -> bool: return is_instance_valid(m) and not (m as Workplace).is_queued_for_deletion())
	if alive.is_empty():
		return
	var here: Workplace = alive[shot % alive.size()]
	Game.firework(World.cell_to_world(here.cell), (Game.day_number * 7 + shot * 5) & 0xFF, 0.9 + 0.04 * float(shot % 5))
	if shot % 3 == 0:
		for i in alive.size():
			(alive[i] as Workplace).cheer(i)


## Остальным в мире — чей это салют.
static func _tell_others(p) -> void:
	var nick: String = String(p.get("nick")) if p.get("nick") != null else ""
	if nick == "":
		return
	for h in Game.players:
		if h != null and is_instance_valid(h) and h != p and h.has_method("tell") and not bool(h.get("server_ghost")):
			h.tell(Tr.pack("Праздник двора у котика %s — смотри, салют!", [nick]), COLOR)


## Рассвет: учёные работники есть, в копилках с запасом, а праздника ещё не было — сказать о нём (хост).
static func tip(w: Workplace, hero: Node2D) -> void:
	var said: int = int(hero.get_meta("feast_tips", 0))
	if said >= TIPS or int(hero.get_meta("feast_tip_day", -1)) == Game.day_number or held(w.owner_uid) > 0:
		return
	var have: int = FishPail.treasury(w.owner_uid)
	if have < Balance.YARD_FEAST_PRICE + Workers.wages(w.owner_uid) * 3:
		return
	hero.set_meta("feast_tips", said + 1)
	hero.set_meta("feast_tip_day", Game.day_number)
	hero.tell(Tr.pack("В копилках накопилось рыбок: %d. Устрой праздник двора — журнал, вкладка «Хозяйство».", [have]), COLOR)


## Строка доски хозяйства: {} — рано или рыбок мало; кнопка — раз в смену; сегодня уже был — строка об
## этом (у клиента о прошедшем празднике скажет ответ хоста).
static func board_row(places: Array) -> Dictionary:
	if places.is_empty() or not ripe(places):
		return {}
	var uid: int = (places[0] as Workplace).owner_uid
	if today(uid):
		return FarmBoard._row(-1, Tr.s("Праздник двора"), Tr.s("сегодня уже был, следующий — на рассвете · всего: %d") % held(uid),
				FarmBoard.Mark.INFO)
	if FishPail.treasury(uid) < need(uid):
		return {}
	var row: Dictionary = FarmBoard._row(-1, Tr.s("Устроить праздник двора"), Tr.s("%d %s из копилок · салют над двором, раз в день")
			% [Balance.YARD_FEAST_PRICE, Tr.n(Balance.YARD_FEAST_PRICE, ["рыбка", "рыбки", "рыбок"])], FarmBoard.Mark.INFO)
	row["action"] = {"feast": 1}
	return row

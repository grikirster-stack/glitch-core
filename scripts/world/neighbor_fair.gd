extends RefCounted

## Участник известен соседям по номеру двора. Ни uid, ни содержимое кошелька
## не уходят в таблицу. Менять хозяйство и закрывать смены может только хост.
enum Act { JOIN = 1, LEAVE, FOCUS, INVITE, ACCEPT, PEACE, TRADE }
enum Phase { FREE, SENT, OFFER, READY, PLAY }
enum Result { NONE, WON, LOST, DRAW, PEACE }
const LANES := ["fish", "stall", "mail", "pay"]
const WINDOW := 3
const MAX_POINTS := 60
const ANGLER := 1
const MERCHANT := 2
const MAX_YARDS := 64
const Barter = preload("res://scripts/world/yard_truce.gd")

var _yards: Dictionary = {}  # номер → двор, включая соседей
var _members: Dictionary = {}  # uid → номер, только на хосте
var _next_id: int = 3
var _day: int = -1
var _traded: Dictionary = {}
var _invited: Dictionary = {}
var _dirty: bool = false
var _remote: Dictionary = {}
var _stock: float = 8.0
var _apples: int = 1
var _shipment: int = 0


func available() -> bool:
	return not Game.creative and not Game.in_mission() and not Game.on_paper and not Game.rivalry_available()


static func _yard(id: int, nick: String, focus: int = 0) -> Dictionary:
	return {"id": id, "nick": nick.left(16), "focus": focus, "next": focus, "ready": false,
			"last_focus": 3, "cash": [0, 0, 0, 0], "history": [], "phase": Phase.FREE, "target": 0,
			"rounds": 0, "wins": 0, "losses": 0, "result": Result.NONE, "flags": 0}


## Прибыль, по шесть рыбок выручки на направление. Специализацию
## выбирают до начала смены. Очки и флажки не попадают в казну.
static func points(cash: Array, focus: int) -> int:
	var net: int = -int(cash[3])
	for lane in 3:
		net += mini(6, int(cash[lane]))
	if net <= 0:
		return 0
	return 3 * net + (6 if int(cash[focus]) >= 3 else 0)


func record(uid: int, lane: String, amount: int) -> void:
	if amount <= 0 or not _members.has(uid) or not Net.is_authority() or not available():
		return
	var i: int = LANES.find(lane)
	if i < 0:
		return
	var cash: Array = _yards[_members[uid]]["cash"]
	cash[i] = mini(9999, int(cash[i]) + amount)
	_dirty = true


func _join(hero, uid: int) -> void:
	if _members.is_empty():
		_yards[ANGLER] = _yard(ANGLER, "")
		_yards[MERCHANT] = _yard(MERCHANT, "", 1)
		_stock = 8.0
		_apples = 1
		_shipment = 0
		_day = Game.day_number
	_members[uid] = _next_id
	_yards[_next_id] = _yard(_next_id, String(hero.nick))
	_next_id += 1


func depart(hero) -> void:
	var uid: int = WormPets.uid_of(hero)
	if not _members.has(uid):
		return
	var id: int = _members[uid]
	_end_pair(_yards[id], Result.PEACE)
	_yards.erase(id)
	_members.erase(uid)
	if _members.is_empty():
		_yards.clear()
	if Net.is_host() and int(hero.net_role) == 1:
		Net.send(NetCodec.Msg.FAIR, NetCodec.encode_fair({"id": 0}), int(hero.peer_id))
	_dirty = true
	publish()


static func _finish(y: Dictionary, result: int) -> void:
	y["result"] = result
	if result == Result.WON:
		y["flags"] = mini(9999, int(y["flags"]) + 1)
	y["phase"] = Phase.FREE
	y["target"] = 0


func _end_pair(y: Dictionary, result: int) -> void:
	var target: int = y["target"]
	if target > MERCHANT and _yards.has(target):
		var other: Dictionary = _yards[target]
		if int(other["target"]) == int(y["id"]):
			var opposite: int = Result.LOST if result == Result.WON else Result.WON if result == Result.LOST else result
			_finish(other, opposite)
	if target != 0:
		_finish(y, result)


static func _offer(y: Dictionary, target: int, phase: int) -> void:
	y["phase"] = phase
	y["target"] = target
	y["rounds"] = 0
	y["wins"] = 0
	y["losses"] = 0
	y["result"] = Result.NONE


func command(hero, act: int, target: int = 0) -> Dictionary:
	var denied := {"ok": false, "text": Tr.word("Ярмарка изменилась. Загляни в журнал."), "chest": null}
	if not Net.is_authority() or not available() or not is_instance_valid(hero) or hero.dead or hero.server_ghost:
		return denied
	var uid: int = WormPets.uid_of(hero)
	var id: int = _members.get(uid, 0)
	if act == Act.JOIN:
		if id != 0 or _yards.size() >= MAX_YARDS:
			return denied
		_join(hero, uid)
	elif id == 0:
		return denied
	else:
		var y: Dictionary = _yards[id]
		var phase: int = y["phase"]
		match act:
			Act.LEAVE:
				depart(hero)
			Act.FOCUS:
				if target < 0 or target >= 3 or target == int(y["next"]):
					return denied
				y["next"] = target
			Act.TRADE:
				if phase >= Phase.READY or _traded.has(uid):
					return denied
				var booth := Barter.new()
				booth.enrolled = true
				if not booth.trade(hero.inv):
					return {"ok": false, "text": Tr.word("Нужны две пшеницы и место для яблока."), "chest": null}
				_traded[uid] = true
			Act.INVITE:
				if phase != Phase.FREE or target == id or not _yards.has(target) or _invited.has(uid):
					return denied
				var other: Dictionary = _yards[target]
				if int(other["phase"]) != Phase.FREE:
					return denied
				_invited[uid] = true
				# Бот согласен сразу. Игрок ещё раз подтверждает начало вражды.
				if target <= MERCHANT:
					_offer(y, target, Phase.OFFER)
				else:
					_offer(y, target, Phase.SENT)
					_offer(other, id, Phase.OFFER)
					_notify(target, Tr.word("Тебя вызывают на ярмарке! Ответь в журнале хозяйства до рассвета."))
			Act.ACCEPT:
				if phase != Phase.OFFER or int(y["target"]) != target or not _yards.has(target):
					return denied
				if target > MERCHANT:
					var other: Dictionary = _yards[target]
					if int(other["phase"]) != Phase.SENT or int(other["target"]) != id:
						return denied
					other["phase"] = Phase.READY
					_notify(target, Tr.word("Вызов принят! Первая смена вражды начнётся на рассвете."))
				y["phase"] = Phase.READY
			Act.PEACE:
				if phase == Phase.FREE or int(y["target"]) != target:
					return denied
				_end_pair(y, Result.PEACE)
			_:
				return denied
	_dirty = true
	publish()
	return {"ok": true, "text": "", "chest": null}


func _notify(id: int, message: String) -> void:
	for hero in Game.players:
		if is_instance_valid(hero) and int(_members.get(WormPets.uid_of(hero), 0)) == id:
			hero.tell(message, Color(1.0, 0.84, 0.46))


## Модель соседних дворов за полную смену. Снежок растит запас в пруду
## на 12 рыб, кормит его яблоками своего сада. Ириска делит урожай
## между прилавком и посылкой, которую оплатят через смену.
func _neighbors(day: int) -> void:
	var fishing: Dictionary = _yards[ANGLER]
	var fed: bool = _stock < 8.5 and _apples > 0
	if fed:
		_apples -= 1
	if day % 3 == 0:
		_apples = mini(2, _apples + 1)
	var caught: int = 0
	var left: float = Balance.DAY_LENGTH * (Balance.NIGHT_START - Balance.NIGHT_END)
	var trip: float = Fishery.worker_trip(_stock)
	for tick in int(Balance.DAY_LENGTH / 2.0):
		_stock += Fishery.growth(_stock, 12, 2.0) * (Balance.POND_FEED_K if fed else 1.0)
		if left > 0.0:
			trip -= 2.0
			if trip <= 0.0 and _stock >= 2.0:
				caught += 1
				_stock -= 1.0
				trip = Fishery.worker_trip(_stock)
			left -= 2.0
	fishing["cash"] = [caught, 0, 0, Balance.WORKER_PAY]
	var shop: Dictionary = _yards[MERCHANT]
	var harvest: int = 5 + day % 3
	var sent: int = 2 if day % 2 == 0 else 0
	var sold: int = 0
	for order in Farm.PLANS[1]:
		if harvest - sent < int(order):
			break
		harvest -= int(order)
		sold += int(order)
	shop["cash"] = [0, sold, _shipment, 2 * Balance.WORKER_PAY]
	_shipment = Mail.payout(sent, 1.5) if sent > 0 else 0
	shop["next"] = 2 if _shipment > 0 else 1


## Только в личном споре при равных очках работают встречные ставки.
## Значение 3 — ставка не выполнена, в том числе при нулевой прибыли.
static func compare(ours: int, theirs: int, focus: int, rival: int) -> int:
	if ours != theirs:
		return signi(ours - theirs)
	if ours == 0 or focus == rival or focus == 3 or rival == 3:
		return 0
	return 1 if (focus + 1) % 3 == rival else -1


func _round(y: Dictionary) -> void:
	var other: Dictionary = _yards[y["target"]]
	var ours: int = y["history"].back()
	var theirs: int = other["history"].back()
	var human: bool = int(other["id"]) > MERCHANT
	y["rounds"] += 1
	var result: int = compare(ours, theirs, y["last_focus"], other["last_focus"])
	if result > 0:
		y["wins"] += 1
	elif result < 0:
		y["losses"] += 1
	if human:
		other["rounds"] = y["rounds"]
		other["wins"] = y["losses"]
		other["losses"] = y["wins"]
	_round_note(y, ours, theirs)
	if human:
		_round_note(other, theirs, ours)
	if int(y["rounds"]) >= WINDOW or maxi(y["wins"], y["losses"]) >= 2:
		var diff: int = int(y["wins"]) - int(y["losses"])
		_end_pair(y, Result.WON if diff > 0 else Result.LOST if diff < 0 else Result.DRAW)


func _round_note(y: Dictionary, ours: int, theirs: int) -> void:
	_notify(y["id"], Tr.pack("Вражда · очки %d–%d · победы %d–%d. Выбери дело на завтра в журнале.",
			[ours, theirs, y["wins"], y["losses"]]))


func dawn(day: int, skipped: bool = false) -> void:
	if not Net.is_authority() or Game.on_paper or day <= _day:
		return
	_traded.clear()
	_invited.clear()
	var complete: bool = not skipped and day == _day + 1 and available()
	_day = day
	if _members.is_empty():
		return
	if complete and _yards[ANGLER]["ready"]:
		_neighbors(day)
	for y in _yards.values():
		if complete and y["ready"]:
			var history: Array = y["history"]
			var score: int = points(y["cash"], y["focus"])
			history.append(score)
			y["last_focus"] = y["focus"] if score > 0 and int(y["cash"][y["focus"]]) >= 3 else 3
			if history.size() > WINDOW:
				history.pop_front()
		y["ready"] = available()
		y["cash"] = [0, 0, 0, 0]
		y["focus"] = y["next"]
	# Результат сравнивается только после закрытия обеих книг.
	var played := {}
	for id in _members.values():
		var y: Dictionary = _yards[id]
		var target: int = y["target"]
		if target == 0 or (target > MERCHANT and id > target):
			continue
		match int(y["phase"]):
			Phase.SENT, Phase.OFFER:
				_end_pair(y, Result.PEACE)
			Phase.READY:
				y["phase"] = Phase.PLAY
				if target > MERCHANT:
					_yards[target]["phase"] = Phase.PLAY
			Phase.PLAY:
				if complete and not y["history"].is_empty() and not _yards[target]["history"].is_empty():
					played[id] = true
					played[target] = true
					_round(y)
	for id in _members.values():
		var y: Dictionary = _yards[id]
		if complete and not played.has(id) and not y["history"].is_empty():
			_notify(id, Tr.pack("Ярмарка · за смену %d очк. Итоги и вызовы в журнале хозяйства.", [y["history"].back()]))
	_dirty = true
	publish()


## Соседям видны только очки закрытых смен. Свои поступления видны сразу.
func view(hero) -> Dictionary:
	if Net.is_client():
		return _remote
	var uid: int = WormPets.uid_of(hero)
	if not _members.has(uid):
		return {}
	var id: int = _members[uid]
	var me: Dictionary = _yards[id].duplicate(true)
	me["traded"] = _traded.has(uid)
	me["invited"] = _invited.has(uid)
	var rows: Array = []
	for y in _yards.values():
		rows.append({"id": y["id"], "nick": y["nick"], "history": y["history"].duplicate(),
				"last_focus": y["last_focus"], "busy": int(y["phase"]) != Phase.FREE})
	me["rows"] = rows
	return me


func publish() -> void:
	if not _dirty or not Net.is_host():
		return
	_dirty = false
	for hero in Game.players:
		if is_instance_valid(hero) and int(hero.net_role) == 1 and _members.has(WormPets.uid_of(hero)):
			Net.send(NetCodec.Msg.FAIR, NetCodec.encode_fair(view(hero)), int(hero.peer_id))


static func _numbers(raw: Variant, n: int, limit: int) -> bool:
	if not raw is Array or raw.size() > n:
		return false
	for value in raw:
		if not value is int or value < 0 or value > limit:
			return false
	return true


static func _valid(y: Variant) -> bool:
	if not y is Dictionary or not y.get("nick") is String or y["nick"].length() > 16:
		return false
	if not y.get("id") is int or y["id"] <= 0 or not _numbers(y.get("history"), WINDOW, MAX_POINTS):
		return false
	if not y.get("ready") is bool or not _numbers(y.get("cash"), 4, 9999) or y["cash"].size() != 4:
		return false
	var limits := {"last_focus": 3, "focus": 2, "next": 2, "phase": Phase.PLAY, "target": 0xffffffff,
			"rounds": WINDOW, "wins": 2, "losses": 2, "result": Result.PEACE, "flags": 9999}
	for key in limits:
		if not y.get(key) is int or y[key] < 0 or y[key] > limits[key]:
			return false
	return true


func apply_view(data: Dictionary) -> void:
	if data.get("id") == 0:
		_remote.clear()
		return
	if not _valid(data) or not data.get("rows") is Array or data["rows"].size() > MAX_YARDS:
		return
	if not data.get("invited") is bool or not data.get("traded") is bool:
		return
	for row in data["rows"]:
		if not row is Dictionary or not row.get("id") is int or not row.get("nick") is String \
				or not row.get("last_focus") is int or row["last_focus"] < 0 or row["last_focus"] > 3 \
				or not row.get("busy") is bool or not _numbers(row.get("history"), WINDOW, MAX_POINTS):
			return
	_remote = data


## Одиночный мир хранит смену и ресурсы обоих соседей. Сетевой турнир
## живёт только в сеансе. Выход не обновляет лимит обмена в том же дне.
func save_state() -> Dictionary:
	if Net.is_online() or (_members.is_empty() and _traded.is_empty() and _invited.is_empty()):
		return {}
	var data := {"traded": not _traded.is_empty(), "invited": not _invited.is_empty(), "day": _day}
	if not _members.is_empty():
		data["yards"] = _yards.values().duplicate(true)
		data["stock"] = _stock
		data["apples"] = _apples
		data["shipment"] = _shipment
	return data


func restore(raw: Variant) -> void:
	if Net.is_online() or not raw is Dictionary or raw.get("day") != Game.day_number:
		return
	_day = Game.day_number
	if raw.get("traded") == true:
		_traded[0] = true
	if raw.get("invited") == true:
		_invited[0] = true
	var yards: Variant = raw.get("yards")
	if not yards is Array or yards.size() != 3 or not raw.get("stock") is float \
			or not raw.get("apples") is int or not raw.get("shipment") is int:
		return
	for i in 3:
		if not _valid(yards[i]) or (i < 2 and yards[i]["id"] != i + 1):
			return
	var me: Dictionary = yards[2]
	if me["id"] <= MERCHANT or me["target"] > MERCHANT or (me["phase"] == Phase.FREE) != (me["target"] == 0):
		return
	for y in yards:
		_yards[y["id"]] = y.duplicate(true)
	_members[0] = me["id"]
	_next_id = int(me["id"]) + 1
	_stock = clampf(raw["stock"], 1.0, 12.0)
	_apples = clampi(raw["apples"], 0, 2)
	_shipment = clampi(raw["shipment"], 0, 3)

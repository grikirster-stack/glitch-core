class_name Cableway
extends Node2D
## Канатка (docs/ski.md, пакет 2): опоры (Pylon) соединены тросом в линию, по канату
## ездит гондола. Вертикальный канат — лифт. Луч в любую опору линии — автоматика:
## гондола сама ходит от конца до конца и стоит на концах.
##
## Опора — постройка в клетке. Пол станции — низ её клетки: там гондола стоит, туда
## выходят. Канат идёт выше на ATTACH px, гондола висит под ним. У опоры не больше
## двух канатов: линия — цепочка без колец. На линии одна гондола.
##
## Решает хост (одиночная — сам): связи, «поехали», «стой». Клиент получает Msg.CABLE
## целиком при каждом изменении (канал мира надёжный), а пока гондола едет — раз в
## Balance.CABLE_SYNC с только гондолы (поправка дрейфа, без канатов и рекордов). Между
## кадрами клиент сам двигает её по тем же правилам, но не трогает с места и не меняет
## цель: движение детерминировано, по сети — только события, как в Factorio.

## Кабинка: ширина и высота, px. Уже клетки — лифту хватает шахты в одну клетку.
const CAB_W: float = 14.0
const CAB_H: float = 36.0
## Канат выше пола станции, px (верх мачты опоры).
const ATTACH: float = 44.0
## Состояние гондолы: стоит или едет к цели.
const ST_STOP: int = 0
const ST_GO: int = 1
## Шаг проверки «гондола проходит под канатом», px.
const CLEAR_STEP: float = 4.0
## Толщина пола кабинки, px: седок стоит на нём, а низ кабинки может чиркнуть о край
## склона или плато у станции (тело седока — выше, в стену не попадает).
const FLOOR: float = 3.0
## У станции (ближе стольких px) кабинке можно задеть угол края, с которого уходит канат.
const STATION_SLACK: float = 24.0
## Низ кабинки по краям может чиркнуть о снег на столько px (середина — нет).
const CORNER_SLACK: float = 8.0

## Связи опор: клетка → [клетки соседей] (не больше двух).
var links: Dictionary = {}
## Гондолы: {id, a, b, f, goal, st, wait}. Стоит на отрезке a → b в доле f от a.
var cabins: Array = []
var _next_id: int = 1
## Изменилось то, что надо разослать клиентам сразу (связи, «поехали», «приехали»).
var dirty: bool = false
var _sync_t: float = 0.0
## Замер для сценариев: сколько раз гондола отправлялась сама (автоматика, седок).
var departures: int = 0
## Рекорды курорта (табло): [метры, ник]; последний заезд — [вид, число, ник, разбился].
## Метр — клетка. Считает хост (одиночная — сам), клиенту — в Msg.CABLE.
var rec_jump: Array = [0.0, ""]
var rec_speed: Array = [0, ""]
var rec_last: Array = ["", 0.0, "", false]
## Когда (мс) поставлен последний рекорд: табло мигает.
var rec_ms: int = -100000


## Передняя стенка кабинок — поверх седока: котик стоит внутри, а не перед гондолой.
var _front: Node2D = null


func _ready() -> void:
	z_index = 4   # над тайлами и постройками, под героем: котик сидит «в окне»
	process_physics_priority = -1   # раньше героев: седок встаёт на место гондолы этого кадра
	_front = Node2D.new()
	_front.name = "Front"
	_front.z_index = 2   # 4 + 2 = 6: поверх героя (5)
	_front.draw.connect(_draw_fronts)
	add_child(_front)


# ------------------------------------------------------------------ ГЕОМЕТРИЯ

## Пол станции опоры c: середина низа её клетки.
static func station(c: Vector2i) -> Vector2:
	return Vector2(float(c.x * World.TILE) + float(World.TILE) * 0.5, float((c.y + 1) * World.TILE))


## Точка каната у опоры c (верх мачты).
static func attach(c: Vector2i) -> Vector2:
	return station(c) - Vector2(0.0, ATTACH)


## Пол гондолы (середина низа кабинки) в мировых px.
func cabin_floor(cab: Dictionary) -> Vector2:
	return station(cab["a"]).lerp(station(cab["b"]), float(cab["f"]))


## Где стоит седок: середина тела героя на полу кабинки (пол — FLOOR px толщиной).
func seat(cab: Dictionary) -> Vector2:
	return cabin_floor(cab) + Vector2(0.0, -Player.SIZE.y * 0.5 - FLOOR)


## Прямоугольник кабинки с полом в точке f.
static func cabin_rect(f: Vector2) -> Rect2:
	return Rect2(f.x - CAB_W * 0.5, f.y - CAB_H, CAB_W, CAB_H)


# ------------------------------------------------------------------ СВЯЗИ

func reset() -> void:
	links.clear()
	cabins.clear()
	_next_id = 1
	dirty = true
	departures = 0
	rec_jump = [0.0, ""]
	rec_speed = [0, ""]
	rec_last = ["", 0.0, "", false]
	rec_ms = -100000
	queue_redraw_all()


func linked(c: Vector2i) -> Array:
	return links.get(c, [])


func is_pylon(c: Vector2i) -> bool:
	var m = World.machines.get(c)
	return m != null and is_instance_valid(m) and String(m.kind) == "Pylon"


## Линия опоры c по порядку — от одного конца до другого.
func line_of(c: Vector2i) -> Array:
	if not links.has(c):
		return [c]
	# До конца цепочки (колец нет — линк не ставится в ту же линию).
	var prev: Vector2i = Vector2i(-99999, -99999)
	var cur: Vector2i = c
	for i in 4096:
		var nxt: Vector2i = _other(cur, prev)
		if nxt.x == -99999:
			break
		prev = cur
		cur = nxt
	var out: Array = [cur]
	prev = Vector2i(-99999, -99999)
	for i in 4096:
		var nxt2: Vector2i = _other(cur, prev)
		if nxt2.x == -99999:
			break
		prev = cur
		cur = nxt2
		out.append(cur)
	return out


func _other(cur: Vector2i, prev: Vector2i) -> Vector2i:
	for o in linked(cur):
		if o != prev:
			return o
	return Vector2i(-99999, -99999)


## Почему гондола не пройдёт под канатом a → b ("" — проходит): кабинка на всём пути
## не задевает землю и стены.
func path_blocked(a: Vector2i, b: Vector2i) -> String:
	var sa: Vector2 = station(a)
	var sb: Vector2 = station(b)
	var n: int = maxi(1, int(ceil(sa.distance_to(sb) / CLEAR_STEP)))
	for i in n + 1:
		var f: Vector2 = sa.lerp(sb, float(i) / float(n))
		# У самой станции кабинка может чиркнуть углом о край плато или склона, с
		# которого уходит канат: станция стоит на краю — это нормально.
		if i > 0 and i < n and (f.distance_to(sa) < STATION_SLACK or f.distance_to(sb) < STATION_SLACK):
			continue
		# Середина кабинки (подвес и седок) — до самого пола; края — с запасом CORNER_SLACK
		# снизу: углом кабинка может задеть край склона, над которым проходит.
		var r: Rect2 = cabin_rect(f)
		var core: Rect2 = Rect2(f.x - 2.0, r.position.y, 4.0, CAB_H - FLOOR + 0.5)
		var body: Rect2 = Rect2(r.position, Vector2(CAB_W, CAB_H - CORNER_SLACK))
		# Снежные горки — по их треугольнику: канат над склоном (docs/ski.md).
		if World.rect_solid_hero(core) or World.rect_solid_hero(body):
			return "Гондоле не пройти: под канатом земля или стена"   # i18n: таблица — причину переводит сток героя (_notify, tell)
	return ""


## Можно ли натянуть канат a — b. "" — можно, иначе причина для героя.
func can_link(a: Vector2i, b: Vector2i) -> String:
	if a == b or not is_pylon(a) or not is_pylon(b):
		return "Канат натягивают между двумя опорами"   # i18n: таблица — причину переводит сток героя (_notify, tell)
	if linked(a).has(b):
		return "Эти опоры уже связаны"   # i18n: таблица — причину переводит сток героя (_notify, tell)
	if linked(a).size() >= 2 or linked(b).size() >= 2:
		return "К опоре уже идут два каната"   # i18n: таблица — причину переводит сток героя (_notify, tell)
	if line_of(a).has(b):
		return "Опоры уже на одном канате"   # i18n: таблица — причину переводит сток героя (_notify, tell)
	if station(a).distance_to(station(b)) > Balance.CABLE_RANGE * float(World.TILE):
		return Tr.pack("Далеко: канат — до %d клеток", [int(Balance.CABLE_RANGE)])
	return path_blocked(a, b)


## Ближайшая опора, к которой c может натянуть канат: {"to": клетка} или {"why": причина}
## («нет опор рядом» — пустая причина, если вокруг ни одной опоры).
func best_link(c: Vector2i) -> Dictionary:
	var cand: Array = []
	var reach: float = Balance.CABLE_RANGE * float(World.TILE)
	for k in World.machines.keys():
		var o: Vector2i = k
		if o == c or not is_pylon(o):
			continue
		var d: float = station(c).distance_to(station(o))
		if d <= reach + 0.5:
			cand.append([d, o])
	cand.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	var why: String = ""
	for e in cand:
		var r: String = can_link(c, e[1])
		if r == "":
			return {"to": e[1]}
		if why == "":
			why = r
	return {"why": why}


func link(a: Vector2i, b: Vector2i) -> void:
	var la: Array = linked(a).duplicate()
	var lb: Array = linked(b).duplicate()
	la.append(b)
	lb.append(a)
	links[a] = la
	links[b] = lb
	_changed()


## Снять все канаты опоры c (опору сняли или сломали). Возвращает, сколько тросов
## вернуть; гондолы с её канатов падают предметом (их id — в dropped).
func unlink_all(c: Vector2i, dropped: Array = []) -> int:
	var n: int = 0
	for o in linked(c):
		var lo: Array = linked(o).duplicate()
		lo.erase(c)
		if lo.is_empty():
			links.erase(o)
		else:
			links[o] = lo
		n += 1
	links.erase(c)
	for i in range(cabins.size() - 1, -1, -1):
		var cab: Dictionary = cabins[i]
		if cab["a"] == c or cab["b"] == c:
			dropped.append(cabin_floor(cab))
			_spill(cab)
			cabins.remove_at(i)
	if n > 0 or not dropped.is_empty():
		_changed()
	return n


# ------------------------------------------------------------------ ГОНДОЛЫ

func cabin_by_id(id: int) -> Dictionary:
	for cab in cabins:
		if int(cab["id"]) == id:
			return cab
	return {}


## Гондола на линии опоры c (пусто — нет).
func cabin_on_line(c: Vector2i) -> Dictionary:
	var line: Array = line_of(c)
	for cab in cabins:
		if line.has(cab["a"]) or line.has(cab["b"]):
			return cab
	return {}


## Повесить гондолу на канат у опоры c. "" — повесили, иначе причина.
func add_cabin(c: Vector2i) -> String:
	if not is_pylon(c) or linked(c).is_empty():
		return "Гондолу вешают у опоры с канатом: две опоры и трос"   # i18n: таблица — причину переводит сток героя (_notify, tell)
	if not cabin_on_line(c).is_empty():
		return "На этом канате уже есть гондола"   # i18n: таблица — причину переводит сток героя (_notify, tell)
	cabins.append({"id": _next_id, "a": c, "b": linked(c)[0], "f": 0.0, "goal": c,
			"st": ST_STOP, "wait": 0.0})
	_next_id += 1
	_changed()
	return ""


func remove_cabin(id: int) -> void:
	for i in cabins.size():
		if int(cabins[i]["id"]) == id:
			_spill(cabins[i])
			cabins.remove_at(i)
			_changed()
			return


## Гондола, в которую можно войти или которую можно забрать у точки pos (пусто — нет):
## точка внутри кабинки или рядом с ней (на r px).
func cabin_near(pos: Vector2, r: float = 6.0) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for cab in cabins:
		var rect: Rect2 = cabin_rect(cabin_floor(cab)).grow(r)
		if not rect.has_point(pos):
			continue
		var d: float = rect.get_center().distance_to(pos)
		if d < best_d:
			best_d = d
			best = cab
	return best


## Где на линии гондола: {line, cum (длины от начала), p (путь от начала, px)}.
func _where(cab: Dictionary) -> Dictionary:
	var line: Array = line_of(cab["a"])
	var cum: Array = [0.0]
	for i in range(1, line.size()):
		cum.append(float(cum[i - 1]) + station(line[i - 1]).distance_to(station(line[i])))
	var ia: int = line.find(cab["a"])
	var ib: int = line.find(cab["b"])
	if ia < 0 or ib < 0:
		return {"line": line, "cum": cum, "p": 0.0}
	var lo: int = mini(ia, ib)
	var seg: float = float(cum[lo + 1]) - float(cum[lo]) if lo + 1 < cum.size() else 0.0
	var f: float = float(cab["f"]) if ia < ib else 1.0 - float(cab["f"])
	return {"line": line, "cum": cum, "p": float(cum[lo]) + f * seg}


## Поставить гондолу в точку p (px пути от начала линии).
func _put(cab: Dictionary, w: Dictionary, p: float) -> void:
	var line: Array = w["line"]
	var cum: Array = w["cum"]
	if line.size() < 2:
		return
	var i: int = 0
	while i < line.size() - 2 and p > float(cum[i + 1]):
		i += 1
	var seg: float = maxf(0.001, float(cum[i + 1]) - float(cum[i]))
	cab["a"] = line[i]
	cab["b"] = line[i + 1]
	cab["f"] = clampf((p - float(cum[i])) / seg, 0.0, 1.0)


## Опора, у которой гондола стоит (пусто — в пути между опорами).
func cabin_stop(cab: Dictionary) -> Vector2i:
	if float(cab["f"]) <= 0.001:
		return cab["a"]
	if float(cab["f"]) >= 0.999:
		return cab["b"]
	return Vector2i(-1, -1)


## Позвать гондолу к опоре c. Строка — что сказать герою.
func call_to(c: Vector2i) -> String:
	var cab: Dictionary = cabin_on_line(c)
	if cab.is_empty():
		return "На этом канате нет гондолы — повесь её: ПКМ гондолой у опоры"   # i18n: таблица — причину переводит сток героя (_notify, tell)
	if cabin_stop(cab) == c and int(cab["st"]) == ST_STOP:
		return "Гондола уже здесь — подойди к кабинке и нажми E"   # i18n: таблица — причину переводит сток героя (_notify, tell)
	# Позвали стоящую кабинку: она берёт у своей станции то, что заказано на линии.
	var from: Vector2i = cabin_stop(cab)
	if int(cab["st"]) == ST_STOP and from.x >= 0:
		cargo_stop(cab, from)
	_go(cab, c)
	return "Гондола едет к этой опоре"   # i18n: таблица — причину переводит сток героя (_notify, tell)


func _go(cab: Dictionary, goal: Vector2i) -> void:
	cab["goal"] = goal
	cab.erase("halt")
	cab["st"] = ST_GO
	cab["wait"] = 0.0
	departures += 1
	sound(cabin_floor(cab) - Vector2(0.0, CAB_H * 0.5), "gondola_go", -8.0)
	_changed()


## Звук курорта в точке: у себя и (хост) всем по сети.
static func sound(at: Vector2, id: String, db: float = 0.0, pitch: float = 1.0) -> void:
	Sfx.play_at(id, at, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(at, id, db, pitch)


# ------------------------------------------------------------------ РЕКОРДЫ (табло)

## Прыжок героя p: tiles клеток по горизонтали; crashed — разбился при посадке.
func note_jump(p, tiles: float, crashed: bool) -> void:
	if not Net.is_authority():
		return
	var nick: String = _nick_of(p)
	rec_last = ["jump", snappedf(tiles, 0.1), nick, crashed]
	if not crashed and tiles > float(rec_jump[0]) + 0.05:
		rec_jump = [snappedf(tiles, 0.1), nick]
		_record(p, Tr.pack("Рекорд курорта: прыжок %d м!", [roundi(tiles)]))
		Chronicle.note("jump", nick, "", roundi(tiles))   # хроника мира
	_redraw_boards()
	_changed()


## Заезд героя p закончился: лучшая скорость kmh (км/ч, клетка — метр).
func note_speed(p, kmh: int) -> void:
	if not Net.is_authority() or kmh <= 0:
		return
	var nick: String = _nick_of(p)
	if rec_last[0] != "jump" or Time.get_ticks_msec() - rec_ms > 3000:
		rec_last = ["speed", float(kmh), nick, false]
	if kmh > int(rec_speed[0]):
		rec_speed = [kmh, nick]
		_record(p, Tr.pack("Рекорд курорта: скорость %d км/ч!", [kmh]))
		Chronicle.note("speed", nick, "", kmh)   # хроника мира
	_redraw_boards()
	_changed()


## Табло перерисовываются только по событию (и мигают после рекорда): «БУМ!» и
## «последний заезд» без рекорда тоже должны появиться сразу.
static func _redraw_boards() -> void:
	for m in World.machines.values():
		if is_instance_valid(m) and String(m.kind) == "Scoreboard":
			m.queue_redraw()


func _record(p, text: String) -> void:
	rec_ms = Time.get_ticks_msec()
	if p != null and is_instance_valid(p) and p.has_method("tell"):
		p.tell(text, Color(1.0, 0.86, 0.4))
	for m in World.machines.values():
		if is_instance_valid(m) and String(m.kind) == "Scoreboard":
			sound(m.global_position + Vector2(0.0, -24.0), "fanfare", -4.0)
			m.queue_redraw()


static func _nick_of(p) -> String:
	var nick: String = String(p.get("nick")) if p != null and is_instance_valid(p) else ""
	if nick == "":
		nick = "Котик"   # i18n: нет — имя в рекордах курорта и хронике: данные, как ник
	return nick.substr(0, 10)


static func kmh(px_s: float) -> int:
	return roundi(px_s / float(World.TILE) * 3.6)


## Линия опоры получает луч (автоматика): хоть одна её опора горит.
func powered(cab: Dictionary) -> bool:
	for c in line_of(cab["a"]):
		var m = World.machines.get(c)
		if m != null and is_instance_valid(m) and bool(m.get("lit")):
			return true
	return false


## Сколько героев едет в гондоле (свой и чужие по сети).
func riders(cab: Dictionary) -> int:
	var n: int = 0
	for p in Game.players:
		if is_instance_valid(p) and not p.dead and p.rides(cab):
			n += 1
	return n


# ------------------------------------------------------------------ ГРУЗ

## Грузовая гондола (docs/workers.md § 3 и § 12; владелец, 09.12.2026: «использовать гондолы
## для транспортировки»). Правило одно: **гондола везёт заказанное**. У опоры стоит ящик заказа
## (OrderBox) — кабинка на других станциях линии сама берёт из сундуков то, чего в нём не
## хватает, и привозит. Без заказов груз не трогает: катает котиков, как раньше.
##
##   * Станция — опора: её сундуки и ящики — не дальше WORK_CHEST_CELLS клеток, как у
##     рабочих мест хозяйства.
##   * Берёт из обычных сундуков и ящиков червя червя; из ящиков заказа не берёт — в них
##     вещь уже на месте.
##   * За рейс — не больше Balance.CABIN_CARGO предметов; заказов несколько — место делится
##     между ними поровну.
##   * Заказ набрали, пока груз ехал, — лишнее ложится в сундук станции, где его больше никто
##     не ждёт, а нет сундука — едет дальше.
##   * На сервере груз — хозяина заказа: кабинка берёт только из его сундуков и ничьих.
## Считает хост. Груз — cab["cargo"]: [[предмет, сколько, uid хозяина заказа], …]. Клиенту
## вместо uid идёт метка (Chest.owner_tag): uid — ключ к герою на сервере.

## Груз из записи сети или файла: тройки подряд, только настоящие предметы.
static func _cargo_rows(flat: Array) -> Array:
	var out: Array = []
	var total: int = 0
	for i in range(0, flat.size() - 2, 3):
		var id: int = int(flat[i])
		var n: int = clampi(int(flat[i + 1]), 0, Balance.CABIN_CARGO - total)
		if n > 0 and DB.item_defs.has(id):
			out.append([id, n, int(flat[i + 2])])
			total += n
	return out


## Сколько предметов в кабинке.
static func cargo_count(cab: Dictionary) -> int:
	var n: int = 0
	for row in cab.get("cargo", []):
		n += int(row[1])
	return n


## Что везёт кабинка — словами: «уголь × 12, бревно × 4» ("" — пусто).
static func cargo_text(cab: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for row in cab.get("cargo", []):
		parts.append("%s × %d" % [Tr.lower(Tr.s(DB.item_name(int(row[0])))), int(row[1])])
	return ", ".join(parts)


## То же коротко, для плашки: «уголь ×12 +8» — первая вещь и сколько ещё (как «+3» у ящика заказа).
static func cargo_brief(cab: Dictionary) -> String:
	var rows: Array = cab.get("cargo", [])
	if rows.is_empty():
		return ""
	var first: String = "%s ×%d" % [Tr.lower(Tr.s(DB.item_name(int(rows[0][0])))), int(rows[0][1])]
	var rest: int = cargo_count(cab) - int(rows[0][1])
	return first if rest <= 0 else "%s +%d" % [first, rest]


## Ящики заказа станции c, ближние первыми.
static func order_boxes_at(c: Vector2i) -> Array:
	var out: Array = []
	for m in Workplace.chests_near(c, true):
		if m is OrderBox:
			out.append(m)
	return out


## Сундуки станции c, из которых кабинка берёт и куда кладёт лишнее: не ящики заказа.
## Обычные сундуки — первыми, ящики червя червя — за ними.
static func stores_at(c: Vector2i) -> Array:
	var out: Array = []
	var worm: Array = []
	for m in Workplace.chests_near(c, true):
		if m is OrderBox:
			continue
		if m is RequestBox:
			worm.append(m)
		else:
			out.append(m)
	out.append_array(worm)
	return out


## Сундук chest годится хозяину заказа uid: его собственный или ничей — как у почтовой
## площадки (MailPad). Чужой сундук кабинка не трогает, даже если заказ стоит рядом. Сундук
## соседа по миру — не ничей, а соседа (Chest.neighbour): кабинка из него не берёт и в него
## не кладёт.
static func _for_owner(chest: Chest, uid: int) -> bool:
	return chest.neighbour() == null and chest.owned_by(uid)


## Строки груза и спроса — [[предмет, сколько, хозяин], …]: прибавить n (можно и убавить).
static func _rows_add(rows: Array, id: int, n: int, uid: int) -> void:
	if n == 0:
		return
	for row in rows:
		if int(row[0]) == id and int(row[2]) == uid:
			row[1] = int(row[1]) + n
			return
	rows.append([id, n, uid])


static func _rows_n(rows: Array, id: int, uid: int) -> int:
	for row in rows:
		if int(row[0]) == id and int(row[2]) == uid:
			return int(row[1])
	return 0


## Чего ждут ящики заказа других станций линии опоры c: [[предмет, сколько, хозяин], …].
## Ящик, до которого достаёт и эта станция, не в счёт: в него отсюда не возят.
func cargo_wanted(c: Vector2i) -> Array:
	var want: Array = []
	var here: Array = order_boxes_at(c)
	var seen: Array = []
	for s in line_of(c):
		if s == c:
			continue
		for b in order_boxes_at(s):
			if here.has(b) or seen.has(b):
				continue
			seen.append(b)
			var box: OrderBox = b
			for k in OrderBox.ROWS:
				var id: int = box.want_id[k]
				# Одна вещь — одна ячейка ряда: повтор в записи ящика не удваивает спрос.
				if id != IDs.I.NONE and box.row_of(id) == k:
					_rows_add(want, id, box.wants(id), box.owner_uid)
	return want


## Дальний заказ (docs/workers.md, «Грузовая гондола»): ящики заказа других станций линии опоры s,
## куда гондола повезёт вещь id из сундука chest у этой опоры, и сколько ей ещё везти — их
## нехватка (OrderBox.wants: уже без того, что для них делают мастера) минус то, что гондола им и
## так привезёт: лежит в сундуках станций, откуда она их возит, и едет в кабинке. Так мастер у
## верстака видит заказ другой станции (WorkBench). Итог — [ящики, сколько]; [] — на линии эту
## вещь никто не заказывал. skip — ящики, которые мастер видит и так: они стоят рядом с ним.
func far_orders(chest: Chest, s: Vector2i, id: int, skip: Array = []) -> Array:
	if id == IDs.I.NONE or chest == null or not is_pylon(s):
		return []
	var line: Array = line_of(s)
	var here: Array = order_boxes_at(s)
	var boxes: Array = []
	var owners: Array = []
	var need: int = 0
	for t in line:
		if t == s:
			continue
		for b in order_boxes_at(t):
			var box: OrderBox = b
			# Ящик, до которого достаёт и сама станция, гондола отсюда не возит (cargo_wanted).
			if here.has(box) or skip.has(box) or boxes.has(box) or not box.ordered(id) or not _for_owner(chest, box.owner_uid):
				continue
			boxes.append(box)
			if not owners.has(box.owner_uid):
				owners.append(box.owner_uid)
			need += box.wants(id)
	if boxes.is_empty():
		return []
	# Уже в пути: сундуки станций, откуда гондола эти ящики возит (до них ящики не достают), и кабинка.
	var have: int = 0
	var seen: Array = []
	for t in line:
		var feeds: bool = true
		for b in order_boxes_at(t):
			if boxes.has(b):
				feeds = false
				break
		if not feeds:
			continue
		for st in stores_at(t):
			if seen.has(st):
				continue
			seen.append(st)
			for uid in owners:
				if _for_owner(st, int(uid)):
					have += Stall.chest_count(st, id)
					break
	for c in cabins:
		var cab: Dictionary = c
		if not line.has(cab["a"]):
			continue
		for row in cab.get("cargo", []):
			if int(row[0]) == id and owners.has(int(row[2])):
				have += int(row[1])
	return [boxes, maxi(0, need - have)]


## Опора с канатом, до сундуков которой достаёт клетка cell ((-1, -1) — такой нет): постройка
## в этой клетке — сундук или ящик её станции. Ближняя опора — первой.
func station_near(cell: Vector2i) -> Vector2i:
	var r: int = Balance.WORK_CHEST_CELLS
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: int = 1 << 30
	for k in links.keys():
		var p: Vector2i = k
		var d: Vector2i = (p - cell).abs()
		if d.x > r or d.y > r or not is_pylon(p):
			continue
		var dd: int = d.x * d.x + d.y * d.y
		if dd < best_d:
			best_d = dd
			best = p
	return best


## На линии опоры c есть хоть один ящик заказа: гондола этой линии возит груз.
func line_has_orders(c: Vector2i) -> bool:
	for s in line_of(c):
		if not order_boxes_at(s).is_empty():
			return true
	return false


## Кабинка встала у опоры c (хост): выгрузить заказанное здесь, лишнее — в сундук станции,
## взять то, что ждут ящики заказа других опор линии. true — груз или сундуки изменились.
func cargo_stop(cab: Dictionary, c: Vector2i) -> bool:
	if not Net.is_authority() or not is_pylon(c):
		return false
	var touched: Array = []
	# 1. Выгрузка: что ждут ящики заказа этой станции.
	var kept: Array = []
	var boxes_here: Array = order_boxes_at(c)
	for row in cab.get("cargo", []):
		var id: int = int(row[0])
		var n: int = int(row[1])
		var uid: int = int(row[2])
		for b in boxes_here:
			if n <= 0:
				break
			var box: OrderBox = b
			if box.owner_uid != uid:
				continue
			var left: int = box.put(id, n)
			if left != n and not touched.has(box):
				touched.append(box)
			n = left
		if n > 0:
			kept.append([id, n, uid])
	# 2. Что уже в кабинке: нужное другим станциям едет дальше, остальное — в сундук этой.
	var want: Array = cargo_wanted(c)
	var cargo: Array = []
	var stores: Array = stores_at(c)
	for row in kept:
		var id: int = int(row[0])
		var uid: int = int(row[2])
		var go_on: int = mini(int(row[1]), maxi(0, _rows_n(want, id, uid)))
		var extra: int = int(row[1]) - go_on
		for st in stores:
			if extra <= 0:
				break
			var store: Chest = st
			if not _for_owner(store, uid):
				continue
			var left: int = Workplace.stow(store, id, extra)
			if left != extra and not touched.has(store):
				touched.append(store)
			extra = left
		_rows_add(cargo, id, go_on + extra, uid)
		_rows_add(want, id, -go_on, uid)
	# 3. Погрузка: из сундуков станции — то, чего ещё ждут. Первый круг — каждому заказу
	#    поровну, второй — остаток места тому, кому ещё надо.
	var room: int = Balance.CABIN_CARGO - cargo_count({"cargo": cargo})
	var open: int = 0
	for row in want:
		if int(row[1]) > 0:
			open += 1
	var share: int = maxi(1, room / maxi(1, open))
	for round_i in 2:
		for row in want:
			var id: int = int(row[0])
			var uid: int = int(row[2])
			var quota: int = mini(int(row[1]), room if round_i == 1 else mini(room, share))
			for st in stores:
				if quota <= 0:
					break
				var store: Chest = st
				if not _for_owner(store, uid):
					continue
				var take: int = mini(quota, Stall.chest_count(store, id))
				if take <= 0:
					continue
				Stall.chest_take(store, id, take)
				_rows_add(cargo, id, take, uid)
				row[1] = int(row[1]) - take
				quota -= take
				room -= take
				if not touched.has(store):
					touched.append(store)
	var was: String = cargo_text(cab)
	if cargo.is_empty():
		cab.erase("cargo")
	else:
		cab["cargo"] = cargo
	for m in touched:
		InvOps.chest_changed(m)
	if touched.is_empty() and cargo_text(cab) == was:
		return false
	sound(cabin_floor(cab) - Vector2(0.0, CAB_H * 0.5), "place" if cargo.is_empty() else "pickup", -12.0, 0.9)
	_changed()
	return true


## Кабинку сняли или канат оборвали (хост): груз падает на землю под ней.
func _spill(cab: Dictionary) -> void:
	if not Net.is_authority():
		return
	for row in cab.get("cargo", []):
		ItemEntity.drop(int(row[0]), int(row[1]), cabin_floor(cab) - Vector2(0.0, 8.0))
	cab.erase("cargo")


# ------------------------------------------------------------------ ХОД

func _physics_process(delta: float) -> void:
	if cabins.is_empty():
		_net_send(delta)
		return
	var authority: bool = Net.is_authority()
	for cab in cabins:
		_tick(cab, delta, authority)
	queue_redraw_all()
	_net_send(delta)


func _tick(cab: Dictionary, dt: float, authority: bool) -> void:
	if int(cab["st"]) == ST_GO:
		var w: Dictionary = _where(cab)
		var line: Array = w["line"]
		var gi: int = line.find(cab["goal"])
		if gi < 0 or line.size() < 2:
			cab["st"] = ST_STOP
			return
		var goal_p: float = float(w["cum"][gi])
		var p: float = float(w["p"])
		# Остановка по пути: промежуточная опора у площадки — там можно выйти и сесть.
		var hi: int = _next_halt(line, w["cum"], p, goal_p)
		var to_p: float = goal_p if hi < 0 else float(w["cum"][hi])
		var np: float = move_toward(p, to_p, Balance.CABIN_SPEED * dt)
		_put(cab, w, np)
		if hi >= 0 and absf(np - to_p) < 0.01:
			cab["st"] = ST_STOP
			cab["wait"] = 0.0
			if authority:
				cab["halt"] = true   # хост: постоять HALT_WAIT и ехать дальше к goal
				sound(cabin_floor(cab) - Vector2(0.0, CAB_H * 0.5), "gondola_bell", -9.0, 1.15)
				cargo_stop(cab, line[hi])
				_changed()
			return
		if absf(np - goal_p) < 0.01:
			cab["st"] = ST_STOP
			cab["wait"] = 0.0
			if gi == 0:
				cab["a"] = line[0]
				cab["b"] = line[1]
				cab["f"] = 0.0
			if authority:
				# Седок успевает выйти: на конце стоянка дольше, чем после посадки.
				cab["wait"] = Balance.CABIN_RIDE_WAIT - Balance.CABIN_ARRIVE_WAIT
				sound(cabin_floor(cab) - Vector2(0.0, CAB_H * 0.5), "gondola_bell", -6.0)
				cargo_stop(cab, cab["goal"])
				_changed()
		return
	if not authority:
		return
	cab["wait"] = float(cab["wait"]) + dt
	if bool(cab.get("halt", false)):
		# Остановка по пути: постояла — едет дальше, к той же цели (с седоками и без).
		if float(cab["wait"]) >= Balance.CABIN_HALT_WAIT:
			_go(cab, cab["goal"])
		return
	var auto: bool = powered(cab)
	var n: int = riders(cab)
	if not auto and n == 0:
		cab["wait"] = 0.0
		return
	var need: float = Balance.CABIN_AUTO_WAIT if auto else Balance.CABIN_RIDE_WAIT
	if float(cab["wait"]) < need:
		return
	# Дальний конец линии: стоит на конце — другой конец, в пути — тот, что дальше.
	var w2: Dictionary = _where(cab)
	var line2: Array = w2["line"]
	if line2.size() < 2:
		return
	var total: float = float(w2["cum"][line2.size() - 1])
	var to_end: Vector2i = line2[line2.size() - 1] if float(w2["p"]) <= total * 0.5 else line2[0]
	# Перед рейсом — ещё раз к сундукам: заказ могли поставить, пока кабинка стояла.
	var here: Vector2i = cabin_stop(cab)
	if here.x >= 0:
		cargo_stop(cab, here)
	_go(cab, to_end)


## Ближайшая остановка между p и goal_p (индекс опоры в line, −1 — нет): промежуточная
## опора, у которой можно выйти на площадку (Balance.CABIN_HALT_WAIT стоянки).
func _next_halt(line: Array, cum: Array, p: float, goal_p: float) -> int:
	var best: int = -1
	var best_d: float = INF
	for i in range(1, line.size() - 1):
		var ci: float = float(cum[i])
		if absf(ci - p) < 0.5 or absf(ci - goal_p) < 0.5:
			continue
		if (ci - p) * (goal_p - p) <= 0.0 or absf(ci - p) > absf(goal_p - p):
			continue
		if absf(ci - p) < best_d and halt_ok(line[i]):
			best_d = absf(ci - p)
			best = i
	return best


## У опоры c есть куда выйти: твёрдый пол под ней или рядом (площадка, перрон).
static func halt_ok(c: Vector2i) -> bool:
	for dx in [-1, 0, 1]:
		if World.is_solid_cell(c + Vector2i(dx, 1)):
			return true
	return false


func _changed() -> void:
	dirty = true
	queue_redraw_all()


func queue_redraw_all() -> void:
	queue_redraw()
	if _front != null:
		_front.queue_redraw()


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

## Состояние для сохранения и сети. full = false — только гондолы (поправка в пути).
## for_net — клиенту: вместо uid хозяина груза идёт метка, как у сундука (Chest.owner_tag).
func state_dict(full: bool = true, for_net: bool = false) -> Dictionary:
	var c: Array = []
	for cab in cabins:
		# Одиннадцатым — груз подряд: предмет, сколько, хозяин заказа (старый клиент его не читает).
		var cargo: Array = []
		for row in cab.get("cargo", []):
			var uid: int = int(row[2])
			cargo.append_array([int(row[0]), int(row[1]), Chest.owner_tag(uid) if for_net and uid >= 0 else uid])
		c.append([int(cab["id"]), cab["a"].x, cab["a"].y, cab["b"].x, cab["b"].y, float(cab["f"]),
				cab["goal"].x, cab["goal"].y, int(cab["st"]), float(cab["wait"]), cargo])
	if not full:
		return {"c": c, "n": _next_id}
	var l: Array = []
	for k in links.keys():
		var a: Vector2i = k
		for b in links[k]:
			var bb: Vector2i = b
			if a.y * World.W + a.x < bb.y * World.W + bb.x:
				l.append([a.x, a.y, bb.x, bb.y])
	return {"l": l, "c": c, "n": _next_id, "rj": rec_jump.duplicate(), "rs": rec_speed.duplicate(),
			"rl": rec_last.duplicate(), "rt": maxi(0, 8000 - (Time.get_ticks_msec() - rec_ms))}


## Положить состояние (загрузка, вход в сеть, Msg.CABLE у клиента). smooth — клиент:
## своя гондола в пути не дёргается назад на пару пикселей запоздалого кадра.
func set_state(d: Dictionary, smooth: bool = false) -> void:
	# Без «l», но с «c» — поправка гондол в пути: канаты и рекорды прежние. Пустой
	# словарь (старый файл без канатки) — сброс всего.
	var full: bool = d.has("l") or not d.has("c")
	if full:
		links.clear()
	for e in d.get("l", []):
		if not (e is Array) or e.size() < 4:
			continue
		var a: Vector2i = Vector2i(int(e[0]), int(e[1]))
		var b: Vector2i = Vector2i(int(e[2]), int(e[3]))
		var la: Array = linked(a).duplicate()
		var lb: Array = linked(b).duplicate()
		la.append(b)
		lb.append(a)
		links[a] = la
		links[b] = lb
	var old: Dictionary = {}
	for cab in cabins:
		old[int(cab["id"])] = cab
	cabins.clear()
	for e in d.get("c", []):
		if not (e is Array) or e.size() < 10:
			continue
		var cab: Dictionary = {"id": int(e[0]), "a": Vector2i(int(e[1]), int(e[2])),
				"b": Vector2i(int(e[3]), int(e[4])), "f": clampf(float(e[5]), 0.0, 1.0),
				"goal": Vector2i(int(e[6]), int(e[7])), "st": int(e[8]), "wait": float(e[9])}
		if e.size() >= 11 and e[10] is Array:
			cab["cargo"] = _cargo_rows(e[10])
		if smooth and old.has(cab["id"]):
			var mine: Dictionary = old[cab["id"]]
			if int(mine["st"]) == ST_GO and int(cab["st"]) == ST_GO and mine["goal"] == cab["goal"] \
					and cabin_floor(mine).distance_to(cabin_floor(cab)) < 12.0:
				cab["a"] = mine["a"]
				cab["b"] = mine["b"]
				cab["f"] = mine["f"]
		cabins.append(cab)
	_next_id = maxi(int(d.get("n", 1)), 1)
	for cab in cabins:
		_next_id = maxi(_next_id, int(cab["id"]) + 1)
	if full:
		var rj = d.get("rj", [0.0, ""])
		var rs = d.get("rs", [0, ""])
		var rl = d.get("rl", ["", 0.0, "", false])
		if rj is Array and rj.size() == 2:
			rec_jump = [float(rj[0]), String(rj[1])]
		if rs is Array and rs.size() == 2:
			rec_speed = [int(rs[0]), String(rs[1])]
		if rl is Array and rl.size() == 4:
			rec_last = [String(rl[0]), float(rl[1]), String(rl[2]), bool(rl[3])]
		# Мигание «новый рекорд» — сколько ещё осталось у хоста.
		rec_ms = Time.get_ticks_msec() - (8000 - int(d.get("rt", 0)))
		_redraw_boards()
	dirty = false
	queue_redraw_all()


## Канаты и гондолы без рекордов курорта: мастерская запоминает их до и после мазка, отмена и
## повтор кладут обратно (MapEditor; опору ластик снимает вместе с её канатами и гондолой).
func layout() -> Dictionary:
	var d: Dictionary = state_dict()
	return {"l": d["l"], "c": d["c"], "n": d["n"]}


## Положить канаты и гондолы из layout(): рекорды курорта остаются как были.
func set_layout(d: Dictionary) -> void:
	var full: Dictionary = d.duplicate(true)
	full["rj"] = rec_jump.duplicate()
	full["rs"] = rec_speed.duplicate()
	full["rl"] = rec_last.duplicate()
	full["rt"] = maxi(0, 8000 - (Time.get_ticks_msec() - rec_ms))
	set_state(full)


## Что в layout() меняет мастерская: какие канаты натянуты и какие гондолы висят. Где гондола
## едет, не в счёт: в мастерской мир не стоит, и мазок без правок канатки в отмену не идёт.
static func layout_sig(d: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for e in d.get("l", []):
		out.append("l%d,%d,%d,%d" % [int(e[0]), int(e[1]), int(e[2]), int(e[3])])
	for e in d.get("c", []):
		out.append("c%d" % int(e[0]))
	out.sort()
	return out


func _net_send(delta: float) -> void:
	if not Net.is_host():
		dirty = false
		return
	_sync_t -= delta
	var moving: bool = false
	for cab in cabins:
		if int(cab["st"]) == ST_GO:
			moving = true
			break
	if dirty or (moving and _sync_t <= 0.0):
		Net.send(NetCodec.Msg.CABLE, var_to_bytes(state_dict(dirty, true)))
		dirty = false
		_sync_t = Balance.CABLE_SYNC


# ------------------------------------------------------------------ РИСУНОК

const C_ROPE: Color = Color("#3A3F4A")
const C_ROPE_HI: Color = Color("#8C97AA")
const C_CAB: Color = Color("#D64541")
const C_CAB_D: Color = Color("#9E2E2B")
const C_CAB_HI: Color = Color("#F07A6E")
const C_GLASS: Color = Color("#BFE6F5")
const C_STEEL: Color = Color("#5E6B78")
const C_CRATE: Color = Color("#C89260")
const C_CRATE_D: Color = Color("#7A4A2C")
const C_CRATE_HI: Color = Color("#E8C48A")
const C_PLATE: Color = Color(0.13, 0.10, 0.13, 0.88)
const C_GOLD: Color = Color("#FFD24A")


func _draw() -> void:
	for k in links.keys():
		var a: Vector2i = k
		for b in links[k]:
			var bb: Vector2i = b
			if a.y * World.W + a.x >= bb.y * World.W + bb.x:
				continue
			var pa: Vector2 = attach(a)
			var pb: Vector2 = attach(bb)
			draw_line(pa, pb, C_ROPE, 1.5)
			draw_line(pa + Vector2(0.0, -0.5), pb + Vector2(0.0, -0.5), C_ROPE_HI, 0.5)
	for cab in cabins:
		_draw_cabin(cab)


func _draw_cabin(cab: Dictionary) -> void:
	var fl: Vector2 = cabin_floor(cab).round()
	var r: Rect2 = cabin_rect(fl)
	var top: Vector2 = Vector2(fl.x, r.position.y)
	var hook: Vector2 = fl - Vector2(0.0, ATTACH)
	# Подвес: штанга от крыши до ролика на канате.
	draw_rect(Rect2(top.x - 0.5, hook.y, 1.0, top.y - hook.y), C_STEEL)
	draw_rect(Rect2(hook.x - 2.0, hook.y - 2.0, 4.0, 3.0), C_STEEL.lightened(0.3))
	# Кабинка: крыша, стенки, большое окно (котик виден внутри), пол.
	draw_rect(r, C_CAB)
	draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 4.0), C_CAB_D)
	draw_rect(Rect2(r.position.x + 1.0, r.position.y + 1.0, r.size.x - 2.0, 1.0), C_CAB_HI)
	draw_rect(Rect2(r.position.x + 2.0, r.position.y + 6.0, r.size.x - 4.0, 18.0), C_GLASS.darkened(0.08))
	draw_rect(Rect2(r.position.x + 2.0, r.position.y + 6.0, 2.0, 18.0), C_GLASS.lightened(0.4))
	# Груз: ящик у окна — выше передней стенки, его видно и с седоком. Чем больше везёт, тем
	# выше стопка (до трёх ящиков).
	var load: int = cargo_count(cab)
	if load > 0:
		var crates: int = clampi(ceili(float(load) * 3.0 / float(Balance.CABIN_CARGO)), 1, 3)
		for k in crates:
			var top_y: float = r.end.y - 12.0 - 5.0 * float(k + 1)
			draw_rect(Rect2(r.position.x + 3.0, top_y, 8.0, 5.0), C_CRATE_D)
			draw_rect(Rect2(r.position.x + 4.0, top_y + 1.0, 6.0, 3.0), C_CRATE)
			draw_rect(Rect2(r.position.x + 6.0, top_y + 1.0, 2.0, 3.0), C_CRATE_HI)
	draw_rect(Rect2(r.position.x, r.end.y - 3.0, r.size.x, 3.0), C_CAB_D)
	draw_rect(Rect2(r.position.x, r.position.y, 1.0, r.size.y), C_CAB_HI)
	draw_rect(Rect2(r.end.x - 1.0, r.position.y, 1.0, r.size.y), C_CAB_D)
	# Лампа на крыше: зелёная — автоматика (луч в опору), жёлтая — едет.
	var lamp: Color = C_STEEL
	if powered(cab):
		lamp = Color("#7FE6D2")
	elif int(cab["st"]) == ST_GO:
		lamp = Color("#FFD86E")
	draw_rect(Rect2(fl.x + 3.0, r.position.y - 2.0, 2.0, 2.0), lamp)


## Передняя стенка: низ кабинки до пояса седока и стойки по краям — поверх героя.
func _draw_fronts() -> void:
	for cab in cabins:
		var fl: Vector2 = cabin_floor(cab).round()
		var r: Rect2 = cabin_rect(fl)
		_front.draw_rect(Rect2(r.position.x, r.end.y - 11.0, r.size.x, 11.0), C_CAB)
		_front.draw_rect(Rect2(r.position.x, r.end.y - 11.0, r.size.x, 1.0), C_CAB_HI)
		_front.draw_rect(Rect2(r.position.x, r.end.y - FLOOR, r.size.x, FLOOR), C_CAB_D)
		_front.draw_rect(Rect2(r.position.x, r.position.y, 2.0, r.size.y), C_CAB)
		_front.draw_rect(Rect2(r.end.x - 2.0, r.position.y, 2.0, r.size.y), C_CAB_D)
		_front.draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 4.0), C_CAB_D)
		_front.draw_rect(Rect2(r.position.x + 1.0, r.position.y + 1.0, r.size.x - 2.0, 1.0), C_CAB_HI)
		# Номер-табличка на дверце: жёлтая полоска.
		_front.draw_rect(Rect2(fl.x - 3.0, r.end.y - 8.0, 6.0, 2.0), Color("#E3B341"))
		# Табличка груза над канатом, как у ящика заказа: значок первой вещи и сколько всего везёт.
		var load: int = cargo_count(cab)
		if load <= 0 or not PixelCanvas.can_draw():
			continue
		var count: String = str(load)
		var pw: float = 12.0 + PixelCanvas.glyphs_width(count, 2.0) + 3.0
		var x0: float = roundf(fl.x - pw * 0.5)
		var y0: float = fl.y - ATTACH - 19.0
		_front.draw_rect(Rect2(x0, y0, pw, 14.0), C_PLATE)
		_front.draw_rect(Rect2(fl.x - 1.0, y0 + 14.0, 2.0, 2.0), C_PLATE)
		var tex: Texture2D = DB.item_texture(int(cab["cargo"][0][0]))
		if tex != null:
			_front.draw_texture_rect(tex, Rect2(x0 + 1.0, y0 + 2.0, 10.0, 10.0), false)
		PixelCanvas.draw_glyphs(_front, Vector2(x0 + 12.0, y0 + 2.0), count, C_GOLD, 2.0)

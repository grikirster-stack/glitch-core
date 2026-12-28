class_name GhostPlan
extends Node2D
## Призрак схемы (docs/logic.md, тетрадь схем): «построить по схеме». Схема из тетради
## встаёт полупрозрачными блоками рядом с котиком — что куда ставить. Поставил нужный
## блок в призрак — он сам поворачивается и настраивается, как на схеме (нота пианино,
## режим заслонки, цвет огонька, задержка…), и призрак в этой клетке гаснет. Все клетки
## готовы — «Схема собрана!» и салют.
##
## Призрак — свой у каждого игрока. Настройку блока делает тот, кто считает машины: в
## одиночной и у хоста — сразу, клиент просит хоста командой InvOp.SETUP (клетка,
## направление, режим).
##
## Призрак для всей команды (docs/logic.md, «Что дальше», п. 2): в сетевой игре свой призрак
## видят все — и ставят в него блоки, как в свой. Хост держит призраки игроков (shared) и шлёт
## список всем (Msg.GHOSTS); клиент сообщает хосту о своём (Msg.GHOST_UP: схема и угол, {} —
## убран). У каждого процесса — свой призрак (active) и копии чужих (team): копия подписана
## ником хозяина, блок в её клетке настраивает хост.
##
## Схема — словарь тетради (SchemeBook): cells — [x, y, предмет, подпись, направление,
## режим]; y вниз, нижний ряд — пол, на котором стоит котик. У нейрона режим — его веса
## и порог (Neuron.pack): схема уносит выученный нейрон. У экрана оба числа — его точки и цвет
## (LightScreen.pack_top, pack_rest).

## Предметы, которые ставятся тайлом (дверь на луче), — и тайлы, которые считаются готовыми.
const TILE_ITEMS: Dictionary = {IDs.I.LIGHT_DOOR: [IDs.T.LIGHT_DOOR, IDs.T.LIGHT_DOOR_OPEN]}
## Постройки логики, которые тетрадь запоминает («Запомнить мою схему»), и рабочие места, которые
## слушают луч (ADR-036), и пульт заводного котика: схема хозяйства — тоже схема.
const LOGIC_KINDS: Array[String] = ["Ember", "Lever", "Button", "Shutter", "ColorGlass", "Plate", "Sensor",
		"SignalLamp", "Piano", "Launcher", "Latch", "Delay", "Blinker", "Dispenser", "Mirror", "Mixer", "Prism",
		"Chest", "Burner", "Collector", "Neuron", "Counter", "Dynamite", "AtomBomb", "Screen",
		"Accumulator", "OrderBox", "Rod", "Basket", "Bench", "Cart", "Lumber", "Stall", "Clockwork",
		"WormFeeder", "Oven"]
## Сколько клеток вокруг котика запоминает «Запомнить мою схему» (влево-вправо, вверх, вниз).
const CAPTURE_HALF_W: int = 12
const CAPTURE_UP: int = 10
const CAPTURE_DOWN: int = 2
const CAPTURE_MAX: int = 64
const CHECK_SEC: float = 0.15
const DONE_LINGER: float = 1.6
## Через сколько секунд после «Схема собрана» призрак смотрит на огоньки: последний
## блок только что встал и ещё не знает, светит ли на него солнце.
const TIP_AFTER: float = 0.6
## Свободное место призрак ищет рядом: столько клеток дальше по ходу и столько рядов выше.
const FIT_AHEAD: int = 8
const FIT_UP: int = 3
## Недостроенная схема, к которой призрак встаёт сам (_begun): в ней уже не меньше стольких блоков.
const BEGUN_MIN: int = 4

## Текущий призрак этого процесса (один на игрока).
static var active: GhostPlan = null
## Сколько схем собрано по призраку (проверки).
static var completed: int = 0
## Копии призраков других игроков: пир хозяина → GhostPlan (рисуются здесь, блоки в них ставят все).
static var team: Dictionary = {}
## Хост: призраки игроков сессии — пир → {peer, nick, title, anchor, cells}; их список шлёт всем.
static var shared: Dictionary = {}
## Сколько чужих схем собрано у этого игрока на глазах (проверки).
static var team_completed: int = 0
## Хост: пир → время его последнего GHOST_UP, с (не чаще GHOST_UP_EVERY).
static var _up_at: Dictionary = {}
const GHOST_UP_EVERY: float = 0.25
## Самый большой кадр GHOST_UP (схема из 64 клеток с подписями — около 4,3 КБ).
const GHOST_UP_MAX: int = 16384
## Свой призрак игрок ставит рядом с собой (anchor_for — до FIT_AHEAD клеток): дальше этого
## от его героя хост призрак не принимает — чужой не перегородит стройку на другом конце мира.
const SHARE_REACH: int = 48

var title: String = ""
## Клетки: {c, item, kind, tiles, dir, mode, done}.
var cells: Array = []
## Клетка мира → её запись в cells: рука героя и палец спрашивают призрак каждый тап.
var _by_cell: Dictionary = {}
var _check_t: float = 0.0
var _pulse: float = 0.0
var _done_t: float = -1.0
var _tipped: bool = false
## Копия чужого призрака: пир и ник хозяина (0 и "" — свой призрак этого игрока).
var owner_peer: int = 0
var owner_nick: String = ""
## Подпись копии: схема и угол — пришла та же, копию не пересоздаём.
var _sig: String = ""
## Идёт первая проверка копии: собранная уже тогда схема гаснет молча, без салюта.
var _quiet: bool = false
## Свой призрак: запись для команды — схема и угол (announce_again повторяет её).
var _entry: Dictionary = {}


## Поставить призрак схемы s так, чтобы её левый нижний угол был в клетке anchor
## (нижний ряд схемы — ряд anchor). Старый призрак убирается.
static func start(s: Dictionary, anchor: Vector2i) -> GhostPlan:
	_drop_active()
	var g: GhostPlan = _build(s, anchor)
	active = g
	g._entry = _entry_of(s, anchor)
	g._check()
	_announce(g._entry)
	return g


## Призрак схемы s с углом в anchor — узел в мире, ещё ничей.
static func _build(s: Dictionary, anchor: Vector2i) -> GhostPlan:
	var g: GhostPlan = GhostPlan.new()
	g.title = String(s.get("title", UNTITLED))
	var rows: int = 1
	for c in s.get("cells", []):
		rows = maxi(rows, int(c[1]) + 1)
	for c in s.get("cells", []):
		var item: int = int(c[2])
		var kind: String = kind_of(item)
		if kind == "" and not TILE_ITEMS.has(item):
			continue   # угощение и прочее, что не ставится (яблоко в «Автомате»)
		g.cells.append({"c": anchor + Vector2i(int(c[0]), int(c[1]) - (rows - 1)), "item": item, "kind": kind,
				"dir": int(c[4]) if c.size() > 4 else -1, "mode": int(c[5]) if c.size() > 5 else -1, "done": false})
	for e in g.cells:
		g._by_cell[e["c"]] = e
	g.z_index = 40
	World.add_world_node(g)
	return g


## Где встанет призрак: перед котиком, в ту сторону, куда он смотрит, на его полу. Там
## занято (постройки базы, склон, чужие блоки) — рядом ищется свободное место: дальше по
## ходу, выше, потом с другой стороны. Раньше призрак вставал прямо поверх построек: у
## базы больше половины клеток были «заняты», и собрать схему было нельзя. Совсем тесно —
## туда, где мешает меньше всего. Недостроенная такая же схема рядом (два и больше блоков
## на своих местах) притягивает призрак к себе: стройку можно продолжить.
static func anchor_for(p, s: Dictionary) -> Vector2i:
	var cols: int = 1
	for c in s.get("cells", []):
		cols = maxi(cols, int(c[0]) + 1)
	var feet: Vector2i = World.world_to_cell(p.global_position + Vector2(0.0, Player.SIZE.y * 0.5 - 2.0))
	var begun: Vector2i = _begun(feet, s)
	if begun != NO_CELL:
		return begun
	var facing: int = 1 if p.get("facing") == null or int(p.get("facing")) >= 0 else -1
	var best: Vector2i = _anchor_at(feet, facing, cols, 0, 0)
	var best_cost: int = 1 << 30
	for side in [facing, -facing]:
		for up in FIT_UP + 1:
			for ahead in FIT_AHEAD + 1:
				var a: Vector2i = _anchor_at(feet, side, cols, ahead, up)
				var got: Vector2i = fit(s, a)
				var cost: int = got.x * 1000 + ahead * 2 + up * 5 + (0 if side == facing else 7)
				if got.y >= 2:
					cost -= got.y * 100
				if cost < best_cost:
					best_cost = cost
					best = a
	return best


## Угол схемы s, которая рядом с клеткой feet собрана больше чем наполовину: так «Шахтёр зовёт» встаёт
## на готового «Заводного шахтёра», где бы котик ни стоял. Другие постройки на её клетках не стоят,
## а порода — может: её выкопают. NO_CELL — такой нет.
static func _begun(feet: Vector2i, s: Dictionary) -> Vector2i:
	var rows: int = _rows_of(s)
	var total: int = 0
	var tried: Dictionary = {}
	var best: Vector2i = NO_CELL
	var best_same: int = BEGUN_MIN - 1
	for c in s.get("cells", []):
		var kind: String = kind_of(int(c[2]))
		if kind != "" or TILE_ITEMS.has(int(c[2])):
			total += 1
	for at in World.machines:
		var d: Vector2i = (at - feet).abs()
		if maxi(d.x, d.y) > FIT_AHEAD:
			continue
		var there: String = String(World.machines[at].kind)
		for c in s.get("cells", []):
			if kind_of(int(c[2])) != there:
				continue
			var a: Vector2i = at - Vector2i(int(c[0]), int(c[1]) - (rows - 1))
			if tried.has(a):
				continue
			tried[a] = true
			var same: int = fit(s, a).y
			if same > best_same and same * 2 > total and same < total and not _on_machines(s, a, rows):
				best_same = same
				best = a
	return best


## Стоит ли на клетках схемы s с углом a чужая ей постройка.
static func _on_machines(s: Dictionary, a: Vector2i, rows: int) -> bool:
	for c in s.get("cells", []):
		var at: Vector2i = a + Vector2i(int(c[0]), int(c[1]) - (rows - 1))
		if World.machines.has(at) and String(World.machines[at].kind) != kind_of(int(c[2])):
			return true
	return false


# ------------------------------------------------------------------ К СВОЕЙ ПОСТРОЙКЕ

## Рабочие места, к которым схема пристраивается: у хозяина они уже стоят, и вторая удочка у того же
## пруда ему ни к чему. Сундук не в счёт: их много, и нужного схеме среди них не угадать. Горелка —
## только та, которой схема приказывает (_takes_order): источнику луча годится любая новая.
const JOIN: Array[int] = [IDs.I.WORK_ROD, IDs.I.ORDER_BOX, IDs.I.WORKBENCH, IDs.I.FISH_PAIL, IDs.I.STALL, IDs.I.WORM_FEEDER,
		IDs.I.OVEN]
## Своя постройка дальше стольких клеток от котика — не «здесь». Меньше SHARE_REACH: призрак увидит команда.
const JOIN_REACH: int = 40
## Столько клеток под блок котик ещё расчистит; больше — схема встаёт на свободное место.
const JOIN_BUSY: int = 1
const NO_CELL: Vector2i = Vector2i(-1, -1)
## Ответы _join_cost: так не встанет и схема здесь уже собрана.
const JOIN_NEVER: int = -1
const JOIN_DONE: int = -2
## Выше стольких клеток над рабочим местом блок с земли не поставить.
const JOIN_HIGH: int = 5
## Как схему можно повернуть: как есть, зеркально влево-вправо, вверх-вниз, набок — лучом сверху вниз.
enum Turn { NONE, SIDE, FLIP, DOWN }


## Где и какой стороной встанет призрак схемы s: {s, at, join}. Есть своя удочка, верстак, ящик заказа,
## копилка или прилавок — схема пристраивается к ним, повернувшись так, чтобы ничего не ломать: пруд
## справа — огонёк слева, соседи с обеих сторон — луч сверху. prefer — постройка, о которой был совет.
## Не вышло — свободное место перед котиком (anchor_for), join = NO_CELL.
static func spot_for(p, s: Dictionary, prefer: Vector2i = NO_CELL) -> Dictionary:
	var at: Vector2i = anchor_for(p, s)
	var out: Dictionary = {"s": s, "at": at, "join": NO_CELL}
	var yard: Dictionary = _joins(p, s)
	if yard.is_empty():
		return out
	var me: Vector2i = World.world_to_cell(p.global_position)
	# Начатая такая же схема рядом важнее: её достраивают, а не начинают вторую.
	var begun: Vector2i = fit(s, at)
	var best: int = (JOIN_BUSY + 1) * 1000 - (begun.y * 1000 if begun.y >= 2 else 0)
	var ready: Dictionary = {}
	var found: Array = []
	for how in [Turn.NONE, Turn.SIDE, Turn.FLIP, Turn.DOWN]:
		var v: Dictionary = turned(s, how)
		if v.is_empty():
			continue
		var rows: int = _rows_of(v)
		for c in v["cells"]:
			for spot in yard.get(int(c[2]), []):
				var a: Vector2i = spot - Vector2i(int(c[0]), int(c[1]) - (rows - 1))
				var cost: int = _join_cost(v, a, rows)
				if cost == JOIN_DONE:
					ready[spot] = true
				if cost < 0:
					continue
				var d: Vector2i = (spot - me).abs()
				cost += maxi(d.x, d.y) * 3 + [0, 1, 20, 40][how] - (500 if spot == prefer else 0)
				found.append([cost, {"s": v, "at": a, "join": spot}])
	# Схема у постройки уже собрана, пусть и другим боком, — вторая ей ни к чему.
	for e in found:
		if int(e[0]) < best and not ready.has(e[1]["join"]):
			best = int(e[0])
			out = e[1]
	return out


## Свои постройки рядом с героем p, к которым схема s может пристроиться: предмет → клетки.
static func _joins(p, s: Dictionary) -> Dictionary:
	var want: Dictionary = {}
	for c in s.get("cells", []):
		if JOIN.has(int(c[2])) or (int(c[2]) == IDs.I.BURNER and _takes_order(s, c)):
			want[kind_of(int(c[2]))] = int(c[2])
	var out: Dictionary = {}
	if want.is_empty():
		return out
	var me: Vector2i = World.world_to_cell(p.global_position)
	for at in World.machines:
		var d: Vector2i = (at - me).abs()
		if maxi(d.x, d.y) > JOIN_REACH:
			continue
		var m = World.machines[at]
		if m == null or not is_instance_valid(m) or not want.has(String(m.kind)) or not own(m, p):
			continue
		var item: int = want[String(m.kind)]
		if not out.has(item):
			out[item] = []
		(out[item] as Array).append(at)
	return out


## Кончается ли в клетке c схемы луч: постройка там слушает приказ, а не светит сама.
static func _takes_order(s: Dictionary, c: Array) -> bool:
	for b in s.get("beams", []):
		if int(b[2]) == int(c[0]) and int(b[3]) == int(c[1]):
			return true
	return false


## Своя ли постройка m герою p. У рабочих мест хозяин записан, кормушка — того, чья нора из неё ест,
## горелку и печку помнит тот, кто их поставил (0 — старый мир: в одиночной игре всё своё).
static func own(m, p) -> bool:
	if m is WormFeeder:
		for at in World.machines:
			var d: Vector2i = (at - (m as WormFeeder).cell).abs()
			if maxi(d.x, d.y) > Balance.PET_LINK_CELLS:
				continue
			var home = World.machines[at]
			if home is WormBurrow and is_instance_valid(home) and (home as WormBurrow).mine(p) \
					and (home as WormBurrow).linked_feeder() == m:
				return true
		return false
	if m is Burner or m is Oven:
		var by: int = int(m.placed_by)
		return by == WormPets.uid_of(p) or (by <= 0 and not Net.is_online() and not bool(m.kept))   # kept — печка соседа
	return m.has_method("mine") and int(m.get("owner_uid")) >= 0 and m.mine(p)


static func _rows_of(s: Dictionary) -> int:
	var rows: int = 1
	for c in s.get("cells", []):
		rows = maxi(rows, int(c[1]) + 1)
	return rows


static func _cols_of(s: Dictionary) -> int:
	var cols: int = 1
	for c in s.get("cells", []):
		cols = maxi(cols, int(c[0]) + 1)
	return cols


## Чего стоит пристроить схему s левым нижним углом в a: занятые клетки и перекрытый луч дороже всего,
## дальше — чужая настройка блока, вода и высота. JOIN_NEVER — так нельзя: край мира или рабочее место
## в воздухе; JOIN_DONE — схема там уже собрана.
static func _join_cost(s: Dictionary, a: Vector2i, rows: int) -> int:
	var own: Dictionary = {}
	for c in s["cells"]:
		own[a + Vector2i(int(c[0]), int(c[1]) - (rows - 1))] = c
	var cost: int = 0
	var left: int = 0
	for at in own:
		if not World.in_bounds(at.x, at.y):
			return JOIN_NEVER
		var item: int = int(own[at][2])
		var kind: String = kind_of(item)
		if kind == "" and not TILE_ITEMS.has(item):
			continue
		var m = World.machines.get(at)
		if m != null and is_instance_valid(m):
			if String(m.kind) != kind:
				cost += 1000
				left += 1
			elif dir_of(m) != int(own[at][4]) and int(own[at][4]) >= 0:
				cost += 400
				left += 1
			continue
		left += 1
		cost += 30
		if at.y < a.y - JOIN_HIGH:
			cost += 300
		var tid: int = World.get_tile(at.x, at.y)
		if TILE_ITEMS.has(item) and (TILE_ITEMS[item] as Array).has(tid):
			continue
		if DB.is_liquid(tid):
			cost += 150
		elif tid != IDs.T.AIR:
			cost += 1000
		# Новому рабочему месту нужен пол: к месту в воздухе котик не придёт.
		if JOIN.has(item) and not own.has(at + Vector2i.DOWN) and not World.is_solid_cell(at + Vector2i.DOWN):
			return JOIN_NEVER
		# Над водой блок поставить можно, но достраивать его с берега удобнее на берегу.
		if DB.is_liquid(World.get_tile(at.x, at.y + 1)):
			cost += 15
	if left == 0:
		return JOIN_DONE
	for b in s.get("beams", []):
		var from: Vector2i = a + Vector2i(int(b[0]), int(b[1]) - (rows - 1))
		var to: Vector2i = a + Vector2i(int(b[2]), int(b[3]) - (rows - 1))
		var step: Vector2i = (to - from).sign()
		var at: Vector2i = from + step
		while step != Vector2i.ZERO and at != to and World.in_bounds(at.x, at.y):
			if not own.has(at) and (World.machines.has(at) or World.is_solid_cell(at)):
				cost += 1000
			at += step
	return cost


## Схема s, повёрнутая способом how (Turn): клетки, направления, лучи и веса нейрона. {} — так её не
## повернуть: экран стал бы нечитаемым, лента заводного котика вверх ногами не ходит, а набок ложится
## только схема в один ряд.
static func turned(s: Dictionary, how: int) -> Dictionary:
	if how == Turn.NONE:
		return s
	var w: int = _cols_of(s) - 1
	var h: int = _rows_of(s) - 1
	# Пустые ряды сверху остаются сверху: переворачивается сама схема, а не место над ней.
	var top: int = h
	for c in s.get("cells", []):
		top = mini(top, int(c[1]))
	if (how == Turn.FLIP and h == top) or (how == Turn.DOWN and h > 0):
		return {}
	h += top
	var cells_out: Array = []
	for c in s.get("cells", []):
		var kind: String = kind_of(int(c[2]))
		if kind == "Screen" or (how != Turn.SIDE and kind == "Clockwork") or (how == Turn.DOWN and kind == "Mirror"):
			return {}
		var at: Vector2i = _turn_cell(Vector2i(int(c[0]), int(c[1])), how, w, h)
		var d: int = int(c[4]) if c.size() > 4 else -1
		var mode: int = int(c[5]) if c.size() > 5 else -1
		if kind == "Neuron" and mode >= Neuron.PACKED:
			var got: Array = Neuron.unpacked(mode)
			var weights: PackedInt32Array = PackedInt32Array([0, 0, 0, 0])
			for side in 4:
				weights[_turn_dir(side, how)] = int(got[0][side])
			mode = Neuron.pack(weights, int(got[1]))
		if d >= 0 and not Sketches.DIR_IS_SETTING.has(kind):
			d = (d ^ 1) if Sketches.DIR_IN_PAIRS.has(kind) else _turn_dir(d, how)
		cells_out.append([at.x, at.y, int(c[2]), String(c[3]), d, mode])
	var beams_out: Array = []
	for b in s.get("beams", []):
		var from: Vector2i = _turn_cell(Vector2i(int(b[0]), int(b[1])), how, w, h)
		var to: Vector2i = _turn_cell(Vector2i(int(b[2]), int(b[3])), how, w, h)
		beams_out.append([from.x, from.y, to.x, to.y, int(b[4])])
	var out: Dictionary = s.duplicate()
	out["cells"] = cells_out
	out["beams"] = beams_out
	return out


static func _turn_cell(c: Vector2i, how: int, w: int, h: int) -> Vector2i:
	match how:
		Turn.SIDE:
			return Vector2i(w - c.x, c.y)
		Turn.FLIP:
			return Vector2i(c.x, h - c.y)
		Turn.DOWN:
			return Vector2i(0, c.x)
	return c


## Сторона d (Beams.DIR: 0 вправо, 1 вниз, 2 влево, 3 вверх, 4–7 — диагонали) после поворота how.
static func _turn_dir(d: int, how: int) -> int:
	match how:
		Turn.SIDE:
			return Sketches.MIRROR_DIR[d & 7]
		Turn.FLIP:
			return [0, 3, 2, 1, 7, 6, 5, 4][d & 7]
		Turn.DOWN:
			return [1, 2, 3, 0, 5, 6, 7, 4][d & 7]
	return d


static func _anchor_at(feet: Vector2i, side: int, cols: int, ahead: int, up: int) -> Vector2i:
	if side >= 0:
		return Vector2i(feet.x + 2 + ahead, feet.y - up)
	return Vector2i(feet.x - 2 - ahead - (cols - 1), feet.y - up)


## Как схема s ляжет левым нижним углом в anchor: (сколько клеток заняты чужим,
## сколько блоков схемы уже стоят на своих местах).
static func fit(s: Dictionary, anchor: Vector2i) -> Vector2i:
	var rows: int = 1
	for c in s.get("cells", []):
		rows = maxi(rows, int(c[1]) + 1)
	var busy: int = 0
	var same: int = 0
	for c in s.get("cells", []):
		var item: int = int(c[2])
		var kind: String = kind_of(item)
		if kind == "" and not TILE_ITEMS.has(item):
			continue
		var at: Vector2i = anchor + Vector2i(int(c[0]), int(c[1]) - (rows - 1))
		if not World.in_bounds(at.x, at.y):
			busy += 1
			continue
		var tid: int = World.get_tile(at.x, at.y)
		if World.machines.has(at):
			if String(World.machines[at].kind) == kind:
				same += 1
			else:
				busy += 1
		elif TILE_ITEMS.has(item) and (TILE_ITEMS[item] as Array).has(tid):
			same += 1
		elif tid != IDs.T.AIR and not DB.is_liquid(tid):
			busy += 1
	return Vector2i(busy, same)


static func stop() -> void:
	if _drop_active():
		_announce({})


## Убрать свой призрак без слов команде (его тут же сменит новый). true — он был.
static func _drop_active() -> bool:
	var had: bool = active != null and is_instance_valid(active)
	if had:
		active.queue_free()
	active = null
	return had


## Есть ли живой призрак — свой или чужой: рука героя спрашивает клетки только тогда.
static func any() -> bool:
	if active != null and is_instance_valid(active):
		return true
	for g in team.values():
		if g != null and is_instance_valid(g):
			return true
	return false


## Призрак, которому принадлежит клетка c: свой — первым, потом копии чужих. null — ничей.
static func ghost_at(c: Vector2i) -> GhostPlan:
	if active != null and is_instance_valid(active) and active._by_cell.has(c):
		return active
	for g in team.values():
		if g != null and is_instance_valid(g) and (g as GhostPlan)._by_cell.has(c):
			return g
	return null


# ------------------------------------------------------------------ КОМАНДА (СЕТЬ)

## Запись своего призрака для команды: схема s с углом anchor.
static func _entry_of(s: Dictionary, anchor: Vector2i) -> Dictionary:
	return {"title": String(s.get("title", UNTITLED)).left(40), "anchor": [anchor.x, anchor.y],
			"cells": (s.get("cells", []) as Array).duplicate(true)}


## Сказать команде о своём призраке: entry — схема и угол (_entry_of); {} — призрак убран.
## Хост кладёт его в список сам, клиент шлёт хосту GHOST_UP.
static func _announce(entry: Dictionary) -> void:
	if not Net.is_online():
		return
	if Net.is_host():
		share(1, entry)
	else:
		Net.send(NetCodec.Msg.GHOST_UP, var_to_bytes(entry))


## Хост открыл мир для сети, а свой призрак уже стоит (стройка посреди игры): команде — о нём.
static func announce_again() -> void:
	if active != null and is_instance_valid(active) and active._done_t < 0.0 and not active._entry.is_empty():
		_announce(active._entry)


## Хост: призрак игрока peer (entry — схема и угол; {} — убран) — в список и всем. Название —
## свой текст игрока: фильтр чата, а где своего текста нет — слова тетради (SchemeBook.tame).
static func share(peer: int, entry: Dictionary) -> void:
	if not Net.is_host():
		return
	var anchor: Vector2i = Vector2i(-1, -1)
	var a = entry.get("anchor", [])
	if a is Array and (a as Array).size() >= 2:
		anchor = Vector2i(int(a[0]), int(a[1]))
	var c: Dictionary = {}
	if not entry.is_empty() and anchor.x >= 0 and anchor.y >= 0 and anchor.x < World.W and anchor.y < World.H:
		c = SchemeBook.tame({"title": entry.get("title", UNTITLED), "cells": entry.get("cells", [])}, NetChat.free_text())
	if c.is_empty():
		if not shared.has(peer):
			return
		shared.erase(peer)
	else:
		var nick: String = String(Net.peers.get(peer, {}).get("nick", ""))
		shared[peer] = {"peer": peer, "nick": nick, "title": c["title"], "anchor": [anchor.x, anchor.y], "cells": c["cells"]}
	Net.send(NetCodec.Msg.GHOSTS, var_to_bytes(shared.values()))
	set_team(shared.values())


## Хост: GHOST_UP от клиента sender. Призрак ставят рядом с собой: дальше SHARE_REACH клеток от
## героя хост его не принимает; чаще GHOST_UP_EVERY — тоже.
static func on_up(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_host() or sender == 1 or payload.size() > GHOST_UP_MAX:
		return
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	if now - float(_up_at.get(sender, -1.0e9)) < GHOST_UP_EVERY:
		return
	if _up_at.size() > 256:
		_up_at.clear()
	_up_at[sender] = now
	var v = bytes_to_var(payload)
	if not (v is Dictionary):
		return
	var entry: Dictionary = v
	if not entry.is_empty():
		var hero: Player = null
		for p in Game.players:
			if is_instance_valid(p) and p.peer_id == sender and p.net_role == Player.NetRole.PROXY:
				hero = p
		var a = entry.get("anchor", [])
		if hero == null or not (a is Array) or (a as Array).size() < 2:
			return
		var at: Vector2i = World.world_to_cell(hero.global_position)
		if absi(int(a[0]) - at.x) > SHARE_REACH or absi(int(a[1]) - at.y) > SHARE_REACH:
			return
	share(sender, entry)


## Хост: список призраков — новому игроку после снимка мира.
static func net_team_to(peer: int) -> void:
	if Net.is_host() and not shared.is_empty():
		Net.send(NetCodec.Msg.GHOSTS, var_to_bytes(shared.values()), peer)


## Хост: игрок ушёл — его призрак тоже.
static func peer_gone(peer: int) -> void:
	_up_at.erase(peer)
	share(peer, {})


## Список призраков команды (с хоста или свой у хоста): копии чужих — по нему. Свой призрак
## этого игрока в списке тоже есть — его пропускаем. Пришла та же схема на том же месте —
## копия остаётся как была (с погашенными клетками).
static func set_team(list) -> void:
	var me: int = Net.my_id()
	var seen: Dictionary = {}
	if list is Array:
		for v in list:
			if not (v is Dictionary):
				continue
			var peer: int = int((v as Dictionary).get("peer", 0))
			if peer <= 0 or peer == me or seen.has(peer):
				continue
			seen[peer] = true
			var sig: String = str([v.get("title", ""), v.get("anchor", []), v.get("cells", [])]).md5_text()
			var have = team.get(peer)
			if have != null and is_instance_valid(have) and (have as GhostPlan)._sig == sig:
				continue
			if have != null and is_instance_valid(have):
				(have as GhostPlan).queue_free()
			team.erase(peer)
			var g: GhostPlan = _copy(v, peer, sig)
			if g != null:
				team[peer] = g
	for peer in team.keys():
		if not seen.has(peer):
			var g = team[peer]
			if g != null and is_instance_valid(g):
				(g as GhostPlan).queue_free()
			team.erase(peer)


## Копия чужого призрака по записи списка. Хост мог быть чужим или старым: схему проверяем сами
## (SchemeBook.tame). Уже собранная схема — копии нет (null): салют был у её хозяина.
static func _copy(v: Dictionary, peer: int, sig: String) -> GhostPlan:
	var a = v.get("anchor", [])
	if not (a is Array) or (a as Array).size() < 2:
		return null
	var c: Dictionary = SchemeBook.tame({"title": v.get("title", UNTITLED), "cells": v.get("cells", [])}, NetChat.free_text())
	if c.is_empty():
		return null
	var g: GhostPlan = _build(c, Vector2i(int(a[0]), int(a[1])))
	g.owner_peer = peer
	g.owner_nick = String(v.get("nick", "")).left(24)
	g._sig = sig
	g._quiet = true
	g._check()
	g._quiet = false
	if g.pending() == 0:
		g.queue_free()
		return null
	return g


## Конец сессии: копии чужих призраков и список хоста — прочь, свой призрак остаётся.
static func team_reset() -> void:
	for g in team.values():
		if g != null and is_instance_valid(g):
			(g as GhostPlan).queue_free()
	team.clear()
	shared.clear()
	_up_at.clear()


## «1 блок», «3 блока», «12 блоков» — на языке игрока («3 blocks»): для ленты и окна.
static func blocks(n: int) -> String:
	return "%d %s" % [n, Lore._plural(n, PackedStringArray(["блок", "блока", "блоков"]))]


## «7 блоков» по-русски на любом языке: так число блоков записано в схему — её название и
## строка уходят в профиль, в мир и в код другу. Показ — blocks() через line_shown/title_shown.
static func blocks_key(n: int) -> String:
	return "%d %s" % [n, Tr.n_source(n, BLOCK_FORMS)]


## Вид постройки предмета ("" — ставится не постройкой).
static func kind_of(item: int) -> String:
	var place: String = DB.item_place(item)
	return place.substr(8) if place.begins_with("machine:") else ""


## Сколько клеток заняты не тем (порода или другая постройка) — их сначала освободить.
func blocked() -> int:
	var n: int = 0
	for e in cells:
		if not bool(e["done"]) and _blocked(e):
			n += 1
	return n


func _blocked(e: Dictionary) -> bool:
	var c: Vector2i = e["c"]
	if World.machines.has(c):
		return String(World.machines[c].kind) != String(e["kind"])
	# Вода и лава не мешают: блок ставится и в них (Player.place_denial).
	var tid: int = World.get_tile(c.x, c.y)
	return tid != IDs.T.AIR and not DB.is_liquid(tid) and not TILE_ITEMS.has(int(e["item"]))


## Клетка c живого призрака: её запись и «занята» ли она чужим — {item, kind, done, busy}.
## {} — призрака нет или клетка не его. Спрашивают рука героя (Player._ghost_input) и
## палец (TouchControls): какой блок сюда нужен и можно ли его ставить.
static func cell_entry(c: Vector2i) -> Dictionary:
	var g: GhostPlan = ghost_at(c)
	if g == null:
		return {}
	var e = g._by_cell.get(c)
	if e == null:
		return {}
	return {"item": int(e["item"]), "kind": String(e["kind"]), "done": bool(e["done"]),
			"busy": not bool(e["done"]) and g._blocked(e), "by": g.owner_nick}


## Каких блоков схемы s не хватает в рюкзаке inv: предмет → сколько (с учётом того, что
## уже стоит в клетках живого призрака).
static func missing(s: Dictionary, inv) -> Dictionary:
	var need: Dictionary = {}
	for c in s.get("cells", []):
		var item: int = int(c[2])
		if kind_of(item) == "" and not TILE_ITEMS.has(item):
			continue
		need[item] = int(need.get(item, 0)) + 1
	if active != null and is_instance_valid(active):
		for e in active.cells:
			if bool(e["done"]) and need.has(int(e["item"])):
				need[int(e["item"])] = int(need[int(e["item"])]) - 1
	var out: Dictionary = {}
	for item in need:
		var lack: int = int(need[item]) - int(inv.count_of(int(item)))
		if lack > 0:
			out[int(item)] = lack
	return out


## Мастерская (docs/adr/0011-workshop.md, этап М3): поставить схему целиком. В свободные
## клетки блоки встают даром, сразу повёрнутые и настроенные, огоньки — с углём: схема
## работает и ночью, и под крышей. Клетки, занятые чужим, и клетка, где стоит сам котик,
## остаются призраками: освободил — нажал на призрак — блок встал. Возвращает, сколько
## блоков встало. Только мастерская: она одиночная, постройки ставит этот же процесс.
func build_all(p = null) -> int:
	if not Game.creative:
		return 0
	var n: int = 0
	for e in cells:
		if bool(e["done"]) or _blocked(e):
			continue
		var c: Vector2i = e["c"]
		if p != null and is_instance_valid(p) and p.has_method("_cell_hits_hero") and p._cell_hits_hero(c):
			continue
		if TILE_ITEMS.has(int(e["item"])):
			var tiles: Array = TILE_ITEMS[int(e["item"])]
			if not tiles.has(World.get_tile(c.x, c.y)):
				World.set_tile(c.x, c.y, int(tiles[0]))
				n += 1
		elif not World.machines.has(c) and MachineBase.place_machine(String(e["kind"]), c):
			n += 1
			var m = World.machines.get(c)
			if m is Ember:
				(m as Ember).add_coal(Balance.EMBER_FUEL_MAX)
	_check()
	return n


## Сколько клеток ещё ждут блока.
func pending() -> int:
	var n: int = 0
	for e in cells:
		if not bool(e["done"]):
			n += 1
	return n


func _process(delta: float) -> void:
	_pulse += delta
	if _done_t >= 0.0:
		_done_t += delta
		if _done_t > TIP_AFTER and not _tipped:
			_tipped = true
			var tip: String = fuel_tip()
			if tip != "":
				Game.notify(tip, Color(1.0, 0.86, 0.45), IDs.I.COAL)
		if _done_t > DONE_LINGER:
			if active == self:
				active = null
				_announce({})   # собрана — команде её больше не показывать
			if owner_peer != 0 and team.get(owner_peer) == self:
				team.erase(owner_peer)
			queue_free()
		queue_redraw()
		return
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = CHECK_SEC
		_check()
	queue_redraw()


## Клетки, где уже стоит нужное: настроить (один раз) и погасить. Все — праздник.
func _check() -> void:
	for e in cells:
		if bool(e["done"]):
			continue
		var c: Vector2i = e["c"]
		var ok: bool = false
		if TILE_ITEMS.has(int(e["item"])):
			ok = (TILE_ITEMS[int(e["item"])] as Array).has(World.get_tile(c.x, c.y))
		else:
			var m = World.machines.get(c)
			ok = m != null and is_instance_valid(m) and String(m.kind) == String(e["kind"])
			if ok and (int(e["dir"]) >= 0 or int(e["mode"]) >= 0):
				if owner_peer == 0:
					setup_cell(c, int(e["dir"]), int(e["mode"]))
				elif Net.is_authority():
					# Блок в чужом призраке настраивает хост — сам, без команды: клиент, чей это
					# призрак, попросит о том же (SETUP), но настроено будет уже.
					configure(m, int(e["dir"]), int(e["mode"]))
		if ok:
			e["done"] = true
			if not _quiet:
				UI.flash_ring(World.cell_to_world(c), Color(0.6, 1.0, 0.7))
	if pending() == 0 and not cells.is_empty() and _done_t < 0.0:
		_done_t = 0.0
		if _quiet:
			_done_t = DONE_LINGER   # копия уже собранной схемы — молча прочь
			return
		if owner_peer != 0:
			team_completed += 1
			_tipped = true   # про уголь огонькам скажут хозяину схемы
			Game.notify(tr("Схема «%s» котика %s собрана! Включай и пробуй.") % [title_shown(title), owner_nick], Color(0.6, 1.0, 0.7))
			Sfx.play("fanfare", -10.0)
			return
		completed += 1
		Game.notify(tr("Схема «%s» собрана! Включай и пробуй.") % title_shown(title), Color(0.6, 1.0, 0.7))
		Sfx.play("fanfare", -6.0)
		if is_instance_valid(Game.local_player):
			Game.local_player.reactions.cheer()
		var at: Vector2 = World.cell_to_world(cells[0]["c"]) + Vector2(0.0, -48.0)
		if UI.fireworks != null and is_instance_valid(UI.fireworks):
			UI.fireworks.burst(at, randi() & 0xFF)


## Чего не хватает огонькам собранной схемы ("" — всё горит и запас есть). Схема без
## огня «мертва», а почему — не видно: ночью и под крышей огоньку нужен уголь.
func fuel_tip() -> String:
	var dark: int = 0
	var sun_only: int = 0
	var day_only: bool = false
	for e in cells:
		var m = World.machines.get(e["c"])
		if m is BeamSensor and (m as BeamSensor).dir == 0:
			day_only = true   # луч нужен только днём, а днём он от солнца
		if not (m is Ember):
			continue
		var em: Ember = m
		if not em.lit():
			dark += 1
		elif Net.is_authority() and em.coal <= 0 and em.burn_left <= 0.0:
			sun_only += 1
	if dark > 0:
		return tr("Огонёк не горит — схема ждёт. Возьми уголь в лапу и нажми E у огонька")
	if sun_only > 0 and not day_only:
		return tr("Огонёк горит от солнца. На ночь и под крышей дай ему уголь: уголь в лапу и E")
	return ""


## Настроить постройку в клетке c как на схеме: направление dir и режим mode (−1 — не
## трогать). Одиночная и хост — сразу; клиент просит хоста (InvOp.SETUP).
static func setup_cell(c: Vector2i, dir: int, mode: int) -> void:
	if Net.is_authority():
		configure(World.machines.get(c), dir, mode)
		return
	if mode >= LightScreen.PACKED and World.machines.get(c) is LightScreen:
		LightScreen.send_setup(c, dir, mode)
		return
	# Выученный нейрон: режим — веса и порог (Neuron.pack), в байт SETUP они не влезают.
	# Направление — командой SETUP, веса и порог — теми же командами, что шлёт окно нейрона.
	var trained: bool = mode >= Neuron.PACKED and World.machines.get(c) is Neuron
	InvOps.send(NetCodec.InvOp.SETUP, {"cell": NetCodec.cell_idx(c), "dir": dir & 0xFF,
			"mode": 0xFF if trained else mode & 0xFF})
	if not trained:
		return
	var got: Array = Neuron.unpacked(mode)
	for side in 4:
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(c), "act": Neuron.ACT_WEIGHT,
				"arg": Neuron.weight_arg(side, int(got[0][side]))})
	InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(c), "act": Neuron.ACT_THRESHOLD,
			"arg": int(got[1]) - Neuron.T_MIN})


## Хост и одиночная: направление и режим постройки (заслонка — «ДА»/«НЕ», огонёк и
## стекло — цвет, пульт — готовая лента). Чужие значения не принимаются.
static func configure(m, dir: int, mode: int) -> void:
	if m == null or not is_instance_valid(m) or not (m is MachineBase):
		return
	var mb: MachineBase = m
	# Постройку соседа по ярмарке призрак не перенастраивает: иначе схема, наложенная на её двор,
	# погасила бы замок копилки или повернула датчик.
	if mb.permanent and Game.fair.sites.site_at(mb.cell) != 0:
		return
	if dir >= 0 and dir < 0xFF and mb.can_turn:
		var n: int = mb.turn_steps if mb.turn_steps > 1 else 4
		var d: int = posmod(dir, n)
		if d != mb.dir:
			mb.dir = d
			mb._on_turned()
			mb.queue_redraw()
	if mb is LightScreen:
		(mb as LightScreen).unpack(dir, mode)   # что на экране: точки, цвет и таблица печати
		return
	if mb is Neuron and mode >= Neuron.PACKED:
		(mb as Neuron).unpack(mode)   # выученный нейрон из схемы: веса и порог
		return
	if mb is Mirror:
		(mb as Mirror).set_half(mode == 1)   # обычное зеркало в схеме — без режима (−1)
		return
	if mode < 0 or mode >= 0xFF:
		return
	if mb is Shutter:
		(mb as Shutter).set_mode(mode)
	elif mb is Ember and Ember.COLORS.has(mode):
		(mb as Ember).set_color(mode)
	elif mb is ColorGlass and mode >= 1 and mode <= 7:
		(mb as ColorGlass).set_filter(mode)
	elif mb is ClockworkConsole:
		(mb as ClockworkConsole).set_starter(mode)


## «Запомнить мою схему»: постройки логики и двери на луче вокруг клетки center —
## схема тетради (клетки от левого верхнего угла, направления и режимы, лучи).
## {} — рядом ничего нет.
static func capture(center: Vector2i, by: String) -> Dictionary:
	var found: Array = []
	var lo: Vector2i = Vector2i(1 << 20, 1 << 20)
	var hi: Vector2i = Vector2i(-1, -1)
	for y in range(center.y - CAPTURE_UP, center.y + CAPTURE_DOWN + 1):
		for x in range(center.x - CAPTURE_HALF_W, center.x + CAPTURE_HALF_W + 1):
			if not World.in_bounds(x, y) or found.size() >= CAPTURE_MAX:
				continue
			var c: Vector2i = Vector2i(x, y)
			var m = World.machines.get(c)
			var row: Array = []
			if m != null and is_instance_valid(m) and LOGIC_KINDS.has(String(m.kind)):
				var item: int = MachineBase.machine_item_id(String(m.kind))
				if item == IDs.I.NONE:
					continue
				row = [x, y, item, label_of(m), dir_of(m), mode_of(m)]
			else:
				var t: int = World.get_tile(x, y)
				if t == IDs.T.LIGHT_DOOR or t == IDs.T.LIGHT_DOOR_OPEN:
					row = [x, y, IDs.I.LIGHT_DOOR, "", -1, -1]
			if row.is_empty():
				continue
			found.append(row)
			lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
			hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
	if found.is_empty():
		return {}
	for row in found:
		row[0] = int(row[0]) - lo.x
		row[1] = int(row[1]) - lo.y
	var beams: Array = []
	if World.beams != null:
		for sg in World.beams.segments:
			var a: Vector2i = sg["from"]
			var b: Vector2i = sg["to"]
			# Луч, что начинается в схеме и уходит за неё, — до края схемы.
			if not _inside(a, lo, hi):
				continue
			b = Vector2i(clampi(b.x, lo.x, hi.x), clampi(b.y, lo.y, hi.y))
			if a != b:
				beams.append([a.x - lo.x, a.y - lo.y, b.x - lo.x, b.y - lo.y, int(sg["color"]) & 7])
				if beams.size() >= 24:
					break
	return {"title": "", "line": auto_line(by, found.size()), "cells": found,
			"beams": beams, "by": by, "steps": Array(AUTO_STEPS)}


## Шаги, которые тетрадь сама пишет в запомненную схему (ключи: показ переводит их сам).
# i18n: таблица
const AUTO_STEPS: Array[String] = [
	"Нажимай на призраки — нужный блок встанет и настроится сам.",
	"Огоньку нужен уголь или солнце.", "Нажми, включи, наступи — и смотри, что будет."]

## Слова, которые тетрадь сама пишет в схему, — русские ключи на любом языке: схема уходит в
## профиль, в мир и в код другу, и по ним тетрадь узнаёт свои слова (SchemeBook.own_title,
## SchemeBook.tame). Показ переводит их сам: title_shown, line_shown, label_shown.
# i18n: таблица
const UNTITLED: String = "Схема"
# i18n: таблица
const TITLE_MINE: String = "Моя схема %d"
# i18n: таблица
# TRANSLATORS: название схемы, вставленной по коду друга; повтор получает номер: «Схема друга 2»
const TITLE_FRIEND: String = "Схема друга"
# i18n: таблица
# TRANSLATORS: название схемы без своего названия; %s — «7 блоков»
const TITLE_BLOCKS: String = "Схема на %s"
# i18n: таблица
# TRANSLATORS: строка «что это» запомненной схемы: «Схема котика Мурзик: 7 блоков.»
const LINE_BY: String = "Схема котика %s: %s."
# i18n: таблица
const LINE_PLAIN: String = "Схема: %s."
const BLOCK_FORMS: Array = ["блок", "блока", "блоков"]   # i18n: нет — ключ схемы, русские формы


## Строка «что это» запомненной схемы: её тетрадь пишет сама — ключом (line_shown).
static func auto_line(by: String, n: int) -> String:
	return LINE_BY % [by, blocks_key(n)] if by != "" else LINE_PLAIN % blocks_key(n)


static var _shown_re: Dictionary = {}


static func _re(key: String, pattern: String) -> RegEx:
	if not _shown_re.has(key):
		var r: RegEx = RegEx.new()
		r.compile(pattern)
		_shown_re[key] = r
	return _shown_re[key]


## Название схемы на языке игрока. Свои слова тетради («Моя схема 3», «Схема друга 2»,
## «Схема на 7 блоков», «Схема», встроенные страницы) переводим; название игрока и слова
## каталога docs/schemes остаются как написаны.
static func title_shown(t: String) -> String:
	var m: RegExMatch = _re("title", "^(Моя схема (\\d{1,3})|Схема друга|Схема на (\\d{1,2}) блок(а|ов)?)( \\d{1,3})?$").search(t)   # i18n: нет
	if m == null:
		return Tr.s(t)
	var tail: String = m.get_string(5)
	if m.get_string(2) != "":
		return Tr.s(TITLE_MINE) % int(m.get_string(2)) + tail
	if m.get_string(3) != "":
		return Tr.s(TITLE_BLOCKS) % blocks(int(m.get_string(3))) + tail
	return Tr.s(TITLE_FRIEND) + tail


## Строка «что это» на языке игрока: строку, которую тетрадь пишет сама, переводим (и ту,
## что успела записаться с английским «7 blocks»), свою строку игрока — нет.
static func line_shown(line: String) -> String:
	var m: RegExMatch = _re("line", "^Схема котика (.+): (\\d{1,3}) (блок(а|ов)?|blocks?)\\.$").search(line)   # i18n: нет
	if m != null:
		return Tr.s(LINE_BY) % [m.get_string(1), blocks(int(m.get_string(2)))]
	m = _re("plain", "^Схема: (\\d{1,3}) (блок(а|ов)?|blocks?)\\.$").search(line)   # i18n: нет
	if m != null:
		return Tr.s(LINE_PLAIN) % blocks(int(m.get_string(1)))
	return Tr.s(line)


## Подпись клетки на языке игрока: «ДА» — «YES», «ДО» — «C», «0,5 с» — «0.5 s», «осн. 2» —
## «base 2»; «≥3» и стрелка — как есть.
static func label_shown(tag: String) -> String:
	if tag == "":
		return ""
	var shown: String = Tr.s(tag)
	if shown != tag:
		return shown
	var m: RegExMatch = _re("secs", "^(\\d{1,2})(,(\\d))? с$").search(tag)   # i18n: нет
	if m != null:
		var num: String = m.get_string(1) + ("." + m.get_string(3) if m.get_string(3) != "" else "")
		return Tr.decimal(num) + " " + Tr.s("с", "секунды")
	m = _re("base", "^осн\\. ?(\\d{1,2})$").search(tag)   # i18n: нет
	if m != null:
		return Tr.s("осн. %d") % int(m.get_string(1))
	return tag


## Подписи клеток, которые ставит сама игра (label_of и встроенные страницы тетради).
# i18n: таблица
# TRANSLATORS: подпись клетки в тетради схем: режим заслонки «ДА»/«НЕ», режим датчика — заглавными, коротко
const LABELS: Array[String] = ["ДА", "НЕ", "ДЕНЬ", "НОЧЬ", "ВРАГ", "ЯЩИК", "ЧУЖОЙ", "ПУСТО", "ГОНКА", "→", "×2"]
static var _label_re: RegEx = null


## Подпись клетки — из тех, что ставит сама игра? В схеме из чужих рук (код друга, тетрадь
## мира) подпись может быть чем угодно: шесть знаков на клетку, шестьдесят четыре клетки —
## это письмо мимо фильтра чата. Чужая подпись не показывается.
static func label_ok(text: String) -> bool:
	if text == "" or LABELS.has(text) or MeowPiano.NOTES.has(text):
		return true
	if _label_re == null:
		_label_re = RegEx.new()
		# «≥3» — порог нейрона, «0,5 с» и «2 с» — задержка и мигалка, «осн. 2» — основание счётчика.
		_label_re.compile("^(≥\\d{1,2}|\\d{1,2}(,\\d)? с|осн\\. ?\\d{0,2})$")   # i18n: нет
	return _label_re.search(text) != null


static func _inside(c: Vector2i, lo: Vector2i, hi: Vector2i) -> bool:
	return c.x >= lo.x and c.y >= lo.y and c.x <= hi.x and c.y <= hi.y


## Подпись клетки в тетради: режим заслонки, нота, задержка, режим датчика.
static func label_of(m) -> String:
	if m is Shutter:
		return "ДА" if (m as Shutter).mode == Shutter.MODE_YES else "НЕ"   # i18n: нет — ключ подписи
	if m is Mirror and (m as Mirror).half:
		return "×2"
	if m is MeowPiano:
		return MeowPiano.NOTES[posmod(int(m.dir), MeowPiano.NOTES.size())]
	if m is BeamDelay:
		return seconds_key((m as BeamDelay).seconds())
	if m is BeamBlinker:
		return seconds_key(float((m as BeamBlinker).half_ticks()) / float(Balance.LOGIC_HZ))
	if m is BeamSensor:
		return BeamSensor.MODES[posmod(int(m.dir), BeamSensor.MODES.size())]   # ключ подписи — режим датчика
	if m is Neuron:
		return "≥%d" % (m as Neuron).threshold   # порог: сколько «за» нужно, чтобы загореться
	if m is BeamCounter:
		return "осн. %d" % (m as BeamCounter).base()   # i18n: нет — ключ подписи: основание, сколько цифр у разряда
	return ""


## Подпись секунд в схеме — «0,5 с» на любом языке: схема уходит в профиль, в мир и в код
## другу, а подписи сверяет label_ok. Показ переводит её сам.
static func seconds_key(secs: float) -> String:
	return ("%.1f с" % secs).replace(".", ",")   # i18n: нет — подпись схемы, ключ


## Направление в клетке схемы: −1 — у постройки его нет. У экрана — верхние строки точек.
static func dir_of(m) -> int:
	if m is LightScreen:
		return LightScreen.pack_top((m as LightScreen).shown())
	return int(m.dir) if m.can_turn else -1


static func mode_of(m) -> int:
	if m is LightScreen:
		var s: LightScreen = m
		return LightScreen.pack_rest(s.shown(), s.color, s.abc)
	if m is Shutter:
		return (m as Shutter).mode
	if m is Ember:
		return (m as Ember).color
	if m is ColorGlass:
		return (m as ColorGlass).filter
	if m is Mirror:
		return 1 if (m as Mirror).half else -1
	if m is Neuron:
		return (m as Neuron).packed()
	if m is ClockworkConsole:
		return (m as ClockworkConsole).starter()
	return -1


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var a: float = 0.72 + 0.14 * sin(_pulse * 4.0)
	var fade: float = 1.0 if _done_t < 0.0 else clampf(1.0 - _done_t / DONE_LINGER, 0.0, 1.0)
	var busy_n: int = 0
	for e in cells:
		if bool(e["done"]):
			continue
		var c: Vector2i = e["c"]
		var at: Vector2 = World.cell_to_world(c)
		var r: Rect2 = Rect2(at - Vector2(8.0, 8.0), Vector2(16.0, 16.0))
		var blocked: bool = _blocked(e)
		if blocked:
			busy_n += 1
		# Свой призрак — в голубой рамке, чужой (копия призрака товарища) — в золотистой.
		var tint: Color = Color(0.7, 0.95, 1.0) if owner_peer == 0 else Color(1.0, 0.86, 0.5)
		var edge: Color = Color(1.0, 0.45, 0.4, 0.95) if blocked else Color(tint, a + 0.2)
		# Тёмная подложка: на светлом небе полупрозрачная иконка без неё терялась.
		draw_rect(r, (Color(0.35, 0.05, 0.05, 0.4) if blocked else Color(0.04, 0.1, 0.18, 0.42)) * Color(1, 1, 1, fade))
		var tex: Texture2D = DB.item_texture(int(e["item"]))
		if tex != null:
			draw_texture_rect(tex, r.grow(-2.0), false, Color(1, 1, 1, (0.35 if blocked else a) * fade))
		# Пунктирная рамка: по 3 px через 2.
		for k in 4:
			var x0: float = r.position.x + float(k) * 4.0
			draw_rect(Rect2(x0, r.position.y, 2.0, 1.0), edge)
			draw_rect(Rect2(x0, r.end.y - 1.0, 2.0, 1.0), edge)
			var y0: float = r.position.y + float(k) * 4.0
			draw_rect(Rect2(r.position.x, y0, 1.0, 2.0), edge)
			draw_rect(Rect2(r.end.x - 1.0, y0, 1.0, 2.0), edge)
		# Стрелка направления для тех, у кого оно — сторона света (огонёк, раздатчик).
		if int(e["dir"]) >= 0 and (e["kind"] == "Ember" or e["kind"] == "Dispenser" or e["kind"] == "Neuron"):
			var dv: Vector2 = Vector2(Beams.DIR[int(e["dir"]) & 3])
			draw_rect(Rect2(at + dv * 6.0 - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), Color(1.0, 0.86, 0.45, a + 0.2))
	if _done_t < 0.0 and not cells.is_empty():
		var top: Vector2 = World.cell_to_world(cells[0]["c"])
		var low: float = top.y
		var busy_place: bool = false
		for e in cells:
			var w: Vector2 = World.cell_to_world(e["c"])
			top = Vector2(minf(top.x, w.x), minf(top.y, w.y))
			low = maxf(low, w.y)
			busy_place = busy_place or (bool(e["done"]) and JOIN.has(int(e["item"])))
		var line: String = tr("%s · осталось %d") % [title_shown(title), pending()]
		if owner_peer != 0:
			# Чей призрак — над ним: ставить в него можно всем, но строит его товарищ.
			line = tr("%s строит «%s» · осталось %d") % [owner_nick, title_shown(title), pending()]
		if busy_n > 0:
			line += tr(" · занято %d") % busy_n
		# Обводка: надпись читается и на светлом небе, и на тёмной породе.
		var where: Vector2 = Vector2(top.x - 8.0, top.y - 13.0)
		if busy_place:
			where.y = low + 17.0   # над рабочим местом — имя работника и что он делает
		draw_string_outline(font, where, line, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 2, Color(0.03, 0.06, 0.1, 0.9))
		draw_string(font, where, line, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.85, 0.97, 1.0))

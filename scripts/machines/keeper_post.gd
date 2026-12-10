class_name KeeperPost
extends MachineBase
## Пост хранителя мира (docs/adr/0009-living-universe.md, этап К1 «лапы»). Табличка с лапкой
## у сундука хранителя; у неё живёт котик-хранитель — её и рисует сама постройка, как рабочее
## место рисует работника. Моба нет, клиенту — хвост net_state.
##
## Что делает хранитель (считает хост):
##   * раз в SCAN_EVERY секунд сверяет мир с эталоном (KeeperRules): постройки файла мира и
##     области устава, которые он держит;
##   * нашёл поломку — берёт из своего сундука нужные блоки (до carry штук), идёт к ней по
##     дороге (WorkerPath, как работник) и чинит по блоку за 1 / pace секунд всё, до чего
##     достаёт с места (REACH клеток): ставит недостающее, чужое снимает и уносит;
##   * вернулся — складывает находки и лишнее в сундук и идёт дальше;
##   * блоков нет — ждёт подвоза (supply блоков в минуту появляется в сундуке само) или
##     помощи: игрок может положить блоки в сундук;
##   * здоровается с героем, который подошёл, и говорит, что делает, — фразами устава.
##
## Чего не делает: не трогает клетки вне эталона и постройки игроков; не ставит блок в
## клетку, где стоит герой; не дерётся и урона не получает. Постройку нельзя забрать.

enum St { HOME, GO, FIX, BACK, WAIT }

## Хвост net_state после базы: состояние u8 · цель ходки dx, dy s16 · что несёт (тайл) u8 ·
## случай фразы u8 · номер фразы u8 · счётчик фраз u8. Доля пути — в progress базы.
const NET_TAIL: int = 9
## Где хранитель стоит у поста: ноги, px от середины клетки.
const HOME: Vector2 = Vector2(-11.0, 8.0)
## Сверка мира с эталоном, с.
const SCAN_EVERY: float = 2.0
## С места чинит клетки не дальше стольких клеток от цели ходки.
const REACH: int = 4
## Поломок в одной сверке разбирает не больше стольких (остальные — в следующую).
const SCAN_MAX: int = 96
## Здоровается с героем ближе стольких px и не чаще раза в столько секунд.
const HELLO_DIST: float = 72.0
const HELLO_EVERY: float = 45.0
## О нехватке блоков напоминает не чаще, с.
const WAIT_SAY_EVERY: float = 30.0
const SAY_TIME: float = 5.0
const SAY_COLS: int = 26
## Клетку, занятую героем, обходит столько раз, потом оставляет до следующей ходки.
const SKIP_TRIES: int = 3
const C_POST: Color = Color("#8E623E")
const C_POST_D: Color = Color("#5E3F27")
const C_BOARD: Color = Color("#E9D7A8")
const C_PAW: Color = Color("#8E623E")

var state: int = St.HOME
## Цель ходки: смещение от поста, клетки.
var trip_cells: Vector2i = Vector2i.ZERO
## Что несёт в лапах: тайл блока (AIR — ничего).
var carry_tile: int = IDs.T.AIR
## Сколько клеток починил, сколько чужих блоков убрал и сколько ходок сделал — за всю
## жизнь мира (из этого складывается строка хроники).
var fixed: int = 0
var tidied: int = 0
var trips: int = 0
## Снимки областей устава: какими хранитель их застал (по порядку keeper.areas).
var area_shots: Array = []
## Снимок площадки порта (port_rect): пусто — ещё не снят или порта нет.
var port_shot: PackedByteArray = PackedByteArray()
## Последняя фраза: случай (номер в WorldPack.KEEPER_CASES), номер фразы, счётчик фраз.
var say_case: int = 0
var say_i: int = 0
var say_n: int = 0
var say_text: String = ""
var say_t: float = 0.0

var _t: float = 0.0
var _timer: float = 0.0
var _trip: float = 1.0
var _fix_t: float = 0.0
var _scan_t: float = 1.0
var _supply_acc: float = 0.0
var _hello_t: float = 3.0
var _wait_say_t: float = 0.0
## Хост: эталон «клетка → тайл» и собран ли он.
var _bp: Dictionary = {}
var _bp_ready: bool = false
## Хост: что в сумке (предмет → штук), находки и клетки этой ходки по порядку.
var _bag: Dictionary = {}
var _finds: Dictionary = {}
var _todo: Array = []
var _skips: Dictionary = {}
## Хост: какого предмета не хватило в последней сверке (подвоз везёт его).
var _short_item: int = IDs.I.NONE
var _say_lines: PackedStringArray = PackedStringArray()
## Дорога ходки (WorkerPath) в px от середины поста и для какой цели она считана.
var _path: PackedVector2Array = PackedVector2Array()
var _path_len: float = 0.0
var _path_for: Vector2i = Vector2i(9999, 9999)
var _face: int = 1


func _init() -> void:
	kind = "KeeperPost"
	z_index = 3
	permanent = true


func has_time_animation() -> bool:
	return true


## Устав хранителя этого мира ({} — мир без устава: пост стоит, котика нет).
func rules() -> Dictionary:
	return WorldPack.keeper()


func keeper_name() -> String:
	return String(rules().get("name", "Хранитель"))


## Сундук хранителя: стоит вплотную к посту.
func chest() -> Chest:
	return Workplace.chest_near(cell)


func pickup_denied() -> String:
	return "Это пост хранителя — он тут живёт"


func pickup_denied_for(_hero) -> String:
	return pickup_denied()


## Хранителя и его пост тени и налёты не берут.
func take_damage(_amount: float) -> void:
	pass


# ------------------------------------------------------------------ ХОСТ: ЦИКЛ

func _process(delta: float) -> void:
	super(delta)
	_t += delta
	if say_t > 0.0:
		say_t = maxf(0.0, say_t - delta)
	if not Net.is_authority() or rules().is_empty():
		return
	_hello_t -= delta
	_wait_say_t -= delta
	_tick_supply(delta)
	match state:
		St.HOME, St.WAIT:
			_greet()
			_scan_t -= delta
			if _scan_t <= 0.0:
				_scan_t = SCAN_EVERY
				_plan()
		St.GO:
			_timer -= delta
			progress = clampf(1.0 - _timer / maxf(0.1, _trip), 0.0, 1.0)
			if _timer <= 0.0:
				progress = 1.0
				state = St.FIX
				_fix_t = _step()
		St.FIX:
			_fix_t -= delta
			if _fix_t <= 0.0:
				_fix_t = _step()
				if not _fix_one():
					state = St.BACK
					_timer = _trip
					carry_tile = IDs.T.AIR
		St.BACK:
			_timer -= delta
			progress = clampf(_timer / maxf(0.1, _trip), 0.0, 1.0)
			if _timer <= 0.0:
				_come_home()


## Секунд на один блок.
func _step() -> float:
	return 1.0 / maxf(0.25, float(rules().get("pace", 1.0)))


## Эталон: постройки файла и области устава. Областям без снимка снимок делается сейчас —
## какими хранитель их застал, такими и держит.
func blueprint() -> Dictionary:
	if _bp_ready:
		return _bp
	_bp_ready = true
	var k: Dictionary = rules()
	_bp = KeeperRules.structures_blueprint(k)
	var areas: Array = k.get("areas", [])
	if area_shots.size() != areas.size():
		area_shots.clear()
	for i in areas.size():
		var r: Array = areas[i]["rect"]
		var rect: Rect2i = Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3])).intersection(Rect2i(0, 0, World.W, World.H))
		if i >= area_shots.size():
			area_shots.append(KeeperRules.area_shot(rect))
		KeeperRules.add_area(_bp, rect, area_shots[i])
	# Порт котолётов (keeper.port): пол под котолётом, место его корпуса и небо над носом —
	# такими, какими хранитель их застал. Засыпанную площадку он расчистит, подкопанную — вернёт.
	if World.port_cell.x >= 0:
		var pr: Rect2i = port_rect()
		if port_shot.size() != pr.get_area():
			port_shot = KeeperRules.area_shot(pr)
		KeeperRules.add_area(_bp, pr, port_shot)
	# Свои клетки — пост и сундук — он не «чинит».
	_bp.erase(cell)
	var box: Chest = chest()
	if box != null:
		_bp.erase(box.cell)
	return _bp


## Клетки порта, которые держит хранитель: три колонки под котолётом — от неба над носом
## (Voyage.SKY_NEED) до пола площадки.
static func port_rect() -> Rect2i:
	var c: Vector2i = World.port_cell
	var top: int = maxi(0, c.y - Rocket.H_TILES - Voyage.SKY_NEED + 1)
	return Rect2i(c.x - 1, top, 3, c.y + 2 - top).intersection(Rect2i(0, 0, World.W, World.H))


## Сверка и план ходки: ближняя поломка, которую есть чем чинить, и соседние с ней.
func _plan() -> void:
	var faults: Array = KeeperRules.faults(blueprint(), cell, SCAN_MAX)
	_short_item = IDs.I.NONE
	if faults.is_empty():
		if state == St.WAIT:
			_say("done")
		state = St.HOME
		trip_cells = Vector2i.ZERO
		progress = 0.0
		return
	var box: Chest = chest()
	var have: Dictionary = stock_of(box)
	var limit: int = clampi(int(rules().get("carry", 8)), 1, 24)
	var target: Vector2i = Vector2i(-9999, -9999)
	var picked: Array = []
	var take: Dictionary = {}
	var tidy_only: bool = true
	for f in faults:
		var c: Vector2i = f["cell"]
		if picked.size() >= limit:
			break
		if target.x > -9999 and (absi(c.x - target.x) > REACH or absi(c.y - target.y) > REACH):
			continue
		var need: Dictionary = KeeperRules.needs(f)
		var item: int = int(need["item"])
		if item != IDs.I.NONE:
			if int(have.get(item, 0)) <= 0:
				if _short_item == IDs.I.NONE:
					_short_item = item
				continue
			have[item] = int(have[item]) - 1
			take[item] = int(take.get(item, 0)) + 1
		if int(f["want"]) != IDs.T.AIR:
			tidy_only = false
		if target.x <= -9999:
			target = c
			carry_tile = int(f["want"])
		picked.append(c)
	if picked.is_empty():
		# Чинить есть что, а нечем: ждёт подвоза и говорит об этом.
		state = St.WAIT
		trip_cells = Vector2i.ZERO
		progress = 0.0
		if _wait_say_t <= 0.0:
			_wait_say_t = WAIT_SAY_EVERY
			_say("wait")
		return
	for item in take:
		_take_from(box, int(item), int(take[item]))
		_bag[int(item)] = int(_bag.get(int(item), 0)) + int(take[item])
	_todo = picked
	_skips.clear()
	trip_cells = target - cell
	_path_for = Vector2i(9999, 9999)
	_trip = maxf(0.5, float(maxi(1, path_cells())) * Balance.WORKER_STEP)
	if path_cells() == 0:
		# Дороги нет: идёт напрямик «дымовым шагом», как работник.
		_trip = maxf(0.5, Vector2(trip_cells).length() * Balance.WORKER_STEP)
	_timer = _trip
	progress = 0.0
	state = St.GO
	trips += 1
	_say("tidy" if tidy_only else "fix")


## Починить одну клетку ходки. false — на этом месте дел больше нет.
func _fix_one() -> bool:
	while not _todo.is_empty():
		var c: Vector2i = _todo.pop_front()
		var bp: Dictionary = blueprint()
		if not bp.has(c):
			continue
		var f: Dictionary = KeeperRules.fault_at(c, int(bp[c]))
		if f.is_empty():
			continue   # уже в порядке: кто-то починил раньше
		var want: int = int(f["want"])
		var need: Dictionary = KeeperRules.needs(f)
		var item: int = int(need["item"])
		if item != IDs.I.NONE and int(_bag.get(item, 0)) <= 0:
			continue   # блок кончился в сумке — в следующую ходку
		if want != IDs.T.AIR and DB.tile_solid(want) and _someone_in(c):
			# В клетке кто-то стоит: блок на голову не ставит. Подождёт и обойдёт.
			var tries: int = int(_skips.get(c, 0)) + 1
			_skips[c] = tries
			if tries <= SKIP_TRIES:
				_todo.append(c)
				return true
			continue
		if want != IDs.T.AIR and not World.tile_place_ok(c, want):
			continue
		if int(f["have"]) != IDs.T.AIR:
			var find: int = int(need["find"])
			if find != IDs.I.NONE:
				_finds[find] = int(_finds.get(find, 0)) + 1
			tidied += 1
		World.set_tile(c.x, c.y, want)
		if item != IDs.I.NONE:
			_bag[item] = int(_bag[item]) - 1
		if want != IDs.T.AIR:
			fixed += 1
		carry_tile = want
		# Крошка и стук — тем, кто рядом: стройка идёт на глазах.
		var at: Vector2 = World.cell_to_world(c)
		var shown: int = want if want != IDs.T.AIR else int(f["have"])
		NetPlayers.play_fx(NetCodec.Fx.CHIP_TILE, at, shown)
		Sfx.play_at("place", at, -12.0, 1.1)
		if Net.is_host():
			NetPlayers.send_fx(NetCodec.Fx.CHIP_TILE, at, shown)
			NetPlayers.send_sound(at, "place", -12.0, 1.1)
		return not _todo.is_empty()
	return false


## Вернулся: находки и лишнее — в сундук (не влезло — на землю у поста), сразу новая сверка.
func _come_home() -> void:
	var box: Chest = chest()
	for src in [_finds, _bag]:
		for item in (src as Dictionary):
			var n: int = int(src[item])
			if n <= 0:
				continue
			var left: int = Inventory.stack_into(box.slots, int(item), n) if box != null else n
			if box != null and left != n:
				box.queue_redraw()
			if left > 0:
				ItemEntity.drop(int(item), left, global_position + Vector2(0.0, -4.0))
	_finds.clear()
	_bag.clear()
	_todo.clear()
	trip_cells = Vector2i.ZERO
	carry_tile = IDs.T.AIR
	progress = 0.0
	state = St.HOME
	_scan_t = 0.4
	if KeeperRules.faults(blueprint(), cell, 1).is_empty():
		_say("done")


## Подвоз: когда чинить нечем, в сундуке сами появляются недостающие блоки — supply в минуту.
func _tick_supply(delta: float) -> void:
	var per_min: float = float(rules().get("supply", 6.0))
	if per_min <= 0.0 or _short_item == IDs.I.NONE:
		_supply_acc = 0.0
		return
	_supply_acc += per_min / 60.0 * delta
	if _supply_acc < 1.0:
		return
	var box: Chest = chest()
	if box == null:
		return
	var n: int = int(_supply_acc)
	_supply_acc -= float(n)
	if Inventory.stack_into(box.slots, _short_item, n) != n:
		box.queue_redraw()


## Здоровается с героем, который подошёл к посту.
func _greet() -> void:
	if _hello_t > 0.0 or say_t > 0.0:
		return
	var here: Vector2 = global_position
	for h in Game.players:
		if is_instance_valid(h) and not bool(h.get("dead")) and (h as Node2D).global_position.distance_to(here) <= HELLO_DIST:
			_hello_t = HELLO_EVERY
			_say("hello")
			return


## Стоит ли кто-то из героев в клетке c.
func _someone_in(c: Vector2i) -> bool:
	var box: Rect2 = Rect2(Vector2(c) * float(World.TILE), Vector2(World.TILE, World.TILE))
	for h in Game.players:
		if not is_instance_valid(h):
			continue
		var p: Vector2 = (h as Node2D).global_position
		if box.intersects(Rect2(p - Player.SIZE * 0.5, Player.SIZE)):
			return true
	return false


## Что лежит в сундуке: предмет → штук.
static func stock_of(box: Chest) -> Dictionary:
	var out: Dictionary = {}
	if box == null:
		return out
	for s in box.slots:
		if not s.is_empty():
			out[s.id] = int(out.get(s.id, 0)) + s.count
	return out


static func _take_from(box: Chest, item: int, n: int) -> void:
	if box == null:
		return
	for s in box.slots:
		if n <= 0:
			break
		if not s.is_empty() and s.id == item:
			var k: int = mini(n, s.count)
			s.take(k)
			n -= k
	box.queue_redraw()


# ------------------------------------------------------------------ ФРАЗЫ

## Сказать фразу на случай case: по кругу из фраз устава. Клиенты получат номер в net_state.
func _say(case: String) -> void:
	var lines: Array = KeeperRules.phrases(rules(), case)
	if lines.is_empty():
		return
	say_case = maxi(0, WorldPack.KEEPER_CASES.find(case))
	say_i = (say_n + cell.x) % lines.size()
	say_n = (say_n + 1) % 250
	_show_phrase()


func _show_phrase() -> void:
	var case: String = String(WorldPack.KEEPER_CASES[clampi(say_case, 0, WorldPack.KEEPER_CASES.size() - 1)])
	var lines: Array = KeeperRules.phrases(rules(), case)
	if lines.is_empty():
		return
	say_text = String(lines[posmod(say_i, lines.size())])
	say_t = SAY_TIME
	_say_lines = SpeechBubble.wrap(say_text, SAY_COLS)
	queue_redraw()


# ------------------------------------------------------------------ ИГРОК

## E у поста: хранитель говорит, чем занят (считает хост: счёт починок — у него).
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	p.tell(status_line(), Color(1.0, 0.95, 0.8))


## Подсказка у поста (HUD): чей он и что даёт E.
func logic_hint() -> String:
	if rules().is_empty():
		return "Пост хранителя: в этом мире хранителя нет"
	return "[E] — спросить хранителя, чем он занят. Блоки для починки — в его сундук рядом"


func status_line() -> String:
	if rules().is_empty():
		return "Пост хранителя: в этом мире хранителя нет"
	var nm: String = keeper_name()
	match state:
		St.GO, St.FIX:
			return "%s чинит свой мир. Починил блоков: %d, убрал чужих: %d" % [nm, fixed, tidied]
		St.BACK:
			return "%s несёт находки в сундук. Починил блоков: %d, убрал чужих: %d" % [nm, fixed, tidied]
		St.WAIT:
			return "%s ждёт подвоза: в сундуке нет нужных блоков. Положи — починит быстрее" % nm
	return "%s следит за порядком. Починил блоков: %d, убрал чужих: %d" % [nm, fixed, tidied]


# ------------------------------------------------------------------ РИСУНОК

## Дорога ходки в px от середины поста (WorkerPath). Считают и хост, и клиент.
func _trip_path() -> PackedVector2Array:
	if _path_for == trip_cells:
		return _path
	_path_for = trip_cells
	_path = PackedVector2Array()
	_path_len = 0.0
	if trip_cells == Vector2i.ZERO or not is_inside_tree():
		return _path
	var cells: Array[Vector2i] = WorkerPath.find(cell, cell + trip_cells)
	if cells.size() < 2:
		return _path
	_path.append(HOME)
	for i in range(1, cells.size()):
		var d: Vector2i = cells[i] - cell
		var p: Vector2 = Vector2(float(d.x * World.TILE), float(d.y * World.TILE) + HOME.y)
		_path_len += p.distance_to(_path[_path.size() - 1])
		_path.append(p)
	return _path


func path_cells() -> int:
	return maxi(0, _trip_path().size() - 1)


## Где сейчас хранитель: {"at": ноги, px от середины поста; "face"; "walk"; "smoke" — дороги
## нет, идёт напрямик}.
func keeper_spot() -> Dictionary:
	if state == St.HOME or state == St.WAIT or trip_cells == Vector2i.ZERO:
		return {"at": HOME, "face": 1, "walk": false, "smoke": false}
	var back: bool = state == St.BACK
	var f: float = clampf(progress, 0.0, 1.0)
	var path: PackedVector2Array = _trip_path()
	if path.size() < 2 or _path_len <= 0.0:
		var side: int = signi(trip_cells.x) if trip_cells.x != 0 else 1
		return {"at": (HOME + Vector2(trip_cells) * float(World.TILE) * f).round(),
				"face": side * (-1 if back else 1), "walk": state != St.FIX, "smoke": true}
	var want: float = _path_len * f
	var at: Vector2 = path[path.size() - 1]
	var run: float = 0.0
	for i in range(1, path.size()):
		var seg: float = path[i].distance_to(path[i - 1])
		if run + seg >= want or i == path.size() - 1:
			at = path[i - 1].lerp(path[i], clampf((want - run) / maxf(0.001, seg), 0.0, 1.0))
			var dx: float = path[i].x - path[i - 1].x
			if absf(dx) > 0.5:
				_face = (1 if dx > 0.0 else -1) * (-1 if back else 1)
			break
		run += seg
	return {"at": at.round(), "face": _face, "walk": state != St.FIX, "smoke": false}


## Где хранитель в мире, px (ноги) — для сценариев и камеры.
func keeper_world_pos() -> Vector2:
	return global_position + (keeper_spot()["at"] as Vector2)


func _draw() -> void:
	_apply_draw_offset()
	# Столбик с дощечкой и отпечатком лапы.
	draw_rect(Rect2(-1.0, -2.0, 3.0, 10.0), C_POST_D)
	draw_rect(Rect2(-1.0, -2.0, 2.0, 10.0), C_POST)
	draw_rect(Rect2(-7.0, -8.0, 14.0, 9.0), C_POST_D)
	draw_rect(Rect2(-6.0, -7.0, 12.0, 7.0), C_BOARD)
	draw_rect(Rect2(-2.0, -3.0, 4.0, 2.0), C_PAW)
	draw_rect(Rect2(-4.0, -5.0, 2.0, 2.0), C_PAW)
	draw_rect(Rect2(-1.0, -6.0, 2.0, 2.0), C_PAW)
	draw_rect(Rect2(2.0, -5.0, 2.0, 2.0), C_PAW)
	if rules().is_empty() or not PixelCanvas.can_draw():
		return
	var spot: Dictionary = keeper_spot()
	var at: Vector2 = spot["at"]
	var face: int = int(spot["face"])
	if bool(spot["smoke"]) and not WorkerPath.passable(World.world_to_cell(to_global(at + Vector2(0.0, -6.0)))):
		# Сквозь стену — дымком, как работник без дороги.
		for i in 3:
			var o: Vector2 = Vector2(float(i - 1) * 4.0, -5.0 - float(i) * 4.0 - fmod(_t * 2.5, 1.0) * 3.0)
			draw_rect(Rect2((at + o - Vector2(3.0, 3.0)).round(), Vector2(6.0, 6.0)), Color(0.82, 0.84, 0.92, 0.5))
		return
	var walking: bool = bool(spot["walk"])
	var working: bool = state == St.FIX
	var carrying: bool = carry_tile != IDs.T.AIR and (state == St.GO or working)
	var look: int = KeeperRules.look(rules())
	var lay: Dictionary = Avatar.layout(look, face, _t * 12.0 if walking else 0.0, _t, 1.0 if walking else 0.0,
			false, carrying or working)
	var mid: Vector2 = (at - Vector2(0.0, Avatar.SIZE.y * 0.5)).round()
	draw_set_transform(draw_offset() + mid, 0.0, Vector2.ONE)
	Avatar.draw(self, lay, look, {"breath": _t, "outfit": BiomeStyle.outfit(World.biome)})
	if carrying:
		# Блок в вытянутых лапках — цвета того тайла, который он ставит.
		var g: Rect2 = lay["glove"]
		var f: float = -1.0 if face < 0 else 1.0
		var c: Vector2 = Vector2(g.get_center().x + 2.0 * f - 2.0, g.position.y - 1.0).round()
		var col: Color = DB.tile_color(carry_tile)
		draw_rect(Rect2(c - Vector2(1.0, 1.0), Vector2(6.0, 6.0)), Color("#2A1E24"))
		draw_rect(Rect2(c, Vector2(4.0, 4.0)), col)
		draw_rect(Rect2(c, Vector2(4.0, 1.0)), col.lightened(0.3))
	draw_set_transform(draw_offset(), 0.0, Vector2.ONE)
	var k: float = Workers.label_scale()
	var rise: float = 30.0 + roundf(5.0 * k)
	Workers.draw_name(self, Vector2(at.x, at.y - rise), keeper_name())
	if say_t > 0.0 and not _say_lines.is_empty():
		draw_set_transform(draw_offset() + Vector2(at.x, 0.0), 0.0, Vector2.ONE)
		SpeechBubble.draw(self, _say_lines, at.y - rise - roundf(11.0 * k), clampf(say_t / SpeechBubble.FADE, 0.0, 1.0),
				(SAY_TIME - say_t) / SpeechBubble.GROW)
		draw_set_transform(draw_offset(), 0.0, Vector2.ONE)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

## В файл идут счёт и снимки областей. Ходка — нет: после загрузки хранитель начинает от
## поста, а что было в сумке, возвращается в сундук при записи (сумка в файл не пишется
## пустой — её содержимое кладётся в сохранение отдельным списком).
func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["fixed"] = fixed
	d["tidied"] = tidied
	d["trips"] = trips
	if not area_shots.is_empty():
		var shots: Array = []
		for s in area_shots:
			shots.append(Marshalls.raw_to_base64(s as PackedByteArray))
		d["areas"] = shots
	if not port_shot.is_empty():
		d["port"] = Marshalls.raw_to_base64(port_shot)
	var bag: Dictionary = {}
	for src in [_bag, _finds]:
		for item in (src as Dictionary):
			if int(src[item]) > 0:
				bag[int(item)] = int(bag.get(int(item), 0)) + int(src[item])
	if not bag.is_empty():
		d["bag"] = bag
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	fixed = maxi(0, int(d.get("fixed", 0)))
	tidied = maxi(0, int(d.get("tidied", 0)))
	trips = maxi(0, int(d.get("trips", 0)))
	area_shots.clear()
	var shots = d.get("areas", [])
	if shots is Array:
		for s in shots:
			area_shots.append(Marshalls.base64_to_raw(String(s)))
	port_shot = Marshalls.base64_to_raw(String(d["port"])) if d.has("port") else PackedByteArray()
	# Что было в сумке на момент записи — вернётся в сундук с первой ходкой домой.
	_bag.clear()
	_finds = MachineBase.load_counts(d.get("bag", {}))
	state = St.HOME
	trip_cells = Vector2i.ZERO
	progress = 0.0
	_bp_ready = false
	if not _finds.is_empty():
		state = St.BACK
		_trip = 0.2
		_timer = 0.2
	queue_redraw()


func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b[o] = state & 7
	b.encode_s16(o + 1, clampi(trip_cells.x, -32000, 32000))
	b.encode_s16(o + 3, clampi(trip_cells.y, -32000, 32000))
	b[o + 5] = carry_tile & 0xFF
	b[o + 6] = say_case & 0xFF
	b[o + 7] = say_i & 0xFF
	b[o + 8] = say_n & 0xFF
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	state = clampi(int(b[o]) & 7, St.HOME, St.WAIT)
	var to: Vector2i = Vector2i(b.decode_s16(o + 1), b.decode_s16(o + 3))
	if to != trip_cells:
		trip_cells = to
		_path_for = Vector2i(9999, 9999)
	carry_tile = int(b[o + 5])
	var n: int = int(b[o + 8])
	say_case = int(b[o + 6])
	say_i = int(b[o + 7])
	if n != say_n:
		say_n = n
		_show_phrase()
	queue_redraw()
	return o + NET_TAIL

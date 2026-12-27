class_name WaterLife
extends Node2D
## Живность озёр Мурры (хотелка ребёнка: «в воду добавим рыбки, рачки и живность»).
## Рыбки плавают в толще воды и удирают от котика, рачки ходят по дну боком. E рядом —
## поймать: +1 рыбка-монетка (котики рыбок любят!). Пойманные через время снова в озере.
##
## Живность у каждого игрока своя (как облака и лепестки): по сети не ездит. Но улов — из
## общего запаса озера (Fishery, docs/workers.md § 4): выловили озеро удочками и лапками —
## не ловится ни у кого, пока рыба не подрастёт. Запас считает хост: герой клиента ловит
## командой InvOp.FISH.
##
## В своём пруду тоже видно рыбок — столько, сколько их в запасе (ниже, «Свой пруд»).

## Сколько живёт в одном озере.
const FISH_PER_LAKE: int = 3
const CRABS_PER_LAKE: int = 2
## Ближе — E ловит.
const CATCH_REACH: float = 20.0
## Через сколько секунд пойманный снова в озере.
const RESPAWN: float = 90.0
const FISH_COLORS: Array = [Color("#F0A040"), Color("#6FB8E8"), Color("#FF8AC0"), Color("#FFE070")]
const CRAB: Color = Color("#E0604A")

## Живность: {"kind": "fish"|"crab", "pos", "dir", "lake", "speed", "col", "gone", "phase"}; у
## рыбки своего пруда ещё "pond" (и "lake" −1).
var critters: Array = []
## Озёра, которые заселены (своя копия: мир могут пересобрать, и World.lakes уже другие).
var _lakes: Array = []
var cv = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: float = 0.0
var _was_shown: bool = true


func _ready() -> void:
	z_index = 2
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## Заселить озёра мира (World.lakes). Лужа двора у Большого дерева (ADR-012, этап Д3а) —
## последняя запись, в ней одна рыбка и без рачков (HomeYard.POND_CRITTERS). Рыбок своих прудов
## заводит сверка с запасом (_sync_ponds) — своим ГСЧ: живность озёр от них не меняется.
func populate(seed_v: int) -> void:
	_rng.seed = seed_v
	_pond_rng.seed = seed_v ^ POND_SALT
	_pond_t = 0.0
	critters.clear()
	_lakes = World.lakes.duplicate(true)
	for li in _lakes.size():
		var puddle: bool = (_lakes[li] as Array).size() > 4
		for k in (HomeYard.POND_CRITTERS if puddle else FISH_PER_LAKE):
			critters.append(_spawn("fish", li))
		for k in (0 if puddle else CRABS_PER_LAKE):
			critters.append(_spawn("crab", li))


func _spawn(kind: String, li: int) -> Dictionary:
	var l: Array = _lakes[li]
	var now: Array = _place(li)
	var x0: int = int(now[0])
	var w: int = int(now[1])
	var level: int = int(now[2])
	var depth: int = int(now[3])
	# Лужа узкая — рыбка в любой её клетке; в озере — подальше от берегов.
	var cx: int = x0 + (_rng.randi_range(0, w - 1) if l.size() > 4 else _rng.randi_range(w / 4, w - w / 4))
	var pos: Vector2 = World.cell_to_world(Vector2i(cx, level + maxi(0, depth / 2)))
	if kind == "crab":
		pos = Vector2(pos.x, _bottom_y(pos.x, level))
	return {"kind": kind, "pos": pos, "dir": 1 if _rng.randf() < 0.5 else -1, "lake": li,
			"speed": _rng.randf_range(14.0, 26.0) if kind == "fish" else _rng.randf_range(6.0, 10.0),
			"col": FISH_COLORS[_rng.randi_range(0, FISH_COLORS.size() - 1)], "gone": 0.0,
			"phase": _rng.randf() * TAU}


## Где сейчас вода озера li (атомный взрыв мог сбросить её на дно воронки — Fishery.place).
func _place(li: int) -> Array:
	return Fishery.place(li) if _lakes == World.lakes else _lakes[li]


## Воду озера li перенёс взрыв (Fishery.moved): живность — за ней, в клетки cells (снизу вверх).
## Иначе рыбки падали на уступы воронки и оставались на суше.
func follow(li: int, cells: Array[Vector2i]) -> void:
	var k: int = 0
	for c in critters:
		if int(c["lake"]) == li and float(c["gone"]) <= 0.0:
			c["pos"] = World.cell_to_world(cells[k * cells.size() / 8 % cells.size()])
			c["vy"] = 0.0
			k += 1


## Дно под x: верх первой не-воды от ряда level вниз (мировой y лапок рачка).
func _bottom_y(x: float, level: int) -> float:
	var c: int = World.world_to_cell(Vector2(x, 0.0)).x
	var y: int = level
	while y < level + 12 and World.get_tile(c, y) == IDs.T.WATER:
		y += 1
	return float(y * World.TILE) - 1.0


func _water_at(p: Vector2) -> bool:
	return World.get_tile_v(World.world_to_cell(p)) == IDs.T.WATER


func _process(delta: float) -> void:
	# Мир пересобрали — эта живность уже не его.
	if World.water_life != self:
		queue_free()
		return
	_t += delta
	_pond_t -= delta
	if _pond_t <= 0.0:
		_pond_t = POND_SYNC
		_sync_ponds()
	var hero = UI.player
	var hp: Vector2 = hero.global_position if hero != null and is_instance_valid(hero) else Vector2.INF
	for c in critters:
		if float(c["gone"]) > 0.0:
			# Рыбку пруда снова заводит сверка с запасом, а не возврат в озеро.
			if c.has("pond"):
				continue
			c["gone"] = float(c["gone"]) - delta
			if float(c["gone"]) <= 0.0:
				# Лужа двора: новая рыбка показывается, когда её можно поймать, — пока в луже
				# не подросла рыба, пусто (запас знает тот, кто его считает; у клиента — по часам).
				if _puddle_waits(int(c["lake"])):
					c["gone"] = PUDDLE_LOOK
					continue
				var fresh: Dictionary = _spawn(String(c["kind"]), int(c["lake"]))
				c["pos"] = fresh["pos"]
			continue
		var pos: Vector2 = c["pos"]
		# Рыбка не живёт в камне: в озеро поставили блок — прячется и появится снова в воде.
		if World.is_solid_at(pos):
			c["gone"] = RESPAWN
			continue
		# Лужа двора без воды — вычерпали или засыпали, а в файле, записанном до двора, её нет
		# вовсе: рыбки не видно (по настилу она не прыгает), пока там снова не будет воды.
		if _is_puddle(int(c["lake"])) and not _water_at(pos):
			c["gone"] = PUDDLE_LOOK
			continue
		var dir: int = int(c["dir"])
		var speed: float = float(c["speed"])
		# Воды нет (озеро слили) — падаем на землю; рыбка на суше шлёпается на месте.
		if not _water_at(pos):
			var vy: float = float(c.get("vy", 0.0)) + 600.0 * delta
			var feet: Vector2 = pos + Vector2(0.0, 3.0 + vy * delta)
			if World.is_solid_at(feet):
				vy = 0.0
				pos.y = floorf(feet.y / float(World.TILE)) * float(World.TILE) - 3.0
				if String(c["kind"]) == "fish" and fmod(_t + float(c["phase"]), 1.3) < delta:
					vy = -120.0   # шлёп!
			else:
				pos.y += vy * delta
			c["vy"] = vy
			c["pos"] = pos
			continue
		c["vy"] = 0.0
		if String(c["kind"]) == "fish":
			# Котик близко — рыбка удирает в другую сторону, быстрее.
			if hp.is_finite() and hp.distance_to(pos) < 40.0:
				dir = 1 if pos.x > hp.x else -1
				speed *= 2.2
			var nxt: Vector2 = pos + Vector2(float(dir) * speed * delta, sin(_t * 1.7 + float(c["phase"])) * 6.0 * delta)
			if not _water_at(nxt + Vector2(float(dir) * 5.0, 0.0)) or not _water_at(nxt):
				dir = -dir
			else:
				pos = nxt
		else:
			var nx: float = pos.x + float(dir) * speed * delta
			if not _water_at(Vector2(nx + float(dir) * 4.0, pos.y - 4.0)) or fmod(_t + float(c["phase"]), 7.0) < delta:
				dir = -dir
			else:
				pos = Vector2(nx, _bottom_y(nx, World.world_to_cell(pos).y))
		c["pos"] = pos
		c["dir"] = dir
	# Воды в кадре нет — пустой рисунок не пересобираем; ушла из кадра — ещё раз, стереть.
	var shown: bool = _on_view()
	if shown or _was_shown:
		queue_redraw()
	_was_shown = shown


## Есть ли что рисовать: живность в кадре или табличка запаса рядом с героем.
func _on_view() -> bool:
	var view: Rect2 = OnScreen.view(self)
	for c in critters:
		if float(c["gone"]) <= 0.0 and view.has_point(c["pos"]):
			return true
	var hero = UI.player
	return hero != null and is_instance_valid(hero) and not shown_labels((hero as Node2D).global_position).is_empty()


## Через сколько секунд лужа двора снова смотрит, подросла ли в ней рыба.
const PUDDLE_LOOK: float = 4.0
## Досягаемость лапок в луже двора, px. Лужа — две клетки: от котика рыбка удирает к дальней
## стенке, и из ближней клетки до неё около 21 px — больше CATCH_REACH. Ребёнок стоял в луже, жал
## E, а рыбку было не достать, пока не шагнёт глубже (сценарий yard_play, сид 5150). Отсюда
## достаёт до любой точки лужи.
const PUDDLE_REACH: float = 30.0


## Водоём li — лужа двора у Большого дерева (у её записи пятое поле — свой предел рыбы).
func _is_puddle(li: int) -> bool:
	return li >= 0 and li < _lakes.size() and (_lakes[li] as Array).size() > 4


## Лужа двора li ждёт, пока подрастёт рыба: ловить в ней сейчас нечего (Fishery.bites). Знает
## это тот, кто считает запас (одиночная игра, хост); у клиента рыбка возвращается по часам.
func _puddle_waits(li: int) -> bool:
	if not _is_puddle(li) or not Net.is_authority():
		return false
	return not Fishery.bites(Fishery.wild(li))


## Ближайшая живность в радиусе r от точки p (−1 — нет). Рыбок своего пруда лапками не
## ловят — их ловит удочка. В луже двора досягаемость не меньше PUDDLE_REACH.
func near(p: Vector2, r: float = CATCH_REACH) -> int:
	var best: int = -1
	var best_d: float = INF
	for i in critters.size():
		var c: Dictionary = critters[i]
		if float(c["gone"]) > 0.0 or c.has("pond"):
			continue
		var reach: float = maxf(r, PUDDLE_REACH) if _is_puddle(int(c["lake"])) else r
		var d: float = (c["pos"] as Vector2).distance_to(p)
		if d < reach and d < best_d:
			best_d = d
			best = i
	return best


func critter_name(i: int) -> String:
	return "рыбку" if String(critters[i]["kind"]) == "fish" else "рачка"   # i18n: таблица


## Поймать i героем hero: рыбка — из запаса озера (хост), живность вернётся через RESPAWN.
## Строка — что сказать сразу ("" — нечего: ответ клиенту придёт от хоста).
func catch(i: int, hero = null) -> String:
	if i < 0 or i >= critters.size() or float(critters[i]["gone"]) > 0.0:
		return ""
	var is_fish: bool = String(critters[i]["kind"]) == "fish"
	var catcher = hero if hero != null else Game.player
	if Net.is_client():
		InvOps.send(NetCodec.InvOp.FISH, {}, func(ok: bool, text: String) -> void:
			if ok and i < critters.size():
				critters[i]["gone"] = RESPAWN
				if is_instance_valid(catcher) and catcher is Player:
					catcher.reactions.catch_fish()
			if text != "":
				Game.notify(_caught(is_fish, text) if ok else text, Color(0.7, 0.9, 1.0)))
		return ""
	# Ответ Fishery — ключ или Tr.pack (его хост шлёт и клиенту): здесь — на языке игрока.
	var res: Dictionary = Fishery.catch_by_hand(catcher)
	if not bool(res["ok"]):
		return Tr.shown(String(res["text"]))
	critters[i]["gone"] = RESPAWN
	if catcher is Player:
		catcher.reactions.catch_fish()
	return _caught(is_fish, Tr.shown(String(res["text"])))


## «Рыбка поймана! В озере осталось: рыбы 8 из 12.» — целой фразой на каждую живность: род
## («рыбку», «рачка») переводчику не нужен.
func _caught(is_fish: bool, rest: String) -> String:
	return (tr("Рыбка поймана! %s") if is_fish else tr("Рачок пойман! %s")) % rest


# ------------------------------------------------------------------ СВОЙ ПРУД

## Свой пруд (docs/workers.md § 4): носил воду вёдрами, выпустил мальков — и видно, что пруд
## ожил. Рыбок в нём столько, сколько целых рыб в запасе, но не больше POND_SHOWN: удочка
## выловила — рыбкой меньше, вычерпал воду — никого. Лапками их не ловят (near).
## Запас прудов знает тот, кто считает мир (Fishery, Game.waters); клиенту он приходит с
## удочкой (WorkRod.fish_n): у пруда без удочки клиент рыбок не видит.
const POND_SHOWN: int = 5
## Раз во столько секунд рыбки прудов сверяются с запасом.
const POND_SYNC: float = 1.0
const POND_SALT: int = 0x506F6E64

var _pond_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _pond_t: float = 0.0


## Пруды с рыбой: [[клетки воды пруда (клетка → true), сколько рыбок показать], …]. Дикие озёра,
## лужа двора и «море» (воды больше, чем Fishery.FILL_MAX клеток) — не пруды.
func ponds() -> Array:
	var starts: Array = []
	if Net.is_authority():
		Fishery.ensure()   # мир сменился — записи прудов прежнего мира не его
		for e in Game.waters:
			if int(e.get("wild", -1)) < 0 and Fishery.count(e) > 0 and e.get("cell") is Vector2i:
				starts.append([e["cell"], Fishery.count(e)])
	for m in World.machines.values():
		if is_instance_valid(m) and m is WorkRod and (m as WorkRod).water != Vector2i.ZERO and (m as WorkRod).fish_n > 0:
			starts.append([(m as WorkRod).cell + (m as WorkRod).water, (m as WorkRod).fish_n])
	var out: Array = []
	for s in starts:
		var c: Vector2i = s[0]
		if World.get_tile_v(c) != IDs.T.WATER or Fishery.lake_index(c) >= 0 or _pond_index(c, out) >= 0:
			continue
		var cells: Dictionary = _water_cells(c)
		if cells.size() >= Fishery.FILL_MAX:
			continue
		out.append([cells, mini(int(s[1]), POND_SHOWN)])
	return out


## Клетки воды, связанные с клеткой c (не больше Fishery.FILL_MAX) — как водоём узнаёт Fishery.
func _water_cells(c: Vector2i) -> Dictionary:
	var seen: Dictionary = {c: true}
	var queue: Array[Vector2i] = [c]
	var head: int = 0
	while head < queue.size() and queue.size() < Fishery.FILL_MAX:
		var at: Vector2i = queue[head]
		head += 1
		for d in Fishery.DIRS:
			var n: Vector2i = at + d
			if seen.has(n) or World.get_tile_v(n) != IDs.T.WATER:
				continue
			seen[n] = true
			queue.append(n)
			if queue.size() >= Fishery.FILL_MAX:
				break
	return seen


## Номер пруда из списка ponds, в котором клетка c (−1 — ни в каком).
func _pond_index(c: Vector2i, list: Array) -> int:
	for k in list.size():
		if (list[k][0] as Dictionary).has(c):
			return k
	return -1


## Рыбки прудов — по запасу: лишние (и те, что остались без воды) уходят, недостающие
## появляются в толще воды. Живность озёр — в начале списка, рыбки прудов — за ней: номер
## рыбки озера, которую ловит клиент (catch), сверка не сдвигает.
func _sync_ponds() -> void:
	if Net.dedicated:   # выделенному серверу показывать рыбок некому
		return
	_sync_labels()
	var list: Array = ponds()
	var have: Array = []
	have.resize(list.size())
	have.fill(0)
	var changed: bool = false
	for i in range(critters.size() - 1, -1, -1):
		var c: Dictionary = critters[i]
		if not c.has("pond"):
			continue
		var k: int = _pond_index(World.world_to_cell(c["pos"]), list)
		if k < 0 or float(c["gone"]) > 0.0 or int(have[k]) >= int(list[k][1]):
			critters.remove_at(i)
			changed = true
			continue
		have[k] = int(have[k]) + 1
	for k in list.size():
		for _n in range(int(have[k]), int(list[k][1])):
			critters.append(_spawn_pond(list[k][0]))
			changed = true
	if changed:
		queue_redraw()


## Рыбка своего пруда: в полной клетке с водой над ней (мелкий пруд — в любой).
func _spawn_pond(cells: Dictionary) -> Dictionary:
	var deep: Array = []
	for q in cells:
		if World.fluid_level(q) >= World.FLUID_MAX and World.get_tile_v(q + Vector2i.UP) == IDs.T.WATER:
			deep.append(q)
	var pick: Array = deep if not deep.is_empty() else cells.keys()
	var at: Vector2i = pick[_pond_rng.randi_range(0, pick.size() - 1)]
	return {"kind": "fish", "pos": World.cell_to_world(at), "dir": 1 if _pond_rng.randf() < 0.5 else -1, "lake": -1,
			"pond": true, "speed": _pond_rng.randf_range(10.0, 20.0),
			"col": FISH_COLORS[_pond_rng.randi_range(0, FISH_COLORS.size() - 1)], "gone": 0.0,
			"phase": _pond_rng.randf() * TAU}


## Сколько рыбок своих прудов сейчас видно.
func pond_fish() -> int:
	var n: int = 0
	for c in critters:
		if c.has("pond") and float(c["gone"]) <= 0.0:
			n += 1
	return n


# ------------------------------------------------------------------ ТАБЛИЧКА ЗАПАСА

## Запас рыбы над водой (docs/workers.md § 4: «над прудом та же надпись, что над озером»): рыбка
## и «8/12» над диким озером, лужей двора и своим прудом, когда герой рядом. Раньше запас было
## видно только на табличке удочки, и у озера без неё лапками ловили вслепую — пока рыба не
## кончалась («Рыбы в озере почти не осталось»). Где стоит удочка, табличку рисует она.
## Запас знает тот, кто считает мир (одиночная игра, хост); клиенту он приходит только с
## удочкой — у него табличка тоже только у удочки.

## Табличку видно, пока герой не дальше стольких клеток вбок от края воды под ней (и вдвое
## меньше — по высоте от таблички). Раньше считали от середины: у озера шириной 22 клетки
## (самое широкое, World._place_lakes) с берега в двух шагах от воды таблички было не видно
## (сценарий lake_stock, сид 6006).
const LABEL_CELLS: int = 12
## Плашка — на столько px выше середины верхнего ряда воды (как у удочки над поплавком).
const LABEL_RISE: float = 30.0

## Таблички запаса: [середина верхнего края плашки (мир), рыб, предел, полуширина воды под ней,
## px]. Сверяются с запасом раз в секунду, вместе с рыбками прудов.
var labels: Array = []


func _sync_labels() -> void:
	labels.clear()
	if not Net.is_authority():
		return
	# Вода, у которой стоит удочка: там табличка своя.
	var rods: Array = []
	for m in World.machines.values():
		if is_instance_valid(m) and m is WorkRod and (m as WorkRod).water != Vector2i.ZERO:
			rods.append((m as WorkRod).cell + (m as WorkRod).water)
	for i in World.lakes.size():
		var e: Dictionary = Fishery.wild(i)
		if e.is_empty() or int(e["cap"]) <= 0:
			continue
		var rod: bool = false
		for rc in rods:
			rod = rod or Fishery.lake_index(rc) == i
		if rod:
			continue
		var l: Array = Fishery.place(i)
		var at: Vector2 = World.cell_to_world(Vector2i(int(l[0]) + int(l[1]) / 2, int(l[2])))
		labels.append([at + Vector2(0.0, -LABEL_RISE), Fishery.count(e), int(e["cap"]),
				float(int(l[1]) * World.TILE) * 0.5])
	for e in Game.waters:
		if int(e.get("wild", -1)) >= 0 or int(e.get("cap", 0)) <= 0 or Fishery.count(e) <= 0 or not (e.get("cell") is Vector2i):
			continue
		var c: Vector2i = e["cell"]
		if World.get_tile_v(c) != IDs.T.WATER:
			continue
		var cells: Dictionary = _water_cells(c)
		var rod2: bool = cells.size() >= Fishery.FILL_MAX   # «море» — не пруд
		for rc in rods:
			rod2 = rod2 or cells.has(rc)
		if rod2:
			continue
		var span: Vector3i = _pond_span(cells)
		labels.append([_pond_top(cells) + Vector2(0.0, -LABEL_RISE), Fishery.count(e), int(e["cap"]),
				float((span.y - span.x + 1) * World.TILE) * 0.5])


## Середина верхнего ряда воды пруда (мир).
func _pond_top(cells: Dictionary) -> Vector2:
	var span: Vector3i = _pond_span(cells)
	return (World.cell_to_world(Vector2i(span.x, span.z)) + World.cell_to_world(Vector2i(span.y, span.z))) * 0.5


## Верхний ряд воды пруда: (левая клетка, правая клетка, ряд).
func _pond_span(cells: Dictionary) -> Vector3i:
	var top: int = 1 << 30
	for q in cells:
		top = mini(top, (q as Vector2i).y)
	var x0: int = 1 << 30
	var x1: int = -(1 << 30)
	for q in cells:
		if (q as Vector2i).y == top:
			x0 = mini(x0, (q as Vector2i).x)
			x1 = maxi(x1, (q as Vector2i).x)
	return Vector3i(x0, x1, top)


## Таблички, которые видно герою в точке p: вбок — от края воды, по высоте — от таблички.
func shown_labels(p: Vector2) -> Array:
	var out: Array = []
	for lb in labels:
		var d: Vector2 = (lb[0] as Vector2) - p
		var half: float = float(lb[3]) if (lb as Array).size() > 3 else 0.0
		if absf(d.x) - half <= float(LABEL_CELLS * World.TILE) and absf(d.y) <= float(LABEL_CELLS * World.TILE) * 0.5:
			out.append(lb)
	return out


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	cv = PixelCanvas.live(self)
	var view: Rect2 = OnScreen.view(self)
	for c in critters:
		if float(c["gone"]) > 0.0:
			continue
		var p: Vector2 = (c["pos"] as Vector2).round()
		if not view.has_point(p):
			continue   # озеро за краем экрана: рыбки плывут, рисовать их незачем
		var d: float = float(c["dir"])
		if String(c["kind"]) == "fish":
			var col: Color = c["col"]
			var wag: float = roundf(sin(_t * 10.0 + float(c["phase"])))
			cv.draw_rect(Rect2(p.x - 4.0, p.y - 2.0, 8.0, 4.0), PixelCanvas.edge(col))
			cv.draw_rect(Rect2(p.x - 3.0, p.y - 1.0, 6.0, 2.0), col)
			cv.draw_rect(Rect2(p.x - 3.0, p.y - 2.0, 5.0, 1.0), col.lightened(0.25))
			# Хвостик сзади, машет.
			var tx: float = p.x - d * 6.0 - (1.0 if d > 0.0 else 0.0)
			cv.draw_rect(Rect2(tx, p.y - 2.0 + wag, 2.0, 4.0), col.darkened(0.15))
			cv.draw_rect(Rect2(p.x + d * 2.0 - (0.0 if d > 0.0 else 1.0), p.y - 1.0, 1.0, 1.0), Color("#1A1418"))
		else:
			var step: float = roundf(fmod(_t * 6.0, 2.0))
			cv.draw_rect(Rect2(p.x - 3.0, p.y - 4.0, 7.0, 3.0), PixelCanvas.edge(CRAB))
			cv.draw_rect(Rect2(p.x - 2.0, p.y - 3.0, 5.0, 2.0), CRAB)
			# Клешни и ножки.
			cv.draw_rect(Rect2(p.x - 5.0, p.y - 5.0, 2.0, 2.0), CRAB)
			cv.draw_rect(Rect2(p.x + 4.0, p.y - 5.0, 2.0, 2.0), CRAB)
			cv.draw_rect(Rect2(p.x - 3.0 + step, p.y - 1.0, 1.0, 1.0), CRAB.darkened(0.3))
			cv.draw_rect(Rect2(p.x + 2.0 - step, p.y - 1.0, 1.0, 1.0), CRAB.darkened(0.3))
			cv.draw_rect(Rect2(p.x - 1.0, p.y - 5.0, 1.0, 1.0), Color("#1A1418"))
			cv.draw_rect(Rect2(p.x + 1.0, p.y - 5.0, 1.0, 1.0), Color("#1A1418"))
	# Таблички запаса — поверх живности.
	var hero = UI.player
	if hero != null and is_instance_valid(hero):
		for lb in shown_labels((hero as Node2D).global_position):
			WorkRod.stock_plate(self, lb[0], int(lb[1]), int(lb[2]))

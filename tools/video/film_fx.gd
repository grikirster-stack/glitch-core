extends Node2D
## Съёмка роликов (tools/llm_play.gd): реплики, приборы, частицы, тепло, линии поля, реквизит и кот-«актёр».
## Харнесс создаёт этот узел в процессе, который получил команду съёмки.
##
## Облачко — как у жителей Мурграда (VillageCat): светлая плашка с хвостиком, текст
## печатается по буквам, у каждого героя своя рамка. Кот-актёр — настоящий
## RainbowCat (его видят и клиенты по сети), только летает не сам, а куда скажут:
## к точке, за героем или стоит на месте.

const FONT_SIZE: int = 8
const TAG_SIZE: int = 7
## Число в углу иконки ярлыка: крупнее подписи, чтобы читалось поверх предмета.
const COUNT_SIZE: int = 9
const LINE_H: float = 9.0
const COLS: int = 26
## Букв в секунду: реплика печатается, пока её говорят.
const TYPE_CPS: float = 24.0
const FADE: float = 0.25
const C_PAPER: Color = Color(1.0, 0.97, 0.9)
const C_INK: Color = Color(0.2, 0.14, 0.18)
const C_EDGE: Color = Color(0.16, 0.12, 0.16)
const C_COLD := Color("#4c9aff")
const C_HOT := Color("#ff5036")

var game: Node = null
## Рамка облачка по нику (или "@cat").
var edge_colors: Dictionary = {}
## Облачка: {who, lines, chars, t, life}.
var bubbles: Array = []
## Очередь облачков (plan_say): {who, text, life, wait} — появится через wait секунд.
var say_queue: Array[Dictionary] = []
var _say_cols := 0  # исходный перенос по словам до COLS
var _say_clamp := Vector2(-INF, INF)
## Подписи к блокам (научпоп): {"at": Vector2 мир, "text", "color": Color, "t"} — мелким
## шрифтом с тёмной обводкой, появляются плавно.
var tags: Array = []

## Приборы в мире (научпоп, #452): градусник, стрелочный прибор, компас, «усики»
## электроскопа. В игре нет температуры, тока и зарядов — число в кадре ведёт режиссёр.
## id → {kind, at (px мира), min, max, value, to, rate, unit, label, color, t}.
var gauges: Dictionary = {}

## У каждого облака свои часы, частицы и сид. Координаты внутри лупы — в пикселях мира.
var dots: Dictionary[String, DotCloud] = {}
var heat_areas: Dictionary[String, HeatArea] = {}
var line_figures: Dictionary[String, LineFigure] = {}
var sprites: Dictionary[String, ExperimentSprite] = {}
## Табло из клеток (#609): разряды числа, таблица истинности, значения переменных, ряд ячеек памяти.
## В игре нет таблиц и крупных чисел в кадре — их ведёт режиссёр.
var boards: Dictionary[String, Board] = {}
## Круги множеств (#613): какие сундуки найдёт запрос с «И», «ИЛИ» и «НЕ». Поиска в игре нет —
## круги и заливку ведёт режиссёр.
var venns: Dictionary[String, VennFigure] = {}
## Листинг программы (#611): текст в ровной сетке, полоса на выполняемой строке и «экран» с выводом.
## Игра программ не исполняет: строку, значения и печать ведёт режиссёр.
var codes: Dictionary[String, CodeListing] = {}
## Блок-схемы (#612): блоки по видам, стрелки под прямым углом, огонёк шага идёт от блока к блоку.
## Игра алгоритмов не исполняет: какой блок горит и куда идёт огонёк, ведёт режиссёр.
var flows: Dictionary[String, FlowChart] = {}
var _glyph_w: Dictionary = {}  # ширина знака съёмочного шрифта по размеру: её спрашивает сетка листинга
## Свой WorldFX вне дерева: он хранит и старит только съёмочные дуги.
## Их рисует film_fx своей пиксельной кистью на материале свечения.
var _arc_fx: Node
var _sky_flash: ColorRect
var _bursts: Dictionary[int, Dictionary] = {}
var _last_burst: Dictionary = {}


## Один отправитель может сменить свой дубль, не сбивая серию другой камеры.
func start_arc(value, source: int) -> Dictionary:
	if not value is Dictionary:
		return {}
	var world: Node = get_node("/root/World")
	var bounds := Rect2(0, 0, world.W, world.H)
	var points: Array[Vector2] = []
	for key in ["from", "to"]:
		var xy = value.get(key)
		if not LineFigure._pair(xy):
			return {}
		var cell := Vector2(xy[0], xy[1])
		if not cell.is_finite() or not bounds.has_point(cell):
			return {}
		points.append((cell + Vector2(0.5, 0.5)) * float(world.TILE))
	var tint = value.get("color", "#8CEBFF")
	if not tint is String or not Color.html_is_valid(tint):
		return {}
	for key in ["n", "gap", "flash"]:
		if value.has(key) and not ExperimentSprite._number(value[key]):
			return {}
	var spec := {"from": value.from, "to": value.to, "color": "#" + Color.html(tint).to_html(false),
			"n": clampi(int(value.get("n", 1)), 1, 64), "gap": maxf(0.0, value.get("gap", 0.12)),
			"flash": clampf(value.get("flash", 0.0), 0.0, 1.0)}
	if _arc_fx == null:
		_arc_fx = load("res://scripts/ui/world_fx.gd").new()
	_last_burst = {"spec": spec, "from": points[0], "to": points[1], "fired": 0, "wait": 0.0}
	_bursts[source] = _last_burst
	_advance_burst(source, 0.0)
	_update_sky_flash()
	queue_redraw()
	return spec


func _advance_burst(source: int, delta: float) -> void:
	var burst := _bursts[source]
	var spec: Dictionary = burst.spec
	burst.wait -= delta
	while burst.wait <= 0.000001 and burst.fired < spec.n:
		_arc_fx.spawn_arc(burst.from, burst.to, Color(spec.color))
		burst.bolt = _arc_fx.arcs.back()
		burst.bolt.flash = spec.flash
		get_node("/root/Sfx").play_at("turret_zap", burst.to, -8.0)
		burst.fired += 1
		burst.wait += spec.gap
	if burst.fired == spec.n:
		_bursts.erase(source)


func _update_sky_flash() -> void:
	var strength := 0.0
	for bolt in _arc_fx.arcs:
		strength = maxf(strength, bolt.flash * (1.0 - float(bolt.t) / _arc_fx.ARC_LIFE))
	if strength > 0.0 and _sky_flash == null:
		var layer := CanvasLayer.new()
		layer.layer = -1  # над SkyBackdrop, под миром и HUD
		add_child(layer)
		_sky_flash = ColorRect.new()
		_sky_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(_sky_flash)
		_sky_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _sky_flash != null:
		_sky_flash.color = Color(0.88, 0.95, 1.0, strength)
		_sky_flash.visible = strength > 0.0


func arc_state() -> Dictionary:
	if _last_burst.is_empty():
		return {}
	var visible_now: bool = _arc_fx.arcs.has(_last_burst.bolt)
	return _last_burst.spec.merged({"fired": _last_burst.fired, "visible": visible_now,
			"flash_now": _sky_flash.color.a if _sky_flash != null else 0.0})


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_arc_fx):
		_arc_fx.free()


class DotCloud:
	var rect := Rect2(0, 0, 3, 2)  # углы лупы в клетках
	var mode := "solid"
	var color := Color("#BFE6F5")
	var temp := 0.5
	var target := 0.5
	var rate := 0.0
	var drift := Vector2.ZERO  # px мира / с
	var big := false
	var dust := Vector2.ZERO
	var dust_velocity := Vector2.ZERO
	var rng := RandomNumberGenerator.new()
	var phase := PackedVector2Array()
	var velocity := PackedVector2Array()
	## Положение (x, y) и радиус пузырька. При смене режима частицы сохраняют номера.
	var points := PackedVector3Array()
	var previous := PackedVector3Array()
	var blend := 1.0
	var clock := 0.0
	var offset := Vector2.ZERO

	func _init(cloud_seed: int) -> void:
		rng.seed = cloud_seed

	func configure(e: Dictionary, default_count: int) -> bool:
		var next_mode: String = e.get("mode", mode)
		if next_mode not in ["solid", "liquid", "gas", "bubbles", "lattice"]:
			return false
		if e.has("rect"):
			var r = e.rect
			if not r is Array or r.size() != 4:
				return false
			var origin := Vector2(r[0], r[1])
			var area := Rect2(origin, Vector2(r[2], r[3]) - origin).abs()
			if not area.has_area():
				return false
			var scale_by := area.size / rect.size
			dust *= scale_by
			for i in previous.size():
				previous[i] *= Vector3(scale_by.x, scale_by.y, 1.0)
			for i in points.size():
				points[i] *= Vector3(scale_by.x, scale_by.y, 1.0)
			rect = area
		if next_mode != mode:
			previous = points.duplicate()
			blend = 0.0
			mode = next_mode
		if e.has("color"):
			color = Color.from_string(e.color, color)
		if e.has("drift") and e.drift is Array and e.drift.size() == 2:
			drift = Vector2(e.drift[0], e.drift[1])
		if e.has("temp"):
			temp = clampf(e.temp, 0.0, 1.0)
			target = temp
			rate = 0.0
		if e.has("to"):
			target = clampf(e.to, 0.0, 1.0)
			var sec: float = e.get("sec", 0.0)
			if sec > 0.0:
				rate = absf(target - temp) / sec
			else:
				temp = target
				rate = 0.0
		if e.has("big"):
			if e.big and not big:
				dust = rect.size * 8.0
				dust_velocity = Vector2.ZERO
			big = bool(e.big)
		var n := maxi(0, int(e.get("n", default_count)))
		while phase.size() < n:
			phase.append(Vector2(rng.randf(), rng.randf()))
			velocity.append(Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(12.0, 23.0))
		points.resize(n)
		advance(0.0)
		return true

	func _pose(i: int, span: Vector2, cols: int, rows: int) -> Vector3:
		var p := phase[i]
		var travel := velocity[i] * clock / span
		var xy := Vector2.ZERO
		var radius := 1.0
		match mode:
			"solid", "lattice" when mode == "solid" or i % 2 == 0:
				var k := i if mode == "solid" else i >> 1
				xy = Vector2((k % cols + 0.5) / cols, (floorf(float(k) / cols) + 0.5) / rows)
				if mode == "solid":
					var shake := Vector2(sin(clock * 12.0 + p.x * TAU), cos(clock * 13.0 + p.y * TAU))
					xy += shake * temp * 1.6 / span
			"lattice":
				# Электроны проходят через край в соседний период решётки.
				xy = (p + travel + offset / span).posmod(1.0)
				var grid := Vector2(cols, rows)
				var cell := (xy * grid).floor()
				if int(cell.y) * cols + int(cell.x) < ceili(points.size() * 0.5):
					var node_xy := (cell + Vector2(0.5, 0.5)) / grid
					var gap := (xy - node_xy) * span
					var clearance := minf(3.0, 0.4 * minf(span.x / cols, span.y / rows))
					if gap.length_squared() < clearance * clearance:
						xy = node_xy + gap.normalized() * clearance / span
			"gas":
				xy = Vector2(pingpong(p.x + travel.x, 1.0), pingpong(p.y + travel.y, 1.0))
			"liquid":
				xy.x = pingpong(p.x + travel.x * 0.65, 1.0)
				xy.y = 0.79 + 0.17 * sin(p.y * TAU + clock * 1.8) + 0.04 * sin(xy.x * TAU + clock)
			"bubbles":
				var rise := fposmod(p.y + clock * (9.0 + absf(velocity[i].y)) / span.y, 1.0)
				xy = Vector2(p.x + 0.04 * sin(p.y * TAU + rise * TAU), 1.0 - rise)
				radius = 1.0 + 2.0 * rise
		xy = xy.clamp(Vector2.ZERO, Vector2.ONE) * span
		return Vector3(xy.x, xy.y, radius)

	func advance(dt: float) -> void:
		temp = move_toward(temp, target, rate * dt)
		clock += dt * (0.18 + temp * 1.82)
		offset += drift * dt
		blend = minf(1.0, blend + dt / 0.75)
		var size_px := rect.size * 16.0
		var margin := (size_px * 0.5).min(Vector2(4, 4))
		var span := (size_px - 2.0 * margin).max(Vector2(0.001, 0.001))
		var nodes := ceili(points.size() * 0.5) if mode == "lattice" else points.size()
		var cols := clampi(roundi(sqrt(nodes * span.x / span.y)), 1, maxi(1, nodes))
		var rows := maxi(1, ceili(float(nodes) / cols))
		var weight := smoothstep(0.0, 1.0, blend)
		for i in points.size():
			var pose := _pose(i, span, cols, rows) + Vector3(margin.x, margin.y, 0.0)
			if i < previous.size():
				pose = previous[i].lerp(pose, weight)
			if big and dt > 0.0:
				# Импульс даёт приближающаяся мелкая частица, пропускаем перенос через край.
				var motion := Vector2(pose.x - points[i].x, pose.y - points[i].y)
				var contact := dust - Vector2(pose.x, pose.y)
				if contact.length_squared() < 25.0 and motion.length_squared() < 16.0:
					var normal := contact.normalized()
					dust_velocity += normal * maxf(0.0, motion.dot(normal)) * 3.0
			points[i] = pose
		if blend >= 1.0:
			previous.clear()
		if big:
			dust = (dust + dust_velocity * dt).clamp(margin, size_px - margin)
			dust_velocity *= exp(-2.2 * dt)

## Ореол Стража (ролик «Страж рассвета»): кольцо красных ламп вокруг клетки-«головы».
## Лампы зажигаются по очереди, пока горит постройка-источник (нейрон — firing), и гаснут,
## когда она гаснет. {"at": [x, y], "src": [x, y], "n": 12, "r": 13.0, "force": true|false}.
var halo: Dictionary = {}
## Сколько ламп горит: 0..1 (по кругу от верхней).
var halo_k: float = 0.0
var _tile_overlay: Node2D = null

var cat: Node2D = null
## "": стоит; "to": летит к точке; "follow": держится у героя со сдвигом.
var cat_mode: String = ""
var cat_to: Vector2 = Vector2.ZERO
var cat_speed: float = 110.0
var cat_follow: String = ""
var cat_off: Vector2 = Vector2.ZERO
var _cat_vel: Vector2 = Vector2.ZERO
## «Перо» кота-актёра: пока оно опущено, кот оставляет за собой линию — рисующий исполнитель.
## Линии: [{"ink": Color, "pts": PackedVector2Array}], точки — в пикселях мира.
var cat_pen: bool = false
var cat_ink: Color = Color("#FFD86E")
var cat_trails: Array = []
## Стрелка у кота: куда он «смотрит», в градусах — 0 вправо, 90 вверх, дальше против часовой. Угол
## не сворачивается в круг: от 270 к 360 стрелка доворачивает налево, а не крутится назад.
var cat_head_on: bool = false
var cat_head: float = 0.0
var _cat_head_now: float = 0.0
## Скорость поворота стрелки, градусов в секунду.
const CAT_TURN := 360.0
var _bob: float = 0.0


func _ready() -> void:
	z_as_relative = false
	z_index = 60
	_tile_overlay = Node2D.new()
	_tile_overlay.z_as_relative = false
	_tile_overlay.z_index = 4   # над постройками (z 3), под героем (z 5)
	_tile_overlay.draw.connect(_draw_heat)
	_tile_overlay.draw.connect(_draw_halo)
	add_child(_tile_overlay)


## Облачка, подписи и ореол светят сами: ночная тьма мира (CanvasModulate) их не гасит —
## материал свечения слоя Emission, как у радужного кота.
func _sync_glow() -> void:
	if material != null:
		return
	var em: Node = get_tree().get_first_node_in_group("emission") if get_tree() != null else null
	if em != null and em.get("glow_material") != null:
		material = em.glow_material
		_tile_overlay.material = em.glow_material


func say(who: String, text: String, life: float) -> void:
	say_queue = say_queue.filter(func(q): return String(q["who"]) != who)
	_show_bubble(who, text, life)


func _show_bubble(who: String, text: String, life: float) -> void:
	bubbles = bubbles.filter(func(b): return String(b["who"]) != who)
	if text.strip_edges() == "":
		return
	var b := {"who": who, "text": text, "t": 0.0, "life": life}
	_shape_bubble(b, _say_bounds())
	bubbles.append(b)


## План облачков: [{in, who, text, t}] — облачко появится само через in секунд, пустой текст его уберёт.
## Часы те же, что у облачков. У говорящего одна очередь: новый план сменяет записи тех, кто в нём назван,
## а обычная реплика (say) снимает очередь говорящего. false — очистить всё.
func plan_say(plan) -> void:
	if plan is bool and not plan:
		say_queue.clear()
		return
	if not plan is Array:
		return
	var fresh: Array[Dictionary] = []
	var named := {}
	for one in plan:
		if not one is Dictionary or not ExperimentSprite._number(one.get("in", 0.0)):
			continue
		var who := String(one.get("who", ""))
		named[who] = true
		fresh.append({"who": who, "text": String(one.get("text", "")), "life": float(one.get("t", 4.0)),
				"wait": maxf(0.0, float(one.get("in", 0.0)))})
	say_queue = say_queue.filter(func(q): return not named.has(String(q["who"])))
	say_queue.append_array(fresh)


func _advance_say_queue(delta: float) -> void:
	var waiting: Array[Dictionary] = []
	for q in say_queue:
		q["wait"] = float(q["wait"]) - delta
		if float(q["wait"]) > 0.0:
			waiting.append(q)
		else:
			_show_bubble(String(q["who"]), String(q["text"]), float(q["life"]))
	say_queue = waiting


func set_say_style(style) -> void:
	if style is bool and not style:
		_say_cols = 0
		_say_clamp = Vector2(-INF, INF)
	elif style is Dictionary:
		if ExperimentSprite._number(style.get("cols")) and int(style.cols) >= 1:
			_say_cols = int(style.cols)
		var span = style.get("clamp")
		if span is bool and not span:
			_say_clamp = Vector2(-INF, INF)
		elif LineFigure._pair(span):
			var bounds := Vector2(span[0], span[1])
			if bounds.is_finite() and bounds.x < bounds.y:
				_say_clamp = bounds


## Границы в локальных пикселях слоя. Доли кадра следуют за камерой и зумом.
func _say_bounds() -> Vector2:
	if _say_clamp.x >= 0.0 and _say_clamp.y <= 1.0:
		var view := get_viewport_rect()
		var inv := get_global_transform_with_canvas().affine_inverse()
		var left := inv * Vector2(view.position.x + view.size.x * _say_clamp.x, 0)
		var right := inv * Vector2(view.position.x + view.size.x * _say_clamp.y, 0)
		return Vector2(ceilf(left.x), floorf(right.x))
	return Vector2(ceilf(_say_clamp.x - global_position.x), floorf(_say_clamp.y - global_position.x))


func hush() -> void:
	bubbles.clear()
	say_queue.clear()


## Ореол: словарь (см. halo) или пустой — убрать.
func set_halo(h: Dictionary) -> void:
	if h.is_empty():
		halo = {}
		halo_k = 0.0
		return
	var at: Array = h.get("at", halo.get("at", [0, 0]))
	var src: Array = h.get("src", halo.get("src", at))
	halo = {"at": Vector2(float(at[0]), float(at[1])), "src": Vector2i(int(src[0]), int(src[1])),
			"n": int(h.get("n", halo.get("n", 12))), "r": float(h.get("r", halo.get("r", 13.0))),
			"force": h.get("force", null)}


## Горит ли источник ореола: force (true/false) или свойство постройки в клетке src.
func _halo_on() -> bool:
	if halo.get("force") != null:
		return bool(halo["force"])
	var w: Node = get_node_or_null("/root/World")
	if w == null:
		return false
	var m = w.get("machines").get(halo["src"])
	if m == null or not is_instance_valid(m):
		return false
	for prop in ["firing", "on", "lit"]:
		var v = m.get(prop)
		if v != null:
			return bool(v)
	return false


## Подписи: [{"at": [клетка x, клетка y] (дробные — от угла клетки), "text": "…", "color": "#hex"}].
## Пустой список — убрать все.
## "items": [номер предмета, …] — ярлык с иконками предметов игры (как в рюкзаке): at — середина нижнего
## края ярлыка, text встаёт справа от иконок. "count" — число в углу последней иконки, как в ячейке рюкзака:
## ярлык остаётся шириной в иконки, а смена числа не заставляет его проявляться заново.
## Та же подпись на том же месте не проявляется заново: смена одной подписи не заставляет мигать остальные.
func set_tags(list: Array) -> void:
	var old: Array = tags
	tags = []
	for e in list:
		var at: Array = e.get("at", [0, 0])
		var spot := Vector2(float(at[0]) * 16.0, float(at[1]) * 16.0)
		var txt := String(e.get("text", ""))
		var items: Array[int] = []
		if e.get("items") is Array:
			for item in e["items"]:
				items.append(int(item))
		var count := ""
		if e.get("count") != null:
			count = Board._txt(e["count"])
		var age := 0.0
		for o in old:
			if String(o["text"]) == txt and (o["at"] as Vector2).is_equal_approx(spot) and o["items"] == items:
				age = float(o["t"])
				break
		tags.append({"at": spot, "text": txt, "color": Color(String(e.get("color", "#FFFFFF"))), "t": age,
				"items": items, "count": count})


## Подписи для статуса харнесса: текст, место в клетках и видимость 0…1.
func tags_state() -> Array:
	var out: Array = []
	for g in tags:
		var spot: Vector2 = g["at"]
		var row := {"text": String(g["text"]), "at": [snappedf(spot.x / 16.0, 0.01), snappedf(spot.y / 16.0, 0.01)],
				"alpha": snappedf(clampf(float(g["t"]) / 0.4, 0.0, 1.0), 0.01)}
		if not (g["items"] as Array).is_empty():
			row["items"] = g["items"]
		if String(g["count"]) != "":
			row["count"] = g["count"]
		out.append(row)
	return out


## Табло: список {id, at: [x, y], cell: [w, h], head, side, title, cells, set, mark, row, col, strike, cross, dim,
## ink, tone, font, grow, quick} или false — убрать все. Запись с тем же id меняет табло, а не создаёт второе;
## {"id": …, "remove": true} убирает одно, не трогая остальные. quick — быстрый счётчик: клетки этой записи
## меняются сразу, без «переворота» и вспышки (при смене чаще трёх раз в секунду их не прочитать).
func set_boards(list) -> void:
	if (list is bool and not list) or (list is Array and list.is_empty()):
		boards.clear()
		return
	if not list is Array:
		return
	for entry in list:
		if not entry is Dictionary:
			continue
		var id := String(entry.get("id", "board"))
		if bool(entry.get("remove", false)):
			boards.erase(id)
			continue
		var board: Board = boards.get(id)
		if board == null:
			board = Board.new()
			boards[id] = board
		board.configure(entry)


func boards_state() -> Dictionary:
	var out := {}
	for id in boards:
		out[id] = boards[id].state()
	return out


## Листинги (#611): список {id, at: [x, y], lang, title, lines, cols, nums, line, error, set, show, screen,
## screen_at, screen_cols, type, input, cursor, scale} или false — убрать все. Запись с тем же id меняет листинг,
## а не создаёт второй; {"id": …, "remove": true} убирает один, не трогая остальные.
func set_codes(list) -> void:
	if (list is bool and not list) or (list is Array and list.is_empty()):
		codes.clear()
		return
	if not list is Array:
		return
	for entry in list:
		if not entry is Dictionary:
			continue
		var id := String(entry.get("id", "code"))
		if bool(entry.get("remove", false)):
			codes.erase(id)
			continue
		var listing: CodeListing = codes.get(id)
		if listing == null:
			listing = CodeListing.new()
			codes[id] = listing
		listing.configure(entry)


func codes_state() -> Dictionary:
	var out := {}
	for id in codes:
		out[id] = codes[id].state()
	return out


## Блок-схемы (#612): список {id, at: [x, y], nodes, links, active, walk, speed, pause, grow, panel} или false —
## убрать все. Запись с тем же id меняет схему, а не создаёт вторую; {"id": …, "remove": true} убирает одну,
## не трогая остальные.
func set_flows(list) -> void:
	if (list is bool and not list) or (list is Array and list.is_empty()):
		flows.clear()
		return
	if not list is Array:
		return
	for entry in list:
		if not entry is Dictionary:
			continue
		var id := String(entry.get("id", "flow"))
		if bool(entry.get("remove", false)):
			flows.erase(id)
			continue
		var chart: FlowChart = flows.get(id)
		if chart == null:
			chart = FlowChart.new()
			flows[id] = chart
		chart.configure(entry)


func flows_state() -> Dictionary:
	var out := {}
	for id in flows:
		out[id] = flows[id].state()
	return out


## Круги множеств (#613): список {id, at: [x, y], r, gap, n, circles: [[x, y, r], …], show, mode, regions, labels,
## title, font, colors, fill, alpha, dim, box: [x0, y0, x1, y1], frame, draw, fade} или false — убрать все. Запись с тем же id меняет
## фигуру, а не создаёт вторую; {"id": …, "remove": true} убирает одну, не трогая остальные.
func set_venns(list) -> void:
	if (list is bool and not list) or (list is Array and list.is_empty()):
		venns.clear()
		return
	if not list is Array:
		return
	for entry in list:
		if not entry is Dictionary:
			continue
		var id := String(entry.get("id", "venn"))
		if bool(entry.get("remove", false)):
			venns.erase(id)
			continue
		var figure: VennFigure = venns.get(id)
		if figure == null:
			figure = VennFigure.new()
			venns[id] = figure
		figure.configure(entry)


func venns_state() -> Dictionary:
	var out := {}
	for id in venns:
		out[id] = venns[id].state()
	return out


## Приборы: список {id, kind, at: [x, y], min, max, value, to, sec, unit, label, color, scale}
## или false — убрать все. Запись с тем же id меняет прибор, а не создаёт второй.
## kind: thermo — столбик; dial — стрелка; compass — value в градусах от «вверх»;
## leaves — раскрытие листочков 0…1. to и sec — плавный ход к значению за время игры.
## scale — размер компаса и стрелочного прибора (1 — обычный); у крупного компаса по ободу деления.
## У dial (#659): marks — число промежутков шкалы (по умолчанию шесть), numbers — цифры у делений,
## plain — без числа под прибором, shake — дрожь стрелки в единицах шкалы (в статусе — заданное значение).
## who — ник героя, «@cat» или «@npc:4»: прибор едет за ним, at — сдвиг от точки над головой (клетки).
func set_gauges(list) -> void:
	if not (list is Array) or (list as Array).is_empty():
		gauges.clear()
		return
	for e in list:
		var id: String = String(e.get("id", "g"))
		var fresh: bool = not gauges.has(id)
		var g: Dictionary = gauges.get(id, {"kind": "thermo", "at": Vector2.ZERO, "min": 0.0, "max": 100.0,
				"value": 0.0, "to": 0.0, "rate": 0.0, "unit": "", "label": "", "color": Color("#FF6A4D"), "t": 0.0,
				"scale": 1.0, "who": ""})
		for k in ["kind", "unit", "label"]:
			if e.has(k):
				g[k] = String(e[k])
		for k in ["min", "max"]:
			if e.has(k):
				g[k] = float(e[k])
		if e.has("at"):
			g["at"] = Vector2(float(e["at"][0]) * 16.0, float(e["at"][1]) * 16.0)
		if e.has("color"):
			g["color"] = Color(String(e["color"]))
		if e.has("scale"):
			g["scale"] = clampf(float(e["scale"]), 0.5, 4.0)
		if e.has("who"):
			g["who"] = String(e["who"])
		for k in ["marks", "numbers", "plain", "shake"]:
			if e.has(k):
				g[k] = e[k]
		if e.has("value"):
			g["value"] = float(e["value"])
			g["to"] = float(e["value"])
			g["rate"] = 0.0
		elif fresh:
			g["value"] = float(g["min"])
			g["to"] = float(g["min"])
		if e.has("to"):
			g["to"] = float(e["to"])
			if e.has("sec") and float(e["sec"]) > 0.0:
				g["rate"] = absf(float(g["to"]) - float(g["value"])) / float(e["sec"])
			else:
				g["value"] = float(g["to"])
				g["rate"] = 0.0
		gauges[id] = g


## Показания приборов для статуса харнесса: id → значение.
func gauges_state() -> Dictionary:
	var out: Dictionary = {}
	for id in gauges:
		out[id] = snappedf(float(gauges[id]["value"]), 0.01)
	return out


func set_dots(list, world_seed: int) -> void:
	if list is Array and not list.is_empty():
		for e in list:
			if not e is Dictionary:
				continue
			var id := String(e.get("id", "dots"))
			var cloud: DotCloud = dots.get(id)
			var count := 36
			if cloud == null:
				cloud = DotCloud.new(world_seed ^ id.hash())
			else:
				count = cloud.points.size()
			if cloud.configure(e, count):
				dots[id] = cloud
	elif list is Array or (list is bool and not list):
		dots.clear()


func dots_state() -> Dictionary:
	var out := {}
	for id in dots:
		var c := dots[id]
		var particles := []
		for p in c.points:
			particles.append([snappedf(p.x, 0.1), snappedf(p.y, 0.1), snappedf(p.z, 0.1)])
		out[id] = {"mode": c.mode, "n": c.points.size(), "temp": snappedf(c.temp, 0.001), "to": c.target,
				"rect": [c.rect.position.x, c.rect.position.y, c.rect.end.x, c.rect.end.y],
				"color": "#" + c.color.to_html(false), "drift": [c.drift.x, c.drift.y], "points": particles,
				"big": c.big, "dust": [snappedf(c.dust.x, 0.1), snappedf(c.dust.y, 0.1)] if c.big else []}
	return out


func _physics_process(delta: float) -> void:
	if _arc_fx != null and (not _arc_fx.arcs.is_empty() or not _bursts.is_empty()):
		_arc_fx._advance_effects(delta)
		for source in _bursts.keys():
			_advance_burst(source, delta)
		_update_sky_flash()
	for id in dots:
		dots[id].advance(delta)
	for id in heat_areas:
		heat_areas[id].elapsed += delta
	for id in line_figures:
		line_figures[id].advance(delta)
	for id in sprites:
		sprites[id].advance(delta)
	for id in boards:
		boards[id].advance(delta)
	for id in venns:
		venns[id].advance(delta)
	for id in codes:
		codes[id].advance(delta)
	for id in flows:
		flows[id].advance(delta)


func set_sprites(list) -> void:
	if (list is bool and not list) or (list is Array and list.is_empty()):
		sprites.clear()
		return
	if not list is Array:
		return
	for entry in list:
		if not entry is Dictionary:
			continue
		var id := String(entry.get("id", "sprite"))
		var sprite: ExperimentSprite = sprites.get(id)
		if sprite == null:
			sprite = ExperimentSprite.new()
		if sprite.configure(entry):
			sprites[id] = sprite


func sprites_state() -> Dictionary:
	var out := {}
	for id in sprites:
		out[id] = sprites[id].state()
	return out


func set_lines(list) -> void:
	if (list is bool and not list) or (list is Array and list.is_empty()):
		line_figures.clear()
		return
	if not list is Array:
		return
	for e in list:
		if not e is Dictionary:
			continue
		var id := String(e.get("id", "line"))
		if e.get("remove", false):  # убрать одну фигуру в том же кадре, где меняются остальные
			line_figures.erase(id)
			continue
		var figure: LineFigure = line_figures.get(id)
		if figure == null:
			figure = LineFigure.new()
		if figure.configure(e):
			line_figures[id] = figure


func lines_state() -> Dictionary:
	var out := {}
	for id in line_figures:
		out[id] = line_figures[id].state()
	return out


func set_glow(list) -> void:
	if list is bool and not list:
		heat_areas.clear()
		return
	if not list is Array:
		return
	if list.is_empty():
		heat_areas.clear()
	for e in list:
		if not e is Dictionary:
			continue
		var id := String(e.get("id", "glow"))
		var area: HeatArea = heat_areas.get(id)
		if area == null:
			area = HeatArea.new()
		area.configure(e)
		if area.start.is_empty():
			heat_areas.erase(id)
		else:
			heat_areas[id] = area


func glow_state() -> Dictionary:
	var out := {}
	for id in heat_areas:
		var area := heat_areas[id]
		var cells := []
		for cell in area.start:
			cells.append([cell.x, cell.y, snappedf(area.level(cell), 0.001)])
		out[id] = {"cells": cells, "pulse": area.pulse}
		if area.target >= 0.0:
			out[id]["to"] = area.target
		if area.speed > 0.0:
			out[id]["spread"] = {"from": [area.source.x, area.source.y], "speed": area.speed}
	return out


func _draw_heat() -> void:
	for id in heat_areas:
		var area := heat_areas[id]
		var flicker := 0.80 + 0.20 * cos(TAU * area.elapsed)
		for cell in area.start:
			var heat := 2.0 * area.level(cell) - 1.0
			if is_zero_approx(heat):
				continue
			var col := C_COLD if heat < 0.0 else C_HOT
			col.a = 0.65 * absf(heat)
			if area.pulse and heat > 0.0:
				col.a *= flicker
			_tile_overlay.draw_rect(Rect2(Vector2(cell) * 16.0 - global_position, Vector2(16, 16)), col)


## Кот-актёр: tree уже есть, кот создан Game.cat_hatch_at. Сам он больше не летает.
func take_cat(c: Node2D) -> void:
	cat = c
	cat.set("net_puppet", true)
	cat_mode = ""
	_cat_vel = Vector2.ZERO


func cat_alive() -> bool:
	return cat != null and is_instance_valid(cat) and not cat.is_queued_for_deletion()


## Опустить или поднять «перо»: опущенное начинает новую линию там, где кот сейчас.
func cat_pen_set(down: bool) -> void:
	cat_pen = down and cat_alive()
	if cat_pen:
		cat_trails.append({"ink": cat_ink, "pts": PackedVector2Array([cat.global_position.round()])})


## Стереть всё нарисованное; с опущенным пером линия начинается заново.
func cat_erase() -> void:
	cat_trails.clear()
	cat_pen_set(cat_pen)


## Стрелка у кота: число — показать её и плавно довернуть к этому углу, false — убрать, true — вернуть.
## Первый показ — без поворота: стрелка сразу смотрит куда сказано.
func cat_head_set(value: Variant) -> void:
	if typeof(value) == TYPE_BOOL:
		cat_head_on = bool(value)
		return
	cat_head = float(value)
	if not cat_head_on:
		_cat_head_now = cat_head
	cat_head_on = true


## Кот-актёр для статуса харнесса: где он (в клетках), опущено ли перо, сколько линий и точек нарисовано,
## начало и конец последней линии — по ним режиссёр видит, замкнулась ли фигура. Со стрелкой — её угол:
## head — заданный, head_now — куда она смотрит сейчас.
func cat_state() -> Dictionary:
	var points := 0
	for stroke in cat_trails:
		points += (stroke["pts"] as PackedVector2Array).size()
	var out := {"alive": cat_alive(), "pen": cat_pen, "strokes": cat_trails.size(), "points": points}
	if cat_head_on:
		out["head"] = snappedf(cat_head, 0.1)
		out["head_now"] = snappedf(_cat_head_now, 0.1)
	if cat_alive():
		out["at"] = [snappedf(cat.global_position.x / 16.0, 0.01), snappedf(cat.global_position.y / 16.0, 0.01)]
	if not cat_trails.is_empty():
		var pts: PackedVector2Array = cat_trails[-1]["pts"]
		var tip: Vector2 = pts[pts.size() - 1]
		out["ends"] = [[snappedf(pts[0].x / 16.0, 0.01), snappedf(pts[0].y / 16.0, 0.01)],
				[snappedf(tip.x / 16.0, 0.01), snappedf(tip.y / 16.0, 0.01)]]
	return out


func _process(delta: float) -> void:
	_bob += delta
	if not say_queue.is_empty():
		_advance_say_queue(delta)
	for b in bubbles:
		b["t"] = float(b["t"]) + delta
	for g in tags:
		g["t"] = float(g["t"]) + delta
	for id in gauges:
		var gg: Dictionary = gauges[id]
		gg["t"] = float(gg["t"]) + delta
		if float(gg["rate"]) > 0.0:
			gg["value"] = move_toward(float(gg["value"]), float(gg["to"]), float(gg["rate"]) * delta)
	bubbles = bubbles.filter(func(b): return float(b["t"]) < float(b["life"]))
	_steer_cat(delta)
	_sync_glow()
	if not halo.is_empty():
		# Зажигаются по очереди за 0,8 с, гаснут быстрее.
		halo_k = move_toward(halo_k, 1.0 if _halo_on() else 0.0, delta * (1.25 if _halo_on() else 2.5))
	_tile_overlay.queue_redraw()
	queue_redraw()


func _steer_cat(delta: float) -> void:
	if not cat_alive():
		return
	var aim: Vector2 = cat.global_position
	if cat_mode == "to":
		aim = cat_to
	elif cat_mode == "follow":
		var h: Node2D = _hero(cat_follow)
		if h != null:
			aim = h.global_position + cat_off
	var to: Vector2 = aim - cat.global_position
	if cat_pen:
		# С опущенным пером кот чертит: летит по прямой с постоянной скоростью, не покачивается и встаёт
		# точно в точку. Отрезок выходит заданной длины, и фигура из отрезков сходится.
		if to.length() <= cat_speed * delta:
			_cat_vel = Vector2.ZERO
			cat.global_position = aim
		else:
			_cat_vel = to.normalized() * cat_speed
			cat.global_position += _cat_vel * delta
	else:
		# Мягкий подлёт: разгон и торможение, лёгкое покачивание в полёте.
		var want: Vector2 = Vector2.ZERO
		if to.length() > 1.0:
			var sp: float = minf(cat_speed, to.length() * 3.0)
			want = to.normalized() * sp
		_cat_vel = _cat_vel.move_toward(want, maxf(cat_speed, 60.0) * 3.0 * delta)
		cat.global_position += _cat_vel * delta + Vector2(0.0, sin(_bob * 3.0) * 6.0 * delta)
	if cat_head_on:
		_cat_head_now = move_toward(_cat_head_now, cat_head, CAT_TURN * delta)
	if cat_pen and not cat_trails.is_empty():
		var pts: PackedVector2Array = cat_trails[-1]["pts"]
		var spot: Vector2 = cat.global_position.round()
		# Точку, где кот встал, записываем всегда: по ней режиссёр сверяет конец линии.
		var reach: float = 0.5 if _cat_vel == Vector2.ZERO else 1.0
		if pts[pts.size() - 1].distance_to(spot) >= reach:
			pts.append(spot)
			cat_trails[-1]["pts"] = pts
	if _cat_vel.x < -6.0:
		cat.set("facing", -1)
	elif _cat_vel.x > 6.0:
		cat.set("facing", 1)


func _hero(nick: String) -> Node2D:
	if game == null:
		return null
	for h in game.players:
		if is_instance_valid(h) and String(h.nick) == nick:
			return h
	return null


## Точка над головой говорящего (мир). INF — его нет. Кроме героев: "@cat" — кот-актёр,
## "@npc:4" — житель Мурграда по номеру в Village.NPCS, "@at:351.5,38" — точка (клетки),
## "@folk:Пых" — странное существо по имени (scripts/entities/strange_folk.gd), "@cast:Гость" —
## актёр выпуска (setup "cast").
func _anchor(who: String) -> Vector2:
	if who == "@cat":
		return cat.global_position + Vector2(0.0, -14.0) if cat_alive() else Vector2.INF
	if who.begins_with("@folk:"):
		var folk: Node = get_tree().get_first_node_in_group("strange_folk")
		return folk.call("head_of", who.substr(6)) if folk != null else Vector2.INF
	if who.begins_with("@cast:"):
		var cast: Node = get_tree().get_first_node_in_group("film_cast")
		return cast.call("head_of", who.substr(6)) if cast != null else Vector2.INF
	if who.begins_with("@at:"):
		var xy: PackedStringArray = who.substr(4).split(",")
		return Vector2(float(xy[0]) * 16.0, float(xy[1]) * 16.0) if xy.size() == 2 else Vector2.INF
	if who.begins_with("@npc:"):
		var w: Node = get_node_or_null("/root/World")
		for n in (w.get("village_npcs") if w != null else []):
			if is_instance_valid(n) and int(n.get("index")) == int(who.substr(5)) and (n as Node2D).visible:
				return (n as Node2D).global_position + Vector2(0.0, -26.0)
		return Vector2.INF
	var h: Node2D = _hero(who)
	if h == null:
		return Vector2.INF
	return h.global_position + Vector2(0.0, -24.0)


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	# Круги множеств — под подписями, табло и облачками.
	for id in venns:
		_draw_venn(font, venns[id])
	if _arc_fx != null and not _arc_fx.arcs.is_empty():
		var cv := PixelCanvas.live(self)
		for bolt in _arc_fx.arcs:
			var k: float = 1.0 - float(bolt.t) / _arc_fx.ARC_LIFE
			cv.draw_polyline(bolt.pts, Color(bolt.color, 0.65 * k), 3)
			cv.draw_polyline(bolt.pts, Color(Color.WHITE, k), 1)
	if not sprites.is_empty() or not line_figures.is_empty():
		var canvas := PixelCanvas.live(self)
		for id in sprites:
			var sprite := sprites[id]
			draw_set_transform((sprite.cell * 16.0 - global_position).round(), 0.0, Vector2.ONE * sprite.size_factor)
			sprite.draw(canvas)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		for id in line_figures:
			line_figures[id].draw(canvas, global_position)
	for index in cat_trails.size():
		_draw_trail(cat_trails[index], cat_pen and index == cat_trails.size() - 1)
	_draw_cat_head()
	for id in dots:
		_draw_dots(dots[id])
	for g in tags:
		var a: float = clampf(float(g["t"]) / 0.4, 0.0, 1.0)
		if not (g["items"] as Array).is_empty():
			_draw_item_tag(font, g, a)
			continue
		var txt: String = String(g["text"])
		var tw: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE).x
		var p: Vector2 = Vector2(g["at"]) - global_position - Vector2(tw * 0.5, 0.0)
		draw_rect(Rect2(roundf(p.x) - 2.0, roundf(p.y) - TAG_SIZE + 1.0, roundf(tw) + 4.0, TAG_SIZE + 2.0),
				Color(0.08, 0.07, 0.1, 0.78 * a))
		draw_string(font, Vector2(roundf(p.x), roundf(p.y)), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE,
				Color(Color(g["color"]), a))
	for id in boards:
		_draw_board(font, boards[id])
	for id in codes:
		_draw_code(font, codes[id])
	for id in flows:
		_draw_flow(font, flows[id])
	for id in gauges:
		_draw_gauge(font, gauges[id])
	for b in bubbles:
		var at: Vector2 = _anchor(String(b["who"]))
		if not at.is_finite():
			continue
		_bubble(font, b, at - global_position)


func _draw_dots(c: DotCloud) -> void:
	var corner := (c.rect.position * 16.0 - global_position).round()
	var frame := Rect2(corner, (c.rect.size * 16.0).round())
	draw_rect(frame, Color("#162333e8"))
	draw_rect(frame, Color(c.color, 0.60), false, -1.0)
	for i in c.points.size():
		var dot := c.points[i]
		var p := corner + Vector2(dot.x, dot.y).round()
		if c.mode == "bubbles":
			var r := roundi(dot.z)
			var inset := 2 if r >= 3 else 1
			var edge := 2 * (r - inset) + 1
			# Ступенчатый контур и блик оставляют середину пузырька прозрачной.
			for side in [-1, 1]:
				draw_rect(Rect2(p.x - r + inset, p.y + side * r, edge, 1), c.color)
				draw_rect(Rect2(p.x + side * r, p.y - r + inset, 1, edge), c.color)
				if inset == 2:
					for sx in [-2, 2]:
						draw_rect(Rect2(p.x + sx, p.y + side * 2, 1, 1), c.color)
			draw_rect(Rect2(p.x - r + 1, p.y - r + 1, 1, 1), Color.WHITE)
		elif c.mode == "lattice" and i % 2 == 0:
			draw_rect(Rect2(p - Vector2.ONE, Vector2(3, 3)), c.color.darkened(0.3))
			draw_rect(Rect2(p, Vector2.ONE), c.color)
		else:
			var col := Color("#ffe28c") if c.mode == "lattice" else c.color
			draw_rect(Rect2(p - Vector2.ONE, Vector2(2, 2)), col)
	if c.big:
		var p := corner + c.dust.round()
		draw_rect(Rect2(p.x - 3, p.y - 2, 7, 5), Color("#e6a14c"))
		draw_rect(Rect2(p.x - 2, p.y - 3, 5, 7), Color("#e6a14c"))
		draw_rect(Rect2(p.x - 1, p.y - 2, 2, 2), Color("#fff1b2"))


## Линия кота-актёра: тёмная подложка и цветная середина. У линии, которую кот ведёт сейчас, хвост
## под самим котом не рисуется: линия выходит из-под него, а не лежит поверх.
func _draw_trail(stroke: Dictionary, live: bool) -> void:
	var pts: PackedVector2Array = stroke["pts"]
	var count: int = pts.size()
	if live and cat_alive():
		while count > 0 and pts[count - 1].distance_to(cat.global_position) < 7.0:
			count -= 1
	if count < 2:
		return
	var path := PackedVector2Array()
	for k in count:
		path.append(pts[k] - global_position)
	draw_polyline(path, Color(0.08, 0.07, 0.1, 0.55), 4.0)
	var ink: Color = stroke["ink"]
	draw_polyline(path, ink, 2.0)


## Стрелка у кота-актёра: белый треугольник с тёмной каймой перед котом, по направлению взгляда.
func _draw_cat_head() -> void:
	if not cat_head_on or not cat_alive():
		return
	var dir := Vector2.from_angle(-deg_to_rad(_cat_head_now))
	var mid: Vector2 = cat.global_position - global_position + dir * 13.0
	draw_colored_polygon(_cat_head_shape(mid, dir, 6.5), Color(0.08, 0.07, 0.1, 0.9))
	draw_colored_polygon(_cat_head_shape(mid, dir, 4.0), Color.WHITE)


## Треугольник стрелки: остриё — на size вперёд от середины mid, основание — позади неё.
func _cat_head_shape(mid: Vector2, dir: Vector2, size: float) -> PackedVector2Array:
	var side: Vector2 = dir.orthogonal() * size * 0.85
	var back: Vector2 = mid - dir * size * 0.7
	return PackedVector2Array([mid + dir * size, back + side, back - side])


## Плашка с текстом по центру точки p (как у подписей): значение и подпись прибора.
func _plate(font: Font, p: Vector2, txt: String, col: Color, a: float) -> void:
	if txt == "":
		return
	var tw: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE).x
	var q: Vector2 = Vector2(roundf(p.x - tw * 0.5), roundf(p.y))
	draw_rect(Rect2(q.x - 2.0, q.y - TAG_SIZE + 1.0, roundf(tw) + 4.0, TAG_SIZE + 2.0), Color(0.08, 0.07, 0.1, 0.78 * a))
	draw_string(font, q, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE, Color(col, a))


## Текст по центру точки at: длинный сжимается по ширине до max_w, squash < 1 — «переворот» клетки табло.
func _fit_text(font: Font, at: Vector2, txt: String, size: int, max_w: float, color: Color, squash: float = 1.0) -> void:
	if txt == "":
		return
	var width: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var fit: float = minf(1.0, max_w / maxf(width, 1.0))
	var base: float = roundf((font.get_ascent(size) - font.get_descent(size)) * 0.5)
	draw_set_transform(at.round(), 0.0, Vector2(fit, squash))
	draw_string(font, Vector2(roundf(-width * 0.5), base), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Рамка толщиной thick пикселей по внутреннему краю прямоугольника.
func _frame_rect(rect: Rect2, color: Color, thick: float = 1.0) -> void:
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, thick)), color)
	draw_rect(Rect2(rect.position.x, rect.end.y - thick, rect.size.x, thick), color)
	draw_rect(Rect2(rect.position, Vector2(thick, rect.size.y)), color)
	draw_rect(Rect2(rect.end.x - thick, rect.position.y, thick, rect.size.y), color)


## Строка в ровной сетке: каждый знак стоит по центру своей клетки, широкий сжат до её ширины.
## tints — цвета по знакам; где их нет, знак рисуется цветом ink. zoom — масштаб листинга.
func _glyphs(font: Font, corner: Vector2, text: String, tints: Array, ink: Color, limit: int, zoom: float) -> void:
	var cell: Vector2 = CodeListing.CELL * zoom
	var base: float = corner.y + cell.y - 2.0 * zoom
	# Крупный листинг рисуется шрифтом своего размера, а не растянутым мелким: знаки остаются чёткими.
	var size: int = roundi(TAG_SIZE * zoom)
	# Знак встаёт на целый пиксель мира, а в дробном масштабе — на четверть: иначе шаг букв скачет.
	var snap: float = 1.0 if is_equal_approx(zoom, roundf(zoom)) else 0.25
	for k in mini(text.length(), limit):
		var ch: String = text[k]
		if ch == " ":
			continue
		var key: String = "%d %s" % [size, ch]
		var w: float = _glyph_w.get(key, -1.0)
		if w < 0.0:
			w = font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			_glyph_w[key] = w
		var color: Color = ink
		if k < tints.size():
			var tint: Color = tints[k]
			color = Color(tint, ink.a)
		draw_set_transform(Vector2(roundf((corner.x + (k + 0.5) * cell.x) / snap) * snap, base), 0.0,
				Vector2(minf(1.0, cell.x / maxf(w, 1.0)), 1.0))
		draw_string(font, Vector2(roundf(-w * 0.5 / snap) * snap, 0.0), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size,
				color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Листинг программы (#611): тёмная панель, полоса на выполняемой строке, красная черта под ошибкой;
## под листингом или в своём месте — «экран» с выводом и мигающим курсором.
func _draw_code(font: Font, c: CodeListing) -> void:
	var zoom: float = c.scale
	var cell: Vector2 = CodeListing.CELL * zoom
	var cols: int = c.width()
	var count: int = c.lines.size()
	if count == 0 and not c.screen_on:
		return
	var appear: float = clampf(c.elapsed / 0.25, 0.0, 1.0)
	var pad: Vector2 = Vector2(3.0, 2.0) * zoom
	var gutter: float = (2.0 * cell.x + pad.x) if c.nums else 0.0
	var origin: Vector2 = (c.at - global_position).round()
	var size: Vector2 = Vector2(gutter + cols * cell.x + 2.0 * pad.x, count * cell.y + 2.0 * pad.y)
	var accent: Color = Color("#FFD86E")
	if count > 0:
		draw_rect(Rect2(origin - Vector2.ONE, size + Vector2(2.0, 2.0)), Color(C_EDGE, appear))
		draw_rect(Rect2(origin, size), Color(Color("#1B2330"), appear))
		if c.title != "":
			_plate(font, Vector2(origin.x + size.x * 0.5, origin.y - 4.0), c.title, Color("#FFE6A8"), appear)
		if c.nums:
			draw_rect(Rect2(origin.x, origin.y, gutter, size.y), Color(0.08, 0.07, 0.1, 0.6 * appear))
		if c.line > 0 and c.bar > 0.0:
			draw_rect(Rect2(origin.x + 1.0, roundf(origin.y + pad.y + (c.bar - 1.0) * cell.y), size.x - 2.0, cell.y),
					Color(accent, 0.3 * appear))
		var left: float = origin.x + gutter + pad.x
		for i in c.visible():
			var top: float = origin.y + pad.y + i * cell.y
			if c.changed.has(i):
				draw_rect(Rect2(origin.x + 1.0, top, size.x - 2.0, cell.y),
						Color(accent, 0.7 * (1.0 - c.changed[i] / CodeListing.FLASH) * appear))
			if c.nums:
				_glyphs(font, Vector2(origin.x + zoom, top), str(i + 1).lpad(2), [],
						Color(CodeListing.REMARK, appear), 2, zoom)
			_glyphs(font, Vector2(left, top), c.lines[i], c.paints[i], Color(CodeListing.INK, appear), cols, zoom)
			if c.error == i + 1:
				draw_rect(Rect2(left, top + cell.y - zoom, mini(c.lines[i].length(), cols) * cell.x, zoom),
						Color(Color("#FF5036"), appear))
	if not c.screen_on:
		return
	var wide: int = c.screen_width()
	var corner: Vector2 = origin + Vector2(0.0, size.y + 3.0) if count > 0 else origin
	if c.screen_at.is_finite():
		corner = (c.screen_at - global_position).round()
	var box: Vector2 = Vector2(wide * cell.x + 2.0 * pad.x, maxi(c.screen.size(), 1) * cell.y + 2.0 * pad.y)
	var glow: Color = Color("#8EE07A")
	draw_rect(Rect2(corner - Vector2.ONE, box + Vector2(2.0, 2.0)), Color(C_EDGE, appear))
	draw_rect(Rect2(corner, box), Color(Color("#0C1410"), appear))
	var last: int = c.screen.size() - 1
	for i in c.screen.size():
		var text: String = c.screen[i]
		var tints: Array = []
		var from: int = c.inputs.get(i, -1)
		if from >= 0:
			for k in text.length():
				tints.append(Color("#FFE6A8") if k >= from else glow)
		_glyphs(font, corner + Vector2(pad.x, pad.y + i * cell.y),
				text.substr(0, int(floorf(c.typed))) if i == last else text, tints, Color(glow, appear), wide, zoom)
	if c.cursor and fmod(c.elapsed, 0.8) < 0.5:
		var column: int = 0 if last < 0 else mini(int(floorf(c.typed)), wide - 1)
		draw_rect(Rect2(corner.x + pad.x + column * cell.x, corner.y + pad.y + zoom + maxi(last, 0) * cell.y,
				cell.x - zoom, cell.y - 2.0 * zoom), Color(glow, appear))


## Блок-схема (#612): тёмная панель, блоки по видам — овал, прямоугольник, параллелограмм, ромб, — стрелки
## под прямым углом и подписи у их начала. Горящий блок — жёлтый; огонёк шага — яркая точка на стрелке.
func _draw_flow(font: Font, f: FlowChart) -> void:
	if f.nodes.is_empty():
		return
	var origin: Vector2 = (f.at - global_position).round()
	var appear: float = clampf(f.elapsed / 0.25, 0.0, 1.0)
	var shown: float = f.shown()
	var accent: Color = Color("#FFD86E")
	var wire: Color = Color("#9DB2D6")
	var body: Color = Color("#2B3850")
	var ink: Color = Color("#DDF5E4")
	var cv := PixelCanvas.live(self)
	if f.panel:
		var box: Rect2 = f.bounds().grow(6.0)
		draw_rect(Rect2(origin + box.position - Vector2.ONE, box.size + Vector2(2.0, 2.0)), Color(C_EDGE, appear))
		draw_rect(Rect2(origin + box.position, box.size), Color(Color("#1B2330"), appear))
	# Блоки проявляются по порядку; стрелка видна, когда видны оба её блока.
	var alpha: Array[float] = []
	for i in f.nodes.size():
		alpha.append(appear * clampf(shown - float(i), 0.0, 1.0))
	for link in f.links:
		var a: float = minf(alpha[f.index(String(link["from"]))], alpha[f.index(String(link["to"]))])
		if a <= 0.0:
			continue
		var path := PackedVector2Array()
		for p in (link["pts"] as PackedVector2Array):
			path.append(origin + p)
		cv.draw_polyline(path, Color(wire, a), 1.0)
		var tip: Vector2 = path[-1]
		var dir: Vector2 = (tip - path[-2]).normalized()
		var wing: Vector2 = dir.orthogonal() * 3.0
		cv.draw_colored_polygon(PackedVector2Array([tip, tip - dir * 5.0 + wing, tip - dir * 5.0 - wing]), Color(wire, a))
	for i in f.nodes.size():
		var a: float = alpha[i]
		if a <= 0.0:
			continue
		var node: Dictionary = f.nodes[i]
		var mid: Vector2 = origin + (node["mid"] as Vector2)
		var size: Vector2 = node["size"]
		var kind: String = String(node["kind"])
		var lit: bool = String(node["id"]) == f.active
		var fill: Color = body
		var edge: Color = wire
		var pen: Color = ink
		if lit:
			fill = accent.lerp(Color.WHITE, 0.3 * (0.5 + 0.5 * sin(f.elapsed * 7.0)))
			edge = Color("#FFF6D8")
			pen = C_INK
		var shape: PackedVector2Array = _flow_shape(kind, mid, size * 0.5)
		cv.draw_colored_polygon(shape, Color(fill, a))
		shape.append(shape[0])
		cv.draw_polyline(shape, Color(edge, a), 1.0)
		var lines: Array = node["lines"]
		var room: float = size.x * 0.66 if kind == "if" else size.x - 6.0
		for k in lines.size():
			_fit_text(font, Vector2(mid.x, mid.y + (k - (lines.size() - 1) * 0.5) * FlowChart.ROW), String(lines[k]),
					TAG_SIZE, room, Color(pen, a))
	# Подписи стрелок — поверх блоков, вплотную к началу стрелки: над горизонтальной, справа от вертикальной.
	# «Да» — зелёная, «нет» — красная. На панели подпись без плашки: так она встаёт и у короткой стрелки.
	for link in f.links:
		var text: String = String(link["text"])
		var a: float = minf(alpha[f.index(String(link["from"]))], alpha[f.index(String(link["to"]))])
		if text == "" or a <= 0.0:
			continue
		var pts: PackedVector2Array = link["pts"]
		var start: Vector2 = origin + pts[0]
		var go: Vector2 = (pts[1] - pts[0]).normalized()
		var wide: float = roundf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE).x)
		var left: Vector2 = start + Vector2(3.0 if go.x >= 0.0 else -3.0 - wide, -3.0)
		if absf(go.y) > 0.5:
			left = start + Vector2(4.0, 8.0 if go.y > 0.0 else -3.0)
		var tint: Color = Color("#FFE6A8")
		if text.to_lower() == "да":
			tint = Color("#8EE07A")
		elif text.to_lower() == "нет":
			tint = Color("#FF8A7A")
		if f.panel:
			draw_string(font, left.round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE, Color(tint, a))
		else:
			_plate(font, left + Vector2(wide * 0.5, 0.0), text, tint, a)
	if f.moving():
		var spot: Vector2 = (origin + f.light()).round()
		draw_rect(Rect2(spot - Vector2(3.0, 3.0), Vector2(7.0, 7.0)), Color(accent, 0.35 * appear))
		draw_rect(Rect2(spot - Vector2(2.0, 2.0), Vector2(5.0, 5.0)), Color(accent, appear))
		draw_rect(Rect2(spot - Vector2.ONE, Vector2(3.0, 3.0)), Color(Color.WHITE, appear))


## Контур блока схемы по часовой стрелке: mid — середина, half — половина размера. Ромб — развилка,
## параллелограмм — ввод и вывод, овал со срезанными углами — начало и конец, прямоугольник — действие.
func _flow_shape(kind: String, mid: Vector2, half: Vector2) -> PackedVector2Array:
	var x0: float = mid.x - half.x
	var x1: float = mid.x + half.x
	var y0: float = mid.y - half.y
	var y1: float = mid.y + half.y
	match kind:
		"if":
			return PackedVector2Array([Vector2(mid.x, y0), Vector2(x1, mid.y), Vector2(mid.x, y1), Vector2(x0, mid.y)])
		"io":
			return PackedVector2Array([Vector2(x0 + FlowChart.LEAN, y0), Vector2(x1, y0), Vector2(x1 - FlowChart.LEAN, y1),
					Vector2(x0, y1)])
		"start", "end":
			var cut: float = minf(4.0, half.y - 1.0)
			return PackedVector2Array([Vector2(x0 + cut, y0), Vector2(x1 - cut, y0), Vector2(x1, y0 + cut),
					Vector2(x1, y1 - cut), Vector2(x1 - cut, y1), Vector2(x0 + cut, y1), Vector2(x0, y1 - cut),
					Vector2(x0, y0 + cut)])
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])


## Ярлык с иконками предметов игры (те же, что в рюкзаке): at — середина нижнего края, текст — справа от иконок.
func _draw_item_tag(font: Font, g: Dictionary, a: float) -> void:
	var db: Node = get_node_or_null("/root/DB")
	if db == null:
		return
	var icons: Array = g["items"]
	var txt: String = String(g["text"])
	var text_w: float = 0.0
	if txt != "":
		text_w = roundf(font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE).x) + 3.0
	var width: float = 16.0 * icons.size() + text_w
	var corner: Vector2 = (Vector2(g["at"]) - global_position - Vector2(width * 0.5, 16.0)).round()
	draw_rect(Rect2(corner - Vector2.ONE, Vector2(width + 2.0, 18.0)), Color(0.08, 0.07, 0.1, 0.78 * a))
	for i in icons.size():
		draw_texture(db.call("item_texture", int(icons[i])), corner + Vector2(16.0 * i, 0.0), Color(1.0, 1.0, 1.0, a))
	if txt != "":
		draw_string(font, corner + Vector2(16.0 * icons.size() + 2.0, 11.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1,
				TAG_SIZE, Color(Color(g["color"]), a))
	var count: String = String(g["count"])
	if count != "":
		# Число поверх нижнего правого угла последней иконки: светлое, в тёмной обводке толщиной в пиксель.
		var count_w: float = roundf(font.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, COUNT_SIZE).x)
		var spot: Vector2 = corner + Vector2(16.0 * icons.size() - count_w, 15.0)
		var edge := Color(0.08, 0.07, 0.1, a)
		for shift: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1),
				Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			draw_string(font, spot + shift, count, HORIZONTAL_ALIGNMENT_LEFT, -1, COUNT_SIZE, edge)
		draw_string(font, spot, count, HORIZONTAL_ALIGNMENT_LEFT, -1, COUNT_SIZE, Color(Color(g["color"]), a))


## Круги множеств (#613). Рисунок — пиксельный, в размерах мира. Заливка идёт построчно: каждая область
## красится один раз, и полупрозрачные слои не складываются на пересечении. Контур — точками по окружности.
func _draw_venn(font: Font, v: VennFigure) -> void:
	var shift: Vector2 = global_position.round()
	var spots: Array[Vector2] = v.centers()
	var rect: Rect2 = v.bounds()
	var note: Color = VennFigure.NOTE
	var top: int = floori(rect.position.y)
	var bottom: int = ceili(rect.end.y)
	var crown: float = INF
	for i in v.count:
		top = mini(top, floori(spots[i].y - v.reach(i)))
		bottom = maxi(bottom, ceili(spots[i].y + v.reach(i)))
		crown = minf(crown, spots[i].y - v.reach(i) - shift.y)
	# Тень на невыбранном появляется вместе с заливкой: найденное остаётся светлым.
	var shade: float = v.dim * v.peak()
	for y in range(top, bottom):
		var line: float = float(y) + 0.5
		var cuts: Array[float] = [roundf(rect.position.x), roundf(rect.end.x)]
		var spans: Array[Vector2] = []
		for i in v.count:
			var reach: float = v.reach(i) * v.reach(i) - (line - spots[i].y) * (line - spots[i].y)
			if not v.shown[i] or reach <= 0.0:
				spans.append(Vector2(INF, -INF))
				continue
			var half: float = sqrt(reach)
			var span: Vector2 = Vector2(ceilf(spots[i].x - half - 0.5), floorf(spots[i].x + half - 0.5) + 1.0)
			spans.append(span)
			cuts.append(span.x)
			cuts.append(span.y)
		cuts.sort()
		for k in cuts.size() - 1:
			if cuts[k + 1] <= cuts[k]:
				continue
			var mid: float = (cuts[k] + cuts[k + 1]) * 0.5
			var mask: int = 0
			for i in v.count:
				if mid >= spans[i].x and mid < spans[i].y:
					mask |= 1 << i
			# Область «снаружи» кончается у рамки.
			if mask == 0 and not rect.has_point(Vector2(mid, line)):
				continue
			var level: float = v.level[mask]
			var strip: Rect2 = Rect2(cuts[k] - shift.x, float(y) - shift.y, cuts[k + 1] - cuts[k], 1.0)
			if level > 0.0:
				draw_rect(strip, Color(v.fill, v.alpha * level))
			if shade * (1.0 - level) > 0.0:
				draw_rect(strip, Color(0.08, 0.07, 0.1, shade * (1.0 - level)))
	var frame_k: float = 1.0 if v.frame else v.level[0]
	if frame_k > 0.0:
		var border: Rect2 = Rect2(rect.position.round() - shift, rect.size.round())
		_frame_rect(border.grow(1.0), Color(C_EDGE, frame_k))
		_frame_rect(border, Color(note, frame_k))
	# Сначала тёмная подложка всех кругов, потом цветные линии: круги не перечёркивают друг друга.
	for layer in 2:
		var dot: float = 4.0 if layer == 0 else 2.0
		for i in v.count:
			if not v.shown[i]:
				continue
			var steps: int = maxi(12, ceili(TAU * v.reach(i)))
			var color: Color = C_EDGE if layer == 0 else v.colors[i]
			for k in roundi(v.drawn[i] * steps):
				var angle: float = TAU * float(k) / float(steps) - PI * 0.5
				var p: Vector2 = (spots[i] - shift + Vector2(cos(angle), sin(angle)) * v.reach(i)).round()
				draw_rect(Rect2(p - Vector2(dot, dot) * 0.5, Vector2(dot, dot)), color)
	var head: float = crown - 5.0
	for i in mini(v.count, v.labels.size()):
		if not v.shown[i] or v.labels[i] == "":
			continue
		var center: Vector2 = spots[i] - shift
		var seen: float = clampf(v.drawn[i] * 2.0, 0.0, 1.0)
		var lined: bool = v.spots.is_empty()   # круги расставлены самим рисунком: два рядом или три треугольником
		if lined and v.count == 3 and i == 2:
			_plate(font, Vector2(center.x, center.y + v.reach(i) + 4.0 + TAG_SIZE), v.labels[i], v.colors[i], seen)
			continue
		# Подписи двух верхних кругов расходятся в стороны, чтобы не лечь друг на друга.
		var lean: float = (-0.4 if i == 0 else 0.4) * v.reach(i) if lined and v.count > 1 else 0.0
		_plate(font, Vector2(center.x + lean, center.y - v.reach(i) - 5.0), v.labels[i], v.colors[i], seen)
		head = minf(head, center.y - v.reach(i) - 10.0 - TAG_SIZE)
	if v.title == "":
		return
	# Запрос — над подписями кругов и над рамкой, по её середине: одна плашка, куски своего цвета идут подряд.
	head = minf(head, rect.position.y - shift.y - 5.0)
	var shown: float = clampf(v.title_age / 0.25, 0.0, 1.0)
	var width: float = 0.0
	for part in v.title_parts:
		width += font.get_string_size(String(part[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, v.font_size).x
	var pen: Vector2 = Vector2(roundf(rect.get_center().x - shift.x - width * 0.5), roundf(head))
	draw_rect(Rect2(pen.x - 3.0, pen.y - v.font_size, roundf(width) + 6.0, v.font_size + 3.0),
			Color(0.08, 0.07, 0.1, 0.85 * shown))
	for part in v.title_parts:
		var piece: String = String(part[0])
		draw_string(font, pen, piece, HORIZONTAL_ALIGNMENT_LEFT, -1, v.font_size, Color(part[1] as Color, shown))
		pen.x += font.get_string_size(piece, HORIZONTAL_ALIGNMENT_LEFT, -1, v.font_size).x


## Табло (#609). Рисунок — пиксельный, в размерах мира: клетка мира — 16 px, клетка табло — Board.cell.
func _draw_board(font: Font, b: Board) -> void:
	var cols: int = b.columns()
	var count: int = b.rows.size()
	if cols == 0 or count == 0:
		return
	var screen: bool = b.tone == "screen"
	var paper: Color = Color("#1B2330") if screen else C_PAPER
	var ink: Color = Color("#DDF5E4") if screen else C_INK
	var grid: Color = Color("#3B4A63") if screen else Color(C_EDGE, 0.45)
	var accent: Color = Color("#FFD86E")
	var strip: Color = Color(0.08, 0.07, 0.1, 0.85)
	var note: Color = Color("#FFE6A8")
	var origin: Vector2 = (b.at - global_position).round()
	var size: Vector2 = Vector2(cols * b.cell.x, count * b.cell.y)
	var appear: float = clampf(b.elapsed / 0.25, 0.0, 1.0)
	var shown: float = b.shown()
	var head_h: float = TAG_SIZE + 3.0
	draw_rect(Rect2(origin - Vector2(2.0, 2.0), size + Vector2(4.0, 4.0)), Color(C_EDGE, appear))
	draw_rect(Rect2(origin - Vector2.ONE, size + Vector2(2.0, 2.0)), Color(paper, appear))
	var top: float = origin.y - 2.0
	if not b.head.is_empty():
		top -= head_h
		draw_rect(Rect2(origin.x - 2.0, top, size.x + 4.0, head_h), Color(strip, strip.a * appear))
		for c in mini(cols, b.head.size()):
			_fit_text(font, Vector2(origin.x + (c + 0.5) * b.cell.x, top + head_h * 0.5), b.head[c], TAG_SIZE,
					b.cell.x - 1.0, Color(note, appear))
	if not b.side.is_empty():
		var side_w: float = 0.0
		for label in b.side:
			side_w = maxf(side_w, font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE).x)
		side_w = roundf(side_w) + 5.0
		draw_rect(Rect2(origin.x - 2.0 - side_w, origin.y - 2.0, side_w, size.y + 4.0), Color(strip, strip.a * appear))
		for r in mini(count, b.side.size()):
			_fit_text(font, Vector2(origin.x - 2.0 - side_w * 0.5, origin.y + (r + 0.5) * b.cell.y), b.side[r], TAG_SIZE,
					side_w - 2.0, Color(note, appear * clampf(shown - float(r), 0.0, 1.0)))
	if b.title != "":
		_plate(font, Vector2(origin.x + size.x * 0.5, top - 3.0), b.title, note, appear)
	# Столбец перечёркнут крест-накрест: вертикальная черта слилась бы с единицами. Крест лежит под цифрами,
	# чтобы они читались.
	if not b.cross.is_empty():
		var pen := PixelCanvas.live(self)
		for c in b.cross:
			if c >= 0 and c < cols:
				var box: Rect2 = Rect2(origin.x + c * b.cell.x + 3.0, origin.y + 2.0, b.cell.x - 6.0, size.y - 5.0)
				pen.draw_line(box.position, box.end, Color("#E8483A", 0.85 * appear), 2.0)
				pen.draw_line(Vector2(box.end.x, box.position.y), Vector2(box.position.x, box.end.y),
						Color("#E8483A", 0.85 * appear), 2.0)
	for r in count:
		var row_alpha: float = clampf(shown - float(r), 0.0, 1.0) * appear
		for c in cols:
			var key: Vector2i = Vector2i(c, r)
			var rect: Rect2 = Rect2(origin + Vector2(c * b.cell.x, r * b.cell.y), b.cell)
			if r == b.row or c == b.col:
				draw_rect(rect, Color(accent, 0.38 * appear))
			var squash: float = 1.0
			if b.changed.has(key):
				var age: float = b.changed[key]
				draw_rect(rect, Color(accent, 0.8 * (1.0 - age / Board.FLASH)))
				squash = clampf(age / Board.FLIP, 0.1, 1.0)
			var txt: String = b.text(r, c)
			if txt != "" and row_alpha > 0.0:
				var color: Color = b.ink.get(key, ink)
				if b.dim.has(key):
					color.a *= 0.35
				_fit_text(font, rect.get_center(), txt, b.font_size, b.cell.x - 2.0, Color(color, color.a * row_alpha), squash)
	for c in range(1, cols):
		draw_rect(Rect2(origin.x + c * b.cell.x, origin.y, 1.0, size.y), Color(grid, grid.a * appear))
	for r in range(1, count):
		draw_rect(Rect2(origin.x, origin.y + r * b.cell.y, size.x, 1.0), Color(grid, grid.a * appear))
	for key in b.mark:
		if key.x >= 0 and key.x < cols and key.y >= 0 and key.y < count:
			_frame_rect(Rect2(origin + Vector2(key.x * b.cell.x, key.y * b.cell.y), b.cell).grow(1.0), Color(accent, appear), 2.0)
	for r in b.strike:
		if r >= 0 and r < count:
			draw_rect(Rect2(origin.x + 1.0, origin.y + roundf((r + 0.5) * b.cell.y), size.x - 2.0, 1.0), Color("#E8483A", appear))


## Прибор (#452). Рисунок — пиксельный, в размерах мира: клетка — 16 px.
func _draw_gauge(font: Font, g: Dictionary) -> void:
	var a: float = clampf(float(g["t"]) / 0.3, 0.0, 1.0)
	var spot: Vector2 = Vector2(g["at"])
	if String(g.get("who", "")) != "":
		var head: Vector2 = _anchor(String(g["who"]))
		if not head.is_finite():
			return
		spot += head
	var c: Vector2 = (spot - global_position).round()
	var lo: float = float(g["min"])
	var hi: float = float(g["max"])
	var v: float = float(g["value"])
	var k: float = clampf((v - lo) / maxf(0.0001, hi - lo), 0.0, 1.0)
	var ink: Color = Color(C_EDGE, a)
	var paper: Color = Color(C_PAPER, a)
	var col: Color = Color(Color(g["color"]), a)
	var num: String = ("%d" % roundi(v)) if hi - lo >= 20.0 else ("%.1f" % v)
	var below: float = 22.0
	match String(g["kind"]):
		"dial":
			var ds: float = float(g.get("scale", 1.0))
			var marks: int = maxi(1, int(g.get("marks", 6)))
			var numbered: bool = bool(g.get("numbers", false))
			var plain: bool = bool(g.get("plain", false))
			draw_rect(Rect2(c.x - 16.0 * ds, c.y - 12.0 * ds, 32.0 * ds, 23.0 * ds), ink)
			draw_rect(Rect2(c.x - 16.0 * ds + 1.0, c.y - 12.0 * ds + 1.0, 32.0 * ds - 2.0, 23.0 * ds - 2.0), paper)
			var pivot: Vector2 = c + Vector2(0.0, 7.0 * ds)
			for i in marks + 1:
				var ta: float = lerpf(-1.05, 1.05, float(i) / float(marks))
				var td: Vector2 = Vector2(sin(ta), -cos(ta))
				# Длинное деление — каждое третье на шкале в шесть промежутков; с цифрами все короткие: место — цифрам.
				var major: bool = not numbered and (marks != 6 or i % 3 == 0)
				draw_line(pivot + td * (12.0 if major else 13.5) * ds, pivot + td * 15.5 * ds, ink, 1.0)
				if numbered:
					_fit_text(font, pivot + td * 10.5 * ds, str(roundi(lerpf(lo, hi, float(i) / float(marks)))),
							maxi(6, roundi(3.0 * ds)), 9.0, ink)
			# Дрожь: стрелка гуляет вокруг значения, как под помехой; само значение (и статус) не меняется.
			var shown: float = k
			var shake: float = float(g.get("shake", 0.0))
			if shake > 0.0:
				var wobble: float = 0.6 * sin(float(g["t"]) * 13.0) + 0.4 * sin(float(g["t"]) * 31.0 + 1.3)
				shown = clampf(k + shake / maxf(0.0001, hi - lo) * wobble, 0.0, 1.0)
			var na: float = lerpf(-1.05, 1.05, shown)
			draw_line(pivot, pivot + Vector2(sin(na), -cos(na)) * 14.0 * ds, col, 1.5 * ds)
			draw_circle(pivot, 2.0 * ds, ink)
			if not plain:
				_plate(font, c + Vector2(0.0, 12.0 * ds + 8.0), num + String(g["unit"]), Color.WHITE, a)
			below = 12.0 * ds + (9.0 if plain else 17.0)
		"compass":
			var size: float = float(g.get("scale", 1.0))
			var rim: float = 12.0 * size
			draw_circle(c, rim, ink)
			draw_circle(c, rim - 1.0, paper)
			if size > 1.0:
				for i in 8:
					var tick: Vector2 = Vector2.UP.rotated(TAU * float(i) / 8.0)
					draw_line(c + tick * (rim - 1.0 - (3.0 if i % 2 == 0 else 1.5) * size), c + tick * (rim - 1.0), ink, 1.0)
			var ca: float = deg_to_rad(v)
			var cd: Vector2 = Vector2(sin(ca), -cos(ca))
			draw_line(c, c + cd * 9.0 * size, Color(0.9, 0.25, 0.2, a), 2.5 * size)
			draw_line(c, c - cd * 9.0 * size, Color(0.3, 0.5, 0.9, a), 2.5 * size)
			draw_circle(c, 1.5 * size, ink)
			below = rim + 10.0
		"leaves":
			draw_line(c + Vector2(0.0, -10.0), c + Vector2(0.0, 2.0), ink, 2.0)
			draw_circle(c + Vector2(0.0, -14.0), 4.5, ink)
			draw_circle(c + Vector2(0.0, -14.0), 3.5, col)
			var sp: float = 0.06 + 0.8 * k
			for s in [-1.0, 1.0]:
				draw_line(c + Vector2(0.0, 2.0), c + Vector2(0.0, 2.0) + Vector2(sin(sp) * s, cos(sp)) * 14.0, col, 2.0)
		_:
			draw_rect(Rect2(c.x - 4.0, c.y - 20.0, 8.0, 34.0), ink)
			draw_rect(Rect2(c.x - 3.0, c.y - 19.0, 6.0, 32.0), paper)
			draw_circle(c + Vector2(0.0, 15.0), 6.5, ink)
			draw_circle(c + Vector2(0.0, 15.0), 5.5, col)
			var h: float = 4.0 + 26.0 * k
			draw_rect(Rect2(c.x - 1.5, c.y + 12.0 - h, 3.0, h), col)
			for i in 6:
				draw_rect(Rect2(c.x + 4.0, c.y + 9.0 - float(i) * 5.2, 3.0 if i % 5 == 0 else 2.0, 1.0), ink)
			_plate(font, c + Vector2(16.0, -4.0), num + String(g["unit"]), Color.WHITE, a)
			below = 29.0
	_plate(font, c + Vector2(0.0, below), String(g["label"]), Color(C_PAPER), a)


## Ореол: лампы по кругу. Тёмные — бордовые стекляшки; горящие — оранжевое ядро,
## красная оправа и мягкое свечение; всё кольцо чуть дышит.
func _draw_halo() -> void:
	if halo.is_empty():
		return
	var c: Vector2 = Vector2(halo["at"]) * 16.0 + Vector2(8.0, 8.0) - global_position
	var n: int = maxi(3, int(halo["n"]))
	var r: float = float(halo["r"])
	var lit_n: float = halo_k * float(n)
	var pulse: float = 0.85 + 0.15 * sin(_bob * 5.0)
	if halo_k > 0.0:
		_tile_overlay.draw_circle(c, r + 7.0, Color(1.0, 0.3, 0.12, 0.10 * halo_k * pulse))
		_tile_overlay.draw_circle(c, r + 3.0, Color(1.0, 0.45, 0.2, 0.08 * halo_k * pulse))
	for i in n:
		var ang: float = -PI * 0.5 + TAU * float(i) / float(n)
		var p: Vector2 = (c + Vector2(cos(ang), sin(ang)) * r).round()
		var k: float = clampf(lit_n - float(i), 0.0, 1.0)
		if k > 0.0:
			_tile_overlay.draw_circle(p, 4.5, Color(1.0, 0.35, 0.15, 0.30 * k * pulse))
		_tile_overlay.draw_rect(Rect2(p - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color("#2A0A0A"))
		_tile_overlay.draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), Color("#6E1A16").lerp(Color("#FF4A2A"), k))
		_tile_overlay.draw_rect(Rect2(p - Vector2(0.5, 1.0), Vector2(2.0, 2.0)), Color("#8E2A22").lerp(Color("#FFD9A0"), k))


func _shape_bubble(b: Dictionary, bounds: Vector2) -> void:
	var limit := bounds.y - bounds.x - 12.0  # два поля по 4 px и две рамки по 2 px
	if b.get("limit") == limit and b.get("cols") == _say_cols:
		return
	var lines := _wrap(b.text, _say_cols, limit)
	var w: float = 0.0
	var chars := 0
	for l in lines:
		w = maxf(w, _text_width(l))
		chars += l.length()
	b.life = maxf(b.life, float(chars) / TYPE_CPS + 1.0)
	b.merge({"limit": limit, "cols": _say_cols, "lines": lines, "w": w}, true)


func _bubble_rect(b: Dictionary, at: Vector2) -> Rect2:
	var bounds := _say_bounds()
	_shape_bubble(b, bounds)
	var h: float = LINE_H * b.lines.size() + 4.0
	var width := roundf(float(b.w) + 8.0)
	if width + 4.0 > bounds.y - bounds.x:
		return Rect2()  # даже одна буква с рамкой не помещается
	var x := clampf(roundf(at.x - float(b.w) * 0.5 - 4.0), bounds.x + 2.0, bounds.y - width - 2.0)
	return Rect2(x, roundf(at.y - h - 3.0), width, h)


func bubbles_state() -> Dictionary:
	var state := {}
	for b in bubbles:
		var at := _anchor(b.who)
		if at.is_finite():
			var rect := _bubble_rect(b, at - global_position)
			if rect.has_area():
				var border := rect.grow(2)
				var tip := _tail_step(rect, at.x - global_position.x, 1)
				state[b.who] = {"lines": b.lines, "bounds": [border.position.x + global_position.x,
						border.end.x + global_position.x], "tip": [tip.position.x + global_position.x,
						tip.end.x + global_position.x] if tip.has_area() else []}
	return state


func _tail_step(r: Rect2, speaker_x: float, half_width: int) -> Rect2:
	var border := r.grow(2)
	var x := roundf(speaker_x)
	if x < border.position.x or x > border.end.x:
		return Rect2()
	var left := maxf(x - half_width, border.position.x)
	var right := minf(x + half_width, border.end.x)
	return Rect2(left, r.end.y + (2 if half_width == 1 else 0), right - left, half_width)


func _bubble(font: Font, b: Dictionary, at: Vector2) -> void:
	var r := _bubble_rect(b, at)
	if not r.has_area():
		return
	var t: float = float(b["t"])
	var life: float = float(b["life"])
	var a: float = clampf(minf(t / FADE, (life - t) / FADE), 0.0, 1.0)
	var lines: PackedStringArray = b["lines"]
	var edge: Color = edge_colors.get(String(b["who"]), C_EDGE)
	draw_rect(r.grow(2.0), Color(C_EDGE, a))
	draw_rect(r.grow(1.0), Color(edge, a))
	draw_rect(r, Color(C_PAPER, a))
	# Хвостик к говорящему: две ступеньки.
	for step in [2, 1]:
		var tail := _tail_step(r, at.x, step)
		if tail.has_area():
			draw_rect(tail, Color(edge, a))
	var left := int(t * TYPE_CPS)
	for k in lines.size():
		var l: String = lines[k]
		if left <= 0:
			break
		var part: String = l.substr(0, mini(left, l.length()))
		left -= l.length()
		draw_string(font, Vector2(r.position.x + 4.0, r.position.y + 2.0 + LINE_H * float(k + 1) - 1.0),
				part, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(C_INK, a))


static func _text_width(text: String) -> float:
	return ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x


static func _wrap(text: String, cols: int, limit: float) -> PackedStringArray:
	var split_long := cols > 0 or not is_inf(limit)
	if cols == 0:
		cols = COLS
	var out: PackedStringArray = PackedStringArray()
	var line: String = ""
	for word in text.split(" ", false):
		if not line.is_empty():
			var joined := line + " " + word
			if joined.length() <= cols and (is_inf(limit) or _text_width(joined) <= limit):
				line = joined
				continue
			out.append(line)
		if split_long and (word.length() > cols or _text_width(word) > limit):
			line = ""
			for ch in word:
				if not line.is_empty() and (line.length() >= cols or _text_width(line + ch) > limit):
					out.append(line)
					line = ""
				line += ch
		else:
			line = word
	if line != "":
		out.append(line)
	return out


## Табло: сетка клеток с текстом. Внутри клетка — Vector2i(столбец, строка); в командах и статусе — [строка, столбец].
## Часы — игровые секунды: по ним идут проявление строк, «переворот» и вспышка изменённой клетки.
class Board:
	const FLIP := 0.3      # клетка «переворачивается» на новое значение, с
	const FLASH := 0.8     # вспышка изменённой клетки гаснет, с
	var at := Vector2.ZERO
	var cell := Vector2(12.0, 12.0)
	var head: Array[String] = []
	var side: Array[String] = []
	var rows: Array[Array] = []
	var changed: Dictionary[Vector2i, float] = {}
	var mark: Array[Vector2i] = []
	var dim: Array[Vector2i] = []
	var strike: Array[int] = []
	var cross: Array[int] = []   # перечёркнутые столбцы
	var ink: Dictionary[Vector2i, Color] = {}
	var row := -1
	var col := -1
	var tone := "paper"
	var font_size := 8
	var title := ""
	var grow := 0.0
	var elapsed := 0.0

	func columns() -> int:
		var n := head.size()
		for line in rows:
			n = maxi(n, line.size())
		return n

	func text(r: int, c: int) -> String:
		if r < 0 or r >= rows.size() or c < 0 or c >= rows[r].size():
			return ""
		return String(rows[r][c])

	## Сколько строк уже проявилось; дробная часть — строка проявляется.
	func shown() -> float:
		if grow <= 0.0:
			return float(rows.size())
		return float(rows.size()) * clampf(elapsed / grow, 0.0, 1.0)

	func advance(delta: float) -> void:
		elapsed += delta
		for key in changed.keys():
			changed[key] += delta
			if changed[key] >= FLASH:
				changed.erase(key)

	## JSON отдаёт числа дробными: 5.0 в клетке — это «5».
	static func _txt(value) -> String:
		if value is float and value == floorf(value):
			return str(int(value))
		return str(value)

	static func _strings(value) -> Array[String]:
		var out: Array[String] = []
		if value is Array:
			for item in value:
				out.append(_txt(item))
		return out

	static func _cells(value) -> Array[Vector2i]:
		var out: Array[Vector2i] = []
		if value is Array:
			for pair in value:
				if pair is Array and pair.size() >= 2:
					out.append(Vector2i(int(pair[1]), int(pair[0])))
		return out

	static func _index(value) -> int:
		return int(value) if (value is float or value is int) else -1

	func _put(r: int, c: int, value: String, flash: bool) -> void:
		if r < 0 or c < 0 or r > 63 or c > 63:
			return
		while rows.size() <= r:
			rows.append([])
		var line: Array = rows[r]
		while line.size() <= c:
			line.append("")
		if String(line[c]) != value:
			line[c] = value
			if flash:
				changed[Vector2i(c, r)] = 0.0

	func configure(e: Dictionary) -> void:
		var spot = e.get("at")
		if spot is Array and spot.size() == 2:
			at = Vector2(float(spot[0]) * 16.0, float(spot[1]) * 16.0)
		var box = e.get("cell")
		if box is Array and box.size() == 2:
			# Широкая клетка вмещает строку текста целиком: шаг плана, примету, название.
			cell = Vector2(roundf(clampf(float(box[0]), 6.0, 160.0)), roundf(clampf(float(box[1]), 6.0, 64.0)))
		if e.has("head"):
			head = _strings(e["head"])
		if e.has("side"):
			side = _strings(e["side"])
		if e.has("title"):
			title = String(e["title"])
		if e.has("tone"):
			tone = "screen" if String(e["tone"]) == "screen" else "paper"
		if e.has("font"):
			font_size = clampi(int(e["font"]), 6, 32)
		var flip := not bool(e.get("quick", false))
		var table = e.get("cells")
		if table is Array:
			# Новое табло проявляется целиком; в готовом вспыхивают только изменившиеся клетки.
			var fresh := rows.is_empty()
			rows.resize(mini(rows.size(), table.size()))
			for r in table.size():
				var line = table[r]
				if not line is Array:
					continue
				if r < rows.size():
					rows[r].resize(mini(rows[r].size(), line.size()))
				for c in line.size():
					_put(r, c, _txt(line[c]), flip and not fresh)
				if r >= rows.size():
					rows.append([])
		var edits = e.get("set")
		if edits is Array:
			for item in edits:
				if item is Array and item.size() >= 3:
					_put(int(item[0]), int(item[1]), _txt(item[2]), flip)
		if e.has("mark"):
			mark = _cells(e["mark"])
		if e.has("dim"):
			dim = _cells(e["dim"])
		if e.has("strike"):
			strike.clear()
			if e["strike"] is Array:
				for r in e["strike"]:
					strike.append(int(r))
		if e.has("cross"):
			cross.clear()
			if e["cross"] is Array:
				for c in e["cross"]:
					cross.append(int(c))
		if e.has("ink"):
			ink.clear()
			if e["ink"] is Array:
				for item in e["ink"]:
					if item is Array and item.size() >= 3:
						ink[Vector2i(int(item[1]), int(item[0]))] = Color(String(item[2]))
		if e.has("row"):
			row = _index(e["row"])
		if e.has("col"):
			col = _index(e["col"])
		if e.has("grow"):
			grow = maxf(0.0, float(e["grow"]))
			elapsed = 0.0

	static func _pairs(cells: Array[Vector2i]) -> Array:
		var out: Array = []
		for key in cells:
			out.append([key.y, key.x])
		return out

	func state() -> Dictionary:
		var flashing: Array[Vector2i] = []
		flashing.assign(changed.keys())
		var pairs := _pairs(flashing)
		pairs.sort()
		var inks: Array = []
		for key in ink:
			inks.append([key.y, key.x, "#" + ink[key].to_html(false)])
		inks.sort()
		var cols := columns()
		return {"at": [snappedf(at.x / 16.0, 0.01), snappedf(at.y / 16.0, 0.01)], "cell": [cell.x, cell.y],
				"size": [cols, rows.size()], "head": head, "side": side, "title": title, "cells": rows.duplicate(true),
				"mark": _pairs(mark), "dim": _pairs(dim), "strike": strike, "cross": cross, "ink": inks, "row": row,
				"col": col,
				"tone": tone, "font": font_size, "changed": pairs, "shown": snappedf(shown(), 0.01),
				"rect": [at.x, at.y, at.x + cols * cell.x, at.y + rows.size() * cell.y]}


## Листинг программы: строки в ровной сетке знаков, как в редакторе. Служебные слова, числа и строки в кавычках
## раскрашены, полоса плавно переезжает на выполняемую строку. «Экран» печатает вывод по буквам, ввод — другим
## цветом. Часы — игровые секунды.
class CodeListing:
	const WORDS := {
		"pascal": ["program", "var", "const", "begin", "end", "if", "then", "else", "while", "do", "for", "to",
				"downto", "repeat", "until", "integer", "real", "boolean", "char", "string", "array", "of", "div",
				"mod", "and", "or", "not", "true", "false", "read", "readln", "write", "writeln"],
		"kumir": ["алг", "нач", "кон", "если", "то", "иначе", "все", "нц", "кц", "пока", "для", "от", "до", "раз",
				"цел", "вещ", "лог", "сим", "лит", "таб", "ввод", "вывод", "нс", "и", "или", "не", "да", "нет"],
	}
	const CELL := Vector2(5.0, 9.0)   # клетка знака, px мира
	const INK := Color("#DDF5E4")
	const KEY := Color("#FFD86E")
	const NUMBER := Color("#8CD3FF")
	const QUOTED := Color("#FFB07A")
	const REMARK := Color("#8A93A6")
	const MAX_COLS := 28
	const TYPE_CPS := 24.0            # знаков экрана в секунду
	const BAR_SPEED := 12.0           # строк в секунду: полоса переезжает, а не прыгает
	const FLASH := 0.5                # сколько секунд светится изменённая строка
	var at := Vector2.ZERO            # левый верхний угол, px мира
	var lang := "plain"
	var title := ""
	var lines: Array[String] = []
	var paints: Array = []            # цвета знаков по строкам
	var cols := 0                     # ширина в знаках; 0 — по самой длинной строке
	var nums := false                 # номера строк слева
	var line := 0                     # выполняемая строка, с единицы; 0 — полосы нет
	var bar := 0.0                    # где полоса сейчас
	var error := 0                    # строка с ошибкой; 0 — нет
	var show := -1                    # сколько строк видно; −1 — все
	var changed: Dictionary[int, float] = {}
	var screen_on := false
	var screen: Array[String] = []
	var screen_at := Vector2.INF      # свой угол экрана; иначе экран стоит под листингом
	var screen_cols := 0              # ширина экрана в знаках; 0 — как у листинга
	var typed := 0.0                  # сколько знаков последней строки экрана уже напечатано
	var inputs: Dictionary[int, int] = {}   # строка экрана → с какого знака в ней идёт ввод
	var cursor := false
	var scale := 1.0                  # масштаб: короткий листинг рисуют вдвое крупнее
	var elapsed := 0.0

	func width() -> int:
		if cols > 0:
			return cols
		var longest := 4
		for text in lines:
			longest = maxi(longest, text.length())
		return mini(longest, MAX_COLS)

	func screen_width() -> int:
		return screen_cols if screen_cols > 0 else width()

	func visible() -> int:
		return lines.size() if show < 0 else mini(show, lines.size())

	func advance(delta: float) -> void:
		elapsed += delta
		if line > 0:
			bar = move_toward(bar, float(line), BAR_SPEED * delta)
		if not screen.is_empty():
			typed = minf(typed + TYPE_CPS * delta, float(screen[-1].length()))
		for key in changed.keys():
			changed[key] += delta
			if changed[key] >= FLASH:
				changed.erase(key)

	## JSON отдаёт числа дробными: 5.0 в строке — это «5».
	static func _txt(value) -> String:
		if value is float and value == floorf(value):
			return str(int(value))
		return str(value)

	static func _int(value, fallback: int) -> int:
		return int(value) if (value is float or value is int) else fallback

	static func _word_char(ch: String) -> bool:
		return ch == "_" or ch.is_valid_int() or ch.to_lower() != ch.to_upper()

	func _paint(text: String) -> Array[Color]:
		var out: Array[Color] = []
		out.resize(text.length())
		out.fill(INK)
		if lang == "plain":
			return out
		var words: Array = WORDS[lang]
		var quote := "'" if lang == "pascal" else "\""
		var i := 0
		while i < text.length():
			var ch := text[i]
			if ch == quote:
				var close := text.find(quote, i + 1)
				if close < 0:
					close = text.length() - 1
				for k in range(i, close + 1):
					out[k] = QUOTED
				i = close + 1
			elif (lang == "pascal" and text.substr(i, 2) == "//") or (lang == "kumir" and ch == "|"):
				for k in range(i, text.length()):
					out[k] = REMARK
				break
			elif _word_char(ch):
				var stop := i
				while stop < text.length() and _word_char(text[stop]):
					stop += 1
				var word := text.substr(i, stop - i)
				var tint := INK
				if word.is_valid_int():
					tint = NUMBER
				elif words.has(word.to_lower()):
					tint = KEY
				for k in range(i, stop):
					out[k] = tint
				i = stop
			else:
				i += 1
		return out

	func _repaint() -> void:
		paints.clear()
		for text in lines:
			paints.append(_paint(text))

	func configure(e: Dictionary) -> void:
		var spot = e.get("at")
		if spot is Array and spot.size() == 2:
			at = Vector2(float(spot[0]) * 16.0, float(spot[1]) * 16.0)
		if e.has("lang"):
			lang = String(e["lang"]) if WORDS.has(String(e["lang"])) else "plain"
		if e.has("title"):
			title = String(e["title"])
		if e.has("cols"):
			cols = clampi(_int(e["cols"], 0), 0, MAX_COLS)
		if e.has("nums"):
			nums = bool(e["nums"])
		if e.has("scale"):
			scale = clampf(float(e["scale"]) if (e["scale"] is float or e["scale"] is int) else 1.0, 1.0, 3.0)
		if e.get("lines") is Array:
			lines.clear()
			for text in e["lines"]:
				lines.append(_txt(text))
			changed.clear()
		if e.get("set") is Array:
			# Строка меняется на месте и на полсекунды вспыхивает; номера строк — с единицы.
			for pair in e["set"]:
				if pair is Array and pair.size() >= 2:
					var index := _int(pair[0], 0) - 1
					if index >= 0 and index < 64:
						while lines.size() <= index:
							lines.append("")
						if lines[index] != _txt(pair[1]):
							lines[index] = _txt(pair[1])
							changed[index] = 0.0
		_repaint()
		if e.has("show"):
			show = _int(e["show"], -1)
		if e.has("line"):
			line = clampi(_int(e["line"], 0), 0, lines.size())
			if bar <= 0.0 or line == 0:
				bar = float(line)
		if e.has("error"):
			error = _int(e["error"], 0)
		var place = e.get("screen_at")
		if place is Array and place.size() == 2:
			screen_at = Vector2(float(place[0]) * 16.0, float(place[1]) * 16.0)
		if e.has("screen_cols"):
			screen_cols = clampi(_int(e["screen_cols"], 0), 0, MAX_COLS)
		if e.has("screen"):
			# Строки экрана целиком; false — убрать экран.
			screen.clear()
			inputs.clear()
			screen_on = e["screen"] is Array
			if screen_on:
				for text in e["screen"]:
					screen.append(_txt(text))
			typed = float(screen[-1].length()) if not screen.is_empty() else 0.0
		if e.has("type"):
			# Новая строка вывода печатается по буквам.
			screen_on = true
			screen.append(_txt(e["type"]))
			typed = 0.0
		if e.has("input"):
			# Ввод допечатывается в конец последней строки своим цветом.
			screen_on = true
			if screen.is_empty():
				screen.append("")
			var last := screen.size() - 1
			if not inputs.has(last):
				inputs[last] = screen[last].length()
			typed = minf(typed, float(screen[last].length()))
			screen[last] += _txt(e["input"])
		if e.has("cursor"):
			cursor = bool(e["cursor"])
			screen_on = screen_on or cursor

	func state() -> Dictionary:
		var marks: Array = []
		for index in inputs:
			marks.append([index, inputs[index]])
		marks.sort()
		return {"at": [snappedf(at.x / 16.0, 0.01), snappedf(at.y / 16.0, 0.01)], "lang": lang, "title": title,
				"lines": lines.duplicate(), "cols": width(), "nums": nums, "shown": visible(), "line": line,
				"bar": snappedf(bar, 0.01), "error": error, "screen_on": screen_on, "screen": screen.duplicate(),
				"typed": int(floorf(typed)), "inputs": marks, "cursor": cursor, "scale": scale,
				"size": [((2.0 * CELL.x + 3.0 if nums else 0.0) + width() * CELL.x + 6.0) * scale,
						(lines.size() * CELL.y + 4.0) * scale]}

## Блок-схема: блоки стоят по клеткам, стрелки идут под прямым углом. Блок «под огоньком» горит, огонёк шага
## идёт по стрелкам от блока к блоку. Схему игра не исполняет: шаги ведёт режиссёр. Часы — игровые секунды.
class FlowChart:
	const TILE := 16.0
	const FONT := 7          # шрифт подписей — тот же, что у tags
	const ROW := 8.0         # шаг строк текста в блоке, px
	const LEAN := 4.0        # наклон боков параллелограмма, px
	const KINDS := ["start", "end", "op", "io", "if"]
	const SIDES := ["top", "bottom", "left", "right"]
	var at := Vector2.ZERO               # точка, от которой отсчитаны середины блоков, px мира
	var nodes: Array[Dictionary] = []    # {id, kind, lines, mid, size} — середина и размер в px от at
	var links: Array[Dictionary] = []    # {from, to, text, out, in, pts, stroke} — ломаная в px от at
	var specs: Array = []                # связи, как их задал режиссёр: по ним пути строятся заново
	var active := ""
	var walk: Array[String] = []
	var step := 0            # блок прогулки, на котором огонёк стоит или из которого вышел
	var along := 0.0         # сколько пройдено по стрелке к следующему блоку, px
	var rest := 0.0          # сколько огоньку ещё стоять на блоке, с
	var speed := 4.0         # клеток за секунду
	var pause := 0.3
	var grow := 0.0
	var elapsed := 0.0
	var panel := true

	func index(id: String) -> int:
		for i in nodes.size():
			if String(nodes[i]["id"]) == id:
				return i
		return -1

	## Сколько блоков уже проявилось; дробная часть — блок проявляется.
	func shown() -> float:
		if grow <= 0.0:
			return float(nodes.size())
		return float(nodes.size()) * clampf(elapsed / grow, 0.0, 1.0)

	## Прогулка окончена (или её нет): огонёк стоит на последнем блоке.
	func done() -> bool:
		return walk.size() < 2 or step >= walk.size() - 1

	## Огонёк в пути между блоками.
	func moving() -> bool:
		return not done() and rest <= 0.0 and along > 0.0

	## Где огонёк шага в пути, px от at.
	func light() -> Vector2:
		var path: LineStroke = _path(walk[step], walk[step + 1])
		return path.point_at(minf(along, path.length))

	func advance(delta: float) -> void:
		elapsed += delta
		if done():
			return
		if rest > 0.0:
			rest = maxf(0.0, rest - delta)
			return
		var path: LineStroke = _path(walk[step], walk[step + 1])
		active = ""
		along += speed * TILE * delta
		if along >= path.length:
			step += 1
			along = 0.0
			rest = pause
			active = walk[step]

	## Путь огонька от блока a к блоку b: стрелка между ними, а если её нет — прямая между серединами.
	func _path(a: String, b: String) -> LineStroke:
		for link in links:
			if String(link["from"]) == a and String(link["to"]) == b:
				return link["stroke"]
		return LineStroke.new(PackedVector2Array([nodes[index(a)]["mid"], nodes[index(b)]["mid"]]))

	func _linked(a: String, b: String) -> bool:
		for link in links:
			if String(link["from"]) == a and String(link["to"]) == b:
				return true
		return false

	## Размер блока по тексту: ромбу нужно место под скосы, параллелограмму — под наклон. Размеры чётные:
	## середина блока стоит на сетке пикселей.
	static func _fit(kind: String, wide: float, count: int) -> Vector2:
		var size := Vector2(maxf(wide + 10.0, 30.0), maxi(count, 1) * ROW + 6.0)
		match kind:
			"if":
				size = Vector2(maxf(wide * 1.4 + 10.0, 40.0), size.y + 8.0)
			"io":
				size.x += 2.0 * LEAN
			"start", "end":
				size.x += 4.0
		return Vector2(ceilf(size.x * 0.5) * 2.0, ceilf(size.y * 0.5) * 2.0)

	## Точка на стороне блока, откуда выходит или куда входит стрелка.
	static func _anchor(node: Dictionary, side: String) -> Vector2:
		var mid: Vector2 = node["mid"]
		var half: Vector2 = (node["size"] as Vector2) * 0.5
		var lean: float = LEAN * 0.5 if String(node["kind"]) == "io" else 0.0   # бок параллелограмма наклонён
		match side:
			"top":
				return mid - Vector2(0.0, half.y)
			"bottom":
				return mid + Vector2(0.0, half.y)
			"left":
				return mid - Vector2(half.x - lean, 0.0)
		return mid + Vector2(half.x - lean, 0.0)

	## Связь задана списком [откуда, куда, подпись, {out, in, via}] или словарём с теми же полями.
	static func _spec(raw) -> Dictionary:
		if raw is Dictionary:
			return raw
		var spec := {}
		if raw is Array and raw.size() >= 2:
			spec = {"from": String(raw[0]), "to": String(raw[1])}
			if raw.size() >= 3 and raw[2] is String:
				spec["text"] = raw[2]
			if raw[-1] is Dictionary:
				spec.merge(raw[-1])
		return spec

	## Ломаная под прямым углом: из стороны out через точки via в сторону into. Где соседние точки не лежат
	## на одной прямой, ставится угол; последний отрезок входит в блок с нужной стороны.
	static func _bend(from: Vector2, via: PackedVector2Array, to: Vector2, out: String,
			into: String) -> PackedVector2Array:
		var stops := PackedVector2Array([from])
		stops.append_array(via)
		stops.append(to)
		var pts := PackedVector2Array([from])
		var flat: bool = out == "left" or out == "right"      # следующий отрезок начнётся по горизонтали
		for k in range(1, stops.size()):
			var here: Vector2 = pts[-1]
			var next: Vector2 = stops[k]
			var end_flat: bool = not flat
			if k == stops.size() - 1:
				end_flat = into == "left" or into == "right"
			if is_equal_approx(here.x, next.x) or is_equal_approx(here.y, next.y):
				flat = is_equal_approx(here.x, next.x)
			elif flat and not end_flat:
				pts.append(Vector2(next.x, here.y))
				flat = true
			elif not flat and end_flat:
				pts.append(Vector2(here.x, next.y))
				flat = false
			elif flat:
				var middle: float = roundf((here.x + next.x) * 0.5)
				pts.append(Vector2(middle, here.y))
				pts.append(Vector2(middle, next.y))
				flat = false
			else:
				var level: float = roundf((here.y + next.y) * 0.5)
				pts.append(Vector2(here.x, level))
				pts.append(Vector2(next.x, level))
				flat = true
			pts.append(next)
		return pts

	func _set_nodes(list: Array) -> void:
		var font: Font = ThemeDB.fallback_font
		nodes.clear()
		for item in list:
			if not item is Dictionary or nodes.size() >= 48:
				continue
			var kind := String(item.get("kind", "op"))
			if not KINDS.has(kind):
				kind = "op"
			var lines: Array[String] = []
			var wide := 0.0
			for part in String(item.get("text", "")).split("\n"):
				if lines.size() >= 3:
					break
				var line: String = part.strip_edges()
				lines.append(line)
				wide = maxf(wide, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT).x)
			var size := _fit(kind, wide, lines.size())
			var box = item.get("size")
			if box is Array and box.size() == 2:
				size = Vector2(clampf(roundf(float(box[0]) * TILE * 0.5) * 2.0, 12.0, 320.0),
						clampf(roundf(float(box[1]) * TILE * 0.5) * 2.0, 10.0, 160.0))
			var mid := Vector2.ZERO
			var spot = item.get("at")
			if spot is Array and spot.size() == 2:
				mid = Vector2(float(spot[0]) * TILE, float(spot[1]) * TILE).round()
			nodes.append({"id": String(item.get("id", str(nodes.size()))), "kind": kind, "lines": lines, "mid": mid,
					"size": size})

	func _set_links() -> void:
		links.clear()
		for raw in specs:
			var spec := _spec(raw)
			var first := String(spec.get("from", ""))
			var second := String(spec.get("to", ""))
			var i := index(first)
			var j := index(second)
			if i < 0 or j < 0 or i == j:
				continue
			var a: Dictionary = nodes[i]
			var b: Dictionary = nodes[j]
			var d: Vector2 = (b["mid"] as Vector2) - (a["mid"] as Vector2)
			var out := String(spec.get("out", ""))
			var into := String(spec.get("in", ""))
			var via := PackedVector2Array()
			if spec.get("via") is Array:
				for xy in spec["via"]:
					if xy is Array and xy.size() == 2:
						via.append((Vector2(float(xy[0]), float(xy[1])) * TILE).round())
			# Обратная стрелка по той же прямой легла бы на прямую: она обходит блоки сверху или слева.
			if out == "" and into == "" and via.is_empty() and _linked(second, first):
				if absf(d.y) <= 1.0:
					var lift: float = minf(_anchor(a, "top").y, _anchor(b, "top").y) - 10.0
					out = "top"
					into = "top"
					via = PackedVector2Array([Vector2((a["mid"] as Vector2).x, lift), Vector2((b["mid"] as Vector2).x, lift)])
				elif absf(d.x) <= 1.0:
					var edge: float = minf(_anchor(a, "left").x, _anchor(b, "left").x) - 10.0
					out = "left"
					into = "left"
					via = PackedVector2Array([Vector2(edge, (a["mid"] as Vector2).y), Vector2(edge, (b["mid"] as Vector2).y)])
			if not SIDES.has(out):
				if absf(d.x) <= 1.0:
					out = "bottom" if d.y > 0.0 else "top"
				else:
					out = "right" if d.x > 0.0 else "left"
			if not SIDES.has(into):
				if absf(d.y) <= 1.0:
					into = "left" if d.x > 0.0 else "right"
				else:
					into = "top" if d.y > 0.0 else "bottom"
			var pts := _bend(_anchor(a, out), via, _anchor(b, into), out, into)
			links.append({"from": first, "to": second, "text": String(spec.get("text", "")), "out": out, "in": into,
					"pts": pts, "stroke": LineStroke.new(pts)})

	func _start_walk(value) -> void:
		walk.clear()
		step = 0
		along = 0.0
		rest = pause
		if value is Array:
			for item in value:
				if index(String(item)) >= 0:
					walk.append(String(item))
		active = walk[0] if not walk.is_empty() else ""

	func configure(e: Dictionary) -> void:
		var spot = e.get("at")
		if spot is Array and spot.size() == 2:
			at = Vector2(float(spot[0]) * TILE, float(spot[1]) * TILE).round()
		if e.has("panel"):
			panel = bool(e["panel"])
		if e.has("speed"):
			speed = clampf(float(e["speed"]), 0.5, 40.0)
		if e.has("pause"):
			pause = clampf(float(e["pause"]), 0.0, 5.0)
		var rebuilt := false
		if e.get("nodes") is Array:
			_set_nodes(e["nodes"])
			rebuilt = true
		if e.get("links") is Array:
			specs = (e["links"] as Array).duplicate(true)
			rebuilt = true
		if rebuilt:
			_set_links()
			# Блоки сменились: прогулка по прежним блокам не имеет смысла.
			walk.clear()
			step = 0
			along = 0.0
			rest = 0.0
			if index(active) < 0:
				active = ""
		if e.has("grow"):
			grow = maxf(0.0, float(e["grow"]))
			elapsed = 0.0
		if e.has("walk"):
			_start_walk(e["walk"])
		elif e.has("active"):
			walk.clear()
			step = 0
			along = 0.0
			rest = 0.0
			var wanted := String(e["active"]) if e["active"] is String else ""
			active = wanted if index(wanted) >= 0 else ""

	## Прямоугольник схемы в px от at: блоки и стрелки.
	func bounds() -> Rect2:
		if nodes.is_empty():
			return Rect2()
		var box := Rect2((nodes[0]["mid"] as Vector2) - (nodes[0]["size"] as Vector2) * 0.5, nodes[0]["size"])
		for node in nodes:
			box = box.merge(Rect2((node["mid"] as Vector2) - (node["size"] as Vector2) * 0.5, node["size"]))
		for link in links:
			for p in (link["pts"] as PackedVector2Array):
				box = box.expand(p)
		return box

	func state() -> Dictionary:
		var blocks: Array = []
		for node in nodes:
			var mid: Vector2 = node["mid"]
			var size: Vector2 = node["size"]
			blocks.append({"id": node["id"], "kind": node["kind"], "text": "\n".join(PackedStringArray(node["lines"])),
					"at": [snappedf(mid.x / TILE, 0.01), snappedf(mid.y / TILE, 0.01)], "size": [size.x, size.y]})
		var arrows: Array = []
		for link in links:
			var pts: Array = []
			for p in (link["pts"] as PackedVector2Array):
				pts.append([snappedf(p.x / TILE, 0.01), snappedf(p.y / TILE, 0.01)])
			arrows.append({"from": link["from"], "to": link["to"], "text": link["text"], "out": link["out"],
					"in": link["in"], "pts": pts})
		var box := bounds()
		var out := {"at": [snappedf(at.x / TILE, 0.01), snappedf(at.y / TILE, 0.01)], "nodes": blocks, "links": arrows,
				"active": active, "walk": walk.duplicate(), "step": step, "done": done(), "moving": moving(),
				"shown": snappedf(shown(), 0.01), "panel": panel,
				"rect": [at.x + box.position.x, at.y + box.position.y, at.x + box.end.x, at.y + box.end.y]}
		if moving():
			var spot := light()
			out["light"] = [snappedf(spot.x / TILE, 0.01), snappedf(spot.y / TILE, 0.01)]
		return out



## Круги множеств: один, два или три круга. Область — часть рисунка, лежащая ровно в данных кругах:
## «a» — только в первом, «ab» — в первом и втором сразу, «out» — вне всех кругов, но внутри рамки.
## Часы — игровые секунды: по ним обводится новый круг и меняется заливка.
class VennFigure:
	const LETTERS := "abc"
	const MODES: Array[String] = ["none", "a", "b", "c", "and", "or", "xor", "not_a", "not_b", "not_c", "all"]
	const TINTS: Array[Color] = [Color("#8CD3FF"), Color("#FFB07A"), Color("#B9F27C")]
	const NOTE := Color("#FFE6A8")
	const MARGIN := 16.0          # поле рамки вокруг кругов, px: в нём — подписи кругов
	var at := Vector2.ZERO        # центр фигуры, px мира
	var radius := 40.0
	var gap := 48.0               # расстояние между центрами кругов
	var count := 2
	var spots: Array[Vector2] = []  # свои центры кругов, px мира; пусто — круги расставляет рисунок вокруг at
	var radii: Array[float] = []    # и свои радиусы
	var box := Rect2()            # рамка «всего», px мира; пустая — по кругам с полем
	var frame := false            # рамка видна всегда, а не только вместе с заливкой снаружи кругов
	var mode := "none"
	var lit: Array[bool] = []     # какие области залиты; индекс — маска кругов, бит 0 — первый круг
	var level: Array[float] = []  # заливка области сейчас, 0…1
	var shown: Array[bool] = []   # какие круги нарисованы
	var drawn: Array[float] = []  # какая доля контура круга уже обведена
	var colors: Array[Color] = []
	var fill := Color("#FFE66E")
	var alpha := 0.45
	var dim := 0.0                # тень на невыбранном, 0…0,9: найденное остаётся светлым
	var fade := 0.4               # за сколько секунд меняется заливка
	var sweep := 0.6              # за сколько секунд обводится круг
	var labels: Array[String] = []
	var title := ""               # запрос над кругами целиком
	var title_parts: Array = []   # он же по кускам: [текст, цвет]
	var title_age := 0.0
	var font_size := 7

	func _init() -> void:
		_resize(2)

	func _resize(n: int) -> void:
		count = clampi(n, 1, 3)
		spots.clear()
		radii.clear()
		lit.resize(1 << count)
		level.resize(1 << count)
		level.fill(0.0)
		shown.resize(count)
		shown.fill(true)
		drawn.resize(count)
		drawn.fill(0.0)
		colors.assign(TINTS.slice(0, count))
		_light()

	## Центры кругов, px мира: свои или по умолчанию — два стоят рядом, три — треугольником, третий внизу.
	func centers() -> Array[Vector2]:
		var out: Array[Vector2] = [at]
		var half := Vector2(gap * 0.5, 0.0)
		if spots.size() == count:
			out.assign(spots)
		elif count == 2:
			out = [at - half, at + half]
		elif count == 3:
			var rise := gap * sqrt(3.0) * 0.5
			out = [at - half - Vector2(0.0, rise / 3.0), at + half - Vector2(0.0, rise / 3.0),
					at + Vector2(0.0, rise * 2.0 / 3.0)]
		return out

	## Радиус круга, px.
	func reach(i: int) -> float:
		return radii[i] if radii.size() == count else radius

	## Самая яркая заливка сейчас, 0…1.
	func peak() -> float:
		var out := 0.0
		for value in level:
			out = maxf(out, value)
		return out

	## Рамка «всего», px мира: заданная или по кругам с полем.
	func bounds() -> Rect2:
		if box.has_area():
			return box
		var points := centers()
		var rect := Rect2(points[0], Vector2.ZERO)
		for i in count:
			rect = rect.merge(Rect2(points[i] - Vector2.ONE * reach(i), Vector2.ONE * reach(i) * 2.0))
		return rect.grow(MARGIN)

	static func region_name(mask: int) -> String:
		if mask == 0:
			return "out"
		var out := ""
		for i in LETTERS.length():
			if (mask & (1 << i)) != 0:
				out += LETTERS[i]
		return out

	## Маска области по имени: «ab» — 3, «out» — 0; такого круга нет — −1.
	func _mask_of(region: String) -> int:
		if region == "out":
			return 0
		var mask := 0
		for letter in region:
			var i := LETTERS.find(letter)
			if i < 0 or i >= count:
				return -1
			mask |= 1 << i
		return mask if mask != 0 else -1

	## Заливает ли режим область mask. Считаются только нарисованные круги: области убранного круга нет.
	## «Исключающее ИЛИ» — нечётное число кругов.
	func _wanted(mask: int) -> bool:
		var whole := 0
		for i in count:
			if shown[i]:
				whole |= 1 << i
		if (mask & ~whole) != 0:
			return false
		match mode:
			"a":
				return (mask & 1) != 0
			"b":
				return (mask & 2) != 0
			"c":
				return (mask & 4) != 0
			"and":
				return mask == whole and whole != 0
			"or":
				return mask != 0
			"xor":
				return ((mask & 1) + ((mask >> 1) & 1) + ((mask >> 2) & 1)) % 2 == 1
			"not_a":
				return (mask & 1) == 0
			"not_b":
				return (mask & 2) == 0
			"not_c":
				return (mask & 4) == 0
			"all":
				return true
		return false

	func _light() -> void:
		if mode == "regions":
			return
		for mask in lit.size():
			lit[mask] = _wanted(mask)

	## Какие круги на рисунке: строка букв («ab») или true/false для всех. Новый круг обводится заново.
	func _show(value) -> void:
		for i in count:
			var on := true
			if value is String:
				on = (value as String).contains(LETTERS[i])
			elif value is bool:
				on = value
			if on and not shown[i]:
				drawn[i] = 0.0
			shown[i] = on
		_light()

	func advance(delta: float) -> void:
		title_age += delta
		for i in count:
			if shown[i]:
				drawn[i] = 1.0 if sweep <= 0.0 else minf(1.0, drawn[i] + delta / sweep)
		for mask in level.size():
			var want := 1.0 if lit[mask] else 0.0
			level[mask] = want if fade <= 0.0 else move_toward(level[mask], want, delta / fade)

	func configure(e: Dictionary) -> void:
		if e.has("n") and clampi(int(e["n"]), 1, 3) != count:
			_resize(int(e["n"]))
		if e.has("circles"):
			# Свои круги: [[x, y, r], …] в клетках, от одного до трёх; false — снова расставить вокруг at.
			var rings = e["circles"]
			var valid: bool = rings is Array and rings.size() >= 1 and rings.size() <= 3
			if valid:
				for ring in rings:
					valid = valid and ring is Array and ring.size() == 3
			if valid and rings.size() != count:
				_resize(rings.size())
			spots.clear()
			radii.clear()
			if valid:
				for ring in rings:
					spots.append(Vector2(float(ring[0]), float(ring[1])) * 16.0)
					radii.append(clampf(float(ring[2]), 0.5, 12.0) * 16.0)
		var spot = e.get("at")
		if spot is Array and spot.size() == 2:
			at = Vector2(float(spot[0]) * 16.0, float(spot[1]) * 16.0)
		if e.has("r"):
			radius = clampf(float(e["r"]), 0.5, 12.0) * 16.0
		if e.has("gap"):
			gap = clampf(float(e["gap"]), 0.0, 24.0) * 16.0
		if e.has("box"):
			var corners = e["box"]
			box = Rect2()
			if corners is Array and corners.size() == 4:
				box = Rect2(float(corners[0]) * 16.0, float(corners[1]) * 16.0,
						(float(corners[2]) - float(corners[0])) * 16.0, (float(corners[3]) - float(corners[1])) * 16.0).abs()
		if e.has("frame"):
			frame = bool(e["frame"])
		if e.has("fade"):
			fade = maxf(0.0, float(e["fade"]))
		if e.has("draw"):
			sweep = maxf(0.0, float(e["draw"]))
		if e.has("alpha"):
			alpha = clampf(float(e["alpha"]), 0.0, 1.0)
		if e.has("dim"):
			dim = clampf(float(e["dim"]), 0.0, 0.9)
		if e.has("fill"):
			fill = Color(String(e["fill"]))
		var tints = e.get("colors")
		if tints is Array:
			for i in mini(count, tints.size()):
				colors[i] = Color(String(tints[i]))
		if e.has("labels"):
			labels.clear()
			if e["labels"] is Array:
				for label in e["labels"]:
					labels.append(str(label))
		if e.has("title"):
			# Строка или список кусков: строка либо [текст, "#цвет"] — так слова «И», «ИЛИ», «НЕ» выделяют цветом.
			var whole := ""
			title_parts = []
			for piece in (e["title"] if e["title"] is Array else [e["title"]]):
				var colored: bool = piece is Array and piece.size() >= 2
				var text := str(piece[0]) if colored else str(piece)
				title_parts.append([text, Color(String(piece[1])) if colored else NOTE])
				whole += text
			if whole != title:
				title_age = 0.0
			title = whole
		if e.has("font"):
			font_size = clampi(int(e["font"]), 6, 32)
		if e.has("show"):
			_show(e["show"])
		if e.get("regions") is Array:
			mode = "regions"
			lit.fill(false)
			for region in e["regions"]:
				var mask := _mask_of(String(region))
				if mask >= 0:
					lit[mask] = true
		elif e.has("mode"):
			mode = String(e["mode"]) if MODES.has(String(e["mode"])) else "none"
			_light()
		advance(0.0)

	func state() -> Dictionary:
		var regions: Array[String] = []
		var blend := 1.0
		for mask in lit.size():
			if lit[mask]:
				regions.append(region_name(mask))
			blend = minf(blend, 1.0 - absf(level[mask] - (1.0 if lit[mask] else 0.0)))
		var points: Array = []
		for point in centers():
			points.append([snappedf(point.x / 16.0, 0.01), snappedf(point.y / 16.0, 0.01)])
		var visible := ""
		var outline: Array = []
		var sizes: Array = []
		for i in count:
			if shown[i]:
				visible += LETTERS[i]
			outline.append(snappedf(drawn[i], 0.01) if shown[i] else 0.0)
			sizes.append(snappedf(reach(i) / 16.0, 0.01))
		var rect := bounds()
		return {"at": [snappedf(at.x / 16.0, 0.01), snappedf(at.y / 16.0, 0.01)], "r": snappedf(radius / 16.0, 0.01),
				"gap": snappedf(gap / 16.0, 0.01), "n": count, "mode": mode, "regions": regions,
				"blend": snappedf(blend, 0.01), "show": visible, "drawn": outline, "centers": points, "radii": sizes,
				"labels": labels, "title": title, "dim": dim,
				"box": [snappedf(rect.position.x / 16.0, 0.01), snappedf(rect.position.y / 16.0, 0.01),
						snappedf(rect.end.x / 16.0, 0.01), snappedf(rect.end.y / 16.0, 0.01)]}


## У каждой клетки своё начальное значение и расстояние по материалу от источника.
## Кадр и статус вычисляют температуру по одним часам, в игровых секундах.
class HeatArea:
	const NEIGHBORS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
	var start: Dictionary[Vector2i, float] = {}
	var distance: Dictionary[Vector2i, int] = {}
	var source := Vector2i.ZERO
	var speed := 0.0
	var target := -1.0
	var duration := 0.0
	var elapsed := 0.0
	var pulse := false

	func level(cell: Vector2i) -> float:
		var initial: float = start.get(cell, 0.5)
		if target < 0.0 or not start.has(cell):
			return initial
		var local_time := elapsed
		if speed > 0.0:
			if not distance.has(cell):
				return initial
			local_time -= distance[cell] / speed
		if duration <= 0.0:
			return target
		return lerpf(initial, target, clampf(local_time / duration, 0.0, 1.0))

	func configure(e: Dictionary) -> void:
		pulse = bool(e.get("pulse", pulse))
		if not (e.has("cells") or e.has("rect") or e.has("t") or e.has("to") or e.has("spread")):
			return
		var cells: Array[Vector2i] = []
		if e.has("cells"):
			if not e.cells is Array:
				return
			for xy in e.cells:
				if xy is Array and xy.size() == 2:
					cells.append(Vector2i(xy[0], xy[1]))
		elif e.has("rect"):
			var r = e.rect
			if not r is Array or r.size() != 4:
				return
			for y in range(mini(r[1], r[3]), maxi(r[1], r[3]) + 1):
				for x in range(mini(r[0], r[2]), maxi(r[0], r[2]) + 1):
					cells.append(Vector2i(x, y))
		else:
			cells.assign(start.keys())
		var wave = e.get("spread", {})
		if not wave is Dictionary:
			return
		if not wave.is_empty():
			var origin = wave.get("from")
			if not origin is Array or origin.size() != 2 or float(wave.get("speed", 0.0)) <= 0.0:
				return
		# При новой команде начинаем с температуры, видимой в этот момент.
		var next: Dictionary[Vector2i, float] = {}
		for cell in cells:
			next[cell] = clampf(e.t, 0.0, 1.0) if e.has("t") else level(cell)
		start = next
		elapsed = 0.0
		speed = 0.0
		distance.clear()
		target = clampf(e.to, 0.0, 1.0) if e.has("to") else -1.0
		duration = maxf(0.0, e.get("sec", 0.0))
		if not wave.is_empty():
			source = Vector2i(wave.from[0], wave.from[1])
			speed = float(wave.speed)
			duration = 1.0 / speed
			target = clampf(wave.get("to", e.get("to", 1.0)), 0.0, 1.0)
			_trace_wave()

	func _trace_wave() -> void:
		if not start.has(source):
			return
		var queue: Array[Vector2i] = [source]
		distance[source] = 0
		var i := 0
		while i < queue.size():
			var cell := queue[i]
			i += 1
			for step: Vector2i in NEIGHBORS:
				var neighbor := cell + step
				if start.has(neighbor) and not distance.has(neighbor):
					distance[neighbor] = distance[cell] + 1
					queue.append(neighbor)


## Расстояние отсчитывается вдоль всей ломаной. Концы штриха могут лежать на разных звеньях.
class LineStroke:
	var points := PackedVector2Array()
	var distances := PackedFloat64Array()
	var length := 0.0

	func _init(vertices: PackedVector2Array) -> void:
		for p in vertices:
			if not points.is_empty():
				var step := points[-1].distance_to(p)
				if is_zero_approx(step):
					continue
				length += step
			points.append(p)
			distances.append(length)

	func _on_segment(i: int, s: float) -> Vector2:
		return points[i - 1].lerp(points[i], (s - distances[i - 1]) / (distances[i] - distances[i - 1]))

	func point_at(s: float) -> Vector2:
		var i := clampi(distances.bsearch(s), 1, points.size() - 1)
		return _on_segment(i, s)

	func paint(cv: PixelCanvas, origin: Vector2, begin: float, end: float, color: Color) -> void:
		var s := maxf(begin, 0.0)
		var i := maxi(1, distances.bsearch(s, false))
		while s < end and i < points.size():
			# PixelCanvas ограничивает длину одного прохода Брезенхема 4096 шагами.
			var until := minf(minf(end, distances[i]), s + 2048.0)
			cv.draw_line(_on_segment(i, s) - origin, _on_segment(i, until) - origin, color)
			s = until
			if s >= distances[i]:
				i += 1


class LineFigure:
	const TILE := 16.0
	const PITCH := 10.0  # период бегущих штрихов, px мира
	## У field_bar: flip — синий (южный) полюс слева, thick — толщина бруска в px мира,
	## bare — только брусок, без линий поля (линии потом проявляют тем же id и grow);
	## bar: false — наоборот, только линии, без бруска (поле катушки: катушка — отдельный рисунок).
	## angle — поворот бруска и его поля вокруг центра, градусы по часовой стрелке.
	var spec := {"kind": "arrow", "n": 4, "len": 3.0, "dir": 1, "color": "#a8e8f5",
			"flow": 0.0, "grow": 0.0, "filings": false, "flip": false, "thick": 5, "bare": false, "bar": true,
			"angle": 0.0}
	var strokes: Array[LineStroke] = []
	var color := Color.WHITE
	var elapsed := 0.0
	var phase := 0.0

	static func _pair(v) -> bool:
		return v is Array and v.size() == 2 and (v[0] is int or v[0] is float) and (v[1] is int or v[1] is float)

	static func _world(xy: Array) -> Vector2:
		return Vector2(xy[0], xy[1]) * TILE

	func configure(change: Dictionary) -> bool:
		var options := spec.merged(change, true)
		var paths: Array[LineStroke] = []
		var count := maxi(1, int(options.n))
		options.n = count
		options.dir = -1 if float(options.dir) < 0 else 1
		options.grow = maxf(0.0, float(options.grow))
		options.flow = float(options.flow)
		match options.kind:
			"arrow", "path":
				var pts = options.get("pts")
				if not pts is Array:
					return false
				var vertices := PackedVector2Array()
				for xy in pts:
					if not _pair(xy):
						return false
					vertices.append(_world(xy))
				paths.append(LineStroke.new(vertices))
			"field_bar", "field_wire":
				if not _pair(options.get("at")) or float(options.len) <= 0.0:
					return false
				var center := _world(options.at)
				var extent := float(options.len) * TILE
				if options.kind == "field_bar" and bool(options.flip):
					extent = -extent  # северный полюс справа: линии выходят из него и входят в левый
				for i in range(1, count + 1):
					var k := float(i) / count
					if options.kind == "field_bar":
						for side: int in [-1, 1]:
							paths.append(_bar_arc(center, extent, k, side, deg_to_rad(float(options.angle))))
					else:
						paths.append(_ring(center, extent * k, options.dir))
			"field_uniform":
				var r = options.get("rect")
				if not r is Array or r.size() != 4 or not _pair(r.slice(0, 2)) or not _pair(r.slice(2)):
					return false
				var a := _world(r.slice(0, 2))
				var b := _world(r.slice(2))
				if a.x == b.x or a.y == b.y:
					return false
				for i in count:
					var y := lerpf(minf(a.y, b.y), maxf(a.y, b.y), (i + 0.5) / count)
					var ends := PackedVector2Array([Vector2(minf(a.x, b.x), y), Vector2(maxf(a.x, b.x), y)])
					if options.dir < 0:
						ends.reverse()
					paths.append(LineStroke.new(ends))
			_:
				return false
		for path in paths:
			if path.points.size() < 2:
				return false
		if change.has("grow"):
			elapsed = 0.0
		strokes = paths
		spec = options
		color = Color.from_string(spec.color, Color.WHITE)
		return true

	static func _bar_arc(center: Vector2, width: float, k: float, side: int, turn := 0.0) -> LineStroke:
		var north := center - Vector2(width * 0.5, 0)
		var south := center + Vector2(width * 0.5, 0)
		var bow := side * width * (0.12 + 0.95 * k)
		var reach := width * (k * k * 0.9 - 0.15)
		var curve := Curve2D.new()
		curve.add_point(north, Vector2.ZERO, Vector2(-reach, bow))
		curve.add_point(south, Vector2(reach, bow))
		curve.bake_interval = 2.0
		var arc := curve.get_baked_points()
		if turn != 0.0:
			for j in arc.size():
				arc[j] = center + (arc[j] - center).rotated(turn)
		return LineStroke.new(arc)

	static func _ring(center: Vector2, radius: float, direction: int) -> LineStroke:
		var vertices := PackedVector2Array()
		var steps := maxi(16, ceili(TAU * radius / 3.0))
		for i in steps:
			vertices.append(center + Vector2.from_angle(direction * TAU * i / steps) * radius)
		vertices.append(vertices[0])
		return LineStroke.new(vertices)

	func advance(dt: float) -> void:
		elapsed += dt
		phase = fposmod(phase + float(spec.flow) * TILE * dt, PITCH)

	func progress() -> float:
		return minf(1.0, elapsed / float(spec.grow)) if spec.grow > 0 else 1.0

	func state() -> Dictionary:
		var result := spec.duplicate()
		result["progress"] = snappedf(progress(), 0.001)
		result["phase_px"] = snappedf(phase, 0.001)
		var tips := []
		for path in strokes:
			var tip := path.point_at(path.length * progress()) / TILE
			tips.append([snappedf(tip.x, 0.001), snappedf(tip.y, 0.001)])
		result["tips"] = tips
		return result

	func draw(cv: PixelCanvas, origin: Vector2) -> void:
		var field: bool = String(spec.kind).begins_with("field_")
		var filings: bool = field and bool(spec.filings)
		var shown := strokes.size() if not (spec.kind == "field_bar" and bool(spec.bare)) else 0
		for i in shown:
			var path := strokes[i]
			var visible := path.length * progress()
			if not filings:
				path.paint(cv, origin, 0.0, visible, color if spec.flow == 0 else color.darkened(0.55))
			if filings or spec.flow != 0:
				var start := phase - PITCH
				if filings:
					start += fposmod(i * 3.7, PITCH)
					if start > 0:
						start -= PITCH
				var dash := 3.0 if filings else 4.0
				while start < visible:
					path.paint(cv, origin, start, minf(start + dash, visible), color)
					start += PITCH
			if not filings and spec.kind != "path":
				var head := visible if spec.kind == "arrow" else path.length * 0.5
				if head >= 1.0 and head <= visible:
					var tip := path.point_at(head)
					var tangent := (tip - path.point_at(maxf(0.0, head - 1.0))).normalized()
					var wing := minf(3.0, head * 0.5)
					for side: int in [-1, 1]:
						cv.draw_line(tip - origin, tip - origin - wing * tangent + side * wing * 0.7 * tangent.orthogonal(), color)
		if spec.kind == "field_bar" and bool(spec.bar):
			var center := _world(spec.at) - origin
			var half := float(spec.len) * TILE * 0.5
			var thick := clampi(int(spec.thick), 3, 12)
			var top := center.y - floorf(thick * 0.5)
			var red := Color("#f27464")   # северный полюс
			var blue := Color("#509ee0")  # южный полюс
			var left := blue if bool(spec.flip) else red
			var right := red if bool(spec.flip) else blue
			var turn := deg_to_rad(float(spec.angle))
			if turn != 0.0:
				var along := Vector2.RIGHT.rotated(turn)
				var across := Vector2.DOWN.rotated(turn)
				var l := along * half
				var w := across * (thick * 0.5)
				if thick > 5:
					var lo := along * (half + 1.0)
					var wo := across * (thick * 0.5 + 1.0)
					cv.draw_colored_polygon(PackedVector2Array([center - lo - wo, center + lo - wo, center + lo + wo,
							center - lo + wo]), ExperimentSprite.OUT)
				cv.draw_colored_polygon(PackedVector2Array([center - l - w, center - w, center + w, center - l + w]), left)
				cv.draw_colored_polygon(PackedVector2Array([center - w, center + l - w, center + l + w, center + w]), right)
				return
			if thick > 5:  # толстый брусок — с тёмным контуром, как реквизит
				cv.draw_rect(Rect2(center.x - half - 1, top - 1, half * 2 + 2, thick + 2), ExperimentSprite.OUT)
			cv.draw_rect(Rect2(center.x - half, top, half, thick), left)
			cv.draw_rect(Rect2(center.x, top, half, thick), right)
		elif spec.kind == "field_wire":
			var center := _world(spec.at) - origin
			cv.draw_circle(center, 3.5, color, false)
			if spec.dir > 0:  # ток вглубь кадра — крестик, к зрителю — точка
				cv.draw_line(center - Vector2.ONE, center + Vector2.ONE, color)
				cv.draw_line(center + Vector2(-1, 1), center + Vector2(1, -1), color)
			else:
				cv.draw_rect(Rect2(center, Vector2.ONE), color)


## Реквизит опытов. Размеры рисунков заданы в пикселях мира при scale=1.
class ExperimentSprite:
	const DEFAULTS := {
		"wheel": {"spin": 0.0}, "frame": {"spin": 0.0, "flip": false}, "coil": {"magnet": -1.0, "turns": 5, "core": 0},
		"ring": {"swing": 0.0, "cut": false}, "atom": {"n": 3, "speed": 0.25},
		"drop": {"wet": 0.0}, "aurora": {"k": 1.0}, "screw": {"turn": 1}, "filament": {"heat": 0.0},
		"globe": {}, "trapeze": {"swing": 0.0, "flip": false, "dir": 0}, "paw": {},
		"loop": {"tilt": 0.0, "w": 30.0, "rate": 45.0},
		"lenz": {"magnet": 1.0, "cut": false, "flip": false, "rate": 2.8},
	}
	const OUT := Color("#2A1E24")
	const STEEL := Color("#C8CED8")
	const SHADE := Color("#7A8290")
	const COPPER := Color("#D9783C")
	const AMBER := Color("#FFC48A")
	const RED := Color("#F27464")
	const BLUE := Color("#509EE0")
	const MINT := Color("#8CF0E0")
	const CREAM := Color("#FFF4EA")
	const ACCEL := 2.0  # оборотов/с² для колеса
	const LIVE := Color("#FFE66E")  # кольцо lenz, пока в нём идёт ток
	# Опыт lenz, px рисунка: длина нити, размах качания (радиан на единицу swing), торец магнита у кольца
	# и вдали — от оси подвеса.
	const LENZ_ARM := 25.0
	const LENZ_LEAN := 0.65
	const LENZ_NEAR := 11.0
	const LENZ_FAR := 40.0
	var kind := ""
	var cell := Vector2.ZERO
	var size_factor := 1.0
	var params: Dictionary = {}
	var phase := 0.0  # обороты
	var spin_now := 0.0
	var sway_now := 0.0  # подвес trapeze: где провод сейчас и с какой скоростью идёт к swing
	var sway_speed := 0.0
	var tilt_now := 0.0  # рамка loop: текущий наклон, градусы
	var magnet_now := 1.0  # опыт lenz: где магнит сейчас (0 — у кольца, 1 — далеко)
	var glow_now := 0.0  # опыт lenz: ток в кольце сейчас, 0…1 — кольцо светлеет
	var glow_high := 0.0  # опыт lenz: самый сильный ток и крайние отклонения кольца с последней команды
	var sway_low := 0.0
	var sway_high := 0.0

	static func _number(v) -> bool:
		return (v is int or v is float) and is_finite(float(v))

	func configure(e: Dictionary) -> bool:
		var new_kind = e.get("kind", kind)
		if not new_kind is String or not DEFAULTS.has(new_kind):
			return false
		var xy = e.get("at", [cell.x, cell.y])
		var zoom = e.get("scale", size_factor)
		if not (xy is Array and xy.size() == 2 and _number(xy[0]) and _number(xy[1])):
			return false
		if not _number(zoom) or zoom <= 0 or (e.has("angle") and not _number(e.angle)):
			return false
		var next: Dictionary = (params if new_kind == kind else DEFAULTS[new_kind]).duplicate()
		for key in next:
			if not e.has(key):
				continue
			var value = e[key]
			if key == "cut" or key == "flip":
				if not value is bool:
					return false
			elif not _number(value):
				return false
			match key:
				"magnet", "swing": next[key] = clampf(value, -1.0, 1.0)
				"wet", "k", "heat": next[key] = clampf(value, 0.0, 1.0)
				"n": next[key] = maxi(0, int(value))
				"turns": next[key] = clampi(int(value), 1, 9)
				"core": next[key] = clampi(int(value), -1, 2)
				"dir": next[key] = clampi(int(value), -1, 1)
				"turn": next[key] = signf(value)
				_: next[key] = value
		if new_kind != kind:
			phase = 0.0
			spin_now = 0.0
			sway_now = float(next.get("swing", 0.0))
			sway_speed = 0.0
			tilt_now = float(next.get("tilt", 0.0))
			magnet_now = float(next.get("magnet", 1.0))
			glow_now = 0.0
		if new_kind == "lenz":  # что кольцо сделало в ответ на команду, считаем с неё
			glow_high = glow_now
			sway_low = sway_now
			sway_high = sway_now
		if new_kind == "frame" and e.has("angle"):
			phase = fposmod(float(e.angle) / 360.0, 1.0)
			if not e.has("spin"):
				next.spin = 0.0
		kind = new_kind
		cell = Vector2(xy[0], xy[1])
		size_factor = zoom
		params = next
		return true

	func advance(dt: float) -> void:
		var turns := 0.0
		match kind:
			"wheel":
				var before := spin_now
				var ramp := minf(dt, absf(float(params.spin) - before) / ACCEL)
				spin_now = move_toward(before, params.spin, ACCEL * dt)
				turns = 0.5 * (before + spin_now) * ramp + spin_now * (dt - ramp)
			"frame": turns = params.spin * dt
			"atom": turns = params.speed * dt
			"screw": turns = params.turn * dt
			"aurora": turns = 0.1 * dt
			"loop":
				tilt_now = move_toward(tilt_now, float(params.tilt), float(params.rate) * dt)
				return
			"lenz":
				# Магнит едет к цели. Кольцо увлекает движение магнита относительно кольца (правило Ленца): от
				# приближающегося магнита оно уходит, за уходящим тянется, а рядом с неподвижным магнитом гаснет
				# и само качание — тот же ток тормозит кольцо. Чем ближе магнит, тем сильнее; в разрезанном
				# кольце тока нет. Шаги мелкие: торможение у магнита сильное, на длинном кадре счёт разойдётся.
				var steps := clampi(ceili(dt / 0.01), 1, 50)
				var step := dt / steps
				for _i in steps:
					var before := magnet_now
					magnet_now = move_toward(magnet_now, float(params.magnet), float(params.rate) * step)
					var pace := (magnet_now - before) / maxf(step, 0.0001)
					var lean := LENZ_LEAN * sway_now
					var gap := maxf(0.0, lerpf(LENZ_NEAR, LENZ_FAR, magnet_now) - LENZ_ARM * sin(lean))
					var grip := 0.0 if bool(params.cut) else 1.0 / (1.0 + pow(gap / 14.0, 2.0))
					var ring_pace := LENZ_ARM * LENZ_LEAN * cos(lean) * sway_speed / (LENZ_FAR - LENZ_NEAR)
					var drag := grip * (pace - ring_pace)  # ток в кольце: по скорости магнита относительно кольца
					sway_speed += (-40.0 * sway_now - 3.5 * sway_speed + 65.0 * drag) * step
					sway_now = clampf(sway_now + sway_speed * step, -1.3, 1.3)
					glow_now = maxf(minf(1.0, absf(drag) / 0.5), glow_now - 2.5 * step)
					glow_high = maxf(glow_high, glow_now)
					sway_low = minf(sway_low, sway_now)
					sway_high = maxf(sway_high, sway_now)
				return
			"trapeze":
				# Маятник с затуханием: период около 0,7 с, успокаивается за полторы секунды.
				sway_speed += (81.0 * (float(params.swing) - sway_now) - 5.0 * sway_speed) * dt
				sway_now += sway_speed * dt
				return
			_: return
		phase = fposmod(phase + turns, 1.0)

	func state() -> Dictionary:
		var result := params.duplicate()
		result.merge({"kind": kind, "at": [snappedf(cell.x, 0.0001), snappedf(cell.y, 0.0001)], "scale": size_factor})
		if kind in ["wheel", "frame", "atom", "screw"]:
			result["angle"] = fposmod(snappedf(phase * 360.0, 0.01), 360.0)
		if kind == "wheel":
			result["spin_now"] = snappedf(spin_now, 0.001)
		if kind == "trapeze":
			result["swing_now"] = snappedf(sway_now, 0.001)
		if kind == "loop":
			result["tilt_now"] = snappedf(tilt_now, 0.01)
		if kind == "lenz":
			result["magnet_now"] = snappedf(magnet_now, 0.001)
			result["swing_now"] = snappedf(sway_now, 0.001)
			result["swing_low"] = snappedf(sway_low, 0.001)
			result["swing_high"] = snappedf(sway_high, 0.001)
			result["glow_now"] = snappedf(glow_now, 0.001)
			result["glow_high"] = snappedf(glow_high, 0.001)
		if kind == "aurora":
			result["phase"] = snappedf(phase, 0.001)
		return result

	func draw(cv: PixelCanvas) -> void:
		match kind:
			"wheel": _wheel(cv)
			"frame": _frame(cv)
			"coil": _coil(cv)
			"ring": _ring(cv)
			"atom": _atom(cv)
			"drop": _drop(cv)
			"aurora": _aurora(cv)
			"screw": _screw(cv)
			"filament": _filament(cv)
			"globe": _globe(cv)
			"trapeze": _trapeze(cv)
			"paw": _paw(cv)
			"loop": _loop(cv)
			"lenz": _lenz(cv)

	static func _box(cv: PixelCanvas, rect: Rect2, color: Color) -> void:
		cv.draw_rect(rect.grow(1), OUT)
		cv.draw_rect(rect, color)

	static func _disc(cv: PixelCanvas, center: Vector2, radius: float, color: Color) -> void:
		cv.draw_circle(center, radius + 1.0, OUT)
		cv.draw_circle(center, radius, color)

	static func _stroke(cv: PixelCanvas, pts: PackedVector2Array, color: Color, width := 1.0) -> void:
		cv.draw_polyline(pts, OUT, width + 2.0)
		cv.draw_polyline(pts, color, width)

	static func _face(cv: PixelCanvas, pts: PackedVector2Array, color: Color) -> void:
		cv.draw_colored_polygon(pts, color)
		var edge := pts.duplicate()
		edge.append(pts[0])
		cv.draw_polyline(edge, OUT)

	static func _ellipse(center: Vector2, radii: Vector2, tilt := 0.0, a := 0.0, b := TAU) -> PackedVector2Array:
		var pts := PackedVector2Array()
		var steps := maxi(4, ceili(absf(b - a) * maxf(radii.x, radii.y) / 1.5))
		for j in range(steps + 1):
			var p := Vector2.from_angle(lerpf(a, b, float(j) / steps)) * radii
			pts.append(center + p.rotated(tilt))
		return pts

	func _wheel(cv: PixelCanvas) -> void:
		_stroke(cv, [Vector2(-9, 15), Vector2.ZERO, Vector2(9, 15)], SHADE, 3)
		_box(cv, Rect2(-12, 14, 24, 3), STEEL)
		_stroke(cv, _ellipse(Vector2.ZERO, Vector2(9, 9)), COPPER, 2)
		for i in 8:
			var u := Vector2.from_angle(TAU * (phase + i / 8.0))
			var v := Vector2(-u.y, u.x)
			cv.draw_line(Vector2.ZERO, u * 10, AMBER)
			var blade := COPPER.lerp(AMBER, 0.25 - u.y * 0.25)
			_face(cv, [u * 8, u * 14 - v * 3, u * 16 + v, u * 11 + v * 3], blade)
			cv.draw_line(u * 14 - v * 2, u * 15 + v, AMBER)
		_disc(cv, Vector2.ZERO, 3.5, STEEL)
		cv.draw_rect(Rect2(-1, -1, 2, 2), OUT)

	func _frame(cv: PixelCanvas) -> void:
		# flip — магнит развёрнут: северный (красный) полюс справа.
		var left := BLUE if bool(params.get("flip", false)) else RED
		var right := RED if bool(params.get("flip", false)) else BLUE
		_box(cv, Rect2(-21, -10, 6, 16), left)
		_box(cv, Rect2(15, -10, 6, 16), right)
		cv.draw_rect(Rect2(-20, -9, 2, 12), left.lightened(0.35))
		cv.draw_rect(Rect2(16, -9, 2, 12), right.lightened(0.35))
		_stroke(cv, [Vector2(0, -13), Vector2(0, 14)], SHADE)
		# Вид под небольшим углом: при повороте рамка видна с ребра.
		var side := Vector2(11 * cos(phase * TAU), 3 * sin(phase * TAU))
		var top := Vector2(0, -9)
		var bottom := Vector2(0, 5)
		_stroke(cv, [bottom - side, top - side, top + side, bottom + side, bottom - side], COPPER, 2)
		cv.draw_line(top + side, bottom + side, AMBER)
		var axle := Vector2(0, 11)
		for i in 2:
			var a := phase * TAU + i * PI
			cv.draw_line(bottom + side * cos(i * PI) * 0.3, axle + Vector2(4 * cos(a), 0), COPPER)
			_stroke(cv, _ellipse(axle, Vector2(6, 3), 0, a + 0.19, a + PI - 0.19), AMBER, 2)
		_box(cv, Rect2(-11, 10, 4, 3), SHADE)
		_box(cv, Rect2(7, 10, 4, 3), SHADE)

	## turns — число витков (5 — как раньше). core: 0 — магнит-брусок, его двигает magnet;
	## 1 — железный сердечник на всю длину; 2 — он же намагниченный (красный и синий полюса);
	## −1 — катушка пустая.
	func _coil(cv: PixelCanvas) -> void:
		var turns: int = int(params.get("turns", 5))
		var core: int = int(params.get("core", 0))
		var edge := 2.0 * turns
		_stroke(cv, [Vector2(-edge, 8.5), Vector2(-edge - 5, 11), Vector2(-edge - 9, 11)], COPPER)
		_stroke(cv, [Vector2(edge, 8.5), Vector2(edge + 4, 11), Vector2(edge + 8, 11)], AMBER)
		# Дальние полувитки проходят за магнитом, ближние перекрывают его.
		for layer in 2:
			if layer == 1 and core == 0:
				var x := 17.0 * float(params.magnet)
				_box(cv, Rect2(x - 9, -3, 18, 6), RED)
				cv.draw_rect(Rect2(x, -3, 9, 6), BLUE)
				cv.draw_line(Vector2(x - 8, -2), Vector2(x + 7, -2), CREAM)
			elif layer == 1 and core > 0:
				# Ближние полувитки сдвинуты вправо на 4 px, поэтому правый конец стержня длиннее.
				var rod := Rect2(-edge - 4, -3, 2 * edge + 12, 6)
				_box(cv, rod, RED if core == 2 else STEEL)
				if core == 2:
					cv.draw_rect(Rect2(2, -3, edge + 6, 6), BLUE)
				cv.draw_line(Vector2(rod.position.x + 1, -2), Vector2(rod.end.x - 2, -2), CREAM)
			for i in turns:
				var cx := -edge + 4.0 * i
				var pts := _ellipse(Vector2(cx, 0), Vector2(3.0, 8.5), 0.0, PI * (layer + 0.5), PI * (layer + 1.5))
				for j in pts.size():
					pts[j].x += 2.0 * (layer + float(j) / (pts.size() - 1))
				_stroke(cv, pts, AMBER if layer == 1 else COPPER, 2)

	## Провод на подвесе в зазоре подковообразного магнита, вид вдоль провода. Северный полюс сверху
	## (flip — снизу), зазор открыт вправо. swing: 1 — провод качнулся наружу, −1 — вглубь магнита;
	## к новому swing провод идёт сам, как маятник: с перелётом и затухающими качаниями.
	## dir — метка тока на торце провода: 1 — крестик (ток от зрителя), −1 — точка (к зрителю), 0 — без метки.
	func _trapeze(cv: PixelCanvas) -> void:
		var upper := BLUE if bool(params.get("flip", false)) else RED
		var lower := RED if bool(params.get("flip", false)) else BLUE
		var parts: Array[Rect2] = [Rect2(-18, -14, 6, 14), Rect2(-18, -14, 26, 6), Rect2(-18, 0, 6, 14), Rect2(-18, 8, 26, 6)]
		for part in parts:
			cv.draw_rect(part.grow(1), OUT)
		for i in parts.size():
			cv.draw_rect(parts[i], upper if i < 2 else lower)
		cv.draw_rect(Rect2(-17, -13, 24, 1), upper.lightened(0.35))
		cv.draw_rect(Rect2(-17, 9, 24, 1), lower.lightened(0.35))
		_box(cv, Rect2(-8, -25, 22, 3), SHADE)
		var pivot := Vector2(3, -22)
		var wire := pivot + Vector2(0, 22).rotated(-0.5 * sway_now)
		_stroke(cv, [pivot, wire], STEEL)
		_disc(cv, wire, 3.5, COPPER)
		var mark := wire.round()
		var dir: int = int(params.get("dir", 0))
		if dir > 0:
			cv.draw_line(mark + Vector2(-2, -2), mark + Vector2(2, 2), OUT)
			cv.draw_line(mark + Vector2(-2, 2), mark + Vector2(2, -2), OUT)
		elif dir < 0:
			cv.draw_rect(Rect2(mark - Vector2.ONE, Vector2(2, 2)), OUT)

	## Опыт Ленца: лёгкое кольцо на нити (видно с ребра) и магнит справа на его оси. magnet — куда едет
	## магнит: 0 — к кольцу, 1 — далеко; скорость rate (долей пути в секунду). Кольцо качается само:
	## уходит от приближающегося магнита, тянется за уходящим и светлеет, пока в нём идёт ток; магнита
	## оно не касается. cut — кольцо разрезано и не отзывается. flip — к кольцу обращён южный (синий) полюс.
	func _lenz(cv: PixelCanvas) -> void:
		_box(cv, Rect2(-12, -28, 24, 3), SHADE)
		var pivot := Vector2(0, -LENZ_ARM)
		var center := pivot + Vector2(0, LENZ_ARM).rotated(-LENZ_LEAN * sway_now)
		_stroke(cv, [pivot, center - Vector2(0, 9)], STEEL)
		var gap := 0.5 if bool(params.cut) else 0.0
		var metal := COPPER.lerp(LIVE, glow_now * glow_now)
		_stroke(cv, _ellipse(center, Vector2(3.5, 9), 0.0, gap, TAU - gap), metal, 3)
		var tip := lerpf(LENZ_NEAR, LENZ_FAR, magnet_now)
		var near := BLUE if bool(params.get("flip", false)) else RED
		var far := RED if bool(params.get("flip", false)) else BLUE
		cv.draw_rect(Rect2(tip - 1, -5, 24, 10), OUT)
		cv.draw_rect(Rect2(tip, -4, 11, 8), near)
		cv.draw_rect(Rect2(tip + 11, -4, 11, 8), far)
		cv.draw_line(Vector2(tip + 1, -3), Vector2(tip + 20, -3), CREAM)

	## Проволочная рамка, вид сбоку с намёком на глубину. tilt — наклон в градусах: 0 — плашмя,
	## 90 — ребром; к новому tilt рамка поворачивается сама со скоростью rate градусов в секунду.
	## w — ширина рамки в px рисунка.
	func _loop(cv: PixelCanvas) -> void:
		var turn := deg_to_rad(tilt_now)
		var half := Vector2(cos(turn), sin(turn)) * float(params.w) * 0.5
		var depth := Vector2(3, -2)
		_stroke(cv, PackedVector2Array([-half - depth, half - depth, half + depth, -half + depth, -half - depth]), COPPER, 2)
		cv.draw_line(-half - depth, half - depth, AMBER)

	## Левая лапа ладонью к зрителю для правила левой руки: четыре пальца вверх, большой — влево,
	## крестик на подушечке — поле входит в ладонь. Стрелки тока и силы рисуют фигурами lines.
	func _paw(cv: PixelCanvas) -> void:
		var fur := Color("#5B5470")
		var pad := Color("#F2A0B5")
		_box(cv, Rect2(-4, 8, 9, 9), fur)
		for i in 4:
			_box(cv, Rect2(-7 + 4 * i, -12, 3, 11), fur)
		_box(cv, Rect2(-15, 0, 10, 3), fur)
		_disc(cv, Vector2(0.5, 3), 7, fur)
		cv.draw_rect(Rect2(-7, -3, 15, 4), fur)
		cv.draw_rect(Rect2(-8, 0, 4, 3), fur)
		for i in 4:
			cv.draw_rect(Rect2(-6 + 4 * i, -10, 1, 2), pad)
		cv.draw_rect(Rect2(-13, 1, 2, 1), pad)
		cv.draw_circle(Vector2(0.5, 4), 3.5, pad)
		cv.draw_line(Vector2(-1, 2), Vector2(3, 6), OUT)
		cv.draw_line(Vector2(-1, 6), Vector2(3, 2), OUT)

	## Планета: океан, материки, полярные шапки и ось вращения сквозь полюса. Магнит внутри и линии
	## поля рисуют поверх неё фигурой field_bar с angle.
	func _globe(cv: PixelCanvas) -> void:
		_stroke(cv, [Vector2(0, -20), Vector2(0, 20)], CREAM)
		_disc(cv, Vector2.ZERO, 14, Color("#3F8FD6"))
		var lands: Array[Vector3] = [Vector3(-5, -4, 4.0), Vector3(-7, 2, 3.0), Vector3(4, 3, 4.5),
				Vector3(6, -6, 2.5), Vector3(1, 8, 2.5)]
		for land in lands:
			cv.draw_circle(Vector2(land.x, land.y), land.z, Color("#5DBB6A"))
		cv.draw_rect(Rect2(-4, -14, 8, 2), CREAM)
		cv.draw_rect(Rect2(-6, -12, 12, 1), CREAM)
		cv.draw_rect(Rect2(-4, 12, 8, 2), CREAM)

	func _ring(cv: PixelCanvas) -> void:
		var pivot := Vector2(0, -15)
		var center := pivot + Vector2(0, 21).rotated(-0.65 * float(params.swing))
		var rim := Vector2(8, 8)
		_stroke(cv, [pivot, center - Vector2(0, 8)], STEEL)
		_box(cv, Rect2(-5, -17, 10, 3), SHADE)
		var gap := 0.45 if params.cut else 0.0
		_stroke(cv, _ellipse(center, rim, 0.0, gap, TAU - gap), COPPER, 3)
		cv.draw_polyline(_ellipse(center, rim, 0.0, PI, 1.6 * PI), AMBER)

	func _atom(cv: PixelCanvas) -> void:
		var n: int = params.n
		var orbits := mini(3, n)
		var radii := Vector2(15, 6)
		for orbit in orbits:
			_stroke(cv, _ellipse(Vector2.ZERO, radii, orbit * PI / orbits), SHADE)
		_disc(cv, Vector2(1, -2), 3, AMBER)
		_disc(cv, Vector2(-2, 1), 3, RED)
		_disc(cv, Vector2(2, 2), 2, COPPER)
		for i in n:
			var tilt := (i % orbits) * PI / orbits
			var pos := (Vector2.from_angle(TAU * (phase + float(i) / n)) * radii).rotated(tilt)
			_disc(cv, pos, 2.2, MINT)
			cv.draw_rect(Rect2(pos.round() - Vector2.ONE, Vector2.ONE), CREAM)

	func _drop(cv: PixelCanvas) -> void:
		_box(cv, Rect2(-22, 10, 44, 3), SHADE)
		cv.draw_line(Vector2(-21, 10), Vector2(20, 10), STEEL)
		var wet: float = params.wet
		var contact := lerpf(2.65, 1.0, wet)
		var radii := Vector2(lerpf(8, 21, wet), lerpf(15.5, 3.8, wet) / (1.0 - cos(contact)))
		var center := Vector2(0, 9.0 + radii.y * cos(contact))
		_face(cv, _ellipse(center, radii, 0, -PI / 2 - contact, -PI / 2 + contact), BLUE)
		cv.draw_polyline(_ellipse(center + Vector2(0, 1), radii * 0.78, 0, -2.35, -1.65), MINT, 2)

	func _aurora(cv: PixelCanvas) -> void:
		var k: float = params.k
		if k <= 0.0:
			return
		for x in range(-30, 31):
			var t := (x + 30.0) / 60.0
			var taper := pow(maxf(0, sin(PI * t)), 0.65)
			var wave := TAU * (t + phase)
			var ray := pow(0.5 + 0.5 * sin(x * 0.57 + 2.0 * sin(wave)), 3.0)
			var base := roundf(3.0 * sin(wave) + 3.5 * sin(2.0 * wave + t) + 6)
			var h := roundi(taper * (11.0 + 4.0 * cos(wave - 0.5) + 8.0 * ray))
			if h < 1:
				continue
			var a := k * taper
			cv.draw_rect(Rect2(x, base - h - 1, 1, h + 3), Color(OUT, a * 0.48))
			cv.draw_rect(Rect2(x, base - h, 1, h), Color(Color("#AD8BD7"), a * (0.25 + 0.35 * ray)))
			cv.draw_rect(Rect2(x, base - h * 0.75, 1, h * 0.75), Color(BLUE, a * 0.52))
			cv.draw_rect(Rect2(x, base - h * (0.3 + 0.32 * ray), 1, h * (0.3 + 0.32 * ray) + 1), Color(MINT, a * 0.82))
			cv.draw_rect(Rect2(x, base, 1, 1), Color(CREAM, a * 0.55))

	func _screw(cv: PixelCanvas) -> void:
		var pts := PackedVector2Array()
		for i in 55:
			var t := i / 54.0
			var radius := 5.0 * minf(1, (1.0 - t) * 5.0)
			pts.append(Vector2(radius * sin(TAU * (phase + 2.5 * t)), lerpf(-4, 14, t)))
		_stroke(cv, pts, STEEL, 2)
		for i in range(1, pts.size()):
			if cos(TAU * (phase + 2.5 * i / 54.0)) < 0:
				cv.draw_line(pts[i - 1], pts[i], SHADE, 2)
		_stroke(cv, [Vector2(0, -10), Vector2(0, -5), pts[0]], SHADE, 2)
		var end := Vector2(12.0 * cos(TAU * phase), 2.0 * sin(TAU * phase))
		var handle := Vector2(0, -11)
		_stroke(cv, [handle - end, handle + end], COPPER, 4)
		_disc(cv, handle + end, 2, AMBER)

	func _filament(cv: PixelCanvas) -> void:
		var heat: float = params.heat
		var bulb := PackedVector2Array([Vector2(-5, 8), Vector2(-6, 4), Vector2(-10, -2), Vector2(-10, -9),
			Vector2(-7, -13), Vector2(-3, -15), Vector2(3, -15), Vector2(7, -13), Vector2(10, -9),
			Vector2(10, -2), Vector2(6, 4), Vector2(5, 8)])
		_face(cv, bulb, Color(BLUE, 0.23))
		cv.draw_polyline([Vector2(-8, -6), Vector2(-8, -9), Vector2(-5, -12)], CREAM)
		if heat > 0.0:
			cv.draw_circle(Vector2(0, -4), 4 + 5 * heat, Color(AMBER, 0.34 * heat))
		cv.draw_line(Vector2(-3, 9), Vector2(-5, -4), STEEL)
		cv.draw_line(Vector2(3, 9), Vector2(5, -4), STEEL)
		var wire := PackedVector2Array()
		for i in 7:
			wire.append(Vector2(-5 + 10.0 * i / 6.0, -4 - (i % 2) * 3))
		var glow := COPPER.lerp(CREAM, heat * heat)
		_stroke(cv, wire, OUT.lerp(glow, heat))
		_box(cv, Rect2(-5, 8, 10, 6), SHADE)
		for y in [9, 12]:
			cv.draw_line(Vector2(-5, y + 1), Vector2(4, y - 1), STEEL)
		_box(cv, Rect2(-2, 15, 4, 1), COPPER)

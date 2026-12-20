class_name WorldFX
extends Node2D
## Мировые эффекты: частицы, кольца импульса, вентиляция, оверлей питания, свечение.
##
## Оптимизации (issue #3):
##  * источники света отсекаются по прямоугольнику камеры и ограничены MAX_GLOWS;
##  * перерисовка ленивая: каждый кадр — только при живых эффектах или движении
##    камеры, в покое — не чаще REDRAW_HZ (пульс релея не «встаёт колом»);
##  * частицы/кольца/взмахи имеют жёсткие лимиты, самые старые вытесняются.
##
## Угроза и оборона (#34):
##  * пар из вентиляции — по сигналу Threat.vent_warning(cell) (телеграф спавна,
##    #27) вентиляция «выдыхает» VENT_TELEGRAPH секунд; в сумерках (§ 4.1)
##    видимые незапечатанные вентиляции слегка курятся. Клубы — те же словари
##    с жёстким лимитом MAX_STEAM, узлов не создаём;
##  * дуга маяка — spawn_arc(from, to, цвет): ломаная молния на ARC_LIFE секунд по
##    глобальному сигналу World.pharos_fired (#167).

# ------------------------------------------------------------ ЛИМИТЫ
## Максимум источников света, нарисованных за один кадр. В мире их тысячи,
## но в кадре камеры (с запасом GLOW_MARGIN радиуса) их десятки. Если в камере
## больше — рисуем ближайшие к центру камеры.
const MAX_GLOWS: int = 48
## Ореолов спор за кадр: шляпки в кадре, не источники света мира.
const SPORE_GLOW_MAX: int = 24
## Максимум живых частиц. При переполнении вытесняются самые старые.
const MAX_CHIPS: int = 160
## Максимум живых колец импульса.
const MAX_RINGS: int = 48
## Максимум живых взмахов.
const MAX_SLASHES: int = 32
## Взрывов (ADR-035) сразу, не больше: ряд динамита хлопает по очереди, старые вспышки уходят.
const MAX_BLASTS: int = 8
## Сколько живёт хлопок динамита, а у бомбы — волна и облако, с.
const BLAST_LIFE: float = 0.55
const ATOM_WAVE_LIFE: float = 0.95
const BLAST_LIFE_ATOMIC: float = 5.0
## Цвета взрыва: вспышка, кольцо, второе кольцо бомбы (цвет атомного стекла), искры.
const BLAST_FLASH: Color = Color("#FFF1A8")
const BLAST_RING: Color = Color("#FFB24A")
const BLAST_RING_ATOMIC: Color = Color("#C9F58A")
const BLAST_SPARKS: Array[Color] = [Color("#FFD23F"), Color("#FF8A3C"), Color("#FFF6C8"), Color("#C9C3B5")]
## Клубы гриба в долях размера облака: x, y относительно шапки, радиус. Центральные
## клубы кладём поверх боковых, чтобы шапка вышла широкой, а не цепочкой шариков.
const ATOM_CAP: Array[Vector3] = [Vector3(-0.65, 0.08, 0.24), Vector3(0.65, 0.08, 0.24),
		Vector3(-0.42, -0.13, 0.32), Vector3(0.42, -0.13, 0.32), Vector3(0.02, -0.24, 0.38),
		Vector3(-0.28, 0.08, 0.33), Vector3(0.26, 0.07, 0.34), Vector3(0.0, 0.14, 0.31)]
const ATOM_SHADOW: Color = Color("#584272")
const ATOM_HOT: Color = Color("#AE5536")
const ATOM_COOL: Color = Color("#A9B6CE")
const ATOM_LIT: Color = Color("#FFC979")
## Максимум клубов пара и одновременно «дышащих» вентиляций.
const MAX_STEAM: int = 120
const MAX_STEAM_VENTS: int = 16
## Максимум живых дуг турели.
const MAX_ARCS: int = 24
## Точек следа кота. Столько же источников света — старые снимаются (#176).
const CAT_TRAIL: int = 30

# ------------------------------------------------- ПАР И ДУГИ (#34)
## Шаг выдоха вентиляции при телеграфе, с между клубами.
const STEAM_STEP: float = 0.07
## Шаг «курения» вентиляций в сумерках, с.
const DUSK_STEAM_STEP: float = 0.45
## Сколько живёт клуб пара, с.
const STEAM_LIFE: float = 1.3
## Сколько живёт дуга турели, с.
const ARC_LIFE: float = 0.14
## Изломов на дуге.
const ARC_SEGMENTS: int = 7

# ------------------------------------------------- ПАРАМЕТРЫ ОТСЕЧЕНИЯ
## Запас вокруг видимой области камеры в долях радиуса источника света.
const GLOW_MARGIN: float = 1.5
## Консервативная верхняя граница радиуса источника света — для прямоугольника
## запроса (нужен, когда World.get_lights_near ещё не появился).
const MAX_LIGHT_RADIUS: float = 128.0
## Частота перерисовки в покое, Гц. Нужна только для анимации пульса релея:
## период пульса ~2.1 с, шаг радиуса при 25 Гц — доли пикселя, «колом» не стоит.
const REDRAW_HZ: float = 25.0
const REDRAW_INTERVAL: float = 1.0 / REDRAW_HZ
## Ключ запуска для замеров: godot --path . -- --fx-stats
## Печатает раз в 2 с счётчики света и живых эффектов.
const STATS_FLAG: String = "--fx-stats"
const STATS_INTERVAL: float = 2.0

# ------------------------------------------------- ЦВЕТА СВЕЧЕНИЯ (ADR-003 V3)
## Ореол источника — цветом того, что светит (палитра DB.PAL, концепт «Споровый луг»).
## glow_texture сама тёплая (1, 0.92, 0.72): GLOW_TEX_INV снимает её тон.
const GLOW_TEX_INV: Color = Color(1.0, 1.0 / 0.92, 1.0 / 0.72)
const GLOW_LAMP: Color = Color("#FFE7A0")       ## фонарь, прожектор, вентиляция
const GLOW_LAVA: Color = Color("#FF7A2E")       ## лава
const GLOW_CRYSTAL: Color = Color("#6FF5E0")    ## кристалл глитча, кристальный блок
const GLOW_BIO: Color = Color("#7FE6D2")        ## светокристалл, релей-ядро
const GLOW_SCREEN: Color = Color("#8CF0C8")     ## экран терминала
const GLOW_ATOM: Color = Color("#A6F060")       ## атомное стекло (ADR-035)
## Ночью ореол не тускнеет под амбиентом (слой эмиссии), поэтому его плотность
## снижаем до GLOW_NIGHT_K — иначе свет терминалов заливает базу дымкой.
const GLOW_NIGHT_K: float = 0.7

# ------------------------------------------------------------ СОСТОЯНИЕ
var chips: Array = []
var rings: Array = []
var slashes: Array = []
## Вспышки взрывов: {pos, t, r — радиус круга взрыва px, life, atomic}.
var blasts: Array = []
## Сколько взрывов показано (сценарии).
var stat_blasts: int = 0
## Клубы пара: {pos, vel, life, max, size, a}.
var steams: Array = []
## Вентиляции, которые сейчас «выдыхают»: {pos, t, acc}.
var steam_vents: Array = []
## Дуги турели: {pts: PackedVector2Array, t, color}.
var arcs: Array = []
## След кота: {pos, t, light}. Свет живёт CAT_TRAIL_LIFE и гаснет вместе с точкой.
## Цвета у точки нет: лента рисует все шесть полос радуги разом (_on_trail_draw).
var cat_pts: Array = []

var show_power: bool = false:
	set(value):
		if show_power == value:
			return
		show_power = value
		_dirty = true

var light_overlay: bool = true:
	set(value):
		if light_overlay == value:
			return
		light_overlay = value
		_dirty = true

# ---------------------------------------------- СЧЁТЧИКИ (для замеров)
## Сколько источников света нарисовано в последнем кадре.
var glows_drawn: int = 0
## Пик числа клубов пара за сессию — сценарий сверяет с лимитом.
var peak_steams: int = 0
## Сколько раз пришёл vent_warning и сколько дуг выпущено — для сценариев.
var stat_vent_warnings: int = 0
var stat_arcs: int = 0
## Сколько раз над остывшей лавой поднялся пар (сценарии).
var stat_lava_steams: int = 0
## Мкс последнего кадра, в котором перерисовывались лучи (#164). Для замера.
var beam_draw_us: int = 0
var _beam_rev: int = -1

# ------------------------------------------------------------ ВНУТРЕННЕЕ
var _dirty: bool = true
var _pulse_clock: float = 0.0
var _have_cam: bool = false
var _last_cam_center: Vector2 = Vector2.ZERO
var _last_cam_zoom: Vector2 = Vector2.ONE
var _last_light_count: int = -1
var _stats_on: bool = false
var _stats_t: float = 0.0
var _redraws: int = 0
var _dusk_acc: float = 0.0
## Слой ореолов (ADR-003 V3): свой CanvasItem под эффектами WorldFX, чтобы
## материал эмиссии (Emission.glow_material) снимал с ореолов CanvasModulate,
## а частицы и пар оставались под ним.
var _glow_node: Node2D = null
## Горячее облако видно ночью, но не сквозь туман войны.
var _atom_node: Node2D = null
var _last_blast_frame: bool = false
## Лента следа кота. Свой узел с материалом эмиссии: кот выходит ночью,
## и CanvasModulate мира не должен гасить шлейф.
var _trail_node: Node2D = null
## Искры обрыва луча. Свой узел: ночной шейдер WorldFX белый крест гасит.
var _mark_node: Node2D = null
## Полоса луча. Свой CanvasItem с тем же материалом, что у WorldFX: ночной
## шейдер возвращает цвет при альфе > 0.98. z родителя 20 — под туманом.
var _beam_node: Node2D = null
## Огоньки гирлянд (#1525, Garlands): над полосой луча — луч идёт сквозь фонарик, а фонарик видно.
## Материал — родителя: цвет огонька — цвет луча, ночью светится сам. Ниток в работе — единицы,
## рисуются все: прямоугольник камеры не нужен.
var _garland_node: Node2D = null
var _garland_rev: int = -1


## Узел полосы со своим _draw: сигнал draw на Node2D.new() в кадр не попадает.
class BeamBand extends Node2D:
	var owner_fx: Node = null

	func _draw() -> void:
		if owner_fx != null:
			owner_fx._paint_beam(self)


## Узел огоньков гирлянд (#1525) — тоже со своим _draw, как полоса луча.
class GarlandLayer extends Node2D:
	## Сколько фонариков нарисовано в последнем рисунке и из них горящих (сценарий garland_lights).
	var painted: int = 0
	var painted_lit: int = 0

	func _draw() -> void:
		painted = 0
		painted_lit = 0
		if World.beams == null:
			return
		var tile: float = float(World.TILE)
		var lines: Dictionary = World.beams.garlands.lines
		for key in lines:
			var k: Vector2i = key
			var lit: PackedByteArray = lines[key]["lit"]
			for i in lit.size():
				Garlands.draw_lantern(self, Vector2(float(k.x + i) * tile, float(k.y) * tile), int(lit[i]))
				painted += 1
				if int(lit[i]) != 0:
					painted_lit += 1


## Отрезки текущего кадра: {a, b, color}. Рисует _beam_node, не сам WorldFX.
var _beam_queue: Array = []
## Бусины со знаком цвета (ColorMarks, настройка «Знаки цвета на лучах»): где они стоят —
## пересчёт, когда сменился луч или настройка; в кадре — только видимые, на той же полосе.
var _beads: Array = []
var _bead_rev: int = -1
var _bead_of: Object = null
var _marks_rev: int = -1
var _bead_queue: Array = []
## Сколько бусин в последнем рисунке полосы (сценарий color_marks).
var beads_painted: int = 0
## Сколько отрезков луча в последнем рисунке полосы и сколько раз она рисовалась
## (сценарий beam_burner: убрали горелку — полоса перерисована пустой).
var beam_painted: int = 0
var beam_paints: int = 0


func _ready() -> void:
	z_index = 20
	_glow_node = Node2D.new()
	_glow_node.name = "Glows"
	_glow_node.show_behind_parent = true
	_glow_node.draw.connect(_on_glow_draw)
	add_child(_glow_node)
	_atom_node = Node2D.new()
	_atom_node.name = "AtomCloud"
	_atom_node.z_index = 4
	_atom_node.draw.connect(_on_atom_draw)
	add_child(_atom_node)
	# Поверх ореолов, под частицами самого WorldFX: лента читается и днём, и ночью.
	_trail_node = Node2D.new()
	_trail_node.name = "CatTrail"
	_trail_node.z_as_relative = false
	# Выше тумана (FogLayer, z 30): шлейф — свет, его должно быть видно ночью.
	_trail_node.z_index = 40
	_trail_node.draw.connect(_on_trail_draw)
	add_child(_trail_node)
	# Искра обрыва — на слое, который ночь не гасит (all_emit, как шлейф кота).
	# На самом WorldFX белый крест тухнет: шейдер ночи оставляет только цвета луча.
	_mark_node = Node2D.new()
	_mark_node.name = "BeamBreaks"
	_mark_node.z_as_relative = false
	_mark_node.z_index = 41
	_mark_node.draw.connect(_on_mark_draw)
	add_child(_mark_node)
	if _glow_node.material != null:
		_mark_node.material = _glow_node.material
	# Полоса луча — свой узел, z 0 относительно WorldFX (мир 20, под туманом).
	# all_emit не ставим: иначе свет прошёл бы сквозь туман.
	var band := BeamBand.new()
	band.name = "BeamLine"
	band.z_index = 0
	add_child(band)
	band.owner_fx = self
	_beam_node = band
	if material != null:
		_beam_node.material = material
	_garland_node = GarlandLayer.new()
	_garland_node.name = "Garlands"
	_garland_node.z_index = 1
	_garland_node.use_parent_material = true
	add_child(_garland_node)
	# Emission._ready мог отработать раньше: материал уже лежит на ореолах.
	if _glow_node.material != null:
		_trail_node.material = _glow_node.material
	queue_redraw()
	_stats_on = OS.get_cmdline_user_args().has(STATS_FLAG)
	Threat.vent_warning.connect(spawn_vent_steam)
	World.pharos_fired.connect(_on_pharos_fired)


func _process(delta: float) -> void:
	# Живые эффекты требуют покадровой перерисовки — иначе движение дёргается.
	var cam: Camera2D = get_viewport().get_camera_2d()
	_dusk_steam(delta, cam)
	var animating: bool = _advance_effects(delta)
	if _camera_changed(cam):
		_dirty = true
	if World.lights.size() != _last_light_count:
		_last_light_count = World.lights.size()
		_dirty = true
	if World.beams != null and World.beams.changed != _beam_rev:
		_beam_rev = World.beams.changed
		_dirty = true
	# Огоньки гирлянд бегут каждый такт логики — рисуем только их узел, не весь слой.
	if World.beams != null and World.beams.garlands.rev != _garland_rev:
		_garland_rev = World.beams.garlands.rev
		if _garland_node != null:
			_garland_node.queue_redraw()
	if ColorMarks.rev != _marks_rev:
		_marks_rev = ColorMarks.rev
		_bead_rev = -1
		_dirty = true
	# Купол маяка пульсирует, пока жив: без этого квадрат встанет колом.
	if not World.pharos_dome.is_empty():
		_dirty = true
	# Столб запуска и дуги ядра — постоянный рисунок, не вспышка.
	if Game.relay_active or (Game.core_placed() and (Game.core_arcs & Game.arc_need()) == Game.arc_need()):
		_dirty = true
	_sync_column()
	if animating or _last_blast_frame:
		_dirty = true
	else:
		# ПОКОЙ: перерисовываем не чаще REDRAW_HZ и только если пульс релея
		# реально виден в кадре.
		_pulse_clock += delta
		if _pulse_clock >= REDRAW_INTERVAL:
			_pulse_clock = 0.0
			if _beacon_visible(cam):
				_dirty = true
	if _dirty:
		_dirty = false
		queue_redraw()
		_glow_node.queue_redraw()
		if not blasts.is_empty() or _last_blast_frame:
			_atom_node.queue_redraw()
			_last_blast_frame = not blasts.is_empty()
		if not cat_pts.is_empty():
			_trail_node.queue_redraw()
	if _stats_on:
		_stats_t += delta
		if _stats_t >= STATS_INTERVAL:
			_stats_t = 0.0
			print("FXSTATS: свет_в_мире=%d нарисовано_за_кадр=%d/%d частиц=%d/%d колец=%d/%d взмахов=%d/%d перерисовок_в_сек=%.1f" % [
				World.lights.size(), glows_drawn, MAX_GLOWS,
				chips.size(), MAX_CHIPS, rings.size(), MAX_RINGS,
				slashes.size(), MAX_SLASHES, float(_redraws) / STATS_INTERVAL])
			_redraws = 0


## Обновляет частицы/кольца/взмахи. Возвращает true, если что-то ещё живо.
func _advance_effects(delta: float) -> bool:
	# Обход с конца: remove_at(i) не сдвигает элементы с меньшими индексами,
	# поэтому индексы ниже i остаются валидными.
	var i: int = chips.size() - 1
	while i >= 0:
		var c: Dictionary = chips[i]
		c["vel"] = Vector2(c["vel"]) + Vector2(0.0, 520.0) * delta
		c["pos"] = Vector2(c["pos"]) + Vector2(c["vel"]) * delta
		c["life"] = float(c["life"]) - delta
		if float(c["life"]) <= 0.0:
			chips.remove_at(i)
		i -= 1
	i = rings.size() - 1
	while i >= 0:
		var r: Dictionary = rings[i]
		r["t"] = float(r["t"]) + delta
		if float(r["t"]) > 0.7:
			rings.remove_at(i)
		i -= 1
	i = slashes.size() - 1
	while i >= 0:
		var s: Dictionary = slashes[i]
		s["t"] = float(s["t"]) + delta
		if float(s["t"]) > 0.22:
			slashes.remove_at(i)
		i -= 1
	i = blasts.size() - 1
	while i >= 0:
		var b: Dictionary = blasts[i]
		b["t"] = float(b["t"]) + delta
		if float(b["t"]) > float(b["life"]):
			blasts.remove_at(i)
		i -= 1
	_advance_steam(delta)
	_advance_cat(delta)
	i = arcs.size() - 1
	while i >= 0:
		var a: Dictionary = arcs[i]
		a["t"] = float(a["t"]) + delta
		if float(a["t"]) > ARC_LIFE:
			arcs.remove_at(i)
		i -= 1
	return not chips.is_empty() or not rings.is_empty() or not slashes.is_empty() or not blasts.is_empty() \
			or not steams.is_empty() or not steam_vents.is_empty() or not arcs.is_empty() \
			or not cat_pts.is_empty()


## Выдохи вентиляций и клубы пара.
func _advance_steam(delta: float) -> void:
	var i: int = steam_vents.size() - 1
	while i >= 0:
		var v: Dictionary = steam_vents[i]
		v["t"] = float(v["t"]) - delta
		v["acc"] = float(v["acc"]) + delta
		while float(v["acc"]) >= STEAM_STEP:
			v["acc"] = float(v["acc"]) - STEAM_STEP
			_puff(Vector2(v["pos"]), 1.0)
		if float(v["t"]) <= 0.0:
			steam_vents.remove_at(i)
		i -= 1
	i = steams.size() - 1
	while i >= 0:
		var p: Dictionary = steams[i]
		var vel: Vector2 = Vector2(p["vel"])
		vel.y -= 18.0 * delta              # пар всплывает
		vel.x *= 1.0 - minf(1.0, 1.6 * delta)
		p["vel"] = vel
		p["pos"] = Vector2(p["pos"]) + vel * delta
		p["size"] = float(p["size"]) + 5.0 * delta
		p["life"] = float(p["life"]) - delta
		if float(p["life"]) <= 0.0:
			steams.remove_at(i)
		i -= 1


## Сумерки (§ 4.1): видимые незапечатанные вентиляции слегка курятся.
func _dusk_steam(delta: float, cam: Camera2D) -> void:
	if not Game.is_dusk() or cam == null:
		_dusk_acc = 0.0
		return
	_dusk_acc += delta
	if _dusk_acc < DUSK_STEAM_STEP:
		return
	_dusk_acc = 0.0
	var view: Rect2 = _view_rect(cam).grow(16.0)
	for v in World.vents:
		var p: Vector2 = World.cell_to_world(v)
		if view.has_point(p) and not is_vent_sealed(v):
			_puff(p, 0.45)


## Следит за камерой: сдвиг/зум/появление и исчезновение камеры — повод перерисовать.
func _camera_changed(cam: Camera2D) -> bool:
	if cam == null:
		var had: bool = _have_cam
		_have_cam = false
		return had
	var center: Vector2 = cam.get_screen_center_position()
	var zoom: Vector2 = cam.zoom
	if not _have_cam:
		_have_cam = true
		_last_cam_center = center
		_last_cam_zoom = zoom
		return true
	if center.distance_squared_to(_last_cam_center) > 0.25 or zoom != _last_cam_zoom:
		_last_cam_center = center
		_last_cam_zoom = zoom
		return true
	return false


## Видно ли активное ядро (пульс семи дуг анимируется по времени).
func _beacon_visible(cam: Camera2D) -> bool:
	if cam == null or not Game.core_placed():
		return false
	return _view_rect(cam).has_point(World.cell_to_world(Game.core_cell))


## Прямоугольник мира, видимый камерой. Пустой Rect2 — камеры нет.
func _view_rect(cam: Camera2D) -> Rect2:
	if cam == null:
		return Rect2()
	var vp: Viewport = get_viewport()
	# Канвас-трансформ вьюпорта несёт и зум камеры, и он же задаёт систему
	# координат, в которой живёт get_visible_rect() — отменяем только его.
	var to_world: Transform2D = vp.get_canvas_transform().affine_inverse()
	var vr: Rect2 = vp.get_visible_rect()
	var tl: Vector2 = to_world * vr.position
	var br: Vector2 = to_world * (vr.position + vr.size)
	return Rect2(tl, br - tl).abs()


# ------------------------------------------------------------ ЭФФЕКТЫ

func spawn_chip(cell: Vector2i, color: Color) -> void:
	var base: Vector2 = World.cell_to_world(cell)
	# Вытесняем самые старые частицы, если лимит превышен.
	var overflow: int = chips.size() + 4 - MAX_CHIPS
	for i in maxi(0, overflow):
		if chips.is_empty():
			break
		chips.remove_at(0)
	for i in 4:
		chips.append({
			"pos": base + Vector2(randf_range(-5.0, 5.0), randf_range(-5.0, 5.0)),
			"vel": Vector2(randf_range(-70.0, 70.0), randf_range(-140.0, -50.0)),
			"life": randf_range(0.25, 0.55),
			"color": color,
			"size": randf_range(1.5, 3.0),
		})


## Брызги в точке мира (отскок от резины): n крошек разлетаются от точки в сторону push
## (px/с) и чуть вразброс. Те же частицы, что у крошки тайла, — и тот же предел.
func spawn_burst(pos: Vector2, color: Color, push: Vector2, n: int = 5) -> void:
	for i in n:
		if chips.size() >= MAX_CHIPS:
			chips.remove_at(0)
		chips.append({
			"pos": pos + Vector2(randf_range(-4.0, 4.0), randf_range(-1.5, 1.5)),
			"vel": push + Vector2(randf_range(-55.0, 55.0), randf_range(-40.0, 20.0)),
			"life": randf_range(0.2, 0.42),
			"color": color,
			"size": randf_range(1.5, 2.5),
		})


func spawn_ring(pos: Vector2, color: Color) -> void:
	if rings.size() >= MAX_RINGS:
		rings.remove_at(0)
	rings.append({"pos": pos, "t": 0.0, "color": color})


## Взрыв (ADR-035, Blast.on_fx): волна, искры и дым. У бомбы — поднимающееся облако;
## в режиме «меньше мерцания» краткая вспышка пропускается, облако остаётся.
func spawn_blast(pos: Vector2, radius: float, atomic: bool) -> void:
	stat_blasts += 1
	if blasts.size() >= MAX_BLASTS:
		blasts.remove_at(0)
	blasts.append({"pos": pos, "t": 0.0, "r": radius, "life": BLAST_LIFE_ATOMIC if atomic else BLAST_LIFE,
			"atomic": atomic})
	var sparks: int = 40 if atomic else 18
	var core: float = minf(radius, 160.0) if atomic else radius
	for i in sparks:
		if chips.size() >= MAX_CHIPS:
			chips.remove_at(0)
		var dir: Vector2 = Vector2.from_angle(TAU * float(i) / float(sparks) + randf_range(-0.2, 0.2))
		chips.append({
			"pos": pos + dir * core * randf_range(0.1, 0.6),
			"vel": dir * core * randf_range(1.6, 3.2) + Vector2(0.0, -70.0),
			"life": randf_range(0.3, 0.55),
			"color": BLAST_SPARKS[i % BLAST_SPARKS.size()],
			"size": randf_range(2.0, 3.5),
		})
	for i in (9 if atomic else 5):
		var rise: float = -0.2 if atomic else -0.5
		_puff(pos + Vector2(randf_range(-0.6, 0.6), randf_range(rise, 0.1)) * core, 1.0)
	_dirty = true


func spawn_slash(pos: Vector2) -> void:
	if slashes.size() >= MAX_SLASHES:
		slashes.remove_at(0)
	slashes.append({"pos": pos, "t": 0.0})


## Пар из вентиляции: телеграф спавна (Threat.vent_warning, #27).
func spawn_vent_steam(cell: Vector2i) -> void:
	stat_vent_warnings += 1
	if steam_vents.size() >= MAX_STEAM_VENTS:
		steam_vents.remove_at(0)
	steam_vents.append({"pos": World.cell_to_world(cell), "t": Balance.VENT_TELEGRAPH, "acc": STEAM_STEP})


## Пар над клеткой, где лава только что стала твёрдой: остыла от воды или в неё поставили
## блок (World.lava_hiss). Столько клубов поднимается над верхней гранью клетки.
const LAVA_STEAM_PUFFS: int = 5


func spawn_lava_steam(cell: Vector2i) -> void:
	stat_lava_steams += 1
	var top: Vector2 = World.cell_to_world(cell) + Vector2(0.0, -float(World.TILE) * 0.5)
	for i in LAVA_STEAM_PUFFS:
		_puff(top + Vector2(randf_range(-5.0, 5.0), 0.0), 1.0)
	_dirty = true


## Один клуб пара; strength 1 — выдох телеграфа, меньше — сумеречная дымка.
func _puff(pos: Vector2, strength: float) -> void:
	if steams.size() >= MAX_STEAM:
		steams.remove_at(0)
	var life: float = STEAM_LIFE * (0.6 + 0.4 * strength)
	steams.append({
		"pos": pos + Vector2(randf_range(-4.0, 4.0), randf_range(-3.0, 1.0)),
		"vel": Vector2(randf_range(-22.0, 22.0), randf_range(-46.0, -22.0) * strength),
		"life": life,
		"max": life,
		"size": randf_range(2.5, 4.0) * (0.7 + 0.3 * strength),
		"a": 0.42 * strength + 0.12,
	})
	peak_steams = maxi(peak_steams, steams.size())


## Дуга выстрела: ломаная молния от маяка к цели.
func spawn_arc(from: Vector2, to: Vector2, color: Color = Color(0.55, 0.92, 1.0)) -> void:
	stat_arcs += 1
	if arcs.size() >= MAX_ARCS:
		arcs.remove_at(0)
	var pts: PackedVector2Array = PackedVector2Array()
	pts.resize(ARC_SEGMENTS + 1)
	var d: Vector2 = to - from
	var nrm: Vector2 = Vector2(-d.y, d.x).normalized()
	var amp: float = clampf(d.length() * 0.08, 2.0, 7.0)
	for k in ARC_SEGMENTS + 1:
		var f: float = float(k) / float(ARC_SEGMENTS)
		var j: float = 0.0 if (k == 0 or k == ARC_SEGMENTS) else randf_range(-amp, amp)
		pts[k] = from + d * f + nrm * j
	arcs.append({"pts": pts, "t": 0.0, "color": color})


## Запечатана ли вентиляция решёткой (#31: World.vents_sealed, клетка → HP).
static func is_vent_sealed(cell: Vector2i) -> bool:
	return World.is_vent_sealed(cell)


## Выстрел маяка (World.pharos_fired, #167): дуга цвета луча.
func _on_pharos_fired(from: Vector2, to: Vector2, color: Color) -> void:
	spawn_arc(from, to, color)


## Точка следа кота (#176). Старше 30 — свет снимается.
func cat_trail(pos: Vector2) -> void:
	var light: Dictionary = World.add_light_source(pos, 24.0, Balance.CAT_TRAIL_LIGHT)
	cat_pts.append({"pos": pos, "t": 0.0, "light": light})
	while cat_pts.size() > CAT_TRAIL:
		_drop_cat_point(0)
	_dirty = true


## Снять все источники следа (кот сел или мир сброшен).
func cat_trail_clear() -> void:
	while not cat_pts.is_empty():
		_drop_cat_point(cat_pts.size() - 1)


func _drop_cat_point(i: int) -> void:
	var p: Dictionary = cat_pts[i]
	World.remove_light_source(p["light"])
	cat_pts.remove_at(i)


func _advance_cat(delta: float) -> void:
	var i: int = cat_pts.size() - 1
	while i >= 0:
		var p: Dictionary = cat_pts[i]
		p["t"] = float(p["t"]) + delta
		if float(p["t"]) >= Balance.CAT_TRAIL_LIFE:
			_drop_cat_point(i)
		i -= 1


# ------------------------------------------------------------ ОТРИСОВКА

func _draw() -> void:
	_redraws += 1
	var cam: Camera2D = get_viewport().get_camera_2d()
	var view: Rect2 = _view_rect(cam)

	# --- Вентиляция -----------------------------------------------------------
	for v in World.vents:
		var p: Vector2 = World.cell_to_world(v)
		if view.size != Vector2.ZERO and not view.grow(8.0).has_point(p):
			continue
		draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color(0.18, 0.20, 0.24, 0.9))
		draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color(0.45, 0.55, 0.65, 0.8), false, 1.0)
		for i in 3:
			draw_line(Vector2(p.x - 4 + i * 4, p.y - 4), Vector2(p.x - 4 + i * 4, p.y + 4), Color(0.35, 0.42, 0.5), 1.0)

	# Питание снято (#170): колец радиуса больше нет.

	# --- Ядро: пульс, когда горят все дуги ------------------------------------
	if Game.core_placed() and (Game.core_arcs & Game.arc_need()) == Game.arc_need():
		var bp: Vector2 = World.cell_to_world(Game.core_cell)
		var pulse: float = 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.003)
		draw_arc(bp, 18.0 + pulse * 4.0, 0.0, TAU, 28, Color(1.0, 1.0, 1.0, 0.55), 2.0)
	_draw_column(view)

	# --- Частицы --------------------------------------------------------------
	for c in chips:
		var life: float = float(c["life"]) / 0.55
		draw_rect(Rect2(Vector2(c["pos"]), Vector2(c["size"], c["size"])),
				Color(c["color"].r, c["color"].g, c["color"].b, clampf(life, 0.0, 1.0)))

	# --- Кольца ---------------------------------------------------------------
	for r in rings:
		var t: float = float(r["t"]) / 0.7
		draw_arc(Vector2(r["pos"]), 10.0 + t * 120.0, 0.0, TAU, 40,
				Color(r["color"].r, r["color"].g, r["color"].b, (1.0 - t) * 0.8), 3.0)

	# --- Взрывы (ADR-035) -----------------------------------------------------
	for b in blasts:
		if bool(b["atomic"]):
			continue
		var at: Vector2 = b["pos"]
		var bt: float = clampf(float(b["t"]) / float(b["life"]), 0.0, 1.0)
		var br: float = float(b["r"])
		var fade: float = (1.0 - bt) * (1.0 - bt)
		if not GlitchFx.calm:
			draw_circle(at, br * (0.55 + 0.45 * bt), Color(BLAST_FLASH, fade * 0.55))
		draw_arc(at, br * (0.6 + 0.7 * bt), 0.0, TAU, 48, Color(BLAST_RING, (1.0 - bt) * 0.9), 3.0)

	# --- Пар из вентиляций ----------------------------------------------------
	for p in steams:
		var lf: float = clampf(float(p["life"]) / float(p["max"]), 0.0, 1.0)
		draw_circle(Vector2(p["pos"]), float(p["size"]), Color(0.78, 0.82, 0.86, float(p["a"]) * lf))

	# --- Лучи света (#164): постоянный список сегментов, не вспышка дуги ------
	_draw_beams(view)
	_draw_core_arcs()
	_draw_domes(view)

	# След кота рисует _trail_node: лента на материале эмиссии (_on_trail_draw).

	# --- Дуги турели ----------------------------------------------------------
	for a in arcs:
		var ta: float = 1.0 - float(a["t"]) / ARC_LIFE
		var ac: Color = a["color"]
		var pts: PackedVector2Array = a["pts"]
		draw_polyline(pts, Color(ac.r, ac.g, ac.b, 0.28 * ta), 4.0)
		draw_polyline(pts, Color(1.0, 1.0, 1.0, 0.9 * ta), 1.5)

	# --- Взмах ---------------------------------------------------------------
	for s in slashes:
		var t2: float = float(s["t"]) / 0.22
		var col2: Color = Color(1, 1, 1, 1.0 - t2)
		draw_arc(Vector2(s["pos"]), 14.0 + t2 * 8.0, -0.9 + t2 * 1.8, 0.9 + t2 * 1.8, 12, col2, 3.0)


## Два фронта уходят по земле, затем над центром несколько секунд виден гриб.
## Облако ограничено по размеру, чтобы шапку можно было разглядеть с игровой камеры.
func _on_atom_draw() -> void:
	var view: Rect2 = _view_rect(get_viewport().get_camera_2d())
	for b in blasts:
		if bool(b["atomic"]):
			_draw_atomic_blast(b["pos"], float(b["r"]), float(b["t"]), view)


func _draw_atomic_blast(at: Vector2, radius: float, age: float, view: Rect2) -> void:
	var size: float = clampf(radius * 1.1, 112.0, 160.0)
	if view.size.y > 0.0:
		size = minf(size, view.size.y * 0.35)
	var bounds := Rect2(at - Vector2(size * 1.5, size * 1.4), Vector2(size * 3.0, size * 1.8))
	if age < ATOM_WAVE_LIFE:
		var t: float = age / ATOM_WAVE_LIFE
		var cells: int = floori(radius / float(World.TILE))
		var aspect: float = float(Blast.depth(cells)) / float(maxi(1, cells))
		var front: float = radius * lerpf(0.07, 1.08, 1.0 - (1.0 - t) * (1.0 - t))
		var wave_size := Vector2(front, front * aspect)
		if view.size == Vector2.ZERO or view.intersects(Rect2(at - wave_size, wave_size * 2.0).grow(8.0)):
			_atom_ring(at, wave_size, Color(BLAST_RING, (1.0 - t) * 0.94), 5.0)
			_atom_ring(at, wave_size * 0.77, Color(BLAST_RING_ATOMIC, (1.0 - t) * 0.76), 2.5)
		if not GlitchFx.calm and age < 0.22:
			var flash: float = 1.0 - age / 0.22
			_atom_node.draw_circle(at, size * (0.28 + 0.3 * t), Color(BLAST_FLASH, flash * flash * 0.48))
	if view.size != Vector2.ZERO and not view.intersects(bounds):
		return
	var lift: float = smoothstep(0.0, 1.35, age)
	var cooling: float = smoothstep(0.32, 3.6, age)
	var alpha: float = smoothstep(0.0, 0.14, age) * (1.0 - smoothstep(2.3, BLAST_LIFE_ATOMIC, age))
	var top: Vector2 = at + size * Vector2(sin(age * 0.8) * lift * 0.085, -lerpf(0.14, 0.83, lift))
	var shade: Color = ATOM_HOT.lerp(ATOM_SHADOW, cooling)
	var body: Color = ATOM_LIT.lerp(ATOM_COOL, cooling)
	var cap: float = size * lerpf(0.28, 1.0, lift)
	# Низ — пыль и несколько тлеющих искр, а не повторная вспышка на весь экран.
	var dust: float = clampf(age / 1.6, 0.0, 1.0)
	if dust < 1.0:
		var dust_size := Vector2(cap * lerpf(0.24, 1.26, dust), cap * 0.13)
		_atom_ring(at, dust_size, Color(body, alpha * (1.0 - dust) * 0.72), 5.0)
		for i in 8:
			var spread: float = (float(i) - 3.5) / 3.5
			var ember: Vector2 = at + cap * Vector2(spread * (0.25 + dust), -dust * (0.23 + 0.09 * (i % 3)))
			var tail := Vector2(spread * 6.0, -3.0)
			_atom_node.draw_line(ember, ember + tail, Color(body, alpha * (1.0 - dust)), 3.0)
	_atom_stem(at, top, size, age, shade, body, alpha)
	# Сначала весь силуэт, потом огненный объём, затем раздельные блики в верхней части.
	# Порядок слоёв не даёт каждому клубу превратиться в отдельный круг с обводкой.
	for p in ATOM_CAP:
		_atom_node.draw_circle(_cap_lobe(top, p, cap, age), p.z * cap, Color(shade, alpha * 0.92))
	for p in ATOM_CAP:
		var lobed: Vector2 = _cap_lobe(top, p, cap, age)
		_atom_node.draw_circle(lobed + cap * Vector2(-0.04, -0.09), p.z * cap * 0.87, Color(body, alpha * 0.88))
		if p.y <= 0.08:
			var sheen: Vector2 = lobed + cap * Vector2(-0.10, -0.14)
			_atom_node.draw_circle(sheen, p.z * cap * 0.50, Color(body.lightened(0.3), alpha * 0.54))


func _cap_lobe(top: Vector2, puff: Vector3, size: float, age: float) -> Vector2:
	var drift: float = sin(age * 2.1 + puff.x * 4.0) * 0.065
	return top + Vector2(puff.x, puff.y * 0.8 + drift) * size


func _atom_stem(at: Vector2, top: Vector2, size: float, age: float, shade: Color, body: Color, alpha: float) -> void:
	var outer := PackedVector2Array()
	outer.resize(14)
	var inner := PackedVector2Array()
	inner.resize(14)
	for i in 7:
		var u: float = float(i) / 6.0
		var p: Vector2 = at.lerp(top, u) + Vector2(sin(u * 4.9 + age * 1.7) * size * 0.055, 0.0)
		var half: float = size * (0.09 + 0.14 * pow(1.0 - u, 4.0))
		outer[i] = p - Vector2(half, 0.0)
		outer[13 - i] = p + Vector2(half, 0.0)
		inner[i] = p - Vector2(half * 0.75, 0.0)
		inner[13 - i] = p + Vector2(half * 0.36, 0.0)
	_atom_node.draw_colored_polygon(outer, Color(shade, alpha * 0.92))
	_atom_node.draw_colored_polygon(inner, Color(body, alpha * 0.78))


func _atom_ring(at: Vector2, size: Vector2, ink: Color, width: float) -> void:
	var path := PackedVector2Array()
	path.resize(65)
	for i in path.size():
		path[i] = at + Vector2.from_angle(TAU * float(i) / 64.0) * size
	_atom_node.draw_polyline(path, ink, width)


## Дуги над кубом, поверх луча: иначе луч закрывает столбики.
## В свободной игре белого столбика нет (#212).
func _draw_core_arcs() -> void:
	if not Game.core_placed():
		return
	var bp: Vector2 = World.cell_to_world(Game.core_cell)
	var need: int = Game.arc_need()
	var lit: int = Game.core_arcs & need
	var n: int = Game.arc_need_count()
	var plate: Rect2 = Rect2(bp.x - 12.0, bp.y - 14.0, float(n) * 3.0 + 4.0, 8.0)
	draw_rect(plate, Color(0.08, 0.09, 0.12, 0.92))
	var drawn: int = 0
	for i in Game.CORE_ARC_COLOR.size():
		if (need & (1 << i)) == 0:
			continue
		var col: Color = Color(0.42, 0.44, 0.48, 0.9)
		if (lit & (1 << i)) != 0:
			col = Beams.COLOR[Game.CORE_ARC_COLOR[i]]
		var x: float = bp.x - 10.0 + float(drawn) * 3.0
		draw_rect(Rect2(x, bp.y - 12.0, 2.0, 5.0), col)
		if (lit & (1 << i)) != 0:
			# Дуга над столбиком: три квадрата цвета луча, поверх пластины.
			draw_rect(Rect2(x, bp.y - 16.0, 2.0, 2.0), col)
			draw_rect(Rect2(x - 1.0, bp.y - 18.0, 2.0, 2.0), col)
			draw_rect(Rect2(x + 1.0, bp.y - 18.0, 2.0, 2.0), col)
		drawn += 1


## Линия луча по центрам клеток: 4 px, полный цвет по всей длине.
## Цвет — Beams.COLOR; те же цвета в Emission.glow_colors, ночью светятся сами.
## Градиент к концу ночью гаснет: шейдер эмиссии возвращает цвет только при
## альфе > 0.98. Перерисовка — только когда beams.changed (см. _process).
func _draw_beams(view: Rect2) -> void:
	if World.beams == null or World.beams.segments.is_empty():
		# Последний луч погас (убрали горелку): полоса и кресты обрыва — свои узлы,
		# они держат прошлый рисунок, пока их не перерисуют. Перерисовать пустыми —
		# иначе луч висел в воздухе без горелки (плейтест, ноябрь 2026).
		_beam_queue.clear()
		_bead_queue.clear()
		_mark_queue.clear()
		if _beam_node != null:
			_beam_node.queue_redraw()
		if _mark_node != null:
			_mark_node.queue_redraw()
		return
	var t0: int = Time.get_ticks_usec()
	var tile: float = float(World.TILE)
	for s in World.beams.segments:
		var span: Dictionary = beam_span(s)
		var a: Vector2 = span["a"]
		var b: Vector2 = span["b"]
		if view.size != Vector2.ZERO and not view.grow(tile * 4.0).intersects(Rect2(a, b - a).abs()):
			continue
		var col: Color = span["color"]
		# Тонкий луч огонька (docs/logic.md) — ниточка в 2 px: сигнал, а не свет.
		_beam_queue.append({"a": a, "b": b, "color": Color(col.r, col.g, col.b, float(span["alpha"])),
				"w": 2.0 if bool(s.get("faint", false)) else 4.0})
	_queue_beads(view, tile)
	if _beam_node != null:
		_beam_node.queue_redraw()
	_draw_beam_breaks(view, tile)
	beam_draw_us = Time.get_ticks_usec() - t0


## Полоса на своём узле: тот же мир, z родителя 20, под туманом.
func _paint_beam(band: Node2D) -> void:
	beam_painted = _beam_queue.size()
	beam_paints += 1
	for q in _beam_queue:
		band.draw_line(q["a"], q["b"], q["color"], float(q.get("w", 4.0)))
	_beam_queue.clear()
	# Бусины — поверх линий, той же полосой: под туманом, штрих цвета луча ночью светится.
	beads_painted = _bead_queue.size()
	var side: Vector2 = Vector2(ColorMarks.SIZE, ColorMarks.SIZE)
	for q in _bead_queue:
		var mask: int = int(q["mask"])
		ColorMarks.draw(band, Rect2(q["at"], side), mask, Beams.COLOR[mask])
	_bead_queue.clear()


## Бусины со знаком цвета в кадре (настройка «Знаки цвета на лучах»). Где они стоят, считает
## ColorMarks.beads — заново, только когда сменился луч или настройка; здесь — отбор видимых.
func _queue_beads(view: Rect2, tile: float) -> void:
	_bead_queue.clear()
	if not ColorMarks.enabled():
		return
	if _bead_rev != World.beams.changed or _bead_of != World.beams:
		_bead_rev = World.beams.changed
		_bead_of = World.beams
		_beads = ColorMarks.beads(World.beams.segments, World.beams.cells)
	var half: Vector2 = Vector2(ColorMarks.SIZE, ColorMarks.SIZE) * 0.5
	var area: Rect2 = view.grow(tile * 2.0)
	for b in _beads:
		var at: Vector2 = World.cell_to_world(b["cell"])
		if view.size != Vector2.ZERO and not area.has_point(at):
			continue
		_bead_queue.append({"at": at - half, "mask": int(b["mask"])})


## Конец линии луча. b — центр клетки to; постройка впереди — на полклетки
## дальше (грань машины); стена в to — на полклетки ближе (грань, без захода).
## Чистая геометрия: сценарий зовёт её без отрисовки.
static func beam_span(s: Dictionary) -> Dictionary:
	var tile: float = float(World.TILE)
	var a: Vector2 = World.cell_to_world(s["from"])
	var b: Vector2 = World.cell_to_world(s["to"])
	var dir: int = int(s["dir"]) & 7
	var step: Vector2i = Beams.DIR[dir]
	var hit: Vector2i = s["to"] + step
	if _span_wall(s):
		# Стена уже в to: грань, без захода в породу.
		b -= Vector2(step) * tile * 0.5
	elif World.machines.has(hit) and not _budget_break(hit):
		# Постройка впереди, луч в неё входит. Обрыв бюджета — нет: линия
		# кончается в центре последней освещённой клетки.
		b += Vector2(step) * tile * 0.5
	var mask: int = int(s["color"])
	var col: Color = Color(0, 0, 0, 0)
	if mask > 0 and mask < Beams.COLOR.size():
		col = Beams.COLOR[mask]
	return {"a": a, "b": b, "color": col, "alpha": 1.0}


## Обрыв бюджета на клетке впереди: линия не заходит в машину, крест — в центре to.
static func _budget_break(cell: Vector2i) -> bool:
	if World.beams == null:
		return false
	for p in World.beams.break_points:
		if p["cell"] == cell and str(p["reason"]) == "budget":
			return true
	return false


## Обрыв стены на этой ноге: break_points reason wall на клетке to, и клетка твёрдая.
static func _span_wall(s: Dictionary) -> bool:
	if World.beams == null:
		return false
	var to: Vector2i = s["to"]
	if not World.is_solid_cell(to):
		return false
	# Тонкий луч огонька обрывов не пишет: стена в to — и есть грань.
	if bool(s.get("faint", false)):
		return true
	for p in World.beams.break_points:
		if p["cell"] == to and str(p["reason"]) == "wall":
			return true
	return false


## Экранный размер искры обрыва: 10 px, не зависит от зума камеры.
## На 1280×720 при зуме 2.4 клетка ~38 px, линия луча 4 px — крест шире линии
## и читается без лупы. Меньше 8 px на этом кадре тонет в шапке луча.
const BREAK_MARK_PX: float = 10.0
## Белый крест: от красного луча (#FF5A52) и остальных цветных белый далеко по каналам.
const BREAK_MARK: Color = Color(1.0, 1.0, 1.0, 1.0)


## Искра обрыва: белый крест поперёк луча, не квадрат на линии.
## Стена — крест на грани, куда пришёл луч. Бюджет — тот же крест в последней
## освещённой клетке. Штрих не нулевой: длина BREAK_MARK_PX.
func _draw_beam_breaks(view: Rect2, tile: float) -> void:
	var cam: Camera2D = get_viewport().get_camera_2d()
	var zoom: float = cam.zoom.x if cam != null and cam.zoom.x > 0.0 else 1.0
	var arm: float = BREAK_MARK_PX / zoom
	for p in World.beams.break_points:
		var cell: Vector2i = p["cell"]
		var center: Vector2 = World.cell_to_world(cell)
		if view.size != Vector2.ZERO and not view.grow(tile).has_point(center):
			continue
		var mask: int = int(p["color"])
		if mask <= 0 or mask >= Beams.COLOR.size():
			continue
		# Ориентация креста — шаг луча. Позиция — конец той же линии, что
		# рисует _draw_beams: грань стены или центр последней освещённой.
		var face: Vector2 = _break_face(cell)
		var at: Vector2 = _break_at(cell, str(p["reason"]))
		_mark_queue.append({"at": at, "face": face, "arm": arm})
	if _mark_node != null:
		_mark_node.queue_redraw()


## Куда ставить крест. Стена: конец ноги, у которой to — клетка стены.
## Бюджет на клетке машины: луч кончился на грани перед ней, сегмент
## закрыт на предыдущей клетке (to + step == cell). Иначе — центр to.
static func break_mark_at(cell: Vector2i, reason: String) -> Vector2:
	if World.beams == null:
		return World.cell_to_world(cell)
	for s in World.beams.segments:
		if s["to"] == cell and (reason != "wall" or _span_wall(s)):
			return beam_span(s)["b"]
	if reason != "wall":
		for s in World.beams.segments:
			var step: Vector2i = Beams.DIR[int(s["dir"]) & 7]
			if s["to"] + step == cell:
				return beam_span(s)["b"]
	return World.cell_to_world(cell)


func _break_at(cell: Vector2i, reason: String) -> Vector2:
	return break_mark_at(cell, reason)


## Крест: штрих поперёк луча на BREAK_MARK_PX и короткий вдоль, чтобы точка
## читалась и когда луч пришёл ровно в центр грани. face == ZERO — оси мира.
## Очередь искр на кадр: рисовать чужой узел из _draw нельзя, только из его
## собственного сигнала draw. Слой all_emit — ночь крест не гасит.
var _mark_queue: Array = []


func _on_mark_draw() -> void:
	for m in _mark_queue:
		_paint_cross(_mark_node, m["at"], m["face"], m["arm"])
	_mark_queue.clear()


## draw_line без узла рисует в том, чей _draw сейчас идёт, а не в слой.
## Слой all_emit: ночь белый крест не гасит.
func _paint_cross(node: Node2D, at: Vector2, face: Vector2, arm: float) -> void:
	var along: Vector2 = face if face != Vector2.ZERO else Vector2.RIGHT
	var side: Vector2 = Vector2(-along.y, along.x)
	var half: Vector2 = side * arm * 0.5
	var stub: Vector2 = along * arm * 0.35
	# Толщина 3 px мира: на зуме 2.4 это ~7 экранных px, крест не нитка.
	node.draw_line(at - half, at + half, BREAK_MARK, 3.0)
	node.draw_line(at - stub, at + stub, BREAK_MARK, 3.0)


## Куда смотрит грань обрыва. Сегмент стены закрывается с to УЖЕ на клетке
## породы (beams.gd), поэтому to + step промахивается и даёт ZERO — искра
## тогда падает в центр и тонет в линии. Ищем to == cell. Край мира и угол
## двух стен помечают последнюю освещённую клетку: грань — шаг из неё.
func _break_face(cell: Vector2i) -> Vector2:
	for s in World.beams.segments:
		var step: Vector2i = Beams.DIR[int(s["dir"]) & 7]
		if s["to"] == cell:
			return Vector2(step)
	for s in World.beams.segments:
		var step: Vector2i = Beams.DIR[int(s["dir"]) & 7]
		if s["to"] + step == cell:
			return Vector2(step)
	return Vector2.ZERO


## Белый столб запуска (#175): от ядра до верха мира, 6 px, пока идёт удержание.
## Свет 1,5 по клеткам столба — отдельные источники, как у луча.
var _column_lights: Array = []
var _column_on: bool = false


func _sync_column() -> void:
	var want: bool = Game.relay_active and Game.core_placed()
	if want == _column_on:
		return
	_column_on = want
	for e in _column_lights:
		World.remove_light_source(e)
	_column_lights.clear()
	if not want:
		return
	var x: int = Game.core_cell.x
	var y0: int = Game.core_cell.y
	for y in range(0, y0 + 1):
		var c: Vector2i = Vector2i(x, y)
		if not World.in_bounds(c.x, c.y):
			continue
		_column_lights.append(World.add_light_source(World.cell_to_world(c), 24.0, 1.5))


func _draw_column(view: Rect2) -> void:
	if not Game.relay_active or not Game.core_placed():
		return
	var from: Vector2 = World.cell_to_world(Vector2i(Game.core_cell.x, 0))
	var to: Vector2 = World.cell_to_world(Game.core_cell)
	if view.size != Vector2.ZERO and not view.grow(32.0).intersects(Rect2(from, to - from).abs()):
		return
	draw_line(from, to, Color(1.0, 1.0, 1.0, 0.85), 6.0)


## Голубой купол (#168): полупрозрачный квадрат 7×7 клеток вокруг маяка.
## Погашенный купол не рисуем — ребёнок видит, что защита кончилась.
func _draw_domes(view: Rect2) -> void:
	if World.pharos_dome.is_empty():
		return
	var tile: float = float(World.TILE)
	var span: float = float(Balance.PHAROS_DOME_RADIUS * 2 + 1) * tile
	var pulse: float = 0.16 + 0.06 * sin(_pulse_clock * 4.0)
	var fill: Color = Beams.COLOR[Beams.C]
	fill.a = pulse
	var edge: Color = Color(fill.r, fill.g, fill.b, 0.55)
	for m in World.pharos_dome:
		if not is_instance_valid(m) or not bool(m.get("dome_up")):
			continue
		var origin: Vector2 = m.global_position - Vector2(span, span) * 0.5
		var box: Rect2 = Rect2(origin, Vector2(span, span))
		if view.size != Vector2.ZERO and not view.grow(tile).intersects(box):
			continue
		draw_rect(box, fill)
		draw_rect(box, edge, false, 1.0)


## Материал слоя ореолов и ленты кота (Emission, ADR-003 V3).
## all_emit: ночь не гасит ни ореол, ни шлейф.
func set_glow_material(m: Material) -> void:
	_glow_node.material = m
	_atom_node.material = m
	# Полоса берёт материал тайлов, не all_emit: иначе свет прошёл бы сквозь туман.
	if _beam_node != null and _beam_node.material == null and material != null:
		_beam_node.material = material
	if _trail_node != null:
		_trail_node.material = m
	if _mark_node != null:
		_mark_node.material = m


## Ширина ленты следа, px: шесть полос радуги по 1,5 px. Было 2 (полилиния) — на зуме
## игры нитка, потом 7 одним цветом на сегмент — пёстрый пунктир, а не радуга.
const TRAIL_WIDTH: float = 9.0


## Цвета полос ленты сверху вниз — порядок радуги. Отдельной функцией: её же читает anim_test.
static func trail_band_colors() -> Array[Color]:
	var out: Array[Color] = []
	for mask in Beams.RAINBOW:
		out.append(Beams.COLOR[mask])
	return out


## Лента следа — радуга: шесть полос во всю длину (Beams.RAINBOW), красная сверху, альфа
## гаснет за 1,5 с. Полосы — линии, а не многоугольники: тонкий четырёхугольник на коротком
## сегменте движок не всегда может разбить на треугольники.
func _on_trail_draw() -> void:
	var n: int = cat_pts.size()
	if n < 2:
		return
	var life: float = Balance.CAT_TRAIL_LIFE
	var band_colors: Array[Color] = trail_band_colors()
	var bands: int = band_colors.size()
	var band_w: float = TRAIL_WIDTH / float(bands)
	for i in range(n - 1):
		var a: Vector2 = cat_pts[i]["pos"]
		var b: Vector2 = cat_pts[i + 1]["pos"]
		var d: Vector2 = b - a
		if d.length_squared() < 0.25:
			continue
		var dir: Vector2 = d.normalized()
		var up: Vector2 = Vector2(-dir.y, dir.x)
		if up.y > 0.0 or (is_zero_approx(up.y) and up.x > 0.0):
			up = -up   # красная полоса сверху, куда бы кот ни летел
		var alpha: float = clampf(1.0 - float(cat_pts[i]["t"]) / life, 0.0, 1.0)
		for k in bands:
			var off: Vector2 = up * (TRAIL_WIDTH * 0.5 - band_w * (float(k) + 0.5))
			var col: Color = band_colors[k]
			col.a = alpha
			_trail_node.draw_line(a + off, b + off, col, band_w)


## Слой ореолов: свечение источников света под остальными эффектами.
func _on_glow_draw() -> void:
	glows_drawn = 0
	if light_overlay and DB.glow_texture:
		var cam: Camera2D = get_viewport().get_camera_2d()
		_draw_glows(cam, _view_rect(cam))


## Рисует не больше MAX_GLOWS источников света, попадающих в кадр камеры.
## Если камеры нет — свет не рисуем вовсе.
func _draw_glows(cam: Camera2D, view: Rect2) -> void:
	glows_drawn = 0
	if cam == null or view.size == Vector2.ZERO:
		return
	# Запрос с запасом, чтобы поймать источники, чьё свечение заходит в кадр.
	var query: Rect2 = view.grow(GLOW_MARGIN * MAX_LIGHT_RADIUS)
	var lights: Array = World.get_lights_near(query) if World.has_method("get_lights_near") else World.lights
	var center: Vector2 = cam.get_screen_center_position()
	var cands: Array = []
	for l in lights:
		if not (l is Dictionary):
			continue
		var lp: Vector2 = l["pos"]
		var lr: float = float(l["radius"])
		# Источник считается видимым, если его свечение (с запасом) касается кадра.
		if not view.grow(GLOW_MARGIN * lr).has_point(lp):
			continue
		cands.append(l)
	var k: float = lerpf(1.0, GLOW_NIGHT_K, SkyBackdrop.phase_weights(Game.daylight()).z) * 0.55
	if cands.size() > MAX_GLOWS:
		cands.sort_custom(func(a, b): return _light_dist2(a, center) < _light_dist2(b, center))
		cands = cands.slice(0, MAX_GLOWS)
	for l in cands:
		var lp: Vector2 = l["pos"]
		var lr: float = float(l["radius"])
		var col: Color = _glow_color(lp) * GLOW_TEX_INV
		col.a = float(l["power"]) * k
		_glow_node.draw_texture_rect(DB.glow_texture, Rect2(lp - Vector2(lr, lr) * 0.9,
				Vector2(lr, lr) * 1.8), false, col)
	glows_drawn = cands.size()
	_draw_spore_glow(view, k)


## Споры на шляпках свечника (ADR-003 § 4.1): ночью кончик шляпки тлеет.
## Ореол маленький и только в кадре — источников света мира не добавляет,
## днём его нет. Рисуется на слое ореолов, ночь его не гасит.
func _draw_spore_glow(view: Rect2, k: float) -> void:
	if k < 0.35 or not DB.glow_texture:
		return
	var x0: int = maxi(0, int(floor(view.position.x / World.TILE)) - 1)
	var y0: int = maxi(0, int(floor(view.position.y / World.TILE)) - 1)
	var x1: int = mini(World.W - 1, int(ceil(view.end.x / World.TILE)) + 1)
	var y1: int = mini(World.H - 1, int(ceil(view.end.y / World.TILE)) + 1)
	var n: int = 0
	var col: Color = GLOW_BIO
	col.a = 0.55 * k
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if World.get_tile(x, y) != IDs.T.LEAVES:
				continue
			if n >= SPORE_GLOW_MAX:
				return
			n += 1
			var p: Vector2 = Vector2(float(x * World.TILE) + 8.0, float(y * World.TILE) + 3.0)
			_glow_node.draw_texture_rect(DB.glow_texture, Rect2(p - Vector2(6.0, 6.0), Vector2(12.0, 12.0)), false, col)


## Цвет ореола — по тайлу в клетке источника (≤ MAX_GLOWS поисков за перерисовку).
func _glow_color(pos: Vector2) -> Color:
	var c: Vector2i = World.world_to_cell(pos)
	match World.get_tile(c.x, c.y):
		IDs.T.LAVA:
			return GLOW_LAVA
		IDs.T.CRYSTAL_ORE, IDs.T.CRYSTAL_BLOCK:
			return GLOW_CRYSTAL
		IDs.T.ATOM_GLASS:
			return GLOW_ATOM
		IDs.T.RELAY_CORE:
			return GLOW_BIO
		IDs.T.TERMINAL:
			return GLOW_SCREEN
	return GLOW_LAMP


## Квадратичное расстояние от источника света до центра камеры (для отбора).
func _light_dist2(l: Dictionary, center: Vector2) -> float:
	return (Vector2(l["pos"]) - center).length_squared()


## Кольца питания сняты вместе с генераторами (#170).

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
const ATOM_WAVE_LIFE: float = 1.18
const ATOM_TRACKS_PER_SIDE: int = 18
const ATOM_SPRAY_LIFE: float = 0.83
const ATOM_ROCK_LIFE: float = 0.90
## Сторон у круга пыли и вспышки в пакете треугольников.
const ATOM_DISC_SIDES: int = 18
## Клуб пара: круг мелкий (до 10 px мира), граней на глаз не видно и на самом близком зуме.
const STEAM_SIDES: int = 24
const BLAST_LIFE_ATOMIC: float = 5.0
## Цвета взрыва: вспышка, кольцо динамита, искры.
const BLAST_FLASH: Color = Color("#FFF1A8")
const BLAST_RING: Color = Color("#FFB24A")
const BLAST_SPARKS: Array[Color] = [Color("#FFD23F"), Color("#FF8A3C"), Color("#FFF6C8"), Color("#C9C3B5")]
const ATOM_SHADOW: Color = Color("#3F394A")
const ATOM_HOT: Color = Color("#97422C")
const ATOM_COOL: Color = Color("#B6A7B6")
const ATOM_LIT: Color = Color("#F3A659")
const ATOM_WATER: Color = Color("#B8F1E9")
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
var _spark_at: Vector2 = Vector2.ZERO
var _spark_part: float = 0.0
## Треугольники облака и пыли за текущий кадр (_atom_flush).
var _atom_points := PackedVector2Array()
var _atom_inks := PackedColorArray()
## Веера кругов: диск пыли и клуб пара; направления контура клубов гриба — по числу точек.
var _disc_fan: PackedVector2Array = _unit_fan(ATOM_DISC_SIDES)
var _steam_fan: PackedVector2Array = _unit_fan(STEAM_SIDES)
var _cloud_dirs: Dictionary[int, PackedVector2Array] = {}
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
		if bool(b["atomic"]):
			_atom_sound(b)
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


## Сумерки (§ 4.1): видимые незапечатанные вентиляции слегка курятся. В мире без теней — нет.
func _dusk_steam(delta: float, cam: Camera2D) -> void:
	if not Game.is_dusk() or cam == null or WorldPack.night_danger() <= 0.0:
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
func spawn_blast(pos: Vector2, radius: float, atomic: bool, scenery: Dictionary = {}) -> void:
	stat_blasts += 1
	_spark_part = 0.0
	if blasts.size() >= MAX_BLASTS:
		blasts.remove_at(0)
	var blast: Dictionary = {"pos": pos, "t": 0.0, "r": radius,
			"life": BLAST_LIFE_ATOMIC if atomic else BLAST_LIFE, "atomic": atomic}
	if atomic:
		blast["ground"] = scenery.get("ground", [])
		blast["profile"] = scenery.get("profile", [])
		blast["rocks"] = scenery.get("rocks", [])
		blast["sky"] = bool(scenery.get("sky", false))
		_prepare_atom_sound(blast)
	blasts.append(blast)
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


## Первые кадры атомного взрыва, пока считается план (Blast.detonate_paced): на месте бомбы растёт
## раскалённое ядро, part 0…1 — сколько плана готово. Гасит его сама вспышка (spawn_blast).
func atom_spark(pos: Vector2, part: float) -> void:
	_spark_at = pos
	_spark_part = part
	_atom_node.queue_redraw()


func _draw_atom_spark() -> void:
	var size: float = 25.0 * _spark_part   # к концу — с начальную вспышку гриба
	_atom_disc(_spark_at, size, Color(BLAST_FLASH, 0.25 if GlitchFx.calm else 0.5))
	_atom_disc(_spark_at, size * 0.5, Color(BLAST_FLASH, 0.4 if GlitchFx.calm else 0.95))
	_atom_flush()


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
	_draw_steam()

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


## Клубы пара — одним пакетом треугольников: draw_circle заводит по буферу в видеопамяти на
## каждый круг, и девять клубов взрыва стоили больше самого гриба (ADR-035).
func _draw_steam() -> void:
	if steams.is_empty():
		return
	var points := PackedVector2Array()
	var inks := PackedColorArray()
	for p: Dictionary in steams:
		var lf: float = clampf(float(p["life"]) / float(p["max"]), 0.0, 1.0)
		_add_fan(points, inks, _steam_fan, p["pos"], float(p["size"]), Color(0.78, 0.82, 0.86, float(p["a"]) * lf))
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), PackedInt32Array(), points, inks)


## Круг радиуса 1 веером треугольников от центра.
static func _unit_fan(sides: int) -> PackedVector2Array:
	var fan := PackedVector2Array()
	for i in sides:
		fan.append(Vector2.ZERO)
		fan.append(Vector2.from_angle(TAU * float(i) / float(sides)))
		fan.append(Vector2.from_angle(TAU * float(i + 1) / float(sides)))
	return fan


## Дописать в пакет круг: веер fan, растянутый до radius и поставленный в center.
static func _add_fan(points: PackedVector2Array, inks: PackedColorArray, fan: PackedVector2Array,
		center: Vector2, radius: float, ink: Color) -> void:
	points.append_array(Transform2D(Vector2(radius, 0.0), Vector2(0.0, radius), center) * fan)
	var fill := PackedColorArray()
	fill.resize(fan.size())
	fill.fill(ink)
	inks.append_array(fill)


## Снимок старого края породы и воды. На столбец не больше одного образца породы
## и одного брызг: это нарисованные частицы, не тела, ячейки воды или предметы.
## pond — вода, которую взрыв поднял (Blast._lift_pond): в мире её в этот миг нет, а брызги от неё есть.
func capture_atom_ground(center: Vector2i, r: int, changes: Dictionary, moves: Array[Vector3i] = [],
		pond: Dictionary[Vector2i, int] = {}) -> Dictionary:
	var samples: Array[Dictionary] = []
	var profile: Array[Dictionary] = []
	var depth: int = Blast.depth(r)
	var pond_top: Dictionary[int, int] = {}
	for c: Vector2i in pond:
		pond_top[c.x] = mini(c.y, pond_top.get(c.x, c.y))
	var step: int = maxi(1, ceili(float(r) / float(ATOM_TRACKS_PER_SIDE)))
	# Столбцы просматриваются в кадре детонации: тайлы и воду читаем прямо из массивов мира,
	# твёрдость — из таблицы по номеру тайла (те же условия, что у World.is_solid_cell и fluid_level).
	var tiles: PackedByteArray = World.tiles
	var fluid: PackedByteArray = World.fluid
	var w: int = World.W
	var h: int = World.H
	var solid := PackedByteArray()
	solid.resize(IDs.TILE_COUNT)
	for tid in IDs.TILE_COUNT:
		solid[tid] = 1 if DB.tile_solid(tid) else 0
	for dx in range(-r, r + 1, step):
		var x: int = center.x + dx
		if x < 1 or x >= w - 1:
			continue
		var rock := Vector2i(-1, -1)
		var water := Vector2i(-1, -1)
		if pond_top.has(x):
			water = Vector2i(x, pond_top[x])
		var height: int = floori(float(depth) * sqrt(maxf(0.0, 1.0 - pow(float(dx) / float(r), 2.0))))
		for dy in range(-height, height + 1):
			var y: int = center.y + dy
			if y < 1 or y >= h - 1:
				continue
			var at: int = y * w + x
			var roofed: bool = solid[tiles[at - w]] != 0
			var wet_above: int = fluid[at - w]
			if water.x < 0 and not roofed and wet_above == 0 and fluid[at] >= World.FLUID_VISIBLE:
				water = Vector2i(x, y)
			if (rock.x < 0 or absi(dy) < absi(rock.y - center.y)) and solid[tiles[at]] != 0:
				if not roofed and wet_above < World.FLUID_VISIBLE:
					rock = Vector2i(x, y)
		var dry: Dictionary = {}
		var wet: Dictionary = {}
		if rock.x >= 0:
			dry = _atom_sample(center, rock, r, false, changes.has(rock))
			samples.append(dry)
		if water.x >= 0:
			wet = _atom_sample(center, water, r, true, false)
			samples.append(wet)
		if wet.is_empty() or (not dry.is_empty() and float(dry["arc"]) < float(wet["arc"])):
			profile.append(dry)
		else:
			profile.append(wet)
	var sky: bool = true
	for y in range(center.y - 1, maxi(0, center.y - 36), -1):
		if World.is_solid_cell(Vector2i(center.x, y)):
			sky = false
			break
	# Один блок на видимую траекторию, без тел и частиц на каждый осколок камня.
	var rocks: Array[Dictionary] = []
	var tile: float = float(World.TILE)
	var aspect: float = float(depth) / float(r)
	var origin: Vector2 = World.cell_to_world(center)
	for move: Vector3i in moves:
		var cell := Vector2i(move.x % World.W, move.x / World.W)
		var from: Vector2 = World.cell_to_world(cell)
		var to: Vector2 = World.cell_to_world(Vector2i(move.y % World.W, move.y / World.W))
		var seed: float = float(Blast.mix(cell) % 113) / 113.0
		var atlas: Vector2i = World.blast_rock_atlas(cell, move.z)
		rocks.append({"from": from, "to": to, "arc": _atom_arrival(from - origin, float(r) * tile, aspect),
				"atlas": atlas, "color": DB.tile_color(move.z), "seed": seed})
	return {"ground": samples, "profile": profile, "sky": sky, "rocks": rocks}


func _atom_arrival(delta: Vector2, radius: float, aspect: float) -> float:
	delta.y /= aspect
	return lerpf(0.055, ATOM_WAVE_LIFE, clampf(delta.length() / radius, 0.0, 1.0))


func _atom_sample(center: Vector2i, c: Vector2i, r: int, water: bool, changed: bool) -> Dictionary:
	var tile: float = float(World.TILE)
	var point: Vector2 = World.cell_to_world(c)
	var atlas := Vector2i(-1, -1)
	if water:
		point.y += tile * (0.5 - float(World.fluid_level(c)) / float(World.FLUID_MAX))
	elif is_instance_valid(World.tilemap):
		atlas = World.tilemap.get_cell_atlas_coords(c)
	var u: float = float(Blast.mix(c) % 100) * 0.01
	var aspect: float = float(Blast.depth(r)) / float(r)
	return {"pos": point, "arc": _atom_arrival(Vector2(c - center), float(r), aspect),
			"wet": water, "changed": changed, "atlas": atlas, "seed": u,
			"side": -1.0 if c.x < center.x else 1.0}


## Гул приходит в ближайшую к игроку точку вместе с фронтом. Всплеск тоже один,
## даже если рядом целое озеро. Для динамита эта дорожка не запускается.
func _prepare_atom_sound(blast: Dictionary) -> void:
	var at: Vector2 = blast["pos"]
	var camera: Camera2D = get_viewport().get_camera_2d()
	var listen: Vector2 = camera.get_screen_center_position() if camera != null else at
	var radius: float = float(blast["r"])
	var cells: int = maxi(1, floori(radius / float(World.TILE)))
	var aspect: float = float(Blast.depth(cells)) / float(cells)
	var nearest: Vector2 = at + (listen - at).limit_length(radius)
	blast["roll"] = {"pos": nearest, "t": _atom_arrival(nearest - at, radius, aspect) + 0.10}
	var splash: Dictionary = {}
	var distance: float = 180.0 * 180.0
	for sample: Dictionary in blast["ground"]:
		var point: Vector2 = sample["pos"]
		var d: float = point.distance_squared_to(listen)
		if bool(sample["wet"]) and d < distance:
			distance = d
			splash = {"pos": point, "t": float(sample["arc"])}
	blast["splash"] = splash


func _atom_sound(blast: Dictionary) -> void:
	var roll: Dictionary = blast["roll"]
	if not roll.is_empty() and float(blast["t"]) >= float(roll["t"]):
		Sfx.play_at("atom_rumble", roll["pos"], -3.0)
		blast["roll"] = {}
	var splash: Dictionary = blast["splash"]
	if not splash.is_empty() and float(blast["t"]) >= float(splash["t"]):
		Sfx.play_at("bird_splash", splash["pos"], -2.5, 0.72)
		blast["splash"] = {}


func _on_atom_draw() -> void:
	if _spark_part > 0.0:
		_draw_atom_spark()
	var view: Rect2 = _view_rect(get_viewport().get_camera_2d())
	for blast: Dictionary in blasts:
		if not bool(blast["atomic"]):
			continue
		var age: float = blast["t"]
		var at: Vector2 = blast["pos"]
		var radius: float = blast["r"]
		var size: float = clampf(radius * 0.82, 86.0, 150.0)
		if view.has_area():
			size = minf(size, view.size.y * 0.36)
		var bounds := Rect2(at - Vector2(size * 1.6, size * 2.0), Vector2(size * 3.2, size * 2.4))
		var visible: Rect2 = view.grow(84.0)
		if age < ATOM_WAVE_LIFE + ATOM_SPRAY_LIFE:
			_draw_atom_front(blast["profile"], visible, age)
		if not view.has_area() or view.intersects(bounds):
			if not GlitchFx.calm and age < 0.11:
				_atom_disc(at, size * lerpf(0.17, 0.52, age / 0.11), Color(BLAST_FLASH, 0.48 * (1.0 - age / 0.11)))
			if bool(blast["sky"]):
				_draw_atom_cloud(at, size, age)
			_atom_flush()
		if age < ATOM_WAVE_LIFE + ATOM_SPRAY_LIFE:
			for sample: Dictionary in blast["ground"]:
				if not view.has_area() or visible.has_point(sample["pos"]):
					_draw_atom_ground(sample, age - float(sample["arc"]))
		if age < ATOM_WAVE_LIFE + ATOM_ROCK_LIFE + 0.42:
			# Сначала тёмные подложки всех блоков, потом сами блоки: два прохода по одной
			# текстуре вместо чередования на каждом блоке. Пыль ударов — пакетом в конце.
			_draw_atom_rocks(blast["rocks"], visible, age)
			_atom_flush()


## Блок отрывается целиком и разворачивается в полёте. На ударе — короткая тяжёлая
## пыль, а не золотая искра. Клетки пролома и завала уже записаны в карте.
## Траектория считается один раз: подложка рисуется сразу, сам блок — вторым проходом.
func _draw_atom_rocks(rocks: Array, view: Rect2, age: float) -> void:
	var tile: float = float(World.TILE)
	var endless: bool = not view.has_area()
	var flying: Array[Dictionary] = []
	var spots := PackedVector2Array()
	var turns := PackedFloat32Array()
	for rock: Dictionary in rocks:
		var local: float = age - float(rock["arc"])
		if local < 0.0:
			continue
		var seed: float = rock["seed"]
		var duration: float = lerpf(0.54, ATOM_ROCK_LIFE, seed)
		if local >= duration + 0.42:
			continue
		var to: Vector2 = rock["to"]
		if local >= duration:
			if endless or view.has_point(to):
				_atom_dust(to, rock["color"], (local - duration) / 0.42, seed)
			continue
		var from: Vector2 = rock["from"]
		var t: float = local / duration
		var lift: float = clampf(absf(to.x - from.x) * 0.19, 13.0, 58.0) + 8.0 * seed
		var at: Vector2 = from.lerp(to, t) - Vector2(0.0, 4.0 * t * (1.0 - t) * lift)
		if not endless and not view.has_point(at):
			continue
		var turn: float = (-1.0 if to.x < from.x else 1.0) * (0.28 + t * lerpf(2.4, 5.3, seed))
		flying.append(rock)
		spots.append(at)
		turns.append(turn)
		_atom_node.draw_set_transform(at, turn)
		_atom_node.draw_rect(_rock_box(tile, seed).grow(1.0), Color((rock["color"] as Color).darkened(0.56), 0.88))
	for i in flying.size():
		var rock: Dictionary = flying[i]
		var box: Rect2 = _rock_box(tile, rock["seed"])
		var atlas: Vector2i = rock["atlas"]
		_atom_node.draw_set_transform(spots[i], turns[i])
		if atlas.x >= 0 and DB.atlas_texture != null:
			_atom_node.draw_texture_rect_region(DB.atlas_texture, box, Rect2(Vector2(atlas) * tile, Vector2.ONE * tile), Color(1.0, 0.92, 0.8))
		else:
			_atom_node.draw_rect(box, rock["color"])
	_atom_node.draw_set_transform(Vector2.ZERO)


func _rock_box(tile: float, seed: float) -> Rect2:
	var size: float = tile * lerpf(0.72, 1.02, seed)
	return Rect2(Vector2.ONE * (-size * 0.5), Vector2.ONE * size)


func _atom_dust(at: Vector2, color: Color, dust: float, seed: float) -> void:
	for i in 3:
		var offset := Vector2((float(i) - 1.0) * (6.0 + 18.0 * dust), -dust * (8.0 + 9.0 * seed))
		var size: float = (6.0 + dust * 11.0) * (1.0 - 0.16 * float(i))
		_atom_disc(at + offset, size, Color(color.lightened(0.25), (1.0 - dust) * 0.35))


## Светлая кромка бежит по точкам рельефа. Через стену, обрыв и пропущенный участок
## сегмент не соединяем; на воде кромка меняет цвет. Под ней остаётся короткий пыльный след.
func _draw_atom_front(profile: Array, view: Rect2, age: float) -> void:
	var previous: Dictionary = {}
	for sample: Dictionary in profile:
		if not previous.is_empty() and not sample.is_empty():
			var from: Vector2 = _atom_lip(previous)
			var to: Vector2 = _atom_lip(sample)
			var first: float = float(previous["arc"])
			var last: float = float(sample["arc"])
			if (not view.has_area() or view.has_point(from) or view.has_point(to)) \
					and absf(from.y - to.y) <= float(World.TILE) * 2.1 and age >= minf(first, last) and age < maxf(first, last) + 0.32:
				var middle: float = (first + last) * 0.5
				var local_age: float = maxf(0.0, age - middle)
				var fade: float = 1.0 - smoothstep(0.035, 0.32, local_age)
				var wet: bool = bool(previous["wet"]) and bool(sample["wet"])
				var ink: Color = ATOM_WATER if wet else Color("#FFD795")
				var phase: float = clampf((age - minf(first, last)) / maxf(absf(first - last), 0.01), 0.0, 1.0)
				if first <= last:
					to = from.lerp(to, phase)
				else:
					from = to.lerp(from, phase)
				_atom_node.draw_line(from + Vector2(0.0, -1.0), to + Vector2(0.0, -1.0), Color(ink, fade * 0.32), 9.0)
				_atom_node.draw_line(from, to, Color(ink, fade * 0.81), 3.0)
		previous = sample


func _atom_lip(sample: Dictionary) -> Vector2:
	return Vector2(sample["pos"]) - Vector2(0.0, 0.0 if bool(sample["wet"]) else float(World.TILE) * 0.51)


## Горячий объём поднимает более холодные клубы. Массы перекрывают друг друга,
## а огненная кромка остаётся внутри дыма и за секунды уходит в пепельный цвет.
func _draw_atom_cloud(at: Vector2, size: float, age: float) -> void:
	var lift: float = smoothstep(0.0, 1.70, age)
	var spread: float = smoothstep(0.27, 1.78, age)
	var cool: float = smoothstep(0.38, 2.70, age)
	var opacity: float = smoothstep(0.0, 0.15, age) * (1.0 - smoothstep(2.60, BLAST_LIFE_ATOMIC, age))
	var wind: float = smoothstep(0.9, BLAST_LIFE_ATOMIC, age)
	var top: Vector2 = at + size * Vector2(0.32 * wind - 0.08 * lift, -lerpf(0.08, 0.98, lift) - 0.16 * wind)
	var dry: Color = Color("#A96851").lerp(ATOM_COOL, cool)
	var deep: Color = ATOM_HOT.lerp(ATOM_SHADOW, cool)
	var glow: Color = ATOM_LIT.lerp(Color("#8B7784"), cool)
	var cream: Color = BLAST_FLASH.lerp(Color("#D9CCD3"), cool)
	var chimney: float = opacity * (1.0 - smoothstep(1.91, 3.24, age))
	if chimney > 0.015:
		for i in range(5):
			var u: float = float(i) / 5.0
			var churn: float = sin(i * 1.84 - age * 2.7)
			var foot: Vector2 = at.lerp(top, u * 0.90) + size * Vector2(churn * (0.03 + 0.035 * u), 0.035)
			var scale: float = size * (0.20 - 0.075 * u)
			_atom_cloud_shape(foot, Vector2(scale, scale * 1.19), age, 1.7 + u * 2.0, 24,
					Color(deep.lerp(dry, u * 0.33), chimney * (0.40 + 0.39 * u)))
			_atom_cloud_shape(foot + Vector2(-scale * 0.11, -scale * 0.20),
					Vector2(scale * 0.63, scale * 0.79), age, u * 2.0, 20, Color(glow, chimney * 0.53))
	var w: float = size * lerpf(0.21, 0.92, spread)
	var h: float = size * (lerpf(0.24, 0.43, spread) - 0.026 * wind)
	var cap := Vector2(w, h)
	_atom_cloud_shape(top + cap * Vector2(0.06, 0.14), cap * Vector2(1.07, 0.89), age, 0.2, 44, Color(deep, opacity * 0.93))
	# Не концентрические обводки: левая и правая массы подламываются в разное время,
	# высокая дымная масса уходит по ветру первой.
	var roll: float = sin(age * 2.4) * 0.10
	_atom_cloud_shape(top + cap * Vector2(0.44, -0.12 - roll), cap * Vector2(0.60, 0.77), age, 1.2, 32, Color(dry, opacity * 0.96))
	_atom_cloud_shape(top + cap * Vector2(-0.08 + 0.16 * wind, -0.55), cap * Vector2(0.67, 0.83),
			age, 2.1, 36, Color(dry.lerp(cream, 0.32), opacity * 0.93))
	_atom_cloud_shape(top + cap * Vector2(-0.48, 0.02 + roll), cap * Vector2(0.57, 0.81), age, 3.7, 32,
			Color(dry.lerp(glow, 0.39), opacity * 0.94))
	_atom_cloud_shape(top + cap * Vector2(0.12, 0.30), cap * Vector2(0.77, 0.52), age, 5.7, 34,
			Color(deep.lerp(glow, 0.39), opacity * 0.90))
	var heat: float = opacity * (1.0 - smoothstep(0.66, 1.72, age))
	if heat > 0.018:
		_atom_cloud_shape(top + cap * Vector2(-0.23, -0.10), cap * Vector2(0.65, 0.49), age * 1.2,
				0.7, 26, Color(glow, heat * 0.9))
		_atom_cloud_shape(top + cap * Vector2(-0.35, -0.23), cap * Vector2(0.39, 0.25), age * 1.35,
				2.1, 22, Color(cream, heat * 0.85))
	var skirt: float = smoothstep(0.0, 0.22, age) * (1.0 - smoothstep(0.38, 1.80, age))
	if skirt > 0.02:
		for i in range(7):
			var u: float = (float(i) - 3.0) / 3.0
			var point: Vector2 = at + size * Vector2(u * (0.2 + age * 1.35), -age * (0.035 + 0.13 * (1.0 - absf(u))))
			_atom_cloud_shape(point, size * Vector2(0.27, 0.07 + 0.02 * (i % 2)), age, float(i), 18,
					Color(deep.lerp(glow, 0.28 + 0.06 * i), skirt * 0.47))


func _atom_cloud_shape(center: Vector2, size: Vector2, age: float, phase: float, count: int, ink: Color) -> void:
	if not _cloud_dirs.has(count):
		var around := PackedVector2Array()
		for i in count:
			around.append(Vector2.from_angle(TAU * float(i) / float(count)))
		_cloud_dirs[count] = around
	var dirs: PackedVector2Array = _cloud_dirs[count]
	var step: float = TAU / float(count)
	var bend: float = 1.4 + phase
	var slow: float = phase - age * 1.27
	var fast: float = phase + age * 1.45
	# Веер: центр, точка контура, следующая точка. Центры ставит fill, точку пишем в два треугольника.
	var fan := PackedVector2Array()
	fan.resize(count * 3)
	fan.fill(center)
	for i in count:
		var a: float = step * float(i)
		var ripple: float = 1.0 + sin(a * 3.0 + bend) * 0.12 + sin(a * 5.0 + slow) * 0.10 + sin(a * 9.0 + fast) * 0.033
		var point: Vector2 = center + dirs[i] * size * ripple
		fan[i * 3 + 1] = point
		fan[i * 3 - 1 if i > 0 else count * 3 - 1] = point
	_atom_points.append_array(fan)
	var fill := PackedColorArray()
	fill.resize(count * 3)
	fill.fill(ink)
	_atom_inks.append_array(fill)


## Клубы облака и пыль от блоков идут одним пакетом треугольников на кадр. Отдельный
## draw_colored_polygon и draw_circle заводят по буферу в видеопамяти на каждую фигуру:
## на встроенной графике десятки таких фигур в кадре роняли взрыв до 12 кадров/с.
## Контур клуба звёздный относительно центра, поэтому веер от центра даёт ту же заливку.
func _atom_disc(center: Vector2, radius: float, ink: Color) -> void:
	_add_fan(_atom_points, _atom_inks, _disc_fan, center, radius, ink)


## Отдать накопленные треугольники слою взрыва одной командой, в порядке накопления.
func _atom_flush() -> void:
	if _atom_points.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(_atom_node.get_canvas_item(), PackedInt32Array(), _atom_points, _atom_inks)
	_atom_points.clear()
	_atom_inks.clear()


func _draw_atom_ground(sample: Dictionary, t: float) -> void:
	if t < 0.0 or t >= ATOM_SPRAY_LIFE:
		return
	var point: Vector2 = sample["pos"]
	var side: float = sample["side"]
	var seed: float = sample["seed"]
	var wet: bool = sample["wet"]
	var alpha: float = 1.0 - smoothstep(0.23, ATOM_SPRAY_LIFE, t)
	var front: float = 1.0 - smoothstep(0.0, 0.24, t)
	var ink: Color = ATOM_WATER if wet else BLAST_FLASH
	var lip: Vector2 = _atom_lip(sample)
	if front > 0.0:
		_atom_node.draw_line(lip, lip + Vector2(side * (9.0 + t * 90.0), -5.0 - 6.0 * seed),
				Color(ink, front * 0.94), 3.0 if wet else 2.3)
	var atlas: Vector2i = sample["atlas"]
	var has_texture: bool = atlas.x >= 0 and DB.atlas_texture != null
	if bool(sample["changed"]) and has_texture and t < 0.17:
		var tile: float = float(World.TILE)
		var frame := Rect2(Vector2(atlas) * tile, Vector2.ONE * tile)
		var squash: float = sin(t / 0.17 * PI) * 3.0
		_atom_node.draw_texture_rect_region(DB.atlas_texture,
				Rect2(point - Vector2(tile * 0.5, tile * 0.5 - squash), Vector2(tile, tile - squash)),
				frame, Color(0.88, 0.74, 0.64, front))
	for i in (4 if wet else 3):
		var speed: float = (seed * 29.0 + 40.0 + float(i) * 20.0)
		var up: float = (44.0 if wet else 0.0) + 54.0 + float(i) * 17.0 + seed * 23.0
		var p: Vector2 = lip + Vector2(side * t * speed, t * (t * 112.0 - up))
		if wet:
			_atom_node.draw_line(p, p - Vector2(side * 3.0, t * 7.0 - 3.0), Color(ink, alpha * 0.88), 1.5)
		else:
			var size: float = 3.0 + seed * 2.5 + float(i) * 0.65
			var turn: float = seed * TAU + side * t * 7.0
			if has_texture:
				var tile: float = float(World.TILE)
				var spot: Vector2 = Vector2(atlas) * tile + Vector2(1.0 + float(i) * 3.0, 3.0)
				_atom_node.draw_set_transform(p, turn)
				_atom_node.draw_texture_rect_region(DB.atlas_texture, Rect2(-size * 0.5, -size * 0.5, size, size),
						Rect2(spot, Vector2.ONE * size), Color(1.0, 0.88, 0.69, alpha))
				_atom_node.draw_set_transform(Vector2.ZERO)
			else:
				_atom_node.draw_line(p, p + Vector2.from_angle(turn) * size, Color(ATOM_LIT, alpha), 2.5)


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

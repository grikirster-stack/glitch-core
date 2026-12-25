class_name TelescopeView
extends Control
## Телескоп звездочёта (хотелка детей: «у звездочёта посмотреть на звёзды — вплести в
## историю про котолёт»). E у телескопа в обсерватории Звёздочки — круглый вид в небо:
##   * миры, куда летает котолёт (Biomes.ORDER), — пиксельные планеты в своих цветах:
##     снежная белая, грибная сиреневая в красных шляпках, город в огоньках, горы,
##     адский край в трещинах лавы, Мурра — зелёная с морями;
##   * пунктир маршрута, флажок «мы здесь», кольцо — куда сейчас собираем груз;
##     дальние миры — тёмные силуэты с «?», пока не открыты ближние;
##   * ◀ ▶ — смотреть другие миры: что там, открыт ли, груз для полёта; кнопка
##     «Летим туда!» — Voyage.pick_target (как стрелки на доске склада);
##   * Звёздочка в углу подсказывает, что делать дальше (склад, задания котиков);
##   * ночью небо в звёздах и падают звёзды: первая за ночь — желание и рыбка.
## Своей логики полёта нет: всё из Game.voyage (у клиента — кадр ROCKET), выбор — команда.
## Открыт — забирает ввод у мира (UI.blocking), закрывается E, ESC или ×.

const STARGAZER: int = 4          ## Звёздочка-звездочёт в Village.NPCS
const C_FRAME: Color = Color("#2A1E24")
const C_BRASS: Color = Color("#C89A4A")
const C_BRASS_HI: Color = Color("#F0C878")
const C_TEXT: Color = Color(0.96, 0.93, 0.85)
const C_DIM: Color = Color(0.66, 0.68, 0.76)
const C_OK: Color = Color(0.5, 0.95, 0.55)
const C_WARN: Color = Color(1.0, 0.78, 0.45)
const C_ROUTE: Color = Color(1.0, 0.9, 0.55)
const C_BTN: Color = Color(0.85, 0.32, 0.24)
## Небо ночью и днём: верх и низ круга.
const SKY_NIGHT: Array = [Color("#0B0E24"), Color("#23285A")]
const SKY_DAY: Array = [Color("#6FA8E0"), Color("#CFE6F7")]
## Падающая звезда: раз в столько секунд (ночью), первая — через FIRST_STAR.
const STAR_GAP: Vector2 = Vector2(4.0, 7.0)
const FIRST_STAR: float = 1.6
const STAR_LIFE: float = 0.9

var player = null
## Открыт с карты в кабине котолёта (RocketCabin): подсказки — от бортового компьютера.
var cabin: bool = false
## Какой мир сейчас разглядываем (индекс в Biomes.ORDER).
var sel: int = 0
var note: String = ""
var _note_t: float = 0.0
var _t: float = 0.0
var _star_in: float = FIRST_STAR
## Падающая звезда: {from, to, t} или пусто.
var _shoot: Dictionary = {}
## Смена, в которую уже загадали желание (рыбка — одна за ночь).
var wish_day: int = -1
var wish_run: String = ""
## Когда закрыли (мс): то же нажатие E не открывает телескоп снова.
var closed_ms: int = -100000
var _stars: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = 4242
	for i in 140:
		_stars.append(Vector3(r.randf_range(-1.0, 1.0), r.randf_range(-1.0, 1.0), r.randf_range(0.3, 1.0)))


## Открыть: смотрим на мир, куда сейчас собираем груз (или на свой). from_cabin —
## карта в кабине котолёта: вместо Звёздочки подсказывает бортовой компьютер.
func open(p, from_cabin: bool = false) -> bool:
	if Time.get_ticks_msec() - closed_ms < 350:
		return false
	player = p
	cabin = from_cabin
	note = ""
	var v = Game.voyage
	var b: String = ""
	if v != null:
		b = String(v.target_biome())
		if b == "":
			b = String(v.biome)
	sel = maxi(0, Biomes.ORDER.find(b))
	_star_in = FIRST_STAR
	_shoot = {}
	visible = true
	queue_redraw()
	return true


func close() -> void:
	if not visible:
		return
	visible = false
	closed_ms = Time.get_ticks_msec()


func is_open() -> bool:
	return visible


## Ночь — звёзды видно (Game.daylight мал).
func night() -> bool:
	return Game.is_night() or Game.daylight() < 0.35


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	if _note_t > 0.0:
		_note_t -= delta
		if _note_t <= 0.0:
			note = ""
	if player == null or not is_instance_valid(player) or player.get("house") == null:
		close()
		return
	if night():
		_star_in -= delta
		if _star_in <= 0.0 and _shoot.is_empty():
			_star_in = randf_range(STAR_GAP.x, STAR_GAP.y)
			var a: Vector2 = Vector2(randf_range(-0.7, 0.2), randf_range(-0.8, -0.4))
			_shoot = {"from": a, "to": a + Vector2(randf_range(0.4, 0.7), randf_range(0.15, 0.35)), "t": 0.0}
			_on_shooting_star()
	if not _shoot.is_empty():
		_shoot["t"] = float(_shoot["t"]) + delta
		if float(_shoot["t"]) >= STAR_LIFE:
			_shoot = {}
	queue_redraw()


## Первая падающая звезда за ночь — желание и рыбка (кошелёк — в профиле).
func _on_shooting_star() -> void:
	if wish_run == Game.fish_run and wish_day == Game.day_number:
		return
	wish_run = Game.fish_run
	wish_day = Game.day_number
	var paid: bool = Game.fish_local(1, "star_" + Game.fish_run, Game.day_number, "star")
	if not paid and (not Game.scenario_mode or Game.fish_in_scenario):
		return
	_say(tr("Падающая звезда! Загадай желание… +1 рыбка"))
	Sfx.play("pickup", -8.0, 1.6)


## Строка звездочёта или ответ котолёта (pick_target) — ключ, Tr.pack или уже на языке игрока.
func _say(s: String) -> void:
	if s == "":
		return
	note = Tr.shown(s)
	_note_t = 4.0


# ------------------------------------------------------------------ ВВОД

## Клавиши (UI._input, пока открыт): A/← и D/→ — листать миры, пробел/Enter — летим туда.
func key(code: int) -> bool:
	match code:
		KEY_A, KEY_LEFT:
			step(-1)
		KEY_D, KEY_RIGHT:
			step(1)
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
			fly_here()
		KEY_E, KEY_ESCAPE:
			close()
		_:
			return false
	return true


func step(d: int) -> void:
	sel = posmod(sel + d, Biomes.ORDER.size())
	Sfx.play("pickup", -14.0, 1.25)
	queue_redraw()


## «Летим туда!»: выбрать мир целью котолёта (как стрелки доски склада).
func fly_here() -> void:
	var v = Game.voyage
	if v == null:
		return
	var b: String = Biomes.ORDER[sel]
	if not v.can_fly_to(b):
		_say(tr("Туда пока нельзя: %s.") % Tr.shown(v.locked_reason(b)))
		return
	var said: String = v.pick_target(player, b)
	if said == "" and not Net.is_authority():
		said = tr("Летим в «%s»!") % tr(Biomes.name_of(b))
	_say(said)
	Sfx.play("pickup", -8.0, 1.1)


func _gui_input(event: InputEvent) -> void:
	var pos: Vector2 = UI.press_pos(event)
	if pos != Vector2.INF:
		click(pos)
		accept_event()


## Клик или тап (сценарии зовут напрямую): кнопки, стрелки, планета.
func click(pos: Vector2) -> void:
	if close_rect().has_point(pos):
		close()
		return
	if prev_rect().has_point(pos):
		step(-1)
		return
	if next_rect().has_point(pos):
		step(1)
		return
	if fly_rect().has_point(pos) and _fly_shown():
		fly_here()
		return
	for i in Biomes.ORDER.size():
		if planet_pos(i).distance_to(pos) <= planet_r(i) + 6.0:
			sel = i
			Sfx.play("pickup", -14.0, 1.25)
			return


# ------------------------------------------------------------------ РАСКЛАДКА

## Раскладка сверху вниз: линза, имя мира, что там, груз, «Летим туда!», клавиши,
## плашка Звёздочки. Линза — сколько останется по высоте (на телефоне — меньше).
func _lay() -> Dictionary:
	var ft: float = float(UI.FONT["title"])
	var fb: float = float(UI.FONT["body"])
	var fs: float = float(UI.FONT["small"])
	var below: float = ft + fb + fs + 44.0 + fs + 58.0 + 6.0 * 6.0 + 24.0
	var r: float = floorf(maxf(60.0, minf(size.x * 0.36, (size.y - 20.0 - below) * 0.5)))
	var c: Vector2 = Vector2(floorf(size.x * 0.5), 16.0 + r)
	var y: float = c.y + r + 12.0
	var d: Dictionary = {"r": r, "c": c, "title": y}
	y += ft + 6.0
	d["status"] = y
	y += fb + 6.0
	d["cargo"] = y
	y += fs + 8.0
	d["fly"] = Rect2(Vector2(c.x - 110.0, y), Vector2(220.0, 44.0))
	y += 44.0 + 6.0
	d["keys"] = y
	d["plate"] = Rect2(Vector2(16.0, size.y - 74.0), Vector2(size.x - 32.0, 58.0))
	return d


func lens_center() -> Vector2:
	return _lay()["c"]


func lens_r() -> float:
	return float(_lay()["r"])


func planet_pos(i: int) -> Vector2:
	var n: int = Biomes.ORDER.size()
	var r: float = lens_r()
	var k: float = (float(i) / float(n - 1)) * 2.0 - 1.0
	return lens_center() + Vector2(k * r * 0.72, r * (0.2 * sin(float(i) * 1.7 + 0.4) + 0.02)).round()


## Миров больше шести (Ёлочный лес, #1245) — планеты чуть мельче: цепочка влезает в линзу и
## планеты не налезают друг на друга.
func planet_r(i: int) -> float:
	var k: float = minf(1.0, 6.0 / float(maxi(1, Biomes.ORDER.size())))
	return roundf(lens_r() * [0.13, 0.105, 0.115, 0.125, 0.11, 0.125, 0.12][i % 7] * k)


func close_rect() -> Rect2:
	return Rect2(Vector2(size.x - 56.0, 12.0), Vector2(44.0, 44.0))


func prev_rect() -> Rect2:
	var c: Vector2 = lens_center()
	return Rect2(Vector2(c.x - lens_r() - 58.0, c.y - 26.0), Vector2(48.0, 52.0))


func next_rect() -> Rect2:
	var c: Vector2 = lens_center()
	return Rect2(Vector2(c.x + lens_r() + 10.0, c.y - 26.0), Vector2(48.0, 52.0))


func fly_rect() -> Rect2:
	return _lay()["fly"]


## «Летим туда!» видна: мир открыт, не здесь и ещё не цель.
func _fly_shown() -> bool:
	var v = Game.voyage
	if v == null:
		return false
	var b: String = Biomes.ORDER[sel]
	return v.can_fly_to(b) and b != v.target_biome()


## Мир виден в телескоп: были, здесь или следующий по цепочке — остальные силуэтом с «?».
func known(i: int) -> bool:
	var v = Game.voyage
	if v == null:
		return i == 0
	var b: String = Biomes.ORDER[i]
	if v.visited.has(b) or b == v.biome:
		return true
	return Biomes.next_of(v._frontier()) == b


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	var v = Game.voyage
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.02, 0.04, 0.97))
	var c: Vector2 = lens_center()
	var r: float = lens_r()
	var nt: bool = night()
	_draw_sky(c, r, nt)
	if v != null:
		_draw_route(v)
		for i in Biomes.ORDER.size():
			_draw_planet(i, v)
		_draw_markers(v)
	if not _shoot.is_empty():
		var k: float = float(_shoot["t"]) / STAR_LIFE
		var a: Vector2 = c + Vector2(_shoot["from"]) * r
		var b: Vector2 = c + Vector2(_shoot["to"]) * r
		var head: Vector2 = a.lerp(b, k)
		draw_line(a.lerp(b, maxf(0.0, k - 0.3)), head, Color(1.0, 1.0, 0.9, 0.8 * (1.0 - k)), 2.0)
		draw_rect(Rect2(head.round() - Vector2(1, 1), Vector2(3, 3)), Color(1, 1, 0.9, 1.0 - k * 0.5))
	_draw_tube(c, r)
	_draw_buttons(font)
	_draw_info(font, v)


## Небо в круге линзы: полосы по 4 px (пиксельный градиент), звёзды ночью.
func _draw_sky(c: Vector2, r: float, nt: bool) -> void:
	var cols: Array = SKY_NIGHT if nt else SKY_DAY
	var y: float = -r
	while y < r:
		var half: float = sqrt(maxf(0.0, r * r - (y + 2.0) * (y + 2.0)))
		var k: float = (y + r) / (2.0 * r)
		var col: Color = (cols[0] as Color).lerp(cols[1], floorf(k * 8.0) / 8.0)
		draw_rect(Rect2(Vector2(c.x - half, c.y + y).round(), Vector2(half * 2.0, 4.0)), col)
		y += 4.0
	if nt:
		for s in _stars:
			var p: Vector2 = c + Vector2(s.x, s.y) * r * 0.97
			if p.distance_to(c) > r - 3.0:
				continue
			var tw: float = 0.5 + 0.5 * sin(_t * (1.0 + s.z * 2.0) + s.x * 40.0)
			var a: float = s.z * (0.45 + 0.55 * tw)
			var sz: float = 2.0 if s.z > 0.85 else 1.0
			draw_rect(Rect2(p.round(), Vector2(sz, sz)), Color(1.0, 0.97, 0.85, a))
	else:
		# Днём — пара облачков: ближние миры видно, звёзды — нет.
		for i in 3:
			var cp: Vector2 = c + Vector2(fmod(_t * 6.0 + float(i) * 170.0, r * 2.0) - r, -r * 0.55 + float(i) * r * 0.45)
			if cp.distance_to(c) < r - 30.0:
				draw_rect(Rect2(cp.round(), Vector2(34, 6)), Color(1, 1, 1, 0.55))
				draw_rect(Rect2((cp + Vector2(8, -4)).round(), Vector2(16, 4)), Color(1, 1, 1, 0.55))


## Пунктир маршрута между мирами по цепочке: пройденный — ярче.
func _draw_route(v) -> void:
	for i in Biomes.ORDER.size() - 1:
		var a: Vector2 = planet_pos(i)
		var b: Vector2 = planet_pos(i + 1)
		var done: bool = v.visited.has(Biomes.ORDER[i + 1])
		var open: bool = known(i + 1)
		var col: Color = Color(C_ROUTE, 0.9 if done else (0.55 if open else 0.18))
		var d: float = a.distance_to(b)
		var dir: Vector2 = (b - a) / d
		var s: float = planet_r(i) + 4.0
		while s < d - planet_r(i + 1) - 4.0:
			draw_rect(Rect2((a + dir * s).round(), Vector2(2, 2)), col)
			s += 6.0


## Планета: пиксельный круг цвета биома, тень снизу-справа, приметы мира.
func _draw_planet(i: int, v) -> void:
	var b: String = Biomes.ORDER[i]
	var p: Vector2 = planet_pos(i)
	var r: float = planet_r(i)
	var base: Color = Biomes.COLORS.get(b, Color.WHITE)
	var seen: bool = known(i)
	if not seen:
		base = Color(0.16, 0.16, 0.24)
	elif not v.visited.has(b) and b != v.biome and not v.can_fly_to(b):
		base = base.darkened(0.35)
	draw_circle(p, r + 1.0, C_FRAME)
	draw_circle(p, r, base)
	# Приметы — только у видимых миров.
	if seen:
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 101 + i * 7
		match b:
			Biomes.MEADOW:
				for k in 4:
					var o: Vector2 = Vector2(rng.randf_range(-0.6, 0.5), rng.randf_range(-0.5, 0.5)) * r
					draw_rect(Rect2((p + o).round(), Vector2(roundf(r * 0.45), roundf(r * 0.25))), Color("#4A90E8"))
				draw_rect(Rect2((p + Vector2(-r * 0.5, -r * 0.6)).round(), Vector2(roundf(r * 0.6), 2)), Color(1, 1, 1, 0.8))
			Biomes.SNOW:
				draw_rect(Rect2((p + Vector2(-r * 0.6, -r * 0.85)).round(), Vector2(roundf(r * 1.2), roundf(r * 0.35))), Color.WHITE)
				for k in 5:
					var o2: Vector2 = Vector2(rng.randf_range(-0.6, 0.5), rng.randf_range(-0.2, 0.6)) * r
					draw_rect(Rect2((p + o2).round(), Vector2(3, 2)), Color("#9AC8E8"))
			Biomes.MUSHROOM:
				for k in 5:
					var o3: Vector2 = Vector2(rng.randf_range(-0.6, 0.5), rng.randf_range(-0.6, 0.5)) * r
					draw_rect(Rect2((p + o3).round(), Vector2(4, 3)), Color("#E0483E"))
					draw_rect(Rect2((p + o3 + Vector2(1, 0)).round(), Vector2(1, 1)), Color.WHITE)
			Biomes.CITY:
				for k in 9:
					var o4: Vector2 = Vector2(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6)) * r
					draw_rect(Rect2((p + o4).round(), Vector2(2, 2)), Color("#FFF27A") if night() else Color("#B07A3A"))
			Biomes.MOUNTAINS:
				for k in 3:
					var bx: float = p.x - r * 0.6 + float(k) * r * 0.45
					var by: float = p.y + r * 0.2
					draw_colored_polygon(PackedVector2Array([Vector2(bx, by), Vector2(bx + r * 0.22, by - r * 0.5),
							Vector2(bx + r * 0.44, by)]), Color("#5E6878"))
					draw_rect(Rect2(Vector2(bx + r * 0.2, by - r * 0.5).round(), Vector2(2, 2)), Color.WHITE)
			Biomes.BONES:
				# Костяной край: светлые косточки по охристой планете.
				for k in 4:
					var o7: Vector2 = Vector2(rng.randf_range(-0.6, 0.4), rng.randf_range(-0.5, 0.5)) * r
					draw_line((p + o7).round(), (p + o7 + Vector2(r * 0.3, r * 0.12)).round(), Color("#FFF6E0"), 2.0)
			Biomes.FOREST:
				# Ёлочный лес: тёмные ёлочки по всей планете.
				for k in 6:
					var o6: Vector2 = Vector2(rng.randf_range(-0.6, 0.5), rng.randf_range(-0.5, 0.5)) * r
					var tp: Vector2 = (p + o6).round()
					draw_colored_polygon(PackedVector2Array([tp + Vector2(-3, 3), tp + Vector2(0, -4), tp + Vector2(3, 3)]),
							Color("#1E5A3A"))
			Biomes.HELL:
				for k in 4:
					var o5: Vector2 = Vector2(rng.randf_range(-0.6, 0.3), rng.randf_range(-0.6, 0.5)) * r
					draw_line((p + o5).round(), (p + o5 + Vector2(r * 0.35, r * 0.15)).round(), Color("#FFD86E"), 1.0)
	# Тень ночной стороны и блик.
	draw_arc(p, r - 2.0, 0.1, PI * 0.6, 12, Color(0, 0, 0, 0.28), 4.0)
	draw_rect(Rect2((p + Vector2(-r * 0.55, -r * 0.55)).round(), Vector2(2, 2)), Color(1, 1, 1, 0.75))
	if not seen:
		var font: Font = ThemeDB.fallback_font
		draw_string(font, p + Vector2(-r, 6.0), "?", HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, int(r * 1.1),
				Color(0.85, 0.85, 1.0, 0.8))


## Флажок «мы здесь», кольцо цели, котолёт на маршруте, рамка выбранного мира.
func _draw_markers(v) -> void:
	var here: int = Biomes.ORDER.find(String(v.biome))
	var tgt: int = Biomes.ORDER.find(String(v.target_biome()))
	if here >= 0:
		var p: Vector2 = planet_pos(here)
		var top: Vector2 = p + Vector2(0.0, -planet_r(here) - 2.0)
		draw_line(top, top + Vector2(0, -14), C_TEXT, 2.0)
		draw_colored_polygon(PackedVector2Array([top + Vector2(1, -14), top + Vector2(11, -11), top + Vector2(1, -8)]),
				Color("#E8483A"))
	if tgt >= 0 and tgt != here:
		var tp: Vector2 = planet_pos(tgt)
		var pulse: float = 0.5 + 0.5 * sin(_t * 4.0)
		draw_arc(tp, planet_r(tgt) + 5.0 + pulse * 2.0, 0.0, TAU, 32, Color(C_ROUTE, 0.7 + 0.3 * pulse), 2.0)
		if here >= 0:
			# Котолёт летит по пунктиру от «мы здесь» к цели.
			var hp: Vector2 = planet_pos(here)
			var k: float = fmod(_t * 0.25, 1.0)
			var at: Vector2 = hp.lerp(tp, 0.15 + 0.7 * k)
			_draw_rocket(at, (tp - hp).normalized())
	var sp: Vector2 = planet_pos(sel)
	var sr: float = planet_r(sel) + 10.0
	var col: Color = Color(1, 1, 1, 0.9)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner: Vector2 = sp + Vector2(sx, sy) * sr
			draw_line(corner, corner - Vector2(sx * 6.0, 0), col, 2.0)
			draw_line(corner, corner - Vector2(0, sy * 6.0), col, 2.0)


## Маленький котолёт: рыжий бак, красный нос, огонёк из сопла.
func _draw_rocket(at: Vector2, dir: Vector2) -> void:
	var a: float = dir.angle()
	draw_set_transform(at.round(), a, Vector2.ONE)
	draw_rect(Rect2(-6, -3, 10, 6), Color("#F09A4A"))
	draw_rect(Rect2(4, -2, 3, 4), Color("#E8483A"))
	draw_rect(Rect2(-1, -1, 2, 2), Color("#8EC8F0"))
	draw_rect(Rect2(-9, -2, 3, 4), Color("#FFD86E") if fmod(_t * 8.0, 1.0) < 0.5 else Color("#FF7A2E"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Труба телескопа: латунное кольцо вокруг линзы и чернота за ним.
func _draw_tube(c: Vector2, r: float) -> void:
	draw_arc(c, r + 3.0, 0.0, TAU, 96, C_BRASS, 6.0)
	draw_arc(c, r + 0.5, PI * 1.1, PI * 1.6, 24, C_BRASS_HI, 2.0)
	draw_arc(c, r + 7.0, 0.0, TAU, 96, C_FRAME, 2.0)


func _draw_buttons(font: Font) -> void:
	var fb: int = UI.FONT["body"]
	var cr: Rect2 = close_rect()
	draw_rect(cr, Color(0.16, 0.14, 0.12))
	draw_rect(cr, C_BRASS, false, 2.0)
	draw_line(cr.position + Vector2(12, 12), cr.end - Vector2(12, 12), C_TEXT, 3.0)
	draw_line(Vector2(cr.end.x - 12, cr.position.y + 12), Vector2(cr.position.x + 12, cr.end.y - 12), C_TEXT, 3.0)
	for pair in [[prev_rect(), -1], [next_rect(), 1]]:
		var rr: Rect2 = pair[0]
		var d: int = pair[1]
		draw_rect(rr, Color(0.14, 0.13, 0.18))
		draw_rect(rr, C_BRASS, false, 2.0)
		var m: Vector2 = rr.get_center()
		draw_colored_polygon(PackedVector2Array([m + Vector2(9.0 * d, 0), m + Vector2(-7.0 * d, -12), m + Vector2(-7.0 * d, 12)]),
				C_TEXT)
	if _fly_shown():
		var fr: Rect2 = fly_rect()
		draw_rect(fr, C_BTN)
		draw_rect(fr, Color(1, 1, 1, 0.5), false, 2.0)
		draw_string(font, fr.position + Vector2(0, 30), tr("ЛЕТИМ ТУДА!"), HORIZONTAL_ALIGNMENT_CENTER, fr.size.x, fb + 2,
				Color.WHITE)


## Низ: имя мира, что там, открыт ли, груз; Звёздочка подсказывает.
func _draw_info(font: Font, v) -> void:
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	var ft: int = UI.FONT["title"]
	var b: String = Biomes.ORDER[sel]
	var seen: bool = known(sel)
	var lay: Dictionary = _lay()
	var title: String = tr(Biomes.name_of(b)) if seen else tr("Далёкий мир")
	draw_string(font, Vector2(0, float(lay["title"]) + ft), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, ft,
			Biomes.COLORS.get(b, C_TEXT) if seen else C_DIM)
	draw_string(font, Vector2(24, float(lay["status"]) + fb), status_line(b) if v != null else "",
			HORIZONTAL_ALIGNMENT_CENTER, size.x - 48.0, fb, C_TEXT)
	var cargo: String = cargo_line(b)
	if cargo != "":
		draw_string(font, Vector2(24, float(lay["cargo"]) + fs), cargo, HORIZONTAL_ALIGNMENT_CENTER, size.x - 48.0,
				fs, C_DIM)
	# Звёздочка в углу и её реплика (в кабине котолёта — бортовой компьютер).
	var say: String = plate_line()
	var rare: bool = note == "" and say == city_rare_line() and say != ""
	var plate: Rect2 = lay["plate"]
	draw_rect(plate, Color(0.1, 0.09, 0.14, 0.92))
	draw_rect(plate, C_BRASS, false, 1.0)
	if cabin:
		_draw_console(plate.position + Vector2(30, 46))
	else:
		_draw_stargazer(plate.position + Vector2(30, 52))
	draw_string(font, plate.position + Vector2(64, 24), tr("Бортовой компьютер:") if cabin else tr("Звёздочка:"),
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_BRASS_HI)
	draw_string(font, plate.position + Vector2(64, 46), say, HORIZONTAL_ALIGNMENT_LEFT, plate.size.x - 76.0, fs,
			C_WARN if note != "" else (CityShop.RARE_COLOR if rare else C_TEXT))
	var keys: String = tr("Тап по планете или ◀ ▶ — смотреть миры   × — закрыть") if UI.touch_on \
			else (tr("◀ ▶ — смотреть миры   A — летим туда   B — закрыть") if GamePad.active
			else HUD.device_words(tr("A/D или ◀ ▶ — смотреть миры   Пробел — летим туда   E — закрыть")))
	draw_string(font, Vector2(0, float(lay["keys"]) + fs), keys, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, C_DIM)


## Что с миром: мы здесь, были, открыт, закрыт (почему).
func status_line(b: String) -> String:
	var v = Game.voyage
	if v == null:
		return ""
	var blurb: String = tr(String(Biomes.BLURBS.get(b, "")))
	if b == v.biome:
		return tr("Мы здесь — %s") % blurb
	if not known(Biomes.ORDER.find(b)):
		return tr("Его ещё не разглядеть — сначала открой ближние миры")
	if v.visited.has(b):
		return tr("Уже были: %s. Обратно — за четверть груза") % blurb
	if v.can_fly_to(b):
		return tr("Открыт! Там %s") % blurb
	return tr("Там %s. Закрыт: %s") % [blurb, Tr.shown(v.locked_reason(b))]


## Груз для полёта в мир b (если туда можно): «брёвна 30, камень 80…».
func cargo_line(b: String) -> String:
	var v = Game.voyage
	if v == null or not v.can_fly_to(b):
		return ""
	# Цель котолёта — сколько уже на складе (как на доске): «брёвна 12/30…».
	if b == v.target_biome() and not v.cargo_need.is_empty() and v.board_cell.x >= 0:
		return tr("Груз на складе: ") + v.cargo_text()
	var need: Dictionary = Biomes.cargo(b, v.visited.has(b), String(v.biome))
	var parts: PackedStringArray = PackedStringArray()
	for id in need:
		parts.append("%s %d" % [Tr.lower(Tr.s(DB.item_name(int(id)))), int(need[id])])
	return tr("Груз для котолёта: ") + ", ".join(parts)


## Строка на плашке внизу: свежая реплика (note); у планеты Города — редкость в его лавках
## (city_rare_line); иначе — Звёздочка или бортовой компьютер.
func plate_line() -> String:
	if note != "":
		return note
	var rare: String = city_rare_line()
	if rare != "":
		return rare
	return cabin_line() if cabin else stargazer_line()


## Редкость в лавках Города (CityShop.rare_line, ADR-020 § 6): когда, что и в какой лавке — пока
## разглядываем планету Города и она видна (были или она следующая по цепочке). Смена у краёв
## одна, поэтому это повод прилететь в Город из другого края. В созвездии и на сервере одного
## края котолёт в Город не летает — строки нет; в кабине, когда курс уже на Город, компьютер
## говорит о старте. "" — нет строки.
func city_rare_line() -> String:
	var v = Game.voyage
	if v == null or Biomes.ORDER[sel] != Biomes.CITY or not known(sel):
		return ""
	if bool(v.links_mode()) or bool(v.planet_locked()) or (cabin and v.target_biome() == Biomes.CITY):
		return ""
	return CityShop.rare_line(Game.day_number)


## Подсказка звездочёта: что делать дальше по пути котолёта.
func stargazer_line() -> String:
	var v = Game.voyage
	if v == null:
		return tr("Смотри, какие звёзды!")
	var b: String = Biomes.ORDER[sel]
	if not night() and (wish_run != Game.fish_run or wish_day != Game.day_number):
		return tr("Днём видно только миры. Приходи ночью — может, упадёт звезда и сбудется желание!")
	if bool(v.links_mode()):
		# Созвездие: в телескоп видны края Мурры, а котолёт отсюда летает в миры соседей.
		return tr("Отсюда котолёт летает в соседние миры: %s. Куда — выбирают стрелками на доске склада у котолёта.") % v.links_text()
	if v.board_cell.x < 0 and bool(v.planet_locked()):
		return tr("Этот сервер живёт в одном краю. Котолёт облетит планету, если собрать груз: поставь доску склада и сундуки рядом!")
	if v.board_cell.x < 0:
		return tr("Котолёт долетит до «%s», если собрать груз. Поставь доску склада и сундуки рядом!") % \
				tr(Biomes.name_of(v.target_biome() if v.target_biome() != "" else b))
	if v.is_loaded():
		return tr("Груз в трюме! Заправь котолёт у Радужного ядра — и все на борт.")
	if bool(v.cargo_ready):
		return tr("Груз собран! Беги к доске склада — строй котолёт!")
	if not bool(v.planet_locked()) and not v.can_fly_to(Biomes.next_of(v._frontier())) and Biomes.next_of(v._frontier()) != "":
		return tr("Новый мир откроется, когда поможешь котикам: заданий %d из %d.") % [mini(int(v.village_done),
				Biomes.TASKS_TO_OPEN), Biomes.TASKS_TO_OPEN]
	return tr("Носи груз на склад. Собранное видно на доске склада — и здесь, в телескопе!")


## Бортовой компьютер котолёта: куда летим и что держит старт (Voyage.launch_block).
func cabin_line() -> String:
	var v = Game.voyage
	if v == null:
		return tr("Бип! Выбери мир.")
	var tb: String = String(v.target_biome())
	if tb == "":
		return tr("Бип! Лететь пока некуда: %s") % Tr.shown(v.locked_reason(Biomes.next_of(v.biome)))
	var why: String = Tr.shown(String(v.launch_block()))
	if bool(v.planet_locked()):
		return tr("Курс — вокруг «%s»! %s") % [tr(Biomes.name_of(tb)), why if why != "" else tr("Кто на борту — летит. Красная кнопка!")]
	if why == "":
		return tr("Курс на «%s»! Все на борт — и красная кнопка.") % tr(v.dest_name(tb))
	return tr("Курс на «%s». %s") % [tr(v.dest_name(tb)), why]


## Экран бортового компьютера: рамка, зелёные строки, мигающая лампочка.
func _draw_console(c: Vector2) -> void:
	var r: Rect2 = Rect2(c + Vector2(-18, -16), Vector2(36, 28))
	draw_rect(r.grow(2.0), C_FRAME)
	draw_rect(r, Color("#1E2A3A"))
	for k in 3:
		var w: float = [24.0, 16.0, 20.0][k]
		draw_rect(Rect2(r.position + Vector2(5, 6 + k * 7), Vector2(w, 3)), Color(0.45, 0.95, 0.6))
	if int(_t * 2.0) % 2 == 0:
		draw_rect(Rect2(r.end + Vector2(-8, -8), Vector2(4, 4)), Color("#E8483A"))


## Звёздочка: голова и плечи (тот же рисунок, что у жителя), уменьшенная.
func _draw_stargazer(feet: Vector2) -> void:
	var look: int = Village.npc_look(STARGAZER)
	var lay: Dictionary = Avatar.layout(look, 1, 0.0, _t, 0.0, false, false)
	draw_set_transform(feet + Vector2(0, -22), 0.0, Vector2(1.6, 1.6))
	Avatar.draw(self, lay, look, {"breath": _t})
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

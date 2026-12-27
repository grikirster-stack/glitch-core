class_name RocketCabin
extends HouseInterior
## Кабина котолёта (docs/rocket.md): своя карта, как внутри домика, — 4 кресла,
## иллюминаторы со звёздами, карта биомов и большая красная кнопка.
##
##   * кресло — «пристегнулся», сколько на борту и кого ждём;
##   * карта Мурры — куда летим: E открывает вид телескопа (TelescopeView) в режиме
##     бортового компьютера — миры, маршрут, груз и «Летим туда!»;
##   * красная кнопка — старт: когда на борту все живые герои, отсчёт 10 с
##     (ещё раз — стоп). Вышел из кабины во время отсчёта — отсчёт отменён;
##   * ящик «Трюм» у дверцы — груз в соседний мир созвездия (WorldHold, ADR-009 § 7): E с
##     вещью в лапе — положить стопку, с пустой лапой — забрать всё. Есть только там, где котолёт
##     летает в соседние миры (Voyage.hold_on).
## Ходьба, стены и дверь — от HouseInterior (move_body, door_near, item_near).

const METAL: Color = Color("#E9E2D0")
const METAL_D: Color = Color("#B8B0A0")
const METAL_DD: Color = Color("#7E7668")
const SEAT: Color = Color("#E8483A")
const SCREEN: Color = Color("#1E2A3A")
const HAZARD_Y: Color = Color("#F2C230")

# i18n: таблица
# TRANSLATORS: что сделать у вещи в кабине котолёта, после «[E] — »
const CABIN_ACTIONS: Dictionary = {
	"seat": "сесть в кресло",
	"starmap": "выбрать, куда летим",
	"button": "НАЖАТЬ КРАСНУЮ КНОПКУ",
	"gauge": "посмотреть бак и крепость",
}

var rocket: Rocket = null


func build_cabin(r: Rocket) -> void:
	rocket = r
	house = null
	_rng.seed = 7
	floors = 1
	cols = 12
	rows = 1 + STOREY
	grid.resize(cols * rows)
	grid.fill(Cell.AIR)
	for rr in rows:
		_put(0, rr, Cell.WALL)
		_put(cols - 1, rr, Cell.WALL)
	for c in cols:
		_put(c, 0, Cell.WALL)
		_put(c, rows - 1, Cell.WALL)
	door_c = 2
	ladder_c = -1
	store = Vector2i(-1, -1)
	host_c = 5
	position = Vector2(-(float(door_c) + 0.5) * C, 0.0)
	items.clear()
	for c in [4, 5, 6, 7]:
		items.append({"kind": "seat", "c": c, "w": 1, "f": 0, "done": false})
	items.append({"kind": "starmap", "c": 8, "w": 1, "f": 0, "done": false})
	items.append({"kind": "gauge", "c": 9, "w": 1, "f": 0, "done": false})
	items.append({"kind": "button", "c": 10, "w": 1, "f": 0, "done": false})
	# Трюм — слева от дверцы: в углу кабины он не мешает ни креслам, ни выходу.
	items.append({"kind": "hold", "c": 1, "w": 1, "f": 0, "done": false})
	windows.clear()
	for c in [4, 6]:
		windows.append(Rect2(float(c) * C + 6.0, floor_y(0) - float(ROOM) * C + 12.0, 20.0, 20.0))
	_tex = null


func secret_key() -> String:
	return ""


## Ящик «Трюм» есть только там, где котолёт летает в соседние миры: в остальных мирах угол у
## дверцы пуст — ни подсказки, ни E.
func item_near(gpos: Vector2) -> Dictionary:
	var it: Dictionary = super(gpos)
	if not it.is_empty() and String(it["kind"]) == "hold" and not _hold_on():
		return {}
	return it


func _hold_on() -> bool:
	return Game.voyage != null and bool(Game.voyage.hold_on())


func hint_at(gpos: Vector2, _host: Vector2 = Vector2.INF) -> String:
	if door_first(gpos):
		var v = Game.voyage
		if v != null and float(v.countdown) >= 0.0:
			return tr("[E] — выскочить (отсчёт остановится)")
		return tr("[E] — выйти из котолёта")
	var it: Dictionary = item_near(gpos)
	if it.is_empty():
		return ""
	var k: String = String(it["kind"])
	var v2 = Game.voyage
	if k == "hold" and v2 != null:
		return String(v2.hold_hint(Game.player))
	if k == "button" and v2 != null:
		if float(v2.countdown) >= 0.0:
			return tr("[E] — стоп! Отсчёт: %d") % int(ceil(float(v2.countdown)))
		var why: String = v2.launch_block()
		if why != "":
			return Tr.shown(why)   # ключ или Tr.pack (Voyage.launch_block)
		if bool(v2.planet_locked()):
			return tr("[E] — красная кнопка: облёт планеты!")
		return tr("[E] — красная кнопка: летим в «%s»!") % tr(v2.dest_name(v2.target_biome()))
	if k == "starmap" and v2 != null:
		var tb: String = String(v2.target_biome())
		if bool(v2.links_mode()):
			# Созвездие: миров на карте столько, сколько соседей, — E листает их по кругу.
			return tr("[E] — другой мир (сейчас — «%s»)") % tr(v2.dest_name(tb)) if (v2.links as Array).size() > 1 \
					else tr("Курс — мир «%s». Других рейсов отсюда нет") % tr(v2.dest_name(tb))
		if tb == "":
			return tr("[E] — карта Мурры: куда летим")
		return tr("[E] — карта Мурры: куда летим (сейчас — «%s»)") % tr(Biomes.name_of(tb))
	return "[E] — %s" % tr(String(CABIN_ACTIONS.get(k, "посмотреть")))   # i18n: таблица


func interact(it: Dictionary, p) -> String:
	var v = Game.voyage
	if v == null:
		return ""
	match String(it["kind"]):
		"seat":
			_fx.append(["sparkle", item_pos(it) - global_position + Vector2(0.0, -12.0), 0.8])
			if int(v.aboard_n) < int(v.alive_n):
				return tr("Ремни пристёгнуты! На борту %d из %d — ждём: %s.") % [int(v.aboard_n), int(v.alive_n),
						String(v.waiting_shown())]
			return tr("Ремни пристёгнуты! Все на борту — жми красную кнопку!")
		"starmap":
			# Карта — тот же вид, что в телескопе звездочёта: Мурра с краями, маршрут, груз,
			# «Летим туда!» (Voyage.pick_target). Звёздочки тут нет — говорит котолёт.
			_fx.append(["beep", item_pos(it) - global_position + Vector2(0.0, -30.0), 1.0])
			if bool(v.links_mode()):
				# Созвездие: телескоп показывает биомы Мурры, а летим в миры соседей — их тут
				# листает сама карта (как стрелки доски склада).
				if (v.links as Array).size() < 2:
					return tr("Курс — мир «%s». Других рейсов отсюда нет.") % tr(v.dest_name(v.target_biome()))
				var nxt: String = String(v.cycle_target(1))
				var said: String = String(v.pick_target(p, nxt))
				return said if said != "" else tr("Курс — мир «%s»!") % tr(v.dest_name(nxt))
			UI.open_telescope(p, true)
			return ""
		"button":
			_fx.append(["beep", item_pos(it) - global_position + Vector2(0.0, -20.0), 0.6])
			return v.request_launch(p)
		"hold":
			_fx.append(["sparkle", item_pos(it) - global_position + Vector2(0.0, -14.0), 0.8])
			return v.hold_use(p)
		"gauge":
			var hold: String = tr("груз для «%s»") % tr(v.dest_name(v.loaded_for)) if v.loaded_for != "" else tr("пусто")
			return tr("Бак: %d%%. Трюм: %s. Крепость: %d — %s.") % [int(float(v.fuel) * 100.0), hold, int(v.fort),
					tr(Voyage.level_name(int(v.fort_level)))]
	return ""


func _draw() -> void:
	if rocket == null or not PixelCanvas.can_draw():
		return
	draw_rect(Rect2(-2400.0, -1800.0, 4800.0 + float(cols) * C, 3600.0), BACKDROP)
	if _tex == null:
		_bake()
	draw_texture(_tex, _tex_at)
	cv = PixelCanvas.live(self)
	_draw_live()


func _bake() -> void:
	cv = PixelCanvas.baked(Rect2(-4.0, -float(rows - 1) * C - 4.0, float(cols) * C + 8.0, float(rows) * C + 8.0))
	var y0: float = floor_y(0) - float(ROOM) * C
	# Стенки кабины — светлая эмаль с заклёпками и полосой.
	cv.draw_rect(Rect2(C, y0, float(cols - 2) * C, float(ROOM) * C), METAL)
	cv.draw_rect(Rect2(C, y0 + float(ROOM) * C * 0.55, float(cols - 2) * C, 3.0), Rocket.BODY)
	var x: float = C + 6.0
	while x < float(cols - 1) * C - 4.0:
		cv.draw_rect(Rect2(x, y0 + 4.0, 1.0, 1.0), METAL_DD)
		cv.draw_rect(Rect2(x, floor_y(0) - 8.0, 1.0, 1.0), METAL_DD)
		x += 12.0
	# Корпус вокруг — рыжий бак, пол — решётка.
	for r in rows:
		for c in cols:
			if cell(c, r) != Cell.WALL:
				continue
			var cp: Vector2 = Vector2(float(c) * C, float(r - (rows - 1)) * C)
			if r == rows - 1 and c != 0 and c != cols - 1:
				cv.draw_rect(Rect2(cp, Vector2(C, C)), METAL_DD)
				cv.draw_rect(Rect2(cp.x, cp.y, C, 2.0), METAL_D)
				cv.draw_rect(Rect2(cp.x + 4.0, cp.y + 4.0, 8.0, 1.0), METAL_D)
			else:
				cv.draw_rect(Rect2(cp, Vector2(C, C)), Rocket.BODY_D)
				cv.draw_rect(Rect2(cp.x + 7.0, cp.y + 7.0, 2.0, 2.0), Rocket.RIVET)
	cv.draw_rect(Rect2(C - 1.0, y0 - 1.0, float(cols - 2) * C + 2.0, float(ROOM) * C + 2.0), OUT, false, 2.0)
	# Дверца.
	var dx: float = float(door_c) * C - 3.0
	var fy: float = floor_y(0)
	cv.draw_rect(Rect2(dx - 2.0, fy - 46.0, 26.0, 46.0), OUT)
	cv.draw_rect(Rect2(dx, fy - 44.0, 22.0, 44.0), Rocket.DOOR)
	cv.draw_rect(Rect2(dx + 16.0, fy - 24.0, 3.0, 3.0), Rocket.STRIPE)
	cv.draw_rect(Rect2(dx + 3.0, fy - 40.0, 16.0, 2.0), Rocket.BODY_HI)
	for it in items:
		_cabin_item(it)
	_tex = cv.texture()
	_tex_at = cv.top_left()


func _cabin_item(it: Dictionary) -> void:
	var b: Vector2 = Vector2(float(it["c"]) * C, floor_y(int(it["f"])))
	match String(it["kind"]):
		"seat":
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 26.0, 5.0, 26.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 25.0, 3.0, 24.0), SEAT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 12.0, 13.0, 5.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 11.0, 11.0, 3.0), SEAT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 11.0, 11.0, 1.0), SEAT.lightened(0.3))
			cv.draw_rect(Rect2(b.x + 7.0, b.y - 7.0, 2.0, 7.0), METAL_DD)
		"starmap":
			cv.draw_rect(Rect2(b.x - 4.0, b.y - 50.0, 24.0, 24.0), OUT)
			cv.draw_rect(Rect2(b.x - 3.0, b.y - 49.0, 22.0, 22.0), SCREEN)
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 26.0, 6.0, 26.0), METAL_DD)
		"gauge":
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 50.0, 10.0, 34.0), OUT)
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 49.0, 8.0, 32.0), SCREEN)
		"button":
			cv.draw_rect(Rect2(b.x - 1.0, b.y - 14.0, 18.0, 14.0), OUT)
			cv.draw_rect(Rect2(b.x, b.y - 13.0, 16.0, 13.0), METAL_D)
			for k in 4:
				cv.draw_rect(Rect2(b.x + float(k) * 4.0, b.y - 13.0, 2.0, 2.0), HAZARD_Y)


func _draw_live() -> void:
	var v = Game.voyage
	# Иллюминаторы: звёзды летят, пока отсчёт и полёт; иначе небо снаружи.
	var moving: bool = v != null and (float(v.countdown) >= 0.0 or float(v.flight) >= 0.0)
	for wr in windows:
		var r: Rect2 = wr
		var c: Vector2 = r.get_center()
		cv.draw_circle(c, r.size.x * 0.5 + 2.0, OUT)
		cv.draw_circle(c, r.size.x * 0.5, Color("#14183A") if moving or Game.is_night() else Color("#9ED8F0"))
		if moving or Game.is_night():
			for i in 4:
				var sy: float = fmod(float(i) * 7.0 + _t * (60.0 if moving else 2.0), r.size.y) - r.size.y * 0.5
				cv.draw_rect(Rect2((c + Vector2(float(i * 5 - 8), sy)).round(), Vector2(1.0, 1.0 + (2.0 if moving else 0.0))), Color("#FFE7A0"))
	for it in items:
		var b: Vector2 = Vector2(float(it["c"]) * C, floor_y(int(it["f"])))
		match String(it["kind"]):
			"starmap":
				_draw_map(Rect2(b.x - 3.0, b.y - 49.0, 22.0, 22.0), v)
			"gauge":
				if v != null:
					var h: float = roundf(30.0 * clampf(float(v.fuel), 0.0, 1.0))
					var fc: Color = Color("#7ED957") if float(v.fuel) >= 1.0 else (Color("#F2C230") if bool(v.fueling) else Color("#E8483A"))
					cv.draw_rect(Rect2(b.x + 5.0, b.y - 18.0 - h, 6.0, h), fc)
			"button":
				var ready: bool = v != null and int(v.aboard_n) >= int(v.alive_n)
				var glow: bool = ready and fmod(_t, 0.9) < 0.45
				var col: Color = Rocket.NOSE.lightened(0.35) if glow else Rocket.NOSE
				cv.draw_rect(Rect2(b.x + 2.0, b.y - 20.0, 12.0, 7.0), OUT)
				cv.draw_rect(Rect2(b.x + 3.0, b.y - 19.0, 10.0, 6.0), col)
				cv.draw_rect(Rect2(b.x + 4.0, b.y - 19.0, 4.0, 1.0), Color(1, 1, 1, 0.6))
				if v != null and float(v.countdown) >= 0.0:
					var s: String = str(int(ceil(float(v.countdown))))
					cv.draw_rect(Rect2(b.x - 2.0, b.y - 40.0, 20.0, 14.0), SCREEN)
					_digits(s, Vector2(b.x + 8.0, b.y - 37.0))
	if _hold_on():
		_draw_hold(v)
	for f in _fx:
		var at: Vector2 = f[1]
		var k: float = float(f[2])
		match String(f[0]):
			"sparkle":
				for i in 6:
					var a2: float = float(i) * TAU / 6.0
					var d2: float = (0.8 - k) * 18.0
					cv.draw_rect(Rect2((at + Vector2(cos(a2), sin(a2)) * d2).round(), Vector2(2.0, 2.0)), Color("#FFE7A0"))
			"beep":
				cv.draw_rect(Rect2((at + Vector2(0.0, -(1.0 - k) * 16.0)).round(), Vector2(3.0, 3.0)), Color("#FFF200"))


## Ящик «Трюм» у дверцы: деревянный короб с жёлтой полосой; над ним на стене — табло со значками
## того, что лежит в своём отсеке (у клиента — из кадра ROCKET): герой у ящика его не заслоняет.
func _draw_hold(v) -> void:
	var it: Dictionary = {}
	for e in items:
		if String(e["kind"]) == "hold":
			it = e
	if it.is_empty():
		return
	var b: Vector2 = Vector2(float(it["c"]) * C, floor_y(int(it["f"])))
	cv.draw_rect(Rect2(b.x + 1.0, b.y - 14.0, 14.0, 14.0), OUT)
	cv.draw_rect(Rect2(b.x + 2.0, b.y - 13.0, 12.0, 12.0), WOOD)
	cv.draw_rect(Rect2(b.x + 2.0, b.y - 9.0, 12.0, 2.0), HAZARD_Y)
	cv.draw_rect(Rect2(b.x + 2.0, b.y - 13.0, 12.0, 1.0), WOOD.lightened(0.25))
	# Табло над ящиком: тёмный экран, значки — два ряда по два. Значки — текстурами прямо на
	# кабине: холст PixelCanvas текстур не рисует.
	cv.draw_rect(Rect2(b.x - 1.0, b.y - 53.0, 18.0, 20.0), OUT)
	cv.draw_rect(Rect2(b.x, b.y - 52.0, 16.0, 18.0), SCREEN)
	var have: Array = v.hold.of(Game.player) if Game.player != null else []
	if have.is_empty():
		cv.draw_rect(Rect2(b.x + 5.0, b.y - 46.0, 6.0, 6.0), METAL_DD, false, 1.0)
	for i in mini(have.size(), 4):
		var tex: Texture2D = DB.item_texture(int(have[i][0]))
		if tex != null:
			draw_texture_rect(tex, Rect2(b.x + float(i % 2) * 8.0, b.y - 51.0 + float(i / 2) * 8.0, 8.0, 8.0), false)


## Карта на экране: та же Мурра, что в телескопе (MurraGlobe), — один шар, края точками по кольцу. Свой
## край — с жёлтой чёрточкой, цель мигает.
func _draw_map(r: Rect2, v) -> void:
	if v == null:
		return
	if bool(v.links_mode()):
		# Созвездие: точка на мир соседа в цвете его биома, цель мигает, спящий мир — серый.
		var worlds: Array = v.links
		for i in mini(worlds.size(), 6):
			var w: Dictionary = worlds[i]
			var wp: Vector2 = Vector2(r.position.x + 3.0 + float(i % 3) * 7.0, r.position.y + 5.0 + float(i / 3) * 10.0)
			var wc: Color = Biomes.COLORS.get(String(w.get("biome", "")), Color.WHITE) if String(w.get("why", "")) == "" \
					else Color(0.3, 0.32, 0.38)
			if Voyage.LINK + String(w.get("id", "")) == String(v.target_biome()) and fmod(_t, 0.8) < 0.4:
				wc = Color.WHITE
			cv.draw_rect(Rect2(wp, Vector2(4.0, 4.0)), wc)
		return
	var c: Vector2 = r.get_center().floor()
	var big: float = floorf(minf(r.size.x, r.size.y) * 0.5) - 1.0
	cv.draw_circle(c, big, MurraGlobe.FUR[0])
	cv.draw_circle(c - Vector2(1.0, 1.0), big - 1.0, MurraGlobe.FUR[1])
	for i in Biomes.ORDER.size():
		var b: String = Biomes.ORDER[i]
		var px: Vector2 = (c + MurraGlobe.land_at(i).normalized() * (big - 3.5)).round() - Vector2(1.5, 1.5)
		var open: bool = v.can_fly_to(b) or b == v.biome
		var col: Color = Biomes.COLORS[b] if open else Color(0.3, 0.32, 0.38)
		if b == v.target_biome() and fmod(_t, 0.8) < 0.4:
			col = Color.WHITE
		cv.draw_rect(Rect2(px, Vector2(3.0, 3.0)), col)
		if b == v.biome:
			cv.draw_rect(Rect2(px + Vector2(0.0, -2.0), Vector2(3.0, 1.0)), Color("#FFD84A"))


## Цифры отсчёта 3×5 пикселей по центру at.
func _digits(s: String, at: Vector2) -> void:
	const F: Dictionary = {
		"0": [7, 5, 5, 5, 7], "1": [2, 6, 2, 2, 7], "2": [7, 1, 7, 4, 7], "3": [7, 1, 7, 1, 7],
		"4": [5, 5, 7, 1, 1], "5": [7, 4, 7, 1, 7], "6": [7, 4, 7, 5, 7], "7": [7, 1, 2, 2, 2],
		"8": [7, 5, 7, 5, 7], "9": [7, 5, 7, 1, 7],
	}
	var x: float = at.x - float(s.length()) * 4.0 * 0.5
	for ch in s:
		var rows_d: Array = F.get(ch, [0, 0, 0, 0, 0])
		for yy in 5:
			for xx in 3:
				if (int(rows_d[yy]) >> (2 - xx)) & 1:
					cv.draw_rect(Rect2(x + float(xx) * 1.0 * 2.0 * 0.5 + float(xx), at.y + float(yy) * 2.0, 2.0, 2.0), HAZARD_Y)
		x += 8.0

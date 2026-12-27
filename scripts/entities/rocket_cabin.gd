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

const Art = preload("res://scripts/core/rocket_art.gd")
const METAL_DD: Color = Color("#7E7668")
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
	for x in [78, 110]:
		windows.append(Rect2(x - 11, -54, 22, 22))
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
	cv = PixelCanvas.live(self)
	var v = Game.voyage
	var left := float(v.countdown) if v != null else -1.0
	var moving := left >= 0.0 or (v != null and float(v.flight) >= 0.0)
	var night := Game.is_night()
	var clock := 0.0 if GlitchFx.calm else _t
	# Рамки и блики лежат поверх неба. Круглый вырез в обшивке обрезает облака и звёзды.
	for wr: Rect2 in windows:
		_view(wr, moving, night, clock)
	draw_texture(Art.cabin(), Vector2(0, -80))
	_lights(left, moving)
	_draw_dials(v, clock)


func _view(r: Rect2, moving: bool, night: bool, clock: float) -> void:
	var c := r.get_center()
	if moving or night:
		cv.draw_rect(r, Color("#16204A"))
		cv.draw_rect(Rect2(c.x - 11, c.y + 3, 22, 8), Color("#32477C"))
		for i in 5:
			var y := floorf(fmod(float(i * 7) + c.x + clock * (38.0 if moving else 1.0), 19.0)) - 10.0
			cv.draw_rect(Rect2(c.x - 8 + i * 4, c.y + y, 1, 3 if moving else 1), Color("#FFE7A0"))
	else:
		cv.draw_rect(r, Color("#529ED4"))
		cv.draw_rect(Rect2(c.x - 11, c.y - 5, 22, 16), Color("#86D7F3"))
		var cloud := c.x + floorf(sin(clock * 0.45 + c.x) * 5.0)
		cv.draw_rect(Rect2(cloud - 5, c.y, 10, 2), Color("#E9FCFF"))
		cv.draw_rect(Rect2(cloud - 2, c.y - 2, 4, 2), Color("#E9FCFF"))
		cv.draw_rect(Rect2(c.x - 11, c.y + 5, 22, 6), Color("#529ED4"))
		cv.draw_rect(Rect2(c.x - 3, c.y + 7, 14, 4), Color("#3973A7"))


## Над люком горит зелёный, затем янтарный. Десять ламп на потолке
## зажигаются по секундам штатного отсчёта и гаснут при отмене.
func _lights(left: float, moving: bool) -> void:
	cv.draw_rect(Rect2(36, -52, 8, 2), HAZARD_Y if moving else Color("#86ED99"))
	if moving:
		for i in clampi(11 - ceili(left), 0, 10):
			cv.draw_rect(Rect2(67 + 6 * i, -71, 4, 2), Color("#FFE794"))


func _draw_dials(v, clock: float) -> void:
	for it in items:
		var b: Vector2 = Vector2(float(it["c"]) * C, floor_y(int(it["f"])))
		match String(it["kind"]):
			"starmap":
				_draw_map(Rect2(b.x - 3.0, b.y - 49.0, 22.0, 22.0), v, clock)
			"gauge":
				if v != null:
					var h: float = roundf(30.0 * clampf(float(v.fuel), 0.0, 1.0))
					var fc: Color = Color("#7ED957") if float(v.fuel) >= 1.0 else (Color("#F2C230") if bool(v.fueling) else Color("#E8483A"))
					cv.draw_rect(Rect2(b.x + 5.0, b.y - 18.0 - h, 6.0, h), fc)
			"button":
				var ready: bool = v != null and int(v.aboard_n) >= int(v.alive_n)
				var glow := ready and fmod(clock, 1.8) < 0.9
				var col: Color = Rocket.NOSE.lightened(0.25) if glow else Rocket.NOSE
				cv.draw_rect(Rect2(b.x + 2, -28, 12, 4), col)
				cv.draw_rect(Rect2(b.x + 4, -28, 5, 1), Color("#FFF2D6"))
				if v != null and float(v.countdown) >= 0.0:
					_digits(str(ceili(float(v.countdown))), Vector2(b.x + 8, -51))
				else:
					# Бортовой кот моргает, а при старте уступает табло цифрам.
					var blink := fmod(clock, 4.0) > 3.8
					for x in [b.x + 3, b.x + 11]:
						cv.draw_rect(Rect2(x, -46 if blink else -49, 2, 1 if blink else 4), Color("#8CFFDA"))
					cv.draw_rect(Rect2(b.x + 7, -45, 2, 2), Color("#FFAEC9"))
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
func _draw_map(r: Rect2, v, clock: float) -> void:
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
			if Voyage.LINK + String(w.get("id", "")) == String(v.target_biome()) and fmod(clock, 0.8) < 0.4:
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
		if b == v.target_biome() and fmod(clock, 0.8) < 0.4:
			col = Color.WHITE
		cv.draw_rect(Rect2(px, Vector2(3.0, 3.0)), col)
		if b == v.biome:
			cv.draw_rect(Rect2(px + Vector2(0.0, -2.0), Vector2(3.0, 1.0)), Color("#FFD84A"))


## Цифры на экране над кнопкой. И «10», и «1» помещаются ровно по центру.
func _digits(s: String, at: Vector2) -> void:
	var x := at.x - PixelCanvas.glyphs_width(s, 2.0) * 0.5
	for ch in s:
		var bits: Array = PixelCanvas.GLYPHS[ch]
		for y in 5:
			for dx in 3:
				if int(bits[y]) & (4 >> dx):
					cv.draw_rect(Rect2(x + dx * 2, at.y + y * 2, 2, 2), HAZARD_Y)
		x += 8.0

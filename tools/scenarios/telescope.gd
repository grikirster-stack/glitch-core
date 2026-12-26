extends ScenarioBase
## Телескоп звездочёта (хотелка детей: «посмотреть на звёзды — вплести в историю про
## котолёт»). Только шов ввода у героя; окно — через его клавиши и клики, как у человека.
##  * в обсерватории Звёздочки E у телескопа — круглый вид в небо, мир под паузой ввода;
##  * в линзе — одна Мурра (MurraGlobe): восемь краёв на ней, тап по краю выбирает его;
##  * смотрим сначала на край, куда собираем груз; A/D листают края, котик стоит;
##  * дальние края — тёмные, с «?», пока не открыты ближние;
##  * «Летим туда!» выбирает цель котолёта (Voyage.pick_target), закрытый мир — «нельзя»;
##  * ночью падает звезда — желание (одно за ночь); днём Звёздочка зовёт прийти ночью;
##  * E закрывает, и то же нажатие не открывает снова;
##  * письма Первой семёрки меняют рисунок (ADR-039): с Гор — Мурра дышит, из Адского края — огонёк, из
##    Костяного — ушки и хвост; об этом говорят один раз — Звёздочка или бортовой компьютер;
##  * раскладка — на мониторе, на телефоне лёжа (с вырезом) и стоя, на шести языках: всё в экране,
##    слова целиком, «Летим туда!» не под плашкой.

const STARGAZER: int = 4


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var v = Game.voyage
	var h: VillageHouse = World.house_of(STARGAZER)
	ok("у Звёздочки есть обсерватория", h != null and v != null)
	if h == null or v == null:
		finish()
		return
	v.reset_world()
	v.visited = PackedStringArray([Biomes.MEADOW])
	v.target = ""
	v._recount()
	Game.time_of_day = 0.3
	player.call("_enter_house", h)
	await wait(0.3)
	var it: HouseInterior = h.interior
	var tel: Dictionary = {}
	for x in it.items:
		if String(x["kind"]) == "telescope":
			tel = x
	ok("в обсерватории стоит телескоп", not tel.is_empty())
	if tel.is_empty():
		player.call("_leave_house")
		finish()
		return
	player.global_position = it.item_pos(tel)
	player.vel = Vector2.ZERO
	await wait(0.3)
	ok("у телескопа подсказка — куда летит котолёт", UI.hud.hint_text.contains("телескоп"), "«%s»" % UI.hud.hint_text)
	await _tap(KEY_E)
	var view: TelescopeView = UI.telescope
	ok("E у телескопа — вид в небо открыт и забирает ввод", view.visible and UI.blocking())
	ok("смотрим на край, куда собираем груз (%s)" % Biomes.name_of(v.target_biome()),
			Biomes.ORDER[view.sel] == v.target_biome(), Biomes.ORDER[view.sel])
	_one_murra(view)
	view.sel = Biomes.ORDER.find(v.target_biome())
	# A/D листают края, котик не уходит.
	var x0: float = player.global_position.x
	hold(KEY_D)
	view.key(KEY_D)
	await wait(0.4)
	release(KEY_D)
	ok("D — следующий край, а котик стоит", Biomes.ORDER[view.sel] == Biomes.MUSHROOM
			and absf(player.global_position.x - x0) < 1.0, "%s, сдвиг %.1f" % [Biomes.ORDER[view.sel],
			player.global_position.x - x0])
	var far: int = Biomes.ORDER.find(Biomes.HELL)
	ok("дальний край — тёмный, с «?»", not view.known(far) and view.status_line(Biomes.HELL).contains("не разглядеть"))
	ok("закрытый край: «Летим туда» нельзя", not view._fly_shown())
	view.fly_here()
	ok("закрытый край — Звёздочка говорит почему", view.note.contains("нельзя"), view.note)
	ok("днём Звёздочка зовёт прийти ночью", view.stargazer_line().contains("ночью"), view.stargazer_line())
	# Открыть Грибной лес: были в Снегу, помогли котикам.
	v.visited = PackedStringArray([Biomes.MEADOW, Biomes.SNOW])
	var saved_village: Array = Game.village.duplicate(true)
	if Game.village.size() > 0 and Game.village[0] is Array:
		Game.village[0][0] = Biomes.TASKS_TO_OPEN
	v._recount()
	ok("Грибной лес открылся (задания котиков)", v.can_fly_to(Biomes.MUSHROOM), Tr.shown(v.locked_reason(Biomes.MUSHROOM)))
	view.sel = Biomes.ORDER.find(Biomes.SNOW)
	ok("Снег — уже были: «Летим туда» видна", view._fly_shown() and view.status_line(Biomes.SNOW).contains("Уже были"))
	view.click(view.fly_rect().get_center())
	ok("«Летим туда!» — цель котолёта Снег", v.target_biome() == Biomes.SNOW, v.target_biome())
	ok("груз для Снега — четверть (маршрут открыт)", view.cargo_line(Biomes.SNOW).begins_with("Груз"),
			view.cargo_line(Biomes.SNOW))
	# Ночь: падающая звезда — желание.
	Game.time_of_day = Balance.NIGHT_START + 0.05
	view.wish_day = -1
	view._star_in = 0.2
	var wished: bool = await wait_until(func() -> bool: return view.wish_day == Game.day_number, 3.0)
	ok("ночью упала звезда — желание (одно за ночь)", wished and view.note.contains("звезда"), view.note)
	# Закрыть: E. То же нажатие не открывает снова.
	view.key(KEY_E)
	ok("E закрывает телескоп", not view.visible and not UI.blocking())
	view.closed_ms = Time.get_ticks_msec()   # на забитой машине между строками проходит и полсекунды
	ok("то же нажатие не открывает снова", not UI.open_telescope(player))
	_letters(view)
	_screens(view, v)
	Game.village = saved_village
	v.reset_world()
	v.visited = PackedStringArray([Biomes.MEADOW])
	v.target = ""
	v._recount()
	Game.time_of_day = 0.3
	player.call("_leave_house")
	clear_input()
	finish()


## Восемь краёв — на одной планете: никто не вылез за её край и не налез на соседа, тап выбирает.
func _one_murra(view: TelescopeView) -> void:
	var bad: Array = []
	for i in Biomes.ORDER.size():
		var at: Vector2 = view.land_pos(i)
		if at.distance_to(view.globe_center()) + view.land_r() > view.globe_r() or at.distance_to(view.lens_center()) > view.lens_r():
			bad.append("%s вылез" % Biomes.ORDER[i])
		if at.distance_to(view.land_pos(posmod(i + 1, Biomes.ORDER.size()))) < view.land_r() * 1.7:
			bad.append("%s налез" % Biomes.ORDER[i])
		view.sel = posmod(i + 3, Biomes.ORDER.size())
		view.click(at)
		if view.sel != i:
			bad.append("%s не выбран тапом" % Biomes.ORDER[i])
	ok("в линзе одна Мурра: восемь краёв на ней рядом, тап по краю выбирает его", bad.is_empty(), str(bad))


## Открыть заново: чтобы сказали, что переменилось.
func _reopen(view: TelescopeView, cabin: bool) -> String:
	view.close()
	view.closed_ms = -100000
	UI.open_telescope(player, cabin)
	return view.note


func _letters(view: TelescopeView) -> void:
	var read0: Array = Tech.read_chapters.duplicate()
	view._told.clear()
	view._t = TelescopeView.BREATH_TIME * 0.5
	ok("писем нет — Мурра просто планета, и сказать нечего", _reopen(view, false) == "" and view._breath() == 0.0, view.note)
	var top0: float = view.land_pos(1).y
	var bad: Array = []
	for land in TelescopeView.NEWS:
		for part in SevenLetters.PARTS:
			Tech.read_chapters.append(SevenLetters.page(SevenLetters.index_of(land), part))
		var said: String = _reopen(view, false)
		if said != tr(String(TelescopeView.NEWS[land][0])):
			bad.append("%s: Звёздочка «%s»" % [land, said])
		if _reopen(view, false) != "":
			bad.append("%s: повторила" % land)
		view._told.erase(land)
		if _reopen(view, true) != tr(String(TelescopeView.NEWS[land][1])):
			bad.append("%s: компьютер «%s»" % [land, view.note])
	ok("письма с Гор, из Адского и Костяного края: Звёздочка и бортовой компьютер говорят, что переменилось, — один раз", bad.is_empty(), str(bad))
	view._t = TelescopeView.BREATH_TIME * 0.5
	ok("после письма с Гор Мурра дышит: верхний бок выше", view._breath() > 0.0 and view.land_pos(1).y < top0,
			"вдох %.0f px" % view._breath())
	ok("после письма из Адского края в серединке огонёк", TelescopeView.told(Biomes.HELL) and not TelescopeView.told(Biomes.SNOW))
	var ball: Image = MurraGlobe.paint(60.0, 255, 255, false)
	var cat: Image = MurraGlobe.paint(60.0, 255, 255, true)
	ok("после письма из Костяного края у Мурры ушки и хвост: за шаром прибавилось точек", _outside(ball) == 0 and _outside(cat) > 100,
			"%d → %d" % [_outside(ball), _outside(cat)])
	view.close()
	Tech.read_chapters.assign(read0)


## Непрозрачных точек картинки дальше шерсти шара.
func _outside(img: Image) -> int:
	var n: int = 0
	var half: float = float(img.get_width()) * 0.5
	var r: float = 60.0 / float(MurraGlobe.dot(60.0)) * 1.06
	for y in img.get_height():
		for x in img.get_width():
			n += int(img.get_pixel(x, y).a > 0.0 and Vector2(float(x) + 0.5 - half, float(y) + 0.5 - half).length() > r)
	return n


## Экраны: [название, холст, размер интерфейса, вырез].
const SCREENS: Array = [
	["монитор", Vector2(1280, 720), 1.0, Vector4.ZERO],
	["телефон лёжа", Vector2(1600, 720), 2.5, Vector4(90, 0, 0, 40)],
	["телефон стоя", Vector2(1280, 2844), 2.5, Vector4(0, 100, 0, 60)],
]


func _screens(view: TelescopeView, v) -> void:
	var scale0: float = UI.ui_scale
	var visited0: PackedStringArray = v.visited
	for screen in SCREENS:
		UI.touch_on = float(screen[2]) > 1.0
		UI.force_insets = screen[3]
		UI.set_ui_scale(float(screen[2]), false)
		UI.force_canvas = screen[1]
		var bad: Array = []
		for lang in ["ru", "en", "es", "id", "pt", "tr"]:
			Tr.set_language(lang, false)
			for n in [1, 4, Biomes.ORDER.size()]:
				v.visited = PackedStringArray(Biomes.ORDER.slice(0, n))
				v._recount()
				for i in Biomes.ORDER.size():
					view.sel = i
					view.note = ""
					bad += _fits(view, "%s %s %d" % [lang, Biomes.ORDER[i], n])
					if not v.can_fly_to(Biomes.ORDER[i]):
						view.fly_here()   # самая длинная реплика: почему туда нельзя
						bad += _fits(view, "%s %s %d, отказ" % [lang, Biomes.ORDER[i], n])
		ok("%s: линза, слова и кнопки в экране, строки целиком, «Летим туда!» на виду" % screen[0], bad.is_empty(),
				"%d: %s" % [bad.size(), str(bad.slice(0, 4))])
	Tr.set_language(Tr.SOURCE, false)
	v.visited = visited0
	view.note = ""
	UI.touch_on = false
	UI.force_insets = Vector4(-1.0, -1.0, -1.0, -1.0)
	UI.set_ui_scale(scale0, false)
	UI.force_canvas = Vector2.ZERO


## Что в раскладке не так: вылезло за экран, налезло на соседа, слова обрезаны.
func _fits(view: TelescopeView, where: String) -> Array:
	var bad: Array = []
	var lay: Dictionary = view._lay()
	var room: Rect2 = view._room().grow(1.0)
	var lens: Rect2 = Rect2(view.lens_center(), Vector2.ZERO).grow(view.lens_r())
	var parts: Dictionary = {"линза": lens, "влево": view.prev_rect(), "вправо": view.next_rect(), "крестик": view.close_rect(),
			"слова": lay["status_at"], "груз": lay["cargo_at"], "плашка": lay["plate"]}
	if view._fly_shown():
		parts["летим"] = view.fly_rect()
	for a in parts.keys():
		if not (parts[a] as Rect2).has_area():
			parts.erase(a)   # сказать нечего — плашки нет, и мешать она не может
	for a in parts:
		if not room.encloses(parts[a]):
			bad.append("%s: %s за экраном" % [where, a])
		for b in parts:
			if String(a) < String(b) and (parts[a] as Rect2).grow(-1.0).intersects((parts[b] as Rect2).grow(-1.0)) \
					and not (["линза", "крестик"].has(a) and ["линза", "крестик"].has(b)):
				bad.append("%s: %s на %s" % [where, a, b])
	var small: int = UI.FONT["small"]
	var lead: int = small if bool(lay["low"]) else int(UI.FONT["body"])
	for t in [["status", lay["status_at"], lead], ["cargo", lay["cargo_at"], small]]:
		if _lines(lay[t[0]], (t[1] as Rect2).size.x, t[2]) > TelescopeView.LINES:
			bad.append("%s: %s не влезает" % [where, t[0]])
	var plate: Rect2 = lay["plate"]
	var most: int = int((plate.size.y - 9.0) / view._row(small)) if bool(lay["low"]) else TelescopeView.LINES
	if view.note != "" and _lines(lay["say"], plate.size.x - 76.0, small) > most:
		bad.append("%s: реплика «%s» не влезает" % [where, lay["say"]])
	return bad


func _lines(text: String, w: float, fs: int) -> int:
	var font: Font = ThemeDB.fallback_font
	return roundi(font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w, fs).y / font.get_height(fs))


func _tap(code: int) -> void:
	hold(code)
	await wait(0.08)
	release(code)
	await wait(0.08)

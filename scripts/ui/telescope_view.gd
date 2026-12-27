class_name TelescopeView
extends Control
## Телескоп звездочёта (хотелка детей: «у звездочёта посмотреть на звёзды — вплести в
## историю про котолёт»). E у телескопа в обсерватории Звёздочки — круглый вид в небо:
##   * Мурра целиком — одна мохнатая планета (MurraGlobe): края, куда летает котолёт
##     (Biomes.ORDER), — пятна на ней, кольцом вокруг серединки. Рисунок меняют письма Первой
##     семёрки (ADR-039): с Гор — Мурра дышит, из Адского края — внутри мигает огонёк, из
##     Костяного — видны ушки и хвост. Об этом скажут, когда заглянешь в первый раз;
##   * пунктир маршрута, флажок «мы здесь», кольцо — куда сейчас собираем груз;
##     дальние края — тёмные пятна с «?», пока не открыты ближние;
##   * ◀ ▶ — смотреть другие края: что там, открыт ли, груз для полёта; кнопка
##     «Летим туда!» — Voyage.pick_target (как стрелки на доске склада);
##   * Звёздочка в углу подсказывает, что делать дальше (склад, задания котиков);
##   * ночью небо в звёздах и падают звёзды: первая за ночь — желание и рыбка. Слева — пустое
##     место, и семь звёзд вокруг него ждут: о нём гадает Звёздочка (Knock.THEORIES). Кто из Первой
##     семёрки отозвался на сигнал — горит своим цветом (RollCall.lit), а собрались все и котёнок
##     запел сам — посередине светится новый мир, пока со знаком «?»; посадил там семечко — вместо «?» цветок.
## Своей логики полёта нет: всё из Game.voyage (у клиента — кадр ROCKET), выбор — команда.
## Открыт — забирает ввод у мира (UI.blocking), закрывается E, ESC или ×.

const AnswerBack = preload("res://scripts/ui/answer_back.gd")
const MeetingPlace = preload("res://scripts/ui/meeting_place.gd")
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
## Радиус Мурры и на сколько её середина ниже середины линзы, доли линзы: сверху — место ушкам.
const GLOBE: float = 0.76
const SINK: float = 0.05
## Вдох: верхний бок поднимается на столько радиусов планеты, вдох и выдох — столько секунд.
const BREATH: float = 0.035
const BREATH_TIME: float = 5.0
## Пустое место в небе и сколько звёзд вокруг, доли линзы.
const GAP_AT: Vector2 = Vector2(-0.876, 0.123)
const GAP_R: float = 0.075
const GAP_STARS: int = 7
## Новый мир посередине: радиус в долях линзы и «?» из точек — буква в планетку не влезет, мельче
## UI.FONT.small надписей не бывает. Посадил там семечко (MeetingPlace) — вместо «?» тюльпан того же цвета:
## ромашка на стебельке из таких точек выходила крестом.
const NEW_WORLD_R: float = 0.035
const ASK_DOTS: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 1), Vector2i(1, 2), Vector2i(1, 4)]
const PETAL_DOTS: Array[Vector2i] = [Vector2i(0, 0), Vector2i(2, 0), Vector2i(4, 0), Vector2i(0, 1), Vector2i(1, 1),
		Vector2i(3, 1), Vector2i(4, 1), Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2)]
const HEART_DOTS: Array[Vector2i] = [Vector2i(2, 1)]
const STEM_DOTS: Array[Vector2i] = [Vector2i(2, 3), Vector2i(3, 3), Vector2i(2, 4)]
const C_STEM: Color = Color("#7ECB59")
const C_HEART: Color = Color("#FFE7A0")
## Что письма рассказали о Мурре: край письма → слова Звёздочки и бортового компьютера.
# i18n: таблица
const NEWS: Dictionary = {
	Biomes.MOUNTAINS: ["Мур! Смотри: Мурра дышит. Вверх-вниз, вверх-вниз…", "Бип! Планета дышит. Проверил дважды: дышит."],
	Biomes.HELL: ["Видишь огонёк в серединке? Две короткие, одна длинная…", "Бип! Внутри планеты огонёк: две короткие, одна длинная."],
	Biomes.BONES: ["Ушки… хвостик… Мурра — кошка! Спит клубком. Тс-с!", "Бип! У планеты ушки и хвост. Я не сломан: это кошка!"],
}
## Кто отозвался на сигнал: слова Звёздочки и бортового компьютера, когда огоньков стало больше.
# i18n: таблица
# TRANSLATORS: {n} — сколько звёзд из семи горит вокруг пустого места в небе: это отозвалась Первая семёрка
const LIT_NEWS: Array[String] = ["Вокруг пустого места горят огоньки: {n} из 7. Это семёрка тебе отвечает!",
		"Бип! Новые огоньки в небе: {n} из 7. Первая семёрка на связи."]
# i18n: таблица
const GATHERED: Array[String] = ["Все семь огоньков! А посередине кто-то светится. Мур, да это же новый мир!",
		"Бип! В пустом месте кто-то светится. На моей карте его ещё нет."]
## Слетал туда и посадил семечко.
# i18n: таблица
const BLOOMS: Array[String] = ["Мур! В новом мире зацвёл твой цветок. Его видно даже отсюда!",
		"Бип! Новый мир — на карте. Там растёт твой цветок."]
## По сети цветок один на всех, кто бы его ни посадил.
# i18n: таблица
const BLOOMS_OURS: Array[String] = ["Мур! В новом мире зацвёл ваш цветок. Его видно даже отсюда!",
		"Бип! Новый мир — на карте. Там растёт ваш цветок."]

var player = null
## Слушаем семёрку на своём экране. Полёт, выбранный край и общую песню это не меняет.
var answers: AnswerBack = null
var meeting: MeetingPlace = null
## Открыт с карты в кабине котолёта (RocketCabin): подсказки — от бортового компьютера.
var cabin: bool = false
## Какой край сейчас разглядываем (индекс в Biomes.ORDER).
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
## О чём из писем уже сказали (край письма → true) — раз за игру.
var _told: Dictionary = {}
## Картинка Мурры и по чему она собрана: заново — только когда что-то открылось или сменился размер.
var _art: ImageTexture = null
var _art_key: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = 4242
	for i in 140:
		var s: Vector3 = Vector3(r.randf_range(-1.0, 1.0), r.randf_range(-1.0, 1.0), r.randf_range(0.3, 1.0))
		if Vector2(s.x, s.y).distance_to(GAP_AT) > GAP_R * 1.5:
			_stars.append(s)
	for i in GAP_STARS:
		var at: Vector2 = GAP_AT + RollCall.seat_dir(i) * GAP_R
		_stars.append(Vector3(at.x, at.y, 0.95))


## Открыть: смотрим на край, куда сейчас собираем груз (или на свой). from_cabin —
## карта в кабине котолёта: вместо Звёздочки подсказывает бортовой компьютер.
func open(p, from_cabin: bool = false) -> bool:
	if Time.get_ticks_msec() - closed_ms < 350:
		return false
	meeting = null
	answers = null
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
	_say_news()
	visible = true
	queue_redraw()
	return true


func close() -> void:
	if not visible:
		return
	meeting = null
	answers = null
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
	# Рассвет не оборвёт начатое имя. Падающую звезду ждём у карты.
	if meeting != null:
		meeting.tick(delta)
		queue_redraw()
		return
	if answers != null:
		answers.tick(delta)
		queue_redraw()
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
func _say(s: String, secs: float = 4.0) -> void:
	if s == "":
		return
	note = Tr.shown(s)
	_note_t = secs


## Письмо из этого края сложено — и на Мурре видно то, о чём в нём написано.
static func told(land: String) -> bool:
	return Tech.letter_done(SevenLetters.index_of(land))


## Рисунок переменился с прошлого раза — первым делом об этом. Звезда подождёт, пока дочитают. Огоньки
## семёрки видно только ночью: днём о них не говорим.
func _say_news() -> void:
	var line: String = ""
	for land in NEWS:
		if told(land) and not _told.has(land):
			_told[land] = true
			line = String((NEWS[land] as Array)[1 if cabin else 0])
	var n: int = RollCall.count(RollCall.lit())
	if line == "" and night() and n > int(_told.get("lit", 0)):
		_told["lit"] = n
		line = Tr.pack(LIT_NEWS[1 if cabin else 0], {"n": n})
	var place: String = "all" if Game.star_song.gift == 0 else "bloom"
	if line == "" and night() and RollCall.gathered() and not _told.has(place):
		_told[place] = true
		var blooms: Array[String] = BLOOMS_OURS if Net.is_online() else BLOOMS
		line = (GATHERED if place == "all" else blooms)[1 if cabin else 0]
	if line != "":
		_say(line, 6.0)
		_star_in = 6.5


# ------------------------------------------------------------------ ВВОД

## Клавиши (UI._input, пока открыт): A/← и D/→ — листать края, пробел/Enter — летим туда.
func key(code: int) -> bool:
	if meeting != null:
		if code in [KEY_ESCAPE, KEY_DOWN, KEY_R]:
			_leave_meeting()
			return true
		return meeting.key(code)
	if answers != null:
		if code == KEY_UP:
			return open_meeting()
		if code in [KEY_ESCAPE, KEY_R, KEY_DOWN]:
			_back_to_map()
		elif code == KEY_E:
			close()
		else:
			return answers.key(code)
		return true
	match code:
		KEY_R, KEY_UP:
			var handled := _try_answers()
			if answers != null and code == KEY_UP:
				answers.focus_first()
			return handled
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


func _can_answer() -> bool:
	return visible and night() and RollCall.enabled() and not RollCallFx.playing() and RollCall.lit() != 0


## Свет виден сразу после прочтения письма. Если сигнал был раньше,
## объясняем, как дождаться первого ответа, даже на старом сохранении.
func _try_answers() -> bool:
	if not _can_answer():
		return false
	if RollCall.heard() == 0:
		_say(AnswerBack.RESEND)
		_star_in = maxf(_star_in, 4.5)
		return true
	return open_answers()


func open_answers() -> bool:
	if answers != null or not _can_answer() or RollCall.heard() == 0:
		return false
	answers = AnswerBack.new()
	queue_redraw()
	return true


## Летим из круга огоньков. Игрок в исходном мире остаётся у линзы,
## так что даже при закрытии игры не нужно восстанавливать рейс и груз.
func open_meeting() -> bool:
	if answers == null or meeting != null or not AnswerBack.can_board():
		return false
	meeting = MeetingPlace.new()
	queue_redraw()
	return true


func _leave_meeting() -> void:
	meeting = null
	queue_redraw()


func _back_to_map() -> void:
	answers = null
	queue_redraw()


## Слева вверху, вдали от стрелок и отметок краёв. В тесной раскладке остаётся значок.
func answers_rect() -> Rect2:
	var room := _room()
	var width := 44.0 if room.size.y < LOW or room.size.x < 520.0 else 158.0
	return Rect2(room.position + Vector2(2, 2), Vector2(width, 44))


func step(d: int) -> void:
	sel = posmod(sel + d, Biomes.ORDER.size())
	Sfx.play("pickup", -14.0, 1.25)
	queue_redraw()


## «Летим туда!»: выбрать край целью котолёта (как стрелки доски склада).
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


## Клик или тап (сценарии зовут напрямую): кнопки, стрелки, край на планете.
func click(pos: Vector2) -> void:
	if close_rect().has_point(pos):
		close()
		return
	if meeting != null:
		if Rect2(answers_rect().position, Vector2(44, 44)).has_point(pos):
			_leave_meeting()
		else:
			meeting.click(pos)
		return
	if answers != null:
		if answers_rect().has_point(pos):
			_back_to_map()
		# В тесной линзе край огонька важнее угла площадки для посадки.
		elif not answers.click(pos) and answers.sky.board_rect().has_point(pos):
			open_meeting()
		return
	if _can_answer() and (answers_rect().has_point(pos) or (land_near(pos) < 0 and
			pos.distance_to(lens_center() + GAP_AT * lens_r()) <= maxf(21.0, GAP_R * lens_r() + 6.0))):
		_try_answers()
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
	var i: int = land_near(pos)
	if i >= 0:
		sel = i
		Sfx.play("pickup", -14.0, 1.25)


# ------------------------------------------------------------------ РАСКЛАДКА

## Ниже этого — телефон лёжа: линза слева, слова справа.
const LOW: float = 430.0
## Строк у слов о крае, у груза и у реплики, не больше.
const LINES: int = 3

## Раскладка этого кадра: считается один раз, спрашивают её десятки раз.
var _laid: Dictionary = {}
var _laid_for: Array = []


func _lay() -> Dictionary:
	var now: Array = [Engine.get_process_frames(), size, sel, note, cabin]
	if now != _laid_for:
		_laid_for = now
		_laid = _lay_out()
	return _laid


## Место без полей и выреза экрана (UI.window_room) — в точках слоя UI.
func _room() -> Rect2:
	var room: Rect2 = UI.window_room()
	return Rect2(room.position / UI.ui_scale, room.size / UI.ui_scale)


## Сверху вниз: линза, имя края, что там, груз, «Летим туда!», клавиши, плашка Звёздочки. Линза — сколько
## останется по высоте. На телефоне лёжа так не встаёт: линза — слева во всю высоту, слова — справа.
## Длинное переносится. Раньше строка на телефоне обрывалась на полуслове, а «Летим туда!» пряталась
## под плашкой.
func _lay_out() -> Dictionary:
	var ft: float = float(UI.FONT["title"])
	var fb: float = float(UI.FONT["body"])
	var fs: float = float(UI.FONT["small"])
	var b: String = Biomes.ORDER[sel]
	var d: Dictionary = {"status": status_line(b), "cargo": cargo_line(b), "say": plate_line(), "low": size.y < LOW}
	var room: Rect2 = _room()
	if bool(d["low"]):
		return _lay_low(d, room)
	var w: float = room.size.x - 28.0
	var lead: float = _row(UI.FONT["body"])
	var row: float = _row(UI.FONT["small"])
	var status_n: int = _rows(d["status"], w, UI.FONT["body"])
	var cargo_n: int = _rows(d["cargo"], w, UI.FONT["small"])
	var say_n: int = _rows(d["say"], room.size.x - 88.0, UI.FONT["small"])
	var more: float = lead * float(status_n - 1) + row * float(cargo_n + say_n - 2)
	var below: float = ft + fb + fs + 44.0 + fs + 58.0 + 6.0 * 6.0 + 24.0 + more
	var r: float = floorf(maxf(60.0, minf(size.x * 0.36, (room.size.y - below) * 0.5)))
	var c: Vector2 = Vector2(floorf(room.get_center().x), room.position.y + 6.0 + r)
	d.merge({"r": r, "c": c, "prev": Rect2(c.x - r - 58.0, c.y - 26.0, 48.0, 52.0), "next": Rect2(c.x + r + 10.0, c.y - 26.0, 48.0, 52.0)})
	var y: float = c.y + r + 12.0
	d["title_at"] = Rect2(room.position.x, y, room.size.x, ft)
	y += ft + 6.0
	d["status_at"] = Rect2(room.position.x + 14.0, y, w, lead * float(status_n))
	y += fb + 6.0 + lead * float(status_n - 1)
	d["cargo_at"] = Rect2(room.position.x + 14.0, y, w, row * float(cargo_n))
	y += fs + 8.0 + row * float(cargo_n - 1)
	d["fly"] = Rect2(c.x - 110.0, y, 220.0, 44.0)
	d["keys_y"] = y + 50.0
	var high: float = 58.0 + row * float(say_n - 1)
	d["plate"] = Rect2(room.position.x + 6.0, room.end.y - 6.0 - high, room.size.x - 12.0, high)
	return d


## Телефон лёжа. Стрелки — по бокам имени края; плашке достаётся то, что осталось внизу.
func _lay_low(d: Dictionary, room: Rect2) -> Dictionary:
	var r: float = floorf(minf((room.size.y - 18.0) * 0.5, room.size.x * 0.21))
	var c: Vector2 = Vector2(room.position.x + r + 9.0, floorf(room.get_center().y))
	var x: float = c.x + r + 16.0
	var w: float = room.end.x - x
	var row: float = _row(UI.FONT["small"])
	var shut: Rect2 = close_rect()
	d.merge({"r": r, "c": c, "prev": Rect2(x, shut.position.y, 44.0, 44.0), "next": Rect2(shut.position.x - 50.0, shut.position.y, 44.0, 44.0)})
	d["title_at"] = Rect2(x + 46.0, shut.position.y, shut.position.x - 52.0 - x - 46.0, 44.0)
	var y: float = shut.end.y + 4.0
	for part in ["status", "cargo"]:
		var tall: float = row * float(_rows(d[part], w, UI.FONT["small"])) if d[part] != "" else 0.0
		d[part + "_at"] = Rect2(x, y, w, tall)
		y += tall + (4.0 if tall > 0.0 else 0.0)
	d["fly"] = Rect2(x + floorf((w - 220.0) * 0.5), y, 220.0, 44.0)
	if _fly_shown():
		y += 48.0
	var high: float = minf(room.end.y - y, 46.0 + row * float(_rows(d["say"], w - 76.0, UI.FONT["small"])))
	d["plate"] = Rect2(x, room.end.y - high, w, high)
	return d


## Высота строки кегля fs и сколько строк займёт текст в ширине w (пустой — одну: место под него есть).
func _row(fs: int) -> float:
	return ceilf(ThemeDB.fallback_font.get_height(fs))


func _rows(text: String, w: float, fs: int) -> int:
	var font: Font = ThemeDB.fallback_font
	var high: float = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w, fs).y
	return clampi(roundi(high / font.get_height(fs)), 1, LINES)


func lens_center() -> Vector2:
	return _lay()["c"]


func lens_r() -> float:
	return float(_lay()["r"])


func globe_center() -> Vector2:
	return (lens_center() + Vector2(0.0, lens_r() * SINK)).round()


func globe_r() -> float:
	return roundf(lens_r() * GLOBE)


## Середина края i на экране и радиус его пятна. Верхние края поднимаются вместе с боком Мурры.
func land_pos(i: int) -> Vector2:
	var at: Vector2 = MurraGlobe.land_at(i)
	return (globe_center() + at * globe_r()).round() - Vector2(0.0, _breath() if at.y < 0.0 else 0.0)


func land_r() -> float:
	return roundf(globe_r() * MurraGlobe.LAND_R)


## Край под пальцем: ближний, если он не дальше шести точек от пятна (−1 — мимо).
func land_near(pos: Vector2) -> int:
	var best: int = -1
	var near: float = land_r() + 6.0
	for i in Biomes.ORDER.size():
		if land_pos(i).distance_to(pos) < near:
			near = land_pos(i).distance_to(pos)
			best = i
	return best


## На сколько px поднят бок Мурры: после письма с Гор она дышит.
func _breath() -> float:
	if not told(Biomes.MOUNTAINS):
		return 0.0
	return roundf(globe_r() * BREATH * (0.5 - 0.5 * cos(_t / BREATH_TIME * TAU)))


func close_rect() -> Rect2:
	var room: Rect2 = _room()
	return Rect2(Vector2(room.end.x - 46.0, room.position.y + 2.0), Vector2(44.0, 44.0))


func prev_rect() -> Rect2:
	return _lay()["prev"]


func next_rect() -> Rect2:
	return _lay()["next"]


func fly_rect() -> Rect2:
	return _lay()["fly"]


## «Летим туда!» видна: край открыт, не здесь и ещё не цель.
func _fly_shown() -> bool:
	var v = Game.voyage
	if v == null:
		return false
	var b: String = Biomes.ORDER[sel]
	return v.can_fly_to(b) and b != v.target_biome()


## Край виден в телескоп: были, здесь или следующий по цепочке — остальные тёмные, с «?».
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
	if meeting != null:
		meeting.draw(self, _room(), answers_rect(), close_rect())
		return
	if answers != null:
		answers.draw(self, _room(), answers_rect(), close_rect())
		return
	var c: Vector2 = lens_center()
	var r: float = lens_r()
	var nt: bool = night()
	_draw_sky(c, r, nt)
	if v != null:
		_draw_globe(v)
		_draw_route(v)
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
	_draw_info(font)
	if _can_answer():
		AnswerBack.AnswerSky.button(self, answers_rect(), true)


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
		_draw_seven(c, r * 0.97)
	else:
		# Днём — пара облачков: Мурру видно, звёзды — нет.
		for i in 3:
			var cp: Vector2 = c + Vector2(fmod(_t * 6.0 + float(i) * 170.0, r * 2.0) - r, -r * 0.55 + float(i) * r * 0.45)
			if cp.distance_to(c) < r - 30.0:
				draw_rect(Rect2(cp.round(), Vector2(34, 6)), Color(1, 1, 1, 0.55))
				draw_rect(Rect2((cp + Vector2(8, -4)).round(), Vector2(16, 4)), Color(1, 1, 1, 0.55))


## Семь звёзд вокруг пустого места. Кто отозвался на сигнал, горит цветом своего голоса; собрались все и
## котёнок запел сам — посередине светится новый мир цвета рощи, а в нём — «?» или свой цветок.
func _draw_seven(c: Vector2, r: float) -> void:
	var bits: int = RollCall.lit()
	for seat in GAP_STARS:
		if ((bits >> seat) & 1) == 0:
			continue
		var at: Vector2 = c + (GAP_AT + RollCall.seat_dir(seat) * GAP_R) * r
		var beat: float = 0.5 if GlitchFx.calm else 0.5 + 0.5 * sin(_t * 1.8 + float(seat) * 1.3)
		draw_circle(at.round(), 5.0 + beat, Color(RollCall.tone(seat), 0.2))
		RollCallFx.star(self, at, RollCall.tone(seat), 2.6 + beat)
	if not RollCall.gathered():
		return
	var mid: Vector2 = (c + GAP_AT * r).round()
	var tone: Color = LightBud.tone_of(Game.star_song.color)
	var ball: float = maxf(5.0, roundf(r * NEW_WORLD_R))
	draw_circle(mid, ball + 3.0, Color(tone, 0.22))
	draw_circle(mid, ball, tone.darkened(0.25))
	var dot: float = floorf(ball / 4.0)
	if Game.star_song.gift == 0:
		_draw_dots(ASK_DOTS, mid - (Vector2(1.5, 2.5) * dot).floor(), dot, Color.WHITE)
		return
	var corner: Vector2 = mid - (Vector2(2.5, 2.5) * dot).floor()
	_draw_dots(STEM_DOTS, corner, dot, C_STEM)
	_draw_dots(PETAL_DOTS, corner, dot, LightBud.tone_of(Game.star_song.gift).lightened(0.4))
	_draw_dots(HEART_DOTS, corner, dot, C_HEART)


## Рисунок точками по dot px от угла corner.
func _draw_dots(spots: Array[Vector2i], corner: Vector2, dot: float, tint: Color) -> void:
	for spot in spots:
		draw_rect(Rect2(corner + Vector2(spot) * dot, Vector2(dot, dot)), tint)


## Мурра в линзе: картинка (MurraGlobe), а поверх — дыхание и огонёк. На вдохе верхняя половина
## приподнимается, и щель под ней закрывает её же нижняя строка.
func _draw_globe(v) -> void:
	var r: float = globe_r()
	var seen: int = 0
	var open: int = 0
	for i in Biomes.ORDER.size():
		var b: String = Biomes.ORDER[i]
		seen |= int(known(i)) << i
		open |= int(v.visited.has(b) or b == v.biome or v.can_fly_to(b)) << i
	var cat: bool = told(Biomes.BONES)
	if _art_key != [r, seen, open, cat]:
		_art_key = [r, seen, open, cat]
		_art = ImageTexture.create_from_image(MurraGlobe.paint(r, seen, open, cat))
	var dot: float = float(MurraGlobe.dot(r))
	var side: float = float(_art.get_width())
	var half: float = side * 0.5
	var c: Vector2 = globe_center()
	var left: float = c.x - half * dot
	var up: float = _breath()
	draw_texture_rect_region(_art, Rect2(left, c.y, side * dot, half * dot), Rect2(0.0, half, side, half))
	if up > 0.0:
		draw_texture_rect_region(_art, Rect2(left, c.y - up, side * dot, up), Rect2(0.0, half - 1.0, side, 1.0))
	draw_texture_rect_region(_art, Rect2(left, c.y - up - half * dot, side * dot, half * dot), Rect2(0.0, 0.0, side, half))
	if told(Biomes.HELL):
		_draw_ember((c - Vector2(0.0, up * 0.5)).round(), dot)


## Огонёк в серединке Мурры — там тот, кто стучит: две короткие, одна длинная, как прыгает конверт над
## терминалом (LetterMarks.KNOCKS). При настройке «Меньше глитча и мерцания» горит ровно.
func _draw_ember(at: Vector2, dot: float) -> void:
	var t: float = fmod(_t, LetterMarks.KNOCK_EVERY)
	var lit: bool = GlitchFx.calm
	for k in LetterMarks.KNOCKS:
		lit = lit or (t >= float(k[0]) and t < float(k[0]) + float(k[1]))
	var glow: float = 1.0 if lit else 0.3
	for ring in [[8.0, 0.10], [5.5, 0.16], [3.5, 0.28]]:
		draw_circle(at, float(ring[0]) * dot, Color(1.0, 0.74, 0.36, float(ring[1]) * glow))
	var core: Color = Color("#FFE9A8") if lit else Color("#C98A4A")
	draw_rect(Rect2(at - Vector2(2.5, 0.5) * dot, Vector2(5.0, 1.0) * dot), core.darkened(0.12))
	draw_rect(Rect2(at - Vector2(0.5, 2.5) * dot, Vector2(1.0, 5.0) * dot), core.darkened(0.12))
	draw_rect(Rect2(at - Vector2(1.5, 1.5) * dot, Vector2(3.0, 3.0) * dot), core)


## Пунктир маршрута от края к краю по цепочке: пройденный — ярче. Значки краёв не перечёркивает.
func _draw_route(v) -> void:
	var skip: float = land_r() * 0.62
	for i in Biomes.ORDER.size() - 1:
		var a: Vector2 = land_pos(i)
		var b: Vector2 = land_pos(i + 1)
		var done: bool = v.visited.has(Biomes.ORDER[i + 1])
		var col: Color = Color(C_ROUTE, 0.9 if done else (0.6 if known(i + 1) else 0.25))
		var d: float = a.distance_to(b)
		var s: float = skip
		while s < d - skip:
			draw_rect(Rect2(a.lerp(b, s / d).round(), Vector2(2, 2)), col)
			s += 6.0


## Флажок «мы здесь», кольцо цели, котолёт на маршруте, рамка выбранного края.
func _draw_markers(v) -> void:
	var here: int = Biomes.ORDER.find(String(v.biome))
	var tgt: int = Biomes.ORDER.find(String(v.target_biome()))
	if here >= 0:
		var top: Vector2 = land_pos(here) + Vector2(0.0, -land_r() - 2.0)
		draw_line(top, top + Vector2(0, -14), C_TEXT, 2.0)
		draw_colored_polygon(PackedVector2Array([top + Vector2(1, -14), top + Vector2(11, -11), top + Vector2(1, -8)]),
				Color("#E8483A"))
	if tgt >= 0 and tgt != here:
		var tp: Vector2 = land_pos(tgt)
		var pulse: float = 0.5 + 0.5 * sin(_t * 4.0)
		draw_arc(tp, land_r() + 3.0 + pulse * 2.0, 0.0, TAU, 32, Color(C_ROUTE, 0.7 + 0.3 * pulse), 2.0)
		if here >= 0:
			_fly_over(land_pos(here), tp)
	var sp: Vector2 = land_pos(sel)
	var sr: float = land_r() + 7.0
	var col: Color = Color(1, 1, 1, 0.9)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner: Vector2 = sp + Vector2(sx, sy) * sr
			draw_line(corner, corner - Vector2(sx * 6.0, 0), col, 2.0)
			draw_line(corner, corner - Vector2(0, sy * 6.0), col, 2.0)


## Котолёт летит над Муррой от «мы здесь» к цели: дугой наружу, а не сквозь серединку.
func _fly_over(from: Vector2, to: Vector2) -> void:
	var away: Vector2 = (from + to) * 0.5 - globe_center()
	var out: Vector2 = away.normalized() if away.length() > 4.0 else (to - from).orthogonal().normalized()
	var lift: float = globe_r() * 0.3
	var k: float = 0.1 + 0.8 * fmod(_t * 0.25, 1.0)
	_draw_rocket(from.lerp(to, k) + out * sin(PI * k) * lift, (to - from + out * cos(PI * k) * PI * lift).normalized())


## Котолёт маршрута, 16×6. Палитра assets/rocket.txt, нос направлен вдоль +X.
func _draw_rocket(at: Vector2, dir: Vector2) -> void:
	# Поворачиваем вдоль касательной без повторного вычисления угла и синуса.
	# Шаг оси 1/1024 даёт одинаковые вершины на всех платформах.
	var axis := (dir * 1024.0).round() / 1024.0
	var pose := Transform2D(axis, Vector2(-axis.y, axis.x), at.round())
	var flame: Color = Color("#FFD24A") if fmod(_t * 8.0, 1.0) < 0.5 else Color("#FF7A2A")
	_ship_part(pose, Rect2(-9, -1, 3, 2), flame)
	_ship_part(pose, Rect2(-8, -2, 2, 4), flame)
	_ship_part(pose, Rect2(-8, -1, 2, 2), Color("#FFF2D6"))
	# Корпус с поясом и соплом.
	_ship_part(pose, Rect2(-6, -2, 11, 4), Color("#4A3A44"))
	_ship_part(pose, Rect2(-5, -3, 10, 6), Color("#4A3A44"))
	_ship_part(pose, Rect2(-6, -1, 1, 2), Color("#5E5A66"))
	_ship_part(pose, Rect2(-5, -2, 9, 4), Color("#F2994A"))
	_ship_part(pose, Rect2(-5, -2, 9, 1), Color("#FFC27A"))
	_ship_part(pose, Rect2(-5, 1, 9, 1), Color("#D0763A"))
	_ship_part(pose, Rect2(-2, -2, 1, 4), Color("#FFF2D6"))
	# Стабилизаторы.
	_ship_part(pose, Rect2(-6, -3, 2, 1), Color("#E8483A"))
	_ship_part(pose, Rect2(-5, -2, 2, 1), Color("#FF8563"))
	_ship_part(pose, Rect2(-6, 2, 2, 1), Color("#B8302A"))
	_ship_part(pose, Rect2(-5, 1, 2, 1), Color("#E8483A"))
	# Иллюминатор в тёмной раме.
	_ship_part(pose, Rect2(-1, -1, 4, 2), Color("#4A3A44"))
	_ship_part(pose, Rect2(0, -2, 2, 4), Color("#4A3A44"))
	_ship_part(pose, Rect2(0, -1, 2, 2), Color("#408AB3"))
	_ship_part(pose, Rect2(0, -1, 2, 1), Color("#9EDCF2"))
	_ship_part(pose, Rect2(0, -1, 1, 1), Color("#FFF2D6"))
	# Красный нос и два ушка.
	_ship_part(pose, Rect2(3, -2, 2, 4), Color("#E8483A"))
	_ship_part(pose, Rect2(4, -3, 3, 1), Color("#E8483A"))
	_ship_part(pose, Rect2(4, 2, 3, 1), Color("#B8302A"))
	_ship_part(pose, Rect2(5, -3, 1, 2), Color("#FFAEC9"))
	_ship_part(pose, Rect2(5, 1, 1, 2), Color("#FFAEC9"))


func _ship_part(pose: Transform2D, r: Rect2, color: Color) -> void:
	draw_colored_polygon(pose * PackedVector2Array([r.position, Vector2(r.end.x, r.position.y),
			r.end, Vector2(r.position.x, r.end.y)]), color)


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


## Слова под линзой (на телефоне лёжа — справа от неё): имя края, что там, открыт ли, груз; Звёздочка
## подсказывает.
func _draw_info(font: Font) -> void:
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	var ft: int = UI.FONT["title"]
	var b: String = Biomes.ORDER[sel]
	var seen: bool = known(sel)
	var lay: Dictionary = _lay()
	var low: bool = lay["low"]
	var title: String = tr(Biomes.name_of(b)) if seen else tr("Далёкий край")
	var at: Rect2 = lay["title_at"]
	if font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, ft).x > at.size.x:
		ft = fb
	draw_string(font, Vector2(at.position.x, at.position.y + (30.0 if low else float(ft))), title,
			HORIZONTAL_ALIGNMENT_CENTER, at.size.x, ft, Biomes.COLORS.get(b, C_TEXT) if seen else C_DIM)
	_draw_rows(font, lay["status_at"], lay["status"], fs if low else fb, C_TEXT)
	_draw_rows(font, lay["cargo_at"], lay["cargo"], fs, C_DIM)
	_draw_plate(font, lay)
	if low:
		return   # что нажимать, видно и так: места под строку клавиш нет
	var keys: String = tr("Тап по краю или ◀ ▶ — смотреть края   × — закрыть") if UI.touch_on \
			else (tr("◀ ▶ — смотреть края   A — летим туда   B — закрыть") if GamePad.active
			else HUD.device_words(tr("A/D или ◀ ▶ — смотреть края   Пробел — летим туда   E — закрыть")))
	draw_string(font, Vector2(0, float(lay["keys_y"]) + fs), keys, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, C_DIM)


## Плашка: Звёздочка и её реплика (в кабине котолёта — бортовой компьютер). Не хватает высоты — без имени.
func _draw_plate(font: Font, lay: Dictionary) -> void:
	var fs: int = UI.FONT["small"]
	var say: String = lay["say"]
	var rare: bool = note == "" and say == city_rare_line() and say != ""
	var plate: Rect2 = lay["plate"]
	draw_rect(plate, Color(0.1, 0.09, 0.14, 0.92))
	draw_rect(plate, C_BRASS, false, 1.0)
	var feet: float = minf(52.0, plate.size.y - 6.0)
	if cabin:
		_draw_console(plate.position + Vector2(30.0, minf(46.0, feet)))
	else:
		_draw_stargazer(plate.position + Vector2(30.0, feet))
	var room: Rect2 = Rect2(plate.position + Vector2(64.0, 31.0), plate.size - Vector2(76.0, 35.0))
	if plate.size.y >= 38.0 + _row(fs) * float(_rows(say, room.size.x, fs)) or not bool(lay["low"]):
		draw_string(font, plate.position + Vector2(64.0, 24.0), tr("Бортовой компьютер:") if cabin else tr("Звёздочка:"),
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_BRASS_HI)
	else:
		room = Rect2(plate.position + Vector2(64.0, 5.0), plate.size - Vector2(76.0, 9.0))
	var most: int = maxi(1, int(room.size.y / _row(fs))) if bool(lay["low"]) else LINES
	_draw_rows(font, room, say, fs, C_WARN if note != "" else (CityShop.RARE_COLOR if rare else C_TEXT),
			HORIZONTAL_ALIGNMENT_LEFT, most)


func _draw_rows(font: Font, at: Rect2, text: String, fs: int, color: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER, most: int = LINES) -> void:
	if text != "":
		draw_multiline_string(font, at.position + Vector2(0.0, font.get_ascent(fs)), text, align, at.size.x, fs, most, color)


## Что с краем: мы здесь, были, открыт, закрыт (почему).
func status_line(b: String) -> String:
	var v = Game.voyage
	if v == null:
		return ""
	var blurb: String = tr(String(Biomes.BLURBS.get(b, "")))
	if b == v.biome:
		return tr("Мы здесь — %s") % blurb
	if not known(Biomes.ORDER.find(b)):
		return tr("Его ещё не разглядеть — сначала открой ближние края")
	if v.visited.has(b):
		return tr("Уже были: %s. Обратно — за четверть груза") % blurb
	if v.can_fly_to(b):
		return tr("Открыт! Там %s") % blurb
	return tr("Там %s. Закрыт: %s") % [blurb, Tr.shown(v.locked_reason(b))]


## Груз для полёта в край b (если туда можно): «брёвна 30, камень 80…».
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


## Строка на плашке внизу: свежая реплика (note); у Города котиков — редкость в его лавках
## (city_rare_line); иначе — Звёздочка или бортовой компьютер.
func plate_line() -> String:
	if note != "":
		return note
	var rare: String = city_rare_line()
	if rare != "":
		return rare
	return cabin_line() if cabin else stargazer_line()


## Редкость в лавках Города (CityShop.rare_line, ADR-020 § 6): когда, что и в какой лавке — пока
## разглядываем Город и он виден (были или он следующий по цепочке). Смена у краёв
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
		return tr("Днём видно только Мурру. Приходи ночью — может, упадёт звезда и сбудется желание!")
	if bool(v.links_mode()):
		# Созвездие: в телескоп видны края Мурры, а котолёт отсюда летает в миры соседей.
		return tr("Отсюда котолёт летает в соседние миры: %s. Куда — выбирают стрелками на доске склада у котолёта.") % v.links_text()
	if v.board_cell.x < 0 and bool(v.planet_locked()):
		return tr("Этот сервер живёт в одном краю. Котолёт облетит планету, если собрать груз: поставь доску склада и сундуки рядом!")
	if v.board_cell.x < 0:
		return tr("Котолёт полетит в «%s», если собрать груз. Поставь доску склада и сундуки рядом!") % \
				tr(Biomes.name_of(v.target_biome() if v.target_biome() != "" else b))
	if v.is_loaded():
		return tr("Груз в трюме! Заправь котолёт у Радужного ядра — и все на борт.")
	if bool(v.cargo_ready):
		return tr("Груз собран! Беги к доске склада — строй котолёт!")
	if not bool(v.planet_locked()) and not v.can_fly_to(Biomes.next_of(v._frontier())) and Biomes.next_of(v._frontier()) != "":
		return tr("Новый край откроется, когда поможешь котикам: заданий %d из %d.") % [mini(int(v.village_done),
				Biomes.TASKS_TO_OPEN), Biomes.TASKS_TO_OPEN]
	return tr("Носи груз на склад. Собранное видно на доске склада — и здесь, в телескопе!")


## Бортовой компьютер котолёта: куда летим и что держит старт (Voyage.launch_block).
func cabin_line() -> String:
	var v = Game.voyage
	if v == null:
		return tr("Бип! Выбери край.")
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

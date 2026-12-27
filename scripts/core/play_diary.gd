class_name PlayDiary
extends RefCounted
## Дневник героя (#1479): что делал и где был — чтобы взрослый понял ход мыслей ребёнка и что
## ему интересно. Запись прогона (PlaytestLog) ведёт дневник своего героя и пишет из него строки:
## события по времени, строку на каждую минуту, сводку и карту пути. Сервер (этап 2) заведёт по
## дневнику на каждого героя.
##
## События приходят из игры одним вызовом PlayDiary.act(герой, вид, что, сколько) — там, где их
## и так считают (копка, стройка, рецепт, разговор). Пока дневник никто не ведёт, вызов ничего не
## стоит: список слушателей пуст.
##
## Виды событий:
##   dig   — выкопал клетку: id тайла;        chop  — срубил растение: его имя;
##   place — поставил блок или фон: id вещи;  build — поставил постройку: id вещи;
##   plant — посадил: id вещи;                eat   — съел: id вещи;
##   craft — сделал: id вещи × сколько;       talk  — поговорил: номер жителя (Village);
##   kill  — рассеял тень: её вид;            hurt  — котику досталось (для «в бою»);
##   read  — прочитал терминал: страница журнала — глава или кусочек письма (Tech.read_chapters);
##   fish  — рыбки пришли в кошелёк: откуда;  spend — рыбки ушли: на что (FISH_WORDS; возврат —
##           с минусом). По ним сверяют баланс первых дней с живой игрой (#1516);
##   story — шаг сквозной истории (ADR-039): ключ из STORY_WORDS. По ним видно, дошёл ли до неё ребёнок.
##
## Строки дневника читает взрослый — не переводятся (tools/i18n/extract.py, SKIP_FILES).

## Дневники, которые сейчас ведут: событие уходит тем, у кого тот же герой.
static var listeners: Array = []

## Занятие секунды по старшинству: секунда, в которую ребёнок и копал, и ходил, — «копал».
const ACTIVITIES: Array[String] = ["мастерил", "в окне", "в бою", "строил", "копал", "ходил", "стоял"]
## За секунду прошёл больше стольких клеток — «ходил».
const WALK_CELLS: float = 1.5
## Место сменилось, если новое держится столько секунд: на границе пещеры строка не мигает.
const AREA_HOLD: float = 5.0
## Путь: точка раз в столько секунд, не больше TRAIL_MAX точек (три часа).
const TRAIL_EVERY: float = 2.0
const TRAIL_MAX: int = 5400
## Глубже стольких клеток под травой — пещера, выше стольких над ней — небо.
const CAVE_DEPTH: int = 6
const SKY_HEIGHT: int = 14
## Мурград и деревни краёв: улица (World.VILLAGE_STREET_X) с запасом в стороны, от крыш
## (VILLAGE_UP клеток над улицей) до пары клеток под ней — ниже уже пещера.
const VILLAGE_PAD: int = 4
const VILLAGE_UP: int = 25
const VILLAGE_DOWN: int = 3
## В строке минуты и сводке — столько самых частых вещей каждого вида.
const TOP: int = 3
const TOP_SUMMARY: int = 8
## Окно, открытое меньше стольких секунд, отдельной строкой не пишется (только в счёт).
const WINDOW_LINE_SEC: float = 3.0
## Карта пути: рамка вокруг пройденного с запасом, не уже MAP_MIN клеток, ширина картинки — до
## MAP_MAX_W px, клетка — от 2 до 6 px.
const MAP_MARGIN: int = 10
const MAP_MIN: Vector2i = Vector2i(80, 45)
const MAP_MAX_W: int = 1600
const SKY_COLOR: Color = Color(0.62, 0.78, 0.95)
const CAVE_COLOR: Color = Color(0.20, 0.16, 0.15)
const FOG_COLOR: Color = Color(0.07, 0.07, 0.09)

## Откуда рыбки пришли (fish) и на что ушли (spend) — словами для взрослого. Незнакомый ключ
## пишется как есть.
const FISH_WORDS: Dictionary = {
	"dawn": "рассвет", "quest": "задания жителей", "neighbour": "Пушок", "lock": "замок жителя",
	"muro": "мурозавр", "volcano": "вулкан", "star": "падающая звезда", "chapter": "звёзды главы", "bird": "птицы",
	"worm": "Большой червь", "ninja": "ниндзя", "shadow": "тени", "raid": "отбил налёт", "back": "отбил у тени",
	"fountain": "фонтан", "bucket": "рыбка из ведра", "secret": "секретики", "catch": "рыбалка",
	"rod": "удочка-место", "fisher": "улов работника мимо копилки", "stall": "прилавок", "mail": "почта",
	"pail": "из копилки", "statue_back": "памятник снят", "rental": "свой прокат", "lap": "облёт", "net": "от хозяина сервера",
	"pail_in": "в копилку", "statue": "памятник", "pond": "рыбки в пруд", "rent": "прокат", "shop": "лавки города", "kit": "детали схем", "cargo": "груз котолёта", "skill": "навыки", "": "неизвестно",
}
## Шаги сквозной истории (story) — словами для взрослого. Незнакомый ключ пишется как есть.
const STORY_WORDS: Dictionary = {
	"knock": "услышал стук снизу", "answer": "ответил на стук", "gift": "взял росток из-под колокольчика",
	"lamp": "мигнул лампой — и снизу ответили", "glint": "посветил на озеро — лапа ловила зайчика",
	"grove": "дал роще первое имя", "paw_return": "вернулся к лапе и позвал рощу",
	"grove_piano": "сыграл имя рощи на мяу-пианино",
	"star_word": "дал имя новой вещи за озером", "word_piano": "сыграл новое имя на мяу-пианино",
	"star_dream": "услышал, как Гость во сне зовёт рощу",
	"meeting_place": "встретил семёрку у рощи", "meeting_gift": "оставил семечко следующему гостю",
	"answer_back": "допел имя в телескопе", "answer_wave": "увидел, как машет лапа",
	"roll_call": "услышал перекличку Первой семёрки", "kitten_song": "услышал, как котёнок запел сам",
	"eighth": "стал восьмым на перекличке",
}
## То же самое снова не позже чем через столько секунд — серия: вторая строка не нужна, сколько
## всего — в строке минуты. В записи ребёнка 21.12.2026 динамит занял больше ста строк подряд.
const BUILD_RUN_SEC: float = 10.0
## Рыбки в копилку и обратно (и снятый памятник) — не доход и не трата: в сводке они отдельно.
const FISH_MOVED: Array[String] = ["pail", "pail_in", "statue_back"]

## Чей дневник (Player): события других героев сюда не идут.
var hero = null
## Секунд записи (время игры, без пауз и прыжков) — его даёт владелец дневника (tick).
var t: float = 0.0
## Строки событий, которые владелец ещё не забрал: [время, строка].
var out: Array = []
## Секунды по занятиям, местам, окнам; глубже всего в пещере (клеток под травой).
var activity_sec: Dictionary = {}
var area_sec: Dictionary = {}
var window_sec: Dictionary = {}
var deepest: int = 0
## Счёт за всё время: вид события → {имя → сколько}. Разговоры — {имя → сколько раз}.
var totals: Dictionary = {}
var talked: Dictionary = {}
## Впервые в лапах: [время, имя]. Впервые сделал — имена.
var firsts: Array = []
var _crafted_once: Dictionary = {}
## Что поставил последним и когда: серия одного и того же — одна строка (BUILD_RUN_SEC).
var _built: String = ""
var _built_t: float = 0.0
## Путь (клетки) и метки на карте: [клетка, "death" | "build"].
var trail: PackedVector2Array = PackedVector2Array()
var marks: Array = []
## Клеток пройдено за всё время.
var walked: float = 0.0
## Самое долгое занятие подряд: [занятие, секунд, с какой секунды записи].
var longest: Array = ["", 0.0, 0.0]
## Гибели по причинам (ключи могилки: fall, lava, drown, shadow, ninja, worm, giant, "").
var deaths_by: Dictionary = {}

## Рыбки по дням: [день, пришло, ушло, в кошельке к концу, хозяйство словами]; день ещё идёт —
## в _day_fish: {"fish": {откуда → сколько}, "spend": {на что → сколько}}.
var fish_days: Array = []
var _day_fish: Dictionary = {"fish": {}, "spend": {}}

var _minute: Dictionary = {}
var _minute_walk: float = 0.0
var _minute_window: float = 0.0
var _minute_area: Dictionary = {}
var _minute_no: int = 0
var _sec_acc: float = 0.0
var _sec_flags: Dictionary = {}
var _sec_from: Vector2 = Vector2.INF
var _area: String = ""
var _area_next: String = ""
var _area_next_t: float = 0.0
var _trail_t: float = 0.0
var _run: Array = ["", 0.0, 0.0]


## Событие героя p — дневникам этого героя.
static func act(p, kind: String, what: Variant = 0, count: int = 1) -> void:
	if listeners.is_empty() or p == null:
		return
	for d in listeners:
		if d != null and d.hero == p:
			d.note(kind, what, count)


## Свой герой заплатил n рыбок за what (FISH_WORDS); вернули — n с минусом. Звать из того, что видит
## Game (герой, окна), но не из основы (Atelier, Skills, Profile): дневнику нужна вся игра, и из основы
## выходит кольцо загрузки — у Tr не создаётся разбор строк (llm_smoke).
static func paid(n: int, what: String) -> void:
	if n != 0 and not listeners.is_empty():
		act(Game.local_player, "spend", what, n)


func start() -> void:
	if not listeners.has(self):
		listeners.append(self)


func stop() -> void:
	listeners.erase(self)


## Событие: в счёт минуты и всего времени, заметное — сразу строкой (out).
func note(kind: String, what: Variant, count: int = 1) -> void:
	var name: String = _name_of(kind, what)
	match kind:
		"hurt":
			_sec_flags["в бою"] = true
			return
		"doze":
			_say("мир встал: по герою ударили, а нажатий не было %d с" % int(what))
			return
		"kill":
			_sec_flags["в бою"] = true
		"craft":
			_sec_flags["мастерил"] = true
			if not _crafted_once.has(name):
				_crafted_once[name] = true
				_say("впервые сделал: %s" % name)
		"place", "plant":
			_sec_flags["строил"] = true
		"build":
			_sec_flags["строил"] = true
			if name != _built or t - _built_t > BUILD_RUN_SEC:
				_say("поставил: %s" % name)
			_built = name
			_built_t = t
			_mark("build")
		"dig", "chop":
			_sec_flags["копал"] = true
		"talk":
			talked[name] = int(talked.get(name, 0)) + 1
			_say("поговорил: %s" % name)
			return
		"cargo":
			_say("сложил груз на склад: %s ×%d" % [name, count])
		"teach":
			_say("научил работника: %s" % name)
		"feast":
			_say("устроил праздник двора")
		"read":
			_say("прочитал: %s" % name)
		"full":
			_say("рюкзак полон")
		"story":
			_say("история: %s" % name)
		"spend":
			if count > 0 and String(what) not in FISH_MOVED:
				_say("потратил рыбок: %d — %s" % [count, name])
	var bags: Array = [_minute, totals]
	if kind == "fish" or kind == "spend":
		bags.append(_day_fish)
	for bag in bags:
		var per: Dictionary = bag.get(kind, {})
		per[name] = int(per.get(name, 0)) + count
		if int(per[name]) == 0:
			per.erase(name)   # покупку вернули
		bag[kind] = per


## День кончился (или запись закрывают — done = false): строка о рыбках за него и место в сводке.
## purse — сколько сейчас в кошельке, farm — книга хозяйства словами ("" — хозяйства нет).
func close_day(day: int, purse: int, farm: String = "", done: bool = true) -> String:
	var came: Dictionary = _day_fish["fish"]
	var gone: Dictionary = _day_fish["spend"]
	_day_fish = {"fish": {}, "spend": {}}
	fish_days.append(["%d%s" % [day, "" if done else " (не кончен)"], _sum(came), _sum(gone), purse, farm])
	var parts: PackedStringArray = PackedStringArray()
	if not came.is_empty():
		parts.append("пришло %d (%s)" % [_sum(came), _fish_list(came)])
	if not gone.is_empty():
		parts.append("ушло %d (%s)" % [_sum(gone), _fish_list(gone)])
	if parts.is_empty():
		parts.append("не приходили и не тратились")
	parts.append("в кошельке %d" % purse)
	if farm != "":
		parts.append("хозяйство: %s" % farm)
	return "**день %d%s**, рыбки: %s" % [day, " кончился" if done else "", " · ".join(parts)]


## Приходили ли и тратились ли рыбки с последнего close_day.
func day_has_fish() -> bool:
	return not _day_fish["fish"].is_empty() or not _day_fish["spend"].is_empty()


## Впервые в лапах (Inventory.item_first_seen).
func first_item(id: int) -> void:
	var name: String = DB.item_name(id)
	firsts.append([t, name])
	_say("впервые в лапах: %s" % name)


## Гибель героя — метка на карте и счёт по причине (строку пишет владелец: у него есть цель
## карточки).
func died(cause: String = "") -> void:
	deaths_by[cause] = int(deaths_by.get(cause, 0)) + 1
	_mark("death")


## Время записи дошло до now; window — открытое окно ("" — нет). Итог — строка минуты, если
## минута кончилась ("" — нет).
func tick(now: float, window: String) -> String:
	var dt: float = now - t
	t = now
	if dt <= 0.0 or hero == null or not is_instance_valid(hero):
		return ""
	var pos: Vector2 = hero.global_position
	if not _sec_from.is_finite():
		_sec_from = pos
	if window != "":
		window_sec[window] = float(window_sec.get(window, 0.0)) + dt
		_minute_window += dt
		_sec_flags["в окне"] = true
	if float(hero.get("mining_progress")) > 0.0:
		_sec_flags["копал"] = true
	_watch_area(dt)
	_trail_t -= dt
	if _trail_t <= 0.0:
		_trail_t = TRAIL_EVERY
		_trail_point()
	_sec_acc += dt
	var line: String = ""
	while _sec_acc >= 1.0:
		_sec_acc -= 1.0
		_close_second(pos)
		if int(t) / 60 > _minute_no:
			line = _close_minute()
	return line


## Время записи дошло до now, а игры перед глазами не было (окно в фоне): ни занятию, ни месту, ни
## окну это время не в счёт. По записи ребёнка (20.12) «в окне 97:14» и «небо 109:36» были
## свёрнутой игрой, а не занятием.
func skip(now: float) -> void:
	t = now
	_sec_acc = 0.0
	_sec_flags.clear()
	_sec_from = Vector2.INF


## Занятие прошедшей секунды — по старшинству (ACTIVITIES).
func _close_second(pos: Vector2) -> void:
	var cells: float = pos.distance_to(_sec_from) / float(World.TILE)
	_sec_from = pos
	walked += cells
	_minute_walk += cells
	if cells >= WALK_CELLS:
		_sec_flags["ходил"] = true
	var what: String = "стоял"
	for a in ACTIVITIES:
		if _sec_flags.has(a):
			what = a
			break
	_sec_flags.clear()
	activity_sec[what] = float(activity_sec.get(what, 0.0)) + 1.0
	var area: String = _area if _area != "" else area_of(hero)
	_minute_area[area] = int(_minute_area.get(area, 0)) + 1
	if what == String(_run[0]):
		_run[1] = float(_run[1]) + 1.0
	else:
		_run = [what, 1.0, t]
	if what != "стоял" and float(_run[1]) > float(longest[1]):
		longest = _run.duplicate()


## Строка минуты: где был больше всего и что делал. Ничего не делал — "" (простой пишет запись).
func _close_minute() -> String:
	_minute_no = int(t) / 60
	var parts: PackedStringArray = PackedStringArray()
	var area: String = _top_key(_minute_area)
	for kind in ["dig", "chop", "place", "build", "plant", "craft", "kill", "eat", "fish", "spend"]:
		var per: Dictionary = _minute.get(kind, {})
		if per.is_empty():
			continue
		parts.append(_kind_line(kind, per, TOP))
	if _minute_walk >= 10.0:
		parts.append("прошёл %s" % cells_words(int(_minute_walk), true))
	if _minute_window >= 1.0:
		parts.append("в окнах %d с" % int(_minute_window))
	_minute.clear()
	_minute_area.clear()
	_minute_walk = 0.0
	_minute_window = 0.0
	if parts.is_empty():
		return ""
	return "минута %d · %s · %s" % [_minute_no, area, " · ".join(parts)]


## «копал 14 (земля 9, камень 5)», «поставил: Печка», «сделал: доски ×8».
func _kind_line(kind: String, per: Dictionary, top: int) -> String:
	var sum: int = 0
	for k in per:
		sum += int(per[k])
	var list: String = _top_list(per, top)
	match kind:
		"dig":
			return "копал %d (%s)" % [sum, list]
		"chop":
			return "срубил %d (%s)" % [sum, list]
		"place":
			return "ставил %d (%s)" % [sum, list]
		"build":
			return "построил: %s" % list
		"plant":
			return "посадил: %s" % list
		"craft":
			return "сделал: %s" % list
		"kill":
			return "рассеял теней: %d" % sum
		"eat":
			return "съел: %s" % list
		"cargo":
			return "сложил на склад: %s" % list
		"teach":
			return "учил работников: %s" % list
		"feast":
			return "праздников двора: %d" % sum
		"read":
			return "прочитал: %s" % list
		"full":
			return "рюкзак полон: %d" % sum
		"story":
			return "история: %s" % list
		"fish":
			return "рыбки +%d (%s)" % [sum, _fish_list(per)]
		"spend":
			return "рыбок ушло %d (%s)" % [sum, _fish_list(per)]
	return "%s: %s" % [kind, list]


static func _sum(per: Dictionary) -> int:
	var n: int = 0
	for k in per:
		n += int(per[k])
	return n


## «рассвет 3, птицы 2» — все, больше всего сначала: для баланса нужен каждый источник.
static func _fish_list(per: Dictionary) -> String:
	var keys: Array = per.keys()
	keys.sort_custom(func(a, b) -> bool: return int(per[a]) > int(per[b]))
	var parts: PackedStringArray = PackedStringArray()
	for k in keys:
		parts.append("%s %d" % [String(k), int(per[k])])
	return ", ".join(parts)


## Где герой сейчас: двор у дерева, Мурград, дом, пещера, небо, луг — с краем, если не Мурра.
static func area_of(p) -> String:
	if p == null or not is_instance_valid(p) or World.surface.size() != World.W:
		return "—"
	if Game.in_mission():
		return "глава"
	if p.has_method("indoors") and bool(p.indoors()):
		return "в доме"
	var c: Vector2i = World.world_to_cell(p.global_position)
	var place: String = ""
	var v: Vector2i = World.village_cell
	var dx: int = c.x - v.x
	var dy: int = c.y - v.y
	if v.x >= 0 and dx >= World.VILLAGE_STREET_X.x - VILLAGE_PAD and dx <= World.VILLAGE_STREET_X.y + VILLAGE_PAD \
			and dy >= -VILLAGE_UP and dy <= VILLAGE_DOWN:
		place = "Мурград" if World.biome == Biomes.MEADOW else "деревня"
	elif World.yard_stands() and World.yard_home_rect(HomeYard.LIT_X).has_point(c):
		place = "двор у Большого дерева"
	else:
		var depth: int = c.y - World.surface[clampi(c.x, 0, World.W - 1)]
		if depth > CAVE_DEPTH:
			place = "пещера"
		elif depth < -SKY_HEIGHT:
			place = "небо"
		else:
			place = "луг" if World.biome == Biomes.MEADOW else "на поверхности"
	if World.biome != Biomes.MEADOW:
		return "%s · %s" % [Biomes.name_of(World.biome), place]
	return place


func _watch_area(dt: float) -> void:
	var now_area: String = area_of(hero)
	area_sec[now_area] = float(area_sec.get(now_area, 0.0)) + dt
	if now_area.ends_with("пещера"):
		var c: Vector2i = World.world_to_cell(hero.global_position)
		deepest = maxi(deepest, c.y - World.surface[clampi(c.x, 0, World.W - 1)])
	if _area == "":
		_area = now_area
		return
	if now_area == _area:
		_area_next = ""
		return
	if now_area != _area_next:
		_area_next = now_area
		_area_next_t = 0.0
		return
	_area_next_t += dt
	if _area_next_t >= AREA_HOLD:
		_area = now_area
		_area_next = ""
		var tail: String = ""
		if now_area.ends_with("пещера"):
			var c: Vector2i = World.world_to_cell(hero.global_position)
			tail = " (глубина %d)" % (c.y - World.surface[clampi(c.x, 0, World.W - 1)])
		_say("→ %s%s" % [now_area, tail])
		_trail_point()


func _trail_point() -> void:
	if trail.size() >= TRAIL_MAX or hero == null or not is_instance_valid(hero):
		return
	var c: Vector2i = World.world_to_cell(hero.global_position)
	var v: Vector2 = Vector2(c)
	if trail.is_empty() or trail[trail.size() - 1] != v:
		trail.append(v)


func _mark(kind: String) -> void:
	if hero != null and is_instance_valid(hero):
		marks.append([World.world_to_cell(hero.global_position), kind])


func _say(text: String) -> void:
	out.append([t, text])


func _name_of(kind: String, what: Variant) -> String:
	match kind:
		"dig":
			return Tr.lower(DB.tile_name(int(what)))
		"place", "build", "plant", "craft", "eat", "cargo":
			var n: String = DB.item_name(int(what))
			return n if kind == "build" else Tr.lower(n)
		"talk":
			return Village.shown_name(int(what))
		"teach":
			return Workers.worker_name(int(what))
		"read":
			var land: int = SevenLetters.land_of(int(what))
			if land < 0:
				return "глава %d" % (int(what) + 1)
			return "%s, кусочек %d" % [SevenLetters.TITLES[land], SevenLetters.part_of(int(what)) + 1]
		"kill":
			return "тень"
		"fish", "spend":
			return String(FISH_WORDS.get(String(what), String(what)))
		"story":
			return String(STORY_WORDS.get(String(what), String(what)))
	return str(what)


static func _top_key(d: Dictionary) -> String:
	var best: String = ""
	var most: float = -1.0
	for k in d:
		if float(d[k]) > most:
			most = float(d[k])
			best = String(k)
	return best


## «земля 9, камень 5» — самые частые сначала; одна штука — без «×1».
static func _top_list(per: Dictionary, top: int) -> String:
	var keys: Array = per.keys()
	keys.sort_custom(func(a, b) -> bool: return int(per[a]) > int(per[b]))
	var parts: PackedStringArray = PackedStringArray()
	for k in keys.slice(0, top):
		parts.append(String(k) if int(per[k]) == 1 else "%s ×%d" % [String(k), int(per[k])])
	if keys.size() > top:
		parts.append("ещё %d" % (keys.size() - top))
	return ", ".join(parts)


## «1 клетка», «3 клетки», «25 клеток»; walked — после «прошёл»: «21 клетку».
static func cells_words(n: int, walked_case: bool = false) -> String:
	var tail: int = n % 100
	var word: String = "клеток"
	if tail < 11 or tail > 14:
		match n % 10:
			1:
				word = "клетку" if walked_case else "клетка"
			2, 3, 4:
				word = "клетки"
	return "%d %s" % [n, word]


static func clock(sec: float) -> String:
	return "%d:%02d" % [int(sec) / 60, int(sec) % 60]


# ------------------------------------------------------------------ СВОДКА

## Одной строкой: чем больше всего занимался и самое долгое занятие подряд ("" — нечего сказать).
func headline() -> String:
	var all: float = 0.0
	for a in activity_sec:
		all += float(activity_sec[a])
	if all < 1.0:
		return ""
	var order: Array = activity_sec.keys().filter(func(a) -> bool: return a != "стоял")
	order.sort_custom(func(a, b) -> bool: return float(activity_sec[a]) > float(activity_sec[b]))
	if order.is_empty():
		return "стоял"
	var head: String = "больше всего — %s (%d %%)" % [order[0], int(round(100.0 * float(activity_sec[order[0]]) / all))]
	if order.size() > 1:
		head += " и %s (%d %%)" % [order[1], int(round(100.0 * float(activity_sec[order[1]]) / all))]
	if String(longest[0]) != "":
		head += "; дольше всего подряд — %s %s (с %s)" % [longest[0], clock(float(longest[1])), clock(float(longest[2]))]
	return head


## Дневник словарём — для файла сессий сервера (ServerDiary) и сводки по всем
## (tools/server/diary_report.py). Секунды — целые, имена — как в строках дневника.
func record() -> Dictionary:
	var acts: Dictionary = {}
	for a in activity_sec:
		acts[a] = int(round(float(activity_sec[a])))
	var areas: Dictionary = {}
	for k in area_sec:
		if float(area_sec[k]) >= 1.0:
			areas[k] = int(round(float(area_sec[k])))
	var fl: Array = []
	for f in firsts:
		fl.append([int(f[0]), String(f[1])])
	return {"sec": int(t), "activity": acts, "areas": areas, "did": totals.duplicate(true),
			"talked": talked.duplicate(), "firsts": fl, "deaths": deaths_by.duplicate(),
			"walked": int(walked), "deepest": deepest,
			"longest": [String(longest[0]), int(longest[1]), int(longest[2])]}

## Сводка для конца записи: на что ушло время, что делал, где был, с кем говорил, что впервые.
func summary_lines() -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	var all: float = 0.0
	for a in activity_sec:
		all += float(activity_sec[a])
	if all < 1.0:
		return lines
	var order: Array = activity_sec.keys()
	order.sort_custom(func(a, b) -> bool: return float(activity_sec[a]) > float(activity_sec[b]))
	var head: String = headline()
	if head != "" and head != "стоял":
		lines.append(Tr.cap(head) + ".")
		lines.append("")
	lines.append("### На что ушло время")
	lines.append("")
	lines.append("| занятие | время | доля |")
	lines.append("|---|---|---|")
	for a in order:
		var s: float = float(activity_sec[a])
		lines.append("| %s | %s | %d %% |" % [a, clock(s), int(round(100.0 * s / all))])
	lines.append("")
	var did: PackedStringArray = PackedStringArray()
	for kind in ["build", "place", "dig", "chop", "craft", "plant", "eat", "cargo", "read", "teach", "feast", "story", "full",
			"kill"]:
		var per: Dictionary = totals.get(kind, {})
		if not per.is_empty():
			did.append("- " + _kind_line(kind, per, TOP_SUMMARY))
	if not window_sec.is_empty():
		var wins: PackedStringArray = PackedStringArray()
		var wk: Array = window_sec.keys()
		wk.sort_custom(func(a, b) -> bool: return float(window_sec[a]) > float(window_sec[b]))
		for w in wk:
			wins.append("%s %s" % [w, clock(float(window_sec[w]))])
		did.append("- окна: " + ", ".join(wins))
	if walked >= 1.0:
		did.append("- прошёл %s" % cells_words(int(walked), true))
	if not did.is_empty():
		lines.append("### Что делал")
		lines.append("")
		lines.append_array(did)
		lines.append("")
	lines.append_array(fish_lines())
	if not area_sec.is_empty():
		lines.append("### Где был")
		lines.append("")
		lines.append("| место | время |")
		lines.append("|---|---|")
		var ak: Array = area_sec.keys()
		ak.sort_custom(func(a, b) -> bool: return float(area_sec[a]) > float(area_sec[b]))
		for k in ak:
			if float(area_sec[k]) >= 1.0:
				lines.append("| %s | %s |" % [k, clock(float(area_sec[k]))])
		if deepest > CAVE_DEPTH:
			lines.append("")
			lines.append("Глубже всего — %s под травой." % cells_words(deepest))
		lines.append("")
	if not talked.is_empty():
		lines.append("### С кем говорил")
		lines.append("")
		lines.append(_top_list(talked, 99))
		lines.append("")
	if not deaths_by.is_empty():
		var named: Dictionary = {}
		for c in deaths_by:
			named[PlaytestLog.cause_words(String(c))] = int(deaths_by[c])
		lines.append("### Гибели")
		lines.append("")
		lines.append(_top_list(named, 99))
		lines.append("")
	if not firsts.is_empty():
		lines.append("### Впервые в лапах")
		lines.append("")
		var fl: PackedStringArray = PackedStringArray()
		for f in firsts:
			fl.append("%s %s" % [clock(float(f[0])), String(f[1])])
		lines.append(" · ".join(fl))
		lines.append("")
	return lines


## «### Рыбки»: откуда пришли, на что ушли (копилка — отдельно: это перекладывание) и таблица дней.
func fish_lines() -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	if fish_days.is_empty():
		return lines
	lines.append("### Рыбки")
	lines.append("")
	var moved: PackedStringArray = PackedStringArray()
	for pair in [["fish", "заработал"], ["spend", "потратил"]]:
		var per: Dictionary = (totals.get(pair[0], {}) as Dictionary).duplicate()
		for key in FISH_MOVED:
			var word: String = String(FISH_WORDS[key])
			if per.has(word):
				moved.append("%s %d" % [word, int(per[word])])
				per.erase(word)
		lines.append("- %s: %d%s" % [pair[1], _sum(per), "" if per.is_empty() else " (%s)" % _fish_list(per)])
	if not moved.is_empty():
		lines.append("- переложил: %s" % ", ".join(moved))
	lines.append("")
	lines.append("| день | пришло | ушло | в кошельке | хозяйство |")
	lines.append("|---|---|---|---|---|")
	for d in fish_days:
		lines.append("| %s | %d | %d | %d | %s |" % [d[0], d[1], d[2], d[3], "—" if String(d[4]) == "" else String(d[4])])
	lines.append("")
	return lines


# ------------------------------------------------------------------ КАРТА ПУТИ

## Карта пути: мир вокруг пройденного (рамка с запасом), путь — от синего (начало) к красному
## (конец), начало — зелёный квадрат, погиб — красный крестик, поставил постройку — жёлтая точка.
## Неоткрытое — тёмное. null — пути нет.
func map_image() -> Image:
	if trail.is_empty() or World.tiles.size() != World.W * World.H or World.surface.size() != World.W:
		return null
	var r: Rect2i = Rect2i(Vector2i(trail[0]), Vector2i.ONE)
	for v in trail:
		r = r.expand(Vector2i(v))
	for m in marks:
		r = r.expand(m[0])
	r = r.grow(MAP_MARGIN)
	if r.size.x < MAP_MIN.x:
		r = r.grow_individual((MAP_MIN.x - r.size.x) / 2, 0, (MAP_MIN.x - r.size.x + 1) / 2, 0)
	if r.size.y < MAP_MIN.y:
		r = r.grow_individual(0, (MAP_MIN.y - r.size.y) / 2, 0, (MAP_MIN.y - r.size.y + 1) / 2)
	r = r.intersection(Rect2i(0, 0, World.W, World.H))
	if not r.has_area():
		return null
	var base: Image = Image.create_empty(r.size.x, r.size.y, false, Image.FORMAT_RGB8)
	var fog: bool = World.explored.size() == World.W * World.H
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var idx: int = y * World.W + x
			var col: Color = FOG_COLOR
			if not fog or World.explored[idx] != 0:
				var tid: int = int(World.tiles[idx])
				if tid == IDs.T.AIR:
					col = SKY_COLOR if y < World.surface[x] else CAVE_COLOR
				else:
					col = DB.tile_color(tid)
			base.set_pixel(x - r.position.x, y - r.position.y, col)
	var s: int = clampi(MAP_MAX_W / r.size.x, 2, 6)
	base.resize(r.size.x * s, r.size.y * s, Image.INTERPOLATE_NEAREST)
	var n: int = trail.size()
	for k in range(1, n):
		var col: Color = Color.from_hsv(lerpf(0.62, 0.0, float(k) / float(maxi(1, n - 1))), 0.85, 1.0)
		_line(base, Vector2i(trail[k - 1]) - r.position, Vector2i(trail[k]) - r.position, s, col)
	_dot(base, Vector2i(trail[0]) - r.position, s, Color(0.2, 0.95, 0.3), 2)
	for m in marks:
		var at: Vector2i = Vector2i(m[0]) - r.position
		if String(m[1]) == "death":
			_cross(base, at, s, Color(1.0, 0.15, 0.15))
		else:
			_dot(base, at, s, Color(1.0, 0.85, 0.2), 1)
	return base


## Отрезок по клеткам (Брезенхэм): в каждой клетке — квадратик в половину клетки.
static func _line(img: Image, a: Vector2i, b: Vector2i, s: int, col: Color) -> void:
	var d: Vector2i = (b - a).abs()
	var step: Vector2i = Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var err: int = d.x - d.y
	var c: Vector2i = a
	var guard: int = d.x + d.y + 2
	while guard > 0:
		guard -= 1
		_dot(img, c, s, col, 0)
		if c == b:
			break
		var e2: int = 2 * err
		if e2 > -d.y:
			err -= d.y
			c.x += step.x
		if e2 < d.x:
			err += d.x
			c.y += step.y


## Квадратик в клетке c: grow — на сколько клеток шире половины.
static func _dot(img: Image, c: Vector2i, s: int, col: Color, grow: int) -> void:
	var half: int = maxi(1, s / 2)
	var size: int = half + grow * s
	var at: Vector2i = c * s + Vector2i(s / 2, s / 2) - Vector2i(size / 2, size / 2)
	var rect: Rect2i = Rect2i(at, Vector2i(size, size)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	if rect.has_area():
		img.fill_rect(rect, col)


## Крестик в клетке c — на три клетки.
static func _cross(img: Image, c: Vector2i, s: int, col: Color) -> void:
	var mid: Vector2i = c * s + Vector2i(s / 2, s / 2)
	var reach: int = s * 2
	for k in range(-reach, reach + 1):
		for w in [0, 1]:
			for p in [mid + Vector2i(k + w, k), mid + Vector2i(k + w, -k)]:
				if p.x >= 0 and p.y >= 0 and p.x < img.get_width() and p.y < img.get_height():
					img.set_pixelv(p, col)

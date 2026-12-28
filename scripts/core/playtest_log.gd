class_name PlaytestLog
extends PlaytestFiles
## Запись живого прогона (#318, ADR-005 § 12.1): взрослый включает «Запись прогона»
## в настройках, даёт игру ребёнку и потом читает файл. Агент ребёнка не заменит —
## но протокол должен сниматься сам, без секундомера и без подсказок взрослого.
##
## Что пишется (user://playtest/<дата_время>.md, строка — событие, сразу на диск):
##   * старт: версия игры, край, день и номер мира, режим, глава, сеть (клиент чьего сервера, хост),
##     экран, касания;
##   * окно игры ушло в фон и вернулось — сколько простояло (простоем это не считается);
##   * мастерская ↔ обычная игра: в мастерской целей и обучения нет — их и в записи нет;
##   * каждая новая цель карточки и подсказка под ней — где ребёнок был и что читал; карточка
##     откатилась к прежней цели и держится RETURN_SEC — «снова цель»; в конце — сколько секунд
##     висела каждая;
##   * простой: ни одного нажатия ≥ IDLE_SEC при живой игре — «скучал или потерялся»;
##   * гибель, итог главы и звёзды, перезапуск главы;
##   * свободная игра: первое волокно, налёты (фаза 1–3), что помято и чинил ли это игрок;
##   * только при запуске взрослым с --playtest: после второго налёта помощь по мастерской
##     прячется на HIDE_SEC (протокол #318), и пишется, что ребёнок сам построил за это время.
##     Запись, включённая настройкой, в игру не вмешивается — только смотрит (#1516).
## Сводка в конце файла: длина, целей, простоев и самый долгий, гибелей.
##
## Дневник (#1479, PlayDiary): что ребёнок делал и где был — чтобы понять ход его мыслей и что
## ему интересно. Сразу строкой — что поставил, что впервые сделал и впервые взял в лапы, с кем
## говорил, куда ушёл (двор, Мурград, дом, пещера и глубина, небо, другой край), в каком окне
## сколько просидел; раз в минуту — где был и что делал («копал 14 (земля 9, камень 5) · ставил
## 22 · прошёл 96 клеток»). В конце — сводка дневника (на что ушло время, что делал, где был, с
## кем говорил, что впервые) и карта пути рядом с файлом: <запись>_map.png.
##
## Рыбки (#1516): на рассвете — строка о прошедшем дне (откуда пришли, на что ушли, сколько в
## кошельке, что заработало и потеряло хозяйство), в конце — итог и таблица дней. По ней баланс
## первых дней (docs/economy.md) сверяют с тем, как играет ребёнок.
##
## Протокол читает взрослый — строки файла не переводятся (tools/i18n/extract.py, SKIP_FILES).

## Столько секунд без единого нажатия — простой (живой игрок, не бот: порог выше, чем
## «ожидание без дела» § 12.1, чтобы не ловить чтение карточки).
const IDLE_SEC: float = 20.0
## Протокол #318 (hides_help): после второго налёта помощь скрыта две минуты.
const HIDE_SEC: float = 120.0
## Время игры за кадр прыгнуло больше чем на столько секунд (или назад) — загрузили
## сохранение со своим временем или начали заново: протокол считает от этого места. Запись
## ребёнка (#1473) начиналась с «28:02» и «снова играет после 1684 с простоя», а итог звал
## одиннадцать минут игры сорока: время пришло из файла.
const JUMP_SEC: float = 5.0
## Карточка вернулась к цели, о которой уже писали, и держится столько секунд — строка «снова
## цель». Без неё запись ребёнка 21.12.2026 говорила неправду: «Сделай доску склада» будто висела
## 14 минут, а карточка через 2:44 откатилась на «Собери брёвна». Короче — мелькание «цель ↔ как».
const RETURN_SEC: float = 20.0
## После рассвета строка о прошедшем дне ждёт столько секунд: награда за ночь и книга хозяйства
## клиенту сети приходят пакетами чуть позже.
const DAY_HOLD: float = 2.0
## Сколько целей называет сводка «Сколько висела каждая цель».
const HELD_TOP: int = 12
## Отчего погиб котик (Player.death_cause, те же ключи, что у могилки) — словами (#1477).
const CAUSE_WORDS: Dictionary = {
	"fall": "упал с высоты",
	"lava": "лава",
	"drown": "утонул",
	"shadow": "тени",
	"ninja": "ниндзя",
	"worm": "Большой червь",
	"giant": "Большой Мур",
	"": "причина неизвестна",
}
## Что сделал налёт (Game.raid_damage) — словами для взрослого, а не ключом сохранения.
const DAMAGE_WORDS: Dictionary = {
	"": "цело",
	"device": "тени сломали постройку — чинить камнем или хламом",
	"section": "тени снесли участок стены — встанет за сутки",
}

## Папка этой записи: у проверок — своя (ScenarioBase.playtest_log), чтобы не сорить в записях ребёнка.
var dir: String = DIR
var path: String = ""
var _f: FileAccess = null
var _t0: float = 0.0
var _last_input: float = 0.0
var _idle_logged: bool = false
var _card: String = ""
var _tut: String = ""
var _dead: bool = false
var _result: int = -1
var _flight_stage: int = -1
var _raid_phase: int = 0
var _raid_seen: int = 0
## Что помял последний налёт и ещё не починено: вид («» — нечего ждать), клетка и мир, где она стоит.
var _dent_kind: String = ""
var _dent: Vector2i = Vector2i(-1, -1)
var _dent_world: int = 0
var _hide_until: float = -1.0
## Прятать ли помощь после второго налёта: прогон ведёт взрослый (--playtest). В игре ребёнка
## 21.12.2026 её прятала и настройка «Запись прогона», а сохранение в эти минуты теряло её насовсем.
var hides_help: bool = flagged()
var _machines: Dictionary = {}
var _fiber: bool = false
var _last_time: float = 0.0
## Карточки, о которых уже писали: текст → «сколько есть» в той строке. Карточка ходит по
## кругу между целью и подсказкой «как» (у дерева — «Зажми левую кнопку мыши на стволе»): в
## записи ребёнка пятьдесят «целей» за одиннадцать минут были двумя (#1473). Строка — когда
## карточка новая или у неё сменился счёт.
var _cards: Dictionary = {}
## О какой карточке последняя строка записи и сколько секунд игры подряд висит нынешняя (_card).
var _card_line: String = ""
var _card_sec: float = 0.0
## Сколько секунд игры карточка висела и сколько раз появлялась: текст → [секунды, разы]. Окно в
## фоне и мастерская не в счёт.
var held: Dictionary = {}
## Окно игры в фоне (свернули, переключились, экран заблокирован; телефон увёл игру) — с какой
## секунды записи (−1 — игра перед глазами) и сколько всего так простояла (#1514): «ушёл в другое
## окно» и «скучал за игрой» — разные вещи.
var _away_from: float = -1.0
## То же часами компьютера, мс: пока окна нет, одиночный мир стоит (FocusHold), и время игры
## отсутствия не покажет.
var _away_ms: int = 0
## Шла ли в прошлом кадре мастерская (Game.creative).
var _workshop: bool = false
var away_total: float = 0.0
var aways: int = 0
## Дневник своего героя (#1479) и окно, открытое сейчас («» — нет), — с какой секунды.
var diary: PlayDiary = PlayDiary.new()
var _diary_hero = null
var _win: String = ""
var _win_since: float = 0.0
## День, чьи рыбки сейчас считаются (0 — игра ещё не началась), и когда пора его закрыть (−1 — идёт).
var _fish_day: int = 0
var _fish_due: float = -1.0
## Сводка.
var goals: int = 0
var idles: int = 0
var idle_max: float = 0.0
var deaths: int = 0


## Включена ли запись: флаг --playtest или настройка профиля. Процесс без окна настройку не слушает:
## игрока у него нет. 25.12.2026 сетевая проверка поднимала сервер из исходников, он читал профиль
## ребёнка и клал пустые записи «простой ≥ 20 с» рядом с его играми.
static func wanted(windowless: bool = DisplayServer.get_name() == "headless") -> bool:
	return flagged() or (not windowless and Profile.read_playtest())


## Игру запустил взрослый с --playtest: прогон по протоколу #318, а не обычная игра.
static func flagged() -> bool:
	return OS.get_cmdline_user_args().has("--playtest") or OS.get_cmdline_args().has("--playtest")


func _ready() -> void:
	add_to_group("playtest_log")
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(dir)
	path = dir + Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_") + ".md"
	_f = FileAccess.open(path, FileAccess.WRITE)
	_t0 = Game.game_time
	_last_time = Game.game_time
	_last_input = _now()
	var m = Game.mission
	_workshop = Game.creative
	var mode: String = "мастерская (всё есть, целей и налётов нет)" if _workshop else "свободная игра"
	if m != null and is_instance_valid(m):
		mode = "глава «%s»" % String(m.title)
	_line("# Прогон %s" % Time.get_datetime_string_from_system(false, true))
	_line("")
	# Какой версией играли и в каком мире. 28.12.2026 по записям ребёнка было не узнать, дошло ли до него
	# исправление, а его мир приходилось искать по времени файла.
	_line("- игра: версия %s; %s" % [Profile.build_version(), world_words()])
	var net: String = net_words()
	if net != "":
		mode += "; " + net
	_line("- режим: %s; экран %s; касания: %s; размер интерфейса %d %%" % [mode,
			str(get_viewport().get_visible_rect().size), "да" if UI.touch_on else "нет",
			int(round(UI.ui_scale * 100.0))])
	_line("- что делал — строками «минута N» ниже; сводка дневника и карта пути — в конце (#1479)")
	_line("")
	_line("| время | событие |")
	_line("|---|---|")
	diary.start()
	tree_exiting.connect(_summary)


func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch \
			or event is InputEventScreenDrag or event is InputEventJoypadButton:
		if event.is_pressed() or event is InputEventScreenDrag:
			var idle: float = _now() - _last_input
			if _idle_logged:
				_event("снова играет после %.0f с простоя" % idle)
			_last_input = _now()
			_idle_logged = false


func _process(_delta: float) -> void:
	if _f == null:
		return
	_watch_clock()
	_watch_workshop()
	_watch_diary()
	var hud = UI.hud
	if hud != null and not _workshop:
		var c: String = String(hud.get("card_text"))
		if c != _card and c != "":
			note_card(c, int(hud.get("card_have")), int(hud.get("card_need")))
		elif c != "" and c != _card_line and _card_sec >= RETURN_SEC:
			_cards[c] = int(hud.get("card_have"))
			_card_line = c
			_event("снова цель: «%s» %d/%d" % [c, int(hud.get("card_have")), int(hud.get("card_need"))])
		var tut: String = String(hud.get("tutorial_text"))
		# Только то, что игрок видит: в свободной игре шаг обучения считается, но карточку ведёт котолёт.
		if tut != _tut and tut != "" and hud.tutorial_seen():
			_tut = tut
			_event("подсказка: %s" % tut)
	_watch_idle()
	_watch_player()
	_watch_mission()
	_watch_free()
	_watch_fish()


## Рыбки по дням: рассвет — строка о прошедшем дне; загрузили другой день — строка о том, что было
## до загрузки, если рыбки приходили или тратились. Мастерская и главы дней не считают.
func _watch_fish() -> void:
	if _workshop or Game.in_mission() or Game.player == null or not is_instance_valid(Game.player):
		return
	var day: int = Game.day_number
	if _fish_day == 0:
		_fish_day = day
	if day == _fish_day:
		_fish_due = -1.0
		return
	if day != _fish_day + 1:
		if diary.day_has_fish():
			_event(diary.close_day(_fish_day, Game.wallet(), "", false))
		_fish_day = day
		_fish_due = -1.0
		return
	if _fish_due < 0.0:
		_fish_due = _now() + DAY_HOLD
	elif _now() >= _fish_due:
		_event(diary.close_day(_fish_day, Game.wallet(), farm_words(Game.player, "was")))
		var fair: String = fair_words(Game.player)
		if fair != "":
			_event(fair)
		_fish_day = day
		_fish_due = -1.0


## Книга хозяйства героя за день словами: «прилавок 14, почта 15, работникам 8, украли 3; в
## копилках 18». part — «was» (вчера) или «now». "" — хозяйство ничего не делало и в копилках пусто.
static func farm_words(hero, part: String) -> String:
	if hero == null or not is_instance_valid(hero):
		return ""
	var led: Dictionary = Farm.ledger_of(hero)
	var a: Array = led.get(part, [])
	if a.size() < Farm.LED_KEYS.size():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	for pair in [["прилавок", int(a[Farm.LED_STALL])], ["почта", int(a[Farm.LED_MAIL])], ["рыбалка", int(a[Farm.LED_FISH])],
			["работникам", int(a[Farm.LED_PAY])], ["украли", Farm.led_losses(led, part)]]:
		if int(pair[1]) > 0:
			parts.append("%s %d" % [pair[0], int(pair[1])])
	var saved: int = FishPail.treasury(WormPets.uid_of(hero))
	if parts.is_empty() and saved == 0:
		return ""
	return "%s; в копилках %d" % ["без дела" if parts.is_empty() else ", ".join(parts), saved]


## Ярмарка соседей на рассвете: «ярмарка: 28 очков за последнюю смену, место 2 из 4, флажков 1». Ребёнок
## спросил, почему у него нет очков (23.12.2026), а запись о ярмарке молчала. "" — ярмарки тут нет.
static func fair_words(hero) -> String:
	if hero == null or not is_instance_valid(hero) or not Game.fair.available():
		return ""
	var me: Dictionary = Game.fair.view(hero)
	if me.is_empty():
		return "ярмарка: двор в неё ещё не вошёл"
	var own: Array = me["history"]
	if own.is_empty():
		return "ярмарка: полных смен ещё не было"
	var place: int = 1
	for row in me["rows"]:
		if int(row["id"]) != int(me["id"]) and Game.fair.rating(row["history"]) > Game.fair.rating(own):
			place += 1
	return "ярмарка: очков за последнюю смену %d, место %d из %d, флажков %d" % [int(own.back()), place,
			me["rows"].size(), int(me["flags"])]


## Мастерская началась или кончилась (загрузили, «Играть на этой карте», вернулись в редактор).
## Карточка в ней пуста, и старая цель оставалась подписью простоя и гибели: три записи ребёнка
## 20.12 стояли под «Поставь горелку 0/1», которой на экране не было.
func _watch_workshop() -> void:
	if Game.creative == _workshop:
		return
	_workshop = Game.creative
	_card = ""
	_card_line = ""
	_tut = ""
	_event("мастерская: всё есть, целей и налётов нет" if _workshop else "обычная игра: снова цели и налёты")


## Где застали простой или гибель: цель карточки или мастерская.
func _where() -> String:
	return "в мастерской" if _workshop else "на «%s»" % _card


## Карточка сменилась на c: строка — если такой ещё не было или у неё другой счёт.
func note_card(c: String, have: int, need: int) -> void:
	_card = c
	_card_sec = 0.0
	if not held.has(c):
		held[c] = [0.0, 0]
	held[c][1] = int(held[c][1]) + 1
	if _cards.has(c) and int(_cards[c]) == have:
		return
	if not _cards.has(c):
		goals += 1
	_cards[c] = have
	_card_line = c
	_event("цель: «%s» %d/%d" % [c, have, need])


## Дневник (#1479): свой герой, открытое окно, время записи — строки событий и минут.
func _watch_diary() -> void:
	var p = Game.player
	if p != _diary_hero and p != null and is_instance_valid(p):
		_diary_hero = p
		diary.hero = p
		var inv = p.get("inv")
		if inv != null and inv.has_signal("item_first_seen") \
				and not inv.item_first_seen.is_connected(diary.first_item):
			inv.item_first_seen.connect(diary.first_item)
	if _away_from >= 0.0:
		diary.skip(_now())
		return
	var win: String = window_name()
	if win != _win:
		if _win != "" and _now() - _win_since >= PlayDiary.WINDOW_LINE_SEC:
			_event("окно «%s» — %s" % [_win, PlayDiary.clock(_now() - _win_since)])
		_win = win
		_win_since = _now()
	var minute: String = diary.tick(_now(), win)
	for e in diary.out:
		_event(String(e[1]))
	diary.out.clear()
	if minute != "":
		_event(minute)


## Какое окно открыто ("" — никакое): рюкзак или сундук, журнал, склад, телескоп, схемы…
static func window_name() -> String:
	if UI.panel != null and UI.panel.visible:
		return "сундук" if UI.panel.chest != null else "рюкзак"
	for pair in [["journal", "журнал"], ["storage", "склад"], ["telescope", "телескоп"], ["schemes", "схемы"],
			["neuron", "нейрон"], ["screen", "экран"], ["clockwork", "пульт"], ["sample", "образец"], ["chat", "чат"]]:
		var w = UI.get(String(pair[0]))
		if w != null and is_instance_valid(w) and bool(w.visible):
			return String(pair[1])
	var m = Game.mission
	if Game.first_flight() and m != null and is_instance_valid(m) and String(m.opened) != "":
		return "станция главы"
	return ""


## Время игры прыгнуло (JUMP_SEC): прыжок не время игры и не простой. Сдвигается только начало
## отсчёта — время записи идёт дальше без скачка, а простой остаётся каким был: нажатий как не
## было, так и нет. Раньше прыжок заново взводил «простой» — у клиента сети часы подтягиваются к
## хосту каждым его пакетом, и в записи ребёнка (#1514) было 31 «простой» подряд без единого
## «снова играет».
func _watch_clock() -> void:
	var t: float = Game.game_time
	var step: float = t - _last_time
	_last_time = t
	if step > JUMP_SEC or step < 0.0:
		_t0 += step
		if step > JUMP_SEC or not Net.is_client():
			_dent_kind = ""   # мир загрузили: про вмятину в нём запись ничего не знает
	else:
		hold_card(step)


## Карточка провисела ещё sec секунд игры: в счёт её цели. Карточки на экране нет (спрятана,
## экран итога) — не считаем.
func hold_card(sec: float) -> void:
	if _card == "" or _workshop or _away_from >= 0.0 or not held.has(_card):
		return
	var hud = UI.hud
	if hud != null and String(hud.get("card_text")) != _card:
		return
	_card_sec += sec
	held[_card][0] = float(held[_card][0]) + sec


## Строки сводки «сколько висела каждая цель», дольше всех — первой: «- «Собери брёвна» — 41:20
## (3 раза)». Цели короче секунды не называем.
func held_lines() -> PackedStringArray:
	var names: Array = held.keys().filter(func(c: String) -> bool: return float(held[c][0]) >= 1.0)
	names.sort_custom(func(a: String, b: String) -> bool: return float(held[a][0]) > float(held[b][0]))
	var out: PackedStringArray = []
	for c in names.slice(0, HELD_TOP):
		var n: int = int(held[c][1])
		out.append("- «%s» — %s (%d %s)" % [c, PlayDiary.clock(float(held[c][0])), n,
				Tr.n_source(n, ["раз", "раза", "раз"])])
	if names.size() > HELD_TOP:
		out.append("- и ещё целей: %d" % (names.size() - HELD_TOP))
	return out


func _watch_idle() -> void:
	if get_tree().paused or Game.state != Game.State.PLAYING or _away_from >= 0.0:
		_last_input = _now()
		return
	var idle: float = _now() - _last_input
	if idle >= IDLE_SEC and not _idle_logged:
		_idle_logged = true
		idles += 1
		_event("**простой ≥ %d с** %s" % [int(IDLE_SEC), _where()])
	if _idle_logged:
		idle_max = maxf(idle_max, idle)


func _watch_player() -> void:
	var p = Game.player
	if p == null or not is_instance_valid(p):
		return
	var dead: bool = bool(p.get("dead"))
	if dead and not _dead:
		deaths += 1
		diary.died(String(p.get("death_cause")))
		_event("**гибель** %s — %s" % [_where(), cause_words(String(p.get("death_cause")))])
	_dead = dead


func _watch_mission() -> void:
	var m = Game.mission
	if m == null or not is_instance_valid(m):
		return
	if Game.first_flight() and m.stage != _flight_stage and m.result == Mission.Result.RUNNING:
		_flight_stage = m.stage
		_event("Глава %d, эпизод %d. %s (%.0f с от начала главы)" % [m.chapter,m.stage+1,m.stage_title,m.elapsed_sec()])
	var r: int = int(m.result)
	if r == _result:
		return
	_result = r
	if r == Mission.Result.WON:
		_event("**глава пройдена** за %.0f с, звёзд %d из 3, гибелей %d" % [float(m.elapsed_sec()),
				int(m.stars), int(m.deaths)])
	elif r == Mission.Result.LOST:
		_event("**глава провалена**: %s" % String(m.result_text))


## Свободная игра: первое волокно, налёты, скрытая помощь после второго и постройки.
func _watch_free() -> void:
	if Game.in_mission():
		return
	if not _fiber and bool(Game.guide_fiber):
		_fiber = true
		_event("**первое волокно** (первый выпуск мастерской)")
	var ph: int = int(Game.raid_phase)
	if ph != _raid_phase:
		_raid_phase = ph
		match ph:
			1:
				_raid_seen += 1
				_event("налёт %d: предупреждение" % _raid_seen)
			2:
				_event("налёт %d: идёт" % _raid_seen)
			3:
				_event("налёт %d: итог — %s" % [_raid_seen, damage_words(String(Game.raid_damage))])
				_note_dent()
				if hides_help and _raid_seen == 2 and _hide_until < 0.0:
					_hide_until = _now() + HIDE_SEC
					if not bool(Game.help_hidden):
						Game.help_hidden = true
						Game.help_borrowed = true
					_snapshot_machines()
					_event("помощь скрыта на %d с (протокол #318) — что ребёнок строит сам:" % int(HIDE_SEC))
	_watch_dent()
	if _hide_until > 0.0:
		_note_builds()
		if _now() >= _hide_until:
			_hide_until = 0.0
			_give_help_back()
			_event("помощь снова видна")


## Какую постройку помяли тени — по имени. «Тени сломали постройку» стояло в девятнадцати итогах из
## двадцати в записях ребёнка (декабрь 2026), а что именно и чинил ли он это, по ним было не узнать.
func _note_dent() -> void:
	_dent_kind = Threat._raid_hit_kind() if String(Game.raid_damage) == "device" else ""
	if _dent_kind == "":
		return
	_dent = Game.raid_target
	_dent_world = World.world_seed
	_event("— помято: %s" % machine_words(_dent_kind))


## Починил или убрал — строка. Улетел в другой край — постройка ждёт дома, и запись ждёт вместе с ней.
func _watch_dent() -> void:
	if _dent_kind == "" or World.world_seed != _dent_world:
		return
	var m = World.machines.get(_dent)
	var here: bool = is_instance_valid(m) and String(m.get("kind")) == _dent_kind
	if here and bool(m.get("raid_stopped")):
		return
	_event(("— починено после налёта: %s" if here else "— помятое налётом убрано: %s") % machine_words(_dent_kind))
	_dent_kind = ""


## Вернуть помощь, которую спрятала запись. Загрузили мир или игрок сам нажал «?» или «Скрыть» —
## возвращать нечего (Game.help_borrowed снят).
func _give_help_back() -> void:
	if Game.help_borrowed:
		Game.help_borrowed = false
		Game.help_hidden = false


func _snapshot_machines() -> void:
	_machines.clear()
	for c in World.machines:
		_machines[c] = true


func _note_builds() -> void:
	for c in World.machines:
		if _machines.has(c):
			continue
		_machines[c] = true
		var m = World.machines[c]
		if is_instance_valid(m):
			_event("— сам поставил: %s" % machine_words(String(m.get("kind"))))


## Причина гибели словами (CAUSE_WORDS); незнакомый ключ — как есть.
static func cause_words(cause: String) -> String:
	return String(CAUSE_WORDS.get(cause, cause))


## Итог налёта словами (DAMAGE_WORDS); незнакомый ключ — как есть.
static func damage_words(dmg: String) -> String:
	return String(DAMAGE_WORDS.get(dmg, dmg))


## Постройка словами: имя её предмета («Нора червя»), а не имя класса («WormBurrow»).
static func machine_words(kind: String) -> String:
	var item: int = MachineBase.machine_item_id(kind)
	return kind if item == IDs.I.NONE else DB.item_name(item)


func _summary() -> void:
	if _f == null:
		return
	_give_help_back()
	_line("")
	if _away_from >= 0.0:
		away_total += _away_sec()
	var away: String = "" if aways == 0 else ", окно в фоне %d %s (%s)" % [aways,
			Tr.n_source(aways, ["раз", "раза", "раз"]), PlayDiary.clock(away_total)]
	_line("Итог: %.0f с игры, целей %d, простоев ≥ %d с — %d (самый долгий %.0f с), гибелей %d%s." % [
			_now(), goals, int(IDLE_SEC), idles, idle_max, deaths, away])
	var goal_lines: PackedStringArray = held_lines()
	if not goal_lines.is_empty():
		_line("")
		_line("## Сколько висела каждая цель")
		_line("")
		for l in goal_lines:
			_line(l)
	# День, на котором запись закрыли: рыбки за него — тоже в таблицу.
	if _fish_day > 0 and not _workshop:
		diary.close_day(_fish_day, Game.wallet(), "", false)
	# Сводка дневника и карта пути (#1479).
	var extra: PackedStringArray = diary.summary_lines()
	if not extra.is_empty():
		_line("")
		_line("## Дневник: что ребёнок делал")
		_line("")
		for l in extra:
			_line(l)
	var map_path: String = write_map()
	if map_path != "":
		_line("")
		_line("![Путь котика: от синего к красному; зелёный — начало, крестик — гибель, жёлтое — постройки](%s)"
				% map_path.get_file())
	diary.stop()
	_f.close()
	_f = null


## Карта пути рядом с записью: <запись>_map.png (PlayDiary.map_image). Итог — путь к файлу,
## "" — пути ещё нет. Пишется и когда игру уводят в фон: телефон может её там и закрыть.
func write_map() -> String:
	var img: Image = diary.map_image()
	if img == null or path == "":
		return ""
	var map_path: String = path.get_basename() + "_map.png"
	return map_path if img.save_png(map_path) == OK else ""


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if _f != null:
			write_map()
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		went_away()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		came_back()


## Окно игры ушло в фон: строка один раз, простой не копится до возвращения.
func went_away() -> void:
	if _f == null or _away_from >= 0.0:
		return
	_away_from = _now()
	_away_ms = Time.get_ticks_msec()
	aways += 1
	_event("окно игры в фоне (свернули, переключились или заблокировали экран)")


## Сколько окна уже нет: по часам компьютера, а в сети и при ускорении — по времени игры.
func _away_sec() -> float:
	return maxf(_now() - _away_from, float(Time.get_ticks_msec() - _away_ms) / 1000.0)


## Окно игры снова перед глазами: сколько оно простояло в фоне.
func came_back() -> void:
	if _f == null or _away_from < 0.0:
		return
	var gone: float = _away_sec()
	away_total += gone
	# Окно игры (рюкзак), открытое до ухода, в фоне не читали.
	_win_since += maxf(0.0, _now() - _away_from)
	diary.skip(_now())
	_away_from = -1.0
	# Простой, начатый до ухода, кончился уходом: дальше счёт заново.
	_last_input = _now()
	_idle_logged = false
	_event("окно игры снова перед глазами — было в фоне %s" % PlayDiary.clock(gone))


## Мир словами для шапки: край, день и номер — по номеру взрослый откроет у себя такой же. Имени мира тут
## нет: его придумал ребёнок. У клиента сети мир хоста ещё в пути.
static func world_words() -> String:
	if Net.is_client():
		return "мир хоста"
	return "мир: %s, день %d, номер %d" % [Biomes.name_of(World.biome), Game.day_number, World.world_seed]


## Сеть словами для шапки ("" — одиночная игра): клиент чьего сервера или хост своей игры.
## Адреса не пишем — только своя ли это сеть: запись лежит у ребёнка на устройстве.
static func net_words() -> String:
	if Net.is_client():
		var ip: String = String(Net.session.get("host_ip", ""))
		return "сеть: клиент — сервер «%s», %s" % [String(Net.session.get("session_name", "")),
				"в своей сети" if local_address(ip) else "через интернет"]
	if Net.is_host():
		return "сеть: хост «%s»" % String(Net.session.get("session_name", ""))
	return ""


## Адрес в своей сети (дом, петля): 10.*, 192.168.*, 172.16–31.*, 127.*, localhost, *.local.
static func local_address(ip: String) -> bool:
	if ip == "localhost" or ip.ends_with(".local") or ip.begins_with("10.") or ip.begins_with("192.168.") \
			or ip.begins_with("127."):
		return true
	var parts: PackedStringArray = ip.split(".")
	return parts.size() == 4 and parts[0] == "172" and parts[1].is_valid_int() \
			and int(parts[1]) >= 16 and int(parts[1]) <= 31


func _now() -> float:
	return Game.game_time - _t0


func _event(text: String) -> void:
	var t: float = _now()
	_line("| %d:%02d | %s |" % [int(t) / 60, int(t) % 60, text.replace("|", "/")])


func _line(text: String) -> void:
	if _f == null:
		return
	_f.store_line(text)
	_f.flush()

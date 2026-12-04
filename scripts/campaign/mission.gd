class_name Mission
extends Node
## Глава кампании: готовая база на сиде Campaign.SEED, задачи по этапам, свои волны
## фантомов и итог главы (ADR-004).
##
## Наследник (scripts/campaign/missions/) задаёт в _init() описание (id, chapter,
## title, brief, teaches) и переопределяет:
##   build()       — достроить базу поверх мира сида (CampaignBase.build + своё);
##   kit()         — стартовый набор героя [[id предмета, число], …];
##   stages()      — этапы по порядку: {title, hint, say: [строки ПСА], enter: Callable,
##                   goals: [[текст, Callable → Vector2i(есть, нужно), icon?, at?, hint?], …]};
##                   icon — IDs.I или −1; at — Callable → Vector2 (нет — Vector2.INF);
##                   hint — подсказка этой задачи (нет — подсказка этапа). Под карточкой
##                   всегда подсказка первой невыполненной задачи: «накопай → сделай →
##                   поставь» идут задачами одного этапа, номера этапов не сдвигаются.
##   fail_reason() — непустая строка — глава провалена (почему);
##   on_tick(dt)   — своё поведение каждый кадр (держать сумерки, ускорить релей…);
##   outro()       — текст экрана победы.
## Этап пройден, когда выполнены все его задачи; выполненная задача не «откатывается»
## (хлам потратили на ТЭЦ — задача «накопать хлам» остаётся выполненной). Последний
## этап пройден — победа: Game.State.WON, отметка в профиле (Campaign.mark_done).
##
## Волны: wave(вид, вентиляция, через сколько с) — телеграф из той вентиляции
## (Threat.telegraph); запечатанная решёткой — фантом выйдет из ближайшей открытой
## (Threat.request_spawn). Пока director = false, директор угрозы ночь не ведёт.
##
## Сеть (ADR-002): логика главы — только у хоста (и в одиночной). Клиент держит
## «марионетку» (puppet = true): она ничего не считает, а показывает state() хоста —
## снимок входа несёт его в поле mission (Save.gather_join), дальше — кадр MISSION
## при каждой смене и раз в NET_RESEND_SEC. Базу клиент получает обычным снимком мира.

## Голос главы — Бабушка Мурлыка (в прежней игре — бортовой ИИ станции).
const VOICE: String = "МУРЛЫКА"
const C_VOICE: Color = Color(0.55, 0.9, 1.0)
const C_WIN: Color = Color(0.4, 1.0, 0.7)
const C_LOSE: Color = Color(1.0, 0.45, 0.4)
## Задачи проверяются раз в столько секунд.
const CHECK_SEC: float = 0.25
## Хост повторяет кадр MISSION не реже, с.
const NET_RESEND_SEC: float = 1.0

enum Result { RUNNING, WON, LOST }

# --- описание главы (наследник задаёт в _init)
var id: String = ""
var chapter: int = 0
var title: String = ""
## Завязка для меню кампании: одна-две фразы.
var brief: String = ""
## Чему учит глава — строка для меню.
var teaches: String = ""
## Чертежи, которые ребёнок уже выучил к этой главе (имена Balance.BLUEPRINT_ORDER,
## вместе с прошлыми главами): что знаешь — то и можешь построить из накопанного.
var learned: PackedStringArray = PackedStringArray()
## true — ночь ведёт штатный директор угрозы (Threat), иначе — волны главы.
var director: bool = false
## Доля суток на старте главы.
var start_time: float = Balance.START_TIME
## Солнце «стоит» на этой доле суток (< 0 — время идёт как обычно): главам без ночи
## не нужен закат посреди обучения, осаде — ночь, пока база не готова.
var hold_time: float = -1.0

# --- состояние (state() / apply_state())
var stage: int = 0
var stage_title: String = ""
## Задачи текущего этапа для показа: [{text, have, need, icon, at}].
## icon — IDs.I или −1; at — мировая точка или Vector2.INF.
var goals: Array = []
var hint: String = ""
## Подсказка первой невыполненной задачи этапа (g[4]); "" — у задачи своей нет,
## под карточкой подсказка этапа.
var _goal_hint: String = ""
var result: int = Result.RUNNING
var result_title: String = ""
var result_text: String = ""
## Клиент: только показ состояния хоста.
var puppet: bool = false

# ------------------------------------------------------------------ ЗВЁЗДЫ (ADR-005 § 12.2)
## Звёзды главы: ★ пройдена, ★ герой ни разу не погиб, ★ быстрее par_sec.
## Повод переиграть и видимое мастерство (Мэлоун: вызов; Шелл: награда в конце).
## Лучшее за всё время — в профиле (Profile.write_best_stars), видно в «Главах».
var par_sec: float = 180.0
var stars: int = 0
## Сколько раз погиб герой за главу (одиночная и хост).
var deaths: int = 0
var _t_begin: float = 0.0
var _hero_dead: bool = false
## Звёзд больше, чем было в профиле (экран итога говорит «Новый рекорд»).
var star_record: bool = false

# ------------------------------------------------------------------ ПЛАШКА ВОЛНЫ
## Крупная плашка «ВОЛНА 2 ИЗ 3» и стрелка, откуда идёт угроза (ADR-005 § 9.1, § 12.2).
## Ребёнок не читает строку пса в углу — картинка и стрелка доходят сразу (Hodent).
var banner: String = ""
var banner_sub: String = ""
var banner_until: float = -1.0
var warn_at: Vector2 = Vector2.INF
var warn_until: float = -1.0


## Показать плашку на secs секунд и стрелку к at (Vector2.INF — без стрелки).
## Строка пса уходит в журнал как раньше.
func announce(title_text: String, sub: String, at: Vector2 = Vector2.INF, secs: float = 3.0) -> void:
	banner = title_text
	banner_sub = sub
	banner_until = Game.game_time + secs
	warn_at = at
	warn_until = Game.game_time + secs + 1.5 if at != Vector2.INF else -1.0
	if sub != "":
		say(sub)
	Sfx.play("alarm", -10.0)

var _stages: Array = []
var _stages_total: int = 0          ## марионетка: этапов у хоста
var _latched: Dictionary = {}
var _check_t: float = 0.0
var _net_t: float = 0.0
var _net_hash: int = 0
## Запланированные фантомы: [{t, kind, vent, harmless}].
var _waves: Array = []
## Прямой выход эха, если вентиляция лагеря уже в свете.
var _echo_direct: bool = false
var _echo_in: float = -1.0
## Безвредное эхо этой главы уже выходило. Ночью оно уходит в глубину за секунды.
var echo_out: bool = false


# ------------------------------------------------------------------ ДЛЯ НАСЛЕДНИКА

func build() -> void:
	pass


func kit() -> Array:
	return []


func stages() -> Array:
	return []


func fail_reason() -> String:
	return ""


func on_tick(_delta: float) -> void:
	pass


## Подсказка этапа из мира. По умолчанию — подсказка первой невыполненной задачи,
## без неё — строка stages(); глава может подменить её, если игрок застрял
## (горелка не на метке).
func live_hint() -> String:
	if stage < 0 or stage >= _stages.size():
		return hint
	if _goal_hint != "":
		return _goal_hint
	return String(_stages[stage].get("hint", hint))


func _refresh_hint() -> void:
	var next: String = live_hint()
	if next != hint:
		hint = next


func outro() -> String:
	return ""


# ------------------------------------------------------------------ ЗАПУСК

## Хост и одиночная: база, время, первый этап. Зовёт Campaign.start.
func begin() -> void:
	_stages = stages()
	_t_begin = Game.game_time
	deaths = 0
	Game.time_of_day = start_time
	for bp in learned:
		if not Game.blueprints.has(bp):
			Game.blueprints.append(bp)
	build()
	Game.tasks_total = World.terminals.size() + Game.tasks_done
	say("Глава %d. %s" % [chapter, title])
	_enter(0)
	# Этапы пишут статическую строку. Живая команда (кнопка, носик) должна
	# быть на плашке с первого кадра, не после первого _process.
	_refresh_hint()


## Стартовый набор героя (свой и каждого товарища в сети).
func give_kit(p) -> void:
	for e in kit():
		p.inv.add(int(e[0]), int(e[1]))


func _process(delta: float) -> void:
	if puppet or not Net.is_authority():
		return
	if result == Result.RUNNING:
		_note_death()
	if result == Result.RUNNING and Game.state == Game.State.PLAYING:
		if hold_time >= 0.0 and Game.time_of_day > hold_time and Game.time_of_day < hold_time + 0.25:
			Game.time_of_day = hold_time
		_tick_waves(delta)
		_tick_direct_echo(delta)
		on_tick(delta)
		_refresh_hint()
		_check_t -= delta
		if _check_t <= 0.0:
			_check_t = CHECK_SEC
			evaluate()
	if Net.is_host():
		_net_t -= delta
		var h: int = hash(state())
		if h != _net_hash or _net_t <= 0.0:
			send_state()


## Проверить задачи сейчас (обычно — сама раз в CHECK_SEC; публичная — для сценариев).
func evaluate() -> void:
	if result != Result.RUNNING or stage >= _stages.size():
		return
	var why: String = fail_reason()
	if why != "":
		lose(why)
		return
	var all_done: bool = true
	var shown: Array = []
	var open_hint: String = ""
	var list: Array = _stages[stage].get("goals", [])
	for i in list.size():
		var g: Array = list[i]
		var v: Vector2i = (g[1] as Callable).call()
		var need: int = maxi(1, v.y)
		if v.x >= need:
			_latched[i] = true
		var done: bool = _latched.has(i)
		shown.append({"text": String(g[0]), "have": need if done else clampi(v.x, 0, need),
				"need": need, "icon": _goal_icon(g), "at": _goal_at(g)})
		if not done:
			if all_done and g.size() >= 5:
				open_hint = String(g[4])
			all_done = false
	goals = shown
	_goal_hint = open_hint
	_refresh_hint()
	if all_done:
		_advance()


func _advance() -> void:
	var after: Callable = _stages[stage].get("done", Callable())
	if after.is_valid():
		after.call()
	stage += 1
	if stage >= _stages.size():
		win()
		return
	_enter(stage)


func _enter(i: int) -> void:
	stage = i
	_latched.clear()
	var st: Dictionary = _stages[i]
	stage_title = String(st.get("title", ""))
	_goal_hint = ""
	hint = String(st.get("hint", ""))
	for line in st.get("say", []):
		say(String(line))
	var enter: Callable = st.get("enter", Callable())
	if enter.is_valid():
		enter.call()
	_refresh_hint()
	_check_t = 0.0
	evaluate()


## Глава пройдена: экран победы (main.gd), отметка в профиле.
func win() -> void:
	if result != Result.RUNNING:
		return
	result = Result.WON
	result_title = "ГЛАВА %d ПРОЙДЕНА" % chapter
	result_text = outro()
	goals = []
	hint = ""
	stars = star_count()
	Campaign.mark_done(id)
	star_record = Profile.write_best_stars(id, stars)
	# Рыбки за звёзды главы — каждому герою команды (Shop).
	for h in (Game.players if not Game.players.is_empty() else [Game.local_player]):
		Game.give_fish(h, stars * Game.FISH_STAR)
	send_state()
	Game.set_state(Game.State.WON)


## Глава провалена: why — причина для экрана.
func lose(why: String) -> void:
	if result != Result.RUNNING:
		return
	result = Result.LOST
	result_title = "ГЛАВА ПРОВАЛЕНА"
	result_text = why
	send_state()
	Game.set_state(Game.State.DEAD)


## Забег кончился не по главе (сигнал релея ушёл, хардкор-смерть): итог главы — из
## состояния игры. Зовёт main.gd до показа экрана.
func on_game_state(s: int) -> void:
	if result != Result.RUNNING or puppet or not Net.is_authority():
		return
	if s == Game.State.WON:
		win()
	elif s == Game.State.DEAD:
		lose("Котик выбился из сил.")


# ------------------------------------------------------------------ ВОЛНЫ

## Фантом kind из вентиляции vent через after секунд.
## harmless — не бьёт героя (главы 1–3, ADR-005 § 9): эхо подходит и отступает.
func wave(kind: String, vent: Vector2i, after: float, harmless: bool = false) -> void:
	_waves.append({"t": after, "kind": kind, "vent": vent, "harmless": harmless})


## Одно безвредное эхо у базы. Вентиляция лагеря стоит в свете лампы: телеграф
## оттуда выпускает эхо сразу в бегство, и за кадр его уже нет. Тёмной нет —
## ставим эхо в воздух у входа, оно само подходит к свету и отступает.
func _spawn_echo(after: float) -> void:
	var vent: Vector2i = _dark_vent()
	if vent.x >= 0 and World.light_at(vent) <= 0.55:
		wave("echo", vent, after, true)
		return
	_echo_direct = true
	_echo_in = after


## Вентиляция у лагеря, в клетке которой света меньше порога бегства эха.
## Нет тёмной — ближайшая к центру.
func _dark_vent() -> Vector2i:
	var b: Vector2i = World.beacon_cell
	var best: Vector2i = Vector2i(-1, -1)
	var bd: int = 1 << 30
	var dark: Vector2i = Vector2i(-1, -1)
	var dd: int = 1 << 30
	for v in World.vents:
		var d: int = absi(v.x - b.x) + absi(v.y - b.y)
		if d < bd:
			bd = d
			best = v
		if d > 40:
			continue
		if World.light_at(v) > 0.55:
			continue
		if d < dd:
			dd = d
			dark = v
	return dark if dark.x >= 0 else best


## Сколько фантомов ещё впереди: запланированы, телеграф идёт или они в мире.
func threats_left() -> int:
	return _waves.size() + Threat.pending.size() + get_tree().get_nodes_in_group("phantom").size()


func _tick_waves(delta: float) -> void:
	if _waves.is_empty():
		return
	var keep: Array = []
	for w in _waves:
		w["t"] = float(w["t"]) - delta
		if float(w["t"]) > 0.0:
			keep.append(w)
			continue
		var v: Vector2i = w["vent"]
		var kind: String = String(w["kind"])
		var opts: Dictionary = {"harmless": bool(w.get("harmless", false))}
		if World.vents.has(v) and not World.is_vent_sealed(v):
			Threat.telegraph(v, kind, opts)
		else:
			Threat.request_spawn(kind, opts)
	_waves = keep


## Эхо без телеграфа: вентиляция в свете, и пар оттуда ничего не показывает.
func _tick_direct_echo(delta: float) -> void:
	if not _echo_direct:
		return
	_echo_in -= delta
	if _echo_in > 0.0:
		return
	_echo_direct = false
	var spot: Vector2i = _echo_spot()
	var made: Array = Threat.spawn_phantom("echo", World.cell_to_world(spot), {"harmless": true})
	if not made.is_empty():
		echo_out = true


## Воздух у входа, где света меньше порога бегства. Нет — клетка входа.
func _echo_spot() -> Vector2i:
	var door: Vector2i = CampaignBase.camp_door()
	var best: Vector2i = door
	var bd: float = 99.0
	for y in range(door.y - 2, door.y + 6):
		for x in range(door.x - 8, door.x + 4):
			var c: Vector2i = Vector2i(x, y)
			if World.get_tile_v(c) != IDs.T.AIR:
				continue
			if World.get_tile(c.x, c.y + 1) == IDs.T.AIR:
				continue
			var light: float = World.light_at(c)
			if light < bd:
				bd = light
				best = c
	return best


# ------------------------------------------------------------------ СЛУЖЕБНОЕ

## Кто говорит строки главы ("" — рассказчик без имени).
func voice() -> String:
	return VOICE


## Реплика ПСА: всем (в сети — и товарищам).
func say(text: String, color: Color = C_VOICE) -> void:
	var who: String = voice()
	var line: String = "%s: %s" % [who, text] if who != "" else text
	if Net.is_host():
		NetCoop.team_notify(line, color)
	else:
		Game.notify(line, color)


## Живые герои (в сети — все на связи). «Сервер» выделенного сервера — не герой: он висит
## над миром, и с ним «ведомые без проводника» и расстояния до героев считались неверно.
func heroes() -> Array:
	var out: Array = []
	for h in Game.players:
		if is_instance_valid(h) and not bool(h.dead) and not bool(h.get("server_ghost")):
			out.append(h)
	var own = Game.player
	if out.is_empty() and own != null and is_instance_valid(own) and not own.dead and not bool(own.get("server_ghost")):
		out.append(own)
	return out


## Герой, от которого глава считает подсказки и стрелки: свой, а на выделенном сервере —
## первый живой игрок. null — никого нет.
func lead():
	var own = Game.player
	if own != null and is_instance_valid(own) and not bool(own.get("server_ghost")):
		return own
	var live: Array = heroes()
	return live[0] if not live.is_empty() else null


## Сколько предмета id у всех героев.
func heroes_have(id_item: int) -> int:
	var n: int = 0
	for h in heroes():
		n += h.inv.count_of(id_item)
	return n


## Сколько предмета id в сундуке (null — 0).
static func chest_has(c, id_item: int) -> int:
	if c == null or not is_instance_valid(c):
		return 0
	var n: int = 0
	for s in c.slots:
		if not s.is_empty() and s.id == id_item:
			n += s.count
	return n


## Сколько построек вида kind в мире.
static func machines_of(kind: String) -> int:
	var n: int = 0
	for c in World.machines:
		var m = World.machines[c]
		if is_instance_valid(m) and not m.is_queued_for_deletion() and String(m.kind) == kind:
			n += 1
	return n


static func flag(cond: bool) -> Vector2i:
	return Vector2i(1 if cond else 0, 1)


## Картинка цели: третий элемент — IDs.I, иначе −1. Старая цель из двух элементов
## остаётся без картинки.
static func _goal_icon(g: Array) -> int:
	if g.size() < 3:
		return -1
	return int(g[2])


## Место цели: четвёртый элемент — Callable → Vector2. Нет его — Vector2.INF.
static func _goal_at(g: Array) -> Vector2:
	if g.size() < 4 or not (g[3] is Callable) or not (g[3] as Callable).is_valid():
		return Vector2.INF
	return (g[3] as Callable).call()


# ------------------------------------------------------------------ СЕТЬ

## Состояние для показа (только простые типы — уходит в var_to_bytes).
func state() -> Dictionary:
	var g: Array = []
	for e in goals:
		g.append([String(e["text"]), int(e["have"]), int(e["need"]), int(e.get("icon", -1)),
				e.get("at", Vector2.INF)])
	return {"id": id, "stage": stage, "stages": _stages.size(), "title": stage_title, "goals": g,
			"hint": hint, "result": result, "rt": result_title, "rx": result_text, "st": stars,
			"sm": star_marks()}


func apply_state(d: Dictionary) -> void:
	stage = int(d.get("stage", stage))
	stage_title = String(d.get("title", stage_title))
	hint = String(d.get("hint", hint))
	var g: Array = []
	for e in d.get("goals", []):
		if e is Array and (e as Array).size() >= 3:
			var row: Array = e
			g.append({"text": String(row[0]), "have": int(row[1]), "need": int(row[2]),
					"icon": int(row[3]) if row.size() >= 4 else -1,
					"at": row[4] if row.size() >= 5 and row[4] is Vector2 else Vector2.INF})
	goals = g
	_stages_total = int(d.get("stages", _stages_total))
	var r: int = int(d.get("result", result))
	if r == Result.WON and result != Result.WON:
		Campaign.mark_done(id)   # товарищ прошёл главу вместе с хостом
	result = r
	result_title = String(d.get("rt", result_title))
	result_text = String(d.get("rx", result_text))
	stars = int(d.get("st", stars))
	var sm = d.get("sm", [])
	if sm is Array and (sm as Array).size() == 3:
		_marks_net = sm


## Звёзды хоста у марионетки (клиент сети): [пройдена, без гибели, быстро].
var _marks_net: Array = []


## Три условия звёзд: [пройдена, без гибели героя, быстрее par_sec].
func star_marks() -> Array:
	if puppet and _marks_net.size() == 3:
		return _marks_net
	var won: bool = result == Result.WON
	return [won, won and deaths == 0, won and elapsed_sec() <= par_sec]


func star_count() -> int:
	var n: int = 0
	for m in star_marks():
		if bool(m):
			n += 1
	return n


## Секунды главы от начала.
func elapsed_sec() -> float:
	return maxf(0.0, Game.game_time - _t_begin)


## Гибель героя — фронт: лежал и встал не считается дважды.
func _note_death() -> void:
	var p = Game.player
	var dead: bool = p != null and is_instance_valid(p) and bool(p.get("dead"))
	if dead and not _hero_dead:
		deaths += 1
	_hero_dead = dead


## Этапов в главе (у марионетки — от хоста).
func stages_total() -> int:
	return _stages.size() if not puppet else _stages_total


## Хост: состояние главы всем клиентам.
func send_state() -> void:
	_net_t = NET_RESEND_SEC
	var d: Dictionary = state()
	_net_hash = hash(d)
	if Net.is_host():
		Net.send(NetCodec.Msg.MISSION, NetCodec.encode_mission(d))

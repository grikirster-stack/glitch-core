class_name ServerKeeper
extends Node
## Сторож выделенного сервера (docs/server.md, «Эксплуатация»). Делает три вещи, которых
## у --server не было:
##
## 1. Пустой сервер стоит на паузе. Игроков нет IDLE_PAUSE_SEC секунд — мир сохраняется
##    и замирает до первого входа. Раньше мир шёл и без игроков: смены и ночи копились
##    (а с ними трудность — к утру понедельника на сервере была сотая ночь), тени
##    приходили к базе, которую некому защищать, а пустой процесс занимал четверть ядра.
##    Флаг --server-awake возвращает прежнее: мир живёт всегда.
##    Первый вошёл — мир доходит по часам, один раз на всех (Away, ADR-018, § 3.3): растения
##    подросли, хозяйства отработали на своём запасе — как в одиночной игре после возвращения
##    и не больше двенадцати смен, сколько бы мир ни спал и сколько бы раз сервер ни
##    перезапускали, пока никого не было.
## 2. Последний игрок вышел — мир сохраняется сразу, а не на следующем рассвете.
## 3. Остановка с сохранением. Godot без окна на SIGTERM выходит мгновенно, ничего не
##    записав (терялось всё с прошлого рассвета, до четырёх минут игры). Теперь сервер
##    раз в секунду смотрит файл user://server_stop: файл новее запуска процесса —
##    игрокам уходит предупреждение, мир сохраняется, процесс выходит с кодом 0.
##    Перезапуск службой — одна команда: touch <файл> (systemd поднимет заново).
##    Файл не стирается: его видят и процессы биомов вселенной (у них тот же user://).

## Секунд без игроков до паузы мира.
const IDLE_PAUSE_SEC: float = 30.0
## Кадров в секунду на паузе: сеть опрашивается реже, вход идёт на 0.1 с дольше.
const IDLE_FPS: int = 10
const STOP_FILE: String = "user://server_stop"
const STOP_CHECK_SEC: float = 1.0
## Секунд между предупреждением игрокам и выходом: успеть прочесть.
const STOP_NOTICE_SEC: float = 3.0
## Дом вселенной ждёт, пока процессы биомов сохранятся и выйдут, не дольше этого, с.
## Служба (systemd, Docker) гасит всех детей, как только вышел главный процесс: без
## ожидания биом с игроками не успевал записать мир.
const CHILDREN_WAIT_SEC: float = 15.0
const NOTE_COLOR: Color = Color(1.0, 0.85, 0.45)

enum Stage { RUN, NOTICE, CHILDREN }

## Сцена main.gd (net_coop — у неё).
var main: Node = null
## false — мир идёт и без игроков (--server-awake).
var pause_when_empty: bool = true
## Кадров в секунду, когда мир идёт (main.SERVER_FPS).
var run_fps: int = 60

var _started_unix: int = 0
var _empty_t: float = 0.0
var _check_t: float = 0.0
var _stage: int = Stage.RUN
## Отсчёт текущей стадии остановки, с.
var _stop_left: float = 0.0
## С последнего сохранения в мире кто-то был.
var _dirty: bool = false
## Когда пустой мир встал на паузу (секунды Unix; 0 — не стоит): с этого часа он отдыхает.
var _slept_unix: int = 0


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_started_unix = int(Time.get_unix_time_from_system())
	# Рукопожатие и отказы Net считает в _process: на паузе они должны идти.
	Net.process_mode = Node.PROCESS_MODE_ALWAYS
	Net.peer_joined.connect(_on_joined)
	Net.peer_left.connect(_on_left)
	print("СЕРВЕР: остановить с сохранением — создать или обновить файл %s" % ProjectSettings.globalize_path(STOP_FILE))


static func players() -> int:
	return maxi(0, Net.peers.size() - 1)


func _on_joined(_id: int, _info: Dictionary) -> void:
	_empty_t = 0.0
	_dirty = true
	if get_tree().paused:
		get_tree().paused = false
		Engine.max_fps = run_fps
		print("СЕРВЕР: игрок вошёл — мир снова идёт")
	wake()


## Игрок вошёл: мир, который спал без игроков, доходит по часам (Away.welcome) — раньше, чем
## вошедшему покажут, что наработало его хозяйство (NetAway). Запас отдыха — снова полный:
## он считается от входа до входа.
func wake() -> void:
	var since: int = _slept_unix
	_slept_unix = 0
	if since > 0 and not Away.welcome(since).is_empty():
		# Что выросло в самом мире, увидит первый вошедший (NetAway.rows) — один раз.
		NetAway.note_woke(Away.got)
		print("СЕРВЕР: мир спал %d мин — дошёл по часам: %d мин отдыха (не больше %d смен)" % [
				int(float(Away.now() - since) / 60.0), int(Away.rested / 60.0), Balance.AWAY_MAX_DAYS])
	Game.rest_used = 0.0


func _on_left(_id: int, _info: Dictionary) -> void:
	# Героя вышедшего паркуют другие обработчики этого же сигнала: пишем после них.
	_after_left.call_deferred()


func _after_left() -> void:
	if players() == 0 and _dirty and _stage == Stage.RUN:
		_save("последний игрок вышел")   # i18n: нет — повод записи для журнала


func _process(delta: float) -> void:
	NetLapse.beat()   # отметка «сервер жив»: простой хозяевам в срок не идёт (и на паузе тоже)
	if _stage != Stage.RUN:
		_stop_tick(delta)
		return
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = STOP_CHECK_SEC
		if stop_requested(_started_unix):
			_begin_stop()
			return
	if players() > 0:
		_empty_t = 0.0
		return
	_empty_t += delta
	if pause_when_empty and not get_tree().paused and _empty_t >= IDLE_PAUSE_SEC:
		if _dirty:
			_save("сервер пуст")   # i18n: нет — повод записи для журнала
		get_tree().paused = true
		Engine.max_fps = IDLE_FPS
		_slept_unix = Away.now()
		print("СЕРВЕР: никого нет %d с — мир на паузе до первого входа" % int(_empty_t))


## Просили ли остановить процесс, запущенный в started (секунды Unix): файл остановки
## есть и изменён позже запуска. Старый файл от прошлой остановки новый процесс не гасит.
static func stop_requested(started: int, path: String = STOP_FILE) -> bool:
	if not FileAccess.file_exists(path):
		return false
	return int(FileAccess.get_modified_time(path)) > started


func _begin_stop() -> void:
	_stage = Stage.NOTICE
	_stop_left = STOP_NOTICE_SEC if players() > 0 else 0.0
	Net.accepting = false
	print("СЕРВЕР: просят остановиться (%s) — сохраняюсь и выхожу" % STOP_FILE)
	if players() > 0:
		NetCoop.team_notify("Сервер перезапускается. Мир сохранён — заходи снова через минутку!", NOTE_COLOR)


func _stop_tick(delta: float) -> void:
	_stop_left -= delta
	if _stage == Stage.NOTICE:
		if _stop_left > 0.0:
			return
		_save("остановка")   # i18n: нет — повод записи для журнала
		NetLapse.beat(true)
		if Universe.active():
			Universe.forget(World.biome)
		if Links.active():
			Links.forget()   # созвездие: соседи сразу видят, что рейса сюда нет
		Net.leave(Net.R_HOST_LEFT)
		_stage = Stage.CHILDREN
		_stop_left = CHILDREN_WAIT_SEC
	if children_running() == 0 or _stop_left <= 0.0:
		get_tree().quit(0)


## Сколько процессов биомов, поднятых этим процессом (дом вселенной), ещё работает.
static func children_running() -> int:
	var n: int = 0
	for b in Universe.spawned:
		if OS.is_process_running(int(Universe.spawned[b])):
			n += 1
	return n


func _save(why: String) -> void:
	var coop: NetCoop = main.get("net_coop") as NetCoop if main != null else null
	if coop != null and coop.save_now(why):
		_dirty = false

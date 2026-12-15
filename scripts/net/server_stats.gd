class_name ServerStats
extends Node
## Строка здоровья выделенного сервера в журнал раз в period секунд (docs/server.md):
##
##   СЕРВЕР: игроков 12/40 · такт ср 3.1 мс, p95 5.0, макс 9.4 · тактов 60.0/с ·
##   занято 21 % · заминка 24 мс · отдача 184.2 КБ/с (STATE 161.0, MOBS 9.4, OWN 6.1) ·
##   теней 6 · машин 240 · память 430 МБ · смена 5
##
## Как читать. «Такт» — сколько длится один шаг мира (все _physics_process), бюджет —
## 16.7 мс при 60 шагах в секунду. «Тактов» — сколько шагов сервер успел: меньше 59 —
## он отстаёт, игроков дёргает и «резинит». «Занято» — доля секунды, ушедшая на игру
## (скрипты шага и кадра): выше 70 % — запаса на ночь с тенями нет. «Заминка» — самый
## длинный кадр за период (сохранение, снимок вошедшему). «Отдача» — канал на всех
## клиентов разом и три самых тяжёлых типа сообщений.
## Без этой строки о перегрузке узнавали от детей («лагает»).
## Флаг --server-stats=N задаёт период в секундах (0 — не печатать), по умолчанию PERIOD.

const PERIOD: float = 60.0
## Сколько типов сообщений назвать в строке (самые тяжёлые).
const TOP_TYPES: int = 3
## Приоритеты замера: проба — раньше всех узлов кадра, сам ServerStats — позже всех.
const FIRST: int = -1000000
const LAST: int = 1000000


## Проба начала шага и кадра: первой в очереди узлов (process_priority FIRST).
class Probe:
	extends Node
	var step_us: int = 0
	var frame_us: int = 0

	func _physics_process(_delta: float) -> void:
		step_us = Time.get_ticks_usec()

	func _process(_delta: float) -> void:
		frame_us = Time.get_ticks_usec()


var period: float = PERIOD
var _probe: Probe = null
var _left: float = 0.0
var _last_us: int = 0
var _stall_ms: float = 0.0
var _steps: PackedFloat32Array = PackedFloat32Array()
var _busy_us: int = 0
var _sent0: Dictionary = {}
var _t0_us: int = 0


func _ready() -> void:
	_left = period
	_t0_us = Time.get_ticks_usec()
	_sent0 = Net.sent_bytes.duplicate()
	process_priority = LAST
	process_physics_priority = LAST
	_probe = Probe.new()
	_probe.name = "Probe"
	_probe.process_priority = FIRST
	_probe.process_physics_priority = FIRST
	add_child(_probe)
	var on: bool = period > 0.0
	set_process(on)
	set_physics_process(on)
	_probe.set_process(on)
	_probe.set_physics_process(on)


func _physics_process(_delta: float) -> void:
	if _probe.step_us == 0:
		return
	var took: int = Time.get_ticks_usec() - _probe.step_us
	_steps.append(float(took) / 1000.0)
	_busy_us += took


func _process(delta: float) -> void:
	var now: int = Time.get_ticks_usec()
	if _probe.frame_us != 0:
		_busy_us += now - _probe.frame_us
	if _last_us != 0:
		_stall_ms = maxf(_stall_ms, float(now - _last_us) / 1000.0)
	_last_us = now
	_left -= delta
	if _left <= 0.0:
		_left = period
		print(line())


func _notification(what: int) -> void:
	# Мир стоял на паузе (ServerKeeper): простой — не заминка и не пропущенные такты.
	if what == NOTIFICATION_UNPAUSED and _probe != null:
		_last_us = 0
		_probe.step_us = 0
		_probe.frame_us = 0
		_steps.clear()
		_busy_us = 0
		_stall_ms = 0.0
		_sent0 = Net.sent_bytes.duplicate()
		_t0_us = Time.get_ticks_usec()
		_left = period


## Строка за прошедший период; счётчики начинаются заново.
func line() -> String:
	var sec: float = maxf(0.001, float(Time.get_ticks_usec() - _t0_us) / 1000000.0)
	var s: Dictionary = step_stats(_steps)
	var sent: Array = []
	var total: float = 0.0
	for msg in Net.sent_bytes:
		var rate: float = float(int(Net.sent_bytes[msg]) - int(_sent0.get(msg, 0))) / sec / 1024.0
		total += rate
		if rate > 0.0:
			sent.append([rate, msg_name(int(msg))])
	sent.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
	var top: PackedStringArray = PackedStringArray()
	for i in mini(TOP_TYPES, sent.size()):
		top.append("%s %.1f" % [String(sent[i][1]), float(sent[i][0])])
	var players: int = maxi(0, Net.peers.size() - 1)
	# i18n: нет — строка журнала сервера для взрослого
	var text: String = "СЕРВЕР: игроков %d/%d · такт ср %.1f мс, p95 %.1f, макс %.1f · тактов %.1f/с · занято %d %% · заминка %d мс · отдача %.1f КБ/с%s · теней %d · машин %d · память %d МБ · смена %d" % [
			players, maxi(0, Net.max_players - 1), float(s["avg"]), float(s["p95"]), float(s["max"]),
			float(int(s["n"])) / sec, roundi(float(_busy_us) / 10000.0 / sec), roundi(_stall_ms), total,
			(" (%s)" % ", ".join(top)) if not top.is_empty() else "",
			get_tree().get_nodes_in_group("phantom").size(), World.machines.size(),
			int(OS.get_static_memory_usage() / 1048576), Game.day_number]
	_steps.clear()
	_busy_us = 0
	_stall_ms = 0.0
	_sent0 = Net.sent_bytes.duplicate()
	_t0_us = Time.get_ticks_usec()
	return text


## {avg, p95, max, n} длительностей шага, мс (пустой набор — нули).
static func step_stats(ms: PackedFloat32Array) -> Dictionary:
	if ms.is_empty():
		return {"avg": 0.0, "p95": 0.0, "max": 0.0, "n": 0}
	var sorted: PackedFloat32Array = ms.duplicate()
	sorted.sort()
	var sum: float = 0.0
	for v in sorted:
		sum += v
	return {"avg": sum / float(sorted.size()), "p95": sorted[mini(sorted.size() - 1, int(float(sorted.size()) * 0.95))],
			"max": sorted[sorted.size() - 1], "n": sorted.size()}


## Имя типа сообщения по номеру (NetCodec.Msg) — для строки отдачи.
static func msg_name(msg: int) -> String:
	for key in NetCodec.Msg.keys():
		if int(NetCodec.Msg[key]) == msg:
			return String(key)
	return "MSG%d" % msg

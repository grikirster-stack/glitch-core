extends ScenarioBase
## Битый файл в реестре (#227, дыра приёмки #229).
##
## Раньше ветка «load() не инстанцируется → явный FAIL → следующий сценарий»
## проверялась файлом вне реестра. Здесь запись кладётся в реестр прогона на
## время двух шагов настоящего _next_scenario, файл — битый скрипт рядом.
## Оба убираются в finish: закоммиченный битый файл уронил бы --scenario=all
## (CI роняет шаг на любом SCRIPT ERROR, включая Parse Error при импорте).


const BROKEN_NAME: String = "load_guard_broken"
const BROKEN_FILE: String = "load_guard_broken.gd"
const NEXT_NAME: String = "load_guard_next"
const NEXT_FILE: String = "load_guard_next.gd"
## Сценарий, который поставил игру на паузу и не кончился: сторож времени обязан его снять.
const HANG_NAME: String = "load_guard_hang"
const HANG_FILE: String = "load_guard_hang.gd"
const HANG_MS: int = 600


var _broken_abs: String = ""
var _next_abs: String = ""
var _hang_abs: String = ""
var _saved_queue: Array = []
var _saved_total: int = 0
var _saved_checks: int = 0
var _saved_fails: int = 0
var _banner: String = ""
var _probe_fails: int = -1
var _probe_checks: int = -1


func run() -> void:
	_plant()
	_saved_queue = runner._queue.duplicate()
	_saved_total = runner.scenarios_total
	_saved_checks = runner.checks
	_saved_fails = runner.fails
	runner.quiet_fail = true
	runner.skip_reset = true
	runner._queue = [BROKEN_NAME, NEXT_NAME]
	runner.scenarios_total = 2
	runner.checks = 0
	runner.fails = 0
	runner.quiet_banner = ""
	runner._current = null   # иначе очередь освободит саму пробу, а она ещё не кончилась
	runner._next_scenario()
	var advanced: bool = await wait_until(func() -> bool:
		return runner._current != null and runner._current != self, 8.0)
	# Сосед — настоящий сценарий реестра: дождались его старта, значит очередь
	# после битого файла не встала.
	var neighbor: String = ""
	if runner._current != null:
		neighbor = runner._current.get_script().resource_path.get_file()
	_probe_fails = runner.fails
	_probe_checks = runner.checks
	_banner = runner.quiet_banner
	runner.quiet_fail = false
	runner.quiet_banner = ""
	runner.skip_reset = false
	# Чужой сценарий не гоняем до конца: проба про загрузку, не про его проверки.
	if runner._current != null and runner._current != self:
		runner._current.queue_free()
		runner._current = self
	runner._queue = _saved_queue
	runner.scenarios_total = _saved_total
	runner.checks = _saved_checks
	runner.fails = _saved_fails
	ok("битый файл в реестре — явный провал загрузки", _probe_fails == 1,
			"провалов пробы %d" % _probe_fails)
	ok("баннер «Сценарий не загрузился»", _banner.find(BROKEN_FILE) >= 0, _banner)
	ok("следующий сценарий продолжился", advanced and neighbor == NEXT_FILE, neighbor)
	ok("проба не повисла: очередь дошла до соседа", _probe_checks >= 1,
			"проверок пробы %d" % _probe_checks)
	await _hang()
	_sweep()
	finish()


## Окно с паузой осталось открытым: часы wait() стоят, но сторож пишет провал, снимает паузу и зовёт следующего.
func _hang() -> void:
	var checks_now: int = runner.checks
	var fails_now: int = runner.fails
	runner.quiet_fail = true
	runner.skip_reset = true
	runner._queue = [HANG_NAME, NEXT_NAME]
	runner.fails = 0
	runner._current = null   # иначе очередь освободит саму пробу
	runner._next_scenario()
	var froze: bool = get_tree().paused
	var from: int = Time.get_ticks_msec()
	var next: String = ""
	while next != NEXT_FILE and Time.get_ticks_msec() - from < 8000:
		await get_tree().process_frame
		if runner._current != null and is_instance_valid(runner._current):
			next = runner._current.get_script().resource_path.get_file()
	var hang_fails: int = runner.fails
	var still: bool = get_tree().paused
	get_tree().paused = false
	if runner._current != null and is_instance_valid(runner._current) and runner._current != self:
		runner._current.queue_free()
	runner._current = self
	runner._started_ms = Time.get_ticks_msec()
	runner._timeout_ms = ScenarioRunner.TIMEOUT_MS
	runner._queue = _saved_queue
	runner.checks = checks_now
	runner.fails = fails_now
	runner.quiet_fail = false
	runner.skip_reset = false
	ok("сценарий застрял на паузе — провал по времени, пауза снята, пошёл следующий",
			froze and not still and hang_fails == 1 and next == NEXT_FILE,
			"пауза %s → %s, провалов %d, следующий %s" % [froze, still, hang_fails, next])


## Положить битый файл и две записи. Живой сосед — smoke.gd, он уже в реестре:
## второго файла не нужно, и --scenario=all его не увидит как новый сценарий.
func _plant() -> void:
	_broken_abs = ProjectSettings.globalize_path(ScenarioRunner.DIR + BROKEN_FILE)
	var f: FileAccess = FileAccess.open(_broken_abs, FileAccess.WRITE)
	if f == null:
		ok("временный битый файл записан", false, _broken_abs)
		return
	f.store_string("extends NotAType\nfunc run() -> void:\n\tpass\n")
	f.close()
	ScenarioRunner._probe_registry[BROKEN_NAME] = {"file": BROKEN_FILE, "title": "битый файл пробы"}
	# Сосед — существующий файл, но своё имя: иначе очередь не отличит его от
	# настоящего smoke, если тот ещё впереди в --scenario=all.
	ScenarioRunner._probe_registry[NEXT_NAME] = {"file": NEXT_FILE, "title": "живой сосед пробы"}
	_next_abs = ProjectSettings.globalize_path(ScenarioRunner.DIR + NEXT_FILE)
	var g: FileAccess = FileAccess.open(_next_abs, FileAccess.WRITE)
	if g != null:
		# Проба снимает соседа сама: кончись он раньше, пустая очередь завершила бы прогон.
		g.store_string("extends ScenarioBase\nfunc run() -> void:\n\tawait get_tree().create_timer(20.0).timeout\n\tfinish()\n")
		g.close()
	ScenarioRunner._probe_registry[HANG_NAME] = {"file": HANG_FILE, "title": "застрявший сценарий пробы", "timeout_ms": HANG_MS}
	_hang_abs = ProjectSettings.globalize_path(ScenarioRunner.DIR + HANG_FILE)
	var h: FileAccess = FileAccess.open(_hang_abs, FileAccess.WRITE)
	if h != null:
		h.store_string("extends ScenarioBase\nfunc run() -> void:\n\tget_tree().paused = true\n")
		h.close()


func finish() -> void:
	_sweep()
	super()


func _sweep() -> void:
	ScenarioRunner._probe_registry.erase(BROKEN_NAME)
	ScenarioRunner._probe_registry.erase(NEXT_NAME)
	ScenarioRunner._probe_registry.erase(HANG_NAME)
	if _broken_abs != "" and FileAccess.file_exists(_broken_abs):
		DirAccess.remove_absolute(_broken_abs)
	if _broken_abs != "" and FileAccess.file_exists(_broken_abs + ".uid"):
		DirAccess.remove_absolute(_broken_abs + ".uid")
	if _next_abs != "" and FileAccess.file_exists(_next_abs):
		DirAccess.remove_absolute(_next_abs)
	if _next_abs != "" and FileAccess.file_exists(_next_abs + ".uid"):
		DirAccess.remove_absolute(_next_abs + ".uid")
	for path: String in [_hang_abs, _hang_abs + ".uid"]:
		if _hang_abs != "" and FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if runner != null:
		runner.quiet_fail = false
		runner.skip_reset = false

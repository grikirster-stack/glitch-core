class_name Late
extends RefCounted
## Меню — раньше игры: остальная игра догружается, пока меню уже на экране
## (docs/adr/0040-light-start.md, #1516).
##
## Скриптов в игре больше трёхсот, меню нужны полсотни. Но движок собирает скрипт вместе со всеми,
## кого тот упоминает, и шесть больших автозагрузок (LIGHT) тянули к меню всю игру. Поэтому, когда
## игру открыли просто так, они начинают с лёгких скриптов, меню показывает первый кадр, и только
## тогда рабочий поток собирает остальное (warm). Собрал — автозагрузки получают полные скрипты
## (_wake), и дальше всё как при обычном запуске: узлы те же, соединения сигналов целы. Чему нужна
## вся игра («Играть», «Создать игру», «Код другу»), ждёт в MainMenu.whole_game.
##
## Сервер, вход по сети, сценарии и инструменты лёгкого запуска не знают: стадия FULL у них с
## первой секунды.
##
## Ни здесь, ни в лёгких скриптах нельзя упоминать классы и автозагрузки игры: движок соберёт
## упомянутое до первого кадра. За этим следит tools/boot_weight.py.

enum Stage {
	FULL,      ## игра собралась целиком ещё до первого кадра
	LIGHT,     ## стоят лёгкие автозагрузки, меню ещё не показалось
	LOADING,   ## меню на экране, рабочий поток собирает остальное
	AWAKE,     ## автозагрузки полные — как при обычном запуске
}

## С чем автозагрузка начинает. Порядок — как в project.godot: в нём же они и просыпаются.
const LIGHT: Dictionary[String, String] = {
	"World": "res://scripts/autoload/world_light.gd",
	"Game": "res://scripts/autoload/game_light.gd",
	"UI": "res://scripts/autoload/ui_light.gd",
	"Tech": "res://scripts/autoload/asleep.gd",
	"Lore": "res://scripts/autoload/asleep.gd",
	"Threat": "res://scripts/autoload/asleep.gd",
}
## Классы игры, которые зовёт меню: по имени через of(), без упоминания.
const CLASSES: Dictionary[String, String] = {
	"FriendShare": "res://scripts/core/friend_share.gd",
	"FriendSharePanel": "res://scripts/ui/friend_share_panel.gd",
	"MachineIcons": "res://scripts/ui/machine_icons.gd",
}
const GAME_SCENE: String = "res://scenes/main.tscn"
## Столько кадров в секунду рисует меню, пока игра догружается: на слабой машине рисование
## отнимает у сборки ядро. Глазу этого хватает: котик дышит, кнопки нажимаются.
const LOADING_FPS: int = 30
## А столько — под экраном ожидания (WaitCover): нажимать там нечего, а котику, чтобы просыпаться,
## хватает и этого.
const COVER_FPS: int = 12
## Что собирает рабочий поток, по порядку: скрипт дела появляется в кэше движка, когда собран вместе со всеми,
## кого упоминает (замер — ADR-040, § 9). Порядок дел сменится — экран ожидания просто перешагнёт одно.
# i18n: таблица
const STEPS: Dictionary[String, String] = {
	"res://scripts/world/pixel_flora.gd": "Сажаем деревья",
	"res://scripts/entities/village_house.gd": "Строим домики",
	"res://scripts/entities/kitten.gd": "Будим котят",
	"res://scripts/world/letter_marks.gd": "Раскладываем письма",
	"res://scripts/world/farm.gd": "Открываем ярмарку",
	"res://scripts/entities/rocket.gd": "Заправляем котолёт",
	"res://scripts/entities/player.gd": "Собираем рюкзак",
	GAME_SCENE: "Зажигаем огоньки",
}

static var stage: Stage = Stage.FULL
## Предел кадров, который вернём, когда игра догрузится (0 — его не было).
static var _fps_was: int = 0
## Настоящие скрипты автозагрузок из project.godot: имя → путь.
static var _real: Dictionary[String, String] = {}
## Догруженное держим сами: без ссылки движок забыл бы его и собирал бы заново.
static var _kept: Array[Resource] = []


## Поставить лёгкие автозагрузки. Зовёт StartTree до того, как движок их создаст.
static func begin() -> void:
	for title in LIGHT:
		_real[title] = String(ProjectSettings.get_setting("autoload/" + title)).trim_prefix("*")
		ProjectSettings.set_setting("autoload/" + title, "*" + LIGHT[title])
	stage = Stage.LIGHT


## Меню собрано без остальной игры.
static func light() -> bool:
	return stage == Stage.LIGHT


## Вся игра на месте: можно строить мир, поднимать сеть и звать of().
static func awake() -> bool:
	return stage == Stage.FULL or stage == Stage.AWAKE


## Сколько дел из STEPS сделано.
static func steps_done() -> int:
	var count: int = 0
	for path in STEPS:
		if awake() or ResourceLoader.has_cached(path):
			count += 1
	return count


## Что делается сейчас: первое несделанное дело ("" — сделано всё).
static func step_now() -> String:
	for path in STEPS:
		if not awake() and not ResourceLoader.has_cached(path):
			return STEPS[path]
	return ""


## Класс игры по имени из CLASSES. Только когда игра проснулась: раньше его ещё собирает рабочий
## поток, и главный поток встал бы его ждать.
static func of(title: String) -> GDScript:
	return load(CLASSES[title]) as GDScript


## Догрузить игру рабочим потоком и разбудить её. Повторный вызов ничего не делает.
static func warm(tree: SceneTree) -> void:
	if stage != Stage.LIGHT:
		return
	stage = Stage.LOADING
	_fps_was = Engine.max_fps
	draw_less(LOADING_FPS)
	var from: int = Time.get_ticks_msec()
	# Типы автозагрузок движок берёт из настроек проекта: игра должна собраться с полными.
	for title in _real:
		ProjectSettings.set_setting("autoload/" + title, "*" + _real[title])
	var worker: Thread = Thread.new()
	worker.start(_load_all)
	while worker.is_alive():
		await tree.process_frame
	worker.wait_to_finish()
	var loaded: int = Time.get_ticks_msec()
	Engine.max_fps = _fps_was   # до пробуждения: дальше пределом кадров правит игра (FocusHold)
	_wake(tree)
	stage = Stage.AWAKE
	print("МЕНЮ: игра догружена через %d мс от запуска процесса (сборка рядом с меню — %d мс, пробуждение — %d мс)"
			% [Time.get_ticks_msec(), loaded - from, Time.get_ticks_msec() - loaded])
	of("MachineIcons").bake(tree)   # иконки построек — их вид в мире (не в headless)


## Рабочий поток собирает всё за один проход: кадров под меню мало, и ждать кадра после каждого
## файла значило бы терять время. Поток свой, а не из WorkerThreadPool: внутри задания пула
## load() заводит ещё одно задание, и движок теряет его талон (утечка при выходе).
static func _load_all() -> void:
	for path in _real.values() + CLASSES.values() + [GAME_SCENE]:
		var got: Resource = load(path)
		if got == null:
			push_error("Late: не догрузился %s" % path)
		_kept.append(got)


## Рисовать меню реже, пока игра догружается. Более строгий предел не ослабляем.
static func draw_less(fps: int) -> void:
	if stage == Stage.LOADING:
		Engine.max_fps = fps if _fps_was <= 0 else mini(_fps_was, fps)


## Автозагрузки получают полные скрипты и проходят всё, что движок делает с ними при запуске: в
## дерево входят все по очереди, потом все по очереди готовы.
static func _wake(tree: SceneTree) -> void:
	var nodes: Array[Node] = []
	for title in _real:
		var node: Node = tree.root.get_node(title)
		node.set_script(load(_real[title]))
		nodes.append(node)
	for node in nodes:
		if node.has_method("_enter_tree"):
			node.call("_enter_tree")
	for node in nodes:
		node.notification(Node.NOTIFICATION_READY)


## Игру закрывают из меню, а рабочий поток ещё собирает скрипты. Прервать сборку движок не умеет и
## при обычном выходе ждал бы её конца: процесс висел бы без окна, а телефон сказал бы, что игра не
## отвечает. Несохранённого в меню нет (профиль пишется сразу), поэтому процесс снимает себя сам.
static func finish() -> void:
	if stage == Stage.LOADING:
		OS.kill(OS.get_process_id())

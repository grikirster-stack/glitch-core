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

static var stage: Stage = Stage.FULL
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


## Класс игры по имени из CLASSES. Только когда игра проснулась: раньше его ещё собирает рабочий
## поток, и главный поток встал бы его ждать.
static func of(title: String) -> GDScript:
	return load(CLASSES[title]) as GDScript


## Догрузить игру рабочим потоком и разбудить её. Повторный вызов ничего не делает.
static func warm(tree: SceneTree) -> void:
	if stage != Stage.LIGHT:
		return
	stage = Stage.LOADING
	var from: int = Time.get_ticks_msec()
	# Типы автозагрузок движок берёт из настроек проекта: игра должна собраться с полными.
	for title in _real:
		ProjectSettings.set_setting("autoload/" + title, "*" + _real[title])
	for path in _real.values() + CLASSES.values() + [GAME_SCENE]:
		var error: Error = ResourceLoader.load_threaded_request(path)
		while error == OK and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await tree.process_frame
		var got: Resource = ResourceLoader.load_threaded_get(path) if error == OK else null
		if got == null:
			push_error("Late: не догрузился %s" % path)
		_kept.append(got)
	var loaded: int = Time.get_ticks_msec()
	_wake(tree)
	stage = Stage.AWAKE
	print("МЕНЮ: игра догружена через %d мс от запуска процесса (сборка рядом с меню — %d мс, пробуждение — %d мс)"
			% [Time.get_ticks_msec(), loaded - from, Time.get_ticks_msec() - loaded])
	of("MachineIcons").bake(tree)   # иконки построек — их вид в мире (не в headless)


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

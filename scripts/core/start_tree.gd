class_name StartTree
extends SceneTree
## Главный цикл игры (application/run/main_loop_type в project.godot): обычное дерево сцен,
## которое само выбирает, с чего начать (docs/adr/0040-light-start.md, #1516).
##
## Игру открыли просто так — первым встаёт меню, и собирается к нему только его часть скриптов;
## остальное догружается, пока меню уже на экране (Late). С флагами (сервер, вход по сети,
## сценарий) или со своей сценой в командной строке игра собирается целиком, как раньше.
## Инструменты --script приходят со своим циклом и этого файла не касаются.
##
## Решать надо раньше автозагрузок: движок создаёт цикл до них и список их читает после. Поэтому
## здесь нельзя упоминать ни автозагрузки, ни классы игры — только Late: упоминание тянет сборку.

## Пустая сцена, с которой движок запускает игру (run/main_scene). Её читают раньше, чем цикл
## успевает что-то решить, поэтому настоящую сцену ставит _initialize.
const START_SCENE: String = "res://scenes/start.tscn"
const MENU_SCENE: String = "res://scenes/menu.tscn"
const GAME_SCENE: String = "res://scenes/main.tscn"
## Концы имён, по которым движок узнаёт сцену среди своих аргументов.
const SCENE_ENDS: Array[String] = [".tscn", ".scn", ".escn", ".res", ".tres"]


func _init() -> void:
	if opens_menu(OS.get_cmdline_args(), OS.get_cmdline_user_args()):
		Late.begin()


## Откроется ли меню: флагов игры нет, и сцену в командной строке не назвали.
static func opens_menu(args: PackedStringArray, user_args: PackedStringArray) -> bool:
	if not user_args.is_empty():
		return false
	for a in args:
		for end in SCENE_ENDS:
			if a.ends_with(end):
				return false
	return true


## Автозагрузки и пустая сцена уже созданы, но в дерево ещё никто не вошёл: на место пустой сцены
## встаёт меню или игра. Игра с флагами сама решит, что ей делать (main.gd, _net_boot).
func _initialize() -> void:
	if current_scene != null:
		if current_scene.scene_file_path != START_SCENE:
			return   # сцену назвали в командной строке
		var empty: Node = current_scene
		current_scene = null
		root.remove_child(empty)
		empty.free()
	var light: bool = Late.light()
	var scene: Node = (load(MENU_SCENE if light else GAME_SCENE) as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	if not light:
		return
	root.tree_exiting.connect(Late.finish)
	# Догрузка — после первого кадра меню: до него она только мешала бы. Кадр рисуют в конце шага
	# цикла, поэтому ждём второго шага, а не сигнала рисования: у свёрнутого окна его не будет.
	await process_frame
	await process_frame
	Late.warm(self)

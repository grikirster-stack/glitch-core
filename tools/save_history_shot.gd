extends SceneTree
## Кадры экрана «Загрузить» с историей мира (#749) для README: список миров со звёздочкой и
## «Автосохранения» одного из них. Сохранения — выдуманные, файлы тестового прогона
## (TestEnv): миры игрока не видны и не трогаются; своё за собой убирает.
##   godot --path . --windowed --position -10000,-10000 --resolution 1280x720 \
##         --script res://tools/save_history_shot.gd -- --out=res://docs/img/shots
## Пишет save_load.png и save_history.png. Headless не рисует — окно за экраном.
##
## В режиме --script имена автозагрузок на этапе разбора недоступны, а Save их зовёт:
## Save и SaveHistory берём через load(), меню — через call().

const TITLE: String = "Мой замок"
## Он же на кадре другого языка (--lang=en): название вводит игрок, игра его не переводит.
const TITLE_OTHER: String = "My castle"

var _out: String = "res://docs/img/shots"
var _frames: int = 0
var _menu: Node = null
var _save: GDScript = null
var _hist: GDScript = null
var _slots: Array = []


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 3:
		_make_saves()
		_menu = load("res://scenes/menu.tscn").instantiate()
		root.add_child(_menu)
	elif _frames == 15:
		_menu.call("show_load", "single")
	elif _frames == 45:
		_shot("save_load.png")
		_menu.call("select_slot", _save.call("title_slot", _title()))
		_menu.call("show_copies")
	elif _frames == 75:
		_shot("save_history.png")
		_cleanup()
		return true
	return false


## Название «Моего замка» на языке кадра.
func _title() -> String:
	return TITLE if Tr.language() == Tr.SOURCE else TITLE_OTHER


## Три мира: «Мой замок» со звёздочкой и историей, безымянный и «Прежний мир».
func _make_saves() -> void:
	_save = load("res://scripts/core/save.gd")
	_hist = load("res://scripts/core/save_history.gd")
	var named: String = _save.call("title_slot", _title())
	# «Прежний мир» игра называет на языке игрока в миг переезда (Save.keep_previous).
	var kept: String = _save.call("title_slot", Tr.s(String(_save.get("KEPT_TITLE"))))
	_slots = [named, kept, String(_save.get("DEFAULT_SLOT"))]
	_cleanup()
	_write(kept, 777, 9, "")
	_write(String(_save.get("DEFAULT_SLOT")), 4242, 12, "")
	# История «Моего замка»: вход в игру на смене 44, рассветы постарше и три последних.
	for e in [[35, "d"], [40, "d"], [44, "e"], [45, "d"], [46, "d"], [47, "d"]]:
		_write(named, 31337, int(e[0]), _title())
		_hist.call("keep", named, String(e[1]), int(e[0]))
	_write(named, 31337, 47, _title())
	_save.call("set_fav", named, true)


## Файл сохранения с пустой сеткой нашего размера: меню читает из него название, сид и смену.
func _write(slot: String, world_seed: int, day: int, title: String) -> void:
	var world: Node = root.get_node("World")
	var grid: PackedByteArray = PackedByteArray()
	grid.resize(int(world.get("W")) * int(world.get("H")))
	var body: Dictionary = {"version": int(_save.get("VERSION")), "seed": world_seed, "game": {"day_number": day},
			"player": {}, "world": {"w": int(world.get("W")), "h": int(world.get("H")), "tiles": grid, "fluid": grid,
			"explored": grid}}
	if title != "":
		body["title"] = title
	var f: FileAccess = FileAccess.open(_save.call("path_for", slot), FileAccess.WRITE)
	f.store_buffer(_save.call("encode", body))
	f.close()


func _shot(file_name: String) -> void:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out.path_join(file_name))
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	print("save_history_shot: %s (%d)" % [path, img.save_png(path)])


func _cleanup() -> void:
	for s in _slots:
		_save.call("delete_world", String(s))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.default_path()))

extends SceneTree
## Кадр главного меню (для глаз): окно за экраном, PNG в --out=.
##   godot --path . --windowed --position -10000,-10000 --resolution 1280x720 \
##         --script res://tools/menu_shot.gd -- --out=res://.work/menu.png [--hero]
## --hero — открыть экран героя (вид, лавка); --ui=2 — «Размер надписей» 200 % (телефон);
## --try=часть — примерить следующий вариант части (платный: под строками «Купить»).
## --screen=имя — открыть экран меню (settings, together, …).
## --update=1.2.3 — будто вышла такая версия: кнопка обновления видна; --touch — телефон.

var _out: String = "res://.work/menu.png"
var _hero: bool = false
var _ui: float = 0.0
var _try: int = -1
var _screen: String = ""
var _update: String = ""
var _frames: int = 0
var _menu: Node = null


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--hero":
			_hero = true
		elif a.begins_with("--ui="):
			_ui = float(a.substr(5))
		elif a.begins_with("--try="):
			_try = int(a.substr(6))
		elif a.begins_with("--screen="):
			_screen = a.substr(9)
		elif a.begins_with("--update="):
			_update = a.substr(9)
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	_menu = load("res://scenes/menu.tscn").instantiate()
	root.add_child(_menu)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 5 and _ui > 0.0:
		var ui: Node = root.get_node("UI")
		ui.call("set_ui_scale", _ui, false)
		_menu.call("_fit_menu")
	if _frames == 8 and _update != "":
		_menu.call("_apply_update", {"tag": _update,
				"html_url": "https://github.com/grikirster-stack/glitch-core/releases/tag/v%s" % _update, "apk_url": ""})
	if _frames == 12 and _screen == "load":
		_menu.call("show_load", "single")   # список сохранений читается при открытии
	elif _frames == 12 and _screen != "" and _menu.has_method("show_screen"):
		_menu.call("show_screen", _screen)
	if _frames == 15 and _try >= 0:
		_menu.call("step_part", _try, 1)
	if _frames == 10 and _hero:
		if _menu.has_method("_show_hero"):
			_menu.call("_show_hero")
		elif _menu.get("hero_button") != null:
			(_menu.get("hero_button") as Button).pressed.emit()
	if _frames == 40:
		var img: Image = root.get_texture().get_image()
		var path: String = ProjectSettings.globalize_path(_out)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		print("menu_shot: %s (%d)" % [path, img.save_png(path)])
		return true
	return false

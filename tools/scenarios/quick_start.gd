extends ScenarioBase
## Старт игры: скрипты собираются быстро, пока первым на вопрос «что это за файл» отвечает
## QuickStart. Встанет он не первым или ответит не то — игра запустится, но вдвое дольше, и
## никто не заметит. Поэтому проверяем порядок и ответы, а не секунды: они у каждой машины свои.
##  * QuickStart — первая автозагрузка, Boot — вторая;
##  * чужих классов и автозагрузок в нём нет: они собирались бы ещё по-старому;
##  * на скрипт отвечает «GDScript», про остальное молчит и сам ничего не загружает;
##  * заставка есть, и это не логотип движка.

const PATH: String = "res://scripts/autoload/quick_start.gd"


func run() -> void:
	var order: Array[String] = []
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load("res://project.godot")
	for key in cfg.get_section_keys("autoload"):
		order.append(key)
	ok("QuickStart — первая автозагрузка, за ним Boot", order.slice(0, 2) == ["QuickStart", "Boot"], ", ".join(order.slice(0, 3)))
	var node: Node = get_tree().root.get_node_or_null("QuickStart")
	var loader: ResourceFormatLoader = node.get("_loader") if node != null else null
	ok("загрузчик типа на месте", loader != null)
	if loader == null:
		finish()
		return
	ok("на скрипт отвечает «GDScript»", loader._get_resource_type("res://scripts/main.gd") == "GDScript")
	ok("про картинку, сцену и перевод молчит", loader._get_resource_type("res://icon.svg") == ""
			and loader._get_resource_type("res://scenes/main.tscn") == "" and loader._get_resource_type("res://i18n/en.po") == "")
	ok("сам ничего не загружает", not loader._recognize_path("res://scripts/main.gd", &"")
			and loader._get_recognized_extensions().is_empty())
	var code: String = ""
	for line in FileAccess.get_file_as_string(PATH).split("\n"):
		code += line.get_slice("#", 0) + "\n"
	var names: Array[String] = order.duplicate()
	for info: Dictionary in ProjectSettings.get_global_class_list():
		names.append(String(info["class"]))
	var used: Array[String] = []
	for n in names:
		if RegEx.create_from_string("\\b%s\\b" % n).search(code) != null:
			used.append(n)
	ok("своих классов и автозагрузок в нём нет", used.is_empty(), ", ".join(used))
	var splash: String = String(ProjectSettings.get_setting("application/boot_splash/image", ""))
	ok("заставка своя, а не логотип движка", splash != "" and ResourceLoader.exists(splash), splash)
	finish()

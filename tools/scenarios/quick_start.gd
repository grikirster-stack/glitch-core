extends ScenarioBase
## Старт игры: скрипты собираются быстро, пока первым на вопрос «что это за файл» отвечает
## QuickStart. Встанет он не первым или ответит не то — игра запустится, но вдвое дольше, и
## никто не заметит. Поэтому проверяем порядок и ответы, а не секунды: они у каждой машины свои.
##  * QuickStart — первая автозагрузка, Boot — вторая;
##  * чужих классов и автозагрузок в нём нет: они собирались бы ещё по-старому;
##  * на скрипт отвечает «GDScript», про остальное молчит и сам ничего не загружает;
##  * заставка есть, и это не логотип движка;
##  * трёхмерный шейдер — самый короткий: движок собирает его при самом первом запуске, даже если
##    в игре нет ничего трёхмерного, и с настройками движка это лишние четыре секунды;
##  * номера предметов и тайлов — не именованные перечисления: у именованного движок копирует
##    весь список имён на каждом упоминании, и старт снова стал бы на треть длиннее;
##  * картинки блоков нарезаны рабочим потоком и к первому миру стоят на месте все до одной;
##  * словари чужих языков не читаются, пока язык не выбрали;
##  * дела экрана ожидания (Late.STEPS) — настоящие файлы игры, а котик на нём с каждым делом бодрее.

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
	_flat()
	_numbers()
	_tiles()
	_catalogs()
	await _waiting()
	finish()


## Появится в игре трёхмерная сцена — эти настройки надо вернуть (ADR-040, § 4): с ними свет на ней
## грубый, и ламп только две.
func _flat() -> void:
	var lamps: Array[int] = []
	for key in ["max_renderable_lights", "max_lights_per_object"]:
		lamps.append(int(ProjectSettings.get_setting("rendering/limits/opengl/" + key)))
	ok("трёхмерный шейдер — самый короткий", ProjectSettings.get_setting("rendering/shading/overrides/force_vertex_shading") == true
			and lamps == [2, 2], "ламп %s" % [lamps])
	ok("игра плоская: трёхмерных узлов нет", get_tree().root.find_children("*", "Node3D", true, false).is_empty())


func _numbers() -> void:
	var constants: Dictionary = (load("res://scripts/core/ids.gd") as GDScript).get_script_constant_map()
	ok("IDs.I и IDs.T — классы, а не именованные перечисления", constants["I"] is GDScript and constants["T"] is GDScript)
	ok("номера предметов идут подряд с нуля", IDs.I.values() == range(IDs.I.size()), "%d предметов" % IDs.I.size())
	ok("номера тайлов идут подряд с нуля", IDs.T.values() == range(IDs.TILE_COUNT), "%d тайлов" % IDs.T.size())
	ok("имя → номер и обратно", IDs.I.id_of("STATUE") == IDs.I.STATUE and IDs.I.find_key(IDs.I.STATUE) == "STATUE"
			and IDs.I.id_of("нет такого") == -1 and IDs.T.find_key(IDs.TILE_COUNT) == null)


func _tiles() -> void:
	var tiles: TileSet = World.tilemap.tile_set
	ok("картинки блоков на месте: рабочий поток закончил", World._tiles_task == -1 and World._tiles_src == null and tiles.has_source(0))
	var source: TileSetAtlasSource = tiles.get_source(0) as TileSetAtlasSource
	var cut: int = source.get_tiles_count() if source != null else 0
	ok("нарезаны все клетки атласа", cut == DB.atlas_cells.size() and source.use_texture_padding, "%d из %d" % [cut, DB.atlas_cells.size()])


## Экран ожидания: скрипт переименовали — его дело не сделалось бы никогда, а следа лапки не хватало бы.
func _waiting() -> void:
	var lost: Array[String] = []
	for path in Late.STEPS:
		if not ResourceLoader.exists(path):
			lost.append(path)
	ok("дела экрана ожидания — файлы игры, все на месте", lost.is_empty() and Late.STEPS.size() >= 6, ", ".join(lost))
	ok("игра собрана — сделаны все дела", Late.steps_done() == Late.STEPS.size() and Late.step_now() == "",
			"%d из %d" % [Late.steps_done(), Late.STEPS.size()])
	var cover: WaitCover = WaitCover.new()
	UI.add_child(cover)
	cover.cat.look = Avatar.random_cat_look(RandomNumberGenerator.new())
	cover.show_loading()
	var poses: Array[Rect2] = []
	for share: float in [0.1, 0.5, 0.7, 1.0]:
		cover.cat.aim = share
		cover.cat.wake = share
		await wait(0.1)
		var lay: Dictionary = cover.cat.pose()
		poses.append(lay["torso"])
	ok("котик спит лёжа, а проснувшись — стоит", poses[0].size.x > poses[0].size.y and poses[1].size.x > poses[1].size.y
			and poses[2].size.y >= poses[2].size.x and poses[3].size.y >= poses[3].size.x, str(poses))
	var calm: bool = GlitchCalm.calm
	GlitchCalm.calm = true
	var highest: float = 0.0
	for i in 20:
		await wait(0.05)
		highest = maxf(highest, cover.cat.hop())
	GlitchCalm.calm = calm
	ok("«Меньше глитча» — котик на экране ожидания не скачет", highest == 0.0, "%.1f" % highest)
	cover.queue_free()


## Разбираем языки ещё раз, как на старте: прошлые сценарии могли их уже менять.
func _catalogs() -> void:
	var was: String = Tr.language()
	Tr._booted = false
	Tr._catalogs = {}
	Tr.boot()
	var expected: Array = [] if Tr.language() == Tr.SOURCE else [Tr.language()]
	ok("языки известны, чужие словари не прочитаны", Tr.languages().size() > 3 and Tr._catalogs.keys() == expected,
			"языков %d, прочитано %s" % [Tr.languages().size(), Tr._catalogs.keys()])
	Tr.set_language("en", false)
	ok("выбрали английский — словарь появился", Tr._catalogs.has("en") and Tr._catalogs.size() <= expected.size() + 1
			and Tr.s("Настройки") != "Настройки", Tr.s("Настройки"))
	Tr.set_language(was, false)

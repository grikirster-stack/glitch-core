extends SceneTree
## Кадр страницы «Мир» журнала — хроника мира (docs/adr/0009-living-universe.md § 22):
##   docs/img/shots/world_page.png — карточка мира слева, записи смен справа.
## Запускается с файлом мира, в котором живёт сосед, — название и имя соседа берутся из него:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/chronicle_shot.gd -- --seed=31337 --world=res://worlds/rubber_forest.json
## Ключи: --out=путь — кадр в другой файл (окно другого размера — экран телефона);
## --touch — раскладка под палец; --chest — вместо страницы «Мир» окно сундука соседа
## (docs/img/shots/neighbour_chest.png, § 21: сундук закрыт — «Забрать своё»). То же окно на
## телефоне лёжа — docs/img/shots/neighbour_chest_phone.png: --resolution 1600x720 и ключи
## --chest --touch --out=res://docs/img/shots/neighbour_chest_phone.png.
##
## Записи — придуманные: так выглядит хроника мира, в котором неделю играли трое; сосед
## поставлен ждать резину и стекло. Классы с автозагрузками в --script заранее не
## компилируются — хроника берётся через load(), состояние соседа — числом (4 — ждёт).
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.

const OUT: String = "res://docs/img/shots/world_page.png"
const OUT_CHEST: String = "res://docs/img/shots/neighbour_chest.png"
const HARD_LIMIT: float = 60.0
const DAY: int = 115
const RECORDS: Array = [
	{"a": 96, "b": 103, "who": ["Кира"], "n": {"fix": 14, "tidy": 2},
			"ev": [["lib", "Большой батут", "", 1], ["gift", "Кира", "", 24]]},
	{"a": 104, "b": 107, "who": ["Кира", "Тим"], "n": {"fix": 31, "dig": 12},
			"ev": [["in", "Тим", "Космосклон", 1], ["own", "Светящийся тоннель", "", 1], ["out", "Тим", "Заводной двор", 1]]},
	{"a": 108, "b": 108, "who": ["Мурка"], "n": {}, "ev": []},
	{"a": 110, "b": 114, "who": ["Кира", "Мурка", "Лёва"], "n": {"fix": 9, "tidy": 5, "chop": 2},
			"ev": [["gift", "Лёва", "", 8], ["own", "Карусель", "", 1], ["own", "", "", 1]]},
	{"a": 115, "b": 115, "who": ["Кира"], "n": {"fix": 3}, "ev": [["in", "Кира", "Мурград", 1]]},
]
## Ники игроков и названия построек, которые придумали сами игроки и сосед, на кадре другого
## языка (--lang=en): игра их не переводит, у английского кадра они свои. Названия миров —
## из списка миров сервера, их переводит каталог.
const WORDS_OTHER: Dictionary = {"Кира": "Kira", "Тим": "Tim", "Мурка": "Murka", "Лёва": "Leo",
		"Большой батут": "Big trampoline", "Светящийся тоннель": "Glowing tunnel", "Карусель": "Carousel"}

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("chronicle_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	_boot.call_deferred()


func _boot() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("chronicle_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var chest_shot: bool = OS.get_cmdline_user_args().has("--chest")
	var out: String = OUT_CHEST if chest_shot else OUT
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	game.set("time_of_day", 0.42)
	await _frames(40)
	game.set("day_number", DAY)
	var chronicle: GDScript = load("res://scripts/world/chronicle.gd")
	chronicle.call("from_net", _records())
	# Сосед ждёт блоки, которых ему самому не добыть: строка «Соседу не хватает» в карточке мира.
	var post = root.get_node("World").call("keeper_post")
	if post != null:
		post.set_process(false)
		post.set("state", 4)
		post.set("asks", [[IDs.I.RUBBER, 12], [IDs.I.GLASS, 4]])
	if OS.get_cmdline_user_args().has("--touch"):
		ui.set("touch_on", true)
	var hud: Node = ui.get("hud")
	if hud != null:
		hud.set("notes", [])
	if chest_shot and post != null and post.call("chest") != null:
		# Окно сундука соседа: герой рядом, в сундуке — запас соседа и пять цветов героя.
		var box: Node2D = post.call("chest")
		var hero: Node2D = current_scene.get("player")
		hero.global_position = box.global_position + Vector2(20.0, 0.0)
		hero.set("vel", Vector2.ZERO)
		box.call("receive_item", IDs.I.FLOWER, 5)
		ui.call("open_chest", box)
	else:
		ui.call("open_world_page")
	await _frames(40)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("chronicle_shot: %s (%d)" % [out, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Записи хроники на языке кадра (WORDS_OTHER).
func _records() -> Array:
	if Tr.language() == Tr.SOURCE:
		return RECORDS
	var out: Array = RECORDS.duplicate(true)
	for rec in out:
		var who: Array = []
		for nick in rec["who"]:
			who.append(WORDS_OTHER.get(String(nick), nick))
		rec["who"] = who
		for e in rec["ev"]:
			e[1] = WORDS_OTHER.get(String(e[1]), e[1])
	return out

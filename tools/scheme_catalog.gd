extends SceneTree
## Каталог схем: docs/schemes/README.md и картинки docs/schemes/img/<id>.png.
## Каждую схему из tools/scheme_library.gd строит в небе над лагерем, включает (demo),
## снимает кадр и код (SchemeCode) и пишет страницу каталога: зачем схема, что нужно, как
## работает и код, который вставляют в тетрадь схем.
##
## Классы с автозагрузками в --script заранее не компилируются — скрипты берутся через load().
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/scheme_catalog.gd -- --seed=31337
## После правки схем каталог нужно пересобрать: сценарий scheme_library сверяет коды из
## README с данными.

const OUT_DIR: String = "res://docs/schemes/"
const HARD_LIMIT: float = 240.0
## Разделы каталога: заголовок и id схем по порядку.
const GROUPS: Array = [
	["Двери и замки", ["day_door", "two_cats", "trap_lock", "base_gate", "night_pass"]],
	["Свет и сигналы", ["night_lamp", "siren", "alarm_any", "traffic", "rainbow"]],
	["Музыка и подарки", ["jingle", "morning_gift"]],
	["Память и счёт", ["every_fourth", "binary", "hall_switch", "set_reset", "color_register"]],
	["Нейроны и сети", ["neuron_lock", "vote", "half_adder", "lock9"]],
	["Простой компьютер", ["full_adder", "digit", "screen"]],
]

var _elapsed: float = 0.0
var world: Node = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("scheme_catalog: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("scheme_catalog: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	world = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var lib: GDScript = load("res://tools/scheme_library.gd")
	var code_s: GDScript = load("res://scripts/world/scheme_code.gd")
	var db: Node = root.get_node("DB")
	game.set("scenario_mode", true)
	current_scene.set("scenario_mode", true)
	game.set("time_of_day", 0.42)
	await _frames(170)   # мир, герой и иконки построек
	var hud: Node = ui.get("hud")
	if hud != null:
		hud.set("notes", [])
		hud.visible = false
	var player: Node2D = current_scene.get("player")
	player.set_physics_process(false)
	player.visible = false
	var cam: Camera2D = player.get("camera")
	cam.position_smoothing_enabled = false
	var o: Vector2i = Vector2i(world.W / 2 - 90, 6)
	for y in range(o.y - 4, o.y + 16):
		for x in range(o.x - 4, o.x + 32):
			world.set_tile(x, y, IDs.T.AIR)
	var by_id: Dictionary = {}
	for s in lib.all():
		by_id[String(s["id"])] = s
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR + "img"))
	var md: PackedStringArray = _head(lib.all().size())
	var number: int = 0
	for g in GROUPS:
		md.append("## %s" % String(g[0]))
		md.append("")
		for id in g[1]:
			var s: Dictionary = by_id[String(id)]
			number += 1
			var sz: Vector2i = lib.size_of(s)
			lib.clear(o, 30, 16)
			for x in range(o.x - 6, o.x + 34):   # небо вокруг и пол под нижним рядом схемы
				for y in range(o.y - 4, o.y + 16):
					world.set_tile(x, y, IDs.T.STONE if y == o.y + sz.y else IDs.T.AIR)
			game.set("time_of_day", 0.42)   # прогон долгий: без этого к середине каталога наступит ночь
			await _frames(3)
			lib.build(s, o)
			await _demo(lib, s, o)
			world.beams.mark_dirty()
			var zoom: float = 4.0 if sz.x <= 17 else 3.0
			if sz.y > 11:
				zoom = 3.0   # высокая схема (цифра) при четырёх не влезает в кадр
			cam.zoom = Vector2(zoom, zoom)
			var mid: Vector2 = (Vector2(o) + Vector2(sz) * 0.5) * float(world.TILE)
			player.global_position = mid
			cam.global_position = mid
			cam.reset_smoothing()
			await _frames(70)
			var shot: Dictionary = lib.snapshot(s, o)
			var code: String = code_s.encode(shot)
			if code == "" or (shot["cells"] as Array).size() != (s["cells"] as Array).size():
				push_error("scheme_catalog: «%s» не снялась целиком" % String(s["title"]))
				quit(1)
				return
			await RenderingServer.frame_post_draw
			var img: Image = root.get_texture().get_image()
			var px: Vector2 = (Vector2(sz) + Vector2(3.0, 2.6)) * float(world.TILE) * zoom
			var view: Vector2 = Vector2(img.get_size())
			var rect: Rect2i = Rect2i(Vector2i(((view - px) * 0.5).floor()), Vector2i(px.floor())).intersection(
					Rect2i(Vector2i.ZERO, img.get_size()))
			var err: int = img.get_region(rect).save_png(ProjectSettings.globalize_path("%simg/%s.png" % [OUT_DIR, String(id)]))
			print("scheme_catalog: %2d. %s — %d блоков, код %d знаков, кадр %s (%d)" % [number, String(s["title"]),
					(s["cells"] as Array).size(), code.length(), str(rect.size), err])
			md.append_array(_section(number, s, shot, code, db))
	lib.clear(o, 30, 14)
	var f: FileAccess = FileAccess.open(OUT_DIR + "README.md", FileAccess.WRITE)
	f.store_string("\n".join(md) + "\n")
	f.close()
	print("scheme_catalog: %sREADME.md — схем %d" % [OUT_DIR, number])
	quit(0)


## Что включить для картинки: demo схемы, иначе все «входы» (рычаги, кнопки, плитки, датчики).
## Шаг ["wait", с] — подождать: защёлка ловит только фронт луча после первого перестроения,
## поэтому кнопку перед ней нажимают, когда схема уже собрана и луч перестроен.
func _demo(lib: GDScript, s: Dictionary, o: Vector2i) -> void:
	if s.has("demo"):
		for st in s["demo"]:
			if String(st[0]) == "wait":
				world.beams.mark_dirty()
				await _frames(int(ceilf(float(st[1]) * 60.0)))
				continue
			lib.set_input(o, int(st[1]), int(st[2]), int(st[3]) != 0)
		return
	for c in s["cells"]:
		lib.set_input(o, int(c[0]), int(c[1]), true)


## «21 готовая схема», «22 готовые схемы», «25 готовых схем».
static func _schemes_word(count: int) -> String:
	var m10: int = count % 10
	var m100: int = count % 100
	if m10 == 1 and m100 != 11:
		return "готовая схема"
	if m10 >= 2 and m10 <= 4 and (m100 < 12 or m100 > 14):
		return "готовые схемы"
	return "готовых схем"


func _head(count: int) -> PackedStringArray:
	return PackedStringArray([
		"# Каталог схем",
		"",
		"%d %s на лучах для Мур-Глитча: двери и замки, свет и сигналы, музыка, память и нейроны." % [count, _schemes_word(count)],
		"У каждой есть **код**. Скопируй его, вставь в игре — и получишь чертёж: призрак покажет, что куда ставить,",
		"а блоки сами повернутся и настроятся. Нейроны приходят уже выученными.",
		"",
		"## Как вставить схему",
		"",
		"1. Скопируй код схемы целиком — он начинается с `murschema1:`. На GitHub у блока с кодом есть кнопка копирования.",
		"2. В игре открой **Тетрадь схем**: клавиша **N** или кнопка в журнале.",
		"3. Внизу списка нажми **+ Вставить схему по коду**. Схема появится в разделе «Мои схемы».",
		"4. Нажми **Построить по схеме** и нажимай на призраки: нужный блок встанет из рюкзака сам.",
		"",
		"Рецепты блоков открываются, когда в руках побывала горелка, зеркало или копилка, а потом датчик; первый чип «Нейрон» дарит",
		"Звездочёт за кодовый замок. Огоньку под крышей и ночью нужен уголь.",
		"",
		"## Как поделиться своей",
		"",
		"1. Построй схему и встань рядом с ней.",
		"2. В тетради нажми **+ Запомнить мою схему** — запомнятся блоки вокруг котика: по 12 клеток в стороны и 10 вверх.",
		"3. На её странице нажми **Код** — код ляжет в буфер обмена. Отправь его другу в любом мессенджере.",
		"4. На сервере есть и второй путь: кнопка **В мир** кладёт схему в тетрадь этого мира — её видят все, кто там играет.",
		"",
		"Код — обычный текст: в нём блоки, их места, повороты и настройки, а у нейронов — веса и порог. Игра",
		"проверяет его при вставке и незнакомые блоки пропускает. Как устроена логика на лучах — в [docs/logic.md](../logic.md).",
		"",
	])


func _section(number: int, s: Dictionary, shot: Dictionary, code: String, db: Node) -> PackedStringArray:
	var need: Dictionary = {}
	var order: Array = []
	for c in shot["cells"]:
		var id: int = int(c[2])
		if not need.has(id):
			order.append(id)
		need[id] = int(need.get(id, 0)) + 1
	var parts: PackedStringArray = PackedStringArray()
	for id in order:
		parts.append("%s × %d" % [String(db.item_name(int(id))).to_lower(), int(need[id])])
	var list: String = ", ".join(parts)
	list = list.left(1).to_upper() + list.substr(1)
	var out: PackedStringArray = PackedStringArray([
		"### %d. %s" % [number, String(s["title"])],
		"",
		"![%s](img/%s.png)" % [String(s["title"]), String(s["id"])],
		"",
		"%s" % String(s["line"]),
		"",
		"**Зачем.** %s" % String(s["why"]),
		"",
		"**Нужно.** %s." % list,
		"",
		"**Как работает.**",
		"",
	])
	var k: int = 1
	for st in s["steps"]:
		out.append("%d. %s" % [k, String(st)])
		k += 1
	out.append_array(PackedStringArray(["", "**Код.**", "", "```", code, "```", ""]))
	return out


func _frames(n: int) -> void:
	for i in n:
		await process_frame

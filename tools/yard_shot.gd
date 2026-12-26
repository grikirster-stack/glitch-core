extends SceneTree
## Кадры двора у Большого дерева (docs/home-yard.md):
##   docs/img/shots/yard_day.png     — дерево с домиком и лагерь днём;
##   docs/img/shots/yard_evening.png — вечер: гирлянды в кроне светят;
##   docs/img/shots/yard_top.png     — котик на макушке, карта открылась;
##   docs/img/shots/yard_intro.png   — первый кадр новой игры: общий план двора;
##   docs/img/shots/yard_play.png    — занятия первой минуты (этап Д3а): котик взлетел с батута,
##                                     рядом яблоня со спелыми яблоками и лужа с рыбкой;
##   docs/img/shots/yard_neighbour.png — Пушок-сосед на крыльце просит яблочко (этап Д3б), внизу
##                                     в арке — колокольчик;
##   docs/img/shots/yard_signpost.png  — указатель двора: «Мурград» и «Озеро» (этап Д4);
##   docs/img/shots/yard_knock.png     — «Кто стучит?»: первые сумерки, колокольчик звонит сам;
##   docs/img/shots/yard_knock_answer.png — котик ответил, и снизу отозвались;
##   docs/img/shots/yard_knock_gift.png — утро: под колокольчиком росток света;
##   docs/img/shots/yard_knock_two.png — то же вдвоём: подарок взяла Аня, росток получил каждый;
##   docs/img/shots/yard_knock_far.png — котик живёт в сотне клеток от двора: стучат прямо под ним.
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/yard_shot.gd -- --seed=4242 --view=day
## Ключи: --view=day|evening|top|intro|play|neighbour|signpost|knock|knock_answer|knock_gift|knock_two|
## knock_far — какой кадр; --out=путь — куда записать; --zoom=1.5 и
## --cam=x,h — камера (столбец от лагеря и высота над настилом); --time=0.3 — время суток;
## --village=surface|sky|deep — где Мурград (по умолчанию — по сиду); --hud — оставить HUD;
## --at=секунды — кадр intro через столько секунд после старта (по умолчанию 0.8: общий план).
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const VIEWS: Dictionary = {
	"day": {"out": "res://docs/img/shots/yard_day.png", "time": 0.30, "zoom": 1.5, "cam": Vector2i(0, 10),
			"hero": Vector2i(1, 0), "hud": false},
	"evening": {"out": "res://docs/img/shots/yard_evening.png", "time": 0.71, "zoom": 1.8, "cam": Vector2i(0, 11),
			"hero": Vector2i(-8, 10), "hud": false},
	"top": {"out": "res://docs/img/shots/yard_top.png", "time": 0.30, "zoom": 2.0, "cam": Vector2i(0, 13),
			"hero": Vector2i(-1, 15), "hud": true},
	# Занятия первой минуты: котик в прыжке над батутом — к кадру он у верхней точки (fly).
	"play": {"out": "res://docs/img/shots/yard_play.png", "time": 0.30, "zoom": 2.2, "cam": Vector2i(-9, 5),
			"hero": Vector2i(-16, 9), "hud": false, "fly": true},
	# Знакомство с Пушком: котик на крыльце, сосед просит яблочко (talk — разговор перед кадром).
	"neighbour": {"out": "res://docs/img/shots/yard_neighbour.png", "time": 0.30, "zoom": 2.2, "cam": Vector2i(-4, 6),
			"hero": Vector2i(-7, 10), "hud": false, "talk": true},
	# Указатель двора (этап Д4): котик у столбика — надписи на дощечках видны.
	"signpost": {"out": "res://docs/img/shots/yard_signpost.png", "time": 0.30, "zoom": 2.6, "cam": Vector2i(10, 4),
			"hero": Vector2i(12, 0), "hud": false},
	# «Кто стучит?» (Knock): первые сумерки, ответ снизу и подарок утром под колокольчиком.
	"knock": {"out": "res://docs/img/shots/yard_knock.png", "time": 0.62, "zoom": 1.9, "cam": Vector2i(1, 3),
			"hero": Vector2i(-2, 0), "hud": true, "knock": "call"},
	"knock_answer": {"out": "res://docs/img/shots/yard_knock_answer.png", "time": 0.64, "zoom": 2.2, "cam": Vector2i(3, 0),
			"hero": Vector2i(-2, 0), "hud": true, "knock": "answer"},
	"knock_gift": {"out": "res://docs/img/shots/yard_knock_gift.png", "time": 0.30, "zoom": 3.2, "cam": Vector2i(2, 2),
			"hero": Vector2i(-2, 0), "hud": true, "knock": "gift"},
	"knock_two": {"out": "res://docs/img/shots/yard_knock_two.png", "time": 0.30, "zoom": 3.0, "cam": Vector2i(1, 2),
			"hero": Vector2i(-2, 0), "hud": true, "knock": "two"},
	"knock_far": {"out": "res://docs/img/shots/yard_knock_far.png", "time": 0.62, "zoom": 2.0, "cam": Vector2i(100, 3),
			"hero": Vector2i(100, 0), "hud": true, "knock": "far"},
	# Новая игра как есть: камеру и героя не трогаем — показ двора идёт сам (ViewZoom.intro).
	"intro": {"out": "res://docs/img/shots/yard_intro.png", "time": -1.0, "zoom": 0.0, "cam": Vector2i.ZERO,
			"hero": Vector2i.ZERO, "hud": true},
}

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("yard_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("yard_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var view: Dictionary = VIEWS["day"]
	var name: String = "day"
	var village: int = -1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--view=") and VIEWS.has(a.substr(7)):
			name = a.substr(7)
			view = VIEWS[name]
	var out: String = String(view["out"])
	var zoom: float = float(view["zoom"])
	var cam_at: Vector2i = view["cam"]
	var time: float = float(view["time"])
	var hud_on: bool = bool(view["hud"])
	var intro_at: float = 0.8
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--at="):
			intro_at = float(a.substr(5))
		elif a.begins_with("--zoom="):
			zoom = float(a.substr(7))
		elif a.begins_with("--time="):
			time = float(a.substr(7))
		elif a.begins_with("--cam="):
			var p: PackedStringArray = a.substr(6).split(",")
			cam_at = Vector2i(int(p[0]), int(p[1]))
		elif a.begins_with("--village="):
			village = {"surface": 0, "sky": 1, "deep": 2}.get(a.substr(10), -1)
		elif a == "--hud":
			hud_on = true
	if village >= 0:
		world.set("village_force", village)
		if world.get("tilemap"):
			world.get("tilemap").clear()
		world.call("generate", int(world.get("world_seed")))
		game.call("reset_run")
	if not bool(world.call("yard_stands")):
		push_error("yard_shot: в этом мире Большого дерева нет")
		quit(1)
		return
	var player: Node2D = current_scene.get("player")
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	# Прицел мыши в кадр не идёт: рамка цели копки с крестиком (hud._cross) и призрак «куда
	# встанет вещь из лапы» (hud._build_fx). Настоящая мышь у окна за экраном — где-то сбоку: рамка
	# вставала то на настил под лапами, то на листву над головой, а призрак фонаря — в угол кадра.
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	if name == "intro":
		while _elapsed < intro_at:
			await process_frame
		_save(out)
		return
	player.get("view_zoom").call("skip_intro")
	game.set("time_of_day", time)
	game.set("game_time", 30.0)   # стартовые подсказки уже погасли
	await _frames(8)
	var camp: Vector2i = world.get("beacon_cell")
	var hero: Vector2i = view["hero"]
	if String(view.get("knock", "")) == "far":
		var spot: Vector2i = _farm(world, camp, hero.x)
		hero += spot
		cam_at += spot
	player.global_position = world.cell_to_world(Vector2i(camp.x + hero.x, camp.y - hero.y)) + Vector2(0.0, -3.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", -1)
	player.set("look", Profile.DEFAULT_LOOK)   # герой-котик (меню здесь не грузит профиль)
	player.set("invuln", 1.0e9)
	player.get("inv").set("selected", 9)   # пустая лапа: без рамки «куда поставить» у курсора
	world.call("reveal_around", Vector2i(camp.x + cam_at.x, camp.y - 8), 46)
	# Кадр с макушки: котик встал на ствол — карта открывается сама (World.yard_view).
	await _frames(50 if name == "top" else 12)
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(zoom, zoom)
		cam.global_position = world.cell_to_world(Vector2i(camp.x + cam_at.x, camp.y - cam_at.y))
		cam.reset_smoothing()
	if hud != null:
		hud.set("tutorial_text", "")
		hud.set("hint_text", "")
		if not hud_on:
			hud.set("visible", false)
	if bool(view.get("talk", false)):
		var nb: Node = world.get("yard_neighbour")
		if nb != null:
			nb.call("say", String(game.call("neighbour_talk", player)))
		player.set("facing", 1)
	if bool(view.get("fly", false)):
		# Взлетел с батута: за десять кадров до снимка летит вверх — к кадру он у верхней точки.
		player.global_position = world.cell_to_world(Vector2i(camp.x + hero.x, camp.y - hero.y))
		player.set("vel", Vector2(0.0, -150.0))
	if view.has("knock"):
		await _knock(String(view["knock"]), player, world, game)
	else:
		await _frames(10)
	_save(out)


## Свой уголок вдали от двора: самое ровное место не ближе from клеток от лагеря, на траве — три фонаря.
## Возвращает, насколько оно дальше столбца from и выше настила.
func _farm(world: Node, camp: Vector2i, from: int) -> Vector2i:
	var surface: Array = Array(world.get("surface"))
	var best: int = from
	var least: int = 1000
	for x in range(from, from + 60):
		var cols: Array = range(camp.x + x - 8, camp.x + x + 9)
		var rows: Array = cols.map(func(col: int) -> int: return int(surface[col]))
		var bumps: int = int(rows.max()) - int(rows.min())
		var dry: bool = cols.all(func(col: int) -> bool: return world.call("get_tile", col, int(surface[col])) == IDs.T.GRASS)
		if dry and bumps < least:
			best = x
			least = bumps
	for dx in [-6, -2, 4]:
		var col: int = camp.x + best + dx
		world.call("set_tile", col, int(surface[col]) - 1, IDs.T.LIGHT_CRYSTAL)
	return Vector2i(best - from, camp.y - int(surface[camp.x + best]) + 1)


## Пролог «Кто стучит?» (Knock) к снимку: "call" — третий, длинный удар колокольчика; "answer" — котик
## ударил трижды, и снизу повторили; "gift" — росток под колокольчиком; "two" — игра вдвоём: подарок
## взяла Аня, росток у каждого; "far" — тот же третий удар, а котик далеко от двора.
func _knock(stage: String, player: Node2D, world: Node, game: Node) -> void:
	var rules: GDScript = load("res://scripts/world/knock.gd")
	var fx: GDScript = load("res://scripts/entities/knock_fx.gd")
	var knock: RefCounted = game.get("knock")
	var ui: Node = root.get_node_or_null("UI")
	if ui != null and ui.get("hud") != null:
		(ui.get("hud") as Node).call("clear_notes")   # строки начала игры к вечеру давно погасли
	rules.set("staged", true)
	player.set("facing", 1)
	if stage == "gift":
		knock.set("state", 3)   # Knock.St.GIFT
		await _frames(30)
		return
	if stage == "two":
		var friend: Node2D = (load("res://scripts/entities/player.gd") as GDScript).new()
		friend.set("net_role", 3)   # Player.NetRole.PUPPET: котик товарища
		friend.set("nick", "Аня")
		friend.set("look", 2)
		current_scene.add_child(friend)
		friend.add_child((load("res://scripts/net/net_players.gd") as GDScript).get("NickTag").new())
		friend.global_position = player.global_position + Vector2(70.0, 0.0)
		friend.set("facing", -1)
		(game.get("players") as Array).append(friend)
		knock.set("state", 3)
		knock.call("ring", friend, world.get("yard_bell"))
		player.get("inv").set("selected", 7)   # росток в лапе
		await _frames(30)
		return
	if stage == "answer":
		knock.set("state", 1)   # Knock.St.CALLED: снизу стучат, котик отвечает
		knock.set("rang", int(game.get("day_number")))
		for pause in [0, 18, 34]:
			await _frames(pause)
			knock.call("ring", player, world.get("yard_bell"))
	var strikes: int = 6 if stage == "answer" else 3
	while _elapsed < HARD_LIMIT:
		await process_frame
		var live: Variant = fx.get("live")
		if live != null and is_instance_valid(live) and int((live as Node).get("struck")) >= strikes:
			break
	await _frames(8)   # свет разгорелся, круги пошли


func _save(out: String) -> void:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("yard_shot: %s (%d)" % [out, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame

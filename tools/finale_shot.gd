extends SceneTree
## Финал кампании «Первый рейс Мурграда» живьём (docs/campaign-first-flight.md): котик на площадке
## маяка, экран итога главы 5 с последней строкой — и свет под снегом, которым ему отвечают снизу
## (main._knock_below). docs/img/shots/flight_finale.png
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/finale_shot.gd -- --mission=post_snow --no-intro
## Ключи: --out=путь — куда записать; --lang=en — итог на другом языке.
##
## Классы с автозагрузками в --script заранее не компилируются — игра и глава берутся узлами.

const HARD_LIMIT: float = 90.0
const OUT: String = "res://docs/img/shots/flight_finale.png"
## Сколько секунд главы уже прошло: без этого итог хвалил бы за победу за две секунды.
const CHAPTER_TIME: float = 860.0
## Снимаем на последнем, длинном стуке: свет под снегом ярче всего.
const LAST_KNOCK: int = 3
const KNOCK_LIMIT: int = 900

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("finale_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("finale_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var out: String = OUT
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	await _frames(60)
	var m: Node = game.get("mission")
	if m == null or String(m.get("id")) != "post_snow":
		push_error("finale_shot: нужна последняя глава — запустите с --mission=post_snow")
		quit(1)
		return
	# Всё, что было в главе до сигнала, уже сделано: стоят лестница и площадка маяка, котик на ней.
	for key in m.get("stations"):
		m.get("found")[key] = true
	m.set("stage", 3)
	var deck: Vector2i = m.get("positions").reply
	m.call("_stairs", deck, m.call("_toward_start", deck))
	m.set("_t_begin", float(game.get("game_time")) - CHAPTER_TIME)
	var hero: Node2D = current_scene.get("player")
	hero.global_position = m.call("pos", "reply") + Vector2(0, -4)
	hero.set("vel", Vector2.ZERO)
	hero.get("view_zoom").call("skip_intro")
	hero.get("camera").call("reset_smoothing")
	await _frames(90)
	if int(m.get("result")) == 0:
		m.call("win")
	var knock: GDScript = load("res://scripts/entities/knock_fx.gd")
	var waited: int = 0
	while waited < KNOCK_LIMIT and not _struck(knock):
		waited += 1
		await process_frame
	if waited >= KNOCK_LIMIT:
		push_error("finale_shot: снизу так и не ответили")
		quit(1)
		return
	await _frames(4)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("finale_shot: %s (%d)" % [path, err])
	quit(0 if err == OK else 1)


func _struck(knock: GDScript) -> bool:
	var live: Variant = knock.get("live")
	return is_instance_valid(live) and int(live.get("struck")) >= LAST_KNOCK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame

class_name Campaign
extends RefCounted
## Основная кампания — пять глав «Первого рейса Мурграда» от почты до Снега.
## Старые учебные главы «Свет» доступны по прежним id.
##
## Запуск: меню «Кампания» (одиночная) или «Создать игру» → «Режим» (сеть) кладут id
## главы в Net.session["mission"]; для отладки — флаг --mission=<id>. main.gd строит
## мир по SEED и зовёт start(). Пройденные главы — в профиле (Profile.campaign_done):
## следующая открывается, когда пройдена предыдущая.

## Мир кампании. На нём сняты картинки README; база глав рассчитана на его рельеф.
const SEED: int = 31337
const DIR: String = "res://scripts/campaign/missions/"
## Прежние id остаются доступны для сохранений и прямого запуска.
const LIGHT_CHAPTERS: Array[String] = ["dig", "fire", "mirror", "colors", "sun", "rainbow"]
const CHAPTERS: Array[String] = ["postcard", "post_radio", "post_cargo", "post_launch", "post_snow"]


static func has(id: String) -> bool:
	return CHAPTERS.has(id) or LIGHT_CHAPTERS.has(id)


## Новая глава (ещё не в дереве). Неизвестный id — null.
static func create(id: String) -> Mission:
	if not has(id):
		return null
	var m: Mission
	if CHAPTERS.has(id):
		m = load("res://scripts/campaign/first_flight.gd").new()
		m.call("configure", id, CHAPTERS.find(id) + 1)
	else:
		m = load(DIR + id + ".gd").new()
	m.name = "Mission"
	return m


## Описание главы для меню: {id, chapter, title, brief, teaches}.
static func info(id: String) -> Dictionary:
	var m: Mission = create(id)
	if m == null:
		return {}
	var d: Dictionary = {"id": id, "chapter": m.chapter, "title": m.title, "brief": m.brief,
			"teaches": m.teaches}
	m.free()
	return d


## Следующая глава ("" — последняя или id неизвестен).
static func next_of(id: String) -> String:
	var chapters := LIGHT_CHAPTERS if LIGHT_CHAPTERS.has(id) else CHAPTERS
	var i: int = chapters.find(id)
	if i < 0 or i + 1 >= chapters.size():
		return ""
	return chapters[i + 1]


## Открыта ли глава: первая — всегда, остальные — после предыдущей.
static func unlocked(id: String, done: PackedStringArray) -> bool:
	var chapters := LIGHT_CHAPTERS if LIGHT_CHAPTERS.has(id) else CHAPTERS
	var i: int = chapters.find(id)
	if i < 0:
		return false
	return i == 0 or done.has(chapters[i - 1])


## Хост и одиночная: глава id в сцене игры (мир сида SEED уже построен).
static func start(scene: Node, id: String) -> Mission:
	var m: Mission = create(id)
	if m == null:
		return null
	scene.add_child(m)
	Game.mission = m
	m.begin()
	return m


## Отметить главу пройденной в профиле игрока (не в тестовом прогоне чужого профиля:
## Profile.default_path сам изолирован TestEnv).
static func mark_done(id: String) -> void:
	if not Profile.done_memory.has(id):
		Profile.done_memory.append(id)
	var p: Profile = Profile.load_or_create()
	if p.campaign_done.has(id):
		return
	p.campaign_done.append(id)
	p.save_to()


# ------------------------------------------------------------------ СЕТЬ

## Клиент: состояние главы от хоста (снимок входа или кадр MISSION). Главы ещё нет —
## создаётся марионетка в текущей сцене.
static func net_apply(d: Dictionary) -> void:
	var id: String = String(d.get("id", ""))
	if not has(id):
		return
	var m = Game.mission
	if m == null or not is_instance_valid(m) or String(m.id) != id:
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		if tree == null or tree.current_scene == null:
			return
		m = create(id)
		m.puppet = true
		tree.current_scene.add_child(m)
		Game.mission = m
	m.apply_state(d)

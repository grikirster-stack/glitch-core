class_name Campaign
extends Chapters
## Кампания — пять глав «Первого рейса Мурграда» от почты до Снега.
##
## Запуск: меню «Кампания» (одиночная) или «Создать игру» → «Режим» (сеть) кладут id
## главы в Net.session["mission"]; для отладки — флаг --mission=<id>. main.gd строит
## мир по SEED и зовёт start(). Список глав, их названия и что открыто — в основе (Chapters):
## её зовёт меню, пока самой игры ещё нет.


## Новая глава (ещё не в дереве). Неизвестный id — null.
static func create(id: String) -> Mission:
	if not has(id):
		return null
	var m: Mission = load("res://scripts/campaign/first_flight.gd").new()
	m.call("configure", id, CHAPTERS.find(id) + 1)
	m.name = "Mission"
	return m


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

class_name DailyTask
extends RefCounted
## Задание дня (docs/adr/0023-daily-world.md, § 7): одна цель на мир дня, одна на всех —
## «а ты сегодня погладил Мура?». Какое задание у какого дня — DailyWorld.TASKS; здесь —
## счёт и отметка.
##
##   * Задание есть только у мира дня, начатого кнопкой «Мир дня»: одиночная игра в его слоте.
##     В сети, в главе, в мастерской и в мире, набранном по номеру руками, задания нет.
##   * Считается тем, что игра и так считает (ночи, руда, рассеянные тени), глубиной героя или
##     событием: житель принял задание, посажено семечко, Большого Мура погладили, котик
##     встал на трубу своего дома, заглянул в телескоп или в тайник домика (note).
##   * Выполнил — строка и салют над котиком; отметка лежит в сохранении мира (Game.daily_done)
##     и видна в меню под кнопкой «Мир дня».
##   * Наград нет: ни рыбок, ни предметов. Серий и отсчётов тоже нет (ADR-016, ADR-023 § 2).
##
## Считает тот, кто считает мир; задание — только в одиночной игре, так что это сам игрок.

const COLOR: Color = Color(1.0, 0.9, 0.55)
## Как часто проверять счёт, с.
const POLL: float = 1.0

static var _poll_t: float = 0.0
## Для какого мира уже выяснено, живёт ли в нём Большой Мур, и что вышло.
static var _mur_seed: int = -1
static var _mur_ok: bool = true


## Номер мира дня, в который сейчас играют, или 0 — задания нет: игра не одиночная, это глава,
## мастерская, свой мир сервера или мир, начатый не кнопкой «Мир дня» (не в её слоте).
static func number() -> int:
	if WorldPack.active() or Net.is_online() or Game.in_mission() or Game.creative or Game.handmade:
		return 0
	var n: int = Game.voyage.home_seed if Game.voyage != null else World.world_seed
	var date: Dictionary = DailyWorld.date_of(n)
	if date.is_empty() or Save.title != DailyWorld.title(date):
		return 0
	return n


## Задание этого мира: {key, need, text} или {} — задания нет. Какое задание досталось миру,
## запоминает сохранение (Game.daily_key): список заданий может вырасти, а начатый мир своё
## задание не меняет.
static func task() -> Dictionary:
	var n: int = number()
	if n <= 0:
		return {}
	var kept: Dictionary = DailyWorld.task_by_key(Game.daily_key)
	if not kept.is_empty():
		return kept
	var t: Dictionary = DailyWorld.task_of(n)
	if not possible(String(t.get("key", ""))):
		t = DailyWorld.TASKS[0]   # в этом мире такое задание не выполнить — задание попроще
	Game.daily_key = String(t.get("key", ""))
	return t


## Можно ли выполнить задание key в этом мире. Большому Муру нужен ровный луг, трубе — дом
## героя, телескопу — обсерватория, секретику — домик, котёнку — крыша, на которую он сядет: в
## редком мире Мурграда нет.
static func possible(key: String) -> bool:
	match key:
		"kitten":
			for owner in Village.KITTENS.keys():
				if Game.kitten_spot(int(owner)).is_finite():
					return true
			return false
		"mur":
			return _mur_lives()
		"roof":
			var home: VillageHouse = World.house_of(-1)
			return home != null and home.chimney_top() < INF
		"scope":
			return World.house_of(Village.STARGAZER) != null
		"secret":
			return not World.village_houses.is_empty()
	return true


## Живёт ли в этом мире Большой Мур (в редком мире ему не находится ровного луга).
static func _mur_lives() -> bool:
	if _mur_seed != World.world_seed:
		_mur_seed = World.world_seed
		_mur_ok = Game.giant() != null or Game.giant_home().is_finite()
	return _mur_ok


## Сколько сделано по заданию t (не больше, чем нужно).
static func have(t: Dictionary) -> int:
	var got: int = Game.daily_have
	match String(t.get("key", "")):
		"night":
			got = Game.nights_survived
		"ore":
			got = Game.stats_ore
		"shades":
			got = Game.stats_kills
	return clampi(got, 0, int(t.get("need", 1)))


static func done() -> bool:
	return Game.daily_done and not task().is_empty()


## Задание этого мира — key, и оно ещё не выполнено: событие, которое нужно заданию, должно
## случиться (котёнок на крыше — Game._tick_kitten).
static func wants(key: String) -> bool:
	if Game.daily_done:
		return false
	return String(task().get("key", "")) == key


## В мире случилось то, что считают заданием дня: житель принял задание ("quest"), посажено
## семечко ("seeds"), Большого Мура погладили ("mur"), котик встал на трубу своего дома
## ("roof"), заглянул в телескоп Звездочёта ("scope") или в тайник домика ("secret"), донёс
## котёнка с крыши домой ("kitten"). В счёт идёт, только если задание этого мира — как раз оно.
static func note(key: String, n: int = 1) -> void:
	if Game.daily_done or not Net.is_authority():
		return
	var t: Dictionary = task()
	if t.is_empty() or String(t["key"]) != key:
		return
	Game.daily_have += maxi(0, n)
	check()


## Кадр игры (Game._process): раз в POLL секунд сверить счёт.
static func tick(delta: float) -> void:
	_poll_t += delta
	if _poll_t < POLL:
		return
	_poll_t = 0.0
	check()


## Сверить счёт: набралось — задание выполнено.
static func check() -> void:
	if Game.daily_done:
		return
	var t: Dictionary = task()
	if t.is_empty():
		return
	if String(t["key"]) == "deep":
		Game.daily_have = maxi(Game.daily_have, depth_now())
	if have(t) >= int(t["need"]):
		_complete(t)


## На сколько клеток герой сейчас ниже поверхности над ним (0 — на земле и выше).
static func depth_now() -> int:
	var hero = Game.local_player
	if hero == null or not is_instance_valid(hero) or bool(hero.get("dead")) or World.surface.size() != World.W:
		return 0
	if hero.has_method("indoors") and hero.indoors():
		return 0   # в гостях: комната дома лежит в стороне от мира
	var c: Vector2i = World.world_to_cell((hero as Node2D).global_position)
	return maxi(0, c.y - int(World.surface[clampi(c.x, 0, World.W - 1)]))


static func _complete(t: Dictionary) -> void:
	Game.daily_done = true
	Game.notify(Tr.f("Задание дня выполнено: {task}! Расскажи друзьям — у них сегодня такой же мир.",
			{"task": DailyWorld.task_text(t)}), COLOR)
	var hero = Game.local_player
	if hero == null or not is_instance_valid(hero):
		return
	var at: Vector2 = (hero as Node2D).global_position
	if UI.fireworks != null and is_instance_valid(UI.fireworks):
		UI.fireworks.burst(at + Vector2(0.0, -64.0), number())
	Sfx.play_at("firework_whoosh", at, -6.0, 1.2)


## Задание словами со счётом: «погладь Мура» или «посади три семечка — 1 из 3». Счёт пишут,
## когда нужно больше одного.
static func progress_text(t: Dictionary) -> String:
	var text: String = DailyWorld.task_text(t)
	var need: int = int(t.get("need", 1))
	if need <= 1:
		return text
	return Tr.f("{task} — {have} из {need}", {"task": text, "have": have(t), "need": need})


## Строка о задании: для начала мира, для загрузки и для журнала. "" — задания нет.
static func line() -> String:
	var t: Dictionary = task()
	if t.is_empty():
		return ""
	if Game.daily_done:
		return Tr.f("Задание дня выполнено: {task}.", {"task": DailyWorld.task_text(t)})
	return Tr.f("Задание дня: {task}.", {"task": progress_text(t)})


## Сказать о задании герою (начало мира дня, загрузка): строкой ленты.
static func announce() -> void:
	var text: String = line()
	if text != "":
		Game.notify(text, COLOR)

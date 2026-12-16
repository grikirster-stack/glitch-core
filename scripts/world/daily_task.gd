class_name DailyTask
extends RefCounted
## Задание дня (docs/adr/0023-daily-world.md, § 7 и § 8): одна цель на мир дня, одна на всех —
## «а ты сегодня погладил Мура?». Какое задание у какого дня — DailyWorld.TASKS; здесь —
## счёт и отметка.
##
##   * Задание есть только у мира дня, начатого кнопкой «Мир дня»: одиночная игра в его слоте
##     и сетевая игра, которую хост начал кнопкой «Мир дня» в форме «Создать игру» или поднял
##     из сохранения мира с заданием (§ 8). В главе, в мастерской, на выделенном сервере и в
##     мире, набранном по номеру руками, задания нет.
##   * Считается тем, что игра и так считает (ночи, руда, рассеянные тени), глубиной героя или
##     событием: житель принял задание, посажено семечко, Большого Мура погладили, котик
##     встал на трубу своего дома, заглянул в телескоп или в тайник домика (note).
##   * Выполнил — строка и салют над котиком; отметка лежит в сохранении мира (Game.daily_done)
##     и видна в меню под кнопкой «Мир дня».
##   * Наград нет: ни рыбок, ни предметов. Серий и отсчётов тоже нет (ADR-016, ADR-023 § 2).
##
## Считает тот, кто считает мир: в одиночной — сам игрок, по сети — хост. По сети задание
## общее (§ 8): одно на всех, и в счёт идёт, кто бы из игроков его ни делал. Что случается у
## клиента (труба своего дома, телескоп, тайник домика — уступы и домики у каждого свои), он
## говорит хосту командой InvOp.DAILY; номер задания, счёт и «выполнено» приходят всем в
## пакете GLOBAL (net_bits, net_apply).

const COLOR: Color = Color(1.0, 0.9, 0.55)
## Как часто проверять счёт, с.
const POLL: float = 1.0
## Задания, которые случаются у клиента, а не у хоста: о них клиент говорит хосту (InvOp.DAILY).
const CLIENT_KEYS: Array = ["roof", "scope", "secret"]
## Поле daily пакета GLOBAL (u16): номер задания в DailyWorld.TASKS + 1 (0 — задания нет) —
## младшие 5 бит, бит «выполнено», счёт — с 6-го бита.
const NET_TASK_MASK: int = 0x1F
const NET_DONE_BIT: int = 0x20
const NET_HAVE_SHIFT: int = 6
const NET_HAVE_MAX: int = 0x3FF
## Хост: герой клиента на трубе — его ступни не дальше стольких px от верха трубы (позиция из
## сети отстаёт на пакет-другой).
const NET_ROOF_REACH: float = 12.0

static var _poll_t: float = 0.0
## Для какого мира уже выяснено, живёт ли в нём Большой Мур, и что вышло.
static var _mur_seed: int = -1
static var _mur_ok: bool = true
## Клиент: номер задания в DailyWorld.TASKS из пакета GLOBAL хоста; −1 — задания нет или пакета
## ещё не было.
static var _net_task: int = -1
## Клиент: сколько раз он сказал хосту о задании (сценарии).
static var net_notes: int = 0


## Номер мира дня, в который сейчас играют, или 0 — задания нет: это глава, мастерская, свой
## мир сервера, мир, начатый не кнопкой «Мир дня» (не в её слоте), или сетевая игра не на мире
## дня (_net_number).
static func number() -> int:
	if WorldPack.active() or Game.in_mission() or Game.creative or Game.handmade:
		return 0
	var n: int = Game.voyage.home_seed if Game.voyage != null else World.world_seed
	if Net.is_online():
		return _net_number(n)
	var date: Dictionary = DailyWorld.date_of(n)
	if date.is_empty() or Save.title != DailyWorld.title(date):
		return 0
	return n


## Номер мира дня n в сетевой игре (§ 8) или 0. Хост: мир начат кнопкой «Мир дня» в форме
## «Создать игру» (Net.session["daily"]) или поднят из сохранения, где у мира уже есть задание
## (Game.daily_key); у выделенного сервера задания нет. Клиент: хост прислал задание в пакете
## GLOBAL.
static func _net_number(n: int) -> int:
	if Net.is_host():
		if Net.dedicated:
			return 0
		return n if int(Net.session.get("daily", 0)) == n or Game.daily_key != "" else 0
	return maxi(1, n) if _net_task >= 0 else 0


## Этот процесс — клиент сетевой игры: задание у него по пакету хоста, считает хост.
static func _client() -> bool:
	return Net.is_online() and not Net.is_authority()


## Задание этого мира: {key, need, text} или {} — задания нет. Какое задание досталось миру,
## запоминает сохранение (Game.daily_key): список заданий может вырасти, а начатый мир своё
## задание не меняет. У клиента — то, что прислал хост.
static func task() -> Dictionary:
	if _client():
		if _net_task < 0 or _net_task >= DailyWorld.TASKS.size() or number() <= 0:
			return {}
		return DailyWorld.TASKS[_net_task]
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
		"errand":
			return CityBoard.active()   # поручения бывают у ратуши Города (ADR-028)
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
	if _client():   # у клиента счёт — тот, что прислал хост: ночи, руду и тени считает он
		return clampi(got, 0, int(t.get("need", 1)))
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
## котёнка с крыши домой ("kitten"), сдал поручение города у стола с печатью ("errand"). В счёт
## идёт, только если задание этого мира — как раз оно.
## У клиента счёта нет: о том, что случилось у него, он говорит хосту (_tell_host).
static func note(key: String, n: int = 1) -> void:
	if Game.daily_done:
		return
	if _client():
		_tell_host(key)
		return
	if not Net.is_authority():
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
	if Game.daily_done or _client():
		return
	var t: Dictionary = task()
	if t.is_empty():
		return
	if String(t["key"]) == "deep":
		Game.daily_have = maxi(Game.daily_have, depth_now())
	if have(t) >= int(t["need"]):
		_complete(t)


## На сколько клеток самый глубокий из героев сейчас ниже поверхности над ним (0 — все на
## земле и выше). По сети — все герои сессии: задание общее (§ 8).
static func depth_now() -> int:
	if World.surface.size() != World.W:
		return 0
	var heroes: Array = Game.players.duplicate()
	if Game.local_player != null and not heroes.has(Game.local_player):
		heroes.append(Game.local_player)
	var best: int = 0
	for hero in heroes:
		best = maxi(best, _depth_of(hero))
	return best


## На сколько клеток герой ниже поверхности над ним (0 — на земле и выше, в гостях, нет его).
static func _depth_of(hero) -> int:
	if hero == null or not is_instance_valid(hero) or bool(hero.get("dead")) or bool(hero.get("server_ghost")):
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


# ------------------------------------------------------------------ СЕТЬ (§ 8)

## Номер задания key в DailyWorld.TASKS (−1 — нет такого).
static func index_of(key: String) -> int:
	for i in DailyWorld.TASKS.size():
		if String(DailyWorld.TASKS[i]["key"]) == key:
			return i
	return -1


## Хост: поле daily пакета GLOBAL — номер задания + 1 (0 — задания нет), «выполнено» и счёт.
static func net_bits() -> int:
	var t: Dictionary = task()
	if t.is_empty():
		return 0
	var i: int = index_of(String(t["key"]))
	if i < 0 or i + 1 > NET_TASK_MASK:
		return 0
	return (i + 1) | (NET_DONE_BIT if Game.daily_done else 0) | (mini(have(t), NET_HAVE_MAX) << NET_HAVE_SHIFT)


## Клиент: поле daily пакета GLOBAL хоста. Первый пакет с заданием — приветствие мира дня и
## строка о задании, как у хоста в начале мира; задание выполнено при клиенте — строка и салют
## у него тоже.
static func net_apply(bits: int) -> void:
	if not _client():
		return
	var i: int = (bits & NET_TASK_MASK) - 1
	if i < 0 or i >= DailyWorld.TASKS.size():
		_net_task = -1
		return
	var t: Dictionary = DailyWorld.TASKS[i]
	# Впервые — это задание: после рейса котолёта мир строится заново, но задание то же
	# (Voyage._restore_global) — второй раз о нём не говорим.
	var first: bool = _net_task != i and Game.daily_key != String(t["key"])
	var was_done: bool = Game.daily_done
	var done: bool = (bits & NET_DONE_BIT) != 0
	_net_task = i
	Game.daily_key = String(t["key"])
	Game.daily_have = (bits >> NET_HAVE_SHIFT) & NET_HAVE_MAX
	if first:
		Game.daily_done = done
		_net_greet()
		return
	if done and not was_done:
		_complete(t)
	Game.daily_done = done


## Клиент: строки о мире дня, когда хост впервые прислал задание.
static func _net_greet() -> void:
	var n: int = Game.voyage.home_seed if Game.voyage != null else World.world_seed
	if not DailyWorld.date_of(n).is_empty():
		Game.notify(DailyWorld.greeting(n), COLOR)
	announce()


## Клиент: в его мире случилось то, что считают заданием дня, — сказать хосту (InvOp.DAILY):
## счёт общий и лежит у хоста. Только задания из CLIENT_KEYS — остальное хост видит сам.
static func _tell_host(key: String) -> void:
	var t: Dictionary = task()
	if t.is_empty() or String(t["key"]) != key or not CLIENT_KEYS.has(key):
		return
	net_notes += 1
	InvOps.send(NetCodec.InvOp.DAILY, {"task": _net_task})


## Хост: герой клиента p сказал, что у него случилось задание номер i (InvOp.DAILY). Засчитано,
## если это задание этого мира, оно ещё не выполнено, бывает у клиента и герой там, где оно
## бывает (_spot_ok). Итог: {ok, text} — строку о задании каждый пишет сам.
static func net_note(p, i: int) -> Dictionary:
	var t: Dictionary = task()
	if t.is_empty() or Game.daily_done or index_of(String(t["key"])) != i:
		return {"ok": false, "text": ""}
	var key: String = String(t["key"])
	if not CLIENT_KEYS.has(key) or not _spot_ok(p, key):
		return {"ok": false, "text": ""}
	note(key)
	return {"ok": true, "text": ""}


## Хост: герой p там, где бывает задание key: на трубе дома героя, в обсерватории Звездочёта,
## в гостях в домике. Позиция и «в гостях» — из пакетов ввода героя.
static func _spot_ok(p, key: String) -> bool:
	if p == null or not is_instance_valid(p):
		return false
	match key:
		"roof":
			var home: VillageHouse = World.house_of(-1)
			if home == null or home.chimney.is_empty() or home.chimney_top() == INF:
				return false
			var x0: float = home.floor_left.x + float(home.chimney["x"]) - 3.0
			var x1: float = x0 + float(home.chimney["w"]) + 6.0
			var feet: Vector2 = (p as Node2D).global_position + Vector2(0.0, float((p.body as Vector2).y) * 0.5)
			return feet.x >= x0 - NET_ROOF_REACH and feet.x <= x1 + NET_ROOF_REACH \
					and absf(feet.y - home.chimney_top()) <= NET_ROOF_REACH
		"scope":
			var obs: VillageHouse = World.house_of(Village.STARGAZER)
			return obs != null and p.guest_house() == obs
		"secret":
			return p.guest_house() is VillageHouse
	return false


## Новый мир или новая сессия: задания хоста клиент ещё не знает.
static func reset_net() -> void:
	_net_task = -1
	net_notes = 0

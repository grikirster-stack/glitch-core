class_name Save
extends RefCounted
## Сохранение и загрузка забега (ADR-001 § 5.3, PR-N, #37). F5 — сохранить,
## F9 — загрузить (UI). Один слот по умолчанию: user://save_1.sav. Из меню — «Загрузить»
## (list_saves, #132) и «Продолжить» (latest_single, #119). Пауза в забеге (PauseMenu,
## #119): «Сохранить» и «Сохранить и выйти в меню» пишут в тот же слот, что F5.
## Чужую игру запись не стирает (#749): новая игра уводит прежнюю из своего слота в
## названный (keep_previous). Прошлое мира — рассветы и «как было при входе» — хранит
## SaveHistory: к записи можно вернуться из меню «Загрузить» → «Автосохранения».
##
## Что пишется — по одному словарю на систему, каждая сериализует себя сама:
##   world    — World.save_state(): тайлы, вода (уровни и очередь), туман войны,
##              прочитанные терминалы, вентиляции, таблички руин, шлюзы и решётки
##              с HP (#31), состояние небесного тайника (#60);
##   machines — MachineBase.save_state() каждой постройки (общий механизм: база
##              пишет тип, клетку, hp, прогресс, готовое; наследник дописывает
##              своё через super). Сундуки тайников руин — такие же машины;
##   items    — предметы на земле, мешок после смерти — тоже предмет (bag);
##   player   — Player.save_state(): позиция, hp, инвентарь и хотбар, кулдауны;
##   game, tech, threat — Game/Tech/Threat.save_state().
## Фантомы поштучно не пишутся — см. Threat.save_state(): живые возвращаются в
## очередь ночи и выйдут из вентиляций заново.
##
## Файл: «GCSV», версия формата (u32), размер несжатых данных (u32), дальше
## var_to_bytes(словарь), сжатый ZSTD. Объекты в словарь не попадают:
## bytes_to_var их и не декодирует — чужой файл не выполнит код.
##
## Загрузка того же сида не пересоздаёт мир: тайлы кладутся поверх, постройки
## и предметы ставятся заново. Другой сид — сначала World.generate(сид).
## Неизвестные поля игнорируются: новая машина грузится хотя бы с базовыми
## полями, файл старой версии — с тем, что в нём есть. Фабрика снята (#170):
## старые предметы превращаются в слитки до раскладки, снятые машины — в
## предметы сундука лагеря.

## Версия формата. Поднимать, когда старый файл уже нельзя прочитать как есть.
## 2 — сетевая игра (ADR-002 § 4.9, MP-I #94): у хоста ещё session и players по uid;
## раздел player остался, поэтому версия 1 читается как раньше (одиночная).
## Фабрика снята внутри версии 2 (#170): конверсия по предметам и типам машин,
## номер тогда не поднимали — иначе сломалась бы проверка «версия 2».
## 3 — обшивка (#312): x и y по u16. В версии 2 они были по байту, мир 640×180
## это режет (300 → 44). Старый файл читаем старым шагом, новый из тех байтов — нет.
const VERSION: int = 3
const MAGIC: String = "GCSV"
const HEADER_SIZE: int = 12

## Основной слот: сюда пишет игра без названия (F5, «Сохранить и выйти в меню»).
const DEFAULT_SLOT: String = "1"
## В мир, записанный до появления Мурграда, деревня приходит при загрузке (_fit_village).
const NOTE_VILLAGE_CAME: String = "В этот мир пришёл Мурград — деревня котиков. Ищи её по табличкам «Мурград →»."   # i18n: таблица — переводит Game.notify
## Слот клавиш F5/F9. Сценарии и тесты подменяют его, чтобы не трогать сохранение игрока.
static var slot: String = DEFAULT_SLOT
## Название текущей игры ("" — без названия): пишется в файл и читается из него.
## «Сохранить как…» (save_as) кладёт игру в свой слот — см. раздел «Названия и обмен».
static var title: String = ""
## Слот, в который эта игра ещё не писала ("" — пишем в свой): там может лежать другая
## игра. Первая запись сначала уводит её в названный слот (_claim), а не стирает.
static var _unclaimed: String = ""
## Название мира, который keep_previous только что увёл из-под новой игры ("" — не
## уводил). Читает и гасит UI: игроку говорят, где теперь его прежний мир.
static var kept_title: String = ""
## Сколько раз игра записана за этот запуск (любой слот). По счёту видно, сохраняли ли
## игру с какого-то момента: проба карты из мастерской, которую ни разу не записали,
## уходит без следа (Creative.back_to_editor).
static var writes: int = 0
## Замеры последней операции (для PR, тестов и HUD).
static var last_save_ms: float = 0.0
static var last_load_ms: float = 0.0
static var last_size: int = 0          ## байт в файле
static var last_raw_size: int = 0      ## байт до сжатия
static var last_error: String = ""
## Сколько героев последняя сетевая загрузка не взяла из файла: они ничего не сделали
## (NetCoop.untouched).
static var last_idle_dropped: int = 0
## Игра запущена с файлом мира (флаг --world=): он главнее копии, которая лежит в сохранении.
## Так в живой мир дописывают соседа, порт или новые фразы — правкой файла и перезапуском.
## Ставит main.gd; без флага (меню «Загрузить», мастерская) мир идёт по копии из сохранения.
static var file_pack_wins: bool = false
## Что решила последняя загрузка про файл мира: "" — файл и копия совпали (или флага нет),
## "file" — мир пошёл по файлу, иначе — почему файл не подошёл (мир идёт по копии).
static var pack_note: String = ""


## Файл слота. В тестовом прогоне (TestEnv, #132) — с суффиксом процесса:
## save_<слот>~t<pid>.sav — параллельные прогоны не делят файлы, сохранения игрока
## тесты не трогают.
static func path_for(s: String) -> String:
	return "user://save_%s%s.sav" % [s, TestEnv.suffix()]


static func exists(s: String = slot) -> bool:
	return FileAccess.file_exists(path_for(s))


## Почему сейчас нельзя сохраниться (пустая строка — можно). Причина — русский ключ: её
## сравнивают и пишут в журнал; на языке игрока её показывает тот, кто показывает (tr).
static func save_blocker() -> String:
	if Net.is_client():   # СЕТЬ (ADR-002 § 4.9): сохраняет только хост
		return NET_HOST_SAVES
	if Game.first_flight(): return "путевой журнал автоматически сохраняет этапы рейса"   # i18n: таблица
	if Game.in_mission():
		return MISSION_NO_SAVE
	var p = Game.player
	if p == null or not is_instance_valid(p):
		return "нет игрока"   # i18n: таблица
	if Game.state != Game.State.PLAYING:
		return "забег окончен"   # i18n: таблица
	if bool(p.get("dead")):
		return "котик отдыхает"   # i18n: таблица
	return ""


# ------------------------------------------------------------------ СБОРКА

## Всё состояние забега одним словарем (только простые типы).
static func gather() -> Dictionary:
	Blast.finish()   # взрыв на полпути в файл не пишем
	var machines: Array = []
	for c in World.machines.keys():
		var m = World.machines[c]
		if is_instance_valid(m) and not m.is_queued_for_deletion() and m.has_method("save_state"):
			var rec: Dictionary = m.save_state()
			var mark: Variant = BirdSplash.saved_at(m)
			if mark != null:
				rec["bird_splash"] = mark
			var glow: Dictionary = m.light_memory()
			if not glow.is_empty():
				rec["beam_memory"] = glow
			machines.append(rec)
	var d: Dictionary = {
		"version": VERSION,
		"seed": World.world_seed,
		"biome": World.biome,   # котолёт: мир какого биома (docs/rocket.md)
		"world_pack": WorldPack.text,   # свой мир сервера (docs/world-packs.md): "" — обычный
		"world": World.save_state(),
		"machines": machines,
		"items": _items_state(),
		"game": Game.save_state(),
		"tech": Tech.save_state(),
		"threat": Threat.save_state(),
	}
	if title != "":
		d["title"] = title
	if Game.voyage != null:
		d["voyage"] = Game.voyage.save_state()
	var p = Game.player
	if p != null and is_instance_valid(p):
		d["player"] = p.save_state()
	_net_gather(d)   # СЕТЬ (ADR-002 § 4.9): у хоста — session и players по uid
	return d


## Предметы на земле (и мешок после смерти) в порядке узлов сцены.
static func _items_state() -> Array:
	var out: Array = []
	for e in _item_nodes():
		var rec: Dictionary = {
			"id": e.item_id, "count": e.count, "pos": e.rest_pos(), "vel": e.vel,
			# Воткнувшаяся звёздочка (ItemEntity.pinned) в файле — обычный предмет: после
			# загрузки она упадёт на землю, а не повиснет у стены.
			"grounded": e.grounded and not e.pinned, "age": e.age, "despawn": e.despawn,
			"pickup_delay": e.pickup_delay, "bag": e.bag.duplicate(true),
		}
		var mark: Variant = BirdSplash.saved_at(e)
		if mark != null:
			rec["bird_splash"] = mark
		if e.dna != 0:   # семечко помнит дерево (ADR-019 § 4.6)
			rec["dna"] = e.dna
		if e.bag_owner != 0:   # мешок погибшего в сети — чей (MP-I, #94)
			rec["bag_owner"] = e.bag_owner
		if e.dropped_by != 0:   # выброшена и ждёт, пока бросивший отойдёт (#948)
			rec["dropped"] = true
		if e.kept_for != 0:   # ждёт хозяина, которого нет в мире сервера (#969)
			rec["kept_for"] = e.kept_for
		out.append(rec)
	# Мячик (ToyBall, ADR-022) в файле — предмет, который лежит там же и ждёт без срока:
	# загрузил мир — подобрал и бросил снова.
	for ball in _ball_nodes():
		var rec: Dictionary = {"id": (ball as ToyBall).item_id(), "count": 1, "pos": (ball as Node2D).global_position, "vel": Vector2.ZERO,
				"grounded": false, "age": 0.0, "despawn": false, "pickup_delay": 0.0, "bag": []}
		var mark: Variant = BirdSplash.saved_at(ball)
		if mark != null:
			rec["bird_splash"] = mark
		out.append(rec)
	return out


## Мячики мира, которых считает этот процесс (не марионетки сети).
static func _ball_nodes() -> Array:
	var out: Array = []
	for n in World.get_tree().get_nodes_in_group(ToyBall.GROUP):
		if is_instance_valid(n) and not n.is_queued_for_deletion() and not bool(n.get("net_puppet")):
			out.append(n)
	return out


static func _item_nodes() -> Array:
	var out: Array = []
	var tree: SceneTree = World.get_tree()
	var hosts: Array = [World]
	if tree.current_scene != null and tree.current_scene != World:
		hosts.push_front(tree.current_scene)
	for h in hosts:
		for c in h.get_children():
			if c is ItemEntity and not c.is_queued_for_deletion():
				out.append(c)
	return out


# ------------------------------------------------------------------ ПРИМЕНЕНИЕ

## Положить состояние в мир. false — файл не подходит (last_error — почему).
static func apply(d: Dictionary) -> bool:
	if int(d.get("version", 0)) > VERSION or int(d.get("version", 0)) <= 0:
		last_error = Tr.s("версия файла %d, игра знает до %d") % [int(d.get("version", 0)), VERSION]
		return false
	# Сетку проверяем до того, как что-то снести: битый файл не ломает текущий забег.
	var wd = d.get("world", {})
	var n: int = World.W * World.H
	if not (wd is Dictionary) or int(wd.get("w", 0)) != World.W or int(wd.get("h", 0)) != World.H \
			or _bytes_len(wd.get("tiles")) != n or _bytes_len(wd.get("fluid")) != n \
			or _bytes_len(wd.get("explored")) != n:
		last_error = "сетка мира в файле повреждена"   # i18n: таблица
		return false
	var flags: Variant = d.get("game", {})
	if Net.is_online() and flags is Dictionary and bool(flags.get("offline_friend_map", false)):
		last_error = Tr.s("Эта копия доступна только в одиночной игре.")
		return false
	var sd: int = int(d.get("seed", World.world_seed))
	# Биом мира (котолёт): старый файл — Мурград.
	var bio: String = String(d.get("biome", Biomes.MEADOW))
	# Свой мир сервера: файл мира из сохранения (старый сейв — обычный мир).
	var pack_src: String = String(d.get("world_pack", ""))
	pack_note = ""
	if file_pack_wins and WorldPack.text != "" and pack_src != WorldPack.text:
		# Сервер запущен с --world=, а в сохранении — прежняя копия файла (или мир строили
		# вовсе без файла). Мир остаётся тем же, если край, рельеф и свои блоки не тронуты:
		# тогда дальше он идёт по файлу — с соседом, портом и текстами из него.
		var why: String = WorldPack.upgrade_blocker(pack_src, WorldPack.text)
		if why == "":
			pack_note = "file"
			print("МИР: файл мира новее копии в сохранении — мир идёт по файлу")
			pack_src = WorldPack.text
		else:
			pack_note = why
			print("МИР: файл мира этому сохранению не подходит (%s) — мир идёт по копии из сохранения" % why)
	var pack_changed: bool = pack_src != WorldPack.text
	if pack_changed:
		var perr: String = WorldPack.apply_text(pack_src)
		if perr != "":
			last_error = Tr.s("файл мира в сохранении: %s") % perr
			return false
	# Окна — до инвентаря: предмет «в руке» панели вернётся в старый инвентарь,
	# а не добавится к загруженному.
	close_windows()
	_clear_world_nodes()
	# Машины снесены: их лучи больше не светят. Новые зажгутся после постановки.
	if World.beams != null:
		World.beams.clear()
		World._apply_beam_lights()
	# Другой мир — сначала тот же мир по сиду (терминалы, руины, таблички, лор). Деревня — там,
	# где она стояла, когда мир писали: дома, жителей и таблички ставит генератор, а клетки
	# мира придут из файла.
	var vm: int = int((wd as Dictionary).get("village_mode", -1))
	# Город котиков прежней раскладки (домики одной линией в стороне от площадки): дома ставит
	# генератор уже кварталами, а клетки мира придут из файла — город достраивается в нём.
	var city_saved: int = int((wd as Dictionary).get("city", 1)) if bio == Biomes.CITY else World.CITY_LAYOUT
	var city_old: bool = city_saved < World.CITY_LAYOUT
	if sd != World.world_seed or bio != World.biome or World.tiles.size() != World.W * World.H or pack_changed \
			or (vm >= 0 and vm != World.village_mode) or city_old:
		World.biome = bio
		_generate(sd, vm)
	var stamp: Dictionary = {}
	if vm < 0:
		stamp = _fit_village(sd, (wd as Dictionary).get("tiles"))
	# Клетки города — у генератора, пока поверх не лёг мир из файла. Улицы достраиваются
	# только в файле, записанном до кварталов: в нынешнем городе игрок копает сам.
	var city_stamp: Dictionary = World.city_cells() if city_saved < World.CITY_STREETS else {}
	var wd_load: Dictionary = d.get("world", {})
	if wd_load is Dictionary:
		# 0 — байт на координату (версии 1–2). Иначе новый шаг зачитает
		# младший байт x как клетку и положит обшивку не туда.
		wd_load["sheath_wide"] = 1 if int(d.get("version", 0)) >= 3 else 0
	if not World.load_state(wd_load):
		last_error = "сетка мира в файле повреждена"   # i18n: таблица
		return false
	var refund: Array = []
	_place_machines(d.get("machines", []), refund)
	# Обломок в небе при записи висел не там, где его вешает нынешний генератор (город вырос —
	# тайник теперь за городом): силуэт над пустым местом не нужен.
	World.drop_lost_sky_cache()
	# Хранитель мира: файл записан до того, как в файл мира дописали устав, — пост встаёт
	# сейчас; пост из файла — на месте, мир знает его клетку.
	World.ensure_keeper()
	# Порт котолётов — так же: по доске порта из файла или поставить сейчас.
	World.ensure_port()
	var grown: String = ""
	if vm < 0:
		# Файл старой версии: что ставит генератор — на своё место в этом мире.
		if not stamp.is_empty() and World.stamp_cells(stamp["idx"], stamp["val"], stamp["grass"]) > 0:
			grown = NOTE_VILLAGE_CAME
		World.refit_ruin_signs()
		World.refit_village_signs()
	# Город котиков прежней раскладки: улицы кварталов — поверх мира из файла. Постройки
	# игрока остаются, где стояли.
	var city_note: bool = not city_stamp.is_empty() \
			and World.stamp_cells(city_stamp["idx"], city_stamp["val"], city_stamp["grass"], true) > 0
	# Фонари прежних домиков: столбиков под ними больше нет — в воздухе им не висеть (#1044).
	if not city_stamp.is_empty():
		World.drop_stray_city_lanterns()
	# Канатка над крышами — в мир города, записанный до неё: линия встаёт, если место свободно.
	var cable_note: bool = city_old and World.ensure_city_cable()
	# Файл записан до дороги в спрятанный Мурград: сакуры и лианы поставил генератор, а
	# колодец в пещеру пробиваем в мире из файла (клетки построек игрока не трогаем).
	if int((wd as Dictionary).get("village_way", 0)) < World.VILLAGE_WAY:
		World.refit_village_way()
	# Файл записан до проходов под горнолыжным курортом: открываем их в мире из файла.
	if int((wd as Dictionary).get("ski_arches", 0)) < World.SKI_ARCHES:
		World.refit_ski_arches()
	# Шлюз и блоки — камень только если файл ещё из фабрики. Свежий сейв
	# без снятых машин клетки не трогает: повторная загрузка остаётся равной.
	if not refund.is_empty():
		_convert_world_tiles()
	_migrate_relay_tiles()
	_place_items(d.get("items", []))
	var p = Game.player
	if p != null and is_instance_valid(p) and d.has("player"):
		p.load_state(d["player"])
		_convert_player(p)
	_net_apply(d)   # СЕТЬ (ADR-002 § 4.9): у хоста — герои по uid, остальные ждут в Net.parked
	_convert_parked()
	Game.load_state(d.get("game", {}))
	Tech.load_state(d.get("tech", {}))
	Threat.load_state(d.get("threat", {}))
	if Game.voyage != null:
		Game.voyage.load_state(d.get("voyage", {}))
	if Net.is_host():   # приветствие новым клиентам — с сидом и биомом этого мира
		Net.session["seed"] = World.world_seed
		Net.session["biome"] = World.biome
	_stash_refund(refund)
	for m in World.machines.values():
		if m.has_method("relight"):
			m.relight()
	# Луч (#164): горелки уже с топливом, карту и свет считаем в этом же кадре.
	if World.beams != null:
		World.beams.mark_dirty()
		World.beams.rebuild()
		World._apply_beam_lights()
		World.update_light_doors()
	# Экран смерти — прочь: после загрузки герой жив и в мире.
	var sc: Node = World.get_tree().current_scene
	if sc != null:
		var es = sc.get("end_screen")
		if es != null and is_instance_valid(es) and es.has_method("hide_end"):
			es.hide_end()
	if grown != "":
		Game.notify(grown, Color(0.75, 1.0, 0.7))
	if city_note:
		# Город котиков, записанный до кварталов у площадки, при загрузке отстроился заново.
		Game.notify("Город котиков вырос: кварталы стоят у самой площадки котолёта, а на ратуше идут часы.", Color(0.75, 1.0, 0.7))
	if cable_note:
		Game.notify("В городе построили канатку: гондола ходит над крышами от площади котолёта.", Color(0.75, 1.0, 0.7))
	last_error = ""
	return true


static func _bytes_len(v) -> int:
	return v.size() if v is PackedByteArray else -1


## Мир по сиду с деревней в месте mode (World.V_*; −1 — как решит генератор).
static func _generate(sd: int, mode: int) -> void:
	var force: int = World.village_force
	if mode >= 0:
		World.village_force = mode
	if World.tilemap:
		World.tilemap.clear()
	World.generate(sd)
	World.village_force = force
	_clear_world_nodes()   # сундуки тайников генерации — их заменят сундуки из файла


## Файл без записи о месте деревни (до декабря 2026): сверяем по клеткам мира из файла.
## Генератор теперь по сиду прячет Мурград в небе или в пещере, а в старом мире он на траве:
## дома, жители и таблички вставали в толщу породы (скриншот игрока, декабрь 2026). Не сходится
## — пробуем остальные места, начиная с травы.
##
## Не подошло ни одно — мир записан до появления Мурграда (29 ноября 2026): улицы в нём нет
## вовсе, и дома вставали в породу, в воздух или на бугры. Тогда деревня приходит в этот мир:
## встаёт там, где её ставит генератор, а её клетки (чем мир с деревней отличается от мира
## без неё) ложатся поверх мира из файла. Итог — эти клетки {idx, val, grass} или {}.
static func _fit_village(sd: int, tiles) -> Dictionary:
	if not (tiles is PackedByteArray) or World.village_fits(tiles):
		return {}
	var first: int = World.village_mode
	for mode in [World.V_SURFACE, World.V_DEEP, World.V_SKY]:
		if mode == first:
			continue
		_generate(sd, mode)
		if World.village_mode == mode and World.village_fits(tiles):
			return {}
	World.village_skip = true
	_generate(sd, -1)
	World.village_skip = false
	var bare: PackedByteArray = World.tiles.duplicate()
	_generate(sd, first)
	if World.village_cell.x < 0:
		return {}
	var idx: PackedInt32Array = PackedInt32Array()
	var val: PackedByteArray = PackedByteArray()
	for i in bare.size():
		if bare[i] != World.tiles[i]:
			idx.append(i)
			val.append(World.tiles[i])
	return {"idx": idx, "val": val, "grass": World.surface.duplicate()}


## Убрать постройки и предметы текущего мира. Из дерева — сразу, а не только
## queue_free: иначе старая лента в этом же кадре отдала бы предмет новой.
static func _clear_world_nodes() -> void:
	for m in World.machines.values():
		if is_instance_valid(m):
			if m.get_parent() != null:
				m.get_parent().remove_child(m)
			m.queue_free()
	World.machines.clear()
	Workers.forget_places()
	if "belts" in World:
		World.belts.clear()
	for c in World.ruin_caches:
		c["chest"] = null
	for e in _item_nodes():
		e.get_parent().remove_child(e)
		e.queue_free()
	for ball in _ball_nodes():
		ball.get_parent().remove_child(ball)
		ball.queue_free()


## Поставить постройки из файла. Неизвестный тип пропускается (файл новее игры).
## Снятая фабрика (#170) не ставится: её предмет копится в refund и потом
## ложится в сундук лагеря, чтобы ничего не пропало.
static func _place_machines(list: Array, refund: Array = []) -> void:
	var belts: int = 0
	for md in list:
		if not (md is Dictionary):
			continue
		var c: Vector2i = md.get("cell", Vector2i(-1, -1))
		var kind: String = String(md.get("kind", ""))
		if not World.in_bounds(c.x, c.y):
			continue
		if kind == "Belt":
			belts += 1
			continue
		var legacy: Array = machine_refund(kind)
		if not legacy.is_empty():
			for pair in legacy:
				refund.append(pair)
			continue
		# place_machine ставит только в воздух; под машиной мог оказаться другой
		# тайл (вода натекла в клетку постройки) — на время постановки воздух.
		var t: int = World.get_tile_v(c)
		if t != IDs.T.AIR:
			World.set_tile_raw(c.x, c.y, IDs.T.AIR)
		var placed: bool = MachineBase.place_machine(kind, c)
		if t != IDs.T.AIR:
			World.set_tile_raw(c.x, c.y, t)
		if not placed:
			push_warning("Save: постройка «%s» в %s не поставлена" % [kind, str(c)])
			continue
		World.machines[c].load_state(md)
		BirdSplash.restore(World.machines[c], md.get("bird_splash"))
		if md.get("beam_memory") is Dictionary:
			World.machines[c].recall_light(md["beam_memory"])
	# Лента: один слиток за две штуки на весь файл, не на каждую клетку.
	if belts > 0:
		refund.append([IDs.I.IRON_INGOT, (belts + 1) / 2])
	# Тайники руин — снова ссылки на свои сундуки.
	for rc in World.ruin_caches:
		var ch = World.machines.get(rc["cell"])
		rc["chest"] = ch if ch is Chest else null
	# Небесный тайник (#60) — тоже: и запись тайника, и обломок (выдача обрывка).
	if not World.sky_cache.is_empty():
		var sc = World.machines.get(World.sky_cache.get("cell", Vector2i(-1, -1)))
		var sky_chest = sc if sc is Chest else null
		World.sky_cache["chest"] = sky_chest
		var wreck = World.sky_cache.get("wreck")
		if wreck != null and is_instance_valid(wreck):
			wreck.chest = sky_chest


## Старое сохранение: тайл RELAY_CORE — это уже не ядро. На его месте встаёт
## постройка RainbowCore, дуги с нуля (вклад деталей старого релея не переносится).
static func _migrate_relay_tiles() -> void:
	var n: int = World.W * World.H
	if World.tiles.size() != n:
		return
	for i in n:
		if int(World.tiles[i]) != IDs.T.RELAY_CORE:
			continue
		var c: Vector2i = Vector2i(i % World.W, int(i / World.W))
		World.set_tile(c.x, c.y, IDs.T.AIR)
		if not World.machines.has(c):
			MachineBase.place_machine("RainbowCore", c)


static func _place_items(list: Array) -> void:
	for it in list:
		if not (it is Dictionary):
			continue
		var e: ItemEntity = ItemEntity.new()
		var conv: Array = convert_legacy(int(it.get("id", IDs.I.NONE)), int(it.get("count", 1)))
		e.item_id = int(conv[0][0])
		e.count = int(conv[0][1])
		for extra in range(1, conv.size()):
			var more: ItemEntity = ItemEntity.new()
			more.item_id = int(conv[extra][0])
			more.count = int(conv[extra][1])
			more.despawn = bool(it.get("despawn", true))
			more.global_position = it.get("pos", Vector2.ZERO) + Vector2(4.0 * extra, 0.0)
			World.add_world_node(more)
		e.despawn = bool(it.get("despawn", true))
		e.dna = Plant.seed_memory(e.item_id, int(it.get("dna", 0)))
		e.bag = _convert_stack_list(Array(it.get("bag", [])))
		e.bag_owner = int(it.get("bag_owner", 0))
		# Выброшенная вещь: кто бросил, файл не помнит — она ждёт, пока рядом не останется никого.
		# Иначе после загрузки всё выброшенное у ног летело обратно в рюкзак.
		if bool(it.get("dropped", false)):
			e.dropped_by = ItemEntity.DROPPED_ANY
		e.kept_for = maxi(0, int(it.get("kept_for", 0)))
		e.global_position = it.get("pos", Vector2.ZERO)
		World.add_world_node(e)
		# _ready() даёт случайный подброс — ставим сохранённое после него.
		e.vel = it.get("vel", Vector2.ZERO)
		e.age = float(it.get("age", 0.0))
		e.pickup_delay = float(it.get("pickup_delay", 0.0))
		e.grounded = bool(it.get("grounded", false))
		if e.grounded:
			e._land()   # лежащий предмет — снова в реестре слияния
		BirdSplash.restore(e, it.get("bird_splash"))
		e.queue_redraw()


## Закрыть инвентарь и журнал. Предмет «в руке» панели возвращается в инвентарь —
## поэтому перед сохранением (иначе он пропал бы из файла) и перед загрузкой.
static func close_windows() -> void:
	if UI.panel != null and UI.panel.visible:
		UI.panel.close()
	if UI.journal != null and UI.journal.visible:
		UI.journal.close()


# ------------------------------------------------------------------ СТАРЫЙ МИР (#170)

## Фабрика и питание сняты. Один старый предмет → несколько новых [[id, count]].
## Не-legacy возвращается как есть. Лента: 1 железный слиток за 2 штуки, вверх.
static func convert_legacy(id: int, count: int) -> Array:
	if count <= 0:
		return []
	if id == IDs.I.NONE:
		return [[id, count]]
	if not DB.item_legacy(id):
		return [[id, count]]
	var out: Array = []
	match id:
		IDs.I.COAL_GEN:
			_add_pairs(out, [[IDs.I.BURNER, 1], [IDs.I.SCRAP, 2]], count)
		IDs.I.SOLAR:
			_add_pairs(out, [[IDs.I.COLLECTOR, 1]], count)
		IDs.I.TURRET, IDs.I.FLOODLIGHT:
			_add_pairs(out, [[IDs.I.PHAROS, 1]], count)
		IDs.I.DRILL, IDs.I.DEEP_DRILL, IDs.I.ASSEMBLER, IDs.I.ANALYZER, IDs.I.INSERTER:
			_add_pairs(out, [[IDs.I.IRON_INGOT, 4]], count)
		IDs.I.BELT:
			_add_pairs(out, [[IDs.I.IRON_INGOT, 1]], (count + 1) / 2)
		IDs.I.SMELTER:
			_add_pairs(out, [[IDs.I.STONE, 6]], count)
		IDs.I.IRON_PLATE:
			_add_pairs(out, [[IDs.I.IRON_INGOT, 2]], count)
		IDs.I.COPPER_PLATE:
			_add_pairs(out, [[IDs.I.COPPER_INGOT, 2]], count)
		IDs.I.STEEL_PLATE:
			_add_pairs(out, [[IDs.I.IRON_INGOT, 2], [IDs.I.COAL, 1]], count)
		IDs.I.CIRCUIT:
			_add_pairs(out, [[IDs.I.COPPER_INGOT, 1], [IDs.I.CRYSTAL, 2]], count)
		IDs.I.POWER_CELL:
			_add_pairs(out, [[IDs.I.IRON_INGOT, 1], [IDs.I.CRYSTAL, 1]], count)
		IDs.I.RELAY_ANTENNA:
			# Как в задаче: 6 медных слитков + 4 стекла + 6 кристаллов.
			_add_pairs(out, [[IDs.I.COPPER_INGOT, 6], [IDs.I.GLASS, 4], [IDs.I.CRYSTAL, 6]], count)
		IDs.I.AIRLOCK:
			# 2 стальные пластины + 1 микросхема.
			_add_pairs(out, [[IDs.I.IRON_INGOT, 4], [IDs.I.COAL, 2],
					[IDs.I.COPPER_INGOT, 1], [IDs.I.CRYSTAL, 2]], count)
		IDs.I.COPPER_BLOCK:
			_add_pairs(out, [[IDs.I.COPPER_INGOT, 4]], count)
		IDs.I.IRON_BLOCK:
			_add_pairs(out, [[IDs.I.IRON_INGOT, 4]], count)
		IDs.I.CRYSTAL_BLOCK:
			_add_pairs(out, [[IDs.I.CRYSTAL, 3]], count)
		_:
			out.append([id, count])
	return out


static func _add_pairs(out: Array, pairs: Array, times: int) -> void:
	for pair in pairs:
		out.append([int(pair[0]), int(pair[1]) * times])


## Снятая машина в файле → предмет, который потом ляжет в сундук лагеря.
static func machine_refund(kind: String) -> Array:
	match kind:
		"CoalGen":
			return convert_legacy(IDs.I.COAL_GEN, 1)
		"Solar":
			return convert_legacy(IDs.I.SOLAR, 1)
		"Turret":
			return convert_legacy(IDs.I.TURRET, 1)
		"Floodlight":
			return convert_legacy(IDs.I.FLOODLIGHT, 1)
		"Drill":
			return convert_legacy(IDs.I.DRILL, 1)
		"DeepDrill":
			return convert_legacy(IDs.I.DEEP_DRILL, 1)
		"Assembler":
			return convert_legacy(IDs.I.ASSEMBLER, 1)
		"Analyzer":
			return convert_legacy(IDs.I.ANALYZER, 1)
		"Inserter":
			return convert_legacy(IDs.I.INSERTER, 1)
		"Smelter":
			return convert_legacy(IDs.I.SMELTER, 1)
		"Belt":
			return convert_legacy(IDs.I.BELT, 1)
		_:
			return []


## Шлюз и блоки в мире → камень. Предметы шлюза уже сняты с place.
static func _convert_world_tiles() -> void:
	var n: int = World.tiles.size()
	for i in n:
		var id: int = World.tiles[i]
		if id == IDs.T.AIRLOCK or id == IDs.T.AIRLOCK_OPEN \
				or id == IDs.T.COPPER_BLOCK or id == IDs.T.IRON_BLOCK \
				or id == IDs.T.CRYSTAL_BLOCK:
			var x: int = i % World.W
			var y: int = i / World.W
			World.set_tile(x, y, IDs.T.STONE)


static func _convert_player(p) -> void:
	if p == null or not is_instance_valid(p):
		return
	var inv = p.get("inv")
	if inv != null and inv.has_method("slots"):
		pass
	if inv != null:
		_convert_inventory(inv)
	var bag = p.get("bag")
	if bag is Array:
		p.bag = _convert_stack_list(bag)


static func _convert_inventory(inv) -> void:
	var slots = inv.slots
	var extra: Array = []
	for i in slots.size():
		var s = slots[i]
		if s == null or s.is_empty():
			continue
		# Свежий сейв не трогаем: иначе слоты сдвигаются на каждой загрузке.
		if not DB.item_legacy(int(s.id)):
			continue
		var conv: Array = convert_legacy(int(s.id), int(s.count))
		if conv.is_empty():
			s.id = IDs.I.NONE
			s.count = 0
			continue
		s.id = int(conv[0][0])
		s.count = int(conv[0][1])
		for k in range(1, conv.size()):
			extra.append(conv[k])
	for pair in extra:
		var left: int = inv.add(int(pair[0]), int(pair[1]))
		if left > 0 and Game.player != null:
			ItemEntity.drop(int(pair[0]), left, Game.player.global_position)


static func _convert_stack_list(list: Array) -> Array:
	var out: Array = []
	for e in list:
		if e is Array and e.size() >= 2:
			var conv: Array = convert_legacy(int(e[0]), int(e[1]))
			# Семечко с памятью (третье поле, #955) — не устаревший предмет: память остаётся.
			if e.size() > 2 and conv.size() == 1 and int(conv[0][0]) == int(e[0]):
				out.append([int(e[0]), int(conv[0][1]), int(e[2])])
				continue
			for pair in conv:
				out.append(pair)
		elif e is Dictionary:
			var d: Dictionary = e.duplicate()
			var conv: Array = convert_legacy(int(d.get("id", 0)), int(d.get("count", 0)))
			if not conv.is_empty():
				d["id"] = int(conv[0][0])
				d["count"] = int(conv[0][1])
				out.append(d)
				for k in range(1, conv.size()):
					var more: Dictionary = d.duplicate()
					more["id"] = int(conv[k][0])
					more["count"] = int(conv[k][1])
					out.append(more)
	return out


static func _convert_parked() -> void:
	if not Net.has_method("parked") and not ("parked" in Net):
		return
	var parked = Net.get("parked")
	if not (parked is Dictionary):
		return
	for uid in parked.keys():
		var rec = parked[uid]
		if rec is Dictionary and rec.get("inv") is Array:
			rec["inv"] = _convert_stack_list(rec["inv"])


## Предметы снятых машин — в первый сундук базы, иначе у капсулы на землю.
static func _stash_refund(refund: Array) -> void:
	if refund.is_empty():
		return
	var chest: Chest = _camp_chest()
	var drop_at: Vector2 = World.cell_to_world(World.beacon_cell) + Vector2(0.0, 20.0)
	for pair in refund:
		var id: int = int(pair[0])
		var n: int = int(pair[1])
		if n <= 0:
			continue
		if chest != null:
			var left: int = chest.receive_item(id, n)
			if left > 0:
				ItemEntity.drop(id, left, drop_at)
		else:
			ItemEntity.drop(id, n, drop_at)


static func _camp_chest() -> Chest:
	var best: Chest = null
	var best_d: int = 1 << 30
	var b: Vector2i = World.beacon_cell
	for c in World.machines.keys():
		var m = World.machines[c]
		if m is Chest:
			var d: int = absi(c.x - b.x) + absi(c.y - b.y)
			if d < best_d:
				best_d = d
				best = m
	return best


# ------------------------------------------------------------------ ФАЙЛ

## Словарь → байты файла (заголовок + сжатые данные).
static func encode(d: Dictionary) -> PackedByteArray:
	var raw: PackedByteArray = var_to_bytes(d)
	var packed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	var out: PackedByteArray = MAGIC.to_ascii_buffer()
	out.resize(HEADER_SIZE)
	out.encode_u32(4, VERSION)
	out.encode_u32(8, raw.size())
	out.append_array(packed)
	last_raw_size = raw.size()
	return out


## Байты файла → словарь ({} — файл не наш или повреждён, last_error — почему).
static func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < HEADER_SIZE or bytes.slice(0, 4).get_string_from_ascii() != MAGIC:
		last_error = "это не файл сохранения"   # i18n: таблица
		return {}
	var ver: int = bytes.decode_u32(4)
	if ver > VERSION:
		last_error = Tr.s("файл новее игры (версия %d)") % ver
		return {}
	var raw_size: int = bytes.decode_u32(8)
	var raw: PackedByteArray = bytes.slice(HEADER_SIZE).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		last_error = "файл повреждён"   # i18n: таблица
		return {}
	var v = bytes_to_var(raw)
	if not (v is Dictionary):
		last_error = "файл повреждён"   # i18n: таблица
		return {}
	return v


## Какой мир лежит в слоте s — не загружая его: {"seed": сид, "village_mode": где деревня
## (World.V_*; −1 — файл старше записи о ней)}. {} — слота нет или файл не читается. Хост,
## который сразу поднимет мир из этого слота, строит мир этого сида — и apply() не строит его
## второй раз (main._boot_save_world). Причину последней ошибки не трогает.
static func peek_world(s: String) -> Dictionary:
	var path: String = path_for(s)
	if not FileAccess.file_exists(path):
		return {}
	var err0: String = last_error
	var d: Dictionary = decode(FileAccess.get_file_as_bytes(path))
	last_error = err0
	if d.is_empty() or not d.has("seed"):
		return {}
	var wd = d.get("world", {})
	return {"seed": int(d["seed"]), "village_mode": int((wd as Dictionary).get("village_mode", -1)) if wd is Dictionary else -1}


## Сохранить забег в слот. Пишем во временный файл и подменяем: оборванная
## запись не портит прежнее сохранение.
static func save_game(s: String = slot) -> bool:
	return not write_game(s).is_empty()


## То же, что save_game, но итог — записанные байты (пусто — не вышло). Рассвет кладёт их же
## записью истории (SaveHistory.keep_dawn), не перечитывая файл: чтение только что
## записанного файла в Windows ждёт антивирус — это 70–90 мс на кадр рассвета вместо 5.
static func write_game(s: String = slot) -> PackedByteArray:
	var t0: int = Time.get_ticks_usec()
	close_windows()
	_claim(s)
	var bytes: PackedByteArray = encode(gather())
	if not _write_slot(s, bytes):
		return PackedByteArray()
	last_size = bytes.size()
	last_save_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	last_error = ""
	writes += 1
	return bytes


## Эта игра впервые пишет в слот s — свой основной или мир биома при нём, — а в основном
## лежит другая игра (новая игра после безымянной; сетевое сохранение, открытое в
## одиночной): прежний мир уходит в названный слот, а не стирается.
static func _claim(s: String) -> void:
	if _unclaimed == "" or (s != _unclaimed and not s.begins_with(_unclaimed + "@")):
		return
	var mine: String = _unclaimed
	_unclaimed = ""
	var kept: String = keep_previous(mine)
	if kept != "":
		# Игроку называют мир так, как он подписан в «Загрузить». У мира, который звался сам
		# (мир дня прошлого захода, enter_named), название лежит в файле и переехало с ним.
		kept_title = String(slot_info(kept)["title"])


## Байты — в файл слота: через временный файл и переименование.
static func _write_slot(s: String, bytes: PackedByteArray) -> bool:
	var path: String = path_for(s)
	var tmp: String = path + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		last_error = Tr.s("не открыть %s: %s") % [tmp, error_string(FileAccess.get_open_error())]
		return false
	f.store_buffer(bytes)
	f.close()
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		last_error = "нет доступа к user://"   # i18n: таблица
		return false
	# Прежний файл заранее не стираем: rename подменяет его сам (в Linux — одним шагом),
	# и обрыв питания между «стёр» и «переименовал» не оставляет сервер без сохранения.
	if dir.rename(tmp.get_file(), path.get_file()) != OK:
		last_error = Tr.s("не переименовать %s") % tmp
		return false
	return true


## Загрузить забег из слота. false — файла нет или он не подходит.
static func load_game(s: String = slot) -> bool:
	if Net.is_online() and not _net_loading:   # СЕТЬ (ADR-002 § 4.9): F9 в сети выключена
		last_error = NET_LOAD_IN_MENU
		return false
	var t0: int = Time.get_ticks_usec()
	var path: String = path_for(s)
	if not FileAccess.file_exists(path):
		last_error = "сохранения нет"   # i18n: таблица
		return false
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var d: Dictionary = decode(bytes)
	if d.is_empty() or not apply(d):
		return false
	title = clean_title(String(d.get("title", "")))
	if title == "":
		title = slot_title(s)   # мир, который увела новая игра: названия в файле ещё нет
	if s == _unclaimed:
		_unclaimed = ""   # в слоте — эта же игра: её и продолжаем писать
	last_load_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	return true


# ------------------------------------------------------------------ МИРЫ БИОМОВ (котолёт)
## Мир, из которого улетели, ждёт в слоте «<слот>@<биом>» (Voyage.park_slot). В списке
## «Загрузить» такие слоты не видны: это часть одной игры, а не отдельные забеги.

## Записать текущий мир в слот (без проверки save_blocker: котолёт пишет и в сети).
static func save_park(s: String) -> bool:
	return save_game(s)


## Прочитать мир биома из слота. {} — нет файла, битый или от другой игры (сид дома).
static func read_park(s: String, home_seed: int) -> Dictionary:
	if not FileAccess.file_exists(path_for(s)):
		return {}
	var d: Dictionary = decode(FileAccess.get_file_as_bytes(path_for(s)))
	if d.is_empty():
		return {}
	var v = d.get("voyage", {})
	if not (v is Dictionary) or int(v.get("home_seed", -1)) != home_seed:
		return {}
	return d


## Положить мир из файла, не трогая героев (рюкзаки летят с ними).
static func apply_world_only(d: Dictionary) -> bool:
	var j: Dictionary = d.duplicate()
	j.erase("player")
	j.erase("players")
	j.erase("session")
	return apply(j)


## Отложить файл слота: save_<слот>.sav → save_<слот>.sav.<время>.bak. Слот освобождается,
## файл остаётся на диске (в списке сохранений не виден). Итог — новый путь или "".
static func set_aside(s: String) -> String:
	var dir: DirAccess = DirAccess.open("user://")
	var name: String = path_for(s).get_file()
	if dir == null or not dir.file_exists(name):
		return ""
	var kept: String = "%s.%d.bak" % [name, int(Time.get_unix_time_from_system())]
	if dir.rename(name, kept) != OK:
		return ""
	return ProjectSettings.globalize_path("user://" + kept)


## Удалить файл слота и историю мира при нём (тесты и сценарии убирают за собой). Миры
## биомов — отдельные слоты «<слот>@<биом>»; мир целиком удаляет delete_world.
static func remove(s: String) -> void:
	var dir: DirAccess = DirAccess.open("user://")
	if dir != null and dir.file_exists(path_for(s).get_file()):
		dir.remove(path_for(s).get_file())
	if not s.contains("@"):
		SaveHistory.clear(s)


# ------------------------------------------------------------------ СЕТЬ (ADR-002, MP-C #88)
## Вход в сетевую игру (§ 4.2.2, D4): хост шлёт снимок Save.encode(gather_join())
## по каналу 0, клиент кладёт его в мир своего сида через apply_join(). Тот же
## словарь, что у F5, без раздела player — герой клиента свой (MP-D ставит героев).

## Хост: снимок мира для входа — всё, кроме героя.
static func gather_join(peer: int = 0) -> Dictionary:
	var d: Dictionary = gather()
	d.erase("player")
	d.erase("players")   # MP-I (#94): чужие инвентари клиенту не нужны
	d.erase("session")
	(d["game"] as Dictionary).erase("network_fair")   # участники, пары и дневные кассы остаются у хоста
	(d["game"] as Dictionary).erase("fish_draws")   # история касс и uid нужны только хосту
	(d["game"] as Dictionary).erase("star_echo")   # первое имя пока только в одиночной игре
	# Личная таблица едет в том же снимке, что и мир. Отдельный FAIR мог
	# прийти раньше и потеряться при Game.load_state(). Общий снимок её не содержит.
	var personal: Dictionary = Game.fair.view_for_peer(peer)
	if not personal.is_empty():
		d["fair_view"] = personal
	# Флажки побед на копилках и вывесках (ADR-034) — всем входящим, не только участникам.
	var flags: Dictionary = Game.fair.world_flags()
	if not flags.is_empty():
		(d["game"] as Dictionary)["fair_flags"] = flags
	d.erase("lapse")     # сроки хозяев (NetLapse) — по uid: клиенту они ни к чему
	# uid игроков — ключи к их героям на сервере: в снимок входа они не идут. Сундук
	# несёт метку владельца (Chest.owner_tag), мешок погибшего — без хозяина: кто его
	# поднимет, всё равно решает хост.
	# И «кто поставил постройку» (MachineBase.placed_by) — тоже uid: из записи уходит.
	for rec in d["machines"]:
		if rec is Dictionary:
			MachineBase.for_client(rec)
	for rec in d["items"]:
		if rec is Dictionary:
			rec.erase("bag_owner")
			rec.erase("kept_for")   # чья вещь — тоже uid; о замке клиенту скажет запись предмета
	# Груз гондолы помнит uid хозяина заказа: клиенту — метка, как у сундука.
	if World.cableway != null and d.get("world") is Dictionary:
		(d["world"] as Dictionary)["cable"] = World.cableway.state_dict(true, true)
	# Могилка в лапах (перенос, Graves): файл мира пишет её на прежнем месте и без «в лапах»,
	# а вошедший должен увидеть её над героем — в снимок входа идёт и ник того, кто несёт.
	if d.get("world") is Dictionary:
		(d["world"] as Dictionary)["graves"] = World.graves.duplicate(true)
	# Требование релея от N (#139) — только во входе: файл его не пишет.
	(d["game"] as Dictionary)["relay_req"] = Game.relay_req.duplicate()
	if Game.in_mission():   # ADR-004: глава кампании — клиенту марионеткой (Campaign.net_apply)
		d["mission"] = Game.mission.state()
	return d


## Клиент: снимок хоста поверх своего мира того же сида — apply() без героя и без
## пересчёта питания (у клиента update_power_budget молчит: машины — марионетки).
## false — снимок не подходит (last_error — почему).
static func apply_join(d: Dictionary) -> bool:
	var j: Dictionary = d.duplicate()
	j.erase("player")
	j.erase("players")
	if not apply(j):
		return false
	if Net.is_client() and d.get("fair_view") is Dictionary:
		Game.fair.apply_view(d["fair_view"])
	return true


# ------------------------------------------------------------------ СЕТЬ (ADR-002 § 4.9, MP-I #94)
## Сохраняет только хост: F5 и автосохранение на каждом рассвете (NetCoop) в слот
## net_auto_slot(имя игры). Одиночная пишет тот же слот, что F5, на рассвете
## (UI._on_dawn_save) — не сюда. У клиента F5 молчит с подсказкой (save_blocker), F9 в сети
## выключена у всех (load_game): загрузка — при создании игры (load_net, флаг --mp-load=).
## Версия 2: к словарю добавляются
##   session {name, max} и
##   players {uid: {nick, look, state = Player.save_state(), stats, dead}} —
## и подключённые (с героем хоста), и запаркованные (Net.parked). Раздел player остаётся
## (герой хоста): одиночная игра читает версию 2, беря только его, а файл версии 1
## в сети грузится как одиночный (без players). При загрузке у хоста герои на связи
## (и свой) получают своё по uid, остальные ждут в Net.parked до входа; незнакомый uid
## входит со стартовым набором.

const NET_HOST_SAVES: String = "сохраняет хост"   # i18n: таблица
const MISSION_NO_SAVE: String = "в главе кампании сохранений нет — её можно начать заново"   # i18n: таблица
const NET_LOAD_IN_MENU: String = "в сети загрузка — из меню при создании игры"   # i18n: таблица

static var _net_loading: bool = false


## Слот автосохранения сетевой игры: mp_<имя игры>_auto (в имени — буквы и цифры).
static func net_auto_slot(session_name: String) -> String:
	return "mp_%s_auto" % _file_name(session_name)


## Текст для имени файла: буквы (латиница, кириллица) и цифры как есть, остальное — «_».
static func _file_name(text: String) -> String:
	var s: String = ""
	for i in text.length():
		var c: String = text[i]
		var u: int = c.unicode_at(0)
		var alnum: bool = (u >= 0x30 and u <= 0x39) or (u >= 0x41 and u <= 0x5A) \
				or (u >= 0x61 and u <= 0x7A) or (u >= 0x410 and u <= 0x44F) or u == 0x401 or u == 0x451
		s += c if alnum else "_"
	return s


## Хост: загрузить сетевое сохранение (в обход запрета F9 в сети).
static func load_net(s: String) -> bool:
	_net_loading = true
	var res: bool = load_game(s)
	_net_loading = false
	return res


## Запись героя в players / Net.parked.
static func hero_entry(p) -> Dictionary:
	return {"nick": String(p.nick), "look": int(p.look), "state": p.save_state(),
			"stats": (p.net_stats as Dictionary).duplicate(true), "dead": bool(p.dead)}


static func _net_gather(d: Dictionary) -> void:
	if not Net.is_host():
		return
	d["session"] = {"name": String(Net.session.get("session_name", "")), "max": Net.max_players}
	var players: Dictionary = {}
	for uid in Net.parked:
		players[int(uid)] = (Net.parked[uid] as Dictionary).duplicate(true)
	# Тем, кто в игре, — отметка «как если бы вышел сейчас» (NetAway): сервер остановят с
	# игроками внутри — по возвращении им есть с чем сравнить. Один проход по постройкам на всех.
	var held: Dictionary = NetAway.holdings_all()
	for h in Game.players:
		# «Сервер» выделенного сервера — не герой: ключ у него с каждым запуском новый, и в
		# файле после каждого перезапуска оставалась бы ещё одна его запись (#803).
		if is_instance_valid(h) and int(h.net_uid) != 0 and not bool(h.server_ghost):
			# Вселенная (#779): герой этого игрока живёт в другом биоме — улетает прямо сейчас или
			# вошёл сюда напрямую и ждёт отправки следом. В файл этого мира он не пишется: о нём
			# здесь запись без рюкзака (Universe.stub).
			if Universe.elsewhere(int(h.net_uid)) != "":
				continue
			var entry: Dictionary = hero_entry(h)
			# Мир записали, пока герой сидел в кабине котолёта: в файле он стоит у дверцы.
			if Game.voyage != null:
				Game.voyage.park_at_door(h, entry)
			var mark: Dictionary = NetAway.mark(int(h.net_uid), held)
			if not mark.is_empty():
				entry["away"] = mark
			players[int(h.net_uid)] = entry
			if NetLapse.active():
				NetLapse.touch(int(h.net_uid))   # его видели в мире сейчас (сроки хозяев, этап С2)
	d["players"] = players
	# Когда каждого хозяина видели последний раз и чьё хозяйство стало общим (NetLapse).
	var lapse: Dictionary = NetLapse.to_save() if NetLapse.active() else {}
	if not lapse.is_empty():
		d["lapse"] = lapse


static func _net_apply(d: Dictionary) -> void:
	if not Net.is_host():
		return
	# Сроки хозяев (NetLapse): постройки уже стоят — у кого строки в реестре нет, срок пойдёт
	# от отметки ухода или с этой минуты.
	var heroes = d.get("players")
	NetLapse.from_save(d.get("lapse"), heroes if heroes is Dictionary else {})
	if not (heroes is Dictionary):
		return
	var on_line: Dictionary = {}
	for h in Game.players:
		if is_instance_valid(h) and int(h.net_uid) != 0:
			on_line[int(h.net_uid)] = h
	Net.parked.clear()   # прежние парковки — из другого забега
	last_idle_dropped = 0
	var players: Dictionary = d["players"]
	for uid in players:
		var e = players[uid]
		if not (e is Dictionary):
			continue
		if on_line.has(int(uid)):
			NetCoop.restore_hero(on_line[int(uid)], e)
		elif NetCoop.untouched(e) or NetCoop.ghost_entry(e):
			# Герой, который ничего не сделал (проверка после обновления, заход на минуту),
			# и «сервер» прошлых запусков: из файла они не берутся — и со следующей записью
			# из файла уйдут.
			last_idle_dropped += 1
		else:
			Net.parked[int(uid)] = (e as Dictionary).duplicate(true)


# ------------------------------------------------------------------ СПИСОК ДЛЯ МЕНЮ (#132)
## «Загрузить» в меню (одиночная игра и «Создать игру»): какие слоты есть и что в них.
## Слоты — по файлам user://save_*.sav; в тестовом прогоне видны только файлы этого
## процесса (TestEnv), в игре тестовые файлы не видны.

## Слоты на диске, без чтения файлов (меню решает, серая ли кнопка).
static func slots() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return out
	var sfx: String = TestEnv.suffix()
	for f in dir.get_files():
		if not f.begins_with("save_") or not f.ends_with(".sav"):
			continue
		var s: String = f.substr(5, f.length() - 9)
		if sfx != "":
			if not s.ends_with(sfx):
				continue
			s = s.substr(0, s.length() - sfx.length())
		elif s.contains(TestEnv.MARK):
			continue
		# Миры биомов («1@snow») — часть игры, а не отдельное сохранение.
		if s != "" and not s.contains("@"):
			out.append(s)
	return out


## Что в слоте: {slot, time (unix, изменён), ok, error, seed, home_seed, day, net, name, title,
## nicks, players, creative, daily_key, daily_done}. Файл читается целиком (распаковка); ok =
## false — не наш или битый. daily_key и daily_done — задание дня этого мира и выполнено ли оно
## (ADR-023, § 7); у файла до заданий — "" и false.
## seed — сид мира, который лежит в файле; home_seed — номер мира, с которого игра началась:
## они расходятся, когда игру записали в другом краю (котолёт). Игроку показывают home_seed:
## это тот номер, по которому мир открывается заново. creative — сохранение мастерской
## (ADR-011): хост с него не поднять.
static func slot_info(s: String) -> Dictionary:
	var path: String = path_for(s)
	var info: Dictionary = {"slot": s, "time": FileAccess.get_modified_time(path), "ok": false,
			"error": "", "seed": 0, "biome": Biomes.MEADOW, "home_seed": 0, "day": 1, "net": false, "name": "", "title": "",
			"nicks": PackedStringArray(), "players": 1, "creative": false, "daily_key": "", "daily_done": false}
	info["title"] = slot_title(s)   # пока файл не назвал себя сам (мир, отложенный новой игрой)
	var err0: String = last_error   # список не портит причину последней операции F5/F9
	last_error = "сохранения нет"   # i18n: таблица
	var d: Dictionary = decode(FileAccess.get_file_as_bytes(path)) if FileAccess.file_exists(path) else {}
	var why: String = last_error if d.is_empty() else ""
	last_error = err0
	if why == "" and int(d.get("version", 0)) <= 0:
		why = "файл повреждён"   # i18n: таблица
	if why != "":
		info["error"] = why
		return info
	info["ok"] = true
	var named: String = clean_title(String(d.get("title", "")))
	if named != "":
		info["title"] = named
	info["seed"] = int(d.get("seed", 0))
	info["biome"] = String(d.get("biome", Biomes.MEADOW))   # край мира (мастерская показывает его в меню, #1523)
	var voy = d.get("voyage", {})
	info["home_seed"] = int(voy.get("home_seed", info["seed"])) if voy is Dictionary else int(info["seed"])
	var g = d.get("game", {})
	info["day"] = int(g.get("day_number", 1)) if g is Dictionary else 1
	info["creative"] = bool(g.get("creative", false)) if g is Dictionary else false   # мастерская (ADR-011)
	info["offline_friend_map"] = bool(g.get("offline_friend_map", false)) if g is Dictionary else false
	info["daily_key"] = String(g.get("daily_key", "")) if g is Dictionary else ""
	info["daily_done"] = bool(g.get("daily_done", false)) if g is Dictionary else false
	var pl = d.get("players")
	if pl is Dictionary and not (pl as Dictionary).is_empty():
		info["net"] = true
		var nicks: PackedStringArray = PackedStringArray()
		for uid in pl:
			var e = pl[uid]
			if e is Dictionary:
				nicks.append(String(e.get("nick", "?")))
		info["nicks"] = nicks
		info["players"] = (pl as Dictionary).size()
	var ses = d.get("session", {})
	if ses is Dictionary:
		info["name"] = String(ses.get("name", ""))
	return info


## Все сохранения для меню: избранные (fav — звёздочка, set_fav) первыми, дальше новые
## сверху.
static func list_saves() -> Array:
	var out: Array = []
	var marked: PackedStringArray = favs()
	for s in slots():
		var info: Dictionary = slot_info(s)
		info["fav"] = marked.has(s)
		out.append(info)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if bool(a["fav"]) != bool(b["fav"]):
				return bool(a["fav"])
			if int(a["time"]) != int(b["time"]):
				return int(a["time"]) > int(b["time"])
			return String(a["slot"]) < String(b["slot"]))
	return out


## «Продолжить» в меню (#119): самое новое (по времени файла) читаемое одиночное
## сохранение — {} если такого нет. Файлы читаются по одному от новых, пока не найдётся
## подходящий (обычно — один: слот F5, куда пишет и «Сохранить и выйти в меню»).
static func latest_single() -> Dictionary:
	var order: Array = []
	for s in slots():
		order.append([FileAccess.get_modified_time(path_for(s)), s])
	order.sort_custom(func(a: Array, b: Array) -> bool:
			if int(a[0]) != int(b[0]):
				return int(a[0]) > int(b[0])
			return String(a[1]) < String(b[1]))
	for e in order:
		var info: Dictionary = slot_info(String(e[1]))
		if bool(info["ok"]) and not bool(info["net"]):
			return info
	return {}


# ------------------------------------------------------------------ НАЗВАНИЯ И ОБМЕН
## «Сохранить как…» (пауза): игра пишется в свой слот «s_<название>» — новая игра его не
## затрёт, в списке «Загрузить» он подписан названием. Загрузили названное — F5 и
## «Сохранить и выйти в меню» пишут в него же (enter_slot).
## Файл мира для друга (.mursave, export_bundle): основной слот и миры биомов, куда летал
## котолёт, одним файлом. import_bundle кладёт его новым названным слотом и ничего своего
## не затирает; голый файл сохранения (.sav) тоже принимает.

## Слоты названных сохранений начинаются с этого.
const NAMED_PREFIX: String = "s_"
const TITLE_MAX: int = 24
const BUNDLE_MAGIC: String = "GCPK"
const BUNDLE_VERSION: int = 1
const BUNDLE_HEADER: int = 8
const BUNDLE_EXT: String = "mursave"
## Больше — не наш файл: мир с пятью биомами занимает около мегабайта.
const BUNDLE_MAX_BYTES: int = 64 * 1024 * 1024
## Название — на языке игрока в миг приёма (Tr.s): дальше это его название, как любое введённое.
const IMPORT_TITLE: String = "Мир друга"   # i18n: таблица


## Название, как его введут: без краёв, переводов строк и управляющих знаков, не длиннее TITLE_MAX.
static func clean_title(raw: String) -> String:
	var out: String = ""
	for i in raw.length():
		var u: int = raw.unicode_at(i)
		if u >= 32 and u != 127:
			out += raw[i]
	return out.strip_edges().substr(0, TITLE_MAX).strip_edges()


## Почему название не годится ("" — годится).
static func title_error(raw: String) -> String:
	var t: String = clean_title(raw)
	if t == "":
		return "введи название"   # i18n: таблица
	if _file_name(t).replace("_", "") == "":
		return "в названии нужны буквы или цифры"   # i18n: таблица
	return ""


## Слот названного сохранения: «Мой замок» → «s_Мой_замок».
static func title_slot(raw: String) -> String:
	return NAMED_PREFIX + _file_name(clean_title(raw))


## Игра начинается из слота s ("" — новая игра или сеть): названное сохранение дальше
## пишется в свой слот, всё остальное — в основной. Название придёт из файла (load_game).
static func enter_slot(s: String = "") -> void:
	if s.begins_with(NAMED_PREFIX):
		slot = s
	elif slot.begins_with(NAMED_PREFIX):
		slot = DEFAULT_SLOT
	title = ""
	# Игра пришла не из своего слота (новая; сетевое сохранение, открытое в одиночной): в
	# слоте может лежать другая игра — первая запись её не сотрёт (_claim).
	_unclaimed = "" if s == slot else slot


## Новая игра со своим названным слотом (мир дня, ADR-023): пишется в слот s под названием t
## с первого сохранения, основной слот не трогает. Лежит в слоте s другая игра — первая запись
## уведёт её в «Прежний мир», а не сотрёт (_claim).
static func enter_named(s: String, t: String) -> void:
	slot = s
	title = t
	_unclaimed = s


## «Сохранить как…»: текущая игра — в слот названия вместе с мирами биомов и историей
## (SaveHistory); дальше игра пишется туда же. Занятое название — то же сохранение: файл
## заменяется, история прежней игры с таким названием уходит.
static func save_as(raw: String) -> bool:
	var t: String = clean_title(raw)
	var why: String = title_error(t)
	if why != "":
		last_error = why
		return false
	var from: String = slot
	var to: String = title_slot(t)
	# В прежнем слоте лежит эта же игра? Новая игра, которая в него ещё не писала, чужие
	# миры биомов и чужую историю с собой не берёт.
	var mine: bool = from != _unclaimed
	var title0: String = title
	title = t
	if not save_game(to):
		title = title0
		return false
	if to != from:
		for b in park_biomes(to):   # миры биомов прежней игры с таким же названием
			remove("%s@%s" % [to, b])
		SaveHistory.clear(to)
		if mine:
			var dir: DirAccess = DirAccess.open("user://")
			for b in park_biomes(from):
				if dir != null:
					dir.copy(path_for("%s@%s" % [from, b]), path_for("%s@%s" % [to, b]))
			SaveHistory.copy(from, to)
	slot = to
	_unclaimed = ""   # игра живёт в названном слоте: прежний ей больше не нужен
	return true


## Биомы, чьи миры ждут в слотах «<слот>@<биом>» (куда летал котолёт этой игры).
static func park_biomes(s: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return out
	var head: String = "save_%s@" % s
	var tail: String = "%s.sav" % TestEnv.suffix()
	for f in dir.get_files():
		if f.begins_with(head) and f.ends_with(tail):
			var b: String = f.substr(head.length(), f.length() - head.length() - tail.length())
			if Biomes.is_known(b):
				out.append(b)
	return out


## Имя файла мира для друга: «Мой_замок.mursave». Запись истории этого мира (copy_day —
## её смена) зовётся со сменой: «Мой_замок_день_12.mursave».
static func bundle_file_name(s: String, copy_day: int = -1) -> String:
	var info: Dictionary = slot_info(s)
	var base: String = _file_name(String(info.get("title", "")))
	var day: int = copy_day if copy_day >= 0 else int(info.get("day", 1))
	if base.replace("_", "") == "":
		# TRANSLATORS: имя файла мира для друга — без пробелов, слова через подчёркивание
		base = Tr.s("мир_%d_день_%d") % [int(info.get("seed", 0)), day]
	elif copy_day >= 0:
		# TRANSLATORS: имя файла мира для друга — без пробелов, слова через подчёркивание
		base = Tr.s("%s_день_%d") % [base, day]
	return "%s.%s" % [base, BUNDLE_EXT]


## Слот одним файлом: «GCPK», версия (u32), var_to_bytes({title, main, parks}). Пусто —
## слота нет или он не читается (last_error — почему).
static func export_bundle(s: String) -> PackedByteArray:
	var main: PackedByteArray = FileAccess.get_file_as_bytes(path_for(s)) if exists(s) else PackedByteArray()
	var d: Dictionary = decode(main)
	if d.is_empty():
		return PackedByteArray()
	var parks: Dictionary = {}
	for b in park_biomes(s):
		parks[b] = FileAccess.get_file_as_bytes(path_for("%s@%s" % [s, b]))
	last_error = ""
	return pack_bundle(clean_title(String(d.get("title", ""))), main, parks)


## Файл мира из частей: «GCPK», версия (u32), var_to_bytes({title, main, parks} и extra).
## extra — поля записи истории (SaveHistory); import_bundle их не читает.
static func pack_bundle(t: String, main: PackedByteArray, parks: Dictionary, extra: Dictionary = {}) -> PackedByteArray:
	var body: Dictionary = {"title": t, "main": main, "parks": parks}
	body.merge(extra)
	var out: PackedByteArray = BUNDLE_MAGIC.to_ascii_buffer()
	out.resize(BUNDLE_HEADER)
	out.encode_u32(4, BUNDLE_VERSION)
	out.append_array(var_to_bytes(body))
	return out


## Разобрать файл мира: {title, main, parks и прочие поля} или {error — почему нет}.
## Голый файл сохранения сюда не годится (его принимает import_bundle).
static func unpack_bundle(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() > BUNDLE_MAX_BYTES:
		return {"error": "файл слишком большой"}   # i18n: таблица
	if bytes.size() < BUNDLE_HEADER or bytes.slice(0, 4).get_string_from_ascii() != BUNDLE_MAGIC:
		return {"error": "это не файл мира"}   # i18n: таблица
	if bytes.decode_u32(4) > BUNDLE_VERSION:
		return {"error": "файл из более новой версии игры — обнови игру"}   # i18n: таблица
	var v = bytes_to_var(bytes.slice(BUNDLE_HEADER))   # объекты не декодируются
	if not (v is Dictionary) or not ((v as Dictionary).get("main") is PackedByteArray):
		return {"error": "файл повреждён"}   # i18n: таблица
	var body: Dictionary = v
	var parks: Dictionary = {}
	var p = body.get("parks", {})
	if p is Dictionary:
		for b in p:
			if Biomes.is_known(String(b)) and p[b] is PackedByteArray:
				parks[String(b)] = p[b]
	body["parks"] = parks
	body["title"] = clean_title(String(body.get("title", "")))
	body.erase("error")
	return body


## Принять файл мира: новый названный слот, свои сохранения целы. Название — из файла,
## иначе fallback (имя файла), иначе «Мир друга»; занято — «Название 2», «Название 3»…
## Итог: {ok, slot, title, error}.
static func import_bundle(bytes: PackedByteArray, fallback: String = "") -> Dictionary:
	var res: Dictionary = {"ok": false, "slot": "", "title": "", "error": ""}
	if bytes.size() > BUNDLE_MAX_BYTES:
		res["error"] = "файл слишком большой"   # i18n: таблица
		return res
	var main: PackedByteArray = bytes
	var parks: Dictionary = {}
	var t: String = ""
	if bytes.size() >= BUNDLE_HEADER and bytes.slice(0, 4).get_string_from_ascii() == BUNDLE_MAGIC:
		if bytes.decode_u32(4) > BUNDLE_VERSION:
			res["error"] = "файл из более новой версии игры — обнови игру"   # i18n: таблица
			return res
		var v = bytes_to_var(bytes.slice(BUNDLE_HEADER))   # объекты не декодируются
		if not (v is Dictionary) or not ((v as Dictionary).get("main") is PackedByteArray):
			res["error"] = "файл повреждён"   # i18n: таблица
			return res
		main = v["main"]
		t = clean_title(String(v.get("title", "")))
		var p = v.get("parks", {})
		if p is Dictionary:
			for b in p:
				if Biomes.is_known(String(b)) and p[b] is PackedByteArray:
					parks[String(b)] = p[b]
	var err0: String = last_error
	var d: Dictionary = decode(main)
	var why: String = last_error if d.is_empty() else _grid_error(d)
	last_error = err0
	if why != "":
		res["error"] = why
		return res
	for candidate in [t, String(d.get("title", "")), fallback, Tr.s(IMPORT_TITLE)]:
		t = clean_title(String(candidate))
		if title_error(t) == "":
			break
	var base: String = t
	var n: int = 1
	while exists(title_slot(t)):
		n += 1
		t = "%s %d" % [base.substr(0, TITLE_MAX - 4).strip_edges(), n]
	var s: String = title_slot(t)
	d["title"] = t   # список «Загрузить» читает название из самого файла
	if not _write_slot(s, encode(d)):
		res["error"] = last_error
		last_error = err0
		return res
	for b in parks:
		if not decode(parks[b]).is_empty():
			_write_slot("%s@%s" % [s, b], parks[b])
	last_error = err0
	res["ok"] = true
	res["slot"] = s
	res["title"] = t
	return res


## Сетка мира в файле — нашего размера? ("" — да). Та же проверка, что в apply().
static func _grid_error(d: Dictionary) -> String:
	if int(d.get("version", 0)) <= 0:
		return "файл повреждён"   # i18n: таблица
	var wd = d.get("world", {})
	var n: int = World.W * World.H
	if not (wd is Dictionary) or int(wd.get("w", 0)) != World.W or int(wd.get("h", 0)) != World.H \
			or _bytes_len(wd.get("tiles")) != n or _bytes_len(wd.get("fluid")) != n \
			or _bytes_len(wd.get("explored")) != n:
		return "сетка мира в файле повреждена"   # i18n: таблица
	return ""


## Почему эти байты — не мир, который можно положить в слот ("" — можно): файл читается и
## сетка нашего размера. last_error не трогает.
static func world_error(main: PackedByteArray) -> String:
	var err0: String = last_error
	var d: Dictionary = decode(main)
	var why: String = last_error if d.is_empty() else _grid_error(d)
	last_error = err0
	return why


## Коротко о файле мира по его байтам: {ok, error, seed, day, title}. last_error не трогает.
static func peek(bytes: PackedByteArray) -> Dictionary:
	var out: Dictionary = {"ok": false, "error": "", "seed": 0, "day": 0, "title": ""}
	var err0: String = last_error
	var d: Dictionary = decode(bytes)
	if d.is_empty() or int(d.get("version", 0)) <= 0:
		out["error"] = last_error if d.is_empty() else "файл повреждён"   # i18n: таблица
		last_error = err0
		return out
	last_error = err0
	out["ok"] = true
	out["seed"] = int(d.get("seed", 0))
	out["title"] = clean_title(String(d.get("title", "")))
	var g = d.get("game", {})
	out["day"] = int(g.get("day_number", 1)) if g is Dictionary else 1
	return out


# ------------------------------------------------------------------ СВОЙ СЛОТ И ЧУЖАЯ ИГРА (#749)
## Слот у игры один — основной или названный. Чужую игру в нём запись не стирает: мир,
## который там лежал, переезжает в названный слот «Прежний мир» со всем своим — мирами
## биомов, историей (SaveHistory) и звёздочкой — и остаётся в списке «Загрузить».

## Название мира, который новая игра увела из своего слота; занято — «Прежний мир 2». На языке
## игрока в миг переезда (Tr.s): дальше это название мира, как любое введённое.
const KEPT_TITLE: String = "Прежний мир"   # i18n: таблица


## Слот текущей игры: в одиночной — slot (F5, рассвет), у хоста сети — сохранение этой
## сетевой игры (рядом с ним её миры биомов, Voyage.park_slot).
static func run_slot() -> String:
	if Net.is_host():
		return net_auto_slot(String(Net.session.get("session_name", "")))
	return slot


## Название по слоту: «s_Прежний_мир_2» → «Прежний мир 2» ("" — слот не названный). Нужно
## миру, который увела новая игра: его файл переименован как есть и названия внутри не
## несёт. У остальных названных сохранений название лежит в самом файле.
static func slot_title(s: String) -> String:
	if not s.begins_with(NAMED_PREFIX):
		return ""
	return clean_title(s.substr(NAMED_PREFIX.length()).replace("_", " "))


## Увести мир из слота s в свободный названный слот «Прежний мир». Итог — новый слот
## ("" — слот пуст или переименовать не вышло: тогда запись ляжет поверх, как раньше).
static func keep_previous(s: String) -> String:
	if not exists(s):
		return ""
	var base: String = Tr.s(KEPT_TITLE)
	var t: String = base
	var n: int = 1
	while exists(title_slot(t)):
		n += 1
		t = "%s %d" % [base, n]
	var to: String = title_slot(t)
	return to if _move_world(s, to) else ""


## Мир из слота from — в свободный слот to: основной файл, миры биомов, история, звёздочка.
## Только переименованием: время файлов прежнее, и нечитаемый файл остаётся цел.
static func _move_world(from: String, to: String) -> bool:
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return false
	for b in park_biomes(to):   # сироты мира, который когда-то так звался
		remove("%s@%s" % [to, b])
	if dir.rename(path_for(from).get_file(), path_for(to).get_file()) != OK:
		return false
	for b in park_biomes(from):
		dir.rename(path_for("%s@%s" % [from, b]).get_file(), path_for("%s@%s" % [to, b]).get_file())
	SaveHistory.move(from, to)
	var marked: bool = is_fav(from)
	set_fav(from, false)
	set_fav(to, marked)
	return true


## Удалить мир насовсем (меню «Загрузить» → «Удалить»): основной файл, миры биомов,
## историю и звёздочку.
static func delete_world(s: String) -> void:
	for b in park_biomes(s):
		remove("%s@%s" % [s, b])
	remove(s)
	set_fav(s, false)


# ------------------------------------------------------------------ ИЗБРАННОЕ (#749)
## Звёздочка в меню «Загрузить»: избранные миры стоят в списке первыми (list_saves).
## Отметки лежат отдельным файлом — время сохранения от звёздочки не меняется.

const MARKS_PATH: String = "user://saves.cfg"


## Файл отметок; в тестовом прогоне — свой у процесса, как профиль.
static func marks_path() -> String:
	return TestEnv.file(MARKS_PATH) if TestEnv.active() else MARKS_PATH


## Слоты со звёздочкой.
static func favs() -> PackedStringArray:
	var cfg: ConfigFile = ConfigFile.new()
	if not FileAccess.file_exists(marks_path()) or cfg.load(marks_path()) != OK:
		return PackedStringArray()
	var v = cfg.get_value("saves", "fav", PackedStringArray())
	return v if v is PackedStringArray else PackedStringArray()


static func is_fav(s: String) -> bool:
	return favs().has(s)


## Поставить или снять звёздочку. Файл пишется, только если что-то изменилось.
static func set_fav(s: String, on: bool) -> void:
	var list: PackedStringArray = favs()
	if list.has(s) == on:
		return
	if on:
		list.append(s)
	else:
		list.remove_at(list.find(s))
	if list.is_empty():   # отметок не осталось — пустой файл не держим
		var dir: DirAccess = DirAccess.open("user://")
		if dir != null:
			dir.remove(marks_path().get_file())
		return
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("saves", "fav", list)
	cfg.save(marks_path())

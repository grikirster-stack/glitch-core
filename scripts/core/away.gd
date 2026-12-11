class_name Away
extends RefCounted
## Пока тебя не было (docs/adr/0016-come-back.md, docs/come-back.md): мир растёт и без игрока.
##
## Закрыл игру, вернулся — растения подросли, плоды созрели, бочки набрали воды, рыбы в озёрах
## прибавилось, руда в шахтах вернулась. Посадил перед выходом — вернулся к урожаю. Это и есть
## «запущенный процесс»: причину вернуться игрок выбирает сам.
##
## Чего здесь нет нарочно (детская игра: без уловок, ADR-016 § 3): ничего не вянет и не
## пропадает; тени не приходят; счёт смен и сложность стоят; хозяйство без хозяина не работает
## (этап В3); наград «за вход» и счётчика дней подряд нет; игра о себе не напоминает.
##
## Время отсутствия — настоящие секунды между записью файла и его загрузкой (время изменения
## файла слота: в самом сохранении часов нет, снимок мира остаётся побайтно прежним). Короче
## Balance.AWAY_MIN — игрок не уходил; длиннее AWAY_MAX_DAYS смен — считаем столько.
## Считает тот, кто считает мир (одиночная игра, хост). Мастерская стоит: там всё есть и так.

## Сценарий подменяет часы: «сейчас» в секундах Unix (−1 — настоящие).
static var now_override: int = -1
## Итог последнего возвращения: строки для ленты, [текст, предмет-значок]. Пусто — не уходил.
static var report: Array = []
## Сколько секунд мир отдыхал в последнее возвращение.
static var rested: float = 0.0


static func now() -> int:
	return now_override if now_override >= 0 else int(Time.get_unix_time_from_system())


## Когда записан файл слота (секунды Unix; 0 — файла нет).
static func stamp_of(path: String) -> int:
	return int(FileAccess.get_modified_time(path)) if FileAccess.file_exists(path) else 0


## Сколько секунд отдыхал мир, записанный в stamp: 0 — игрок не уходил (или часы перевели
## назад), иначе — не больше AWAY_MAX_DAYS смен.
static func rest_seconds(stamp: int, at: int = -1) -> float:
	if stamp <= 0:
		return 0.0
	var away: float = float((now() if at < 0 else at) - stamp)
	if away < Balance.AWAY_MIN:
		return 0.0
	return minf(away, float(Balance.AWAY_MAX_DAYS) * Balance.DAY_LENGTH)


## Мир загружен из файла, записанного в stamp: дать ему отдохнуть и сказать игроку, что
## выросло. flew — вернулись в край котолётом (он ждал в своём слоте). Возвращает строки.
static func welcome(stamp: int, flew: bool = false) -> Array:
	report = []
	rested = 0.0
	if not Net.is_authority() or Game.creative or Game.in_mission():
		return report
	var rest: float = rest_seconds(stamp)
	if rest <= 0.0:
		return report
	rested = rest
	report = lines(apply(rest), rest, flew)
	# В ленту — первая строка; остальное показывает карточка «С возвращением!» (main.gd,
	# PauseMenu.show_away). Прилетели котолётом — карточки нет, в ленте ещё пара строк.
	for row in report.slice(0, FLEW_LINES if flew else 1):
		Game.notify(String(row[0]), COLOR, int(row[1]))
	return report


const COLOR: Color = Color(0.78, 1.0, 0.82)
## Сколько строк идёт в ленту, когда в край вернулись котолётом.
const FLEW_LINES: int = 3


## Дать миру отдохнуть rest секунд. Итог: grown — сколько растений выросло (саженцы, что
## были до ухода), ripe — что созрело в разведанных местах (предмет → число), water — вёдер
## в бочках, fish — рыб в водоёмах, dawns — сколько рассветов прошло (на каждый — ростки на
## лугах, колоски и руда, как в игре), ore — руда поставлена в очередь на отрастание.
static func apply(rest: float) -> Dictionary:
	var out: Dictionary = {"grown": 0, "ripe": {}, "water": 0, "fish": 0, "dawns": 0, "ore": false}
	if rest <= 0.0:
		return out
	var dawns: int = int(floor(rest / Balance.DAY_LENGTH))
	out["dawns"] = dawns
	# Рассветы: ростки на лугах и колоски — сразу, руда — по кусочку после загрузки (весь мир
	# за кадр не просмотреть). Росток k-го рассвета растёт оставшееся время (lived).
	var first_new: int = World.plants.size()
	var lived: Dictionary = {}
	for k in dawns:
		var from: int = World.plants.size()
		var key: int = Game.day_number * 1000 + 500 + k
		World.regrow_trees(key)
		World.regrow_wheat(key)
		var left: float = rest - float(k + 1) * Balance.DAY_LENGTH
		for i in range(from, World.plants.size()):
			lived[i] = maxf(0.0, left)
	out["ore"] = World.queue_rest_regrow(dawns, Game.day_number * 1000 + 500)
	# Растения: саженцы растут всё время отдыха, на взрослых зреют плоды.
	Game._ensure_flora()
	var ripe: Dictionary = out["ripe"]
	for i in World.plants.size():
		var p: Plant = World.plants[i] as Plant
		if p == null or not is_instance_valid(p) or not p.alive:
			continue
		var info: Dictionary = Plant.info(p.kind)
		var adult: float = rest   # сколько секунд отдыха растение было взрослым
		if p.born >= 0.0:
			var was: bool = p.grown()
			# Когда растение посажено, если считать от нынешних часов мира: может уйти в минус
			# (посадили раньше, чем длился отдых) — в запись идёт planted_born.
			var born: float = p.born - float(lived.get(i, rest))
			adult = clampf(Game.game_time - born - float(info["grow"]), 0.0, rest)
			p.born = planted_born(born, float(info["grow"]))
			if i < first_new and not was and p.grown():
				out["grown"] = int(out["grown"]) + 1
				p.queue_redraw()
		if not p.grown() or i >= Game.flora.size():
			continue
		var room: int = int(info["max"]) - int(Game.flora[i])
		var add: int = mini(room, int(floor(adult * WorldPack.regrow() / maxf(1.0, float(info["regrow"])))))
		if add > 0:
			Game.flora[i] = int(Game.flora[i]) + add
			Game._flora_dirty = true
			# В итог идут плоды там, где игрок уже бывал: про сад за туманом он не знает.
			if World.is_explored(World.world_to_cell(p.global_position) + Vector2i(0, -1)):
				ripe[int(info["item"])] = int(ripe.get(int(info["item"]), 0)) + add
	# Бочки под открытым небом.
	for c in World.machines:
		var m = World.machines[c]
		if m is RainBarrel and is_instance_valid(m):
			out["water"] = int(out["water"]) + (m as RainBarrel).rest(rest)
	# Рыба в водоёмах: тот же закон роста, что в игре, шагами.
	Fishery.ensure()
	var fish0: float = _fish_total()
	for step in FISH_STEPS:
		Fishery.tick(rest / float(FISH_STEPS))
	out["fish"] = int(floor(_fish_total() - fish0))
	return out


const FISH_STEPS: int = 24


## Время посадки растения, прожившего отдых: born — когда оно посажено по нынешним часам мира
## (может быть меньше нуля), grow — за сколько секунд вырастает.
##
## В минус время посадки уходить не должно. По нему посаженное отличают от дикого: born ≥ 0 —
## в сохранении растение остаётся, меньше нуля — это дерево генератора, и запись о нём, если
## генератор его тут не ставит, при загрузке пропускают (World.apply_plant_specs). Дерево,
## посаженное в первые минуты игры, после долгого отдыха уходило в минус — и со следующей
## загрузкой пропадало (v0.68.0). Поэтому выросшее становится «посаженным взрослым»
## (Plant.BORN_GROWN), а ростку, которому ещё расти, — время посадки ноль.
static func planted_born(born: float, grow: float) -> float:
	if born >= 0.0:
		return born
	return Plant.BORN_GROWN if Game.game_time - born >= grow else 0.0


static func _fish_total() -> float:
	var n: float = 0.0
	for e in Game.waters:
		n += float((e as Dictionary).get("fish", 0.0))
	return n


## Строки возвращения по итогу apply: первая — приветствие, дальше — что выросло.
static func lines(got: Dictionary, rest: float, flew: bool = false) -> Array:
	var out: Array = []
	var days: int = maxi(1, int(round(rest / Balance.DAY_LENGTH)))
	var head: String = Tr.s("Пока ты летал, этот край отдохнул. Смен прошло: %d.") if flew \
			else Tr.s("С возвращением! Пока тебя не было, мир отдохнул. Смен прошло: %d.")
	out.append([head % days, IDs.I.NONE])
	if int(got.get("grown", 0)) > 0:
		out.append([Tr.s("Выросло растений: %d.") % int(got["grown"]), IDs.I.SEED_APPLE])
	var ripe: Dictionary = got.get("ripe", {})
	if not ripe.is_empty():
		var ids: Array = ripe.keys()
		ids.sort_custom(func(a, b) -> bool: return int(ripe[a]) > int(ripe[b]) or (int(ripe[a]) == int(ripe[b]) and int(a) < int(b)))
		var parts: PackedStringArray = PackedStringArray()
		for id in ids.slice(0, RIPE_SHOWN):
			parts.append("%s × %d" % [DB.item_name(int(id)).to_lower(), int(ripe[id])])
		if ids.size() > RIPE_SHOWN:
			parts.append(Tr.s("и ещё"))
		out.append([Tr.s("Созрело: %s.") % ", ".join(parts), int(ids[0])])
	if int(got.get("water", 0)) > 0:
		out.append([Tr.s("Дождь налил в бочки вёдер: %d.") % int(got["water"]), IDs.I.BUCKET_WATER])
	if int(got.get("fish", 0)) > 0:
		out.append([Tr.s("В озёрах прибавилось рыбы: %d.") % int(got["fish"]), IDs.I.BUCKET_FISH])
	if bool(got.get("ore", false)):
		out.append([Tr.s("В шахтах подрастает руда — загляни."), IDs.I.CLAW_PICK])
	if out.size() == 1:
		out.append([Tr.s("Всё на месте и ждёт тебя."), IDs.I.NONE])
	return out


const RIPE_SHOWN: int = 3


## Руда доросла (World.take_rest_regrow): строка в ленту с числами по видам.
static func ore_line(added: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for tid in World.REGROW_ORES:
		var n: int = int(added.get(tid, 0))
		if n > 0:
			parts.append("%s + %d" % [DB.tile_name(tid).to_lower(), n])
	return "" if parts.is_empty() else Tr.s("Пока тебя не было, в шахтах подросло: %s.") % ", ".join(parts)


## Что вырастет, пока игрока нет, — одной строкой для паузы. Пусто — расти нечему (или мир
## не из тех, что отдыхают). Только то, что и правда случится: обещать лишнего нельзя.
static func preview() -> String:
	if not Net.is_authority() or Game.creative or Game.in_mission():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	var saplings: int = 0
	var unripe: bool = false
	for i in World.plants.size():
		var p: Plant = World.plants[i] as Plant
		if p == null or not is_instance_valid(p) or not p.alive:
			continue
		if not p.grown():
			saplings += 1
		elif i < Game.flora.size() and int(Game.flora[i]) < int(Plant.info(p.kind)["max"]):
			unripe = true
	if saplings > 0:
		parts.append(Tr.s("подрастут саженцы (%d)") % saplings)
	if unripe:
		parts.append(Tr.s("созреют плоды"))
	for c in World.machines:
		var m = World.machines[c]
		if m is RainBarrel and is_instance_valid(m) and (m as RainBarrel).sky \
				and (m as RainBarrel).water < float(Balance.BARREL_CAP):
			parts.append(Tr.s("наберётся вода в бочках"))
			break
	for e in Game.waters:
		var cap: float = float((e as Dictionary).get("cap", 0))
		var fish: float = float((e as Dictionary).get("fish", 0.0))
		if fish >= 1.0 and fish < cap - 1.0:
			parts.append(Tr.s("прибавится рыбы в озёрах"))
			break
	if World.ore_missing():
		parts.append(Tr.s("вернётся руда в шахтах"))
	if parts.is_empty():
		return ""
	return Tr.s("Пока тебя нет, мир не замрёт: %s.") % ", ".join(parts)

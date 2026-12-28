class_name Away
extends RefCounted
## Пока тебя не было (docs/adr/0016-come-back.md, docs/come-back.md): мир растёт и без игрока.
##
## Закрыл игру, вернулся — растения подросли, плоды созрели, бочки набрали воды, рыбы в озёрах
## прибавилось, руда в шахтах вернулась, а котики-работники отработали свои смены: в сундуках
## урожай, брёвна и готовые вещи, в копилке улов рыбаков (AwayFarm, этап В4). Ростки света под
## лучом горелки подросли, пока в ней было топливо (AwayLight, ADR-018, этап Ц1б). Посадил и
## нанял перед выходом — вернулся к урожаю. Это и есть «запущенный процесс»: причину вернуться
## игрок выбирает сам.
##
## Чего здесь нет нарочно (детская игра: без уловок, ADR-016 § 3): ничего не вянет и не
## пропадает; тени не приходят и копилку не грабят; счёт смен и сложность стоят; наград «за
## вход» и счётчика дней подряд нет; «заходи» игра не шлёт — зовёт только законченное дело, и
## только если зов включили (ADR-018 § 2, PhoneCalls).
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
## Итог последнего возвращения в числах (apply): по нему пишутся строки; пусто — не уходил.
static var got: Dictionary = {}


static func now() -> int:
	return now_override if now_override >= 0 else int(Time.get_unix_time_from_system())


## Когда записан файл слота (секунды Unix; 0 — файла нет).
static func stamp_of(path: String) -> int:
	return int(FileAccess.get_modified_time(path)) if FileAccess.file_exists(path) else 0


## Сколько секунд отдыхал мир, записанный в stamp: 0 — игрок не уходил (или часы перевели
## назад), иначе — не больше AWAY_MAX_DAYS смен.
## least — короче этого отдыха нет: в край вернулись котолётом — одна смена, а не AWAY_MIN.
static func rest_seconds(stamp: int, at: int = -1, least: float = Balance.AWAY_MIN) -> float:
	if stamp <= 0:
		return 0.0
	var away: float = float((now() if at < 0 else at) - stamp)
	if away < least:
		return 0.0
	return minf(away, float(Balance.AWAY_MAX_DAYS) * Balance.DAY_LENGTH)


## Мир загружен из файла, записанного в stamp: дать ему отдохнуть и сказать игроку, что
## выросло. flew — вернулись в край котолётом (он ждал в своём слоте). Возвращает строки.
static func welcome(stamp: int, flew: bool = false) -> Array:
	report = []
	rested = 0.0
	got = {}
	if not Net.is_authority() or Game.creative or Game.in_mission():
		return report
	# Рейс туда и обратно короче десяти минут, а смена в другом краю проходит вся: хозяйство её отработало.
	var rest: float = rest_seconds(stamp, -1, Balance.DAY_LENGTH if flew else Balance.AWAY_MIN)
	if Net.dedicated:
		# Сервер: между входами игроков мир отдыхает не больше AWAY_MAX_DAYS смен в сумме —
		# и после паузы пустого мира, и после каждого перезапуска (Game.rest_used).
		rest = minf(rest, rest_left())
	if rest < REST_STEP:
		return report
	if Net.dedicated:
		Game.rest_used += rest
	rested = rest
	# Счёт идёт на часах мира, ушедших вперёд (apply): что бы в нём ни сорвалось, часы и тишина
	# «на бумаге» в игру не протекают.
	var clock: float = Game.game_time
	var result = apply(rest)
	Game.on_paper = false
	Game.game_time = clock
	if not (result is Dictionary):
		push_error("Away: счёт отдыха мира не завершён")
		return report
	got = result
	report = lines(got, rest, flew)
	# В ленту — первая строка; остальное показывает карточка «С возвращением!» (main.gd,
	# PauseMenu.show_away). Прилетели котолётом — карточки нет, в ленте ещё пара строк.
	for row in report.slice(0, FLEW_LINES if flew else 1):
		Game.notify(String(row[0]), COLOR, int(row[1]))
	return report


const COLOR: Color = Color(0.78, 1.0, 0.82)
## Сколько строк идёт в ленту, когда в край вернулись котолётом.
const FLEW_LINES: int = 3
## Отдых короче этого не считаем: остаток серверного запаса в пару секунд ничего не вырастит.
const REST_STEP: float = 1.0


## Сколько секунд отдыха осталось у мира сервера до следующего входа игрока.
static func rest_left() -> float:
	return maxf(0.0, float(Balance.AWAY_MAX_DAYS) * Balance.DAY_LENGTH - Game.rest_used)


## Дать миру отдохнуть rest секунд. Итог: grown — сколько растений выросло (саженцы, что
## были до ухода), ripe — каких плодов прибавилось на растениях в разведанных местах (предмет →
## число), water — вёдер в бочках, fish — рыб в водоёмах, dawns — сколько рассветов прошло (на
## каждый — ростки на лугах, колоски и руда, как в игре), ore — руда поставлена в очередь на
## отрастание, farm — что сделало хозяйство (AwayFarm.end; пусто — работников нет), light —
## что выросло под лучами горелок (AwayLight.end; пусто — ростков света под горелкой нет).
##
## Отдых идёт сменами: световая часть — по шагам (растения хозяйства, рыба и ходки работников),
## ночь и остаток — разом. Часы мира на это время уходят вперёд и возвращаются, а время посадки
## растений сдвигается назад: растение прожило отдых, счёт смен и время суток — прежние.
static func apply(rest: float) -> Dictionary:
	var out: Dictionary = {"grown": 0, "ripe": {}, "water": 0, "fish": 0, "dawns": 0, "ore": false, "farm": {},
			"light": {}}
	if rest <= 0.0:
		return out
	var dawns: int = int(floor(rest / Balance.DAY_LENGTH))
	out["dawns"] = dawns
	Game._ensure_flora()
	Fishery.ensure()
	# Что было до отдыха: по этому считается итог.
	var plants0: int = World.plants.size()
	var flora0: Array = Game.flora.duplicate()
	var was_grown: PackedByteArray = PackedByteArray()
	was_grown.resize(plants0)
	for i in plants0:
		var p0: Plant = World.plants[i] if is_instance_valid(World.plants[i]) else null
		was_grown[i] = 1 if p0 != null and p0.grown() else 0
	var fish0: float = _fish_total()
	var clock0: float = Game.game_time
	var farm: AwayFarm = AwayFarm.new()
	# Ростки света под лучами горелок (AwayLight): растут, пока в горелках горит топливо.
	var garden: AwayLight = AwayLight.new()
	Game.on_paper = true
	farm.begin()
	garden.begin()
	var light: float = Balance.DAY_LENGTH * (Balance.NIGHT_START - Balance.NIGHT_END)
	for k in dawns:
		if farm.crew.is_empty():
			_pass(Balance.DAY_LENGTH, farm, garden)
		else:
			farm.dawn()
			var t: float = 0.0
			while t < light - 0.001:
				var dt: float = minf(AwayFarm.STEP, light - t)
				_pass(dt, farm, garden)
				t += dt
				farm.work(t)
			farm.dusk()
			_pass(Balance.DAY_LENGTH - light, farm, garden)
		# Рассвет: ростки на лугах и колоски — сразу, руда — по кусочку после загрузки (весь мир
		# за кадр не просмотреть). Росток растёт оставшееся время.
		var from: int = World.plants.size()
		var key: int = Game.day_number * 1000 + 500 + k
		World.regrow_trees(key)
		World.regrow_wheat(key)
		farm.planted(from)
	_pass(rest - float(dawns) * Balance.DAY_LENGTH, farm, garden)
	out["farm"] = farm.end()
	out["light"] = garden.end()
	Game.on_paper = false
	out["ore"] = World.queue_rest_regrow(dawns, Game.day_number * 1000 + 500)
	# Растения вдали от хозяйства: плоды за весь отдых разом (саженец — с тех пор, как вырос).
	var tended: Dictionary = {}
	for i in farm.plants:
		tended[i] = true
	for i in World.plants.size():
		var p: Plant = World.plants[i] if is_instance_valid(World.plants[i]) else null
		if p == null or not p.alive:
			continue
		var info: Dictionary = Plant.info(p.kind)
		if not tended.has(i) and p.grown() and i < Game.flora.size():
			var adult: float = rest if p.born < 0.0 else clampf(Game.game_time - p.born - float(info["grow"]), 0.0, rest)
			var room: int = int(info["max"]) - int(Game.flora[i])
			var add: int = mini(room, int(floor(adult * WorldPack.regrow() / maxf(1.0, float(info["regrow"])))))
			if add > 0:
				Game.flora[i] = int(Game.flora[i]) + add
		if p.born >= 0.0:
			# Время посадки — назад на время отдыха, но не ниже нуля (planted_born): часы мира
			# тут ещё стоят на конце отдыха, поэтому счёт идёт от них.
			p.born = planted_born(p.born - rest, float(info["grow"]), clock0)
	Game.game_time = clock0
	Game._flora_dirty = true
	# Итог по растениям: кто вырос и каких плодов прибавилось. В итог идут плоды там, где игрок
	# уже бывал: про сад за туманом он не знает.
	var ripe: Dictionary = out["ripe"]
	for i in World.plants.size():
		var p: Plant = World.plants[i] if is_instance_valid(World.plants[i]) else null
		if p == null or not p.alive:
			continue
		if i < plants0 and was_grown[i] == 0 and p.grown():
			out["grown"] = int(out["grown"]) + 1
			p.queue_redraw()
		if i >= Game.flora.size():
			continue
		var more: int = int(Game.flora[i]) - (int(flora0[i]) if i < flora0.size() else 0)
		if more > 0 and World.is_explored(World.world_to_cell(p.global_position) + Vector2i(0, -1)):
			var item: int = int(Plant.info(p.kind)["item"])
			ripe[item] = int(ripe.get(item, 0)) + more
	# Бочки под открытым небом.
	for c in World.machines:
		var m = World.machines[c]
		if m is RainBarrel and is_instance_valid(m):
			out["water"] = int(out["water"]) + (m as RainBarrel).rest(rest)
	out["fish"] = int(floor(_fish_total() - fish0))
	return out


## Время посадки растения, прожившего отдых: born — когда оно посажено по часам мира now
## (может быть меньше нуля), grow — за сколько секунд вырастает.
##
## В минус время посадки уходить не должно. По нему посаженное отличают от дикого: born ≥ 0 —
## в сохранении растение остаётся, меньше нуля — это дерево генератора, и запись о нём, если
## генератор его тут не ставит, при загрузке пропускают (World.apply_plant_specs). Дерево,
## посаженное в первые минуты игры, после долгого отдыха уходило в минус — и со следующей
## загрузкой пропадало (v0.68.0). Поэтому выросшее становится «посаженным взрослым»
## (Plant.BORN_GROWN), а ростку, которому ещё расти, — время посадки ноль.
static func planted_born(born: float, grow: float, now: float = -1.0) -> float:
	if born >= 0.0:
		return born
	return Plant.BORN_GROWN if (Game.game_time if now < 0.0 else now) - born >= grow else 0.0


## Отдых идёт: dt секунд. Часы мира — вперёд, плоды на растениях хозяйства и рыба в водоёмах
## растут по закону игры (рыба — шагами не длиннее FISH_STEP). Пока есть росток света, которому
## может светить горелка, черви и горелки идут общими шагами не длиннее AwayLight.STEP: уголь,
## что червь донёс до сундука горелки, она берёт вовремя, а не через смену.
static func _pass(dt: float, farm: AwayFarm, garden: AwayLight = null) -> void:
	if dt <= 0.0:
		return
	Game.game_time += dt
	farm.grow(dt)
	var steps: int = maxi(1, int(ceil(dt / FISH_STEP)))
	for s in steps:
		Fishery.tick(dt / float(steps))
	if garden == null or not garden.active():
		farm.pets_pass(dt)
		return
	var t: float = 0.0
	while t < dt - 0.0001:
		var step: float = minf(AwayLight.STEP, dt - t)
		farm.pets_pass(step)
		garden.advance(step)
		t += step


## Рыба в водоёмах растёт шагами не длиннее стольких секунд (закон роста — не прямая).
const FISH_STEP: float = 30.0


static func _fish_total() -> float:
	var n: float = 0.0
	for e in Game.waters:
		n += float((e as Dictionary).get("fish", 0.0))
	return n


## Строки возвращения по итогу apply: первая — приветствие, дальше — что сделало хозяйство и что
## выросло. Строк после приветствия — не больше ROWS_MAX (карточка должна влезать в экран
## телефона): хозяйство — первым, оно и есть «запущенный процесс»; в хвосте — то, о чём игра
## скажет и так (руда доросла — строка в ленте).
static func lines(got: Dictionary, rest: float, flew: bool = false) -> Array:
	var out: Array = []
	var days: int = maxi(1, int(round(rest / Balance.DAY_LENGTH)))
	var head: String = Tr.s("Пока тебя не было, этот край отдохнул. Дней прошло: %d.") if flew \
			else Tr.s("С возвращением! Пока тебя не было, мир отдохнул. Дней прошло: %d.")
	out.append([head % days, IDs.I.NONE])
	out.append_array(farm_lines(got.get("farm", {}), int(got.get("dawns", 0))))
	out.append_array(light_lines(got.get("light", {})))
	out.append_array(world_lines(got))
	if out.size() == 1:
		out.append([Tr.s("Всё на месте и ждёт тебя."), IDs.I.NONE])
	return out.slice(0, ROWS_MAX + 1)


## Что выросло в самом мире (итог apply; пусто — мир не отдыхал): растения, плоды, вода в
## бочках, рыба, руда. Хозяйства тут нет: в сетевом мире у каждого игрока оно своё (NetAway).
static func world_lines(got: Dictionary) -> Array:
	return shown(world_packs(got))


## То же для Tr.pack: в сетевом мире карточку собирает хост, а читает вернувшийся (NetAway.packs).
static func world_packs(got: Dictionary) -> Array:
	var out: Array = []
	if int(got.get("grown", 0)) > 0:
		out.append([Tr.pack("Выросло растений: %d.", [int(got["grown"])]), IDs.I.SEED_APPLE])
	var ripe: Dictionary = got.get("ripe", {})
	if not ripe.is_empty():
		out.append([Tr.pack("Созрело: %s.", [_listed_pack(ripe)]), _top(ripe)])
	if int(got.get("water", 0)) > 0:
		out.append([Tr.pack("Дождь налил в бочки вёдер: %d.", [int(got["water"])]), IDs.I.BUCKET_WATER])
	if int(got.get("fish", 0)) > 0:
		out.append([Tr.pack("В озёрах прибавилось рыбы: %d.", [int(got["fish"])]), IDs.I.BUCKET_FISH])
	if bool(got.get("ore", false)):
		out.append([Tr.word("В шахтах подрастает руда — загляни."), IDs.I.CLAW_PICK])
	return out


## Строки карточки на языке игрока.
static func shown(rows: Array) -> Array:
	return rows.map(func(row: Array) -> Array: return [Tr.shown(String(row[0])), row[1]])


const RIPE_SHOWN: int = 3
## Сколько строк со значком в итоге возвращения, не больше (приветствие — сверх того).
const ROWS_MAX: int = 7


## Что сделало хозяйство, пока игрока не было (итог AwayFarm.end): что прибавилось в сундуках,
## сколько смен котики отработали из возможных, что с копилкой — и на чём хозяйство встало.
## Последнее — его «зов» (ADR-016, § 5.2): работа без хозяина не вечна, она упирается в конечное
## и ждёт. Упрёков нет: каждая такая строка говорит, что сделать, чтобы оно пошло дальше.
static func farm_lines(farm: Dictionary, dawns: int = 0) -> Array:
	var out: Array = []
	if farm.is_empty():
		return out
	var goods: Dictionary = farm.get("goods", {})
	if not goods.is_empty():
		out.append([Tr.s("В сундуках прибавилось: %s.") % _listed(goods), _top(goods)])
	var shifts: int = int(farm.get("shifts", 0))
	var caught: int = int(farm.get("caught", 0))
	var pay: int = int(farm.get("pay", 0))
	if shifts > 0:
		out.append([Tr.s("Котики (%d) отработали смен: %d из %d.") % [int(farm.get("crew", 0)), shifts,
				maxi(shifts, int(farm.get("crew", 0)) * dawns)], IDs.I.WORK_BASKET])
	# Черви: сколько рейсов (что принесли — уже в строке про сундуки: ящик червя — сундук).
	var worms: Array = farm.get("worms", [])
	var worm_trips: int = int(farm.get("worm_trips", 0))
	if worm_trips > 0:
		var busy: Array = worms.filter(func(w) -> bool: return int(w["trips"]) > 0)
		if busy.size() == 1:
			out.append([Tr.s("%s сходил в рейсы: %d.") % [String(busy[0]["name"]), worm_trips], IDs.I.WORM_BURROW])
		else:
			out.append([Tr.s("Черви сходили в рейсы: %d.") % worm_trips, IDs.I.WORM_BURROW])
	if caught > 0 and pay > 0:
		out.append([Tr.s("Копилка: улов рыбаков +%d, зарплата −%d.") % [caught, pay], IDs.I.FISH_PAIL])
	elif pay > 0:
		out.append([Tr.s("На зарплату из копилки ушло рыбок: %d.") % pay, IDs.I.FISH_PAIL])
	# На чём встали черви: голоден — первым, это главный их зов.
	for w in worms:
		if int(w["why"]) == WormBurrow.Why.HUNGRY:
			out.append([Tr.s("%s проголодался и уснул — положи лакомства в кормушку.") % String(w["name"]),
					IDs.I.WORM_FEEDER])
			break
	for w in worms:
		if int(w["why"]) == WormBurrow.Why.BOX_FULL:
			out.append([Tr.s("Ящик червя полон — разгрузи его."), IDs.I.REQUEST_BOX])
			break
	for w in worms:
		if bool(w["grew"]):
			out.append([Tr.s("%s подрос — теперь носит больше!") % String(w["name"]), IDs.I.WORM_SCALE])
			break
	if int(farm.get("idle", 0)) > 0:
		out.append([Tr.s("В копилке кончились рыбки — положи ещё, и котики продолжат."), IDs.I.FISH_PAIL])
	if bool(farm.get("full", false)):
		out.append([Tr.s("Сундуки полны — поставь ещё сундук."), IDs.I.CHEST])
	if bool(farm.get("pail_full", false)):
		out.append([Tr.s("Копилки полны — забери рыбки."), IDs.I.FISH_PAIL])
	if int(farm.get("short", IDs.I.NONE)) != IDs.I.NONE:
		out.append([Tr.s("Мастеру не хватило: %s.") % Tr.lower(Tr.s(DB.item_name(int(farm["short"])))), int(farm["short"])])
	if bool(farm.get("done", false)):
		out.append([Tr.s("Заказы в ящиках набраны — котики ждут новых."), IDs.I.ORDER_BOX])
	return out


## Что выросло под лучами горелок, пока игрока не было (итог AwayLight.end): цветки раскрылись —
## это зов «сорви лепестки»; росток рос и остался без луча — зов «подложи топлива». Упрёков
## нет: росток не вянет и ждёт. Других новостей о ростках нет — одно слово о том, что они
## подросли: это и есть «запущенный процесс».
static func light_lines(light: Dictionary) -> Array:
	var out: Array = []
	if light.is_empty():
		return out
	var opened: int = int(light.get("opened", 0))
	var starved: int = int(light.get("starved", 0))
	if opened > 0:
		out.append([Tr.s("Раскрылось цветков света: %d — сорви лепестки.") % opened, IDs.I.LIGHT_BUD])
	if starved > 0:
		out.append([Tr.s("Росток света ждёт луч: в горелке кончилось топливо."), IDs.I.BURNER])
	if opened <= 0 and starved <= 0 and int(light.get("growing", 0)) > 0:
		out.append([Tr.s("Ростки света подросли под лучом."), IDs.I.LIGHT_BUD])
	return out


## «яблоко × 20, вишня × 20, колосок × 12, и ещё»: что больше — раньше, не больше RIPE_SHOWN видов.
static func _listed(counts: Dictionary) -> String:
	return Tr.shown(_listed_pack(counts))


static func _listed_pack(counts: Dictionary) -> String:
	var ids: Array = _sorted(counts)
	var parts: Array = []
	for id in ids.slice(0, RIPE_SHOWN):
		parts.append(Tr.pack("%s × %d", [Tr.word(DB.item_name(int(id)), true), int(counts[id])]))
	if ids.size() > RIPE_SHOWN:
		parts.append(Tr.word("и ещё"))
	return Tr.join(parts)


## Предмет, которого в списке больше всего, — он значок строки.
static func _top(counts: Dictionary) -> int:
	return int(_sorted(counts)[0])


static func _sorted(counts: Dictionary) -> Array:
	var ids: Array = counts.keys()
	ids.sort_custom(func(a, b) -> bool:
		return int(counts[a]) > int(counts[b]) or (int(counts[a]) == int(counts[b]) and int(a) < int(b)))
	return ids


## Руда доросла (World.take_rest_regrow): строка в ленту с числами по видам.
static func ore_line(added: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for tid in World.REGROW_ORES:
		var n: int = int(added.get(tid, 0))
		if n > 0:
			parts.append("%s + %d" % [Tr.lower(Tr.s(DB.tile_name(tid))), n])
	return "" if parts.is_empty() else Tr.s("Пока тебя не было, в шахтах подросло: %s.") % ", ".join(parts)


## Что хозяйство crew (AwayFarm.own_crew) обещает сделать без хозяина — частью строки паузы.
## "" — рыбок в копилках нет ни на одну смену (или места стоят вне зон копилок). Срок выбирает
## игрок — тем, сколько рыбок оставил: «хватит на 5 из 12 смен». С рыбаком число не называем:
## его улов тоже идёт в копилку, и хватит на дольше.
static func crew_promise(crew: Array) -> String:
	var owners: Dictionary = {}
	var payable: int = 0
	var fisher: bool = false
	for m in crew:
		var w: Workplace = m
		if w.linked_pail() == null:
			continue
		payable += 1
		owners[w.owner_uid] = true
		fisher = fisher or w is WorkRod
	var fish: int = 0
	for uid in owners.keys():
		fish += FishPail.treasury(int(uid))
	if payable <= 0 or fish < Balance.WORKER_PAY:
		return ""
	var lasts: int = mini(Balance.AWAY_MAX_DAYS, int(fish / (payable * Balance.WORKER_PAY)))
	if fisher or lasts <= 0:
		return Tr.s("котики поработают за рыбки из копилки")
	return Tr.s("котики поработают (рыбок хватит на %d из %d смен)") % [lasts, Balance.AWAY_MAX_DAYS]


## Что черви pets (AwayFarm.pets_of_world) обещают сделать без хозяина — частью строки паузы:
## «Буся сходит в рейсы (лакомств: 8)». Запас — кормушки и сундуки, из которых их кормят
## заводной котик или раздатчик (WormFeeder.stock_ahead); общую кормушку считаем один раз.
## "" — лакомств нет или червям некуда носить.
static func pets_promise(pets: Array) -> String:
	var feeders: Dictionary = {}
	var treats: int = 0
	var names: PackedStringArray = PackedStringArray()
	for b in pets:
		var home: WormBurrow = b
		# Стоит не из-за еды (нет ящика, ящик полон, груза хватает, образец не по зубам) —
		# лакомства ему сейчас не помогут: не обещаем.
		if home.state == WormBurrow.St.WAIT:
			continue
		var feeder: WormFeeder = home.linked_feeder()
		if feeder == null or home.linked_box() == null:
			continue
		if not feeders.has(feeder.get_instance_id()):
			feeders[feeder.get_instance_id()] = true
			treats += feeder.stock_ahead()
		names.append(home.worm_name())
	if treats <= 0 or names.is_empty():
		return ""
	if names.size() == 1:
		return Tr.s("%s сходит в рейсы (лакомств: %d)") % [names[0], treats]
	return Tr.s("черви сходят в рейсы (лакомств: %d)") % treats


## Что вырастет и кто поработает, пока игрока нет, — строкой для паузы. Пусто — расти нечему
## (или мир не из тех, что отдыхают). Только то, что и правда случится: обещать лишнего нельзя.
static func preview() -> String:
	if not Net.is_authority() or Game.creative or Game.in_mission():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	# Хозяйство: котики работают за рыбки из копилки. Рыбок нет ни на одну смену — говорим
	# это отдельно: до ухода ещё можно положить.
	var crew: Array = AwayFarm.own_crew()
	var fed: bool = false
	var promise: String = crew_promise(crew)
	if promise != "":
		fed = true
		parts.append(promise)
	# Черви: рейсов — на сколько лакомств оставлено.
	var pets: Array = AwayFarm.pets_of_world()
	var trips_ahead: String = pets_promise(pets)
	if trips_ahead != "":
		parts.append(trips_ahead)
	var saplings: int = 0
	var unripe: bool = false
	for i in World.plants.size():
		var p: Plant = World.plants[i] if is_instance_valid(World.plants[i]) else null
		if p == null or not p.alive:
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
		if m is RainBarrel and is_instance_valid(m) and (m as RainBarrel).sky and RainBarrel.rate(World.biome) > 0.0 \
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
	# Ростки света под лучом горелки: растут, пока в ней горит топливо (коллектор без хозяина
	# не светит — про такие не обещаем).
	var lit_buds: int = AwayLight.promised()
	if lit_buds > 0:
		parts.append(Tr.s("подрастут ростки света, пока в горелке есть топливо"))
	var line: String = "" if parts.is_empty() else Tr.s("Пока тебя нет, мир не замрёт: %s.") % ", ".join(parts)
	# Одна просьба за раз: пустая копилка — про неё; иначе — пустая кормушка червя, которому
	# есть куда носить; иначе — росток света, которому никто не светит.
	var asked: bool = false
	if not crew.is_empty() and not fed:
		line = (line + " " + Tr.s("Копилка пуста: положи рыбок — и котики будут работать без тебя.")).strip_edges()
		asked = true
	elif trips_ahead == "":
		for b in pets:
			var home: WormBurrow = b
			if home.state == WormBurrow.St.SLEEP and home.why == WormBurrow.Why.HUNGRY:
				line = (line + " " + Tr.s("Кормушка пуста: положи лакомства — и %s будет ходить в рейсы без тебя.")
						% home.worm_name()).strip_edges()
				asked = true
				break
	if not asked and lit_buds <= 0:
		for b in AwayLight.buds_of_world():
			if (b as LightBud).lit == 0:
				line = (line + " " + Tr.s("Росток света в темноте: посвети на него горелкой — и он будет расти без тебя.")).strip_edges()
				break
	return line

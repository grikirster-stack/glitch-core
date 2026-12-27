class_name ArcGoal
extends RefCounted
## Следующее действие ради дуги Радужного ядра для карточки «Сейчас» (docs/rocket.md): сделать
## горелку → поставить у ядра → положить топливо → включить → повернуть. Спрашивает Voyage.card, пока
## ядро у котолёта ждёт шесть дуг.
##
## Прогон 23.12.2026: груз сдан, котолёт стоит, ядро поставлено — и карточка сразу «Зажги красную дугу ·
## луч горелки с углём», а горелки у котика нет. Что её сделать, из чего, куда поставить и как
## повернуть, не говорил никто; стрелка стояла на ядре.
##
## Смешанные дуги — двумя горелками прямо в ядро: оно складывает лучи, что пришли разом
## (Beams._deliver). Смеситель тоже годится, но его чертёж ещё надо найти.

## Горелка дальше стольких клеток от ядра — чужая этому делу (стережёт лагерь): её не трогаем, если
## только луч её уже не в ядре.
const NEAR: int = 8
## Сундук дальше стольких клеток от ядра карточка не вспоминает.
const CHEST_CELLS: int = 40
## Котик ниже ядра больше чем на столько клеток — он в шахте: топливо просим сразу на все дуги
## этого цвета. За кристаллом до 76 клеток вниз, а нужен он трём дугам — иначе три спуска.
const MINE_CELLS: int = 12

## Топливо цвета: [предмет, «накопай», «положи», сколько его нужно на смесь]. Уголь горит 22 с, медная
## руда — 15: с одной штукой первая горелка гаснет, пока котик заряжает и крутит вторую.
const FUEL: Dictionary = {
	Beams.R: [IDs.I.COAL, "Накопай уголь", "Положи уголь в горелку", 2],   # i18n: таблица
	Beams.G: [IDs.I.COPPER_ORE, "Накопай медную руду", "Положи медную руду в горелку", 3],   # i18n: таблица
	Beams.B: [IDs.I.CRYSTAL, "Накопай кристалл в глубине", "Положи кристалл в горелку", 1],   # i18n: таблица
}


## Шаг героя p к дуге arc (бит Game.CORE_ARC_COLOR): {text, icon, at, detail}, у добычи ещё have и need.
## {} — сказать нечего: лучи уже в ядре.
static func step(p, arc: int) -> Dictionary:
	if p == null or not is_instance_valid(p) or p.get("inv") == null or arc < 0 or arc > 5:
		return {}
	var mask: int = Game.CORE_ARC_COLOR[arc]
	var core_at: Vector2 = World.cell_to_world(Game.core_cell)
	var spare: Array = _burners()
	var used: Array = []
	var missing: Array = []
	for color in FUEL:
		if (mask & int(color)) == 0:
			continue
		var fits: Array = spare.filter(func(b) -> bool: return color_in(b) == int(color))
		if fits.is_empty():
			missing.append(int(color))
			continue
		var pick: Burner = _first(fits, _hits)
		used.append(pick)
		spare.erase(pick)
	if spare.size() < missing.size():
		return _burner_step(p, arc, not used.is_empty(), core_at)
	# Смеси нужны два огня сразу: сначала всё топливо в рюкзак, потом заряжать — иначе, пока котик
	# копает медь, уголь в первой горелке догорит.
	for color: int in missing:
		var fetch: Dictionary = _fetch_step(p, arc, color)
		if not fetch.is_empty():
			return fetch
	if not missing.is_empty():
		# Первой — горелку, что светит в ядро другим цветом: сменил топливо, и лишний луч погас.
		var fuel: Array = FUEL[missing[0]]
		return {"text": fuel[2], "icon": fuel[0], "at": _first(spare, _hits).global_position,
				"detail": _how(arc, "возьми топливо в лапу и нажми E у горелки")}   # i18n: таблица
	for b: Burner in used:
		if not b.enabled:
			return {"text": "Включи горелку", "icon": IDs.I.BURNER, "at": b.global_position,   # i18n: таблица
					"detail": _how(arc, "нажми E у горелки пустой лапой")}   # i18n: таблица
	for b: Burner in used:
		if not _hits(b):
			return _aim_step(b)
	for b: Burner in spare:
		if b.burning() and _hits(b) and (int(b.color) & mask) == 0:
			return {"text": "Выключи лишнюю горелку", "icon": IDs.I.BURNER, "at": b.global_position,   # i18n: таблица
					"detail": _how(arc, "нажми E у горелки пустой лапой")}   # i18n: таблица
	return {}


## Котик у ядра, и дело за горелкой: зарядить, включить, повернуть. Топлива в ней на считаные секунды, поэтому
## в это время карточка никуда больше не зовёт (Voyage.card).
static func at_work(p, step: Dictionary) -> bool:
	return step.has("at") and World.machines.get(World.world_to_cell(step["at"])) is Burner \
			and _far(World.world_to_cell(p.global_position)) <= NEAR


## Чем горит или заряжена горелка (маска Beams; 0 — пустая).
static func color_in(b: Burner) -> int:
	if b.burn_left > 0.0 and b.color != 0:
		return b.color
	return Burner.color_of(int(b.fuel[0][0])) if not b.fuel.is_empty() else 0


## Горелки этого дела: у ядра или уже светят в него — ближние первыми. Ту, что растит росток света, не
## зовём: заберёшь её к ядру — росток в темноте, и карточка посылала бы котика туда и обратно.
static func _burners() -> Array:
	var out: Array = []
	for c in World.machines:
		var b: Burner = World.machines[c] as Burner
		if b == null or not is_instance_valid(b):
			continue
		if _hits(b) or (_by_core(b) and LightBud.of(b) == null):
			out.append(b)
	out.sort_custom(func(a: Burner, b: Burner) -> bool: return _far(a.cell) < _far(b.cell))
	return out


## Стоит у ядра, и её можно переставить.
static func _by_core(b: Burner) -> bool:
	return not b.permanent and _far(b.cell) <= NEAR


## Рядом с ядром горелка есть, но она растит росток света.
static func _grower_by_core() -> bool:
	for c in World.machines:
		var b: Burner = World.machines[c] as Burner
		if b != null and is_instance_valid(b) and _by_core(b) and not _hits(b) and LightBud.of(b) != null:
			return true
	return false


## Занята ли горелка дугами: они ещё нужны, а она светит в ядро или смотрит на него. Ростку света карточка
## такую не предлагает (Knock).
static func busy(b: Burner) -> bool:
	if Game.core_cell.x < 0 or (Game.arc_need() & ~Game.core_arcs) == 0:
		return false
	var ahead: MachineBase = b.aimed_at()
	return _hits(b) or (ahead != null and ahead.cell == Game.core_cell)


static func _far(c: Vector2i) -> int:
	return maxi(absi(c.x - Game.core_cell.x), absi(c.y - Game.core_cell.y))


## Доходит ли луч горелки до ядра — прямо или через зеркала.
static func _hits(b: Burner) -> bool:
	return World.beams != null and World.beams.sources_of(Game.core_cell).has(b)


static func _first(list: Array, better: Callable) -> Burner:
	for b in list:
		if better.call(b):
			return b
	return list[0]


static func _how(arc: int, how: String) -> String:
	return Tr.f("{arc} дуга: {how}", {"arc": Tr.s(Game.ARC_TITLE[arc]), "how": Tr.s(how)})


## Горелки не хватает: поставить готовую, поднять с земли, взять из сундука, сделать.
static func _burner_step(p, arc: int, second: bool, core_at: Vector2) -> Dictionary:
	var item: int = IDs.I.BURNER
	if p.inv.count_of(item) > 0:
		return {"text": "Поставь горелку у ядра", "icon": item, "at": core_at,   # i18n: таблица
				"detail": _how(arc, "рядом с ядром или в один ряд с ним")}   # i18n: таблица
	var lost: Dictionary = FarmGoal._lost(p, item)
	if not lost.is_empty():
		return lost.merged({"icon": item})
	var chest: Dictionary = _chest_step(item, arc)
	if not chest.is_empty():
		return chest
	var why: String = "её луч зажигает дуги ядра"   # i18n: таблица
	if second or arc > 2:
		why = "нужны две горелки — ядро смешает их лучи"   # i18n: таблица
	elif _grower_by_core():
		why = "горелка рядом растит росток — ядру нужна своя"   # i18n: таблица
	return Game.burner_step_for(false, false, 0, p.inv.count_of(IDs.I.STONE), p.inv.count_of(IDs.I.CLAY)) \
			.merged({"detail": _how(arc, why)})


## Топлива цвета color в рюкзаке мало: взять из сундука или накопать ({} — хватает).
static func _fetch_step(p, arc: int, color: int) -> Dictionary:
	var item: int = FUEL[color][0]
	var need: int = _fuel_of(arc, color)
	var have: int = p.inv.count_of(item)
	var short: bool = have < need
	if _in_mine(p):
		need = fuel_left(color)
	if have >= need:
		return {}
	var chest: Dictionary = _chest_step(item, arc) if short else {}
	if not chest.is_empty():
		return chest
	return {"text": FUEL[color][1], "icon": item, "have": have, "need": need, "at": OreGoal.aim_at(p, item),
			"detail": _how(arc, OreGoal.words(p, item))}


## Сколько топлива цвета color просит дуга arc (0 — в ней нет такого цвета).
static func _fuel_of(arc: int, color: int) -> int:
	if (Game.CORE_ARC_COLOR[arc] & color) == 0:
		return 0
	return FUEL[color][3] if arc > 2 else 1


## Сколько топлива этого цвета нужно на все дуги, что ещё не горят.
static func fuel_left(color: int) -> int:
	var sum: int = 0
	for arc in 6:
		if (Game.arc_need() & ~Game.core_arcs & (1 << arc)) != 0:
			sum += _fuel_of(arc, color)
	return sum


## Котик в шахте под ядром — поднимется, и карточка поведёт зажигать с тем, что накопал.
static func _in_mine(p) -> bool:
	return World.world_to_cell(p.global_position).y - Game.core_cell.y > MINE_CELLS


## Вещь лежит в сундуке неподалёку — взять оттуда ({} — не лежит).
static func _chest_step(item: int, arc: int) -> Dictionary:
	var c: Vector2i = Game.voyage.chest_with(item, World.cell_to_world(Game.core_cell))
	if c.x < 0 or _far(c) > CHEST_CELLS:
		return {}
	return {"text": "%s · %s" % [Tr.s("Возьми из сундука"), Tr.s(DB.item_name(item))], "icon": item,
			"at": World.cell_to_world(c), "detail": _how(arc, Game.ARC_HOW_SHORT[arc])}


## Луч мимо ядра: горелка не в ряд с ним — переставить; носик в сторону — повернуть; смотрит, а не
## достаёт — на пути другая постройка или блоки. {} — путь чист: лучи пересчитают в следующем кадре.
static func _aim_step(b: Burner) -> Dictionary:
	var to: Vector2i = Game.core_cell - b.cell
	var out: Dictionary = {"icon": IDs.I.BURNER, "at": b.global_position}
	if to.x != 0 and to.y != 0 and absi(to.x) != absi(to.y):
		return out.merged({"text": "Переставь горелку",   # i18n: таблица
				"detail": Tr.s("Луч идёт прямо или наискосок — поставь её в один ряд с ядром")})
	if Beams.DIR[b.dir & 7] != to.sign():
		return out.merged({"text": "Поверни горелку к ядру",   # i18n: таблица
				"detail": Tr.s("Щёлкай по горелке правой кнопкой мыши, пока луч не попадёт в ядро")})
	var ahead: MachineBase = b.aimed_at()
	if ahead != null:
		return {} if ahead.cell == Game.core_cell else out.merged({"text": "Переставь горелку",   # i18n: таблица
				"detail": Tr.s("На пути луча другая постройка: поставь горелку с другой стороны")})
	return out.merged({"text": "Убери блоки перед лучом",   # i18n: таблица
			"detail": Tr.s("Между горелкой и ядром должно быть пусто")})

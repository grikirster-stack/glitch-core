class_name Graves
extends RefCounted
## Могилки (хотелка детей): где погиб герой, остаётся котячья могилка — и у каждого
## места своя. Вид собирается из самого места: на лугу — камень с цветами, в снегу —
## камень в снежной шапке, в грибном лесу — грибок, в пещере — горка камней с кристаллом,
## у лавы — обугленный камень с огоньком, в глубине — обсидиан с жаркими трещинами, на
## дне озера — ракушка с пузырьками, в Мурграде — деревянный крестик, у лагеря —
## табличка станции; в Горах — серый камень под снежной шапкой, в Адском краю — базальт
## с тлеющими трещинами и искрами, в Городе — гранит на кирпичном постаменте. Форма (круглая, крест, обелиск, лапка, сердце, рыбка), гравировка,
## украшение (свечка, рыбья косточка, клубок, мышка, миска молока, колокольчик) и
## бантик цвета котика — по хэшу клетки, ника и смены: двух одинаковых не бывает.
## Надпись: ник, где и почему, смена и сколько жизней из девяти осталось.
##
## Записи живут в мире (World.graves, сохранение и снимок входа), ставит их тот, кто
## считает урон (одиночная, хост), клиентам — Msg.GRAVES. По E — прочитать надпись,
## с цветком в руке — положить цветок.
##
## Перенести (#1528, просьба владельца): X по могилке — котик берёт её в лапы (в записи
## «lift» — ник того, кто несёт), X по земле — ставит на новое место. Вид и надпись — по
## новому месту, цветы и жизни — прежние. Мешок с хотбаром лежит, где упал: это вещи, а не
## могилка. В игре по сети переносят только свою могилку. Котик упал или ушёл из игры с
## могилкой в лапах — она встаёт там, где он был; в файл мира «lift» не пишется.
##
## Землю под могилкой выкопали — она опускается на дно ямы (fall_to, World._graves_fall):
## раньше камень оставался висеть над ямой. Упал второй раз там же — вторая могилка встаёт
## рядом с первой, а не в ту же клетку (beside).

const MAX: int = 32
const REACH: float = 30.0
## Перенос: на сколько клеток могилка опускается до земли, когда её ставят в воздух (ground_at).
const FALL: int = 4
## На сколько клеток вбок ищется место, когда в клетке уже стоит другая могилка (beside).
const BESIDE: int = 3
const MAX_FLOWERS: int = 6
const SHAPES: Array = ["round", "cross", "obelisk", "paw", "heart", "fish"]
const ENGRAVE: Array = ["paw", "fish", "heart", "nine", "star", "moon"]
const DECOR: Array = ["candle", "fishbone", "yarn", "mouse", "milk", "bell", "none"]
const KINDS: Array = ["meadow", "snow", "mushroom", "cave", "deep", "water", "lava", "village", "camp",
		"peak", "ash", "city", "forest", "bones"]

## Заголовок и причина надписи — ключи: в записи могилки лежит только вид и причина, текст
## собирает показ на языке игрока (epitaph).
# i18n: таблица
# TRANSLATORS: заголовок надписи на могилке котика, %s — ник: «Здесь прилёг котик Мурзик»
const TITLES: Array = ["Здесь прилёг котик %s", "Тут отдыхает %s", "Здесь бывал котик %s", "Мур. Здесь %s"]
# i18n: таблица
# TRANSLATORS: почему котик упал без сил — шутливая строка на могилке
const CAUSES: Dictionary = {
	"fall": ["Полетать без крыльев не вышло.", "«Высоко!» — и прыг.", "Где земля? Нашлась."],
	"lava": ["Горячая ли лава? Горячая!", "Лапки у лавы погрелись. Перегрелись."],
	"drown": ["Рыбка пряталась слишком глубоко.", "Под водой не подышишь."],
	"shadow": ["Тени застали в темноте. Носи фонарик!", "Горелка не успела загореться."],
	"ninja": ["Звёздочка ниндзя — прямо в нос.", "Ниндзя были быстрее."],
	"worm": ["Встреча с Большим червём. Червь победил.", "Ямка вышла прямо в пасть червю."],
	"giant": ["Большого Мура за хвост не дёргают.", "Большой Мур проснулся не в духе."],
	"": ["Просто очень хотелось спать.", "На рыбалке. Скоро вернётся!"],
}


## Новая запись могилки для героя, погибшего в pos. {} — некуда поставить.
static func make(pos: Vector2, nick: String, coat: int, day: int, cause: String) -> Dictionary:
	var c: Vector2i = World.world_to_cell(pos)
	var water: bool = World.get_tile(c.x, c.y) == IDs.T.WATER
	var found: bool = false
	for k in 60:
		if c.y + 1 >= World.H - 3:
			break
		if DB.tile_solid(World.get_tile(c.x, c.y + 1)) and not DB.tile_solid(World.get_tile(c.x, c.y)):
			found = true
			break
		c.y += 1
	if not found:
		return {}
	c = beside(c)
	water = water or World.get_tile(c.x, c.y) == IDs.T.WATER
	var deaths: int = 0
	for g in World.graves:
		if String(g.get("nick", "")) == nick:
			deaths += 1
	var rec: Dictionary = {"x": c.x, "y": c.y, "nick": nick.substr(0, 24), "coat": coat, "day": day,
			"cause": cause, "flowers": 0, "life": deaths + 1}
	rec["kind"] = kind_at(c, water, cause)
	rec["seed"] = absi(hash([c.x, c.y, World.world_seed, nick, day, deaths]))
	rec["depth"] = maxi(0, c.y - World.surface[clampi(c.x, 0, World.W - 1)])
	return rec


## Вид могилки по месту: вода, лава, деревня, лагерь, глубина, биом.
static func kind_at(c: Vector2i, water: bool, cause: String) -> String:
	if water:
		return "water"
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			if World.get_tile(c.x + dx, c.y + dy) == IDs.T.LAVA:
				return "lava"
	if cause == "lava":
		return "lava"
	var top: int = World.surface[clampi(c.x, 0, World.W - 1)]
	var near_top: bool = c.y <= top + 2
	if near_top and World.village_cell.x >= 0 and absi(c.x - World.village_cell.x) <= World.VILLAGE_HALF:
		return "village"
	if near_top and absi(c.x - World.W / 2) <= 18:
		return "camp"
	if c.y > top + 3:
		return "deep" if World.biome_at(c.x, c.y) >= 2 else "cave"
	match World.biome:
		Biomes.SNOW:
			return "snow"
		Biomes.MUSHROOM:
			return "mushroom"
		Biomes.MOUNTAINS:
			return "peak"
		Biomes.HELL:
			return "ash"
		Biomes.CITY:
			return "city"
		Biomes.FOREST:
			return "forest"
		Biomes.BONES:
			return "bones"
	return "meadow"


## Выбор из списка по хэшу записи (salt — свой поток на каждую черту).
static func pick(rec: Dictionary, arr: Array, salt: int):
	var h: int = absi(hash([int(rec.get("seed", 0)), salt]))
	return arr[h % arr.size()]


static func place_name(rec: Dictionary) -> String:
	return Tr.shown(place_pack(rec))


## То же для Tr.pack.
static func place_pack(rec: Dictionary) -> String:
	match String(rec.get("kind", "")):
		"water":
			return Tr.word("На дне озера")
		"lava":
			return Tr.word("У самой лавы")
		"village":
			return Tr.word("В Мурграде")
		"camp":
			return Tr.word("У лагеря")
		"cave":
			return Tr.pack("В пещере, %s под землёй", [cells_word(int(rec.get("depth", 0)))])
		"deep":
			return Tr.pack("В глубине у лавы, %s вниз", [cells_word(int(rec.get("depth", 0)))])
		"snow":
			return Tr.word("В снегах")
		"mushroom":
			return Tr.word("В грибном лесу")
		"peak":
			return Tr.word("В горах")
		"ash":
			return Tr.word("В Адском краю")
		"city":
			return Tr.word("В Городе котиков")
		"forest":
			return Tr.word("В Ёлочном лесу")
		"bones":
			return Tr.word("В Костяном краю")
	return Tr.word("На лугу")


## «1 клетка», «3 клетки», «12 клеток».
static func cells(n: int) -> String:
	return "%d %s" % [n, Tr.n(n, ["клетка", "клетки", "клеток"])]


## То же для Tr.pack: канат натянул друг, а длину он прочтёт на своём языке.
static func cells_word(n: int) -> String:
	return Tr.pack("%d %s", [n, Tr.plural(n, ["клетка", "клетки", "клеток"])])


## Надпись: заголовок, почему, где и когда, жизни.
static func epitaph(rec: Dictionary) -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	for line in epitaph_pack(rec):
		lines.append(Tr.shown(line))
	return lines


## То же для Tr.pack: надпись читает и герой клиента, а собирает её хост.
static func epitaph_pack(rec: Dictionary) -> Array:
	var cause: String = String(rec.get("cause", ""))
	var lines: Array = []
	lines.append(Tr.pack(String(pick(rec, TITLES, 1)), [String(rec["nick"]) if rec.has("nick") else Tr.word("котик")]))   # i18n: таблица
	lines.append(Tr.word(String(pick(rec, CAUSES.get(cause, CAUSES[""]), 2))))
	lines.append(Tr.pack("%s. День %d.", [place_pack(rec), int(rec.get("day", 1))]))
	var left: int = 9 - posmod(int(rec.get("life", 1)) - 1, 9) - 1
	lines.append(Tr.pack("Жизней осталось: %d из 9. Мяу!", [left]) if left > 0 else
			Tr.word("Это была девятая жизнь — котики считают заново!"))
	var fl: int = int(rec.get("flowers", 0))
	if fl > 0:
		lines.append(Tr.pack("Цветов принесли: %d", [fl]))
	return lines


## Клетка, куда встанет могилка у клетки c под курсором: навели на сам блок земли — на него
## сверху; навели в воздух — вниз до земли, не дальше FALL клеток. Клетка свободна: ни блока,
## ни постройки, ни другой могилки. (−1, −1) — поставить некуда.
static func ground_at(c: Vector2i) -> Vector2i:
	if c.x < 1 or c.x >= World.W - 1 or c.y < 2:
		return Vector2i(-1, -1)   # за краем мира могилке не место: такую запись не примет sanitize
	var at: Vector2i = c
	if _taken(at):
		at = c + Vector2i(0, -1)
		if _taken(at):
			return Vector2i(-1, -1)
	for _k in FALL + 1:
		if at.y + 1 >= World.H - 3:
			break
		if DB.tile_solid(World.get_tile(at.x, at.y + 1)):
			return at
		at.y += 1
		if _taken(at):
			break
	return Vector2i(-1, -1)


static func _taken(c: Vector2i) -> bool:
	return DB.tile_solid(World.get_tile(c.x, c.y)) or World.machines.has(c) or _grave_at(c)


## Стоит ли в клетке c могилка (та, что в лапах, — не в счёт).
static func _grave_at(c: Vector2i) -> bool:
	for g in World.graves:
		if int(g["x"]) == c.x and int(g["y"]) == c.y and not g.has("lift"):
			return true
	return false


## Клетка c, а если в ней уже стоит другая могилка — свободная рядом, на той же земле, не дальше
## BESIDE клеток и не за стеной. Рядом негде — та же клетка. Две могилки в одной клетке закрывали
## друг друга: прочитать, положить цветок и забрать можно было только первую.
static func beside(c: Vector2i) -> Vector2i:
	if not _grave_at(c):
		return c
	var shut: Dictionary = {}   # в эту сторону стена — дальше не смотреть
	for step in range(1, BESIDE + 1):
		for side in [1, -1]:
			var at: Vector2i = c + Vector2i(side * step, 0)
			if shut.has(side) or at.x < 1 or at.x >= World.W - 1:
				continue
			if World.is_solid_cell(at):
				shut[side] = true
			elif World.is_solid_cell(at + Vector2i.DOWN) and not _taken(at):
				return at
	return c


## Куда опустится могилка из клетки c, когда землю под ней убрали: вниз до первого пола. Земля на
## месте или саму клетку застроили — та же клетка; дна нет — тоже.
static func fall_to(c: Vector2i) -> Vector2i:
	if World.is_solid_cell(c + Vector2i.DOWN) or World.is_solid_cell(c):
		return c
	var at: Vector2i = c + Vector2i.DOWN
	while not World.is_solid_cell(at + Vector2i.DOWN):
		at.y += 1
		if at.y + 1 >= World.H:
			return c
	return beside(at)


## Можно ли герою с ником nick переносить могилку rec: в своей игре — любую (и ту, что
## осталась от гостя или от прежнего ника), в игре по сети — только свою.
static func may_move(rec: Dictionary, nick: String) -> bool:
	return not Net.is_online() or String(rec.get("nick", "")) == nick


## Могилка rec встала в клетку c: вид места, глубина и место в надписи — новые.
static func move_to(rec: Dictionary, c: Vector2i) -> void:
	rec["x"] = c.x
	rec["y"] = c.y
	rec["kind"] = kind_at(c, World.get_tile(c.x, c.y) == IDs.T.WATER, String(rec.get("cause", "")))
	rec["depth"] = maxi(0, c.y - World.surface[clampi(c.x, 0, World.W - 1)])
	rec.erase("lift")


## Проверить запись из сети или файла: {} — мусор.
static func sanitize(v) -> Dictionary:
	if not (v is Dictionary):
		return {}
	var d: Dictionary = v
	for k in ["x", "y", "seed", "day", "coat", "flowers", "life"]:
		if not (d.get(k) is int):
			return {}
	if not (d.get("nick") is String) or not (d.get("kind") is String) or not KINDS.has(String(d["kind"])):
		return {}
	var x: int = int(d["x"])
	var y: int = int(d["y"])
	if x < 0 or y < 0 or x >= World.W or y >= World.H:
		return {}
	var out: Dictionary = {"x": x, "y": y, "nick": String(d["nick"]).substr(0, 24), "coat": clampi(int(d["coat"]), 0, 15),
			"day": maxi(1, int(d["day"])), "cause": String(d.get("cause", "")).substr(0, 12),
			"kind": String(d["kind"]), "seed": int(d["seed"]), "flowers": clampi(int(d["flowers"]), 0, MAX_FLOWERS),
			"life": maxi(1, int(d["life"])), "depth": int(d.get("depth", 0))}
	# Кто несёт могилку (ник): едет по сети; в файл мира не пишется (World.save_state).
	if d.get("lift") is String and String(d["lift"]) != "":
		out["lift"] = String(d["lift"]).substr(0, 24)
	return out

extends ScenarioBase
## Карточка говорит, где руда (OreGoal): виденная жила — стрелка, не виденная — глубина (docs/rocket.md).
## Замер 23.12.2026: до кристалла синей дуги в пяти мирах из восьми больше 60 клеток, а карточка
## знала одно слово — «в глубине».
##  * на траве — «жилы — с глубины N, ты на 0», ниже — счёт растёт, на месте — «копай вбок»;
##  * жила в тумане — о ней ни слова; открыл туман — стрелка; выкопал — к следующей или снова глубина;
##  * жила в фундаменте Мурграда (копать нельзя) — не цель: стрелка к той, что дальше, но берётся;
##    под фундаментом — тоже, пока он между ней и котиком: «копай вбок», обошёл — стрелка;
##  * груз котолёта и топливо дуги ведут одинаково; поиск — быстрый;
##  * кристалл нужен трём дугам: в шахте карточка просит сразу три, у ядра — ведёт зажигать.

const ORES: Array = [IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.IRON_ORE, IDs.I.CRYSTAL]


func run() -> void:
	player.invuln = 1.0e9
	var pos0: Vector2 = player.global_position
	var fog0: PackedByteArray = World.explored.duplicate()
	stand_in_corridor(4)
	var x: int = World.world_to_cell(player.global_position).x
	var top: int = World.surface[x]
	World.explored.fill(0)
	_depths(x, top)
	_seen(x, top)
	_cards(x, top)
	_one_dive(x, top)
	World.explored = fog0
	OreGoal._asked.clear()
	player.global_position = pos0
	player.invuln = 0.0
	finish()


func _stand(x: int, y: int) -> void:
	player.global_position = World.cell_to_world(Vector2i(x, y))
	OreGoal._asked.clear()


func _open(c: Vector2i, on: int) -> void:
	World.explored[c.y * World.W + c.x] = on
	OreGoal._asked.clear()


func _depths(x: int, top: int) -> void:
	var from: Array = ORES.map(func(id: int) -> int: return OreGoal.depth_from(id, x))
	ok("чем дороже руда, тем глубже: уголь, медь, железо, кристалл", from[0] < from[1] and from[1] < from[2]
			and from[2] < from[3] and from[0] > 0 and from[3] < World.H - top, str(from))
	var deep: int = from[3]
	for down in [0, 30]:
		_stand(x, top + down)
		var line: String = OreGoal.words(player, IDs.I.CRYSTAL)
		ok("котик на глубине %d — строка так и говорит" % down, line == "жилы — с глубины %d, ты на %d" % [deep, down], line)
	_stand(x, top + deep)
	ok("дошёл — копай вбок", OreGoal.words(player, IDs.I.CRYSTAL) == "глубина подходит — копай вбок")
	ok("не руда — ни слов, ни стрелки", OreGoal.words(player, IDs.I.LOG) == ""
			and OreGoal.seen_at(player, IDs.I.LOG) == Vector2.INF)


func _seen(x: int, top: int) -> void:
	var y: int = top + 30
	var a: Vector2i = Vector2i(x + 6, y)
	var b: Vector2i = Vector2i(x - 9, y + 2)
	var was: Array = [World.get_tile_v(a), World.get_tile_v(b)]
	World.set_tile(a.x, a.y, IDs.T.CRYSTAL_ORE)
	World.set_tile(b.x, b.y, IDs.T.CRYSTAL_ORE)
	_stand(x, y)
	ok("жила в тумане — карточка о ней молчит", OreGoal.seen_at(player, IDs.I.CRYSTAL) == Vector2.INF)
	_open(a, 1)
	_open(b, 1)
	ok("туман открыт — стрелка к ближней жиле", OreGoal.seen_at(player, IDs.I.CRYSTAL) == World.cell_to_world(a)
			and OreGoal.words(player, IDs.I.CRYSTAL) == "жила уже видна — иди по стрелке")
	World.protected_rects.append(Rect2i(a, Vector2i.ONE))
	OreGoal._asked.clear()
	ok("ближняя жила в фундаменте Мурграда — стрелка к той, что можно выкопать",
			OreGoal.seen_at(player, IDs.I.CRYSTAL) == World.cell_to_world(b))
	World.protected_rects.pop_back()
	OreGoal._asked.clear()
	OreGoal.seen_at(player, IDs.I.CRYSTAL)
	World.set_tile(a.x, a.y, IDs.T.AIR)
	ok("выкопал её — стрелка сразу к следующей", OreGoal.seen_at(player, IDs.I.CRYSTAL) == World.cell_to_world(b))
	World.set_tile(b.x, b.y, IDs.T.AIR)
	ok("жил больше не видно — снова глубина", OreGoal.seen_at(player, IDs.I.CRYSTAL) == Vector2.INF
			and OreGoal.words(player, IDs.I.CRYSTAL).begins_with("жилы — с глубины "))
	World.set_tile(a.x, a.y, was[0])
	World.set_tile(b.x, b.y, was[1])
	_under_floor(x, y)
	World.explored.fill(1)
	var t0: int = Time.get_ticks_usec()
	for k in 20:
		OreGoal._find(Vector2i(x, y), IDs.T.COAL_ORE)
	var each: int = int((Time.get_ticks_usec() - t0) / 20.0)
	ok("поиск по открытому миру — быстрый (раз в секунду)", each < 3000, "%d мкс" % each)
	World.explored.fill(0)


## Нора Уголька: медь под полом, который не копается. Из норы — «копай вбок», сбоку от пола — стрелка.
func _under_floor(x: int, y: int) -> void:
	var floor_rect: Rect2i = Rect2i(x - 8, y + 1, 17, 3)
	var ore: Vector2i = Vector2i(x + 2, y + 6)
	var was: int = World.get_tile_v(ore)
	World.protected_rects.append(floor_rect)
	World.set_tile(ore.x, ore.y, IDs.T.COPPER_ORE)
	_open(ore, 1)
	_stand(x, y)
	ok("жила под полом норы — без стрелки: «копай вбок»", OreGoal.seen_at(player, IDs.I.COPPER_ORE) == Vector2.INF
			and OreGoal.words(player, IDs.I.COPPER_ORE) == "глубина подходит — копай вбок",
			OreGoal.words(player, IDs.I.COPPER_ORE))
	_stand(floor_rect.end.x + 1, ore.y)
	ok("обошёл пол сбоку — стрелка к ней", OreGoal.seen_at(player, IDs.I.COPPER_ORE) == World.cell_to_world(ore))
	World.protected_rects.pop_back()
	World.set_tile(ore.x, ore.y, was)
	_open(ore, 0)


func _cards(x: int, top: int) -> void:
	var v: Voyage = Game.voyage
	_stand(x, top)
	var need0: Dictionary = v.cargo_need.duplicate()
	v.cargo_need = {IDs.I.IRON_ORE: 8}
	var card: Dictionary = v._cargo_card(IDs.I.IRON_ORE, "")
	ok("груз: железо — с какой глубины", card["at"] == Vector2.INF and String(card["detail"]).begins_with(
			"Жилы — с глубины %d, ты на 0" % OreGoal.depth_from(IDs.I.IRON_ORE, x)), str(card["detail"]))
	var c: Vector2i = Vector2i(x + 3, top + 12)
	var was: int = World.get_tile_v(c)
	World.set_tile(c.x, c.y, IDs.T.IRON_ORE)
	_open(c, 1)
	card = v._cargo_card(IDs.I.IRON_ORE, "")
	ok("груз: жилу видели — стрелка к ней", card["at"] == World.cell_to_world(c), str(card["detail"]))
	World.set_tile(c.x, c.y, was)
	_open(c, 0)
	v.cargo_need = need0
	var had: int = player.inv.count_of(IDs.I.CRYSTAL)
	player.inv.remove_id(IDs.I.CRYSTAL, had)
	var step: Dictionary = ArcGoal._fetch_step(player, 2, Beams.B)
	ok("синяя дуга: кристалл — с какой глубины", String(step.get("detail", ""))
			== "Синяя дуга: жилы — с глубины %d, ты на 0" % OreGoal.depth_from(IDs.I.CRYSTAL, x), str(step))
	if had > 0:
		player.inv.add(IDs.I.CRYSTAL, had)


## Один спуск вместо трёх: в шахте счёт — на все дуги этого цвета, у ядра — на ближайшую.
func _one_dive(x: int, top: int) -> void:
	var core0: Vector2i = Game.core_cell
	var arcs0: int = Game.core_arcs
	var had: int = player.inv.count_of(IDs.I.CRYSTAL)
	player.inv.remove_id(IDs.I.CRYSTAL, had)
	Game.core_cell = Vector2i(x, top - 1)
	Game.core_arcs = 0b11   # красная и зелёная горят, впереди синяя
	_stand(x, top)
	ok("у ядра: синей дуге — один кристалл", int(ArcGoal._fetch_step(player, 2, Beams.B).get("need", 0)) == 1)
	_stand(x, top + 60)
	ok("в шахте: кристаллы сразу на синюю, голубую и розовую",
			int(ArcGoal._fetch_step(player, 2, Beams.B).get("need", 0)) == 3)
	player.inv.add(IDs.I.CRYSTAL, 1)
	var more: Dictionary = ArcGoal._fetch_step(player, 2, Beams.B)
	ok("в шахте с одним: счёт 1 из 3", int(more.get("have", -1)) == 1 and int(more.get("need", 0)) == 3, str(more))
	_stand(x, top)
	ok("поднялся с одним — карточка ведёт зажигать, а не вниз", ArcGoal._fetch_step(player, 2, Beams.B).is_empty())
	player.inv.add(IDs.I.CRYSTAL, 2)
	_stand(x, top + 60)
	ok("в шахте с тремя — хватит, наверх", ArcGoal._fetch_step(player, 2, Beams.B).is_empty())
	Game.core_arcs = 0b111
	ok("синяя горит — считаем только две смеси", ArcGoal.fuel_left(Beams.B) == 2)
	player.inv.remove_id(IDs.I.CRYSTAL, 3)
	if had > 0:
		player.inv.add(IDs.I.CRYSTAL, had)
	Game.core_cell = core0
	Game.core_arcs = arcs0

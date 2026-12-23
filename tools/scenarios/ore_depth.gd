extends ScenarioBase
## Карточка говорит, где руда (OreGoal): виденная жила — стрелка, не виденная — глубина (docs/rocket.md).
## Замер 23.12.2026: до кристалла синей дуги в пяти мирах из восьми больше 60 клеток, а карточка
## знала одно слово — «в глубине».
##  * на траве — «жилы — с глубины N, ты на 0», ниже — счёт растёт, на месте — «копай вбок»;
##  * жила в тумане — о ней ни слова; открыл туман — стрелка; выкопал — к следующей или снова глубина;
##  * груз котолёта и топливо дуги ведут одинаково; поиск — быстрый.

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
	World.set_tile(a.x, a.y, IDs.T.AIR)
	ok("выкопал её — стрелка сразу к следующей", OreGoal.seen_at(player, IDs.I.CRYSTAL) == World.cell_to_world(b))
	World.set_tile(b.x, b.y, IDs.T.AIR)
	ok("жил больше не видно — снова глубина", OreGoal.seen_at(player, IDs.I.CRYSTAL) == Vector2.INF
			and OreGoal.words(player, IDs.I.CRYSTAL).begins_with("жилы — с глубины "))
	World.set_tile(a.x, a.y, was[0])
	World.set_tile(b.x, b.y, was[1])
	World.explored.fill(1)
	var t0: int = Time.get_ticks_usec()
	for k in 20:
		OreGoal._find(Vector2i(x, y), IDs.T.COAL_ORE)
	var each: int = int((Time.get_ticks_usec() - t0) / 20.0)
	ok("поиск по открытому миру — быстрый (раз в секунду)", each < 3000, "%d мкс" % each)
	World.explored.fill(0)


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

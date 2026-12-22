extends ScenarioBase
## Скелет мурозавра (#1263, этап 2, docs/bones.md; хотелка детей: «найти древний скелет»).
##  * мир Костяного края: пещера мурозавра подальше от лагеря и деревни, пол её не копается, у стен
##    два старых фонаря, над пещерой из земли торчат рёбра-примета, от них вниз — позвонки;
##    тот же сид — та же пещера; в других краях пещеры нет;
##  * рисунок: скелет и рёбра запекаются (маска кости, контур);
##  * подсказка: Бабушка за первое задание края говорит, где искать;
##  * находка: герой в пещере — запись в хронике, слово герою, рыбки; второй раз — без рыбок;
##    находка переживает сохранение.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.2)
	make_biome(Biomes.BONES, _seed0)
	Game.time_of_day = 0.3
	await wait(0.3)
	_cave()
	_same_seed()
	_pictures()
	_hint()
	await _find()
	_save()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	ok("на лугу пещеры мурозавра нет, рисунки прошлого мира убраны", World.murosaur_rect.size.x == 0
			and _nodes().is_empty(), "рисунков %d" % _nodes().size())
	Game.muro_in_scenario = false
	Game.fish_in_scenario = false
	clear_input()
	finish()


func _nodes() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("murosaur"):
		if is_instance_valid(n) and not n.is_queued_for_deletion():
			out.append(n)
	return out


# ------------------------------------------------------------------ ПЕЩЕРА

func _cave() -> void:
	var r: Rect2i = World.murosaur_rect
	ok("в Костяном краю есть пещера мурозавра", r.size == Vector2i(World.MURO_W, World.MURO_H), str(r))
	if r.size.x == 0:
		return
	var cx: int = r.position.x + World.MURO_W / 2
	var floor_y: int = r.end.y - 1
	var from_camp: int = absi(cx - World.W / 2)
	ok("пещера подальше от лагеря и деревни", from_camp >= World.MURO_FROM and from_camp <= World.MURO_TO
			and absi(cx - World.village_cell.x) >= World.VILLAGE_HALF + World.MURO_W / 2,
			"от лагеря %d, от деревни %d" % [from_camp, absi(cx - World.village_cell.x)])
	var air: bool = true
	for x in range(cx - 8, cx + 9):
		for y in range(floor_y - 6, floor_y + 1):
			air = air and World.get_tile(x, y) == IDs.T.AIR
	var floor_ok: bool = true
	for x in range(r.position.x, r.end.x):
		floor_ok = floor_ok and DB.tile_solid(World.get_tile(x, floor_y + 1)) and World.is_protected(Vector2i(x, floor_y + 1))
	ok("в пещере просторно, пол твёрдый и не копается", air and floor_ok)
	ok("у стен — два старых фонаря раскопщиков", World.get_tile(r.position.x + 1, floor_y) == IDs.T.LIGHT_CRYSTAL
			and World.get_tile(r.end.x - 2, floor_y) == IDs.T.LIGHT_CRYSTAL)
	var mx: int = World.murosaur_mark_x(r.position.x)
	# Своя пещера края может перерезать столбик (сиды 1412, 29, 30: два позвонка, а под ними
	# воздух до самого пола) — тогда копать там нечего. Поэтому смотрим не число позвонков, а то,
	# что порода в столбце — только они: след не обрывается, пока есть что копать.
	var trail: int = 0
	var plain: int = 0
	for y in range(World.surface[mx] + 2, r.end.y):
		var t: int = World.get_tile(mx, y)
		if t == IDs.T.FOSSIL:
			trail += 1
		elif World._well_rock(t) and t != IDs.T.GRASS and t != IDs.T.MOSS:
			plain += 1
	ok("от рёбер до свода вся порода — позвонки: копай вдоль костей", trail >= 1 and plain == 0,
			"позвонков %d, породы без них %d" % [trail, plain])
	var ground: int = 0
	for x in range(mx - 4, mx + 5):
		ground = maxi(ground, World.surface[x])
	var nodes: Array = _nodes()
	var skeleton: Murosaur = null
	var mark: Murosaur = null
	for n in nodes:
		if (n as Murosaur).part == Murosaur.Part.SKELETON:
			skeleton = n
		else:
			mark = n
	ok("скелет стоит на полу пещеры, рёбра торчат из земли над ней", nodes.size() == 2 and skeleton != null
			and mark != null and skeleton.global_position == Vector2(float(cx * World.TILE), float((floor_y + 1) * World.TILE))
			and mark.global_position == Vector2(float(mx * World.TILE), float(ground * World.TILE))
			and World.murosaur_mark_at == mark.global_position and mx >= r.position.x and mx < r.end.x,
			"рисунков %d" % nodes.size())
	ok("рисунок — за тайлами: рёбра уходят в землю, герой ходит перед скелетом", skeleton != null
			and skeleton.z_index < 0 and mark != null and mark.z_index < 0)


func _same_seed() -> void:
	var r0: Rect2i = World.murosaur_rect
	make_biome(Biomes.BONES, _seed0)
	ok("тот же сид — та же пещера, рисунков снова два", World.murosaur_rect == r0 and _nodes().size() == 2,
			"%s / %s" % [str(r0), str(World.murosaur_rect)])
	var other: Rect2i = Rect2i()
	make_biome(Biomes.BONES, _seed0 + 7)
	other = World.murosaur_rect
	make_biome(Biomes.BONES, _seed0)
	ok("другой сид — пещера в другом месте", other.size.x > 0 and other != r0, "%s / %s" % [str(r0), str(other)])


func _pictures() -> void:
	var img: Image = Murosaur.image_of(Murosaur.Part.SKELETON)
	var ribs: Image = Murosaur.image_of(Murosaur.Part.MARK)
	var bone: int = 0
	var outline: int = 0
	for y in img.get_height():
		for x in img.get_width():
			var c: Color = img.get_pixel(x, y)
			if c.a <= 0.0:
				continue
			if c.is_equal_approx(Murosaur.OUT):
				outline += 1
			else:
				bone += 1
	var rib_px: int = 0
	for y in ribs.get_height():
		for x in ribs.get_width():
			if ribs.get_pixel(x, y).a > 0.0:
				rib_px += 1
	ok("скелет и рёбра запекаются: кости с контуром", bone > 3000 and outline > 800 and rib_px > 1500
			and img.get_width() == int(Murosaur.BOX.size.x), "кости %d, контур %d, рёбра %d" % [bone, outline, rib_px])


# ------------------------------------------------------------------ ПОДСКАЗКА

func _hint() -> void:
	var state: Array = Village.fresh_state()
	player.inv.add(IDs.I.BONE, 6)
	var said: String = Tr.shown(String(Village.talk(state, 0, player.inv)["say"]))
	ok("за шесть костей Бабушка говорит, где искать мурозавра", said.contains("мурозавра") and said.contains("рёбра")
			and int(state[0][0]) == 1, said)
	var keep: String = Village.biome
	Village.biome = Biomes.MEADOW
	var meadow: String = Village.thanks_of(0, 0)
	Village.biome = keep
	ok("в других краях Бабушка благодарит, как раньше", not meadow.contains("мурозавра") and meadow != "", meadow)


# ------------------------------------------------------------------ НАХОДКА

func _find() -> void:
	var r: Rect2i = World.murosaur_rect
	if r.size.x == 0:
		return
	Game.muro_in_scenario = true
	Game.fish_in_scenario = true
	Game.shift_fish = 0
	await wait(0.6)
	ok("пока герой не дошёл — мурозавр не найден", not Game.muro_found and Game.muro_seen.is_empty())
	var cell: Vector2i = Vector2i(r.position.x + World.MURO_W / 2 - 4, r.end.y - 1)
	stand_at_cell(cell)
	var found: bool = await wait_until(func() -> bool: return Game.muro_found, 3.0)
	var nick: String = Chronicle.clean_text(Chronicle.nick_of(player), Chronicle.NICK_MAX)
	ok("герой в пещере — мурозавр найден, нашёл он", found and Game.muro_by == nick and Game.muro_seen.size() == 1,
			"кто: «%s»" % Game.muro_by)
	var in_chronicle: bool = false
	if not Chronicle.list.is_empty():
		for e in Chronicle.list[Chronicle.list.size() - 1]["ev"]:
			in_chronicle = in_chronicle or String(e[0]) == "muro"
	var text: String = Chronicle.body(Chronicle.list[Chronicle.list.size() - 1]) if not Chronicle.list.is_empty() else ""
	ok("находка — в хронике мира", in_chronicle and text.contains("Найден скелет мурозавра"), text)
	ok("герою — слово о находке и рыбки", note_has("скелет мурозавра") and Game.shift_fish == Balance.MURO_FISH,
			"рыбок %d" % Game.shift_fish)
	# Ушёл и вернулся — второй раз рыбок нет.
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	await wait(0.7)
	stand_at_cell(cell)
	await wait(1.2)
	ok("вернулся в пещеру — рыбок второй раз нет", Game.shift_fish == Balance.MURO_FISH and Game.muro_seen.size() == 1,
			"рыбок %d" % Game.shift_fish)
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	await wait(0.2)


func _save() -> void:
	var d: Dictionary = Game.save_state()
	var by: String = Game.muro_by
	var seen: Array = Game.muro_seen.duplicate()
	Game.muro_found = false
	Game.muro_by = ""
	Game.muro_seen = []
	Game.load_state(d)
	ok("находка переживает сохранение", Game.muro_found and Game.muro_by == by and Game.muro_seen == seen,
			"%s %s" % [Game.muro_by, str(Game.muro_seen)])
	Game.load_state({})
	ok("файл до мурозавра — он не найден", not Game.muro_found and Game.muro_by == "" and Game.muro_seen.is_empty())

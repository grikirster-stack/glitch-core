extends ScenarioBase
## Одёжка и враги по биомам (BiomeStyle; хотелка детей: «если холодно — коты в ушанках
## и варежках, если дюна — в респираторах; червь и все враги в каждом биоме свои»).
##  * у каждого биома цепочки котолёта (и у будущих Дюн) — свой клан ниндзя, свой червь,
##    своя ночная птица и шапочка теней; имена червей и кланов не повторяются;
##  * одёжка: Снег — ушанка, варежки, валенки; Грибной лес — шляпка; Горы — каска;
##    Адский край — огнеупорный шлем и респиратор; Дюны — респиратор и очки; Город — кепка;
##  * мелочи края: в Городе куст растёт в кирпичной клумбе с жёлтыми цветами, в Горах —
##    под снежными шапочками с синими, в Адском краю — обугленный с угольками; в Горах
##    идёт редкий снежок, над Адским краем летят искры;
##  * Каменный червь грызёт камень, Большой — нет; руду — никто; Огненный плавает в лаве;
##  * червя можно найти (#418): на глубине — глиняные пласты; у шахты героя он появляется
##    за 2 попытки и доползает до неё по глине и пещерам (раньше — в замкнутой пещерке);
##  * в мире «Снег»: одёжка героя — ушанка; ниндзя клана Метели белые, звёздочки-снежинки;
##    червь — Ледяной, «лёд трещит»; птицы — снежные совы; тени в снежных шапках.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	Game.mobs_in_scenario = true
	await wait(0.2)
	_table()
	_worm_rules()
	await _worm_found()
	make_biome(Biomes.SNOW, _seed0)
	await wait(0.3)
	await _snow()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	ok("дома, на лугу, — своя одёжка героя и клан Тени", BiomeStyle.outfit(World.biome).is_empty()
			and String(BiomeStyle.ninja(World.biome)["clan"]) == "Тени")
	Game.mobs_in_scenario = false
	finish()


func _table() -> void:
	var lands: Array = Array(Biomes.ORDER) + [BiomeStyle.DESERT]
	var missing: Array = []
	var worms: Dictionary = {}
	var clans: Dictionary = {}
	for b in lands:
		for t in [BiomeStyle.NINJA, BiomeStyle.WORMS, BiomeStyle.BIRDS, BiomeStyle.PHANTOMS]:
			if not (t as Dictionary).has(b):
				missing.append(b)
		worms[String(BiomeStyle.worm(b)["name"])] = true
		clans[String(BiomeStyle.ninja(b)["clan"])] = true
	ok("у каждого края свои ниндзя, червь, птица и тени", missing.is_empty(), str(missing))
	ok("черви и кланы не повторяются", worms.size() == lands.size() and clans.size() == lands.size(),
			"%d червей, %d кланов на %d краёв" % [worms.size(), clans.size(), lands.size()])
	var snow: Dictionary = BiomeStyle.outfit(Biomes.SNOW)
	ok("Снег: ушанка, варежки, валенки", snow.get("hat") == "ushanka" and snow.get("paws") == "mittens"
			and snow.get("feet") == "valenki")
	ok("Дюны: респиратор и очки; Адский край — респиратор и огнеупорный шлем",
			BiomeStyle.outfit(BiomeStyle.DESERT).get("face") == "respirator"
			and BiomeStyle.outfit(BiomeStyle.DESERT).get("eyes") == "goggles"
			and BiomeStyle.outfit(Biomes.HELL).get("face") == "respirator"
			and BiomeStyle.outfit(Biomes.HELL).get("hat") == "fire")
	ok("Горы — каска, Грибной лес — шляпка", BiomeStyle.outfit(Biomes.MOUNTAINS).get("hat") == "miner"
			and BiomeStyle.outfit(Biomes.MUSHROOM).get("hat") == "mushroom")
	var why_all: bool = true
	for b in BiomeStyle.OUTFITS:
		why_all = why_all and String(BiomeStyle.OUTFITS[b].get("why", "")) != ""
	ok("про каждую одёжку есть слово при посадке", why_all)
	ok("Город — кепка, ушки из-под неё видны", BiomeStyle.outfit(Biomes.CITY).get("hat") == "cap"
			and not Avatar.HATS_OVER_EARS.has("cap"))
	# Мелочи края: куст, погода.
	var petals: Dictionary = {}
	for b in [Biomes.CITY, Biomes.MOUNTAINS, Biomes.HELL]:
		petals[BiomeStyle.bush(b).get("petal", Color.BLACK)] = true
	ok("куст в Городе, Горах и Адском краю — свой: клумба, снежные шапочки, угольки",
			petals.size() == 3 and BiomeStyle.bush(Biomes.CITY).get("deco") == "box"
			and BiomeStyle.bush(Biomes.MOUNTAINS).get("deco") == "snow"
			and BiomeStyle.bush(Biomes.HELL).get("deco") == "embers", str(petals.keys()))
	ok("в Мурграде куст прежний — зелёный с розовыми цветами", BiomeStyle.bush(Biomes.MEADOW).is_empty())
	ok("погода края: в Горах редкий снежок, в Адском краю искры, в Городе ясно",
			SnowFx.mode_of(Biomes.MOUNTAINS) == "flurry" and SnowFx.mode_of(Biomes.HELL) == "embers"
			and SnowFx.mode_of(Biomes.CITY) == "" and SnowFx.mode_of(Biomes.SNOW) == "snow")


func _worm_rules() -> void:
	var w: GiantWorm = GiantWorm.create(Vector2.ZERO, 1)
	w.style = BiomeStyle.worm(Biomes.MOUNTAINS)
	var rock: bool = w.chews(IDs.T.STONE) and not w.chews(IDs.T.COPPER_ORE) and not w.chews(IDs.T.STEEL_WALL)
	w.style = BiomeStyle.worm(Biomes.MEADOW)
	var meadow: bool = not w.chews(IDs.T.STONE) and w.chews(IDs.T.DIRT)
	ok("Каменный червь грызёт камень (не руду и не стальную стену), Большой — только мягкую породу",
			rock and meadow)
	var c: Vector2i = Vector2i(World.W / 2, World.H - 20)
	var was: int = World.get_tile_v(c)
	World.set_tile(c.x, c.y, IDs.T.LAVA)
	ok("Огненный червь плавает в лаве, остальные её обходят",
			GiantWorm.passable_for(c, BiomeStyle.worm(Biomes.HELL))
			and not GiantWorm.passable_for(c, BiomeStyle.worm(Biomes.MEADOW)))
	World.set_tile(c.x, c.y, was)
	w.free()


## Как играет ребёнок (#418): копает шахту в случайном месте луга на глубину 28–60
## клеток и стоит на дне. Червь появляется за 2 попытки (4 с игры) и доползёт до шахты
## по своей породе и пещерам — поиск в ширину по клеткам, которые он проходит. Раньше
## он появлялся в замкнутой пещерке за камнем: на лугу доползал в 0 шахтах из 22.
func _worm_found() -> void:
	var st: Dictionary = BiomeStyle.worm(World.biome)
	var veins: int = 0
	for x in range(1, World.W - 1):
		for y in range(World.surface[x] + 18, mini(World.surface[x] + 70, World.H - 5)):
			if World.get_tile(x, y) == IDs.T.DIRT:
				veins += 1
				break
	ok("глиняные пласты на глубине — почти под каждым столбцом (≥ 85 %)", veins * 100 >= (World.W - 2) * 85,
			"%d из %d" % [veins, World.W - 2])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4242
	var shafts: int = 0
	var found: int = 0
	var reach: int = 0
	var said: bool = false
	var keep: Vector2 = player.global_position
	while shafts < 20:
		var x: int = rng.randi_range(30, World.W - 30)
		if absi(x - World.W / 2) < 30:
			continue
		shafts += 1
		var top: int = World.surface[x]
		var bottom: int = mini(top + rng.randi_range(Balance.WORM_DEPTH + 3, 60), World.H - 8)
		for y in range(top - 2, bottom + 1):
			World.set_tile(x, y, IDs.T.AIR)
			World.set_tile(x + 1, y, IDs.T.AIR)
		if not World.is_solid_cell(Vector2i(x, bottom + 1)):
			World.set_tile(x, bottom + 1, IDs.T.STONE)
		player.global_position = World.cell_to_world(Vector2i(x, bottom))
		Game._worm_rest_day = -1
		var w: Node2D = null
		for k in 2:
			w = Game.spawn_worm_near(player)
			if w != null:
				break
		if w != null:
			found += 1
			said = said or note_has("Шуршит")
			if _worm_reaches(World.world_to_cell(w.global_position), x, top + Balance.WORM_DEPTH, bottom, st):
				reach += 1
			w.queue_free()
		Game._worm = null
	player.global_position = keep
	player.vel = Vector2.ZERO
	await wait(0.1)
	print("  [замер] шахт %d: червь появился в %d, доползёт до шахты из %d" % [shafts, found, reach])
	ok("червь появляется у шахты героя (≥ 19 из 20 за 2 попытки)", found >= 19, "%d из %d" % [found, shafts])
	ok("и доползёт до неё по глине и пещерам (≥ 15 из 20)", reach >= 15, "%d из %d" % [reach, shafts])
	ok("и говорит, с какой стороны шуршит", said)


## Поиск в ширину по клеткам, проходимым червю края st, до любой клетки шахты.
func _worm_reaches(from: Vector2i, x: int, y0: int, y1: int, st: Dictionary) -> bool:
	var seen: Dictionary = {from: true}
	var q: Array[Vector2i] = [from]
	var head: int = 0
	while head < q.size() and head < 6000:
		var c: Vector2i = q[head]
		head += 1
		if (c.x == x or c.x == x + 1) and c.y >= y0 and c.y <= y1 + 1:
			return true
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
				Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var nc: Vector2i = c + o
			if seen.has(nc) or absi(nc.x - x) > 40 or absi(nc.y - y1) > 30:
				continue
			seen[nc] = true
			if GiantWorm.passable_for(nc, st):
				q.append(nc)
	return false


func _snow() -> void:
	ok("мир — «Снег»", World.biome == Biomes.SNOW)
	ok("одёжка героя в Снегу — ушанка (её рисует Avatar)", BiomeStyle.outfit(World.biome).get("hat") == "ushanka")
	var at: Vector2 = player.global_position + Vector2(80.0, -20.0)
	var n: NinjaCat = NinjaCat.create(at, 5)
	ok("ниндзя клана Метели: белые, синяя повязка, в варежках",
			String(n.clan.get("clan", "")) == "Метели" and Profile.Look.part(n.look, Profile.Look.COLOR) == 5
			and (n.clan.get("outfit", {}) as Dictionary).get("paws") == "mittens", str(n.clan.get("clan")))
	n.free()
	var s: Shuriken = Shuriken.create(at, Vector2(-100.0, 0.0), null)
	World.add_world_node(s)
	ok("звёздочки — снежинки", s.style == "snowflake")
	s.queue_free()
	var b: Bird = Bird.create(at + Vector2(0.0, -60.0), 3)
	World.add_world_node(b)
	ok("ночные птицы — снежные совы", String(b.look.get("kind", "")) == "снежная сова")
	b.queue_free()
	var ph: Phantom = Phantom.create("shade")
	ph.position = at
	World.add_world_node(ph)
	ok("тени в Снегу — в снежных шапках", is_instance_valid(ph) and String(ph._land.get("hat", "")) == "snow")
	if is_instance_valid(ph):
		ph.queue_free()
	# Червь края.
	var x: int = World.W / 2
	player.global_position = World.cell_to_world(Vector2i(x, World.surface[x] + Balance.WORM_DEPTH + 20))
	Game._worm_rest_day = -1
	var w: GiantWorm = null
	for k in 4:
		w = Game.spawn_worm_near(player) as GiantWorm
		if w != null:
			break
	ok("в Снегу — Ледяной червь, «лёд трещит»", w != null and w.worm_name() == "Ледяной червь"
			and note_has("Ледяной червь"), w.worm_name() if w != null else "нет")
	if w != null:
		w.queue_free()
	Game._worm = null
	await wait(0.1)

extends MpScenarioBase
## mp_world_pack: свой мир сервера по сети (docs/world-packs.md). Хост применяет файл
## worlds/star_garden.json и строит по нему мир, потом пускает клиента. Клиент получает
## файл в приветствии, строит тот же мир (сверка мира совпадает), видит свои блоки,
## жителей, главы и правила файла. В конце хост возвращает обычный мир.

const JS = preload("res://tools/mp/scenarios/mp_join_snapshot.gd")
const FILE: String = "res://worlds/star_garden.json"


func _init() -> void:
	auto_launch = false


func run_host() -> void:
	var src: String = FileAccess.get_file_as_string(FILE)
	ok("хост: файл мира применён", WorldPack.apply_text(src) == "")
	var seed0: int = World.world_seed
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome()
	World.generate(seed0)
	Net.session["biome"] = World.biome
	Net.session["pack"] = WorldPack.wire()
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 40.0))
	await barrier("joined", 1, 40.0)
	await JS.host_check(self)
	await JS.host_compare(self, false)
	await barrier("done", 1, 30.0)
	await wait_exit([0], 20.0)
	Net.session["pack"] = ""
	WorldPack.clear()
	if World.tilemap:
		World.tilemap.clear()
	World.biome = Biomes.MEADOW
	World.generate(seed0)
	ok("хост: обычный мир вернулся", not WorldPack.active())
	finish()


func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: снимок получен" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0))
	ok("c%d: файл мира пришёл в приветствии" % i, WorldPack.active() and WorldPack.title() == "Звёздный сад",
			WorldPack.title())
	ok("c%d: свои блоки как у хоста" % i, DB.tile_name(WorldPack.tile_id("custom:kafel_pink")) == "Розовый кафель")
	ok("c%d: жители и главы по файлу" % i, Village.npc_name(0) == "Настоятельница Мурлыка"
			and Lore.chapter_title(0) == "Колыбельная Луны")
	ok("c%d: правила по файлу (гравитация %.1f)" % [i, WorldPack.gravity()], is_equal_approx(WorldPack.gravity(), 0.6))
	var pink: int = 0
	for t in World.tiles:
		if t == WorldPack.tile_id("custom:kafel_pink"):
			pink += 1
	ok("c%d: кафель в мире" % i, pink > 50, "%d" % pink)
	await barrier("joined")
	await JS.client_report(self, i)
	await barrier("done")
	finish()

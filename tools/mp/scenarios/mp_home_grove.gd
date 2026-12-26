extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_home_grove: своя роща видна и из наших миров (StarEcho.visit, ADR-039).
##
## Наши миры не стучат: имя у них уже есть, ни лапы, ни писем там нет. Но котик, который дома назвал рощу и вещи за
## озером, видит их на горизонте и в гостях — сам, больше никто:
##  * имён дома нет — горизонт пустой;
##  * есть — роща своего цвета и названные вещи, лапы нет; в первый раз роща отзывается и лента говорит о ней,
##    второй раз — молча;
##  * три ноты на мяу-пианино — роща отвечает и здесь;
##  * у хоста этих имён нет, в запись мира они не попадают.

const FILE: String = "res://worlds/kosmosklon.json"
const WAIT: float = 10.0
const SONG: Dictionary = {"fallen": true, "awake": true, "color": 4, "beats": 3, "worked": 0x82, "words": [
		{"shape": 1, "color": 1, "notes": [1, 4]}, {"shape": 7, "color": 2, "notes": [2, 1, 2]}]}


func _init() -> void:
	auto_launch = false


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.12)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост: файл мира применён", WorldPack.apply_text(FileAccess.get_file_as_string(FILE)) == "")
	var seed0: int = World.world_seed
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome()
	World.generate(seed0)
	Net.session["biome"] = World.biome
	Net.session["pack"] = WorldPack.wire()
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 90.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 30.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var spot: Vector2i = flat_cell()
	if p0 != null:
		p0.invuln = 1.0e9
		for s in p0.inv.slots:
			s.take(s.count)
		ok("клиент у пианино", await teleport_proxy(p0, World.cell_to_world(spot), 6.0))
	var piano: MachineBase = put_machine("Piano", spot + Vector2i(1, 0), Herbarium.ORDER.find(Beams.B))
	share_put("piano", spot + Vector2i(1, 0))
	await barrier("piano", -1, 60.0)
	ok("хост: пианино звучит, а имён у хоста нет — ни в игре, ни в записи мира", piano != null
			and int(piano.get("plays")) > 0 and Game.star_song.save_state().is_empty() and not Game.save_state().has("star_echo"),
			"нот %d, %s, в записи %s" % [int(piano.get("plays")) if piano != null else -1, str(Game.star_song.save_state()),
			str(Game.save_state().get("star_echo"))])
	await barrier("done", -1, 40.0)
	share_clear(["piano"])
	await wait_exit([0], 20.0)
	Net.session["pack"] = ""
	WorldPack.clear()
	if World.tilemap:
		World.tilemap.clear()
	World.biome = Biomes.MEADOW
	World.generate(seed0)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

## Снимок мира ещё раз — как при входе.
func _again() -> bool:
	var got: Array = []
	Game.net_world.snapshot_applied.connect(func() -> void: got.append(true), CONNECT_ONE_SHOT)
	Game.net_world.request_snapshot()
	return await wait_until(func() -> bool: return not got.is_empty(), WAIT)


func run_client(i: int) -> void:
	var echo: StarEcho = Game.star_echo
	var song: StarEchoSong = Game.star_song
	ok("c%d: наш мир, снимок получен" % i, await wait_until(func() -> bool: return Game.net_world.is_joined, 25.0)
			and WorldPack.active() and echo.visiting() and not echo.enabled())
	ok("c%d: дома имён ещё не давал — горизонт пустой" % i, song.color == 0 and echo.grove_color().a == 0.0)
	await barrier("in")
	Profile.write_grove(SONG)
	ok("c%d: дома есть роща и две вещи — они на горизонте и здесь, а лапы тут нет" % i, await _again()
			and echo.grove_color() == LightBud.tone_of(4) and song.words.size() == 2 and not echo.visible
			and not echo.in_reach(echo.global_position), str(song.save_state()))
	ok("c%d: в первый раз роща отзовётся сама" % i, echo._hello > 0.0, "%.1f" % echo._hello)
	UI.hud.clear_notes()
	echo._hello = 0.2
	ok("c%d: роща поёт своё имя, лента показывает на горизонт" % i, await wait_until(func() -> bool:
		return echo.echo_pulse > 0.0, WAIT) and note_has("твоя роща «Ми-ми-ми» видна и отсюда"), " | ".join(PackedStringArray(note_texts())))
	await wait_until(func() -> bool: return echo._left == 0 and echo.echo_pulse <= 0.0, WAIT)
	ok("c%d: второй раз о ней не говорят, а роща на месте" % i, await _again() and echo._hello == 0.0
			and echo.grove_color() == LightBud.tone_of(4))
	await wait_until(func() -> bool: return share_get("piano") != null, WAIT)
	var cell: Vector2i = share_get("piano")
	ok("c%d: пианино знает, как её позвать" % i, await wait_until(func() -> bool: return World.machines.get(cell) is MeowPiano, WAIT)
			and (World.machines[cell] as MeowPiano).logic_hint().contains("Ми-ми-ми"))
	aim(World.cell_to_world(cell))
	await wait(0.4)
	for _k in 3:
		await _press_e()
	ok("c%d: три ноты — роща отвечает и в гостях" % i, echo._keys == 3 and await wait_until(func() -> bool:
		return echo.echo_pulse > 0.0, WAIT), "нот %d" % echo._keys)
	await barrier("piano")
	clear_input()
	await barrier("done")
	finish()

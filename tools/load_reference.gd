extends SceneTree
## Эталон ADR-037: мир из сохранения целиком. Игра строит мир и живёт в нём: копает, льёт воду,
## ставит все постройки, сажает, бросает вещи. Потом пишет файл, открывает его своим Save.apply
## и играет ещё немного. В engine/target/load.bin — сами файлы, что вышло после загрузки и как
## мир жил дальше, секунда за секундой. То же самое повторяет engine/examples/verify_load.rs.
##
##     python3 -B tools/ci_tool.py res://tools/load_reference.gd --quit-after 2

const OUTPUT := "res://engine/target/load.bin"
const SEEDS := [31337, 4242, 12345]
const FRAME := 1.0 / 60.0
const TILES: Array[int] = [IDs.T.AIR, IDs.T.AIR, IDs.T.AIR, IDs.T.STONE, IDs.T.SAND, IDs.T.GLASS, IDs.T.LOG, IDs.T.DOOR,
	IDs.T.DOOR_OPEN, IDs.T.STEEL_WALL, IDs.T.ICE, IDs.T.WATER, IDs.T.LAVA, IDs.T.LIGHT_CRYSTAL]
## Из чего складываются схемы. Чаще всего — источники и оптика.
const CIRCUIT: Array[String] = ["Burner", "Burner", "Ember", "Ember", "Collector", "Mirror", "Mirror", "Prism", "Mixer",
	"ColorGlass", "Shutter", "Lever", "Button", "Blinker", "Delay", "Delay", "Latch", "Latch", "Counter", "Counter",
	"Neuron", "Accumulator", "SignalLamp", "Piano", "Dispenser", "Launcher", "Pharos", "Pharos", "Sensor", "Sensor", "Plate",
	"Chest", "Chest", "SporeBed", "Press", "LightBud", "FlowerLamp", "Siren", "Barrel"]
## Постройки хозяйства, в которые светит своя горелка (_farm).
const FARM: Array[String] = ["SporeBed", "SporeBed", "SporeBed", "Press", "Press", "Dispenser", "Dispenser", "Dispenser",
	"LightBud", "LightBud", "Siren", "Launcher", "Oven", "Oven", "Cauldron", "Cauldron"]
const FUEL: Array[int] = [IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.CRYSTAL]
const FLAMES := [1, 2, 4, 7]
const SEEDLINGS: Array[String] = ["sakura", "apple", "bush", "rubber", "wheat", "palm"]
const SEEDS_OF: Array[int] = [IDs.I.SEED_SAKURA, IDs.I.SEED_APPLE, IDs.I.SEED_BUSH, IDs.I.SEED_RUBBER, IDs.I.WHEAT,
	IDs.I.SEED_PALM, IDs.I.SEED_SPRUCE, IDs.I.SPORE]
const ORES: Array[int] = [IDs.T.COAL_ORE, IDs.T.COPPER_ORE, IDs.T.IRON_ORE, IDs.T.CRYSTAL_ORE, IDs.T.SULFUR_ORE]
## Отказы посадки по порядку `Barren` ядра.
const BARREN: Array[String] = ["", "Сажают в пустую клетку над землёй", "Пальма растёт только на песке",
	"Сажают на траву или землю", "Над ростком нужно место", "Тут уже растёт — посади рядом",
	"Слишком близко к другому растению", "Дереву тесно: оставь клетку до соседнего дерева",
	"Тут фонтан — посади в стороне"]
const NICKS: Array[String] = ["Мурзик", "Tom 7", ""]
const RELEASES: Array[String] = ["v0.60.0", "v0.93.4"]
## Столько секунд мир живёт после загрузки.
const SECONDS := 8
## Постройки, чья работа перенесена в ядро. Остальные после загрузки стоят.
const WORKING: Array[String] = ["Burner", "Ember", "Collector", "Accumulator", "Button", "Plate", "Sensor", "Pharos",
	"SignalLamp", "SporeBed", "Press", "Barrel", "Dispenser", "Launcher", "Siren", "LightBud", "FlowerLamp", "Oven", "Cauldron",
	"Piano", "Basket", "Cart", "Bench", "Lumber", "OrderBox", "Pail", "Rod", "Guard", "Stall", "Mail", "Dynamite",
	"AtomBomb", "WormBurrow", "WormFeeder", "Goal", "Hoop", "Clockwork", "KeeperPost"]

var _world: Node
var _game: Node
var _threat: Node
var _save: GDScript
var _machines: GDScript
var _items: GDScript
var _shades: GDScript
var _fishery: GDScript
var _blast: GDScript
var _seven: GDScript
var _roll_fx: GDScript
var _chimes: GDScript
var _hero: Node2D
var _echo: Node2D   # озеро с лапой: scripts/world/star_echo.gd
var _ears: Node   # engine/tools/sound_spy.gd
var _rng := RandomNumberGenerator.new()
## Микросекунды, за которые игра прожила открытые миры.
var _spent := 0
## Скрипт не удалось поправить под сверку: эталон был бы не о том, и писать его нельзя.
var _broken := false


func _initialize() -> void:
	_run.call_deferred()


## Классы игры обращаются к автозагрузкам: в режиме --script они есть только сейчас.
func _prepare() -> void:
	_world = root.get_node("World")
	_game = root.get_node("Game")
	_save = load("res://scripts/core/save.gd")
	_machines = load("res://scripts/machines/machine_base.gd")
	_items = load("res://scripts/entities/item_entity.gd")
	_threat = root.get_node("Threat")
	_fishery = load("res://scripts/world/fishery.gd")
	_blast = load("res://scripts/world/blast.gd")
	_chimes = load("res://scripts/entities/knock_fx.gd")
	_world.blind = true
	_game.bag_limit = true   # рюкзак конечен, как в игре
	_ears = load("res://engine/tools/sound_spy.gd").install(self, null)
	_game.scenario_mode = true   # рыбки за тени не попадут в профиль того, кто снимает эталон
	_game.regrow_in_scenario = true
	_game.shift_in_scenario = true   # на рассвете двору говорят о ярмарке
	_game.mobs_in_scenario = true
	_game.birds_in_scenario = true
	_game.gifts_in_scenario = true
	_game.kittens_in_scenario = true
	load("res://scripts/world/knock.gd").staged = true
	_seven = load("res://scripts/world/roll_call.gd")
	_roll_fx = load("res://scripts/entities/roll_call_fx.gd")
	_seven.staged = true
	var volcano: GDScript = load("res://scripts/world/volcano.gd")
	volcano.in_scenario = true
	_tame_shades()
	# Экрана здесь нет, и на могилки смотрит котик: дальше от него их не видно и не слышно.
	var grave: GDScript = load("res://scripts/entities/grave.gd")
	grave.source_code = grave.source_code.replace("UI.eye()", "Game.local_player.global_position")
	grave.reload()
	# За наряд житель пишет «спасибо» в профиль того, кто снимает эталон, а показа нарядов в ядре ещё нет.
	var cat: GDScript = load("res://scripts/entities/village_cat.gd")
	cat.source_code = cat.source_code.replace("\t\t_outfit_notice(hero, hp)", "\t\tpass")
	cat.reload()
	# План ходки носильщик помнит тридцать кадров физики, а они здесь стоят.
	var carrier: GDScript = load("res://scripts/machines/work_carrier.gd")
	carrier.source_code = carrier.source_code.replace("PLAN_KEEP: int = 30", "PLAN_KEEP: int = 0")
	carrier.reload()
	# Кошелёк в сценариях не тратят, рыбки в нём даром.
	var rod: GDScript = load("res://scripts/machines/work_rod.gd")
	rod.source_code = rod.source_code.replace("Game.wallet() >= Balance.FISH_RESTOCK", "true") \
			.replace('from == "wallet" and not Game.creative', "false")
	rod.reload()
	var scene := Node2D.new()   # тени и вещи живут в сцене
	root.add_child(scene)
	current_scene = scene
	_wake_lake(scene)
	_enter()


## Озеро с лапой. Имя рощи и пойманного зайчика игра помнит в профиле того, кто снимает эталон, — здесь профиль
## не трогаем.
func _wake_lake(scene: Node2D) -> void:
	_echo = _rewrite("res://scripts/world/star_echo.gd", [
		["const HIT := ", "static var glint_told: bool = false\nconst HIT := "],
		['Profile.read_flag("story", "glint")', "glint_told"],
		['Profile.write_flag("story", "glint")', "glint_told = true"],
		["Profile.write_grove(d)", "pass"],
	]).new()
	_echo.set_process(false)   # её кадры считает _frame
	scene.add_child(_echo)


## Тени сверяются шаг в шаг, поэтому время и случай у них свои: вместо часов процессора — `now_ms`,
## вместо общего генератора — `dice`, по нему видно каждый бросок.
func _tame_shades() -> void:
	_shades = load("res://scripts/entities/phantom.gd")
	_shades.source_code = _shades.source_code.replace("Time.get_ticks_msec()", "now_ms") \
			.replace("get_physics_process_delta_time()", "(1.0 / 60.0)") \
			.replace("randf_range(", "dice.randf_range(").replace("randf()", "dice.randf()") \
			+ "\n\nstatic var now_ms: int = 0\nstatic var dice := RandomNumberGenerator.new()\n"
	if _shades.reload() != OK:
		printerr("Тени не собрались")
		quit(1)


## Котик входит в мир. В игре у каждой загрузки он новый.
func _enter() -> void:
	if _hero != null:
		_hero.free()
	_hero = load("res://scripts/entities/player.gd").new()
	root.add_child(_hero)
	_hero.set_physics_process(false)
	_hero.add_to_group("player")   # по этой группе вещи находят героя
	_game.player = _hero
	_game.local_player = _hero
	_game.players = [_hero]
	_ears.hero = _hero


func _run() -> void:
	_prepare()
	var files: Array = []
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	for i in biomes.size():
		files.append(_live(SEEDS[i % SEEDS.size()], biomes[i], -1))
	# Деревня стоит не там, где её теперь ставит генератор: миру больше месяца.
	for i in 4:
		files.append(_live(SEEDS[1 + i % 2], ["meadow", "snow", "hell", "forest"][i], i))
	files.append(_resort())
	files.append(_garden())
	# Миры прошлых релизов, как их записала сама старая игра.
	for tag in RELEASES:
		files.append(FileAccess.get_file_as_bytes("res://tools/fixtures/saves/%s.sav" % tag))
	var cases: Array = []
	for file: PackedByteArray in files:
		if not _open(file):
			return
		var case := _describe(file)
		case.merge(_dress(cases.size()))
		case["aims"] = _aims()
		case["beds"] = _beds()
		case["ripe"] = _ripen()
		case["save"] = var_to_bytes(_save.gather())
		_share_dice()
		case["life"] = _relive()
		case["lit"] = _lit()
		case["lived"] = var_to_bytes(_save.gather())
		cases.append(case)
	load("res://scripts/world/world_pack.gd").clear()   # новые игры — без файла мира
	print("Миры из файлов — %d в %s, в среднем %d мкс на кадр жизни" % [cases.size(), OUTPUT,
			_spent / (cases.size() * SECONDS * 60)])
	_finish(OUTPUT, {"worlds": cases, "fresh": _fresh(), "kinds": _kinds(), "dawns": _dawns()})


## Космосклон: у него свои блоки, небо и сутки. Сохранение начал сервер, и котика в нём нет — ставим своего.
func _resort() -> PackedByteArray:
	if not _open(FileAccess.get_file_as_bytes("res://worlds/save_kosmosklon.sav")):
		return PackedByteArray()
	_hero.global_position = _world.spawn_point
	return _save.encode(_save.gather())


## Звёздный сад: тяжесть слабая, сутки длиннее, плоды зреют быстрее, а у жителей свои имена и просьбы.
func _garden() -> PackedByteArray:
	var error: String = load("res://scripts/world/world_pack.gd").apply_text(FileAccess.get_file_as_string("res://worlds/star_garden.json"))
	if error != "":
		printerr("Файл мира не применился: ", error)
		_broken = true
	return _live(SEEDS[1], "meadow", -1)


## Открыть файл, как это делает игра: навыки котик получает из профиля до загрузки.
func _open(file: PackedByteArray) -> bool:
	_enter()
	# Кроме «Котячьей удачи»: вторую руду даёт случай, его проверяет тест ядра.
	_hero.apply_skills(Skills.unpack(_rng.randi() & 0xFCFF))
	var data: Dictionary = _save.decode(file)
	_save.title = data.get("title", "")
	# Память прошлого мира: тот же сид игра не перестраивает, сытую белку помнит до выхода, а часы
	# волны и склада — и после загрузки.
	_world.world_seed = -1
	_game.squirrel_fed = {}
	_game.voyage._cargo_t = 0.0
	_game.voyage._fort_t = 0.0
	_game._objective_t = 0.0
	_game._waters_t = 0.0
	# То же с экраном: комната хозяина и строка налёта остались от прошлого мира.
	var hud: Node = root.get_node("UI").hud
	hud._guide_site = Vector2i(-1, -1)
	hud._guide_look_at = -INF
	hud.raid_line = ""
	_threat.reset()
	_forget_mobs()
	_settle_cat()
	_shades._shared_player_light_ms = -1000000
	_echo.glint_told = false   # мир открывает новый котик, и зайчика он ещё не видел
	# Тень налёта, которая ждёт в файле, выйдет с тем же случаем, что и в ядре, а клетка под ней гудит уже
	# сейчас.
	_shades.dice.seed = int(data["seed"]) ^ _bits(float(data["game"]["game_time"])).to_int()
	_ears.forget()
	if _save.apply(data):
		for cat in get_nodes_in_group("village_cat"):
			if cat.is_queued_for_deletion():
				cat.remove_from_group("village_cat")   # в игре житель прошлого мира плитку уже не нажмёт
		_forget_cows()
		_sweep_things()
		_share_dice()
		return true
	printerr("Игра не открыла свой файл: ", _save.last_error)
	quit(1)
	return false


## Коровки, которых в мире уже нет: в игре они исчезли бы к концу кадра, а кадров здесь нет, и взрыв
## искал бы место и для них.
func _forget_cows() -> void:
	for cow in get_nodes_in_group("bird_splash_cow"):
		if cow.is_queued_for_deletion():
			cow.remove_from_group("bird_splash_cow")


## Вещи, которые слились с соседними: в игре к концу кадра их уже нет, а здесь взрыв обходил бы и их.
func _sweep_things() -> void:
	for e in current_scene.get_children():
		if e.get_script() == _items and e.is_queued_for_deletion():
			e.free()


## Кто придёт к прилавку после загрузки, в игре решает случай этого запуска. Здесь он с ядром один.
func _share_dice() -> void:
	for m: Node2D in _world.machines.values():
		if m.kind == "Stall":
			m._rng.seed = _bits(m._next_t).to_int()


## Большой Мур, котёнок, ниндзя, черви и птицы прошлого мира и всё, что о них помнит игра: она решает раз за ночь,
## придёт ли отряд, прилетит ли стая и будет ли набег, а место для дома Мура ищет один раз.
func _forget_mobs() -> void:
	for node in get_nodes_in_group("cat_mob") + get_nodes_in_group("shuriken") + get_nodes_in_group("bird"):
		node.free()
	_game._ninja_night = -1
	_game._ninja_came = -1
	_game._bird_night = -1
	_game._giant = null
	_game._giant_seed = -1
	_game._kitten = null
	_game._worm = null
	_game._worm_met = null
	_game._worm_rest_day = -1
	_game._worm_alone_t = 0.0
	_game._worm_check_t = 0.0
	_game._worm_tries = 0
	_game._raids = null
	load("res://scripts/entities/cat_mob.gd")._next_id = 1
	load("res://scripts/entities/ninja_cat.gd")._crack_told = {}
	load("res://scripts/entities/shuriken.gd")._pick_told = {}


## Радужный кот снова сидит в ядре сытый: в файл игра его не пишет.
func _settle_cat() -> void:
	for cat in get_nodes_in_group("rainbow_cat"):
		cat.free()
	_game.cat_state = _game.CatState.IN_CORE
	_game.cat_charge = Balance.CAT_RECHARGE
	_game._cat_night = false
	_game._core_cat_hatched = false


## Котик со своей нашивкой, окрасом и ником: их запомнит дерево, которое он посадит.
func _dress(number: int) -> Dictionary:
	var cells := PackedByteArray()
	var threads: int = _rng.randi_range(1, 15)
	for i in Atelier.CELLS:
		cells.append(_rng.randi_range(1, threads) if _rng.randi_range(0, 2) == 0 and number % 4 > 0 else 0)
	_hero.set_chest(cells)
	_hero.threads = 0xFFFF   # новую нитку света вшивает ателье, а его в ядре ещё нет
	_hero.look = _rng.randi_range(0, 0xFFFF)
	_hero.nick = NICKS[number % NICKS.size()]
	return {"patch": Atelier.encode(cells), "look": _hero.look, "nick": _hero.nick}


## Скрипт игры с заменами в тексте. Каждая должна найтись.
func _rewrite(path: String, swaps: Array) -> GDScript:
	var script: GDScript = load(path)
	for pair: Array in swaps:
		assert(script.source_code.contains(pair[0]), pair[0])
		script.source_code = script.source_code.replace(pair[0], pair[1])
	if script.reload() != OK:
		printerr("Не собрался ", path)
		quit(1)
	return script


func _finish(path: String, data: Dictionary) -> void:
	if _broken:
		quit(1)
		return
	# Перед выходом игра проживёт ещё кадр сама, а мира у части эталонов и не было: стучать некуда.
	load("res://scripts/world/knock.gd").staged = false
	# Не все эталоны строят мир: тетрадь схем сразу пишет ответ, минуя _prepare.
	if _seven != null:
		_seven.staged = false
		_roll_fx.stop()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var out := FileAccess.open(path, FileAccess.WRITE)
	if out == null:
		printerr("Не удалось создать ", path)
		quit(1)
		return
	out.store_buffer(var_to_bytes(data))
	quit(0 if out.get_error() == OK else 1)


## Файлы миров, в которых ещё ничего не случилось: с ними сверяется новая игра.
func _fresh() -> Array:
	var files: Array = []
	for i in SEEDS.size():
		_save._clear_world_nodes()
		_world.biome = ["city", "snow", "meadow"][i]
		_world.generate(SEEDS[i])
		_game.voyage.reset()
		_game.time_of_day = 0.04
		_game.day_number = 1
		_game.game_time = 0.0
		_game.flora = []
		_game.waters = []
		_game.waters_key = ""
		_save.title = ""
		_threat.reset()
		files.append(_save.encode(_save.gather()))
	return files


## Шесть рассветов подряд в каждом краю: лес и колоски поредели, руду выкопали.
func _dawns() -> Array:
	var cases: Array = []
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	for i in biomes.size():
		_rng.seed = 900 + i
		_save._clear_world_nodes()
		_world.biome = biomes[i]
		_world.generate(SEEDS[i % SEEDS.size()])
		_game.voyage.reset()
		_game.day_number = _rng.randi_range(1, 90)
		_game.game_time = _rng.randf_range(0.0, 40000.0)
		_threat.reset()
		_mine()
		_thin_plants()
		var file: PackedByteArray = _save.encode(_save.gather())
		if not _open(file):
			return []
		_world._lava_timer = 0.0
		_world.lava_ticks = 0
		var days: Array = []
		for day in 6:
			var x: int = _rng.randi_range(4, _world.W - 5)
			_hero.global_position = _world.cell_to_world(Vector2i(x, _world.surface[x] - 1))
			_game.time_of_day = 0.0399
			for frame in 160:
				_frame()
			days.append({"hero": _hero.global_position, "tiles": _world.tiles.duplicate(), "plants": _all_plants()})
		cases.append({"file": file, "skills": Skills.pack(_hero.skills), "days": days})
	return cases


# ------------------------------------------------------------------ ЖИЗНЬ МИРА

## Построить мир, прожить в нём и записать. shift ≥ 0 — увести деревню на другое место.
func _live(seed_value: int, biome: String, shift: int) -> PackedByteArray:
	_rng.seed = seed_value + biome.hash() + shift
	_world.biome = biome
	_world.village_force = -1
	if shift >= 0:
		_world.world_seed = seed_value
		_world.village_force = (_world._pick_village_mode() + 1 + shift % 2) % 3
	_save._clear_world_nodes()
	_world.generate(seed_value)
	_game.voyage.reset()
	_world.village_force = -1
	_game.farm = {}
	# В каждом втором мире вот-вот рассветёт: взойдут деревья, вернётся руда.
	_game.time_of_day = [_rng.randf(), _rng.randf_range(0.036, 0.0395)][_rng.randi_range(0, 1)]
	_game.day_number = _rng.randi_range(1, 90)
	_game.game_time = _rng.randf_range(0.0, 40000.0)
	_evening()
	_game.light_blooms = _rng.randi_range(0, 1)
	_game.star_song.load_state({}, false)   # роща за озером в прошлом мире могла и проснуться
	_game.brew_state = _rng.randi_range(0, 3)
	_game.voyage.home_seed = SEEDS[_rng.randi_range(0, 2)]
	_terrain()
	_mine()
	_buildings()
	_angling()
	_plants()
	_loot()
	_pose()
	# Схемы прожили несколько секунд: по проводам бежит свет, вода ещё течёт.
	for frame in 90:
		_game.game_time += FRAME
		if frame % 3 == 0:
			_world._fluid_tick()
		_world.beams.clock(_game.game_time)
		if _world.beams.dirty:
			_world.beams.rebuild()
			_world.update_light_doors()
	_save.title = ["", "Замок у синего озера"][_rng.randi_range(0, 1)]
	if biome == "hell" and shift == -1:
		# На второй день до фонтана полсекунды. За восемь секунд проверки
		# успеем услышать гул, увидеть зарево и дождаться первых камней.
		_threat.reset()
		_game.day_number = Balance.VOLCANO_EVERY
		_game.time_of_day = _game.play_phase(Balance.VOLCANO_AT - 0.5)
		_hero.global_position = _world.volcano.rim_at() + Vector2(0, -176)
	_before_writing()
	var data: Dictionary = _save.gather()
	if shift >= 0:
		_age(data["world"], data["game"])
	return _save.encode(data)


## Мир прожит, сейчас его запишут. Сверка самых старых миров здесь его ещё старит.
func _before_writing() -> void:
	pass


## Состарить файл. Дороги в спрятанный Мурград и проходов под курортом ещё нет, на их месте
## порода: игра пробьёт её при загрузке, но не в столбе, который игрок перестроил. Колосков,
## каучука и прочих поздних растений файл не помнит, а место под ними кое-где занято.
func _age(layers: Dictionary, game: Dictionary) -> void:
	layers.erase("village_way")
	layers.erase("ski_arches")
	var blocks: Dictionary = {}
	var well: Vector3i = _world.village_well
	for y in range(well.y, well.z + 1):
		blocks[Vector2i(well.x, y)] = IDs.T.STONE
	if not _world.ski_resort.is_empty():
		for x: int in _world.SKI_POSTS:
			for k in _world.SKI_ARCH:
				var rebuilt: bool = x == _world.SKI_POSTS[2] and k == 1
				blocks[Vector2i(_world.ski_resort["x0"] + x, _world.ski_resort["gy"] - 1 - k)] = IDs.T.LOG if rebuilt else IDs.T.STONE
	var late: Array = load("res://scripts/entities/plant.gd").LATE_KINDS
	var specs: Array = []
	for i in _world.plants.size():
		var p: Node2D = _world.plants[i]
		if p.born >= 0.0 or not (late.has(p.kind) or p.late):
			specs.append(game["plants"][i])
		elif _rng.randi_range(0, 1) == 0:
			blocks[_world.world_to_cell(p.home_pos) - Vector2i(0, _rng.randi_range(1, 5))] = IDs.T.LOG
	# Первого дерева тогда не сажал и генератор: номера остальных на единицу меньше.
	game["plants"] = specs.slice(1)
	var tiles: PackedByteArray = layers["tiles"]
	for c: Vector2i in blocks:
		if _world.in_bounds(c.x, c.y) and _world.get_tile_v(c) == IDs.T.AIR and not _world.machines.has(c):
			tiles[c.y * _world.W + c.x] = blocks[c]
	layers["tiles"] = tiles


## Ночь застали где угодно: она не началась, идёт, кто-то вот-вот выйдет, волну уже отозвали.
func _evening() -> void:
	_threat.reset()
	_threat._rng.seed = _rng.randi()
	_threat.active = _game.is_night() and _rng.randi_range(0, 2) > 0
	if not _threat.active:
		return
	_threat.night_day = _game.day_number
	_threat.budget = _rng.randf_range(2.0, 12.0)
	_threat.roster = _threat.plan_roster(_threat.budget, _game.day_number, false)
	_threat.spawn_timer = _rng.randf_range(0.0, 3.0)
	_threat.wave_pause = [0.0, 30.0][_rng.randi_range(0, 1)]
	_threat._pack_seq = _rng.randi_range(0, 9)
	_threat.spawned_total = _rng.randi_range(0, 40)
	if _rng.randi_range(0, 1) == 0:
		_threat.telegraph(_world.vents[_rng.randi_range(0, _world.vents.size() - 1)], "swarm")


func _somewhere() -> Vector2i:
	return Vector2i(_rng.randi_range(4, _world.W - 5), _rng.randi_range(4, _world.H - 6))


## Свободная клетка в небе над рельефом.
func _aloft() -> Vector2i:
	while true:
		var x: int = _rng.randi_range(6, _world.W - 7)
		var c := Vector2i(x, _rng.randi_range(2, maxi(3, _world.surface[x] - 3)))
		if _world.get_tile_v(c) == IDs.T.AIR and not _world.machines.has(c):
			return c
	return Vector2i.ZERO


func _terrain() -> void:
	for i in 500:
		var c := _somewhere()
		if _world.get_tile_v(c) != IDs.T.BEDROCK:
			_world.set_tile(c.x, c.y, TILES[_rng.randi_range(0, TILES.size() - 1)])
	for i in 12:
		_world.pour_fluid(_aloft(), _rng.randi_range(4, 60))
	for i in 200:
		_world.set_sheath(_somewhere(), _rng.randi_range(0, 3))
	var cut: Dictionary[int, int] = {}
	for i in 40:
		cut[_rng.randi_range(0, _world.W - 1)] = _rng.randi_range(20, 120)
	_world.cut_sky(cut)
	var seen: PackedByteArray = _world.explored
	for i in 30:
		var at := _somewhere()
		for y in range(at.y, mini(at.y + 12, _world.H)):
			for x in range(at.x, mini(at.x + 20, _world.W)):
				seen[y * _world.W + x] = 1
	_world.explored = seen


## Часть руды выкопали, а одну выбрали всю.
func _mine() -> void:
	var rare: int = ORES[_rng.randi_range(0, ORES.size() - 1)]
	for i in _world.tiles.size():
		var id: int = _world.tiles[i]
		if ORES.has(id) and (id == rare or _rng.randf() < 0.2):
			_world.set_tile(i % _world.W, i / _world.W, IDs.T.STONE if _rng.randf() < 0.7 else IDs.T.AIR)


func _buildings() -> void:
	var kinds: Array[String] = ["Pylon", "Scoreboard", "SkiRental"]
	for def: Dictionary in root.get_node("DB").item_defs.values():
		var place := String(def.get("place", ""))
		if place.begins_with("machine:"):
			kinds.append(place.trim_prefix("machine:"))
	for kind in kinds:
		_build(kind, _aloft())
	# Тесная схема высоко в небе: постройки светят друг в друга и открывают двери.
	for number in 3:
		var corner := Vector2i(60 + 180 * number + _rng.randi_range(0, 60), 3)
		for i in 24:
			var c := corner + Vector2i(_rng.randi_range(0, 23), _rng.randi_range(0, 9))
			_world.set_tile(c.x, c.y, [IDs.T.LIGHT_DOOR, IDs.T.LIGHT_DOOR_OPEN, IDs.T.GLASS][_rng.randi_range(0, 2)])
		for i in 70:
			_build(CIRCUIT[_rng.randi_range(0, CIRCUIT.size() - 1)],
					corner + Vector2i(_rng.randi_range(0, 23), _rng.randi_range(0, 9)))
	for number in 12:
		_workshop(_aloft())
	for number in 24:
		_farm(_aloft())
	# Пульты на земле: заводной котик ходит по холмам.
	for number in 6:
		var x: int = _rng.randi_range(6, _world.W - 7)
		var c := Vector2i(x, _world.surface[x] - 1)
		if _world.get_tile_v(c) == IDs.T.AIR and not _world.machines.has(c):
			_build("Clockwork", c)
			_build("Chest", c + Vector2i([-1, 1, 2, -2][_rng.randi_range(0, 3)], 0))
	# Плитка у порога: гуляя, хозяин на неё наступает.
	for cat: Node2D in _world.village_npcs:
		_build("Plate", _world.world_to_cell(cat.home))
	# В одних мирах небесный сундук уже забрали, в других он на месте.
	var sky: Vector2i = _world.sky_cache.get("cell", Vector2i(-1, -1))
	if _world.machines.has(sky) and _rng.randi_range(0, 1) == 0:
		var chest: Node = _world.machines[sky]
		_world.machines.erase(sky)
		chest.free()


## Горелка или огонёк, вокруг сундуки с топливом, датчики следят за полным и пустым.
func _workshop(c: Vector2i) -> void:
	_build(["Burner", "Burner", "Ember", "Accumulator"][_rng.randi_range(0, 3)], c)
	for side: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
		_build(["Chest", "Chest", "Sensor", "Plate"][_rng.randi_range(0, 3)], c + side)
		var chest: Node = _world.machines.get(c + side)
		if chest != null and chest.kind == "Chest":
			_stock(chest, _rng.randi_range(0, 3))
			_build("Sensor", c + side * 2)
	for at: Vector2i in _world.machines:
		var sensor: Node = _world.machines[at]
		if sensor.kind == "Sensor" and maxi(absi(at.x - c.x), absi(at.y - c.y)) <= 2:
			sensor.dir = [3, 5][_rng.randi_range(0, 1)]


## Хозяйство под лучом: грядка отдаёт волокно прессу, пресс — в сундук, раздатчик берёт из сундуков
## рядом. Иногда что-нибудь повёрнуто не туда.
func _farm(c: Vector2i) -> void:
	var kind: String = FARM[_rng.randi_range(0, FARM.size() - 1)]
	var at := c + Vector2i(_rng.randi_range(2, 4), 0)
	_build("Burner", c)
	_build(kind, at)
	var lamp: Node = _world.machines.get(c)
	var m: Node = _world.machines.get(at)
	if lamp == null or lamp.kind != "Burner" or m == null or m.kind != kind:
		return
	lamp.dir = 0
	lamp.color = [7, _rng.randi_range(1, 7)][_rng.randi_range(0, 1)]
	lamp.burn_left = 60.0
	lamp.enabled = true
	if kind == "Dispenser" or kind == "Launcher":
		_build("Blinker", c + Vector2i.RIGHT)
	match kind:
		"SporeBed":
			m.dir = 1
			_build("Press", at + Vector2i.DOWN)
			_build("Chest", at + Vector2i.DOWN * 2)
			var press: Node = _world.machines.get(at + Vector2i.DOWN)
			if press != null and press.kind == "Press":
				press.dir = 3
		"Press":
			m.dir = [1, 3][_rng.randi_range(0, 1)]
			_build("Chest", at + Vector2i.DOWN)
			_build("Chest", at + Vector2i.UP)
			var front: Vector2i = [Vector2i.DOWN, Vector2i.UP][int(m.dir == 3)]
			var feed: Node = _world.machines.get(at + front)
			var back: Node = _world.machines.get(at - front)
			_fill_fiber(feed)
			if back != null and back.kind == "Chest" and _rng.randi_range(0, 1) == 0:
				_stock(back, 3)
				if feed != null and feed.kind == "Chest" and _rng.randi_range(0, 1) == 0:
					# Работа кончилась, а последние панели некуда положить.
					_stock(feed, 0)
					m.batch = 0
					m.queued = 0
					m.job = 0.0
					m.out_buf = _rng.randi_range(1, 4)
		"Dispenser":
			m.dir = [0, 1, 3][_rng.randi_range(0, 2)]
			var nose: Vector2i = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP][m.dir]
			for side: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.UP]:
				if side != nose and _rng.randi_range(0, 2) > 0:
					_build("Chest", at + side)
					var chest: Node = _world.machines.get(at + side)
					if chest != null and chest.kind == "Chest" and _rng.randi_range(0, 1) == 0:
						_stock(chest, 2)
			if _rng.randi_range(0, 3) == 0 and _world.get_tile_v(at + nose) == IDs.T.AIR and not _world.machines.has(at + nose):
				_world.set_tile(at.x + nose.x, at.y + nose.y, IDs.T.STONE)
			for i in 2:
				# Такое же топливо уже лежит неподалёку, иногда чуть дальше, чем он смотрит.
				var spot: Vector2i = at + nose * _rng.randi_range(-2, 5) + Vector2i(nose.y, nose.x) * _rng.randi_range(-3, 3)
				var thing: Node2D = _items.drop(FUEL[_rng.randi_range(0, 2)], 1, _world.cell_to_world(spot))
				thing.grounded = true
				thing.vel = Vector2.ZERO
		"Oven":
			_larder(at)
	if m.can_turn and _rng.randi_range(0, 3) == 0:
		m.dir = _rng.randi_range(0, 3)


## Берега в небе: чаша из стекла, удочка на её краю, рядом копилка, сундук с кормом, датчик. Воды то
## вдоволь, то на донышке, иногда она подо льдом. Рыбы в озёрах и прудах сколько придётся.
func _angling() -> void:
	_game.waters = []
	_game.waters_key = ""
	_fishery.ensure()
	for number in 10:
		var c := _aloft()
		var size := Vector2i(_rng.randi_range(1, 8), _rng.randi_range(1, 4))
		for x in range(c.x, c.x + size.x + 2):
			for y in range(c.y, c.y + size.y + 1):
				var wall: bool = x == c.x or x == c.x + size.x + 1 or y == c.y + size.y
				_world.set_tile(x, y, IDs.T.GLASS if wall else IDs.T.ICE if number % 4 == 0 and y == c.y else IDs.T.WATER)
		var left: bool = _rng.randi_range(0, 1) == 0
		var shore := Vector2i(c.x if left else c.x + size.x + 1, c.y - 1)
		var away := -1 if left else 1
		_build("Rod", shore)
		_build("Pail", shore + Vector2i(away, _rng.randi_range(0, 1)))
		_build(["Chest", "OrderBox"][_rng.randi_range(0, 1)], shore + Vector2i(away * _rng.randi_range(2, 7), 0))
		_build("Sensor", shore + Vector2i.UP)
		var sensor: Node = _world.machines.get(shore + Vector2i.UP)
		if sensor != null and sensor.kind == "Sensor":
			sensor.dir = [3, 5][_rng.randi_range(0, 1)]
		var body: Dictionary = _fishery.body_at(Vector2i(c.x + 1, c.y + size.y - 1))
		if not body.is_empty():
			body["owner"] = [-1, 0, 77][_rng.randi_range(0, 2)]
	for body: Dictionary in _game.waters:
		body["fish"] = [0.0, _rng.randf_range(0.0, 3.0), _rng.randf_range(0.0, 24.0)][_rng.randi_range(0, 2)]
		body["fed"] = [0.0, 0.0, _rng.randf_range(0.0, 9.0)][_rng.randi_range(0, 2)]
		if _rng.randi_range(0, 4) == 0:
			body["cap"] = 0
	for at: Vector2i in _world.machines:
		var chest: Node = _world.machines[at]
		if chest.kind == "Chest" and _rng.randi_range(0, 3) == 0:
			chest.slots[_rng.randi_range(0, 9)] = load("res://scripts/core/item_stack.gd").new(
					[IDs.I.APPLE, IDs.I.CHERRY, IDs.I.COCONUT, IDs.I.MUSHROOM, IDs.I.SEED_SPRUCE][_rng.randi_range(0, 4)],
					_rng.randi_range(1, 4))


## Куда печка кладёт готовое: сундуки и ящики то вплотную, то дальше, чем она достаёт.
func _larder(at: Vector2i) -> void:
	for i in 4:
		var c := at + Vector2i(_rng.randi_range(-7, 7), _rng.randi_range(-3, 3))
		_build(["Chest", "Chest", "Chest", "OrderBox", "RequestBox"][_rng.randi_range(0, 4)], c)
		var box: Node = _world.machines.get(c)
		if box != null and "slots" in box and _rng.randi_range(0, 1) == 0:
			_stock(box, [0, 2, 3][_rng.randi_range(0, 2)])
		if box != null and box.kind == "OrderBox":
			for k in 3:
				var id: int = load("res://scripts/machines/oven.gd").BAKES[_rng.randi_range(0, 4)]
				if box.row_of(id) < 0:
					box.want_id[k] = id
					box.want_n[k] = _rng.randi_range(1, 3)


## Печка: припасов на несколько закладок или чего-то не хватает, внутри что-нибудь печётся.
func _fill_oven(m: Node) -> void:
	m.bake = _rng.randi_range(0, 4)
	m.in_oven = _rng.randi_range(0, 4)
	for part: Array in m.recipe(m.bake):
		for id: int in part[0]:
			if _rng.randi_range(0, 4) > 0:
				m.stock[id] = _rng.randi_range(1, 4) * part[1]
	m.baking = _rng.randi_range(0, 1) == 1
	m.job = [_rng.randf_range(0.0, 6.0), 5.99][_rng.randi_range(0, 1)]
	if m.baking:
		for part: Array in m.recipe(m.in_oven):
			m._in_work[part[0][0]] = part[1]
	m.made = _rng.randi_range(0, 9)


## Котёл: дары по рецепту этого мира или края из книги, а то и как попало. Чаще всего он на огне.
func _fill_pot(m: Node) -> void:
	var Brew: GDScript = load("res://scripts/core/brew.gd")
	var lands: Array = load("res://scripts/world/biomes.gd").ORDER
	var gifts: Array = Brew.all_gifts()
	for i in 20:
		gifts.push_back(gifts.pop_at(_rng.randi_range(0, gifts.size() - 1)))
	m.last = gifts.slice(0, _rng.randi_range(0, 3))
	m.last_hits = _rng.randi_range(-1, 3)
	match _rng.randi_range(0, 3):
		0:
			gifts = Brew.recipe(_world.world_seed, _world.biome)
		1:
			gifts = Brew.land_recipe(_game.voyage.home_seed, lands[_rng.randi_range(0, 7)])
		2:
			gifts = Brew.larder(_world.biome)
	m.pot = gifts.slice(0, [0, 1, 2, 3, 3, 3][_rng.randi_range(0, 5)])
	m.brewing = _rng.randi_range(0, 4) > 0
	m.job = [_rng.randf_range(0.0, 6.0), 5.99][_rng.randi_range(0, 1)]
	m._cook_book = [0, 255, _rng.randi_range(0, 255)][_rng.randi_range(0, 2)]
	m.brews = _rng.randi_range(0, 9)


## Сундук с волокном. Иногда его мало или рядом лежит чужое.
func _fill_fiber(chest: Node) -> void:
	if chest == null or chest.kind != "Chest":
		return
	for i in chest.slots.size():
		var rest: ItemStack = ItemStack.new() if _rng.randi_range(0, 3) > 0 else _stack()
		chest.slots[i] = ItemStack.new(IDs.I.SPORE_FIBER, _rng.randi_range(1, 5)) if _rng.randi_range(0, 7) == 0 else rest


## Сундук пустой, с одной стопкой топлива, с двумя или полный.
func _stock(chest: Node, amount: int) -> void:
	for i in chest.slots.size():
		var filled: bool = amount == 3 or i < amount
		var item: int = FUEL[_rng.randi_range(0, 2)] if filled else IDs.I.NONE
		chest.slots[i] = load("res://scripts/core/item_stack.gd").new(item, _rng.randi_range(1, 3) if filled else 0)


func _build(kind: String, c: Vector2i) -> void:
	if not _machines.place_machine(kind, c):
		return
	var m: Node = _world.machines[c]
	m.dir = _rng.randi_range(0, m.turn_steps - 1) if m.can_turn else 0
	m.max_hp = 100.0 + _rng.randi_range(0, 3) * 50.0
	m.hp = m.max_hp * _rng.randf()
	m.progress = _rng.randf()
	m.work_time = _rng.randf_range(0.0, 900.0)
	m.permanent = _rng.randf() < 0.1
	m.turn_free = m.permanent and _rng.randf() < 0.5
	m.placed_by = _rng.randi() if _rng.randf() < 0.3 else 0
	m.raid_stopped = _rng.randf() < 0.1
	if m is Object and "slots" in m:
		for i in _rng.randi_range(0, m.slots.size()):
			m.slots[_rng.randi_range(0, m.slots.size() - 1)] = _stack()
		m.owner_uid = _rng.randi() if _rng.randf() < 0.5 else -1
		m.stash = _rng.randf() < 0.3
		if m.owner_uid >= 0:
			for stack in m.slots:
				stack.garden_crop = _rng.randi_range(0, stack.count)
	_tune(m)
	# Маяк выводит прочность из цвета, печка — готовность из начинки: пусть запись будет такой,
	# какая бывает в игре.
	m.load_state(m.save_state())


## Настройки построек, от которых зависит луч, и то, что хозяйство успело накопить: чаще всего
## чуть меньше, чем нужно.
func _tune(m: Node) -> void:
	match m.kind:
		"Barrel":
			m.water = minf(4.0, _rng.randi_range(0, 4) + [0.0, 0.97, 0.99, _rng.randf()][_rng.randi_range(0, 3)])
		"Cauldron":
			_fill_pot(m)
		"Clockwork":
			_wind(m)
		"Dispenser":
			m.gift = _rng.randf() < 0.3
		"Dynamite", "AtomBomb":
			if _rng.randi_range(0, 1) == 0:
				m.fuse_left = _rng.randf_range(0.1, m.fuse_time())
				m.lit_by = _rng.randi_range(0, 1)
				m.by_beam = _rng.randi_range(0, 1) == 0
			m.beam_on = _rng.randi_range(0, 1) == 0
		"FlowerLamp":
			m.petal = _rng.randi_range(0, 8)
		"Goal", "Hoop":
			m.score = [0, _rng.randi_range(0, 99), 98][_rng.randi_range(0, 2)]
		"LightBud":
			_grow_bud(m)
		"Oven":
			_fill_oven(m)
		"Press":
			m.batch = [0, 2, 2][_rng.randi_range(0, 2)]
			m.queued = _rng.randi_range(0, 1) if m.batch > 0 else 0
			m.job = _rng.randf_range(0.0, 8.0) if m.batch > 0 else 0.0
			m.out_buf = [0, _rng.randi_range(0, 8), 8][_rng.randi_range(0, 2)]
			m.made = _rng.randi_range(0, 99)
			m.pushed = _rng.randi_range(0, 99)
		"Siren":
			m.charge = [_rng.randf_range(0.0, 20.0), 19.5, 20.0][_rng.randi_range(0, 2)]
			m.charging = _rng.randf() < 0.5
			m.blasts = _rng.randi_range(0, 9)
		"SporeBed":
			m.tray = _rng.randi_range(0, 4)
			m.grow = _rng.randf_range(0.0, 12.0) if m.tray < 4 else 0.0
			m.made = _rng.randi_range(0, 99)
		"Burner":
			for i in _rng.randi_range(0, 3):
				m.add_fuel(FUEL[_rng.randi_range(0, 2)], _rng.randi_range(1, 4))
			if _rng.randf() < 0.6:
				m.color = FLAMES[_rng.randi_range(0, 3)]
				m.burn_left = [_rng.randf_range(0.0, 5.0), 60.0][_rng.randi_range(0, 1)]
			m.enabled = _rng.randf() < 0.9
		"Ember":
			m.color = 1 << _rng.randi_range(0, 2)
			m.coal = _rng.randi_range(0, 8)
			m.burn_left = maxf(0.0, _rng.randf_range(-4.0, 8.0))
		"Mirror":
			m.half = _rng.randf() < 0.3
		"ColorGlass":
			m.filter = m.FILTERS[_rng.randi_range(0, 5)]
		"Shutter":
			m.mode = _rng.randi_range(0, 1)
		"Lever", "Sensor", "Plate":
			m.on = _rng.randi_range(0, 1) == 1
		"Button":
			m.hold_left = _rng.randf_range(-1.0, 2.0)
			m.on = m.hold_left > 0.0
		"Pharos":
			m.lens = _rng.randf() < 0.3
		"Neuron":
			for side in 4:
				m.weights[side] = _rng.randi_range(m.W_MIN, m.W_MAX)
			m.threshold = _rng.randi_range(-2, 4)
		"Accumulator":
			m.color = FLAMES[_rng.randi_range(0, 3)]
			m.stored = maxf(0.0, _rng.randf_range(-30.0, 120.0))
			m.mode = _rng.randi_range(0, 1)
		"Counter":
			m.value = _rng.randi_range(0, m.base() - 1)
		"Basket", "Cart", "Bench", "Lumber", "Rod", "Guard":
			_hire_someone(m)
		"OrderBox":
			_write_orders(m)
		"Stall":
			_open_shop(m)
		"Mail":
			_open_mail(m)
		"Pail":
			m.owner_uid = [-1, 0, 0, 77][_rng.randi_range(0, 3)]
			m.owner_nick = NICKS[_rng.randi_range(0, 2)]
			m.fish = _rng.randi_range(0, 30)
			m.mail_fish = _rng.randi_range(0, m.fish)
			m.level = _rng.randi_range(1, 3)
			if _rng.randi_range(0, 1) == 0:
				m.robbed = _rng.randi_range(1, 5)
				m.robbed_day = _game.day_number - _rng.randi_range(0, 2)


## Пульт посреди дела: котик где-то в стороне, с грузом и краской на полу, а программа идёт, встала или стоит. Блоки на ленте
## сходятся не всегда.
func _wind(m: Node) -> void:
	for i in _rng.randi_range(0, 12):
		m.add_cmd(_rng.randi_range(0, m.tape_len()), _rng.randi_range(1, 17))
	var count: int = m.tape_len()
	for i in count:
		m.set_num(i, _rng.randi_range(2, 9))
	if count > 0 and _rng.randi_range(0, 3) == 0:
		m.tape[_rng.randi_range(0, count - 1)] = m.byte_of(_rng.randi_range(8, 12))
	m.state = _rng.randi_range(0, 3) if count > 0 else 0
	if m.state == m.St.RUN or m.state == m.St.FAIL:
		m.cur = _rng.randi_range(0, count - 1)
		m.pc = m.cur
		for i in count:
			m._reps[i] = _rng.randi_range(0, 9) if m.cmd_at(i) == m.Cmd.REPEAT else 0
	if m.state == m.St.FAIL:
		m.why = _rng.randi_range(1, 25)
	m.slow = _rng.randi_range(0, 3) == 0
	m.steps = _rng.randi_range(0, 255)
	m._left = _rng.randf_range(0.0, 1.0)
	if m.state != m.St.IDLE or _rng.randi_range(0, 1) == 0:
		m.at_home = false   # кто шёл по ленте, от пульта уже ушёл
		m.cat = Vector2i(_rng.randi_range(-3, 3), _rng.randi_range(-3, 3))
		m.face = [-1, 1][_rng.randi_range(0, 1)]
	if _rng.randi_range(0, 1) == 0:
		m.hold_id = _thing()
		m.hold_n = _rng.randi_range(1, 4)
		m.hold_from = m.cell + Vector2i(_rng.randi_range(-2, 2), 0)
	if _rng.randi_range(0, 2) == 0:
		m.want_id = _thing()
	for i in [0, 0, _rng.randi_range(1, 9)][_rng.randi_range(0, 2)]:
		var spot := Vector2i(_rng.randi_range(-12, 12), _rng.randi_range(-3, 3))
		if not m.paint.has(spot):
			m.paint.append(spot)


## Место, где кто-то уже работает: что он умеет, за что уплачено и что у него в лапах.
func _hire_someone(m: Node) -> void:
	m.owner_uid = [-1, 0, 0, 77][_rng.randi_range(0, 3)]
	m.owner_nick = NICKS[_rng.randi_range(0, 2)]
	if m.kind == "Cart":
		m.only = _thing() if _rng.randi_range(0, 1) == 0 else IDs.I.NONE
	elif m.kind == "Bench":
		_queue_samples(m)
	if _rng.randi_range(0, 3) == 0:
		return
	_employ(m)
	if m.kind == "Cart" and _rng.randi_range(0, 1) == 0:
		m._carry_id = _thing()
		m._carry_n = _rng.randi_range(1, 4)
	elif m.kind == "Rod":
		m._carry = _rng.randi_range(0, 1)


## Очередь верстака, нынешний образец из неё, а иногда и припасы, взятые на вещь в работе.
func _queue_samples(m: Node) -> void:
	var recipes: Array = root.get_node("DB").recipes
	var queue: Array = []
	for i in _rng.randi_range(0, 5):
		queue.append(int(recipes[_rng.randi_range(0, recipes.size() - 1)]["out"]))
	m._set_queue(queue)
	if m.queue.size() > 0:
		m._now = m.queue[_rng.randi_range(0, m.queue.size() - 1)]
		if _rng.randi_range(0, 1) == 0:
			m._making = 1
			m._taken = {_thing(): _rng.randi_range(1, 9), _thing(): _rng.randi_range(1, 9)}


## Что держать в ящике и кто при нём носит.
func _write_orders(m: Node) -> void:
	m.owner_uid = [-1, 0, 0, 77][_rng.randi_range(0, 3)]
	for k in m.ROWS:
		var id := _thing()
		if _rng.randi_range(0, 1) == 0 and m.can_order(id) and m.row_of(id) < 0:
			m.want_id[k] = id
			m.want_n[k] = _rng.randi_range(1, 99)
	m.carrier.follow_box()
	if _rng.randi_range(0, 1) == 0:
		_employ(m.carrier)


## Прилавок посреди дня: в очереди покупатели, за стойкой кто-то есть, а хозяин помнит, что продал.
func _open_shop(m: Node) -> void:
	m.owner_uid = [-1, 0, 0, 77][_rng.randi_range(0, 3)]
	m.owner_nick = NICKS[_rng.randi_range(0, 2)]
	m.side = [-1, 1][_rng.randi_range(0, 1)]
	m._next_t = _rng.randf_range(0.0, 8.0)
	for i in _rng.randi_range(0, 3):
		var order := _ware(5)
		var full := _rng.randf_range(4.0, 90.0)
		m.queue.append({"st": _rng.randi_range(1, 5), "who": i * 5 + _rng.randi_range(0, 4), "id": order[0], "n": order[1],
				"price": order[2], "left": _rng.randf_range(0.0, full), "full": full, "t": _rng.randf_range(0.0, 1.8),
				"pay": _rng.randi_range(0, 9), "x": -1.0, "solo": _rng.randi_range(0, 1) == 0})
	m.seller.follow_stall()
	if _rng.randi_range(0, 1) == 0:
		_employ(m.seller)
	if m.owner_uid >= 0 and not _game.farm.has(m.owner_uid):
		_game.farm[m.owner_uid] = _household(m.cell)


## Почта посреди дел: ракета дома или в пути, в ящике рыбки, одним краям возили много, другим ничего.
func _open_mail(m: Node) -> void:
	m.owner_uid = [-1, 0, 0, 77][_rng.randi_range(0, 3)]
	m.owner_nick = NICKS[_rng.randi_range(0, 2)]
	if m.owner_uid < 0:
		return
	if not _game.farm.has(m.owner_uid):
		_game.farm[m.owner_uid] = _household(Vector2i(-1, -1))
	var mail: GDScript = load("res://scripts/world/mail.gd")
	var st: Dictionary = mail.fresh()
	st["day"] = _game.day_number - _rng.randi_range(0, 2)
	for land: String in load("res://scripts/world/biomes.gd").ORDER:
		if _rng.randi_range(0, 1) == 0:
			st["trust"][land] = _rng.randi_range(1, 12)
	for id: int in mail.all_items(_world.biome):
		if _rng.randi_range(0, 2) > 0:
			st["demand"][id] = _rng.randf_range(0.6, 1.5)
	st["orders"] = mail.make_orders(_rng.randi(), _world.biome, st["trust"])
	if _rng.randi_range(0, 1) == 0:
		st["away"] = true
		st["due"] = _rng.randi_range(1, 18)
		st["from"] = [st["orders"][0][0]]
		st["brewed"] = _rng.randi_range(0, 3) == 0
	st["till"] = [0, 0, 99, _rng.randi_range(1, 98)][_rng.randi_range(0, 3)]
	st["waiting"] = [0, 0, _rng.randi_range(1, 40)][_rng.randi_range(0, 2)]
	st["sent"] = _rng.randi_range(0, 40)
	st["potion"] = [-1, _game.day_number - _rng.randi_range(0, 5)][_rng.randi_range(0, 1)]
	st["cell"] = [m.cell, Vector2i(-1, -1)][_rng.randi_range(0, 1)]
	_game.farm[m.owner_uid]["mail"] = st


## Что продают в этом краю при стольких звёздах: предмет, сколько и почём.
func _ware(stars: int) -> Array:
	var goods: Array = load("res://scripts/world/farm.gd").goods(_world.biome, stars)
	return goods[_rng.randi_range(0, goods.size() - 1)]


## Хозяйство, у которого за плечами не одна смена.
func _household(cell: Vector2i) -> Dictionary:
	var farm: GDScript = load("res://scripts/world/farm.gd")
	var st: Dictionary = farm.fresh()
	var day: int = _game.day_number
	st["hearts"] = _rng.randi_range(0, 40)
	st["streak"] = _rng.randi_range(0, 8)
	st["half"] = _rng.randi_range(0, 1)
	st["day"] = day - [0, 0, 1][_rng.randi_range(0, 2)]
	st["plan"] = farm.make_plan(_rng.randi(), farm.stars(st["hearts"]), _world.biome)
	st["came"] = _rng.randi_range(0, st["plan"].size())
	st["left"] = _rng.randi_range(0, 5)
	if _rng.randi_range(0, 1) == 0:
		st["next"] = farm.make_plan(_rng.randi(), farm.stars(st["hearts"]), _world.biome)
		st["next_day"] = st["day"] + 1
	st["sold"] = _rng.randi_range(0, 9)
	st["cell"] = [cell, Vector2i(-1, -1)][_rng.randi_range(0, 1)]
	for i in _rng.randi_range(0, 4):
		var order := _ware(5)
		st["goods"][order[0]] = _rng.randi_range(1, 40)
		st["gone"].append([order[0], _rng.randi_range(1, 20), _rng.randi_range(1, 6), _rng.randi_range(1, 3)])
	st["best"] = _rng.randi_range(0, 30)
	st["led"]["day"] = day - _rng.randi_range(0, 2)
	for page: String in ["now", "was"]:
		for k in st["led"][page].size():
			st["led"][page][k] = _rng.randi_range(0, 9)
		st["led"]["raid_" + page] = [0, 0, 4][_rng.randi_range(0, 2)]
	return st


func _employ(m: Node) -> void:
	var day: int = _game.day_number
	m.worker = _rng.randi_range(1, 16)
	m.skill = _rng.randi_range(0, 3)
	m.paid_day = day - _rng.randi_range(-1, 1)
	m.moved = _rng.randi_range(0, 9999)
	m.moved_day = day - _rng.randi_range(0, 1)
	m.night_day = [-1, day][_rng.randi_range(0, 1)]
	m.light_cmd = _rng.randi_range(0, 7)


## Росток света: раскрытый, почти выросший или только посаженный. Рос он под разными лучами.
func _grow_bud(m: Node) -> void:
	var stage := _rng.randi_range(0, 3)
	m.bloom = _rng.randi_range(1, 8) if stage == 0 else 0
	m.grow = [1.0, _rng.randf(), _rng.randf_range(0.97, 0.9999), _rng.randf_range(0.99, 0.9999)][stage]
	var left: float = m.grow
	for i in 3:
		var part: float = left * [0.3, 0.5, _rng.randf()][_rng.randi_range(0, 2)]
		m.share[_rng.randi_range(1, 7)] += part
		left -= part
	m.share[[1, 2, 4, 7][_rng.randi_range(0, 3)]] += left
	m.harvests = maxi(0, _rng.randi_range(-3, 3))
	m.seen = _rng.randf() < 0.3
	m.owner_uid = [-1, 0, 0, 77][_rng.randi_range(0, 3)]
	m.owner_nick = NICKS[_rng.randi_range(0, 2)]


## Часть растений срубили, а колосков осталось от двух до пяти: рассвет вернёт кустик, только
## когда их меньше четырёх.
func _thin_plants() -> void:
	var ears: int = _rng.randi_range(2, 5)
	for p in _world.plants:
		p.alive = _rng.randf() > 0.1 and (p.kind != "wheat" or ears > 0)
		ears -= int(p.kind == "wheat")


func _plants() -> void:
	_thin_plants()
	for p in _world.plants:
		if p.kind == "cow" and _rng.randf() < 0.5:
			p.set_cow_landing(_aloft(), false)
	for i in 12:
		var kind := SEEDLINGS[_rng.randi_range(0, SEEDLINGS.size() - 1)]
		var born: float = maxf(0.0, _game.game_time - _rng.randf_range(0.0, 300.0)) if i % 4 > 0 else -2.0
		var x: int = _rng.randi_range(4, _world.W - 5)
		_world.add_planted(kind, x, _world.surface[x], born, _dna() if i % 3 > 0 else 0, NICKS[i % 3])
	_game._ensure_flora()
	for i in _game.flora.size():
		_game.flora[i] = _rng.randi_range(0, _game.flora[i])


## ДНК с нашивки: три цвета, сколько вышито, рамка рисунка и окрас.
func _dna() -> int:
	return _rng.randi_range(1, 15) | _rng.randi_range(1, 15) << 4 | _rng.randi_range(1, 15) << 8 \
			| _rng.randi_range(1, 56) << 12 | _rng.randi_range(0, 7) << 18 | _rng.randi_range(0, 6) << 21 \
			| _rng.randi_range(0, 6) << 24 | _rng.randi_range(0, 63) << 27 | _rng.randi_range(0, 16) << 33


func _thing() -> int:
	while true:
		var id: int = _rng.randi_range(1, IDs.I.size() - 1)
		if not root.get_node("DB").item_legacy(id):
			return id
	return 0


func _stack() -> RefCounted:
	var id: int = _thing() if _rng.randf() < 0.8 else IDs.I.SEED_APPLE
	var plant: GDScript = load("res://scripts/entities/plant.gd")
	return load("res://scripts/core/item_stack.gd").new(id, _rng.randi_range(1, 99), plant.seed_memory(id, _dna()))


func _loot() -> void:
	var stack := _stack()
	var at := Vector2.ZERO
	for i in 40:
		# Каждая третья — такая же и рядом: соседние кучки игра при загрузке сливает.
		if i % 3 == 2:
			at += Vector2(_rng.randf_range(-40.0, 40.0), _rng.randf_range(-40.0, 40.0))
		else:
			stack = _stack()
			at = Vector2(_rng.randf_range(100.0, 10100.0), _rng.randf_range(100.0, 2500.0))
		var e: Node2D = _items.drop(stack.id, stack.count, at, stack.dna)
		e.vel = Vector2(_rng.randf_range(-90.0, 90.0), _rng.randf_range(-200.0, 200.0))
		e.grounded = _rng.randf() < 0.6
		e.age = _rng.randf_range(0.0, 290.0)
		e.despawn = _rng.randf() < 0.7
		e.pickup_delay = _rng.randf_range(-0.5, 0.45)
		e.dropped_by = _items.DROPPED_ANY if _rng.randf() < 0.2 else 0
		e.kept_for = _rng.randi() if _rng.randf() < 0.1 else 0
		if i % 8 == 0:
			e.item_id = IDs.I.LOOT_BAG
			e.dna = 0
			e.bag_owner = _rng.randi()
			for k in _rng.randi_range(1, 6):
				var inside := _stack()
				e.bag.append([inside.id, inside.count] if inside.dna == 0 else [inside.id, inside.count, inside.dna])


## Поставить героя и собрать ему рюкзак.
func _pose() -> void:
	_hero.global_position = _world.cell_to_world(_aloft()) + Vector2(_rng.randf(), _rng.randf())
	_hero.vel = Vector2(_rng.randf_range(-200.0, 200.0), _rng.randf_range(-300.0, 500.0))
	_hero.on_ground = _rng.randf() < 0.5
	_hero.facing = [-1, 1][_rng.randi_range(0, 1)]
	_hero.hp = _rng.randf_range(1.0, 145.0)
	_hero.perks = _rng.randi() & 0xFF
	_hero.invuln = _rng.randf_range(0.0, 0.6)
	_hero._regen = _rng.randf_range(0.0, 6.0)
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = _stack() if _rng.randf() < 0.6 else load("res://scripts/core/item_stack.gd").new()
	_hero.inv.selected = _rng.randi_range(0, _hero.inv.hotbar_size - 1)
	_hero.inv.seen_items = {}
	for i in 20:
		_hero.inv.seen_items[_thing()] = true
	_world.spawn_point = _world.cell_to_world(_aloft())


# ------------------------------------------------------------------ ПОСЛЕ ЗАГРУЗКИ

## Растение под лапой и ближайшее к ней: точка мира и два номера, −1 — там пусто.
func _aims() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i in 1500:
		var p: Node2D = _world.plants[_rng.randi_range(0, _world.plants.size() - 1)]
		var at: Vector2 = p.global_position + Vector2(_rng.randf_range(-70.0, 70.0), _rng.randf_range(-125.0, 12.0))
		var aimed: Node2D = _world.plant_at(at)
		var near: Node2D = _world.plant_near(at, p.REACH)
		out.append_array([at.x, at.y, aimed.index if aimed != null else -1, near.index if near != null else -1])
	return out


## Прорастёт ли семечко: предмет, клетка и номер отказа.
func _beds() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in 3000:
		var c := _bed()
		var item: int = SEEDS_OF[_rng.randi_range(0, SEEDS_OF.size() - 1)]
		out.append_array([item, c.x, c.y, BARREN.find(_world.seed_denial(_world.seed_kind(item), c))])
	return out


## Следующий плод вот-вот созреет. В файле этого нет, поэтому отдаём отдельно.
func _ripen() -> PackedFloat32Array:
	for i in _world.plants.size():
		_game._flora_t[i] = _world.plants[i].info(_world.plants[i].kind)["regrow"] - _rng.randf_range(0.0, 12.0)
	return _game._flora_t.duplicate()


## Виды растений по порядку `Plant.KINDS`: что дают, сколько растут и как себя ведут.
func _kinds() -> Array:
	var plant: GDScript = load("res://scripts/entities/plant.gd")
	return plant.KINDS.keys().map(func(kind: String) -> Array:
		var info: Dictionary = plant.KINDS[kind]
		var wood: Array = [[info.get("log_item", IDs.I.LOG), info["logs"]]] if info["logs"] > 0 else []
		return [kind, info["item"], info["max"], info["regrow"], info["grow"], info["chop"], info["seed"], info["seed2"],
				wood + info.get("extra", []), plant.has_young(kind), plant.is_fixed(kind), plant.takes_dna(kind)])


## Клетка у земли: где придётся, рядом с растением или у фонтана.
func _bed() -> Vector2i:
	var near: int = _rng.randi_range(0, 2)
	if near == 0:
		var fountain: Vector2i = _world.village_cell - Vector2i(48, 0)
		return fountain + Vector2i(_rng.randi_range(-6, 6), -_rng.randi_range(1, 5))
	var x: int = _rng.randi_range(2, _world.W - 3)
	if near == 1:
		var p: Node2D = _world.plants[_rng.randi_range(0, _world.plants.size() - 1)]
		x = clampi(_world.world_to_cell(p.global_position).x + _rng.randi_range(-3, 3), 0, _world.W - 1)
	return Vector2i(x, _world.surface[x] - 1 + _rng.randi_range(-1, 1) * _rng.randi_range(0, 1))


## Идут часы, лучи, лава и вода, растут растения, работают постройки света, а игрок в начале
## каждой секунды копает, льёт, жмёт кнопки и подбрасывает топливо.
func _relive() -> Array:
	# Этих счётчиков в файле нет: в игре они остались бы от прошлого мира.
	_world._lava_timer = 0.0
	_world.lava_ticks = 0
	for m in _world.machines.values():
		if not WORKING.has(m.kind) and m.get("_light") is Dictionary:
			_world.remove_light_source(m._light)
	var life: Array = []
	_ears.forget()
	for second in SECONDS:
		var actions: Array = []
		for i in 12:
			actions.append(_act())
			actions.append(_tend())
		_ears.take()
		_world._hiss_from -= 1
		var trace := PackedInt32Array()
		var tosses := PackedFloat64Array()
		var sounds: Array = []
		var hums: Array = []
		for frame in 60:
			_sweep_things()
			var start := Time.get_ticks_usec()
			var before := current_scene.get_child_count()
			_frame()
			_spent += Time.get_ticks_usec() - start
			sounds.append(_ears.take())
			hums.append(_ears.hums())
			trace.append_array(_trace())
			for e in _fallen(before):
				tosses.append_array([e.vel.x, e.vel.y, e.count])
		life.append({
			"actions": actions,
			"trace": trace,
			"sounds": sounds,
			"hums": hums,
			"tosses": tosses,
			"clock": "%d %s %s" % [_game.day_number, _bits(_game.time_of_day), _bits(_game.game_time)],
			"tiles": _world.tiles.duplicate(),
			"buildings": "\n".join(_world.machines.values().map(_building)),
			"rays": _rays(),
			"explored": _world.explored.duplicate(),
			"plants": _all_plants(),
			"ninjas": _all_ninjas(),
			"wilds": _all_wilds(),
			"waters": _all_waters(),
			"critters": _all_critters(),
		})
	return life


## Кадр в двух числах: какие рычаги, кнопки, плитки и датчики открыты и сколько на карте отрезков
## луча и открытых им дверей. По ним видно, на каком кадре что-то случилось.
func _trace() -> PackedInt32Array:
	var gates := 0
	var number := 0
	for m in _world.machines.values():
		number += 1
		if m.kind in ["Lever", "Button", "Plate", "Sensor"] and m.on:
			gates += number * number
	return [gates, _world.beams.segments.size() * 1000 + _world.tiles.count(IDs.T.LIGHT_DOOR_OPEN)]


## Что постройки уронили с тех пор, как в сцене было столько узлов. Куда вещь подпрыгнет, решает
## случай. Раздатчик бросает одинаково, его вещи ждут меньше.
func _fallen(before: int) -> Array:
	var nodes := range(before, current_scene.get_child_count()).map(func(i: int) -> Node: return current_scene.get_child(i))
	return nodes.filter(func(e: Node) -> bool: return e.get_script() == _items and e.pickup_delay > 0.3)


## Могилки по порядку: запись целиком и где сейчас подножие.
func _all_graves() -> String:
	var lines: Array = []
	for i in _world.graves.size():
		var r: Dictionary = _world.graves[i]
		lines.append("%d %d %s «%s» %d, %d %s %d %d %d %d, %s, %s" % [r["x"], r["y"], r["kind"], r["nick"], r["coat"], r["day"],
				r["cause"], r["flowers"], r["life"], r["seed"], r["depth"], r.has("lift"),
				_point(_world._grave_nodes[i].global_position)])
	return "\n".join(lines)


## Могилки за кадр: под одними выкопали землю, другие падают или едут над головой котика.
func _tend_graves() -> void:
	var standing: Array = _world._grave_nodes.duplicate()
	_world._graves_fall()
	if standing == _world._grave_nodes:   # новые узлы игра двигает со следующего кадра
		for grave: Node2D in standing:
			grave._process(FRAME)


## Жители Мурграда, горожане и живность озёр. Оглядываются они на героя экрана, а экрана здесь нет.
func _move_folk() -> void:
	var ui: Node = root.get_node("UI")
	ui.player = _hero
	for cat: Node2D in _world.village_npcs + _citizens():
		cat._process(FRAME)
		if cat.spell != null:
			cat.spell._process(FRAME)   # чары идут сразу за своим котиком
	_world.water_life._process(FRAME)
	ui.player = null


func _citizens() -> Array:
	return _world.village_decor.filter(func(thing: Node) -> bool: return thing.is_in_group("city_cat"))


## Котик открывает карту вокруг себя.
func _look_around() -> void:
	_world._explore_tick()


## Кадр игры: World, Game, Threat, потом жители, растения и постройки по порядку.
func _frame() -> void:
	_tend_graves()
	_look_around()
	_world._defense_tick(FRAME)
	if _world._light_door_wait > 0.0:
		_world._light_door_wait -= FRAME
		if _world._light_door_wait <= 0.0:
			_world.update_light_doors()
	var waits: float = _world._light_door_wait
	_world._light_door_wait = 0.0
	_world._beams_tick()
	_world._light_door_wait = maxf(waits, _world._light_door_wait)
	_world._lava_timer += FRAME
	if _world._lava_timer >= _world.LAVA_STEP:
		_world._lava_timer = 0.0
		_world._lava_tick()
	_world._fluid_timer += FRAME
	if _world._fluid_timer >= _world.FLUID_STEP:
		_world._fluid_timer = 0.0
		_world._fluid_tick()
	_game.game_time += FRAME
	_game.advance_clock(_game.clock_step(_game.time_of_day, FRAME))
	_game._tick_cat(FRAME)
	_game._tick_birds()
	# Червя и набеги двигают кадры инструмента, поэтому не весь `Game._tick_mobs`. Кого в мире нет, говорит его файл.
	var pack: GDScript = load("res://scripts/world/world_pack.gd")
	if pack.mob_on("giant"):
		_game._tick_giant()
	if pack.mob_on("worm"):
		_tend_wilds()
	if _game.is_night() and _game._ninja_night != _game.day_number:
		_game._ninja_night = _game.day_number
		if _game.ninjas_tonight():
			_game._ninja_came = _game.day_number
			_game.spawn_ninja_squad()
	_game._tick_kitten()
	if _world.volcano != null:
		var ui: Node = root.get_node("UI")
		ui.player = _hero
		_world.volcano._process(FRAME)
		ui.player = null
	_game._tick_city_salute(FRAME)
	_game.knock.tick(FRAME)   # вечером снизу стучат, и колокольчик звонит сам
	if _chimes.playing():
		_chimes.live._process(FRAME)
	_game._tick_flora(FRAME)
	load("res://scripts/world/chronicle.gd").tick(FRAME)
	_game.fair.tick(FRAME)
	_game._waters_t += FRAME
	if _game._waters_t >= 2.0:
		_fishery.tick(_game._waters_t * _game.DAY_LENGTH / Balance.PLAY_CYCLE if _game.play_clock() else _game._waters_t)
		_game._waters_t = 0.0
	_world.tick_dawn_regrow()
	_game._tick_objective(FRAME)
	if _roll_fx.playing():
		_roll_fx.live._process(FRAME)
	_game.voyage._process(FRAME)
	_game.scenario_mode = false   # в сценариях вентиляции в сумерках молчат
	_threat.tick(FRAME)
	_game.scenario_mode = true
	root.get_node("UI").hud._note_raid()   # итог налёта помнит игра, а пишет его экран
	_move_folk()
	for p in _world.plants:
		if p.kind == "cow" and p.alive:
			p._cow_tick(FRAME)
	_blast._turn_frame = -1   # очередь зарядов считает кадры игры, а они здесь стоят
	for m in _world.machines.values():
		if WORKING.has(m.kind):
			m._process(FRAME)
		if m.kind == "OrderBox":
			m.carrier._process(FRAME)
		elif m.kind == "Stall":
			m.seller._process(FRAME)
	if _game.voyage.rocket != null:
		_game.voyage.rocket._process(FRAME)
	_unveil()
	_world._hiss_from -= 1   # шипение лавы считает кадры физики, а они здесь стоят
	for p: Node2D in get_nodes_in_group("phantom"):
		if p.is_queued_for_deletion():
			p.free()   # налёт не дошёл: его тень исчезает в конце кадра
	_echo._process(FRAME)


## Дикие черви: кто приползёт к котику в глубину и какие набеги будут этой ночью. Свои две секунды
## `Game._tick_worm` отсчитывает кадрами дерева, а они здесь стоят.
func _tend_wilds() -> void:
	_game._worm_check_t -= FRAME
	if _game._worm_check_t <= 0.0:
		_game._tick_worm()
	_game.raids().tick(FRAME)
	for worm in get_nodes_in_group("worm"):
		if worm.is_queued_for_deletion():
			worm.free()


## Туман над широкой воронкой игра снимает порциями по кадрам, а они здесь стоят.
func _unveil() -> void:
	while not _blast._reveal_queue.is_empty():
		_blast._reveal_part()


## Мобы одного рода. Расколдованный ниндзя из своей группы уже вышел, а в мире ещё есть.
func _mobs(kind: String) -> Array:
	return get_nodes_in_group("cat_mob").filter(func(mob: Node2D) -> bool: return mob.kind == mob.Kind[kind])


## Ниндзя и звёздочки в числах, как `Ninja::numbers` и `Star::numbers` ядра. Перед каждыми — сколько
## их, а у ниндзя в конце ещё младшие биты его случая.
func _all_ninjas() -> PackedFloat64Array:
	var squad := _mobs("NINJA")
	var out := PackedFloat64Array([squad.size()])
	for n: Node2D in squad:
		var freed: bool = n.state == 2
		out.append_array([n.state, n.global_position.x, n.global_position.y, n.vel.x, n.vel.y, n.facing, int(n.on_ground), n.hp,
				n.hurt_t, n.breath, n.walk_anim, n._freed_t if freed else n._t, n._throw_t, n._smoke_cd, int(n._seen), n._blind_t,
				int(n._perch), int(n.on_ledge), n.rng.state & 0xFFFFFF])
	var stars := get_nodes_in_group("shuriken")
	out.append(stars.size())
	for s: Node2D in stars:
		out.append_array([s.global_position.x, s.global_position.y, s.vel.x, s.vel.y, s.life, s._spin, int(s.reflected),
				int(s.thrown), s.bounces])
	return out


## Дикие черви в числах, как `Wild::numbers` ядра. Сначала — сколько их, а в конце у каждого младшие
## биты его случая.
func _all_wilds() -> PackedFloat64Array:
	var worms := get_nodes_in_group("worm")
	var out := PackedFloat64Array([worms.size()])
	for w: Node2D in worms:
		var goal: Vector2 = w.target_pos if w.target_pos.is_finite() else Vector2(-1.0, -1.0)
		out.append_array([w.state, w.global_position.x, w.global_position.y, w.dir.x, w.dir.y, w.hp, int(not w.alive),
				w._t, w._path[0].x, w._path[0].y, goal.x, goal.y, w._heard_t, w._route.size(), w._dig_t, w._stuck_t,
				w._bite_cd, w._wander_t, w._shy_t, w._hits_taken, w._shield_t, w.hearts, w._calm_t, w._eat_t, w._sniff_t,
				w._tease_t, w._raid_t if w.state == w.St.RAID else 0.0, w.rng.state & 0xFFFFFF])
	return out


## Рыба в озёрах и прудах: каждая запись целиком.
func _all_waters() -> String:
	return "\n".join(_game.waters.map(func(e: Dictionary) -> String:
		return "%s, %d, %s of %d, %d, fed %s, owner %d" % [_cell(e["cell"]), e["wild"], _bits(e["fish"]), e["cap"], e["cells"],
				_bits(e["fed"]), e["owner"]]))


## Рыбки, рачки и таблички запаса в числах, как `Critter::numbers` и `Label::numbers` ядра. Перед
## каждыми — сколько их.
func _all_critters() -> PackedFloat64Array:
	var life: Node2D = _world.water_life
	var out := PackedFloat64Array([life.critters.size()])
	for c: Dictionary in life.critters:
		out.append_array([int(c["kind"] == "crab"), c["pos"].x, c["pos"].y, c["dir"], c["lake"], int(c.has("pond")), c["speed"],
				life.FISH_COLORS.find(c["col"]), c["gone"], c["phase"], c.get("vy", 0.0)])
	out.append(life.labels.size())
	for lb: Array in life.labels:
		out.append_array([lb[0].x, lb[0].y, lb[1], lb[2], lb[3]])
	return out


## Случайное действие игрока. Постройка — её номер по порядку стройки.
func _act() -> Array:
	var all: Array = _world.machines.values()
	var number: int = _rng.randi_range(0, all.size() - 1)
	var m: Node = all[number]
	var c: Vector2i = m.cell + Vector2i(_rng.randi_range(-2, 2), _rng.randi_range(-3, 2))
	match _rng.randi_range(0, 9):
		0, 1:
			# Над бочкой ставят и разбирают крышу.
			var barrels: Array = all.filter(func(b: Node) -> bool: return b.kind == "Barrel")
			if not barrels.is_empty() and _rng.randi_range(0, 2) == 0:
				c = barrels[_rng.randi_range(0, barrels.size() - 1)].cell + Vector2i(0, -_rng.randi_range(1, 4))
			if _world.in_bounds(c.x, c.y) and not _world.machines.has(c) and _world.get_tile_v(c) != IDs.T.BEDROCK:
				var id: int = TILES[_rng.randi_range(0, TILES.size() - 1)]
				_world.set_tile(c.x, c.y, id)
				return ["tile", c.x, c.y, id]
		2:
			c = _aloft()
			var amount := _rng.randi_range(1, 24)
			_world.pour_fluid(c, amount)
			return ["pour", c.x, c.y, amount]
		3:
			# Встать в постройку: в плитку, в дверь у неё или рядом.
			var plates: Array = all.filter(func(p: Node) -> bool: return p.kind == "Plate")
			var door: int = _world.tiles.find(IDs.T.LIGHT_DOOR_OPEN)
			if _rng.randi_range(0, 2) > 0 and not plates.is_empty():
				c = plates[_rng.randi_range(0, plates.size() - 1)].cell
			elif _rng.randi_range(0, 2) > 0 and door >= 0:
				c = Vector2i(door % _world.W, door / _world.W)
			_hero.global_position = _world.cell_to_world(c) + Vector2(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-18.0, 18.0))
			return ["hero", _hero.global_position]
		4:
			for i in all.size():
				var at: int = (number + i) % all.size()
				if all[at].kind in ["Button", "Lever"]:
					if all[at].kind == "Button":
						all[at].press()
					else:
						all[at].set_on(not all[at].on)
					return ["press", at]
		5, 6:
			for i in all.size():
				var at: int = (number + i) % all.size()
				if all[at].kind == "Burner":
					var item: int = [IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.CRYSTAL, IDs.I.APPLE][_rng.randi_range(0, 3)]
					var count := _rng.randi_range(1, 9)
					all[at].add_fuel(item, count)
					return ["fuel", at, item, count]
		_:
			# Сундук опустошили или набили доверху.
			for i in all.size():
				var at: int = (number + i) % all.size()
				if all[at].kind == "Chest":
					_stock(all[at], [0, 0, 1, 3][_rng.randi_range(0, 3)])
					return ["chest", at, all[at].slots.map(func(s: RefCounted) -> Array: return [s.id, s.count])]
	return []


## Котик у растений: рубит, трясёт, кормит белку, сажает. Последним в действии — куда
## подпрыгнули выпавшие вещи и сколько их.
func _tend() -> Array:
	var before: Array = _save._item_nodes()
	var number: int = _rng.randi_range(0, _world.plants.size() - 1)
	var action: Array = []
	match _rng.randi_range(0, 4):
		0:
			_game.chop_plant(_hero, number)
			action = ["fell", number]
		1, 2:
			var item: int = IDs.I.SEED_SPRUCE if _rng.randi_range(0, 1) == 0 else IDs.I.NONE
			_hero.inv.slots[_hero.inv.selected] = load("res://scripts/core/item_stack.gd").new(item, 0 if item == IDs.I.NONE else 2)
			_game.plant_pick(_hero, number)
			action = ["pick", number, item]
		3:
			var c := _bed()
			var item: int = SEEDS_OF[_rng.randi_range(0, SEEDS_OF.size() - 1)]
			var dna: int = load("res://scripts/entities/plant.gd").seed_memory(item, _dna()) if _rng.randi_range(0, 1) == 0 else 0
			_hero.inv.slots[_hero.inv.selected] = load("res://scripts/core/item_stack.gd").new(item, 2, dna)
			if _game.plant_seed(_hero, item, c, dna) == "":
				_hero._spend_hand()
			action = ["sow", item, dna, c]
		4:
			# Под коровкой роют яму или заливают её луг.
			var cows: Array = _world.plants.filter(func(p: Node2D) -> bool: return p.kind == "cow" and p.alive)
			if not cows.is_empty():
				var c: Vector2i = _world.world_to_cell(cows[_rng.randi_range(0, cows.size() - 1)].global_position)
				var depth: int = _rng.randi_range(-4, 5)
				_moat(c, depth)
				action = ["moat", c, depth]
	var tosses := PackedFloat64Array()
	for e: Node2D in _save._item_nodes():
		if not before.has(e):
			tosses.append_array([e.vel.x, e.vel.y, e.count])
	return action + [tosses]


## Вынуть под клеткой c столько рядов в пять клеток шириной, а меньше нуля — налить столько над ней.
func _moat(c: Vector2i, depth: int) -> void:
	for y in range(c.y + mini(depth, 0), c.y + maxi(depth, 0)):
		for x in range(c.x - 2, c.x + 3):
			if _world.in_bounds(x, y) and _world.get_tile(x, y) != IDs.T.BEDROCK:
				_world.set_tile(x, y, IDs.T.WATER if depth < 0 else IDs.T.AIR)


# ------------------------------------------------------------------ ЧТО ВЫШЛО

func _describe(file: PackedByteArray) -> Dictionary:
	var walls := PackedByteArray()
	for x in _world.W:
		walls.append(_world.wall_top(x))
	return {
		"file": file,
		"skills": Skills.pack(_hero.skills),
		"tiles": _world.tiles.duplicate(),
		"fluid": _world.fluid.duplicate(),
		"lava": _world.lava.duplicate(),
		"queue": _world._fluid_queue.duplicate(),
		"explored": _world.explored.duplicate(),
		"backs": _world.sheath.duplicate(),
		"surface": PackedByteArray(Array(_world.surface)),
		"walls": walls,
		"places": "\n".join(_places()),
		"buildings": "\n".join(_world.machines.values().map(_building)),
		"rays": _rays(),
		"plants": _all_plants(),
		"loot": _things(),
		"hero": _hero_line(),
	}


func _bits(value: float) -> String:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, value)
	return str(bytes.decode_s64(0))


func _cell(c: Vector2i) -> String:
	return "%d %d" % [c.x, c.y]


func _point(p: Vector2) -> String:
	return "%s %s" % [_bits(p.x), _bits(p.y)]


func _stack_line(id: int, count: int, dna: int) -> String:
	return "-" if count <= 0 else "%d×%d %d" % [id, count, dna]


func _places() -> PackedStringArray:
	var out := PackedStringArray([_save.title if _save.title != "" else "-", _world.biome, str(_world.world_seed),
			"day %d, %s, %s" % [_game.day_number, _bits(_game.time_of_day), _bits(_game.game_time)],
			"camp %s" % _cell(_world.beacon_cell), "spawn %s" % _point(_world.spawn_point),
			"village %d %s, star %s" % [_world.village_mode, _cell(_world.village_cell), _cell(_world.star_island)],
			"sky %s" % _world.sky_cache.has("cell")])
	for c in _world.terminals:
		out.append("terminal %s, %d" % [_cell(c), _world.terminal_chapters[c]])
	for c in _world.vents:
		out.append("vent %s" % _cell(c))
	for house in _world.village_houses:
		out.append("house %s" % _cell(_world.world_to_cell(house.floor_left)))
	for l: Vector3i in _world.lianas:
		out.append("liana %d %d %d" % [l.x, l.y, l.z])
	return out


func _building(m: Node) -> String:
	var out := PackedStringArray(["%s %s, %d, hp %s %s, %s %s" % [m.kind, _cell(m.cell), m.dir, _bits(m.hp), _bits(m.max_hp),
			_bits(m.progress), _bits(m.work_time)], "%s %s %s %s by %d" % [m.permanent, m.turn_free, m.kept, m.raid_stopped,
			m.placed_by]])
	if "slots" in m:
		out.append("owner %d %s" % [m.owner_uid, m.stash])
		for stack in m.slots:
			out.append("%s +%d" % [_stack_line(stack.id, stack.count, stack.dna), stack.garden_crop])
	var state := _state(m)
	if not state.is_empty():
		out.append("beam %s" % " ".join(Array(state).map(func(v: float) -> String: return str(int(v)))))
	var work := _work(m)
	if work != "":
		out.append("work %s" % work)
	return "; ".join(out)


## Топка, часы и прочее, что меняется, пока постройка работает.
func _work(m: Node) -> String:
	match m.kind:
		"Barrel":
			return "%s %s" % [_bits(m.water), m.sky]
		"Cauldron":
			return "%s, %s %s, %s, %d, %s" % [m.pot, m.brewing, _bits(m.job), m.last, m.last_hits, _bits(m._puff)]
		"Clockwork":
			return "%s; %s; %s" % [" ".join(_console(m).map(_bits)), m.tape_text(), m.paint]
		"Dispenser":
			return "%s %s %s %d %s" % [m.gift, m._empty, m._locked, m._wait_id, _bits(m._flash)]
		"FlowerLamp":
			return str(m.petal)
		"Goal":
			return "%d %s %s %d %d" % [m.score, _bits(m._flash), _bits(0.0), m.goal_seq, m._held.size()]
		"Hoop":
			return "%d %s %s %d %d" % [m.score, _bits(m._flash), _bits(m._swish), m.hit_seq, 0]
		"Launcher":
			return _bits(m._cd)
		"LightBud":
			return "%s %d %d %d %d %d" % [_bits(m.grow), m.bloom, m.lit, m.lead(), m.colors_grown(), m.harvests]
		"Oven":
			return "%s, %s, %d %d, %s %s" % [_rows(m.stock), _rows(m._in_work), m.bake, m.in_oven, m.baking, _bits(m.job)]
		"Press":
			return "%d %d %s %d %s %s" % [m.batch, m.queued, _bits(m.job), m.out_buf, _bits(m.flash),
					"сломан" if m.raid_stopped else m.status_text()]
		"Siren":
			return "%s %s" % [_bits(m.charge), m.charging]
		"SporeBed":
			return "%d %s %s" % [m.tray, _bits(m.grow), m.lit]
		"Burner":
			var fuel: Array = m.fuel.map(func(e: Array) -> String: return _stack_line(e[0], e[1], 0))
			return "%s, %s %d %s" % ["; ".join(fuel), _bits(m.burn_left), m.color, m.enabled]
		"Ember":
			return "%d %s" % [m.coal, _bits(m.burn_left)]
		"Accumulator":
			return _bits(m.stored)
		"Button":
			return _bits(m.hold_left)
		"Pharos":
			return "%d %s %s" % [m.color, m.dome_up, _bits(m.dome_hp)]
		"Basket", "Cart", "Bench", "Lumber", "Rod", "Guard":
			return _workplace(m)
		"OrderBox":
			return _workplace(m.carrier)
		"Stall":
			return _workplace(m.seller)
		"Mail":
			return "%d «%s» %s" % [m.owner_uid, m.owner_nick, _pad(m)]
		"Pail":
			return "%d %d %d, %d «%s», %d %d %d" % [m.fish, m.mail_fish, m.level, m.owner_uid, m.owner_nick, m.robbed, m.robbed_day,
					m._lock_day]
	return ""


## Заводной котик в числах, как `Console::numbers` ядра. Откуда был груз, которого в лапах уже нет, ядро не помнит.
func _console(m: Node) -> Array:
	var source: Vector2i = m.hold_from if m.hold_n > 0 else Vector2i(-1, -1)
	return [m.state, m.why, m.cur, m.pc, int(m.at_home), m.cat.x, m.cat.y, m.face, m.steps, m._left, m._stood, m.hold_id, m.hold_n,
			source.x, source.y, m.want_id, m.paint.size()] + Array(m._reps)


func _workplace(m: Node) -> String:
	return "%d «%s», %d %d, %s; %s" % [m.owner_uid, m.owner_nick, m.worker, m.skill, " ".join(_shift(m).map(_bits)), _details(m)]


## Своё у верстака, пенька, ящика заказа, удочки, поста и прилавка, как `Workplace::details` ядра.
func _details(m: Node) -> Array[int]:
	var out: Array[int] = []
	match m.kind:
		"Bench":
			for k: int in m.QUEUE:
				out.append(m.queue[k] if k < m.queue.size() else 0)
			out.append_array([m.missing, m._making, m._turn, _sum(m._taken.values())])
		"Lumber":
			for row: Array in m._carry:
				out.append_array([row[0], row[1]])
		"Carrier":
			for k: int in m.box.ROWS:
				out.append_array([m.box.want_id[k], m.box.want_n[k], m.box.auto_row[k]])
			out.append_array([_sum(m.box._promised.values()), m._promised_n])
		"Rod":
			for value: float in [m._cast_t, m._splash_t, m._look_t]:
				out.append(_bits(value).to_int())
			out.append_array([m.cast, m.water.x, m.water.y, m.fish_n, m.fish_cap, int(m.fed), m._carry])
		"Guard":
			out.append_array([int(m._side < 0), _bits(m._ring_t).to_int(), int(m._rang), int(not m._light.is_empty())])
		"Seller":
			out = _trade(m.stall)
	return out


## Прилавок в числах, как `Stall::numbers` ядра.
func _trade(stall: Node) -> Array[int]:
	var out: Array[int] = [stall.why, stall.side, stall.hearts, stall.streak, int(stall.has_chest), int(stall.remote),
			int(stall.owner_away), int(stall.waits_owner)]
	for value: float in [stall._next_t, stall._slow_t, stall._serve_t]:
		out.append(_bits(value).to_int())
	out.append_array([stall._rng.state, stall.seller._serving.get("who", -1)])
	for c: Dictionary in stall.queue:
		out.append_array([c["st"], c["who"], c["id"], c["n"], c["price"]])
		for field: String in ["left", "full", "t"]:
			out.append(_bits(c[field]).to_int())
		out.append_array([c["pay"], _bits(c["x"]).to_int(), int(c["solo"]), int(c.get("goods", true))])
	out.append_array(stall.forecast)
	return out


## Почтовая площадка в числах, как `Pad::numbers` ядра.
func _pad(m: Node) -> Array[int]:
	var out: Array[int] = [m.why, int(m.away), m.till, _bits(m._fly_t).to_int(), int(m._fly_up and m._fly_t > 0.0),
			_bits(m._slow_t).to_int(), m._pail_t, m._stock_t, m._tell_i]
	for o: Array in m.orders:
		out.append_array([load("res://scripts/world/biomes.gd").ORDER.find(o[5]), o[1], o[2], o[3], int(o[4] & 1 != 0),
				int(o[4] & 8 != 0), int(o[4] & 2 != 0) - int(o[4] & 4 != 0)])
	return out


func _sum(counts: Array) -> int:
	return counts.reduce(func(sum: int, count: int) -> int: return sum + count, 0)


## Что у работника в лапах и его образец.
func _burden(m: Node) -> Array:
	match m.kind:
		"Bench":
			return [0, 0, m.sample]
		"Rod", "Guard", "Seller":
			return [0, 0, 0]
		"Lumber":
			return [m._carry[0][0], m._carry[0][1], 0] if not m._carry.is_empty() else [0, 0, 0]
	return [m._carry_id if m._carry_n > 0 else 0, m._carry_n, m.only if m.kind == "Cart" else 0]


## Работник в числах, как `Workplace::numbers` ядра.
func _shift(m: Node) -> Array:
	var hired: bool = m.worker > 0
	return [m.state, m.why, m.moved, m.moved_day, m.trip_cells.x, m.trip_cells.y, m._timer, m._trip, float(m._mid), m._pay_t,
			m._no_work, m._said_pay_day, m._idle_t, m._watch_t, m._want_t, m._want_tick, m._night_why, m._pet_t] + _burden(m) \
			+ [m.paid_day if hired else -1, m.night_day if hired else -1]


func _rows(counts: Dictionary) -> String:
	return " ".join(counts.keys().map(func(id: int) -> String: return "%d×%d" % [id, counts[id]]))


## Память постройки на луче, как в tools/beam_reference.gd.
func _state(m: Node) -> PackedInt64Array:
	match m.kind:
		"Burner":
			return [m.light_stop, m._stop_now]
		"Mixer":
			return [m._held, m.inputs, m._held_budget, m._best_budget]
		"ColorGlass":
			return [m._passed, m._passed_now]
		"Shutter":
			return [m._held, m._ctrl, m._through, m._through_now]
		"Lever", "Button", "Sensor", "Plate":
			return [m.on, m._passed, m._passed_now]
		"Blinker":
			return [m.on, m._passed, m._passed_now]
		"Delay":
			return PackedInt64Array([m._in, m._in_now, m.out_code, m._head]) + PackedInt64Array(Array(m._buf))
		"Latch":
			return [m.on, m.color, m.out_dir, m._in, m._in_now, m._prev, m._recalled or m._primed]
		"Counter":
			return [m.value, m._carry_until if m.carry else -1, m.color, m.out_dir, m._in, m._in_now, m._prev, m._recalled or m._primed]
		"Neuron":
			return [m.firing, m._in, m._in_now, m.weights[0], m.weights[1], m.weights[2], m.weights[3], m.threshold]
		"Accumulator":
			return [m.color, m._emitting, m._fed_pass, m._fed, m._seen]
		"SignalLamp":
			return [m._beam_color, m._color_now]
		"Pharos":
			return [m.color]
		"Clockwork":
			return [m._beam, m._beam_now, m._beam_prev, m._primed]
		"Dispenser", "Launcher":
			return [m.lit, m._lit_now]
		"Piano":
			return [1, m.lit, m._lit_now]
		"Goal", "Hoop":
			return [int(m.pulsing()), 0, 0]   # сколько света прошло, они не помнят
		"Basket", "Cart", "Rod", "Bench", "Lumber":
			return [m.light_cmd, m._light_now]
		"OrderBox":
			return [m.carrier.light_cmd, m.carrier._light_now]
		"Stall":
			return [m.seller.light_cmd, m.seller._light_now]
		"Pail":
			return [m.locked, m._lock_now]
	return []


## Отрезки, обрывы и освещённые клетки: числа подряд.
func _rays() -> PackedInt32Array:
	var out := PackedInt32Array()
	for s in _world.beams.segments:
		out.append_array([s["from"].x, s["from"].y, s["to"].x, s["to"].y, s["dir"], s["color"], s["air"], int(s.get("faint", false))])
	out.append(-1)
	for b in _world.beams.break_points:
		out.append_array([b["cell"].x, b["cell"].y, b["color"], int(b["reason"] == "wall")])
	out.append(-1)
	var cells: Dictionary = _world.beams.cells
	var lit := cells.keys()
	lit.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y * _world.W + a.x < b.y * _world.W + b.x)
	for c: Vector2i in lit:
		out.append_array([c.y * _world.W + c.x, cells[c], _world.beams.strong_cells.get(c, 0)])
	return out


## Свет в случайных клетках, чаще у лучей: место и сила.
func _lit() -> Array:
	var strong: Array = _world.beams.strong_cells.keys()
	var cells := PackedInt32Array()
	var power := PackedFloat64Array()
	for i in 2000:
		var c := _somewhere()
		if i % 2 == 0 and not strong.is_empty():
			c = strong[_rng.randi_range(0, strong.size() - 1)] + Vector2i(_rng.randi_range(-3, 3), _rng.randi_range(-3, 3))
		if _world.in_bounds(c.x, c.y):
			cells.append(c.y * _world.W + c.x)
			power.append(_world.light_at(c))
	return [cells, power]


func _all_plants() -> String:
	return "\n".join(range(_world.plants.size()).map(_plant))


func _plant(i: int) -> String:
	var p: Node2D = _world.plants[i]
	return "%s %s, %s %s, %s, dna %d «%s», fruit %d %s, %s, %s %s" % [p.kind, _cell(_world.world_to_cell(p.home_pos)),
			p.no_chop, p.alive, _bits(p.born), p.dna, p.by, _game.flora_at(i), _bits(_game._flora_t[i]),
			_cell(p.cow_blast_landing), _point(p.global_position), p.floating]


func _things() -> String:
	var out: Array = _save._item_nodes().map(_thing_line)
	out.sort()
	return "\n".join(out)


func _thing_line(e: Node2D) -> String:
	var bag: Array = e.bag.map(func(s: Array) -> String: return _stack_line(s[0], s[1], s[2] if s.size() > 2 else 0))
	var pin: String = " pin " + _cell(e.pin_cell) if e.pinned else ""
	return "%s, %s, %s, %s, %s %s %s, bag %d [%s], %s %d%s" % [_stack_line(e.item_id, e.count, e.dna),
			_point(e.global_position), _point(e.vel), e.grounded and not e.pinned, _bits(e.age), e.despawn, _bits(e.pickup_delay),
			e.bag_owner, "; ".join(bag), e.dropped_by == _items.DROPPED_ANY, e.kept_for, pin]


func _hero_line() -> String:
	var slots: Array = _hero.inv.slots.map(func(s: RefCounted) -> String: return _stack_line(s.id, s.count, s.dna))
	var seen: Array = _hero.inv.seen_items.keys()
	seen.sort()
	var gifts: Array = [Skills.run_k(_hero.skills), Perks.jump_k(_hero.perks), Perks.swim_k(_hero.perks), Perks.air_k(_hero.perks),
			Perks.lava_k(_hero.perks), Skills.dig_k(_hero.skills), Perks.food_k(_hero.perks), Perks.magnet_k(_hero.perks),
			_hero.max_hp(), Perks.fall_safe(_hero.perks, Balance.FALL_SAFE_TILES)]
	return "%s, %s, %s %d, hp %s, %s %s, air %s, gifts %s, slot %d of %d %d, [%s], seen %s" % [_point(_hero.global_position),
			_point(_hero.vel), _hero.on_ground, _hero.facing, _bits(_hero.hp), _bits(_hero.invuln), _bits(_hero._regen),
			_bits(_hero.air), " ".join(gifts.map(_bits)), _hero.inv.selected, _hero.inv.hotbar_size, _hero.inv.open,
			"; ".join(slots), " ".join(seen.map(str))]

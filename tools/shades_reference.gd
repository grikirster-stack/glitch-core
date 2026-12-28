extends SceneTree
## Эталон рисунка теней для ядра на Rust (ADR-037): что рисует Phantom._draw во всех краях — эхо, рой,
## тень, копатель, двойник и лазутчики соседей по ярмарке, в погоне, раненые, оглушённые, под взглядом, на
## перекличке — и куда ложится их тень.
## Сверяет engine/examples/verify_shades.rs.
##
##   python3 -B tools/ci_tool.py res://tools/shades_reference.gd --quit-after 2

const SEED := 31337
const OUTPUT := "res://engine/target/shades.bin"
const COUNT := 6000
## Порядок видов — `Shadow::ALL` ядра.
const KINDS: Array[String] = ["echo", "swarm", "shade", "burrower", "doppel"]


## Герой, под которого маскируется двойник.
class Hero:
	extends Node2D
	var facing := 1
	var look := 0
	var layout := {}

	func body_layout() -> Dictionary:
		return layout


var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В режиме --script эти классы обращаются к автозагрузкам, поэтому грузим их здесь.
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	var canvas = Recorder.new()
	Recorder.pen = canvas
	rng.seed = SEED
	var world: Node = root.get_node("World")
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	var style: GDScript = load("res://scripts/world/biome_style.gd")
	var avatar: GDScript = Recorder.open("res://scripts/core/avatar.gd")
	var shadow: GDScript = Recorder.open("res://scripts/core/ground_shadow.gd")
	var glitch: GDScript = load("res://scripts/ui/glitch_calm.gd")
	var script: GDScript = Recorder.open_node("res://scripts/entities/phantom.gd", {
		"GroundShadow.draw(self,": "ground.call(Pen.pen,",
		"Avatar.draw(self,": "cat.call(Pen.pen,",
		"if NetTeam.lamp_state(self) == NetTeam.Lamp.RED:": "if called:",
		"Avatar.draw_rollcall(self,": "lamp.call(Pen.pen,",
		"NetTeam.doppel_revealed(self)": "pass",
		"spy.caught(self,": "spy.caught(null,",
		"_signs.draw_rect(": "Pen.pen.draw_rect(",
		"_signs.draw_set_transform(": "Pen.pen.draw_set_transform(",
		"\t\t_paint_spy_name(whose)\n": "",
		"var _land: Dictionary = {}": "var _land: Dictionary = {}\nvar ground: Callable\nvar cat: Callable\nvar lamp: Callable\nvar called := false",
	})
	world.blind = true
	world.biome = "meadow"
	world._generate_terrain(SEED)
	canvas.out.put_data(world.tiles)
	canvas.out.put_u16(COUNT)
	var hero := Hero.new()
	root.add_child(hero)
	for i in COUNT:
		var biome := rng.randi_range(0, biomes.size() - 1)
		world.biome = biomes[biome]
		var shade: Node2D = script.new()
		shade.kind = KINDS[i % KINDS.size()]
		shade.ground = shadow.draw
		shade.cat = avatar.draw
		shade.lamp = avatar.draw_rollcall
		root.add_child(shade)   # _ready: край, силы, часы рисунка
		shade.remove_from_group("phantom")
		shade.set_physics_process(false)
		shade.display_name = ""   # имя двойника пишет клиент своим шрифтом
		shade.player = hero
		shade.state = rng.randi_range(0, 3)
		shade.facing = [-1, 1][rng.randi_range(0, 1)]
		shade.vel = Vector2([0.0, rng.randf_range(-160.0, 160.0)][rng.randi_range(0, 1)], 0.0)
		shade.stun = rng.randf_range(0.1, 3.0) if rng.randi_range(0, 4) == 0 else 0.0
		shade.hp = shade.max_hp * ([1.0, rng.randf()][rng.randi_range(0, 1)])
		shade.frozen = shade.kind == "doppel" and rng.randi_range(0, 2) == 0
		shade.called = rng.randi_range(0, 2) == 0
		shade.jitter = rng.randf_range(0.0, 400.0)
		shade.on_ground = rng.randf() < 0.5
		shade.loot_fish = rng.randi_range(1, 3) if shade.kind == "shade" and rng.randi_range(0, 1) == 0 else 0
		shade.spy = rng.randi_range(0, 2) if shade.kind == "shade" else 0
		var x := rng.randf_range(40.0, world.W * 16.0 - 40.0)
		var floor_y: float = world.surface[int(x / 16.0)] * 16.0
		shade.global_position = Vector2(x, floor_y - 11.0 - (0.0 if shade.on_ground else rng.randf_range(0.0, 120.0)))

		hero.facing = [-1, 1][rng.randi_range(0, 1)]
		hero.look = rng.randi_range(0, 0xFFFF)
		var walk := rng.randf_range(0.0, 200.0)
		var breath := rng.randf_range(0.0, 200.0)
		var speed: float = [0.0, rng.randf_range(0.0, 1.6)][rng.randi_range(0, 1)]
		var air := rng.randf() < 0.2
		hero.layout = avatar.layout(hero.look, hero.facing, walk, breath, speed, air, false)

		for value: int in [biome, i % KINDS.size(), int(shade.state == 2), int(shade.facing > 0), int(shade.stun > 0.0),
				int(shade.frozen), int(shade.on_ground), int(shade.loot_fish > 0), int(hero.facing > 0), int(air),
				int(shade.called), shade.spy]:
			canvas.out.put_u8(value)
		canvas.out.put_u16(hero.look)
		for value: float in [shade.global_position.x, shade.global_position.y, shade.vel.x]:
			canvas.out.put_float(value)
		for value: float in [shade.jitter, shade.hp / shade.max_hp, walk, breath, speed]:
			canvas.out.put_double(value)
		# В одной и той же позе при обычном и при неподвижном расслоении.
		for calm: bool in [false, true]:
			glitch.set_calm(calm)
			canvas.draw_set_transform(Vector2.ZERO)
			shade._draw()
			canvas.end_list()
		glitch.set_calm(false)
		if shade.loot_fish > 0 or shade.spy > 0:
			shade._paint_signs()
			canvas.end_list()
		shade.free()
	hero.free()
	var ok: bool = canvas.save(OUTPUT)
	print("Тени — %d рисунков" % COUNT)
	quit(0 if ok else 1)

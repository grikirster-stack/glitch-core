extends SceneTree
## Эталон рисунка котиков-мобов для ядра на Rust (ADR-037): NinjaCat._draw всех кланов — на бегу, в прыжке,
## в замахе, раненые и расколдованные, — их зрачки, звёздочки в полёте, облачко дыма и Большой Мур: гуляет,
## спит, сердится, с трещинами в стенах вокруг и с сердечками. И котята с крыш: зовут, едут на спине и бегут домой.
## Сверяет engine/examples/verify_clans.rs.
##
##   python3 -B tools/ci_tool.py res://tools/clans_reference.gd --quit-after 2

const SEED := 31337
const OUTPUT := "res://engine/target/clans.bin"
const CATS := 4000
const STARS := 1500
const PUFFS := 200
const GIANTS := 1500
const KITTENS := 600
const SWAPS := {
	"cat_mob": {
		"World.add_world_node(p)": "pass",
	},
	"ninja_cat": {
		"GroundShadow.draw(self,": "ground.call(Pen.pen,",
		"Avatar.draw(self,": "cat.call(Pen.pen,",
		"_eyes.draw_rect(": "Pen.pen.draw_rect(",
		"CatMob.puff(global_position)   # появился в дыму": "pass",
		"var clan: Dictionary = {}": "var clan: Dictionary = {}\nvar ground: Callable\nvar cat: Callable",
		"-> NinjaCat:\n\tvar n: NinjaCat = NinjaCat.new()": ":\n\tvar n = new()",
	},
	"giant_cat": {
		"Avatar.draw(self,": "cat.call(Pen.pen,",
		"var state: int = St.WANDER": "var state: int = St.WANDER\nvar cat: Callable",
		"-> GiantCat:\n\tvar g: GiantCat = GiantCat.new()": ":\n\tvar g = new()",
	},
	"kitten": {
		"-> Kitten:\n\tvar k: Kitten = Kitten.new()": ":\n\tvar k = new()",
		# Слово над малышом пишет шрифт, в ядре его нет, поэтому плашку под ним не снимаем.
		"draw_rect(Rect2(wp.x - 2.0, wp.y - 7.0, ww + 4.0, 9.0), Color(0.13, 0.10, 0.13, 0.75))": "pass",
	},
	"shuriken": {
		"-> Shuriken:\n\tvar s: Shuriken = Shuriken.new()": ":\n\tvar s = new()",
	},
}



## Герой, у которого звёздочка под носом.
class Hero:
	extends Node2D
	var dead := false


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
	var scripts: Dictionary = Recorder.open_family(["res://scripts/entities/cat_mob.gd", "res://scripts/entities/ninja_cat.gd",
			"res://scripts/entities/giant_cat.gd", "res://scripts/entities/kitten.gd", "res://scripts/entities/shuriken.gd"], SWAPS)
	world.blind = true
	world.biome = "meadow"
	world._generate_terrain(SEED)
	canvas.out.put_data(world.tiles)
	canvas.out.put_u16(CATS)
	for i in CATS:
		var biome := i % biomes.size()
		world.biome = biomes[biome]
		var ninja: Node2D = scripts["ninja_cat"].create(Vector2.ZERO, i)
		ninja.ground = shadow.draw
		ninja.cat = avatar.draw
		root.add_child(ninja)
		ninja.set_physics_process(false)
		ninja.state = rng.randi_range(0, 2)
		ninja.facing = [-1, 1][rng.randi_range(0, 1)]
		ninja.vel = Vector2([0.0, rng.randf_range(-160.0, 160.0)][rng.randi_range(0, 1)], 0.0)
		ninja.on_ground = rng.randf() < 0.7
		ninja.hp = [60.0, 30.0][rng.randi_range(0, 1)]
		ninja.hurt_t = [0.0, 0.2][rng.randi_range(0, 1)]
		ninja.breath = rng.randf_range(0.0, 200.0)
		ninja.walk_anim = rng.randf_range(0.0, 200.0)
		ninja._freed_t = rng.randf_range(0.0, 1.6)
		var x := rng.randf_range(40.0, world.W * 16.0 - 40.0)
		var floor_y: float = world.surface[int(x / 16.0)] * 16.0
		ninja.global_position = Vector2(x, floor_y - 11.0 - (0.0 if ninja.on_ground else rng.randf_range(0.0, 120.0)))
		for value: int in [biome, ninja.state, int(ninja.facing > 0), int(ninja.on_ground), int(ninja.hp < 60.0), int(ninja.hurt_t > 0.0)]:
			canvas.out.put_u8(value)
		for value: float in [ninja.global_position.x, ninja.global_position.y, ninja.vel.x]:
			canvas.out.put_float(value)
		for value: float in [ninja.breath, ninja.walk_anim, ninja._freed_t]:
			canvas.out.put_double(value)
		canvas.draw_set_transform(Vector2.ZERO)
		ninja._draw()
		ninja._draw_eyes()
		canvas.end_list()
		ninja.free()
	_draw_stars(canvas, scripts["shuriken"], biomes, style)
	_draw_puffs(canvas, scripts["cat_mob"])
	_draw_giants(canvas, scripts["giant_cat"], avatar, biomes)
	_draw_kittens(canvas, scripts["kitten"])
	var ok: bool = canvas.save(OUTPUT)
	print("Ниндзя — %d рисунков, звёздочек %d, Большого Мура %d, котят %d" % [CATS, STARS, GIANTS, KITTENS])
	quit(0 if ok else 1)


func _draw_stars(canvas, script: GDScript, biomes: Array, style: GDScript) -> void:
	var hero := Hero.new()
	root.add_child(hero)
	root.get_node("Game").local_player = hero
	canvas.out.put_u16(STARS)
	for i in STARS:
		var biome := i % biomes.size()
		var star: Node2D = script.create(Vector2.ZERO, Vector2.ZERO, null)
		root.add_child(star)
		star.set_physics_process(false)
		star.style = style.ninja(biomes[biome])["star"]
		star.reflected = rng.randi_range(0, 2) == 0
		star._spin = rng.randf_range(0.0, 90.0)
		var near := rng.randi_range(0, 1) == 0
		hero.global_position = Vector2(20.0 if near else 200.0, 0.0)
		for value: int in [biome, int(star.reflected), int(near)]:
			canvas.out.put_u8(value)
		canvas.out.put_double(star._spin)
		star._draw()
		canvas.end_list()
		star.free()
	root.get_node("Game").local_player = null
	hero.free()


func _draw_puffs(canvas, script: GDScript) -> void:
	canvas.out.put_u16(PUFFS)
	var puff: Node2D = script.Puff.new()
	root.add_child(puff)
	puff.set_process(false)
	for i in PUFFS:
		puff.t = rng.randf_range(0.0, 0.55)
		canvas.out.put_double(puff.t / 0.55)
		puff._draw()
		canvas.end_list()
	puff.free()


## Большой Мур. Слова над ним и имя пишет шрифт, в ядре его нет, поэтому плашки под ними не снимаем.
func _draw_giants(canvas, script: GDScript, avatar: GDScript, biomes: Array) -> void:
	var world: Node = root.get_node("World")
	canvas.out.put_u16(GIANTS)
	for i in GIANTS:
		var biome := i % biomes.size()
		world.biome = biomes[biome]
		var at := Vector2(rng.randf_range(400.0, 9000.0), rng.randf_range(300.0, 1500.0))
		var giant: Node2D = script.create(at, i)
		giant.cat = avatar.draw
		root.add_child(giant)
		giant.set_physics_process(false)
		giant.state = rng.randi_range(0, 3)
		giant.facing = [-1, 1][rng.randi_range(0, 1)]
		giant.vel = Vector2([0.0, rng.randf_range(-70.0, 70.0)][rng.randi_range(0, 1)], 0.0)
		giant.hurt_t = [0.0, 0.2][rng.randi_range(0, 1)]
		giant._paw_t = [0.0, 0.0, 0.3][rng.randi_range(0, 2)]
		giant._hearts_t = [0.0, rng.randf_range(0.01, 1.2)][rng.randi_range(0, 1)]
		giant.breath = rng.randf_range(0.0, 200.0)
		giant.walk_anim = rng.randf_range(0.0, 200.0)
		for value: int in [biome, giant.state, int(giant.facing > 0), int(giant._paw_t > 0.0), int(giant.hurt_t > 0.0)]:
			canvas.out.put_u8(value)
		for value: float in [giant.global_position.x, giant.global_position.y, giant.vel.x]:
			canvas.out.put_float(value)
		for value: float in [giant.breath, giant.walk_anim, 1.2 - giant._hearts_t if giant._hearts_t > 0.0 else -1.0]:
			canvas.out.put_double(value)
		var cracks: int = [0, 0, 1, 3][rng.randi_range(0, 3)]
		canvas.out.put_u8(cracks)
		for number in cracks:
			var c := Vector2i(at / 16.0) + Vector2i(rng.randi_range(-3, 3), number)
			giant._cracks[c] = 2.0
			canvas.out.put_u16(c.x)
			canvas.out.put_u16(c.y)
		giant._draw()
		canvas.end_list()
		giant.free()


## Котята с крыш. Знак «!» и «мяу!» над ними тоже пишет шрифт.
func _draw_kittens(canvas, script: GDScript) -> void:
	canvas.out.put_u16(KITTENS)
	for i in KITTENS:
		var kitten: Node2D = script.create(Vector2.ZERO, [0, 1, 3, 4, 5][i % 5])
		kitten.state = rng.randi_range(0, 3)
		kitten.facing = [-1, 1][rng.randi_range(0, 1)]
		kitten.breath = rng.randf_range(0.0, 200.0)
		kitten._home_t = rng.randf_range(0.0, 2.4)
		for value: int in [kitten.owner_i, kitten.state, int(kitten.facing > 0)]:
			canvas.out.put_u8(value)
		for value: float in [kitten.breath, kitten._home_t]:
			canvas.out.put_double(value)
		kitten._draw()
		canvas.end_list()
		kitten.free()

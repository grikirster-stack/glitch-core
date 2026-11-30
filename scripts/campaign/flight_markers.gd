extends Node2D
var mission
var age := 0.0
const AMBER := Color("#ffd178")
const LIGHT := Color("#88e4d1")
const WOOD := Color("#b18062")
const INK := Color("#3a3640")


func _ready() -> void:
	z_index = 12


func _process(dt: float) -> void:
	age += dt
	queue_redraw()


func _draw() -> void:
	if not is_instance_valid(mission): return
	if mission.result == Mission.Result.WON and mission.chapter == 5:
		for i in 3:
			draw_set_transform(mission.pos("stove")+Vector2((i-1)*21,0),0,Vector2.ONE)
			_cat([0x3311,0x8642,0xb652][i])
		draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
		return
	if mission.result != Mission.Result.RUNNING: return
	if mission.chapter == 4 and World.biome == Biomes.SNOW: return
	var visible_rect := get_viewport_rect().grow(80.0)
	var camera := get_canvas_transform()
	for key in mission.stations:
		var p: Vector2 = mission.pos(key)
		if not p.is_finite() or not visible_rect.has_point(camera*p): continue
		if key in ["arcs","land","fuel","defend","home"]: continue
		var active: bool = mission.available(key)
		if not active and not mission.found.has(key) and key not in ["shutter","puddle"]: continue
		draw_set_transform(p,0,Vector2.ONE)
		_prop(key, mission.stations[key].kind)
		if active: _pin()
	if mission.can_swap_cargo():
		draw_set_transform(mission.action_point("@cargo"),0,Vector2.ONE)
		_box(Vector2.ZERO)
		_pin()
	for i in mission.runners.size():
		var p: Vector2 = mission.runners[i]
		draw_set_transform(p,0,Vector2.ONE)
		if mission.chapter == 3:
			draw_line(Vector2(-14,6),Vector2(13,6),LIGHT,2)
			draw_line(Vector2(13,6),Vector2(17,2),LIGHT,2)
			draw_rect(Rect2(-12,0,24,5),WOOD)
			if mission.found.has("coal"): _box(Vector2(-7,-3))
			if mission.found.has("lens"): _box(Vector2(7,-3))
			if mission.brake: draw_line(Vector2(-11,2),Vector2(-14,9),AMBER,2)
		else:
			_cat([0x3311,0x8642,0xb652][i%3])
			draw_string(ThemeDB.fallback_font,Vector2(-15,-19),["Уголёк","Ива","Тиша"][i%3],HORIZONTAL_ALIGNMENT_LEFT,-1,7,AMBER)
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)


func _pin() -> void:
	var tip := Vector2(0,-28+sin(age*3)*1.5)
	draw_colored_polygon(PackedVector2Array([tip,tip+Vector2(-3,-5),tip+Vector2(3,-5)]),AMBER)


func _box(at: Vector2) -> void:
	draw_rect(Rect2(at+Vector2(-7,-7),Vector2(14,11)),WOOD)
	draw_rect(Rect2(at+Vector2(-2,-7),Vector2(3,11)),AMBER)
	draw_rect(Rect2(at+Vector2(-7,-7),Vector2(14,11)),INK,false,1)


func _cat(look: int) -> void:
	Avatar.draw(self,Avatar.layout(look,1,0.0,age,0.0,false,false),look,{"breath":age,"outfit":BiomeStyle.outfit(World.biome)})


func _prop(key: String, kind: String) -> void:
	if kind == "cat":
		if key in ["tisha","ember","iva"] and not mission.runners.is_empty(): return
		_cat(Village.npc_look(0) if key == "table" else (Village.npc_look(1) if key == "ryzh" else absi(key.hash()) & 0xffff))
		if key == "table":
			draw_rect(Rect2(5,-3,17,2),WOOD)
			draw_rect(Rect2(7,-1,2,8),WOOD)
			draw_rect(Rect2(18,-1,2,8),WOOD)
			draw_rect(Rect2(9,-4,9,5),Color("#d59a91"))
			draw_rect(Rect2(11,-7,3,3),AMBER)
		return
	if kind == "shutter":
		draw_rect(Rect2(-9,-18,18,18),WOOD)
		draw_rect(Rect2(-6,-15,12,12),INK if mission.found.has(key) else AMBER)
		if mission.found.has(key):
			for i in 3: draw_line(Vector2(-6,-14+i*4),Vector2(6,-14+i*4),WOOD,2)
		return
	if kind in ["kit","load","order","glass","forge","hull"]:
		_box(Vector2.ZERO)
	elif kind in ["scope","bearing","beam","beam_short","beam_return","cross"]:
		draw_line(Vector2(0,-7),Vector2(-6,6),WOOD,2)
		draw_line(Vector2(0,-7),Vector2(6,6),WOOD,2)
		draw_line(Vector2(-8,-4),Vector2(9,-13),INK,5)
		draw_circle(Vector2(9,-13),3,LIGHT)
	elif kind == "observe":
		draw_line(Vector2(-12,5),Vector2(10,5),LIGHT,2)
		var t := fmod(age,3.8)
		if t<0.23 or (t>0.52 and t<0.76) or (t>1.05 and t<1.9):
			draw_line(Vector2(-4,3),Vector2(6,3),AMBER,2)
	else:
		draw_rect(Rect2(-2,-10,4,17),WOOD)
		draw_rect(Rect2(-9,-14,18,10),INK)
		draw_line(Vector2(-6,-9),Vector2(5,-9),LIGHT,1)

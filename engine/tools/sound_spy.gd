extends "res://scripts/autoload/sfx.gd"
## Sfx, который не играет, а записывает, о чём его просят: по записи сверяют, что слышно в мире
## (engine/src/world/hear.rs). Камеры у инструментов нет, слышно рядом с котиком.

## Имена по порядку Sound::ALL.
var names: Array = []
var hero: Node2D
var _heard := PackedFloat64Array()


## Поставить запись на место настоящего Sfx.
static func install(tree: SceneTree, cat: Node2D) -> Node:
	var sfx: Node = tree.root.get_node("Sfx")
	var first: Array = sfx.sounds.keys().filter(func(id: String) -> bool: return not sfx.LAZY.has(id))
	first.append_array(sfx.LAZY.keys())
	sfx.set_script(load("res://engine/tools/sound_spy.gd"))
	sfx.names = first
	sfx.hero = cat
	return sfx


## Что попросили сыграть с прошлого раза, по пять чисел на звук: номер, где, громкость и высота.
## Без места — INF.
func take() -> PackedFloat64Array:
	var heard := _heard
	_heard = PackedFloat64Array()
	return heard


## Новый мир: петли прежнего замолчали, счёт их начинается заново.
func forget() -> void:
	_heard = PackedFloat64Array()
	_loops = {}
	_loop_seq = 0


## Какие петли звучат, по четыре числа на каждую: ручка, где и громкость.
func hums() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for h: int in _loops:
		var at: Vector2 = _loops[h]["pos"]
		out.append_array([h, at.x, at.y, _loops[h]["db"]])
	return out


func play(id: String, volume_db: float = 0.0, pitch: float = 1.0) -> bool:
	return play_at(id, Vector2.INF, volume_db, pitch)


func play_at(id: String, pos: Vector2, volume_db: float = 0.0, pitch: float = 1.0) -> bool:
	_heard.append_array([names.find(id), pos.x, pos.y, volume_db, pitch])
	return true


func in_earshot(pos: Vector2) -> bool:
	return hero.global_position.distance_to(pos) <= HEAR_DIST


## Голоса петлям раздаёт настоящий Sfx, а здесь хватает списка.
func ensure(_id: String) -> bool:
	return true


func _refresh_loops() -> void:
	pass


func _process(_delta: float) -> void:
	pass

class_name WorkGuard
extends Workplace
## Пост сторожа (docs/workers.md § 3, этап 7 хозяйства): фонарь на столбе с колокольчиком.
## Сторож — единственный работник, который днём спит, а ночью работает: ходит с фонарём
## вдоль поста и раз в GUARD_EVERY секунд звонит в колокольчик — тени ближе GUARD_RADIUS
## клеток убегают на GUARD_FLEE секунд. Между звонами они успевают подойти: пост бережёт
## копилку, сундуки и постройки рядом, но не заменяет свет и маяк.
##
## На дежурстве сторож зажигает фонарь на столбе: он светит, как обычный фонарь, и тени,
## что боятся света, к посту не идут вовсе. Нет сторожа, спит или сидит без рыбки — фонарь
## погашен.
##
## Зарплата — та же рыбка за смену. Счёт «за ночь» — сколько теней он прогнал.
## Считает хост; клиенту хватает общего хвоста рабочего места (ходка, счёт).

const C_POLE: Color = Color("#7A5230")
const C_POLE_HI: Color = Color("#B07A48")
const C_IRON: Color = Color("#6B7486")
const C_GLOW: Color = Color("#FFD24A")
const C_GLOW_OFF: Color = Color("#8A7A5A")
const C_BELL: Color = Color("#E8A848")

## Сторона следующей ходки: −1 — влево, 1 — вправо.
var _side: int = 1
## Круг звона расходится от сторожа (секунд осталось; рисунок).
var _ring_t: float = 0.0
var _rang: bool = false
## Источник света фонаря на столбе (World.add_light_source; {} — погашен).
var _light: Dictionary = {}


func _init() -> void:
	kind = "Guard"
	z_index = 3


func has_time_animation() -> bool:
	return worker > 0 or _ring_t > 0.0


func job_key() -> String:
	return "сторожит по ночам у поста"   # i18n: таблица


func place_key() -> String:
	return "пост"   # i18n: таблица


func _sleeps_now() -> bool:
	return not Game.is_night()


## Сторож поста не бросает и на дневную работу не ходит: он работает, когда остальные спят.
func joins_pool() -> bool:
	return false


func _sleep_word() -> String:
	return Tr.word("спит до заката")


func _work_word() -> String:
	return Tr.word("сторожит")


func count_text() -> String:
	return tr("прогнал теней: %d") % moved if moved > 0 else ""


# ------------------------------------------------------------------ НОЧЬ

## Сторож на дежурстве: ночь, смена оплачена (и у хоста, и по записи сети у клиента).
func on_duty() -> bool:
	return worker > 0 and (state == St.WORK or (state == St.IDLE and why == Why.NONE))


## Фонарь на столбе горит, пока сторож на дежурстве.
func _sync_light() -> void:
	var want: bool = on_duty() and is_inside_tree()
	if want == (not _light.is_empty()):
		return
	if want:
		_light = World.add_light_source(global_position, World.LIGHT_BASE_RADIUS + World.LIGHT_RADIUS_PER_POWER * Balance.GUARD_LIGHT,
				Balance.GUARD_LIGHT)
	else:
		World.remove_light_source(_light)
		_light = {}
	queue_redraw()


func _exit_tree() -> void:
	if not _light.is_empty():
		World.remove_light_source(_light)
		_light = {}


func _process(delta: float) -> void:
	super(delta)
	_sync_light()
	_ring_t = maxf(0.0, _ring_t - delta)
	# Звон виден и клиенту: середина ходки приходит долей progress.
	if state == St.WORK and progress >= 0.5:
		if not _rang:
			_rang = true
			_ring_t = 0.7
	else:
		_rang = false
	if _ring_t > 0.0:
		queue_redraw()


func _start_trip() -> void:
	_side = -_side
	trip_cells = Vector2i(_side * Balance.GUARD_WALK, 0)
	_leave(Balance.GUARD_EVERY)


## Середина обхода: звон. Тени рядом с постом убегают от него.
func _midway() -> void:
	var n: int = scare()
	if n > 0:
		_count(n)
		_sound("coin", -10.0, 1.7)


## Прогнать тени ближе GUARD_RADIUS клеток от поста (хост). Возвращает, сколько их было.
func scare() -> int:
	var n: int = 0
	var r: float = float(Balance.GUARD_RADIUS * World.TILE)
	for p in get_tree().get_nodes_in_group("phantom"):
		if not is_instance_valid(p) or not bool(p.get("alive")) or not p.has_method("force_flee"):
			continue
		if global_position.distance_squared_to((p as Node2D).global_position) > r * r:
			continue
		p.force_flee(Balance.GUARD_FLEE, global_position)
		n += 1
	return n


# ------------------------------------------------------------------ СТРОКИ

func status_pack() -> String:
	if worker <= 0 and Workers.come_alone():
		return "Пост сторожа: место свободно. На рассвете придёт котик — он будет ходить тут с фонарём."   # i18n: таблица
	if worker <= 0:
		return "Пост сторожа: место свободно. Расколдуй ночью котика-ниндзя — он будет ходить тут с фонарём и звоном прогонять теней."   # i18n: таблица
	if state == St.WORK or (state == St.IDLE and why == Why.NONE):
		return Tr.pack("%s сторожит: раз в %d секунд звонит в колокольчик — тени ближе %d клеток убегают. За ночь прогнал: %d.", [
				worker_word(), int(Balance.GUARD_EVERY) + 1, Balance.GUARD_RADIUS, moved])
	return super()


## Плашка ПК вмещает около 60 знаков вместе с « · [X] — забрать» (сценарий guard_post).
func logic_hint() -> String:
	if worker <= 0:
		return tr("%s ждёт работника") % Tr.cap(place_name()) if Workers.come_alone() else tr("Пост ждёт котика-ниндзя")
	if state == St.WORK or (state == St.IDLE and why == Why.NONE):
		return tr("[E] — %s сторожит, прогнал %d") % [worker_name(), moved]
	return super()


# ------------------------------------------------------------------ РИСУНОК

## Звон расходится до края круга поста — его видно издалека.
func paint_box() -> Rect2:
	return super().grow(float(Balance.GUARD_RADIUS * World.TILE)) if _ring_t > 0.0 else super()


func _draw() -> void:
	# Столб с перекладиной: на крюке — фонарь, рядом колокольчик. Фонарь горит, пока сторож
	# на дежурстве.
	var lit: bool = has_meta("icon") or on_duty()
	if lit and not has_meta("icon") and PixelCanvas.can_draw():
		draw_circle(Vector2(3.5, -1.0), 15.0, Color(1.0, 0.85, 0.4, 0.10))
		draw_circle(Vector2(3.5, -1.0), 9.0, Color(1.0, 0.9, 0.5, 0.16))
	draw_rect(Rect2(-5.0, -7.0, 2.0, 15.0), C_POLE)
	draw_rect(Rect2(-5.0, -7.0, 1.0, 15.0), C_POLE_HI)
	draw_rect(Rect2(-7.0, 7.0, 6.0, 1.0), C_POLE)
	draw_rect(Rect2(-5.0, -8.0, 10.0, 1.0), C_POLE)
	draw_rect(Rect2(3.0, -7.0, 1.0, 2.0), C_IRON)
	draw_rect(Rect2(1.0, -5.0, 6.0, 1.0), C_IRON)
	draw_rect(Rect2(2.0, -4.0, 4.0, 5.0), C_GLOW if lit else C_GLOW_OFF)
	draw_rect(Rect2(1.0, 1.0, 6.0, 1.0), C_IRON)
	if lit:
		draw_rect(Rect2(3.0, -3.0, 2.0, 3.0), Color("#FFF4C8"))
	draw_rect(Rect2(-2.0, -7.0, 1.0, 1.0), C_IRON)
	draw_rect(Rect2(-3.0, -6.0, 3.0, 2.0), C_BELL)
	draw_rect(Rect2(-2.0, -4.0, 1.0, 1.0), C_IRON)
	if has_meta("icon"):
		return
	# Сторож ходит вдоль поста с фонарём в лапах (по дороге: в стену не идёт); днём спит у столба.
	var spot: Dictionary = worker_spot()
	_draw_worker(spot["at"], int(spot["face"]), C_GLOW if state == St.WORK else Color(0, 0, 0, 0))
	# Звон: круг расходится от поста до края его круга.
	if _ring_t > 0.0 and PixelCanvas.can_draw():
		var k: float = 1.0 - _ring_t / 0.7
		draw_arc(Vector2.ZERO, float(Balance.GUARD_RADIUS * World.TILE) * k, 0.0, TAU, 48,
				Color(1.0, 0.9, 0.5, 0.35 * (1.0 - k)), 1.5, true)

class_name MapEditor
extends Node2D
## Редактор карты — мастерская без котика (docs/adr/0011-workshop.md, этап М5).
##
## Владелец, 10.12.2026: «в режиме мастерской по идее не должно быть котика, а по экрану
## можно перемещаться в любую точку и выбирать из палитры любой блок и менять его
## настройки, либо брать чертежи и ставить… кисть, чтобы сеять ресурсы… мастерская должна
## быть как редактор карты, а потом можно в неё обычно играть».
##
## Что тут:
##  * камера своя, свободная: клавиши, перетаскивание, колесо — масштаб, миникарта панели;
##    на телефоне — два пальца (сдвиг и щипок);
##  * кисть (блок мира или вещь из палитры, EditorPalette) с размером, ластик, область,
##    сеятель ресурсов, рука (настроить и повернуть постройку), пипетка, схема из тетради
##    под курсор, отмена и повтор мазка;
##  * «Играть»: на карте начинается обычная игра (Creative.play_map), из неё — обратно.
##
## Котик на это время — «лапа редактора» (Player.editing): невидим, висит над миром и
## только ставит и настраивает постройки за редактор, чтобы правила были те же, что в игре.
## Блоки мира, обшивку, воду и лаву редактор кладёт сам (World.set_tile): так рисует кисть
## любого размера и мазок можно отменить.
##
## Ввод — через тот же шов, что у героя: сценарий кладёт в test_input мировую точку, кнопки
## мыши и клавиши; пусто — мышь, клавиатура и пальцы.
##
## Редактор включается сам, когда игра — мастерская (wanted ставит main.gd; в сценариях и
## автотесте — нет: там мастерская остаётся прежней, с котиком). «Пройтись котиком» (cat_mode)
## возвращает прежний режим М1–М4: полёт, каталог, быстрая копка — им проверяют схему с
## плиткой, не уходя в обычную игру.

enum Tool { BRUSH, ERASER, AREA, SEED, HAND }
const TOOL_NAMES: Array[String] = ["Кисть", "Ластик", "Область", "Сеятель", "Рука"]   # i18n: таблица
const TOOL_KEYS: Array[int] = [KEY_B, KEY_X, KEY_G, KEY_V, KEY_H]
const TOOL_KEY_NAMES: Array[String] = ["B", "X", "G", "V", "H"]
## Что делает инструмент — одной строкой (подсказка при выборе).
# i18n: таблица
const TOOL_ABOUT: Array[String] = [
	"Кисть: левая кнопка рисует, правая стирает. Клик по постройке — повернуть, по сундуку — открыть.",
	"Ластик: стирает постройку, блок, обшивку — по слою за мазок.",
	"Область: протяни рамку, потом «Залить» тем, что в палитре, «Очистить» или «В наброски» (Ctrl+C). Esc — снять.",
	"Сеятель: сеет выбранный блок в породу. Правая кнопка убирает его.",
	"Рука: клик — настроить постройку или открыть сундук, правая кнопка — повернуть. Тяни — двигать карту.",
]
# i18n: таблица
const TOOL_ABOUT_TOUCH: Array[String] = [
	"Кисть: веди пальцем — рисует. Тап по постройке — повернуть, по сундуку — открыть.",
	"Ластик: веди пальцем — стирает по слою за мазок.",
	"Область: протяни рамку, потом «Залить» тем, что в палитре, «Очистить» или «В наброски».",
	"Сеятель: веди пальцем — сеет выбранный блок в породу.",
	"Рука: тап — настроить постройку или открыть сундук. Веди пальцем — двигать карту.",
]
## Размеры кисти, клеток по стороне.
const SIZES: Array[int] = [1, 3, 5, 7, 9]
## Густота сеятеля: доля клеток породы под кистью, которая становится ресурсом за один проход.
const DENSITIES: Array[float] = [0.04, 0.12, 0.30]
const DENSITY_NAMES: Array[String] = ["редко", "средне", "густо"]   # i18n: таблица
## Сеятель с зажатой кнопкой делает проход не чаще раза в столько секунд.
const SEED_GAP: float = 0.12
## Масштаб: px экрана на px мира. Дальше всего — вчетверо шире обычного вида героя.
const ZOOM_MIN: float = 0.55
const ZOOM_MAX: float = 4.4
const ZOOM_START: float = 1.6
const ZOOM_STEP: float = 1.2
const ZOOM_SMOOTH: float = 16.0
## Камера с клавиш: px экрана в секунду, с Shift — быстрее.
const PAN_SPEED: float = 720.0
const PAN_FAST: float = 2.5
## Сколько мазков помнит отмена.
const UNDO_MAX: int = 40
## Взрывы, что идут один за другим не реже этого (мс), — один шаг отмены: цепочка зарядов.
const BLAST_JOIN_MS: int = 2500
## На сколько клеток шире круга взрыва смотрит его отмена: вал, осыпь; вверх — упавшие деревья.
const BLAST_MARGIN: int = 8
const BLAST_ABOVE: int = 34
## Область — не больше стольких клеток: заливка идёт в одном кадре.
const AREA_MAX: int = 12000
## «Залить» постройкой ставит её не больше стольких раз за нажатие: рамка 100 × 100 фонарей —
## это десять тысяч построек, мир от них встанет.
const FILL_ITEMS_MAX: int = 200
## Набросок не больше стольких клеток рамка вставки рисует блоками; больше — его картинкой.
const SKETCH_ICONS_MAX: int = 900
## Ячеек быстрого ряда (клавиши 1–9).
const QUICK: int = 9
## Дальше стольких px экрана нажатие — уже перетаскивание, а не клик.
const DRAG_PX: float = 6.0
## Палец начинает рисовать через столько кадров физики: успеет лечь второй палец щипка.
const TOUCH_WAIT: int = 3
## Второй палец лёг не позже стольких кадров после первого — мазок первого не в счёт: это был
## щипок, а не рисунок (0,3 с: пальцы ребёнка редко ложатся разом).
const PINCH_UNDO: int = 18
## Постройки в ряд: ведение начинается, когда указатель ушёл от нажатия дальше — на столько
## клеток и не ближе стольких px экрана: рука дрогнула, и лишнего сундука рядом нет.
const ROW_CELLS: float = 0.75
const ROW_PX: float = 16.0
## Жест «два пальца по тачпаду» (InputEventPanGesture): пикселей экрана на единицу жеста —
## как у самого Godot (ViewPanner): карта идёт за пальцами один к одному.
const PAN_GESTURE: float = 32.0
## Рамка и «сеятель» сажают рощу просторно: растения не ближе трёх клеток друг к другу; дальше
## стольких клеток по высоте — другой ярус, он не мешает (роща на островке над лесом). Кистью и
## наброском — по правилу лап (World.seed_denial): грядку, которую игрок посадил сам, редактор
## копирует целиком.
const PLANT_TIER: int = 10
## Редактор сам записывает мастерскую, если с прошлой записи что-то нарисовано: день в нём
## стоит, и рассвета с автосохранением не бывает. Раз в столько секунд.
const AUTOSAVE_SEC: float = 120.0
const NO_CELL: Vector2i = Vector2i(-1, -1)

const C_PAINT: Color = Color(0.45, 1.0, 0.6)
const C_ERASE: Color = Color(1.0, 0.45, 0.4)
const C_SEED: Color = Color(1.0, 0.86, 0.4)
const C_HAND: Color = Color(0.55, 0.85, 1.0)
const C_NOTE: Color = Color(0.75, 1.0, 0.85)
## Блок «старт»: рамка и подпись.
const C_START: Color = Color(1.0, 0.82, 0.3)
## Рамка области, которая ждёт действия (#1524): пунктир.
const C_SELECT: Color = Color(1.0, 0.9, 0.4)
## Набросок у курсора (#1659): рамка вставки.
const C_SKETCH: Color = Color(0.6, 0.85, 1.0)
## Стрелка «куда смотрит» у построек наброска под курсором.
const C_LOOK: Color = Color(1.0, 0.86, 0.45)
const C_DENY: Color = Color(1.0, 0.75, 0.55)

## Редактор этой сцены (null — его нет: сеть, глава).
static var instance: MapEditor = null

## Редактору пора работать, когда игра — мастерская (ставит main.gd или сценарий).
var wanted: bool = false
## Редактор работает: котик спрятан, камера своя.
var active: bool = false
## «Пройтись котиком»: мастерская как раньше, с котиком; редактор ждёт.
var cat_mode: bool = false

var tool: int = Tool.BRUSH
## Размер кисти у каждого инструмента свой: стену рисуют в клетку, руду сеют широко.
var sizes: Array[int] = [1, 3, 1, 7, 1]
var density: int = 1
## Быстрый ряд: кисти ({} — ячейка пуста) и номер выбранной.
var quick: Array = []
var quick_sel: int = 0
## Схема из тетради, которую сейчас ставят под курсор ({} — нет).
var stamp: Dictionary = {}

## Клетка под указателем (NO_CELL — указатель на панели, в окне или его нет).
var hover: Vector2i = NO_CELL
## Последняя клетка, где был указатель: вокруг неё тетрадь «запоминает схему».
var focus: Vector2i = NO_CELL

var camera: Camera2D = null
## Середина экрана в мире и масштаб (zoom идёт к zoom_target).
var cam_pos: Vector2 = Vector2.ZERO
var zoom: float = ZOOM_START
var zoom_target: float = ZOOM_START

## Шов ввода: "mouse" — мировая точка указателя, "screen" — экранная (нет — считается из
## мировой), "buttons" — {кнопка мыши: нажата}, "keys" — {клавиша: нажата}.
var test_input: Dictionary = {}

## Счётчики для сценариев: мазков, клеток, которые изменила кисть, ластик и сеятель.
var strokes: int = 0
var painted: int = 0
var erased: int = 0
var seeded: int = 0
## Про ателье (кисть «с твоей ДНК» без нашивки) сказано: раз за сеанс редактора.
var _dna_told: bool = false
## Последняя строка-отказ редактора (сценарии).
var last_deny: String = ""

var _lmb_was: bool = false
var _rmb_was: bool = false
## Где был указатель в прошлом кадре (экран): палец убран — там же идёт кадр «отпустил».
var _ptr_screen: Vector2 = Vector2.ZERO
## Только что закрылось окно (сундук, тетрадь схем, рюкзак), а кнопка мыши ещё нажата: это
## нажатие — того окна, оно его и закрыло. Мир ждёт, пока кнопку отпустят.
var _held_over: bool = false
## Нажатие началось на панели редактора — до отпускания оно её, а не мира.
var _ui_press: bool = false
## Клик кисти повернул постройку — до отпускания кисть не рисует.
var _turned: bool = false
## Где кисть с постройкой нажали (экран, клетка) и куда её повели — вдоль ряда (ZERO — ещё никуда).
var _row_from: Vector2 = Vector2.ZERO
var _row_cell: Vector2i = NO_CELL
var _row_dir: Vector2i = Vector2i.ZERO
var _last: Vector2i = NO_CELL
## Идёт мазок: что было в клетках до него (для отмены).
var _stroke: Dictionary = {}
var _undo: Array = []
## Плоды убранных растений: номер растения → сколько висело. Отмена возвращает дерево с ними.
var _fruit: Dictionary = {}
var _redo: Array = []
var _area_on: bool = false
var _area_from: Vector2i = NO_CELL
var _area_to: Vector2i = NO_CELL
var _area_clear: bool = false
## Рамка области (#1524): протянул — она остаётся на карте, пока её не сняли (Esc, «✕», другой
## инструмент) или не протянули новую. Что с ней делать — плашка над ней (EditorPanel):
## «Залить» выбранным блоком, «Очистить», «✕»; клавиши Enter, Delete, Esc. Раньше рамка
## заливалась сразу, а с постройкой в палитре молча не делала ничего — «область есть, а как
## пользоваться, непонятно» (владелец, 19.12.2026). Пустой Rect2i — рамки нет.
var selection: Rect2i = Rect2i()
## Набросок у курсора ставится зеркально (F, кнопка «⇆»; #1659).
var sketch_flip: bool = false
## Сколько набросков скопировано и поставлено (проверки).
var sketches_copied: int = 0
var sketches_placed: int = 0
var _seed_t: float = 0.0
var _hand_from: Vector2 = Vector2.ZERO
var _hand_last: Vector2 = Vector2.ZERO
var _hand_pan: bool = false
## Средняя кнопка мыши: откуда нажали и тянут ли уже.
var _mmb_on: bool = false
var _mmb_from: Vector2 = Vector2.ZERO
var _mmb_pan: bool = false
## Якорь масштаба: точка экрана и точка мира под ней — пока масштаб доводится, она стоит.
var _zoom_at: Vector2 = Vector2.ZERO
var _zoom_world: Vector2 = Vector2.ZERO
## Пальцы: индекс → {pos, kind: "world" | "ui", age}.
var _fingers: Dictionary = {}
## Короткий тап, отпущенный раньше TOUCH_WAIT: столько кадров он ещё «нажат» в точке pos.
var _tap_frames: int = 0
var _tap_pos: Vector2 = Vector2.ZERO
## Щипок: расстояние между пальцами, середина и масштаб в его начале (−1 — щипка нет).
var _pinch_dist: float = -1.0
var _pinch_mid: Vector2 = Vector2.ZERO
var _pinch_zoom: float = ZOOM_START
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Клетка у ствола → номер растения (ластик): собирается на мазок.
var _trunks: Dictionary = {}
var _trunks_n: int = -1
var _told: bool = false
## Автосохранение: секунд с прошлой попытки.
var _autosave_t: float = 0.0
## Счётчик записей игры (Save.writes) в момент последней правки мира: −1 — правок не было.
## Записали игру после неё (F5, Ctrl+S, пауза, само автосохранение) — счётчик ушёл вперёд,
## и правка уже в файле.
var _edit_writes: int = -1
## Котик прошёлся по карте («пройтись котиком»): он мог копать и строить мимо редактора.
var _walked: bool = false
## На сенсорном экране указатель — палец; мышь слушаем, только когда ею и вправду двигают
## (ноутбук с сенсорным экраном): иначе рамка кисти висела бы там, где был последний тап.
var _mouse_real: bool = false


func _ready() -> void:
	instance = self
	name = "MapEditor"
	add_to_group("map_editor")
	z_index = 45   # выше рамки цели HUD (40): кисть читается на любой постройке
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_rng.seed = 20261210
	_fill_quick([])
	if not UI.run_loaded.is_connected(_on_loaded):
		UI.run_loaded.connect(_on_loaded)


func _exit_tree() -> void:
	if active:
		active = false
		Game.editing = false
		World.fluid_pushed = Callable()
		UI.show_editor(null)
	if instance == self:
		instance = null


func _player() -> Player:
	var p = Game.player
	return p as Player if p != null and is_instance_valid(p) else null


func _panel() -> EditorPanel:
	return UI.editor


# ------------------------------------------------------------------ ВХОД И ВЫХОД

## Открыть редактор (если игра — мастерская): «пройтись котиком» кончается.
func open() -> void:
	wanted = true
	cat_mode = false
	_sync()


## Редактор ждёт: игра — мастерская, а по карте ходит котик («пройтись котиком»). Тогда на
## экране котика есть кнопка «редактор» (HUD, TouchControls) и работает клавиша C.
static func waiting() -> bool:
	return instance != null and is_instance_valid(instance) and instance.cat_mode and Game.creative


## Закрыть редактор и больше не открывать (сценарии: мастерская дальше — прежняя, с котиком).
func close() -> void:
	wanted = false
	cat_mode = false
	_sync()


## «Пройтись котиком» и обратно. Котик встаёт там, куда смотрит камера.
func set_cat(on: bool) -> void:
	if not Game.creative or on == cat_mode:
		return
	cat_mode = on
	if on and active:
		_walked = true
		_leave(stand_near(cam_pos))
		Game.notify(tr("Котик на карте: проверь лапками. В редактор — %s.") % (
				tr("кнопка «редактор»") if UI.touch_on else tr("клавиша C")), C_NOTE)
		Game.notify(Creative.intro(UI.touch_on)[2], C_NOTE)   # как взлететь
	_sync()


func _sync() -> void:
	if not Game.creative:
		cat_mode = false
	var p: Player = _player()
	var on: bool = wanted and Game.creative and not cat_mode and p != null and not p.dead \
			and not Net.is_online() and Game.state == Game.State.PLAYING
	if on and not active:
		_enter()
	elif not on and active:
		_leave()


func _enter() -> void:
	var p: Player = _player()
	var from: Vector2 = p.global_position
	active = true
	Game.editing = true
	p.set_editing(true)
	if camera == null:
		camera = Camera2D.new()
		camera.name = "EditorCamera"
		add_child(camera)
	World.fluid_pushed = _note_pushed
	_restore(from)
	camera.make_current()
	_apply_camera()
	_reset_input()
	_held_over = true   # кнопка мыши, нажатая до редактора, — не его
	_autosave_t = 0.0
	if _walked:
		_walked = false
		_mark_edit()
	UI.show_editor(self)
	if not _told:
		_told = true
		for line in Creative.editor_intro(UI.touch_on):
			Game.notify(line, C_NOTE)
		Game.notify(Creative.world_line(), C_NOTE)


## Выйти из редактора: котик встаёт в точку at (INF — где стоял до редактора).
func _leave(at: Vector2 = Vector2.INF) -> void:
	_finish_stroke()
	World.fluid_pushed = Callable()
	stamp = {}
	_area_on = false
	selection = Rect2i()
	_reset_input()
	_store()
	active = false
	Game.editing = false
	var p: Player = _player()
	if p != null:
		p.set_editing(false, at)
	UI.show_editor(null)
	queue_redraw()


func _reset_input() -> void:
	_lmb_was = false
	_rmb_was = false
	_ui_press = false
	_held_over = false
	_turned = false
	_last = NO_CELL
	_mmb_on = false
	_fingers.clear()
	_tap_frames = 0
	_pinch_dist = -1.0
	hover = NO_CELL


## Загрузили сохранение, пока редактор открыт (F9): вид и быстрый ряд — из файла.
func _on_loaded() -> void:
	_edit_writes = -1   # мир — из файла: несохранённых правок нет
	_walked = false
	_autosave_t = 0.0
	if active:
		_undo.clear()
		_fruit.clear()
		_redo.clear()
		_restore(cam_pos)
		_apply_camera()


## Место, где котику стоять у точки pos: свободная клетка с полом под ней, ближе всего.
func stand_near(pos: Vector2) -> Vector2:
	var c0: Vector2i = World.world_to_cell(pos)
	var best: Vector2i = NO_CELL
	var best_d: int = 1 << 30
	var loose: Vector2i = NO_CELL
	for r in range(0, 14):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c: Vector2i = c0 + Vector2i(dx, dy)
				if not Game._stand_free(c):
					continue
				if loose == NO_CELL:
					loose = c
				if not World.is_hero_solid_cell(c + Vector2i(0, 1)):
					continue
				var d: int = absi(dx) + absi(dy) * 2
				if d < best_d:
					best_d = d
					best = c
		if best != NO_CELL:
			break
	if best != NO_CELL:
		return Game._stand_pos(best)
	return Game._stand_pos(loose) if loose != NO_CELL else pos


## «Играть»: обычная игра на этой карте. Мастерская записана и остаётся как была.
## here — котик начинает там, куда смотрит камера, иначе — в лагере.
## Возвращает название сохранения игры ("" — не вышло).
func play(here: bool = false) -> String:
	if not active:
		return ""
	_leave(stand_near(cam_pos if here else World.spawn_point))
	var title: String = Creative.play_map(_player(), get_tree().current_scene)
	if title == "":
		Game.notify(tr("Играть не вышло: %s.") % Save.last_error, C_DENY)
		_sync()
		return ""
	if UI.hud != null:
		UI.hud.clear_notes()
	for line in Creative.play_intro(UI.touch_on):
		Game.notify(line, C_NOTE)
	return title


## Мир изменили (мазок, отмена, поворот, окно постройки): автосохранению есть что писать.
func _mark_edit() -> void:
	_edit_writes = Save.writes


## В мастерской есть правки, которых нет в файле: после последней игру не записывали.
func unsaved() -> bool:
	return _edit_writes == Save.writes


## Записать мастерскую, если в ней есть правки, которых нет в файле (сам редактор зовёт раз
## в AUTOSAVE_SEC). Игрок записал сам (F5, Ctrl+S, пауза) — второй раз писать незачем.
## true — запись легла.
func autosave() -> bool:
	_autosave_t = 0.0
	if not active or not unsaved() or Save.save_blocker() != "" or UI.hardcore():
		return false
	if not Save.save_game(Save.slot):
		return false
	Game.notify(UI.DAWN_SAVED, UI.DAWN_SAVED_COLOR)
	return true


# ------------------------------------------------------------------ СОСТОЯНИЕ В СОХРАНЕНИИ

## Что редактор кладёт в сохранение мастерской (Game.editor_state).
func state() -> Dictionary:
	var q: Array = []
	for b in quick:
		q.append(EditorPalette.to_pair(b))
	return {"x": cam_pos.x, "y": cam_pos.y, "zoom": zoom_target, "quick": q, "sel": quick_sel,
			"tool": tool, "sizes": sizes.duplicate(), "density": density}


func _store() -> void:
	Game.editor_state = state()


## Вид редактора из сохранения; его там нет — камера встаёт туда, где стоял котик.
func _restore(from: Vector2) -> void:
	var d: Dictionary = Game.editor_state
	if d.is_empty():
		cam_pos = from
		zoom = ZOOM_START
		zoom_target = zoom
		# Мастерская впервые открыта редактором: день стоит — рисовать в темноте незачем.
		# Ночь включают кнопкой времени.
		if Game.clock_mode == Creative.CLOCK_RUN:
			Game.set_clock(Creative.CLOCK_DAY)
		_store()
		return
	cam_pos = Vector2(float(d.get("x", from.x)), float(d.get("y", from.y)))
	zoom_target = clampf(float(d.get("zoom", ZOOM_START)), ZOOM_MIN, ZOOM_MAX)
	zoom = zoom_target
	_fill_quick(d.get("quick", []))
	quick_sel = clampi(int(d.get("sel", 0)), 0, QUICK - 1)
	tool = clampi(int(d.get("tool", Tool.BRUSH)), 0, TOOL_NAMES.size() - 1)
	density = clampi(int(d.get("density", 1)), 0, DENSITIES.size() - 1)
	var sz = d.get("sizes", [])
	if sz is Array and (sz as Array).size() == sizes.size():
		for i in sizes.size():
			sizes[i] = _snap_size(int(sz[i]))


func _fill_quick(pairs) -> void:
	quick = []
	var src: Array = pairs if pairs is Array and not (pairs as Array).is_empty() else EditorPalette.QUICK_START
	for i in QUICK:
		quick.append(EditorPalette.from_pair(src[i]) if i < src.size() else {})


static func _snap_size(n: int) -> int:
	var best: int = SIZES[0]
	for s in SIZES:
		if absi(s - n) < absi(best - n):
			best = s
	return best


# ------------------------------------------------------------------ КИСТЬ И ИНСТРУМЕНТ

## Кисть сейчас: выбранная ячейка быстрого ряда ({} — пусто).
func brush() -> Dictionary:
	return quick[quick_sel] if quick_sel >= 0 and quick_sel < quick.size() else {}


## Взять кисть: она уже есть в быстром ряду — выбирается, иначе ложится в выбранную ячейку.
func pick(b: Dictionary) -> void:
	if not EditorPalette.valid(b):
		return
	stamp = {}
	if EditorPalette.is_sketch(b) and not EditorPalette.same(b, brush()):
		sketch_flip = false   # другой набросок встаёт как нарисован
	for i in quick.size():
		if EditorPalette.same(quick[i], b):
			quick_sel = i
			_after_pick()
			return
	quick[quick_sel] = b.duplicate()
	_after_pick()


func _after_pick() -> void:
	# Ластиком и рукой не рисуют: взял блок — значит, рисовать. Сеятель и область остаются:
	# сменил блок — «Залить» рамку им ещё раз. Набросок ставит только кисть (#1659).
	if tool == Tool.ERASER or tool == Tool.HAND or (EditorPalette.is_sketch(brush()) and tool != Tool.BRUSH):
		tool = Tool.BRUSH
		selection = Rect2i()
		_area_on = false
	if EditorPalette.is_sketch(brush()):
		var title: String = String(Sketches.find(int(brush()["id"])).get("title", ""))
		if UI.touch_on:
			Game.notify(Tr.pack("Набросок «%s»: веди пальцем по карте, отпусти — встанет. «⇆» — зеркально.", [title]), C_NOTE)
		else:
			Game.notify(Tr.pack("Набросок «%s» — у курсора: клик — поставить, F — зеркально.", [title]), C_NOTE)


func select_quick(i: int) -> void:
	if i < 0 or i >= QUICK:
		return
	quick_sel = i
	stamp = {}
	if EditorPalette.is_sketch(brush()) and not EditorPalette.valid(brush()):
		quick[i] = {}   # набросок убрали из альбома — ячейка пустая
	if not brush().is_empty() and (tool == Tool.ERASER or tool == Tool.HAND):
		tool = Tool.BRUSH
	if EditorPalette.is_sketch(brush()) and tool != Tool.BRUSH:
		tool = Tool.BRUSH
		selection = Rect2i()
		_area_on = false


func set_tool(t: int) -> void:
	t = clampi(t, 0, TOOL_NAMES.size() - 1)
	var had_stamp: bool = not stamp.is_empty()
	stamp = {}
	_area_on = false
	if t != Tool.AREA:
		selection = Rect2i()   # другой инструмент — рамка снята
	if t == tool:
		# Сеятель выбран и нажат ещё раз — следующая густота: отдельной кнопки ей не нужно.
		if t == Tool.SEED and not had_stamp:
			step_density()
		return
	_finish_stroke()
	tool = t
	var about: String = tr((TOOL_ABOUT_TOUCH if UI.touch_on else TOOL_ABOUT)[t])
	if t == Tool.SEED:
		about += tr(" Сейчас — %s; нажми «сеятель» ещё раз — следующая густота.") % tr(DENSITY_NAMES[density])
	Game.notify(about, C_NOTE)


func size() -> int:
	return sizes[tool]


## Сменить размер кисти на step ступеней (по SIZES).
func step_size(step: int) -> void:
	var i: int = clampi(SIZES.find(sizes[tool]) + step, 0, SIZES.size() - 1)
	sizes[tool] = SIZES[i]


func step_density() -> void:
	density = (density + 1) % DENSITIES.size()
	Game.notify(tr("Сеятель сеет %s.") % tr(DENSITY_NAMES[density]), C_NOTE)


## Пипетка: взять кистью то, что стоит в клетке.
func pipette(c: Vector2i) -> bool:
	# Блок «старт» — верхний слой клетки: пипетка берёт его первым.
	if c == World.start_cell:
		pick(EditorPalette.start())
		return true
	var m = World.machines.get(c)
	if m != null and is_instance_valid(m):
		var id: int = MachineBase.machine_item_id(String(m.kind))
		if id == IDs.I.NONE or not EditorPalette.placeable(id):
			_deny(tr("Такую постройку ставит только мир — в палитре её нет."))
			return false
		pick(EditorPalette.item(id))
		return true
	var tid: int = World.get_tile_v(c)
	if tid == IDs.T.AIR or not World.in_bounds(c.x, c.y):
		if World.sheath_at(c) != World.SHEATH_NONE:
			pick(EditorPalette.item(World.sheath_item(World.sheath_at(c))))   # обшивка, стенка или дупло
			return true
		return false
	# Открытая дверь и горка — тот же блок, что закрытая и снег: в палитре он один.
	if tid == IDs.T.DOOR_OPEN:
		tid = IDs.T.DOOR
	elif tid == IDs.T.LIGHT_DOOR_OPEN:
		tid = IDs.T.LIGHT_DOOR
	elif tid == IDs.T.AIRLOCK_OPEN:
		tid = IDs.T.AIRLOCK
	pick(EditorPalette.tile(tid))
	return true


## Поставить схему из тетради под курсор: следующий клик ставит её левым нижним углом в клетку.
func arm_stamp(s: Dictionary) -> void:
	if not active or (s.get("cells", []) as Array).is_empty():
		return
	_finish_stroke()
	stamp = s
	var title: String = GhostPlan.title_shown(String(s.get("title", GhostPlan.UNTITLED)))
	if UI.touch_on:
		Game.notify(tr("Схема «%s»: веди пальцем по карте, отпусти — встанет. Убрать — кнопка «кисть».") % title, C_NOTE)
	else:
		Game.notify(tr("Схема «%s» — у курсора: клик — поставить, Esc — убрать.") % title, C_NOTE)


func _deny(text: String) -> void:
	if text == last_deny and _stroke.get("denied", "") == text:
		return   # одна причина на мазок: кисть 9 × 9 не пишет её восемьдесят раз
	last_deny = text
	if not _stroke.is_empty():
		_stroke["denied"] = text
	Game.notify(text, C_DENY)


# ------------------------------------------------------------------ КАМЕРА

func view_size() -> Vector2:
	return get_viewport_rect().size


func screen_to_world(s: Vector2) -> Vector2:
	return cam_pos + (s - view_size() * 0.5) / zoom


func world_to_screen(w: Vector2) -> Vector2:
	return (w - cam_pos) * zoom + view_size() * 0.5


## Прямоугольник мира, который сейчас на экране.
func view_rect() -> Rect2:
	var half: Vector2 = view_size() * 0.5 / zoom
	return Rect2(cam_pos - half, half * 2.0)


## Перевести камеру в точку мира.
func jump_to(w: Vector2) -> void:
	cam_pos = w
	_apply_camera()
	# Масштаб ещё доводится после колеса — его якорь теперь здесь, а не на прежнем месте.
	_zoom_at = view_size() * 0.5
	_zoom_world = cam_pos


## Сменить масштаб на steps шагов (больше нуля — ближе); at — точка экрана, которая
## остаётся на месте (курсор). Без неё — середина экрана.
func zoom_by(steps: float, at: Vector2 = Vector2.INF) -> void:
	if not at.is_finite():
		at = view_size() * 0.5
	_zoom_at = at
	_zoom_world = screen_to_world(at)
	zoom_target = clampf(zoom_target * pow(ZOOM_STEP, steps), ZOOM_MIN, ZOOM_MAX)


func _apply_camera() -> void:
	var ww: float = float(World.W * World.TILE)
	var wh: float = float(World.H * World.TILE)
	cam_pos = Vector2(clampf(cam_pos.x, 0.0, ww), clampf(cam_pos.y, 0.0, wh))
	if camera != null:
		camera.position = cam_pos
		camera.zoom = Vector2(zoom, zoom)


func _process(delta: float) -> void:
	_sync()
	if not active:
		return
	if zoom != zoom_target:
		zoom = zoom_target + (zoom - zoom_target) * exp(-ZOOM_SMOOTH * delta)
		if absf(zoom - zoom_target) < 0.002:
			zoom = zoom_target
		# Точка под курсором стоит на месте, пока масштаб доводится.
		cam_pos = _zoom_world - (_zoom_at - view_size() * 0.5) / zoom
	if not UI.blocking():
		var dir: Vector2 = Vector2(
				(1.0 if _key(KEY_D) or _key(KEY_RIGHT) else 0.0) - (1.0 if _key(KEY_A) or _key(KEY_LEFT) else 0.0),
				(1.0 if _key(KEY_S) or _key(KEY_DOWN) else 0.0) - (1.0 if _key(KEY_W) or _key(KEY_UP) else 0.0))
		if dir != Vector2.ZERO and not _key(KEY_CTRL):
			cam_pos += dir.normalized() * PAN_SPEED * (PAN_FAST if _key(KEY_SHIFT) else 1.0) / zoom * delta
			zoom_target = zoom   # поехали с клавиш — масштаб больше не тянет камеру к якорю
	_apply_camera()
	queue_redraw()


func _key(code: int) -> bool:
	if test_input.has("keys"):
		return bool((test_input["keys"] as Dictionary).get(code, false))
	if not test_input.is_empty():
		return false
	return Input.is_key_pressed(code)


# ------------------------------------------------------------------ ВВОД: СОБЫТИЯ

func _input(event: InputEvent) -> void:
	if UI.blocking() or get_tree().paused:
		return
	if not active:
		# «Пройтись котиком»: клавиша C возвращает в редактор.
		if waiting() and event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo \
				and (event as InputEventKey).keycode == KEY_C and not UI.typing():
			set_cat(false)
			get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		_mouse_real = false
		_touch(event as InputEventScreenTouch)
	elif event is InputEventScreenDrag:
		_drag(event as InputEventScreenDrag)
	elif event is InputEventMouseButton:
		if event.device != InputEvent.DEVICE_ID_EMULATION:
			_mouse_real = true
		if _mouse_button(event as InputEventMouseButton):
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if mm.device != InputEvent.DEVICE_ID_EMULATION:
			_mouse_real = true
		if _mmb_on and _fingers.is_empty():
			if not _mmb_pan and mm.position.distance_to(_mmb_from) > DRAG_PX:
				_mmb_pan = true
			if _mmb_pan:
				cam_pos -= mm.relative / zoom
				zoom_target = zoom
	elif event is InputEventMagnifyGesture:
		zoom_by(log((event as InputEventMagnifyGesture).factor) / log(ZOOM_STEP), (event as InputEventMagnifyGesture).position)
		get_viewport().set_input_as_handled()
	elif event is InputEventPanGesture:
		# Два пальца по тачпаду: карта идёт за ними.
		cam_pos += (event as InputEventPanGesture).delta * PAN_GESTURE / zoom
		zoom_target = zoom
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if key(event as InputEventKey):
			get_viewport().set_input_as_handled()


## Колесо и средняя кнопка мыши. true — событие наше.
func _mouse_button(mb: InputEventMouseButton) -> bool:
	var on_panel: bool = _panel() != null and _panel().covers(mb.position)
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if not mb.pressed:
				return false
			var f: float = mb.factor if mb.factor > 0.0 else 1.0
			if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				f = -f
			if on_panel:
				# Над палитрой колесо листает её, над быстрым рядом — выбирает ячейку.
				return _panel().wheel_at(mb.position, f)
			if mb.ctrl_pressed:
				step_size(1 if f > 0.0 else -1)   # Ctrl и колесо — размер кисти
			else:
				zoom_by(f, mb.position)
			return true
		MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				if on_panel:
					return false
				_mmb_on = true
				_mmb_from = mb.position
				_mmb_pan = false
			elif _mmb_on:
				_mmb_on = false
				if not _mmb_pan:
					pipette(World.world_to_cell(screen_to_world(mb.position)))
			return true
	return false


## Клавиша редактора. true — её взял редактор (остальные идут игре: рюкзак, тетрадь, пауза).
func key(k: InputEventKey) -> bool:
	var code: int = k.keycode
	if code == KEY_ESCAPE:
		if not stamp.is_empty() or _area_on or selection.has_area():
			stamp = {}
			_area_on = false
			selection = Rect2i()
			return true
		return false
	# Рамка области ждёт действия (#1524): Enter — залить, Delete или Backspace — очистить.
	if tool == Tool.AREA and selection.has_area() and not (k.ctrl_pressed or k.meta_pressed):
		if code == KEY_ENTER or code == KEY_KP_ENTER:
			area_fill()
			return true
		if code == KEY_DELETE or code == KEY_BACKSPACE:
			area_clear()
			return true
	if k.ctrl_pressed or k.meta_pressed:
		if code == KEY_Z:
			if k.shift_pressed:
				redo()
			else:
				undo()
			return true
		if code == KEY_Y:
			redo()
			return true
		if code == KEY_S:
			UI.quick_save()   # как F5: привычка любого редактора
			return true
		# Наброски (#1659): Ctrl+C — рамку в альбом, Ctrl+V — последний набросок к курсору.
		if code == KEY_C:
			area_copy()
			return true
		if code == KEY_V:
			pick_last_sketch()
			return true
		return false
	for i in TOOL_KEYS.size():
		if code == TOOL_KEYS[i]:
			set_tool(i)
			return true
	if code >= KEY_1 and code <= KEY_9:
		select_quick(code - KEY_1)
		return true
	match code:
		KEY_BRACKETLEFT:
			step_size(-1)
		KEY_BRACKETRIGHT:
			step_size(1)
		KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
			zoom_by(1.0)   # + и − — масштаб, как у героя (ViewZoom)
		KEY_MINUS, KEY_KP_SUBTRACT:
			zoom_by(-1.0)
		KEY_Q:
			if hover != NO_CELL:
				pipette(hover)
		KEY_R:
			if hover != NO_CELL:
				turn(hover)
		KEY_E:
			if hover != NO_CELL:
				use(hover)
		KEY_C:
			set_cat(true)
		KEY_F:
			if not EditorPalette.is_sketch(brush()):
				return false
			flip_sketch()
		_:
			return false
	return true


func _touch(st: InputEventScreenTouch) -> void:
	if st.pressed:
		var on_panel: bool = _panel() != null and _panel().covers(st.position)
		_fingers[st.index] = {"pos": st.position, "kind": "ui" if on_panel else "world", "age": 0}
		if on_panel:
			_panel().press_at(st.position)   # палец на панели — её нажатие
		elif _world_fingers().size() >= 2:
			_pinch_begin()
		return
	if not _fingers.has(st.index):
		return
	var f: Dictionary = _fingers[st.index]
	_fingers.erase(st.index)
	if String(f["kind"]) == "ui":
		_panel().release()
		return
	if String(f["kind"]) != "world":
		return
	if _pinch_dist >= 0.0:
		# Щипок кончился: оставшийся палец не рисует до отпускания.
		_pinch_dist = -1.0
		for i in _fingers:
			if String(_fingers[i]["kind"]) == "world":
				_fingers[i]["kind"] = "idle"
	elif int(f["age"]) < TOUCH_WAIT:
		_tap_frames = 2   # короткий тап: палец уже ушёл, а нажатие ещё отработает
		_tap_pos = f["pos"]


func _drag(sd: InputEventScreenDrag) -> void:
	if not _fingers.has(sd.index):
		return
	_fingers[sd.index]["pos"] = sd.position
	if String(_fingers[sd.index]["kind"]) == "ui":
		_panel().drag_at(sd.position)   # палец листает палитру и ведёт камеру по карте мира
	elif _pinch_dist >= 0.0:
		_pinch_update()


func _world_fingers() -> Array:
	var out: Array = []
	for i in _fingers:
		if String(_fingers[i]["kind"]) == "world":
			out.append(i)
	return out


func _pinch_begin() -> void:
	var w: Array = _world_fingers()
	var a: Vector2 = _fingers[w[0]]["pos"]
	var b: Vector2 = _fingers[w[1]]["pos"]
	_pinch_dist = maxf(8.0, a.distance_to(b))
	_pinch_mid = (a + b) * 0.5
	_pinch_zoom = zoom
	zoom_target = zoom
	# Второй палец лёг — это щипок. Мазок первого пальца, если успел начаться, кончается; а
	# если первый палец лёг только что — мазка и не было: мир возвращается, как был.
	var first: int = maxi(int(_fingers[w[0]]["age"]), int(_fingers[w[1]]["age"]))
	if first <= PINCH_UNDO:
		_cancel_stroke()
	else:
		_finish_stroke()
	_area_on = false


## Два пальца: середина двигает карту, расстояние между ними — масштаб.
func _pinch_update() -> void:
	var w: Array = _world_fingers()
	if w.size() < 2:
		return
	var a: Vector2 = _fingers[w[0]]["pos"]
	var b: Vector2 = _fingers[w[1]]["pos"]
	var mid: Vector2 = (a + b) * 0.5
	var under: Vector2 = screen_to_world(_pinch_mid)
	zoom = clampf(_pinch_zoom * maxf(8.0, a.distance_to(b)) / _pinch_dist, ZOOM_MIN, ZOOM_MAX)
	zoom_target = zoom
	cam_pos = under - (mid - view_size() * 0.5) / zoom
	_pinch_mid = mid


# ------------------------------------------------------------------ ВВОД: УКАЗАТЕЛЬ

## Указатель этого кадра: {ok, screen, world, lmb, rmb}. ok = false — указателя над миром нет.
## finger = true — это палец (или его тап и кадр «отпустил»), а не мышь.
func pointer() -> Dictionary:
	if not test_input.is_empty():
		var w: Vector2 = test_input.get("mouse", Vector2.ZERO)
		var btn: Dictionary = test_input.get("buttons", {})
		return {"ok": test_input.has("mouse"), "screen": test_input.get("screen", world_to_screen(w)), "world": w,
				"lmb": bool(btn.get(MOUSE_BUTTON_LEFT, false)), "rmb": bool(btn.get(MOUSE_BUTTON_RIGHT, false))}
	if not _fingers.is_empty():
		var w: Array = _world_fingers()
		if _pinch_dist >= 0.0 or w.size() != 1:
			return {"ok": false}
		var f: Dictionary = _fingers[w[0]]
		var s: Vector2 = f["pos"]
		return {"ok": true, "screen": s, "world": screen_to_world(s), "lmb": int(f["age"]) >= TOUCH_WAIT, "rmb": false,
				"finger": true}
	if _tap_frames > 0:
		return {"ok": true, "screen": _tap_pos, "world": screen_to_world(_tap_pos), "lmb": true, "rmb": false, "finger": true}
	if UI.touch_on and not _mouse_real:
		if _lmb_was:
			# Палец только что убран: один кадр «отпустил» в той же точке — рамка области
			# заливается, рука настраивает постройку, схема встаёт.
			return {"ok": true, "screen": _ptr_screen, "world": screen_to_world(_ptr_screen), "lmb": false, "rmb": false,
					"finger": true}
		return {"ok": false}   # пальцы убраны: указателя нет, пока не тронут экран или мышь
	var m: Vector2 = get_viewport().get_mouse_position()
	return {"ok": true, "screen": m, "world": screen_to_world(m),
			"lmb": UI.mouse_down(MOUSE_BUTTON_LEFT), "rmb": UI.mouse_down(MOUSE_BUTTON_RIGHT)}


func _physics_process(delta: float) -> void:
	if not active:
		return
	var p: Player = _player()
	if p == null:
		return
	for i in _fingers:
		_fingers[i]["age"] = int(_fingers[i]["age"]) + 1
	var blocked: bool = UI.blocking()
	_autosave_t += delta
	if _autosave_t >= AUTOSAVE_SEC and _stroke.is_empty() and not blocked:
		autosave()
	# Котик висит над миром, пока не открыто окно постройки (оно закрывается, если он отошёл).
	if not blocked:
		p.global_position = Vector2(cam_pos.x, Player.GHOST_Y)
	var ptr: Dictionary = pointer()
	if _tap_frames > 0:
		_tap_frames -= 1
	if blocked or not bool(ptr["ok"]):
		_finish_stroke()
		_area_on = false
		_lmb_was = false
		_rmb_was = false
		_ui_press = false
		_held_over = blocked
		hover = NO_CELL
		return
	var lmb: bool = bool(ptr["lmb"])
	var rmb: bool = bool(ptr["rmb"])
	if _held_over:
		if lmb or rmb:
			lmb = false
			rmb = false
		else:
			_held_over = false
	var fresh_l: bool = lmb and not _lmb_was
	var fresh_r: bool = rmb and not _rmb_was
	var up_l: bool = _lmb_was and not lmb
	_lmb_was = lmb
	_rmb_was = rmb
	var screen: Vector2 = ptr["screen"]
	_ptr_screen = screen
	var over_panel: bool = _panel() != null and _panel().covers(screen)
	if fresh_l or fresh_r:
		_ui_press = over_panel
		if _ui_press and fresh_l:
			_panel().press_at(screen)
	elif _ui_press and lmb:
		_panel().drag_at(screen)
	if _ui_press or (over_panel and _stroke.is_empty() and not _area_on):
		hover = NO_CELL
		if not lmb and not rmb:
			if _ui_press:
				_panel().release()
			_ui_press = false
		return
	var cell: Vector2i = World.world_to_cell(ptr["world"])
	hover = cell
	focus = cell
	if not stamp.is_empty():
		# Мышь ставит схему нажатием. Палец её ведёт и ставит, когда отпущен: рамки видно
		# из-под пальца, а щипок двумя пальцами ничего не ставит.
		var put: bool = up_l if bool(ptr.get("finger", false)) else fresh_l
		if put:
			place_stamp(cell)
		elif fresh_r:
			stamp = {}
		return
	if tool == Tool.BRUSH and EditorPalette.is_sketch(brush()):
		# Набросок (#1659) — как схема: мышь ставит его нажатием, палец ведёт и ставит, когда
		# отпущен (рамку видно из-под пальца, щипок ничего не ставит). Правая кнопка стирает, как
		# у любой кисти.
		var put: bool = up_l if bool(ptr.get("finger", false)) else fresh_l
		if put:
			place_sketch(cell)
		elif rmb:
			_stroke_to(cell, true, fresh_r)
		if not lmb and not rmb:
			_finish_stroke()
		return
	match tool:
		Tool.BRUSH:
			if not lmb:
				_turned = false
			# Клик по постройке: поворотную — повернуть, сундук — открыть, рычаг — щёлкнуть (#1526). Кисть
			# «Котик-работник» идёт своей дорогой: её клик — посадить работника, а не повернуть место.
			if fresh_l and not EditorPalette.is_worker(brush()) and (turn(cell) or _brush_use(cell)):
				_turned = true
			elif lmb and not _turned:
				if fresh_l:
					_row_from = screen
					_row_cell = cell
					_row_dir = Vector2i.ZERO
				elif EditorPalette.is_machine(brush()):
					cell = _row_to(cell, screen)
					hover = cell
				_stroke_to(cell, false, fresh_l)
			elif rmb:
				_stroke_to(cell, true, fresh_r)
		Tool.ERASER:
			if lmb or rmb:
				_stroke_to(cell, true, fresh_l or fresh_r)
		Tool.AREA:
			if fresh_l or fresh_r:
				_area_on = true
				_area_from = cell
				_area_clear = fresh_r and not fresh_l
			if _area_on:
				_area_to = cell
				if not lmb and not rmb:
					_area_on = false
					selection = area_rect(_area_from, _area_to)
					# Правой кнопкой мыши — как раньше: рамка и сразу очистка.
					if _area_clear:
						area_clear()
		Tool.SEED:
			_seed_t -= delta
			if (lmb or rmb) and (fresh_l or fresh_r or _seed_t <= 0.0):
				_seed_t = SEED_GAP
				sow(cell, rmb and not lmb)
		Tool.HAND:
			if fresh_l:
				_hand_from = screen
				_hand_last = screen
				_hand_pan = false
			if lmb:
				if not _hand_pan and screen.distance_to(_hand_from) > DRAG_PX:
					_hand_pan = true
				if _hand_pan:
					cam_pos -= (screen - _hand_last) / zoom
					zoom_target = zoom
				_hand_last = screen
			elif up_l and not _hand_pan:
				use(World.world_to_cell(screen_to_world(_hand_from)))
			if fresh_r:
				turn(cell)
	if not lmb and not rmb:
		_finish_stroke()


# ------------------------------------------------------------------ МАЗОК

## Клетки квадрата со стороной n вокруг клетки c.
static func square(c: Vector2i, n: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var h: int = n / 2
	for dy in range(-h, n - h):
		for dx in range(-h, n - h):
			out.append(c + Vector2i(dx, dy))
	return out


## Клетки отрезка от a до b (включая обе): мазок не рвётся, когда курсор летит быстро.
static func line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var n: int = maxi(absi(b.x - a.x), absi(b.y - a.y))
	if n == 0:
		out.append(a)
		return out
	for i in range(n + 1):
		var t: float = float(i) / float(n)
		out.append(Vector2i(roundi(lerpf(float(a.x), float(b.x), t)), roundi(lerpf(float(a.y), float(b.y), t))))
	return out


func _begin_stroke() -> void:
	if not _stroke.is_empty():
		return
	# start — [был, стал] блок «старт»; terms — терминалы, что ушли из списка мира; camp — клетка
	# сундука лагеря, если его стёрли ([] — не трогали); cable0 — канаты и гондолы до мазка
	# (_seal_cable оставит их в мазке, только если канатка изменилась).
	_stroke = {"tiles": {}, "sheath": {}, "m_add": [], "m_del": [], "p_add": [], "p_del": [], "seen": {}, "denied": "",
			"start": [], "terms": [], "camp": [], "cable0": World.cableway.layout() if World.cableway != null else {}}
	last_deny = ""


## Кисть или ластик дошли до клетки cell: от прошлой клетки мазка до неё — без пропусков.
func _stroke_to(cell: Vector2i, erase: bool, fresh: bool) -> void:
	_begin_stroke()
	var cells: Array[Vector2i] = [cell]
	if not fresh and _last != NO_CELL:
		if cell == _last:
			return
		cells = line(_last, cell)
		cells.remove_at(0)
	_last = cell
	for c in cells:
		if erase:
			for cc in square(c, size()):
				erase_cell(cc)
		else:
			paint_at(c, fresh and c == cell)


## Постройку ведут, а не щёлкают: клетка ряда для указателя в клетке cell. Пока он не ушёл от
## нажатия дальше, чем дрожит рука, — клетка нажатия; потом ряд идёт ровно, вбок или вверх-вниз —
## куда повели сначала: постройка держится и в воздухе, и кривая рука ставила бы их лесенкой.
func _row_to(cell: Vector2i, screen: Vector2) -> Vector2i:
	var way: Vector2 = screen - _row_from
	if _row_dir == Vector2i.ZERO:
		if way.length() < maxf(ROW_PX, float(World.TILE) * zoom * ROW_CELLS):
			return _row_cell
		_row_dir = Vector2i(1, 0) if absf(way.x) >= absf(way.y) else Vector2i(0, 1)
	return Vector2i(cell.x, _row_cell.y) if _row_dir.x != 0 else Vector2i(_row_cell.x, cell.y)


## Мазок кончился: что изменилось — в отмену.
func _finish_stroke() -> void:
	_last = NO_CELL
	if _stroke.is_empty():
		return
	var s: Dictionary = _stroke
	_stroke = {}
	_seal_cable(s)
	if not _changed(s):
		return
	_seal(s)
	_push_step(s)
	strokes += 1
	_mark_edit()


## Шаг s — в отмену: самые старые уходят, повторять больше нечего.
func _push_step(s: Dictionary) -> void:
	_undo.append(s)
	while _undo.size() > UNDO_MAX:
		_undo.remove_at(0)
	_redo.clear()


## Мазок не в счёт (второй палец лёг сразу за первым — это был щипок): мир — как до него.
## В отмену он не идёт.
func _cancel_stroke() -> void:
	_last = NO_CELL
	if _stroke.is_empty():
		return
	var s: Dictionary = _stroke
	_stroke = {}
	_seal_cable(s)
	if not _changed(s):
		return
	_seal(s)
	_apply(s, true)


func _changed(s: Dictionary) -> bool:
	return not (s["tiles"] as Dictionary).is_empty() or not (s["sheath"] as Dictionary).is_empty() \
			or not (s["m_add"] as Array).is_empty() or not (s["m_del"] as Array).is_empty() \
			or not (s["p_add"] as Array).is_empty() or not (s["p_del"] as Array).is_empty() \
			or not (s.get("start", []) as Array).is_empty() or not (s.get("terms", []) as Array).is_empty() \
			or not (s.get("camp", []) as Array).is_empty() or s.has("cable")


## Канатка за мазок: натянули или сняли канат, повесили или сняли гондолу (опору стёрли — её канаты
## и гондола ушли с ней) — мазок помнит канаты и гондолы до и после, отмена и повтор кладут их
## обратно целиком. Не менялась — мазок о ней не помнит.
func _seal_cable(s: Dictionary) -> void:
	var before: Dictionary = s.get("cable0", {})
	s.erase("cable0")
	var cw: Cableway = World.cableway
	if cw == null or s.has("cable"):
		return
	var after: Dictionary = cw.layout()
	if Cableway.layout_sig(before) != Cableway.layout_sig(after):
		s["cable"] = [before, after]


## Дописать к мазку, чем всё кончилось: новые блоки и состояние поставленных построек.
func _seal(s: Dictionary) -> void:
	var tiles: Dictionary = s["tiles"]
	for idx in tiles:
		var c: Vector2i = Vector2i(int(idx) % World.W, int(idx) / World.W)
		(tiles[idx] as Array).append(World.get_tile(c.x, c.y))
		(tiles[idx] as Array).append(_level(c))
	var sh: Dictionary = s["sheath"]
	for idx in sh:
		sh[idx] = [int(sh[idx]), World.sheath_at(Vector2i(int(idx) % World.W, int(idx) / World.W))]
	var states: Array = []
	for c in s["m_add"]:
		var m = World.machines.get(c)
		if m != null and is_instance_valid(m) and m.has_method("save_state"):
			states.append(m.save_state())
	s["m_add"] = states
	if not (s["start"] as Array).is_empty():
		(s["start"] as Array).append(World.start_cell)
	s.erase("seen")
	s.erase("denied")


## Блок в клетке сейчас сменится: запомнить, что в ней было (один раз на мазок).
func _note_tile(c: Vector2i, old: int) -> void:
	_begin_stroke()
	var idx: int = c.y * World.W + c.x
	var tiles: Dictionary = _stroke["tiles"]
	if not tiles.has(idx):
		tiles[idx] = [old, _level(c)]


## Сколько в клетке c налито: в лаве — порций лавы, иначе — воды.
func _level(c: Vector2i) -> int:
	return World.lava_level(c) if World.get_tile_v(c) == IDs.T.LAVA else World.fluid_level(c)


## Блок, вставший в воду, вытесняет её в соседние клетки (World._displace_fluid). Пока идёт мазок,
## они тоже в нём: отмена вернёт воду туда, где она была, а не добавит лишней.
func _note_pushed(c: Vector2i) -> void:
	if active and not _stroke.is_empty():
		_note_tile(c, World.get_tile(c.x, c.y))


func _set_tile(c: Vector2i, tid: int) -> bool:
	if not World.in_bounds(c.x, c.y):
		return false
	var old: int = World.get_tile(c.x, c.y)
	if old == tid:
		return false
	_note_tile(c, old)
	World.set_tile(c.x, c.y, tid)
	return true


func _set_sheath(c: Vector2i, code: int) -> bool:
	if not World.in_bounds(c.x, c.y) or World.sheath_at(c) == code:
		return false
	_begin_stroke()
	var idx: int = c.y * World.W + c.x
	var sh: Dictionary = _stroke["sheath"]
	if not sh.has(idx):
		sh[idx] = World.sheath_at(c)
	return World.set_sheath(c, code)


# ------------------------------------------------------------------ КИСТЬ

## Нарисовать кистью в клетке c (середина кисти). fresh — новое нажатие, иначе кисть ведут.
## Возвращает, сколько клеток изменилось.
func paint_at(c: Vector2i, fresh: bool = true) -> int:
	var b: Dictionary = brush()
	if b.is_empty():
		if fresh:
			_deny(tr("Кисть пуста: выбери блок в палитре."))
		return 0
	_begin_stroke()
	var n: int = 0
	if EditorPalette.is_tile(b):
		for cc in square(c, size()):
			if paint_tile(cc, int(b["id"])):
				n += 1
	elif EditorPalette.is_sheath(b):
		for cc in square(c, size()):
			if _set_sheath(cc, EditorPalette.sheath_code(b)):
				n += 1
	elif EditorPalette.is_seed(b):
		if plant(c, int(b["id"]), fresh, EditorPalette.is_dna_seed(b)):
			n += 1
	elif EditorPalette.is_start(b):
		# Блок «старт» ставит одно нажатие: за мазком он не тянется.
		if fresh and place_start(c):
			n += 1
	elif EditorPalette.is_worker(b):
		# Работника сажает одно нажатие по рабочему месту.
		if fresh and place_worker(c):
			n += 1
	elif place_item(c, int(b["id"]), fresh):
		n += 1
	painted += n
	return n


## Блок мира tid в клетку c: поверх любой породы и терминала, но не поверх постройки.
func paint_tile(c: Vector2i, tid: int) -> bool:
	if not World.in_bounds(c.x, c.y) or World.machines.has(c):
		return false
	if not World.tile_place_ok(c, tid):
		_deny(tr("Решётку ставят на вентиляцию."))
		return false
	_drop_terminal(c)
	return _set_tile(c, tid)


## Клетку терминала сейчас сотрут или закрасят: он уходит из списка мира (заданий «прочти
## терминал» станет меньше). Отмена вернёт и блок, и запись.
func _drop_terminal(c: Vector2i) -> void:
	if not World.terminals.has(c):
		return
	_begin_stroke()
	World.terminals.erase(c)
	(_stroke["terms"] as Array).append(c)


# ------------------------------------------------------------------ БЛОК «СТАРТ»

## Встанет ли блок «старт» в клетку c: котику нужно место и пол под лапами.
func start_fits(c: Vector2i) -> bool:
	return World.in_bounds(c.x, c.y) and Game._stand_free(c) and World.is_hero_solid_cell(c + Vector2i(0, 1))


## Поставить блок «старт» в клетку c: с этой клетки котик начинает игру на карте. Блок на
## карте один — прежний пропадает.
func place_start(c: Vector2i) -> bool:
	if not start_fits(c):
		_deny(Tr.s("Старт ставят туда, где котик может стоять: в свободную клетку над полом."))
		return false
	if c == World.start_cell:
		return false
	_set_start(c)
	Game.notify(Tr.s("Старт здесь: на этой карте котик начнёт игру отсюда."), C_NOTE)
	return true


## Сменить клетку блока «старт» (World.NO_START — убрать) и запомнить прежнюю для отмены.
func _set_start(c: Vector2i) -> void:
	_begin_stroke()
	if (_stroke["start"] as Array).is_empty():
		(_stroke["start"] as Array).append(World.start_cell)
	World.set_start(c)
	queue_redraw()


## Вещь item в клетку c лапой котика (постройка, гондола): правила те же, что в игре. fresh =
## false — кисть ведут: постройка встаёт в каждую клетку мазка, где ей можно стоять, а занятые и
## негодные пропускает молча (чужую постройку на пути не крутит). Гондолу и опору канатки, за
## которой тянется канат, ставит только нажатие.
func place_item(c: Vector2i, item: int, fresh: bool = true) -> bool:
	var p: Player = _player()
	if p == null or not World.in_bounds(c.x, c.y):
		return false
	var had: bool = World.machines.has(c)
	if not fresh and (had or item == IDs.I.PYLON or not DB.item_place(item).begins_with("machine:")
			or not p.can_place_at(c)):
		return false
	_begin_stroke()
	var quiet: Array = [] if fresh else _hush()
	p.edit_place(c, item, true)
	if not fresh:
		_unhush(quiet)
	if not had and World.machines.has(c):
		(_stroke["m_add"] as Array).append(c)
		return true
	return false


## Посадить семечко item в клетку c: растение встаёт уже взрослым. with_dna — кисть «с твоей
## ДНК» (#955): дерево берёт ДНК строителя — нашивку и окрас — и подпись с его ником; без неё
## дерево обычное, как у генератора: карта — заготовка мира, деревья на ней предсказуемые.
func plant(c: Vector2i, item: int, fresh: bool = true, with_dna: bool = false) -> bool:
	var kind: String = World.seed_kind(item)
	if kind == "" or World.machines.has(c):
		return false
	var why: String = World.seed_denial(kind, c)
	if why != "":
		if fresh:
			_deny(why)
		return false
	_begin_stroke()
	var dna: int = Dna.NONE
	var by: String = ""
	var p: Player = _player()
	if with_dna and p != null:
		dna = Dna.with_coat(int(p.dna), Avatar.resolve(int(p.look), Profile.Look.COLOR))
		by = String(p.nick)
		if dna == Dna.NONE and fresh and not _dna_told:
			# Нашивки нет — ДНК взять неоткуда: дерево встаёт обычным, но с подписью строителя.
			_dna_told = true
			Game.notify(tr("Вышей нашивку в ателье — тогда дерево возьмёт твою ДНК."), C_NOTE)
	# Сразу взрослое дерево, с плодами: ждать четыре минуты, пока вырастет, редактору незачем.
	var pl: Plant = World.add_planted(kind, c.x, c.y + 1, Plant.BORN_GROWN, dna, by)
	Game.note_planted()
	var i: int = World.plants.size() - 1
	if i < Game.flora.size():
		Game.flora[i] = int(Plant.info(pl.kind).get("max", 0))
	(_stroke["p_add"] as Array).append(i)
	return true


# ------------------------------------------------------------------ ЛАСТИК

## Стереть верхний слой клетки: постройку, иначе гондолу канатки, иначе блок, иначе обшивку,
## иначе растение у ствола. Клетку за мазок — один раз: ластик не проходит насквозь.
func erase_cell(c: Vector2i) -> bool:
	if not World.in_bounds(c.x, c.y):
		return false
	_begin_stroke()
	var seen: Dictionary = _stroke["seen"]
	if seen.has(c):
		return false
	seen[c] = true
	# Блок «старт» — верхний слой клетки: ластик снимает его первым.
	if c == World.start_cell:
		_set_start(World.NO_START)
		Game.notify(Tr.s("Старт убран: котик начнёт игру у лагеря."), C_NOTE)
		erased += 1
		return true
	var m = World.machines.get(c)
	if m != null and is_instance_valid(m) and not m.is_queued_for_deletion():
		# Постройки лагеря — сундук и лежанку — стирать можно: карта бывает и без лагеря
		# (решение владельца, ADR-011 § 6). Тайники руин и пост соседа держит сам мир.
		if bool(m.permanent) and not camp_machine(m):
			_deny(Tr.s("Эту постройку редактор не стирает: тайник или пост — часть мира."))
			return false
		var camp_chest: bool = m.cell == World.camp_chest_cell
		if not _remove_machine(m, true):
			return false
		if camp_chest:
			(_stroke["camp"] as Array).append(World.camp_chest_cell)
			World.camp_chest_cell = Vector2i(-1, -1)
		erased += 1
		return true
	if _erase_cabin(c):
		erased += 1
		return true
	var tid: int = World.get_tile(c.x, c.y)
	if tid != IDs.T.AIR:
		_drop_terminal(c)
		_set_tile(c, IDs.T.AIR)
		# Ствол или крона остались без опоры — падают, как в игре (и возвращаются отменой).
		var over: int = World.get_tile(c.x, c.y - 1)
		if tid == IDs.T.TREE or tid == IDs.T.LEAVES or over == IDs.T.TREE or over == IDs.T.LEAVES:
			for f in World.fix_floating_near(c):
				_note_tile(f[0], int(f[1]))
		erased += 1
		return true
	if World.fluid_level(c) > 0:
		_note_tile(c, tid)
		World.set_fluid(c, 0)
		erased += 1
		return true
	if World.sheath_at(c) != World.SHEATH_NONE:
		_set_sheath(c, World.SHEATH_NONE)
		erased += 1
		return true
	var i: int = _plant_at(c)
	if i >= 0:
		var pl: Plant = World.plants[i]
		if pl.no_chop or Plant.is_fixed(pl.kind):
			_deny(tr("%s редактор не стирает.") % tr(pl.plant_name()))
			return false
		_plant_alive(i, false)
		(_stroke["p_del"] as Array).append(i)
		erased += 1
		return true
	return false


## Постройка лагеря, которую редактор стирает, хоть в игре её и не разобрать: сундук лагеря
## и лежанка.
func camp_machine(m) -> bool:
	return m != null and (m.cell == World.camp_chest_cell or m is CatBed)


## Снять постройку без добычи: что лежало внутри, на землю не сыплется. Неразборную в игре
## (permanent) редактор снимает тоже — кого можно, решает тот, кто зовёт; запись для отмены
## помнит, что она была неразборной.
func _remove_machine(m, record: bool) -> bool:
	var st: Dictionary = m.save_state() if m.has_method("save_state") else {}
	var before: Array = Save._item_nodes()
	var fixed: bool = bool(m.permanent)
	m.permanent = false
	if int(m.dismantle()) == IDs.I.NONE:
		m.permanent = fixed
		return false
	_forget_drops(before)
	if record and not st.is_empty():
		(_stroke["m_del"] as Array).append(st)
	return true


## Вещи, что выпали после снимка before (Save._item_nodes), — убрать: редактор снимает без добычи.
func _forget_drops(before: Array) -> void:
	for e in Save._item_nodes():
		if not before.has(e):
			e.get_parent().remove_child(e)
			e.queue_free()


## Ластик по кабинке канатки (клетка c): гондола снимается, груз не сыплется — отмена вернёт её
## с грузом. true — сняли.
func _erase_cabin(c: Vector2i) -> bool:
	var cw: Cableway = World.cableway
	if cw == null or cw.cabins.is_empty():
		return false
	var cab: Dictionary = cw.cabin_near(World.cell_to_world(c), 0.0)
	if cab.is_empty():
		return false
	var before: Array = Save._item_nodes()
	cw.remove_cabin(int(cab["id"]))
	_forget_drops(before)
	return true


## Растение, чей ствол стоит в клетке c или сразу под ней (−1 — нет).
func _plant_at(c: Vector2i) -> int:
	if _trunks_n != World.plants.size():
		_trunks_n = World.plants.size()
		_trunks.clear()
		for i in World.plants.size():
			var pl = World.plants[i]
			if is_instance_valid(pl):
				# Растение стоит на земле: его клетка — земля, ствол — две клетки над ней.
				var g: Vector2i = World.world_to_cell((pl as Plant).global_position)
				_trunks[g + Vector2i(0, -1)] = i
				_trunks[g + Vector2i(0, -2)] = i
	var i: int = int(_trunks.get(c, -1))
	if i < 0 or i >= World.plants.size() or not is_instance_valid(World.plants[i]) or not (World.plants[i] as Plant).alive:
		return -1
	return i


func _plant_alive(i: int, on: bool) -> void:
	if i < 0 or i >= World.plants.size() or not is_instance_valid(World.plants[i]):
		return
	var pl: Plant = World.plants[i]
	if i < Game.flora.size():
		if not on:
			_fruit[i] = Game.flora[i]
		Game.flora[i] = int(_fruit.get(i, 0)) if on else 0
	pl.alive = on
	pl.queue_redraw()


# ------------------------------------------------------------------ ОБЛАСТЬ

## Прямоугольник между клетками a и b (включая обе), обрезанный до мира и до AREA_MAX клеток.
func area_rect(a: Vector2i, b: Vector2i) -> Rect2i:
	var x0: int = clampi(mini(a.x, b.x), 0, World.W - 1)
	var y0: int = clampi(mini(a.y, b.y), 0, World.H - 1)
	var x1: int = clampi(maxi(a.x, b.x), 0, World.W - 1)
	var y1: int = clampi(maxi(a.y, b.y), 0, World.H - 1)
	var w: int = x1 - x0 + 1
	var h: int = y1 - y0 + 1
	if w * h > AREA_MAX:
		# Режем дальний от начала край: рамка, которую видно, и есть то, что зальётся.
		h = maxi(1, mini(h, AREA_MAX / w))
		if w * h > AREA_MAX:
			w = maxi(1, AREA_MAX / h)
		if a.x > b.x:
			x0 = x1 - w + 1
		if a.y > b.y:
			y0 = y1 - h + 1
	return Rect2i(x0, y0, w, h)


## Залить область кистью (clear — очистить: постройки, блоки, воду, обшивку и растения разом).
## Кисть — что угодно из палитры (#1659): блок, вода, лава и руда — в каждую клетку, обшивка —
## фоном каждой клетки, постройка — в каждую клетку, где она встаёт (не больше FILL_ITEMS_MAX),
## семечко — рощей там, где можно сажать. «Старт», работник и набросок рамку не заливают —
## сказано почему. Возвращает, сколько клеток изменилось.
func area(a: Vector2i, b: Vector2i, clear: bool = false) -> int:
	var r: Rect2i = area_rect(a, b)
	var br: Dictionary = brush()
	if not clear:
		var why: String = fill_denial(br)
		if why != "":
			_deny(why)
			return 0
	_finish_stroke()
	_begin_stroke()
	var n: int = 0
	if clear:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var c: Vector2i = Vector2i(x, y)
				# Все слои клетки: ластик за проход снимает один, область — до пустоты.
				for _k in 6:
					(_stroke["seen"] as Dictionary).erase(c)
					if not erase_cell(c):
						break
					n += 1
	elif EditorPalette.is_tile(br) or EditorPalette.is_sheath(br):
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var c: Vector2i = Vector2i(x, y)
				if EditorPalette.is_tile(br):
					if paint_tile(c, int(br["id"])):
						n += 1
				elif _set_sheath(c, EditorPalette.sheath_code(br)):
					n += 1
	elif EditorPalette.is_seed(br):
		n = _fill_plants(r, br)
	else:
		n = _fill_items(r, int(br["id"]))
	if not clear:
		painted += n
	_finish_stroke()
	return n


## Почему кисть b рамку не зальёт ("" — зальёт).
func fill_denial(b: Dictionary) -> String:
	if b.is_empty():
		return tr("Кисть пуста: выбери в палитре, чем залить рамку.")
	if EditorPalette.is_start(b):
		return tr("Старт на карте один — его ставит кисть.")
	if EditorPalette.is_worker(b):
		return tr("Котика-работника сажает кисть — на рабочее место.")
	if EditorPalette.is_sketch(b):
		return tr("Набросок ставит кисть: тапни по карте.") if UI.touch_on else tr("Набросок ставит кисть: кликни по карте.")
	return ""


## Постройку item — в каждую клетку рамки r, где она встаёт: снизу вверх (верхней нужен пол
## из нижней), не больше FILL_ITEMS_MAX. Отказы клеток в ленту не идут — их были бы десятки:
## ничего не встало — одна строка, почему. Сколько встало.
func _fill_items(r: Rect2i, item: int) -> int:
	var p: Player = _player()
	if p == null:
		return 0
	var quiet: Array = _hush()
	var n: int = 0
	var capped: bool = false
	for y in range(r.end.y - 1, r.position.y - 1, -1):
		for x in range(r.position.x, r.end.x):
			var c: Vector2i = Vector2i(x, y)
			if World.machines.has(c) or not p.can_place_at(c):
				continue
			if n >= FILL_ITEMS_MAX:
				capped = true
				break
			if place_item(c, item, true):
				n += 1
		if capped:
			break
	var said: String = _unhush(quiet)
	var name: String = Tr.s(DB.item_name(item))
	if n == 0:
		_deny(said if said != "" else tr("В рамке нет места, где %s встанет.") % Tr.lower(name))
	elif capped:
		Game.notify(tr("Встало %d — больше за раз не ставится.") % n, C_DENY)
	else:
		Game.notify(tr("Залито: %s × %d.") % [name, n], C_NOTE)
	return n


## Семечком b — рощу в рамке r: в каждом столбце — нижняя клетка, где можно сажать; растения
## не теснее трёх клеток, как сажает рассвет (PLANT_TIER). Сколько посажено.
func _fill_plants(r: Rect2i, b: Dictionary) -> int:
	var n: int = 0
	var item: int = int(b["id"])
	var kind: String = World.seed_kind(item)
	for x in range(r.position.x, r.end.x):
		for y in range(r.end.y - 1, r.position.y - 1, -1):
			var c: Vector2i = Vector2i(x, y)
			if World.plant_denial(kind, c, PLANT_TIER) != "":
				continue
			if plant(c, item, false, EditorPalette.is_dna_seed(b)):
				n += 1
			break
	if n == 0:
		_deny(tr("Тут не посадить: семечку нужна трава или земля и место над ней, а растениям — три клетки друг от друга."))
	else:
		Game.notify(tr("Посажено: %s × %d.") % [Tr.s(DB.item_name(item)), n], C_NOTE)
	return n


## Строки ленты, которые сейчас появятся, — не показывать (заливка зовёт правила постройки на
## каждую клетку, и каждый отказ — строка). Вернуть, что было (_unhush).
func _hush() -> Array:
	return UI.hud.notes.duplicate() if UI.hud != null else []


## Лента — как до _hush; первая строка, что появилась за это время («» — ни одной).
func _unhush(was: Array) -> String:
	if UI.hud == null:
		return ""
	var first: String = ""
	for note in UI.hud.notes:
		if not was.has(note):
			first = String(note["text"])
			break
	UI.hud.notes.assign(was)
	return first


## «Залить» рамку тем, что в палитре (кнопка плашки, Enter). Сколько клеток изменилось.
func area_fill() -> int:
	if not selection.has_area():
		return 0
	queue_redraw()
	return area(selection.position, selection.end - Vector2i.ONE)


## «Очистить» рамку: постройки, блоки, воду, обшивку и растения разом (кнопка плашки, Delete).
func area_clear() -> int:
	if not selection.has_area():
		return 0
	queue_redraw()
	return area(selection.position, selection.end - Vector2i.ONE, true)


## «В наброски» (#1659, кнопка плашки, Ctrl+C): рамка целиком — в альбом. Имя «Набросок N»
## можно сразу сменить: панель его спрашивает (EditorPanel.sketch_saved). id наброска (0 — не вышло).
func area_copy() -> int:
	if not selection.has_area():
		_deny(tr("Сначала выдели кусок карты рамкой: инструмент «Область» (G)."))
		return 0
	var s: Dictionary = Sketches.capture(selection)
	if s.is_empty():
		_deny(tr("В рамке пусто — запоминать нечего."))
		return 0
	s["title"] = Sketches.next_title()
	var full: bool = Sketches.all().size() >= Sketches.MAX
	var id: int = Sketches.add(s)
	sketches_copied += 1
	queue_redraw()
	if full:
		Game.notify(tr("В альбоме %d набросков: самый старый ушёл, чтобы влез новый.") % Sketches.MAX, C_DENY)
	var panel: EditorPanel = _panel()
	if panel != null:
		panel.sketch_saved(id)
	return id


## «✕»: снять рамку.
func area_drop() -> void:
	selection = Rect2i()
	_area_on = false
	queue_redraw()


## Зальёт ли рамку кисть: всё, кроме «старта», работника и наброска (иначе «Залить» тусклая).
func can_fill() -> bool:
	return fill_denial(brush()) == ""


## Рамка, которая ждёт действия, на экране (px холста): над ней встаёт плашка панели. Рамки нет,
## инструмент другой или редактор закрыт — пустой прямоугольник.
func selection_screen_rect() -> Rect2:
	if not active or tool != Tool.AREA or not selection.has_area() or _area_on:
		return Rect2()
	var t: float = float(World.TILE)
	var a: Vector2 = world_to_screen(Vector2(selection.position) * t)
	var b: Vector2 = world_to_screen(Vector2(selection.end) * t)
	return Rect2(a, b - a)


# ------------------------------------------------------------------ НАБРОСКИ (#1659)

## Набросок кисти — серединой нижнего ряда в клетку курсора. Тот же набросок, отражённый
## слева направо, считается один раз (рамка вставки рисуется каждый кадр).
var _mirror: Dictionary = {}
var _mirror_key: Array = []


## Ctrl+V: последний набросок альбома — кистью у курсора. false — альбом пуст.
func pick_last_sketch() -> bool:
	var s: Dictionary = Sketches.last()
	if s.is_empty():
		_deny(tr("В набросках пусто: выдели кусок карты рамкой (G) и нажми «В наброски» (Ctrl+C)."))
		return false
	pick(EditorPalette.sketch(int(s["id"])))
	return true


## «⇆» (F): набросок у курсора — зеркально или снова как нарисован.
func flip_sketch() -> void:
	if not EditorPalette.is_sketch(brush()):
		return
	sketch_flip = not sketch_flip
	queue_redraw()
	Game.notify(tr("Набросок встанет зеркально.") if sketch_flip else tr("Набросок встанет как нарисован."), C_NOTE)
	if sketch_flip and Sketches.has_kind(sketch_now(), "Prism"):
		Game.notify(tr("Призма в зеркале: зелёный и синий лучи поменяются сторонами."), C_DENY)


## Набросок кисти таким, каким он встанет (с «⇆» — зеркально). {} — кисть не набросок.
func sketch_now() -> Dictionary:
	var b: Dictionary = brush()
	if not EditorPalette.is_sketch(b):
		return {}
	var s: Dictionary = Sketches.find(int(b["id"]))
	if s.is_empty() or not sketch_flip:
		return s
	var key: Array = [int(s["id"]), Sketches.version]
	if key != _mirror_key:
		_mirror_key = key
		_mirror = Sketches.mirrored(s)
	return _mirror


## Рамка, которую займёт набросок s, поставленный серединой нижнего ряда в клетку c.
static func sketch_rect(s: Dictionary, c: Vector2i) -> Rect2i:
	var w: int = int(s["w"])
	var h: int = int(s["h"])
	return Rect2i(c.x - w / 2, c.y - h + 1, w, h)


## Поставить набросок кисти серединой нижнего ряда в клетку c: рамка становится ровно такой,
## как в наброске, — блоки, воздух, вода, фон, постройки с поворотом, настройками и содержимым,
## канаты между опорами и гондола, деревья. Что было в рамке, уходит (отмена вернёт); блок
## «старт» в ней снимается. Тайник руин и пост соседа остаются — их клетки пропускаются. За краем
## мира набросок обрезан. Одна вставка — один шаг отмены. Возвращает, сколько клеток изменилось.
func place_sketch(c: Vector2i) -> int:
	var s: Dictionary = sketch_now()
	if s.is_empty():
		return 0
	var w: int = int(s["w"])
	var h: int = int(s["h"])
	var r: Rect2i = sketch_rect(s, c)
	if not r.intersects(Rect2i(0, 0, World.W, World.H)):
		return 0
	_finish_stroke()
	_begin_stroke()
	var n: int = 0
	# Что стояло в рамке: постройки и деревья уходят, тайник руин и пост соседа — нет.
	var kept: Dictionary = {}
	for mc in World.machines.keys():
		if not r.has_point(mc):
			continue
		var m = World.machines[mc]
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		if m is KeeperPost or (bool(m.permanent) and not camp_machine(m)):
			kept[mc] = true
			continue
		var camp_chest: bool = m.cell == World.camp_chest_cell
		if _remove_machine(m, true):
			n += 1
			if camp_chest:
				(_stroke["camp"] as Array).append(World.camp_chest_cell)
				World.camp_chest_cell = Vector2i(-1, -1)
	for i in World.plants.size():
		var pl = World.plants[i]
		if not is_instance_valid(pl) or not (pl as Plant).alive or (pl as Plant).no_chop or Plant.is_fixed((pl as Plant).kind):
			continue
		if r.has_point(World.world_to_cell((pl as Plant).global_position) + Vector2i(0, -1)):
			_plant_alive(i, false)
			(_stroke["p_del"] as Array).append(i)
			n += 1
	if World.start_cell != World.NO_START and r.has_point(World.start_cell):
		_set_start(World.NO_START)
	# Клетки: блок, вода, фон.
	var tiles: PackedByteArray = s["tiles"]
	var fluid: PackedByteArray = s["fluid"]
	var sheath: PackedByteArray = s["sheath"]
	for y in h:
		for x in w:
			var cc: Vector2i = r.position + Vector2i(x, y)
			if not World.in_bounds(cc.x, cc.y) or kept.has(cc):
				continue
			var i: int = y * w + x
			var tid: int = int(tiles[i])
			_drop_terminal(cc)
			var old: int = World.get_tile(cc.x, cc.y)
			if _set_tile(cc, tid):
				n += 1
			if (tid == IDs.T.AIR or tid == IDs.T.WATER) and World.fluid_level(cc) != int(fluid[i]):
				_note_tile(cc, old)
				World.set_fluid(cc, int(fluid[i]))
				n += 1
			if _set_sheath(cc, int(sheath[i])):
				n += 1
	# Постройки — с поворотом, настройками и содержимым: так их возвращает и отмена.
	for st in s["machines"]:
		var mc: Vector2i = r.position + ((st as Dictionary).get("cell", Vector2i.ZERO) as Vector2i)
		if not World.in_bounds(mc.x, mc.y) or kept.has(mc) or World.machines.has(mc):
			continue
		var md: Dictionary = (st as Dictionary).duplicate(true)
		md["cell"] = mc
		Sketches.cells_to_world(md, r.position)
		Save._place_machines([md])
		if World.machines.has(mc):
			(_stroke["m_add"] as Array).append(mc)
			n += 1
	n += _sketch_cable(s, r)
	# Деревья — сразу взрослые, там, где их можно посадить.
	var trees_left: int = 0
	for row in s["plants"]:
		var g: Vector2i = r.position + Vector2i(int(row[0]), int(row[1]))
		var kind: String = String(row[2])
		if World.seed_denial(kind, g + Vector2i(0, -1)) != "":
			trees_left += 1
			continue
		World.add_planted(kind, g.x, g.y, Plant.BORN_GROWN, int(row[3]), String(row[4]))
		Game.note_planted()
		var pi: int = World.plants.size() - 1
		if pi < Game.flora.size():
			Game.flora[pi] = int(Plant.info(kind).get("max", 0))
		(_stroke["p_add"] as Array).append(pi)
		n += 1
	painted += n
	sketches_placed += 1
	_finish_stroke()
	queue_redraw()
	if not kept.is_empty():
		Game.notify(tr("Тайник руин и пост соседа остались на месте — их клетки набросок обошёл."), C_DENY)
	if trees_left > 0:
		Game.notify(tr("Не все растения встали: им нужны своя почва, место сверху и свободная клетка до соседних деревьев."), C_DENY)
	return n


## Канатка наброска s в рамке r: канаты между его опорами и гондола у станции. Проверки те же,
## что у троса (Cableway.can_link): опоры на месте, не больше двух канатов, гондоле есть путь.
## Возвращает, сколько натянуто и повешено.
func _sketch_cable(s: Dictionary, r: Rect2i) -> int:
	var cw: Cableway = World.cableway
	if cw == null:
		return 0
	var n: int = 0
	for e in s.get("ropes", []):
		var a: Vector2i = r.position + Vector2i(int(e[0]), int(e[1]))
		var b: Vector2i = r.position + Vector2i(int(e[2]), int(e[3]))
		if cw.can_link(a, b) == "":
			cw.link(a, b)
			n += 1
	for e in s.get("cabins", []):
		if cw.add_cabin(r.position + Vector2i(int(e[0]), int(e[1]))) == "":
			n += 1
	return n


## Набросок у курсора: блоки полупрозрачно (большой — картинкой), постройки значками, канаты
## линией, рамка, имя и размер.
func _draw_sketch(t: float, w: float) -> void:
	var s: Dictionary = sketch_now()
	if s.is_empty():
		return
	var sw: int = int(s["w"])
	var sh: int = int(s["h"])
	var r: Rect2i = sketch_rect(s, hover)
	var wr: Rect2 = Rect2(Vector2(r.position) * t, Vector2(r.size) * t)
	draw_rect(wr, Color(C_SKETCH, 0.1))
	if sw * sh <= SKETCH_ICONS_MAX:
		var tiles: PackedByteArray = s["tiles"]
		var fluid: PackedByteArray = s["fluid"]
		var sheath: PackedByteArray = s["sheath"]
		for y in sh:
			for x in sw:
				var i: int = y * sw + x
				var cr: Rect2 = Rect2(wr.position + Vector2(float(x), float(y)) * t, Vector2(t, t))
				var tid: int = int(tiles[i])
				if tid != IDs.T.AIR and tid != IDs.T.WATER:
					var tex: Texture2D = EditorPalette.icon_of(EditorPalette.tile(tid))
					if tex != null:
						draw_texture_rect(tex, cr, false, Color(1, 1, 1, 0.7))
				elif tid == IDs.T.WATER or int(fluid[i]) > 0:
					draw_rect(cr, Color(0.35, 0.6, 1.0, 0.45))
				elif int(sheath[i]) != World.SHEATH_NONE:
					draw_rect(cr, Color(0.45, 0.36, 0.3, 0.45))
		for st in s["machines"]:
			var mc: Vector2i = (st as Dictionary).get("cell", Vector2i.ZERO)
			var item: int = MachineBase.machine_item_id(String((st as Dictionary).get("kind", "")))
			var mr: Rect2 = Rect2(wr.position + Vector2(mc) * t, Vector2(t, t))
			var mt: Texture2D = DB.item_texture(item) if item != IDs.I.NONE else null
			if mt != null:
				draw_texture_rect(mt, mr, false, Color(1, 1, 1, 0.8))
			else:
				draw_rect(mr, Color(1.0, 0.85, 0.35, 0.6))
			_draw_look(st, mr.get_center(), t)
		# Канат — от верха мачты до верха мачты (Cableway.attach), как в мире.
		for e in s.get("ropes", []):
			var ra: Vector2 = wr.position + Vector2(float(e[0]) + 0.5, float(e[1]) + 1.0) * t - Vector2(0.0, Cableway.ATTACH)
			var rb: Vector2 = wr.position + Vector2(float(e[2]) + 0.5, float(e[3]) + 1.0) * t - Vector2(0.0, Cableway.ATTACH)
			draw_line(ra, rb, Color(Cableway.C_ROPE_HI, 0.8), w)
		for row in s["plants"]:
			draw_rect(Rect2(wr.position + Vector2(float(row[0]), float(row[1]) - 2.0) * t, Vector2(t, 2.0 * t)),
					Color(0.4, 0.85, 0.35, 0.45))
	else:
		# Большой набросок — картинкой: клетка — точка цвета блока. Зеркальный — той же картинкой,
		# отражённой при рисовании.
		var tex: Texture2D = Sketches.thumb(Sketches.find(int(s["id"])))
		if tex != null:
			if sketch_flip:
				draw_set_transform(Vector2(wr.end.x, wr.position.y), 0.0, Vector2(-1.0, 1.0))
				draw_texture_rect(tex, Rect2(Vector2.ZERO, wr.size), false, Color(1, 1, 1, 0.7))
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			else:
				draw_texture_rect(tex, wr, false, Color(1, 1, 1, 0.7))
	_dashed_rect(wr, C_SKETCH, w * 1.4)
	var title: String = String(s["title"])
	_label(wr.position + Vector2(0.0, -4.0 / zoom), "%s · %d × %d%s" % [title, sw, sh, " · ⇆" if sketch_flip else ""], C_SKETCH)


## Куда встанет постройка наброска: значок у всех положений один, поэтому поверх него — стрелка у
## края клетки, а у светового зеркала — черта стекла. С «⇆» видно, что развернулось.
func _draw_look(st: Dictionary, at: Vector2, t: float) -> void:
	var dark: Color = Color(0.05, 0.05, 0.08, 0.85)
	if String(st.get("kind", "")) == "Mirror":
		var half: Vector2 = Sketches.glass_of(int(st.get("dir", 0))) * t
		draw_line(at - half, at + half, dark, t * 0.24)
		draw_line(at - half, at + half, C_LOOK, t * 0.12)
		return
	var to: Vector2 = Sketches.look(st)
	if to == Vector2.ZERO:
		return
	var tip: Vector2 = at + to * t * 0.62
	var side: Vector2 = to.orthogonal() * t * 0.22
	var back: Vector2 = tip - to * t * 0.3
	draw_colored_polygon(PackedVector2Array([tip + to * t * 0.1, back + side * 1.45 - to * t * 0.05,
			back - side * 1.45 - to * t * 0.05]), dark)
	draw_colored_polygon(PackedVector2Array([tip, back + side, back - side]), C_LOOK)


# ------------------------------------------------------------------ СЕЯТЕЛЬ

## Клетки круга под кистью сеятеля.
func sow_cells(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var r: float = float(size()) * 0.5
	for cc in square(c, size()):
		if Vector2(cc - c).length() <= r:
			out.append(cc)
	return out


## Проход сеятеля: под кистью доля клеток породы становится выбранным блоком (remove —
## наоборот, выбранный блок снова камень). Семечко сеет растения на земле под кистью.
## Возвращает, сколько клеток изменилось.
func sow(c: Vector2i, remove: bool = false) -> int:
	var b: Dictionary = brush()
	if b.is_empty():
		_deny(tr("Сеятель пуст: выбери в палитре руду или другой блок."))
		return 0
	_begin_stroke()
	var n: int = 0
	var chance: float = DENSITIES[density]
	if EditorPalette.is_seed(b):
		if remove:
			for cc in sow_cells(c):
				if erase_cell(cc):
					n += 1
			return n
		var kind: String = World.seed_kind(int(b["id"]))
		for cc in sow_cells(c):
			# Растения стоят не ближе трёх клеток друг к другу: «густо» тут — почти вплотную.
			if _rng.randf() < chance * 2.0 and World.plant_denial(kind, cc, PLANT_TIER) == "" \
					and plant(cc, int(b["id"]), false, EditorPalette.is_dna_seed(b)):
				n += 1
		seeded += n
		return n
	if not EditorPalette.is_tile(b) or not DB.tile_solid(int(b["id"])):
		_deny(tr("Сеют твёрдые блоки и семечки: постройки, воду и лаву кладёт кисть."))
		return 0
	var tid: int = int(b["id"])
	for cc in sow_cells(c):
		if not World.in_bounds(cc.x, cc.y) or World.machines.has(cc) or World.terminals.has(cc):
			continue
		var t: int = World.get_tile(cc.x, cc.y)
		if remove:
			if t == tid and tid != EditorPalette.HOST_BACK and _set_tile(cc, EditorPalette.HOST_BACK):
				n += 1
		elif t != tid and EditorPalette.HOSTS.has(t) and _rng.randf() < chance and _set_tile(cc, tid):
			n += 1
	seeded += n
	return n


# ------------------------------------------------------------------ РУКА

## Настроить постройку или дверь в клетке (то же, что E в игре). true — действие нашлось.
func use(c: Vector2i) -> bool:
	var p: Player = _player()
	if p == null:
		return false
	if p.edit_use(c):
		_mark_edit()   # рычаг щёлкнул или открыто окно: в сундуке сейчас переложат вещи
		return true
	var m = World.machines.get(c)
	if m != null and is_instance_valid(m) and not bool(m.can_turn):
		_deny(tr("У этой постройки настроек нет."))
	elif m != null:
		_deny(tr("У этой постройки настроек нет. Повернуть — %s.") % (
				tr("тап кистью") if UI.touch_on else tr("правая кнопка или R")))
	return false


## Клик кистью по постройке, которую не повернуть (#1526): то же, что «Рука», — сундук
## открывается, рычаг щёлкает. Настроек нет — молча: кисть тут просто ничего не рисует.
## Кисть-гондола по опоре не зовёт гондолу, а вешает свою (place_item).
func _brush_use(c: Vector2i) -> bool:
	var m = World.machines.get(c)
	if m == null or not is_instance_valid(m) or bool(m.can_turn):
		return false
	var b: Dictionary = brush()
	if m is Pylon and EditorPalette.is_item(b) and DB.item_place(int(b["id"])).begins_with("gondola:"):
		return false
	var p: Player = _player()
	if p == null or not p.edit_use(c):
		return false
	_mark_edit()
	return true


## Что сделает клик по постройке в клетке (подпись у курсора): "" — ничего особенного.
func click_word(c: Vector2i) -> String:
	var m = World.machines.get(c)
	if m == null or not is_instance_valid(m):
		return ""
	if tool == Tool.BRUSH and EditorPalette.is_worker(brush()):
		if not (m is Workplace):
			return ""
		return tr("отпустить работника") if (m as Workplace).worker > 0 else tr("посадить работника")
	if tool != Tool.BRUSH and tool != Tool.HAND:
		return ""
	if m is Chest:
		return tr("открыть: разложи вещи")
	if tool == Tool.BRUSH and bool(m.can_turn):
		return tr("повернуть")
	return ""


# ------------------------------------------------------------------ КОТИК-РАБОТНИК

## Кисть «Котик-работник» (#1526): на рабочее место в клетке c встаёт работник хозяина мастерской —
## как расколдованный ниндзя в игре: первая смена даром, дальше рыбка за смену из копилки. На месте
## с работником — отпускает его. Предел на мир — как в игре; предела на героя в мастерской нет:
## тут собирают и испытывают хозяйство. true — работник встал или ушёл.
func place_worker(c: Vector2i) -> bool:
	var p: Player = _player()
	if p == null:
		return false
	var m = World.machines.get(c)
	if m == null or not is_instance_valid(m) or not (m is Workplace):
		_deny(tr("Котика-работника сажают на рабочее место: корзину, тележку, удочку, верстак."))
		return false
	var w: Workplace = m
	if w.worker > 0:
		w.dismiss()
		_mark_edit()
		return true
	if not w.open_for_hire():
		_deny(tr("Это место сейчас работника не берёт."))
		return false
	if Workers.count_world() >= Balance.WORKERS_PER_WORLD:
		_deny(tr("В этом мире уже работают %d котиков — новым места нет.") % Balance.WORKERS_PER_WORLD)
		return false
	w.hire(p, Workers.free_name(p, c.x * 31 + c.y * 17))
	_mark_edit()
	return true


## Повернуть постройку в клетке (следующее положение, как правая кнопка в игре).
func turn(c: Vector2i) -> bool:
	var m = World.machines.get(c)
	var p: Player = _player()
	if p == null or m == null or not is_instance_valid(m) or not bool(m.can_turn):
		return false
	_finish_stroke()
	var was: int = int(m.dir)
	p.edit_place(c, IDs.I.NONE, true)
	if int(m.dir) != was:
		_push_step({"turn": {"cell": c, "kind": String(m.kind), "dirs": [was, int(m.dir)]}})
	_mark_edit()
	return true


## Поворот в отмене: крутить постройку дальше по кругу, пока не встанет в положение to. Крутит она
## сама (MachineBase.turn): веса нейрона едут вместе с ним, а вещи внутри не трогаются.
func _turn_to(rec: Dictionary, to: int) -> void:
	var m = World.machines.get(rec["cell"])
	if m == null or not is_instance_valid(m) or String(m.kind) != String(rec["kind"]):
		return
	for _k in maxi(4, int(m.turn_steps)):
		if int(m.dir) == to:
			return
		m.turn()


# ------------------------------------------------------------------ СХЕМА

## Клетки схемы s, поставленной левым нижним углом в anchor: [[клетка, предмет], …].
static func stamp_cells(s: Dictionary, anchor: Vector2i) -> Array:
	var rows: int = 1
	for c in s.get("cells", []):
		rows = maxi(rows, int(c[1]) + 1)
	var out: Array = []
	for c in s.get("cells", []):
		var item: int = int(c[2])
		if GhostPlan.kind_of(item) == "" and not GhostPlan.TILE_ITEMS.has(item):
			continue
		out.append([anchor + Vector2i(int(c[0]), int(c[1]) - (rows - 1)), item])
	return out


## Поставить схему целиком левым нижним углом в клетку anchor. Блоки встают даром,
## повёрнутые и настроенные, огоньки — с углём (GhostPlan.build_all). Клетки, где занято,
## пропускаются. Схема остаётся у курсора: ставь вторую. Возвращает, сколько блоков встало.
func place_stamp(anchor: Vector2i) -> int:
	if stamp.is_empty():
		return 0
	_finish_stroke()
	_begin_stroke()
	var before: Dictionary = {}
	for e in stamp_cells(stamp, anchor):
		var c: Vector2i = e[0]
		before[c] = [World.machines.has(c), World.get_tile(c.x, c.y), _level(c)]
	var ghost: GhostPlan = GhostPlan.start(stamp, anchor)
	var built: int = ghost.build_all(null)
	var left: int = ghost.pending()
	for c in before:
		if not bool(before[c][0]) and World.machines.has(c):
			(_stroke["m_add"] as Array).append(c)
		elif int(before[c][1]) != World.get_tile(c.x, c.y):
			(_stroke["tiles"] as Dictionary)[c.y * World.W + c.x] = [int(before[c][1]), int(before[c][2])]
	if left > 0:
		GhostPlan.stop()
		Game.notify(tr("Схема «%s»: встало %s, не встало %s — там занято. Сотри лишнее и поставь ещё раз.") % [
				GhostPlan.title_shown(String(stamp.get("title", GhostPlan.UNTITLED))), GhostPlan.blocks(built),
				GhostPlan.blocks(left)], C_DENY)
	painted += built
	_finish_stroke()
	return built


# ------------------------------------------------------------------ ОТМЕНА

func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


## Отменить последний мазок, поворот или взрыв. Вода, которая успела растечься, остаётся где была.
func undo() -> bool:
	_finish_stroke()
	Blast.finish()
	if _undo.is_empty():
		Game.notify("Отменять нечего.", C_DENY)
		return false
	var s: Dictionary = _undo.pop_back()
	_apply(s, true)
	_redo.append(s)
	_mark_edit()
	return true


func redo() -> bool:
	_finish_stroke()
	Blast.finish()
	if _redo.is_empty():
		Game.notify("Повторять нечего.", C_DENY)
		return false
	var s: Dictionary = _redo.pop_back()
	_apply(s, false)
	_undo.append(s)
	_mark_edit()
	return true


## Вернуть мир к состоянию до мазка (back) или после него. Снимая постройку, мазок запоминает её
## такой, какой она стала: сундук успели наполнить, фонарь настроить — обратный шаг вернёт её с
## вещами и настройками, а не пустой.
func _apply(s: Dictionary, back: bool) -> void:
	if s.has("blast"):
		_swap_blast(s["blast"])
		return
	if s.has("turn"):
		_turn_to(s["turn"], int((s["turn"]["dirs"] as Array)[0 if back else 1]))
		return
	var gone: Array = s["m_add"] if back else s["m_del"]
	var born: Array = s["m_del"] if back else s["m_add"]
	for i in gone.size():
		var st: Dictionary = gone[i]
		var m = World.machines.get(st.get("cell", NO_CELL))
		if m != null and is_instance_valid(m) and String(m.kind) == String(st.get("kind", "")):
			if m.has_method("save_state"):
				gone[i] = m.save_state()
			_remove_machine(m, false)
	var tiles: Dictionary = s["tiles"]
	for idx in tiles:
		var rec: Array = tiles[idx]
		var c: Vector2i = Vector2i(int(idx) % World.W, int(idx) / World.W)
		var tid: int = int(rec[0]) if back else int(rec[2])
		var lvl: int = int(rec[1]) if back else int(rec[3])
		# Вода самого мазка уходит, а не вытесняется блоком к соседям; та, что натекла сама, — вытесняется.
		if int(rec[2] if back else rec[0]) != IDs.T.LAVA and int(rec[3] if back else rec[1]) > 0 \
				and World.fluid_level(c) > 0 and DB.tile_solid(tid):
			World.set_fluid(c, 0)
		World.set_tile(c.x, c.y, tid)
		if (tid == IDs.T.AIR or tid == IDs.T.WATER) and World.fluid_level(c) != lvl:
			World.set_fluid(c, lvl)
		elif tid == IDs.T.LAVA and World.lava_level(c) != lvl:
			World.set_lava_level(c, lvl)
	var sh: Dictionary = s["sheath"]
	for idx in sh:
		World.set_sheath(Vector2i(int(idx) % World.W, int(idx) / World.W), int((sh[idx] as Array)[0 if back else 1]))
	if not born.is_empty():
		Save._place_machines(born)
	# Канаты и гондолы — как до мазка или после него: опоры уже стоят.
	var cable: Array = s.get("cable", [])
	if cable.size() == 2 and World.cableway != null:
		World.cableway.set_layout(cable[0 if back else 1])
	# Терминалы, сундук лагеря и блок «старт»: списки мира — как до мазка или после него.
	for c in s.get("terms", []):
		World.terminals.erase(c)
		if back:
			World.terminals.append(c)
	var camp: Array = s.get("camp", [])
	if not camp.is_empty():
		World.camp_chest_cell = camp[0] if back else Vector2i(-1, -1)
	var start: Array = s.get("start", [])
	if start.size() >= 2:
		World.set_start(start[0] if back else start[1])
		queue_redraw()
	for i in s["p_add"]:
		_plant_alive(int(i), not back)
	for i in s["p_del"]:
		_plant_alive(int(i), back)


# ------------------------------------------------------------------ ВЗРЫВ В ОТМЕНЕ

## Заряд charge сейчас взорвётся в клетке center (бомба склада — ниже, на дне воронки): запомнить, что вокруг, — «Отменить» вернёт карту и сам заряд
## (карту строят часами, а сундук динамита в мастерской бесплатный). Построек взрыв не трогает:
## в снимке порода, вода, растения, срез неба и заряды.
func note_blast(charge: Dynamite, center: Vector2i) -> void:
	if not active:
		return
	_finish_stroke()
	var r: int = charge.radius()
	var side: int = r + BLAST_MARGIN
	var up: int = Blast.depth(r) + BLAST_ABOVE
	var box: Rect2i = Rect2i(center - Vector2i(side, up),
			Vector2i(side * 2 + 1, up + Blast.depth(r) + BLAST_MARGIN + 1)).intersection(Rect2i(0, 0, World.W, World.H))
	var now: int = Time.get_ticks_msec()
	var b: Dictionary = (_undo.back() as Dictionary).get("blast", {}) if not _undo.is_empty() else {}
	if b.is_empty() or not _redo.is_empty() or now - int(b["at"]) > BLAST_JOIN_MS:
		b = _world_now()
		b["boxes"] = []
		_undo.append({"blast": b})
		while _undo.size() > UNDO_MAX:
			_undo.remove_at(0)
		_redo.clear()
	b["at"] = now
	(b["boxes"] as Array).append(box)
	# Деревья валит сам взрыв, мимо _plant_alive: плоды запоминаем до него.
	for i in mini(World.plants.size(), Game.flora.size()):
		if is_instance_valid(World.plants[i]) and bool(World.plants[i].alive):
			_fruit[i] = Game.flora[i]
	# Заряд уходит из мира раньше взрыва, а соседей зажигает волна: в снимке они все не горят.
	for c in World.machines:
		var m = World.machines[c]
		if m is Dynamite and is_instance_valid(m) and not m.is_queued_for_deletion() and box.has_point(c):
			(b["charges"] as Dictionary)[c] = _cold(m)
	_mark_edit()


## Состояние заряда с погашенным фитилём.
func _cold(charge: Dynamite) -> Dictionary:
	var st: Dictionary = charge.save_state()
	for k in ["fuse", "lit_by", "by_beam"]:
		st.erase(k)
	return st


## Мир для отмены взрыва: клетки, вода, лава, срез неба, живые растения. Заряды — клетка → состояние.
func _world_now() -> Dictionary:
	var alive := PackedByteArray()
	alive.resize(World.plants.size())
	for i in World.plants.size():
		var pl = World.plants[i]
		alive[i] = 1 if is_instance_valid(pl) and bool(pl.alive) else 0
	return {"tiles": World.tiles.duplicate(), "fluid": World.fluid.duplicate(),
			"lava": World.lava.duplicate(), "sky": World.sky_cut.duplicate(),
			"plants": alive, "charges": {}}


## Поменять местами мир вокруг взрыва и снимок: отмена ставит то, что было до него, повтор — то,
## что после.
func _swap_blast(b: Dictionary) -> void:
	var now: Dictionary = _world_now()
	var tiles: PackedByteArray = b["tiles"]
	var fluid: PackedByteArray = b["fluid"]
	var tiles_now: PackedByteArray = now["tiles"]
	var fluid_now: PackedByteArray = now["fluid"]
	var lava: PackedByteArray = b["lava"]
	var lava_now: PackedByteArray = now["lava"]
	var has_lava: bool = lava.size() == tiles.size() and lava_now.size() == tiles.size()
	var cells: Dictionary = {}
	for box: Rect2i in b["boxes"]:
		for y in range(box.position.y, box.end.y):
			for x in range(box.position.x, box.end.x):
				var idx: int = y * World.W + x
				if tiles[idx] != tiles_now[idx] or fluid[idx] != fluid_now[idx] \
						or (has_lava and lava[idx] != lava_now[idx]):
					cells[idx] = true
	# Заряды: те, что стоят, — гасим и убираем, если в снимке их нет; пропавшие — вернуть.
	var charges: Dictionary = b["charges"]
	var before: Dictionary = {}
	for c in charges:
		var m = World.machines.get(c)
		if m is Dynamite and is_instance_valid(m) and not m.is_queued_for_deletion():
			before[c] = _cold(m)
			(m as Dynamite).snuff()
			if (charges[c] as Dictionary).is_empty():
				_remove_machine(m, false)
		else:
			before[c] = {}
	# Сначала вода прочь: блок, вставший в воду, вытеснил бы её в соседние клетки.
	for idx in cells:
		if fluid_now[idx] > 0:
			World.set_fluid(Vector2i(idx % World.W, idx / World.W), 0)
	for idx in cells:
		World.set_tile(idx % World.W, idx / World.W, tiles[idx])
		if has_lava and tiles[idx] == IDs.T.LAVA:
			World.lava[idx] = lava[idx]   # тонкая лужица не возвращается полной
	for idx in cells:
		var c: Vector2i = Vector2i(idx % World.W, idx / World.W)
		if World.fluid_level(c) != fluid[idx]:
			World.set_fluid(c, fluid[idx])
	var born: Array = []
	for c in charges:
		if not (charges[c] as Dictionary).is_empty() and not World.machines.has(c):
			born.append(charges[c])
	if not born.is_empty():
		Save._place_machines(born)
	var alive: PackedByteArray = b["plants"]
	for i in alive.size():
		if alive[i] != now["plants"][i]:
			_plant_alive(i, alive[i] == 1)
	World.sky_cut = b["sky"]
	World.relief_changed.emit()
	now["charges"] = before
	b.merge(now, true)
	b["at"] = 0   # следующий взрыв — уже новый шаг


# ------------------------------------------------------------------ РИСУНОК В МИРЕ

func _draw() -> void:
	if not active:
		return
	var t: float = float(World.TILE)
	var w: float = 1.5 / zoom
	# Блок «старт» виден в редакторе всегда: флажок в клетке и подпись над ним.
	if World.start_cell != World.NO_START:
		var sr: Rect2 = Rect2(Vector2(World.start_cell) * t, Vector2(t, t))
		draw_rect(sr.grow(1.0), Color(C_START, 0.2))
		draw_texture_rect(EditorPalette.start_icon(), sr, false)
		draw_rect(sr.grow(1.0), Color(C_START, 0.95), false, w)
		_label(sr.position + Vector2(0.0, -4.0 / zoom), Tr.s("СТАРТ"), C_START)
	# Рамка области ждёт действия (#1524): пунктир и размер — видно и без указателя над картой.
	if tool == Tool.AREA and selection.has_area() and not _area_on and not UI.blocking():
		var sr: Rect2 = Rect2(Vector2(selection.position) * t, Vector2(selection.size) * t)
		draw_rect(sr, Color(C_SELECT, 0.12))
		_dashed_rect(sr, C_SELECT, w * 1.4)
		# Размер — под рамкой: над ней встаёт плашка «Залить» / «Очистить» / «✕».
		_label(Vector2(sr.position.x, sr.end.y + 16.0 / zoom), "%d × %d" % [selection.size.x, selection.size.y], C_SELECT)
	if hover == NO_CELL or UI.blocking():
		return
	if not stamp.is_empty():
		_draw_stamp(t, w)
		return
	if tool == Tool.BRUSH and EditorPalette.is_sketch(brush()):
		_draw_sketch(t, w)
		return
	var b: Dictionary = brush()
	var col: Color = C_PAINT
	match tool:
		Tool.ERASER:
			col = C_ERASE
		Tool.SEED:
			col = C_SEED
		Tool.HAND:
			col = C_HAND
	if tool == Tool.AREA:
		col = C_ERASE if _area_on and _area_clear else C_PAINT
		var r: Rect2i = area_rect(_area_from, _area_to) if _area_on else Rect2i(hover, Vector2i.ONE)
		var wr: Rect2 = Rect2(Vector2(r.position) * t, Vector2(r.size) * t)
		draw_rect(wr, Color(col, 0.14))
		draw_rect(wr, Color(col, 0.95), false, w)
		if _area_on:
			_label(wr.position + Vector2(0.0, -4.0 / zoom), "%d × %d" % [r.size.x, r.size.y], col)
		return
	# Ставят постройку (кнопка ещё нажата): «открыть» и красная рамка — про следующий щелчок.
	if tool == Tool.BRUSH and _lmb_was and not _turned and not _stroke.is_empty() and EditorPalette.is_machine(b):
		draw_rect(Rect2(Vector2(hover) * t, Vector2(t, t)), Color(C_PAINT, 0.95), false, w)
		return
	var word: String = click_word(hover)
	if tool == Tool.HAND:
		if World.machines.has(hover) or World.get_tile_v(hover) == IDs.T.DOOR or World.get_tile_v(hover) == IDs.T.DOOR_OPEN:
			draw_rect(Rect2(Vector2(hover) * t, Vector2(t, t)).grow(1.0), Color(col, 0.95), false, w)
		if word != "":
			_label(Vector2(hover) * t + Vector2(0.0, -4.0 / zoom), word, col)
		return
	if tool == Tool.SEED:
		for c in sow_cells(hover):
			draw_rect(Rect2(Vector2(c) * t, Vector2(t, t)), Color(col, 0.16))
		draw_arc((Vector2(hover) + Vector2(0.5, 0.5)) * t, float(size()) * 0.5 * t, 0.0, TAU, 48, Color(col, 0.9), w)
		return
	var n: int = size()
	var single: bool = tool == Tool.BRUSH and ((EditorPalette.is_item(b) and not EditorPalette.is_sheath(b))
			or EditorPalette.is_start(b) or EditorPalette.is_worker(b))
	if single:
		n = 1   # постройку и семечко ставят в одну клетку
	var h: int = n / 2
	var fr: Rect2 = Rect2(Vector2(hover - Vector2i(h, h)) * t, Vector2(n, n) * t)
	if tool == Tool.BRUSH and not b.is_empty():
		var tex: Texture2D = EditorPalette.icon_of(b)
		if tex != null:
			var ok: bool = not single or (start_fits(hover) if EditorPalette.is_start(b) else _item_fits(hover, b))
			if EditorPalette.is_worker(b):
				ok = World.machines.get(hover) is Workplace
			if single and not ok:
				col = C_ERASE
			for c in square(hover, n):
				draw_texture_rect(tex, Rect2(Vector2(c) * t, Vector2(t, t)), false, Color(1, 1, 1, 0.5 if ok else 0.3))
	draw_rect(fr, Color(col, 0.95), false, w)
	if tool == Tool.BRUSH and word != "":
		_label(fr.position + Vector2(0.0, -4.0 / zoom), word, col)


## Встанет ли вещь в клетку (рамка зелёная или красная): поворотная постройка под курсором —
## «да»: клик её повернёт.
func _item_fits(c: Vector2i, b: Dictionary) -> bool:
	var m = World.machines.get(c)
	if m != null and is_instance_valid(m) and bool(m.can_turn):
		return true
	if EditorPalette.is_seed(b):
		return World.seed_denial(World.seed_kind(int(b["id"])), c) == ""
	var p: Player = _player()
	# В воде и лаве постройка не стоит (MachineBase.place_machine).
	return p != null and (not EditorPalette.is_machine(b)
			or (p.can_place_at(c) and not DB.is_liquid(World.get_tile_v(c))))


func _draw_stamp(t: float, w: float) -> void:
	var cells: Array = stamp_cells(stamp, hover)
	var box: Rect2 = Rect2()
	for e in cells:
		var c: Vector2i = e[0]
		var r: Rect2 = Rect2(Vector2(c) * t, Vector2(t, t))
		var free: bool = World.in_bounds(c.x, c.y) and not World.machines.has(c) \
				and (World.get_tile_v(c) == IDs.T.AIR or DB.is_liquid(World.get_tile_v(c)))
		var tex: Texture2D = DB.item_texture(int(e[1]))
		if tex != null:
			draw_texture_rect(tex, r, false, Color(1, 1, 1, 0.75 if free else 0.35))
		draw_rect(r, Color(C_PAINT if free else C_ERASE, 0.9), false, w)
		box = r if not box.has_area() else box.merge(r)
	if box.has_area():
		_label(box.position + Vector2(0.0, -4.0 / zoom), GhostPlan.title_shown(String(stamp.get("title", GhostPlan.UNTITLED))), C_PAINT)


## Пунктирная рамка: штрихи ровной длины на экране при любом масштабе.
func _dashed_rect(r: Rect2, col: Color, w: float) -> void:
	var dash: float = 6.0 / zoom
	var gap: float = 4.0 / zoom
	var corners: Array = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		var length: float = a.distance_to(b)
		var dir: Vector2 = (b - a) / maxf(length, 0.001)
		var at: float = 0.0
		while at < length:
			draw_line(a + dir * at, a + dir * minf(at + dash, length), col, w)
			at += dash + gap


## Подпись в мире ровным экранным кеглем (масштаб камеры на буквы не действует).
func _label(at: Vector2, text: String, col: Color) -> void:
	var font: Font = ThemeDB.fallback_font
	var fs: int = UI.FONT["small"]
	draw_set_transform(at, 0.0, Vector2.ONE / zoom)
	for o in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		draw_string(font, o, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.05, 0.05, 0.08, 0.85))
	draw_string(font, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

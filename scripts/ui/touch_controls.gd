class_name TouchControls
extends CanvasLayer
## Сенсорное управление для телефона (#81): джойстик слева, кнопки справа,
## тап по миру — копать/бить, в режиме «строить» — ставить предмет из хотбара,
## хотбар — тапом по ячейке. Мультитач: каждый палец ведётся по своему индексу,
## поэтому можно идти джойстиком и копать тапом одновременно.
##
## Умный прицел (#149): клетка на экране — около 3 мм, палец её закрывает, поэтому
## тап не обязан попасть в клетку. Копка: твёрдая клетка под пальцем в радиусе —
## она, иначе первая твёрдая клетка по лучу от героя к пальцу (тап за стеной или за
## радиусом копает ближнюю стену), иначе соседка в полклетки от тапа; фантом рядом с
## тапом — удар по нему. Постройка: свободная клетка под пальцем, иначе последняя
## свободная по тому же лучу — блок встаёт со своей стороны препятствия. Цель обведена
## рамкой, пока палец на экране; вокруг героя — кольцо радиуса. Удержание копает по
## лучу дальше, но не дальше пальца. Постройка не ставит линию: палец только
## показывает клетку и стрелку, блок встаёт на отпускании (#310). Долгого тапа
## больше нет: он спорил с копкой.
##
## Зум — щипок двумя пальцами по миру (ViewZoom.set_now): второй палец лёг на мир, пока
## первый там, — оба ведут зум, а не копку. Чтобы щипок не успел копнуть или поставить
## блок первым пальцем (пальцы ложатся не разом), палец по миру начинает работать через
## PINCH_WAIT кадров; короткий тап, отпущенный раньше, всё равно срабатывает — ещё
## PULSE_FRAMES кадров после отпускания. Пока щипок, третий палец по миру ничего не делает,
## отпущен один палец щипка — второй тоже молчит до отпускания.
##
## Режим — кнопка «копать»/«строить» в ряду боя справа (рядом с E, бегом и прыжком),
## того же размера, что прыжок: над джойстиком она пересекала зону захвата стика.
## Тап по ячейке хотбара сам выбирает режим: блок или машина — «строить», остальное —
## «копать».
##
## Своей игровой логики здесь нет. Ввод идёт через тот же шов, что у сценариев:
## TouchControls заполняет Player.touch_input в формате test_input
## ({"keys", "mouse", "mouse_buttons"}), а ходьбу, прыжок, копку, постройку и E
## делает сам Player — ровно как с клавиатурой и мышью.
##
## Показ: DisplayServer.is_touchscreen_available() или флаг --touch (проверка на
## ПК; без сенсорного экрана мышь тогда шлёт касания — Input.emulate_touch_from_mouse).
## Без того и другого узел спит: ни _process, ни _input, Player.touch_input пуст.
##
## Стройка (#310): пока палец на мире, видна клетка и стрелка ориентации, материалы
## не тратятся и машины не двигаются. ПКМ шва — только на отпускании (PULSE_FRAMES).
## Щипок, в том числе второй палец после ожидания, отменяет ещё не подтверждённое.
## Копка по-прежнему идёт, пока палец держит клетку: щипок её тоже снимает.
##
## Эмуляция мыши из касаний (input_devices/pointing/emulate_mouse_from_touch,
## в проекте по умолчанию включена) остаётся: панели инвентаря и журнала получают
## тап как клик ЛКМ. Чтобы такой «клик» не копал мир под джойстиком, пока палец на
## экране, touch_input["mouse_buttons"] заменяет кнопки мыши целиком
## (Player._mouse_down), а клики по нашим кнопкам гасятся здесь, до панелей.
## Плашки HUD (карточка «Сейчас», полосы, карта) мышь пропускают — тап, начатый
## на них, сюда не доходит как клик и раньше копал мир под карточкой. Такой палец
## гасится здесь и в мир не идёт.
##
## Раскладка при 1280×720 (не перекрывает HUD): слева снизу — джойстик;
## справа снизу — «копать»/«строить», E, бег, прыжок (ниже уведомлений, правее
## хотбара); справа под миникартой — J, I, ниже — Q. Q рисуется всегда: на
## перезарядке — дуга по кромке, шов её не жмёт.
## Размер кнопок учитывает DPI, а в портрете нижние контролы также растут с шириной экрана.
## Портрет (тач и высота > 1.2 ширины, как HUD._compute_layout): стик слева внизу,
## кнопки действий справа внизу, меню/журнал/инвентарь справа сверху — внутри
## safe-area и выше полосы хотбара. Краевые элементы прижаты к DisplayServer
## .get_display_safe_area(); на desktop/headless область = весь экран, отступы 0.
## Всё рисуется одним Control и только при смене видимого состояния.
##
## Сеть (#135): в сетевой игре с товарищами есть G — перекличка (NetTeam читает G через
## тот же шов Player._key, у клиента она уходит счётчиком нажатий пакета ввода). G стоит
## в ряду Q, слева от неё. Плашку команды HUD на телефоне не рисует, поэтому лёжа
## I и J стоят там же, где в одиночной игре, — сразу под миникартой; стоя ряд меню ещё
## обходит её место (HUD.team_plate_rect). В одиночной игре G нет, раскладка прежняя.
##
## Пауза (#119): ESC на телефоне нет — кнопка «меню» (две полосы паузы) в ряду I и J
## (слева от J) открывает паузу (UI.toggle_pause); то же — системная «Назад» Android
## (UI.go_back, #149). Пока пауза открыта, кнопок и джойстика нет: панель паузы —
## обычные кнопки, тап по ним приходит кликом.
##
## Автоскрытие: после AUTO_HIDE_SEC без касания контролы плавно гаснут (fade
## FADE_SEC). Касание возвращает их и само работает как обычно: кнопка жмётся (#310),
## джойстик ведёт, ячейка хотбара берётся, тап по миру копает, ставит или открывает.
## Раньше сразу отвечали только кнопки, а остальное первое касание лишь возвращало
## контролы: плашка говорит «Тапни клетку — поставить», ребёнок тапает — и ничего;
## палец лёг на джойстик и повёл — котик стоит. Ребёнок, который читает подсказку или
## думает, куда ставить, молчит дольше 15 секунд постоянно.
## Пока палец на стике или кнопке — не гаснут. HUD живёт в своём слое.
## Пока открыто модальное окно (инвентарь, журнал, пауза) или экран финала —
## не гаснут: I и J в окне ещё нужны, а пауза глушит их сама.

## Слой: над HUD и панелями (UI — 10), под экраном финала (EndScreen.LAYER — 20).
const LAYER: int = 15
## Радиус обычной кнопки и кнопки прыжка, px при высоте экрана 720.
## Диаметр на экране — не меньше MIN_MM (пол 10 мм: NN/g «Touch Targets on
## Touchscreens», 2019). На мониторе k = 1, кнопки не раздуваются.
const BTN_R: float = 48.0
const JUMP_R: float = 58.0
## Кегль подписи кнопки при k = 1 и ширина круга на высоте подписи (доля радиуса).
const CAP_FONT: float = 17.0
const CAP_CHORD: float = 1.62
## Джойстик: радиус основания и ручки, px.
const STICK_R: float = 100.0
const KNOB_R: float = 42.0
## Палец, поставленный чуть мимо основания, всё равно берёт джойстик (доля STICK_R).
const STICK_GRAB: float = 1.3
## Кнопка ловит палец чуть шире нарисованного круга (доля радиуса).
const BTN_GRAB: float = 1.12
## Минимальный диаметр кнопки на экране, мм. Крупнее BTN_R — раскладка растёт.
## Пол 10 мм — NN/g «Touch Targets on Touchscreens» (2019); 9 мм был ниже него.
const MIN_MM: float = 10.0
## Основание стика занимает 28 % безопасной ширины портрета.
const PORTRAIT_STICK_WIDTH: float = 0.28
## Мёртвая зона джойстика по горизонтали и порог «вверх — прыжок» (доля радиуса).
const DEAD: float = 0.28
const STICK_JUMP: float = 0.6
## Умный прицел (#149): шаг луча от героя к пальцу, допуск тапа мимо копаемой клетки
## и радиус «тап по фантому» — px мира.
const RAY_STEP: float = 3.0
const AIM_SLOP: float = 12.0
const PHANTOM_GRAB: float = 26.0
## Цели нет.
const NO_CELL: Vector2i = Vector2i(-1, -1)
## Рамка цели: копка, постройка, фантом.
const C_DIG: Color = Color(1.0, 0.72, 0.32)
const C_BUILD: Color = Color(0.45, 0.9, 1.0)
const C_FOE: Color = Color(1.0, 0.4, 0.4)
const C_PICK: Color = Color(1.0, 0.84, 0.36)
## Короткий тап держит клавишу хотя бы столько физических кадров: нажатие и
## отпускание в одном кадре иначе прошли бы мимо Player.
const PULSE_FRAMES: int = 3
## Палец по миру начинает копать и строить через столько физических кадров (~67 мс):
## успеет лечь второй палец щипка, и щипок ничего не копнёт.
const PINCH_WAIT: int = 4
## Сколько физических кадров тап «свежий» (~0,33 с): пока он такой, он отбивает
## звёздочку ниндзя (star_target). Палец, который давно держит клетку, сам её не отбивает.
const STAR_TAP_FRAMES: int = 20
## Длина ключа видимого состояния (см. _fill_key).
const KEY_LEN: int = 20
## Без касания столько секунд — контролы гаснут. Касание сбрасывает отсчёт.
const AUTO_HIDE_SEC: float = 15.0
## Плавное гашение и появление, с. Пока идёт fade, ввод ещё жив: палец, лёгший
## в последнюю четверть секунды, не теряется.
const FADE_SEC: float = 0.25

## Подпись кнопки паузы: это же слово называют подсказки о навыках.
const MENU_CAPTION: String = "меню"   # i18n: таблица
const BAG_CAPTION: String = "рюкзак"   # i18n: таблица
## Как часто звезда рюкзака пересчитывает рейсы червей, мс (рыбки и навыки — сразу, по Profile.rev).
const STAR_AGE_MS: int = 500

## Кнопки: id, клавиша шва (0 — действие без клавиши), подпись крупно и мелко.
## Раскладка — в _layout(). Буква остаётся только там, где на неё ссылается подсказка
## («[E] — открыть»). Рюкзак, дневник и импульс — картинкой: буквы I, J и Q
## ребёнку на телефоне ничего не говорят (аудит интерфейса, docs/audit-2026-12.md § 9).
## Подписи — русские ключи: на языке игрока их рисует _draw_buttons (tr). Справка «Управление»
## (ControlsHelp) называет кнопки этими же словами — в переводе они должны совпадать.
# i18n: таблица
const BUTTONS: Array = [
	{"id": "jump", "key": KEY_SPACE, "glyph": "", "cap": "прыжок"},
	{"id": "run", "key": KEY_SHIFT, "glyph": "", "cap": "бег"},
	{"id": "e", "key": KEY_E, "glyph": "E", "cap": "действие"},   # подпись — по цели (_e_cap)
	{"id": "q", "key": KEY_Q, "glyph": "", "cap": "импульс"},
	{"id": "inv", "key": 0, "glyph": "", "cap": BAG_CAPTION},
	{"id": "journal", "key": 0, "glyph": "", "cap": "журнал"},
	{"id": "build", "key": 0, "glyph": "", "cap": "копать"},   # подпись — по режиму (#149)
	{"id": "g", "key": KEY_G, "glyph": "G", "cap": "перекличка"},   # только в сети (rollcall_shown)
	{"id": "pause", "key": 0, "glyph": "", "cap": MENU_CAPTION},   # #119: ESC на телефоне
	{"id": "fw", "key": KEY_F, "glyph": "", "cap": "ракета"},   # фейерверк: только с ним в рюкзаке
	{"id": "chat", "key": 0, "glyph": "", "cap": "чат"},   # чат: только в сети с товарищами (chat_shown)
	{"id": "pick", "key": 0, "glyph": "", "cap": "забрать"},   # только у своей постройки (_pick_ready)
	# Мастерская (ADR-011, этап М2): только в режиме «креатив». Стоят в ряду «импульса», на
	# местах G и чата, — те бывают только в сети, а мастерская — одиночная игра.
	{"id": "fly", "key": 0, "glyph": "", "cap": "полёт"},     # взлететь и сесть (на ПК — прыжок дважды)
	{"id": "clock", "key": 0, "glyph": "", "cap": "время"},   # часы: идут сами, утро, день, ночь (на ПК — T)
	# Редактор карты (этап М5): котик гуляет по карте мастерской («пройтись котиком») — кнопка
	# возвращает редактор. Стоит на месте «импульса»: теней в мастерской нет, оглушать некого.
	{"id": "edit", "key": 0, "glyph": "", "cap": "редактор"},   # на ПК — C
]

## Включено ли сенсорное управление (видно и читает касания).
var enabled: bool = false
## Режим «строить»: тап по миру ставит предмет (ПКМ), а не копает.
var build_mode: bool = false
## Клетка, по которой сейчас работает палец по миру (умный прицел, #149); NO_CELL — цели нет.
var aim_cell: Vector2i = NO_CELL
## Цель — фантом (бьём его), а не клетка.
var aim_foe: bool = false
## Цель — летящая звёздочка ниндзя: тап отбивает её взмахом, и в режиме «строить» тоже.
var aim_star: bool = false
## Цель — постройка, которую тап в режиме «копать» поворачивает (зеркало без действия E, #1418):
## поворот на отпускании, как в «строить».
var aim_turn: bool = false
## Цель — растение под пальцем (рубим, пока держишь); null — нет. Рамка — по кроне.
var aim_plant: Plant = null
## Бег защёлкой: тап — бежать, ещё тап — идти. Держать кнопку и джойстик
## одновременно неудобно.
var run_latched: bool = false

## Центры и радиусы кнопок по id (_layout).
var btn_center: Dictionary = {}
var btn_radius: Dictionary = {}
var stick_center: Vector2 = Vector2.ZERO
var stick_radius: float = STICK_R
## Отклонение джойстика, длина ≤ 1.
var stick_vec: Vector2 = Vector2.ZERO

## Кнопки и круг джойстика. Каждый круг, дуга и многоугольник заводят по буферу в видеопамяти,
## поэтому слой перерисовывается, только когда сменился вид кнопки, а не на каждом движении пальца.
## Всё, что меняется каждый кадр, — в своих слоях, детях этого: прозрачность у них общая.
var _pad: Control = null
var _aim_pad: Control = null    ## рамка клетки и кольцо радиуса; под кнопками
var _knob: Control = null       ## ручка джойстика: нарисована один раз, ездит положением
var _arc_pad: Control = null    ## дуги заряда Q и удержания E
var _knob_held: bool = false
## Сколько раз рисовался слой кнопок (сценарий touch_pad_paint).
var pad_paints: int = 0
var _layout_size: Vector2 = Vector2.ZERO
## Размер интерфейса, под который посчитана раскладка (UI.ui_scale).
var _layout_ui: float = 1.0
## Отступы safe-area в px канваса, под которые посчитана раскладка.
var _layout_insets: Vector4 = Vector4.ZERO
## Строк плашки команды, под которые сдвинута правая колонка (_team_rows; 0 — плашки нет).
var _layout_team: int = 0
## В раскладке есть место под кнопку «чат» (сеть с товарищами).
var _layout_chat: bool = false
## В раскладке есть кнопки мастерской («полёт», «время»): режим — на момент раскладки.
var _layout_creative: bool = false
## NetTeam (без типа — цикл зависимостей, как в HUD); ищется только в сети.
var _team: Node = null
var _k: float = 1.0
## Пальцы на экране: индекс -> {"kind": "stick"|"btn"|"world"|"hotbar"|"none", "id": String}.
var _fingers: Dictionary = {}
var _stick_finger: int = -1
var _world_finger: int = -1
var _world_screen: Vector2 = Vector2.ZERO
## Где палец последний раз трогал мир — точка мира, а не экрана; INF — ещё не трогал. Прицел стоит
## тут, пока палец на кнопке и пока пальцев нет (_rest_point).
var _world_rest: Vector2 = Vector2.INF
## Последней двигали настоящую мышь (планшет с мышью), а не палец: без пальцев прицел — у курсора.
var _real_mouse: bool = false
## Клетка под пальцем по миру: сменилась — прицел начинается заново.
var _world_cell: Vector2i = NO_CELL
## Допуск «мимо клетки» ещё действует: после первой выкопанной клетки копаем только
## строго по лучу к пальцу — удержание не уходит за палец.
var _world_loose: bool = true
## Постройка по этому касанию сделана — ждём, пока палец уйдёт на другую клетку.
var _world_spent: bool = false
## Тап по клетке призрака схемы сам включил «строить» (в лапе было не то): блок не
## встал — режим возвращается к «копать», иначе следующий тап по породе молчал бы.
var _ghost_armed: bool = false
## Постройка, по которой тапнули «использовать»: прицел остаётся на ней, пока герой рядом
## и не тапнул по миру в другом месте. Сундук открыли и закрыли — плашка и кнопка «забрать»
## говорят о нём же, а не о ближайшей постройке по соседству (_use_aim).
var _use_cell: Vector2i = NO_CELL
## Забор плашкой у клиента сети: столько кадров держим X шва над клеткой _x_cell —
## машину снимает прокси на хосте, сам клиент её снять не может.
var _x_pulse: int = 0
var _x_cell: Vector2i = NO_CELL
## У клиента забор плашкой — два коротких нажатия X с паузой, пока хост не ответит (снял
## машину или сказал, почему нельзя), но не дольше X_PULSE_NET кадров. Одного нажатия в
## три-четыре кадра хватало не всегда: пакет ввода мог потеряться или прийти раньше прицела,
## и тап по «Забрать» молчал (сетевой сценарий mp_pickup падал через раз, декабрь 2026).
const X_PULSE_NET: int = 36
const X_PRESS: int = 6
const X_AGAIN: int = 20
var _x_notes: int = 0
## X шва — про могилку (перенос, Graves): в клетке _x_cell постройки нет, ответ хоста — только
## его строка; нажатие одно — второе поставило бы могилку обратно, едва она оказалась в лапах.
var _x_grave: bool = false
## «Использовать» (docs/kids-controls.md): палец лёг на вещь с действием E — сундук, дверь,
## жителя — или на значок «E» над ней. Это E: одно нажатие за игрока, а на терминале и
## ядре — пока держат палец (Player.use_begin / use_end). Сколько раз так было — сценариям.
var use_taps: int = 0
## Кадров до того, как палец по миру начнёт работать (PINCH_WAIT).
var _world_wait: int = 0
## Короткий тап отпущен до конца ожидания: столько кадров он ещё работает по _world_screen.
var _world_ghost: int = 0
## Кадр, в котором палец лёг на открытое окно. Клик, эмулированный из касания, движок
## раздаёт раньше самого касания: окно от него могло закрыться (кнопка «закрыть»), и
## касание, пришедшее следом, легло бы уже на мир или на кнопку слоя под окном.
var _modal_tap_frame: int = -1
## Сколько кадров тап по миру ещё «свежий» (STAR_TAP_FRAMES) и взял ли он уже звёздочку:
## тогда клетку под пальцем этот тап не копает и не застраивает.
var _world_fresh: int = 0
var _star_swung: bool = false
## Щипок: пальцы (−1 — щипка нет), расстояние между ними и зум в начале.
var _pinch_a: int = -1
var _pinch_b: int = -1
var _pinch_dist: float = 1.0
var _pinch_zoom: float = ViewZoom.DEFAULT
## Мировая точка цели для шва (центр клетки или фантом) и направление ленты или
## манипулятора под прицелом (поворот — один на касание; -1 — не они).
var _aim_point: Vector2 = Vector2.ZERO
var _aim_dir: int = -1
## Пальцев на кнопке (id -> int) и оставшиеся кадры короткого нажатия (id -> int).
var _btn_hold: Dictionary = {}
var _btn_pulse: Dictionary = {}
## Секунды без касания. AUTO_HIDE_SEC — пора гаснуть. Пока палец на стике или
## кнопке, отсчёт стоит на нуле.
var idle_sec: float = 0.0
## 1 — контролы видны, 0 — скрыты. Между — плавное гашение или появление.
var controls_alpha: float = 1.0
## Контролы погасли и ввод выключен. Касание экрана их вернёт. Тап по месту
## кнопки срабатывает сразу (#310); тап по пустому месту только возвращает.
var controls_hidden: bool = false
## Следующее касание возвращает контролы. Кнопку под пальцем оно же и жмёт.
var reveal_armed: bool = false
## Состояние шва: живут всё время, меняются только значения — без аллокаций.
var _keys: Dictionary = {}
var _mbtn: Dictionary = {MOUSE_BUTTON_LEFT: false, MOUSE_BUTTON_RIGHT: false}
var _key: PackedInt32Array = PackedInt32Array()
var _last_key: PackedInt32Array = PackedInt32Array()
## Последний ключ без ячеек, которые живут в своих слоях (_look_key).
var _last_look: PackedInt32Array = PackedInt32Array()


func _ready() -> void:
	layer = LAYER
	name = "TouchControls"
	add_to_group("touch_controls")
	# Пауза ставит дерево на paused. Отсчёт бездействия и fade должны дотикать,
	# иначе контролы зависнут полупрозрачными, пока меню открыто.
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -10   # шов заполняем до Player._physics_process
	_key.resize(KEY_LEN)
	for b in BUTTONS:
		if int(b["key"]) != 0:
			_keys[int(b["key"])] = false
	for k in [KEY_A, KEY_D, KEY_W, KEY_S]:
		_keys[k] = false
	_pad = _layer_on(self, _draw_pad)
	_aim_pad = _layer_on(_pad, _draw_aim_layer)
	_aim_pad.show_behind_parent = true
	_arc_pad = _layer_on(_pad, _draw_arcs)
	_knob = _layer_on(_pad, _draw_knob)
	# --touch до разделителя -- (снимок HUD через --script) попадает в engine args,
	# после -- в user args. Читаем оба, иначе плашка на кадре не включается.
	var forced: bool = OS.get_cmdline_user_args().has("--touch") or OS.get_cmdline_args().has("--touch")
	var touch: bool = DisplayServer.is_touchscreen_available()
	if forced and not touch:
		# Проверка на ПК: ЛКМ шлёт касание — кнопки и джойстик жмутся мышью.
		Input.emulate_touch_from_mouse = true
	set_enabled(touch or forced)


func _layer_on(parent: Node, painter: Callable) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.draw.connect(painter)
	return c


## Перерисовать все слои: сменились раскладка, вид кнопок или показ.
func _repaint() -> void:
	_pad.queue_redraw()
	_aim_pad.queue_redraw()
	_arc_pad.queue_redraw()
	_knob.queue_redraw()


## Включить или выключить сенсорное управление (сценарии включают его сами).
func set_enabled(on: bool) -> void:
	enabled = on
	UI.touch_on = on   # подсказки HUD — про тапы, а не про ЛКМ и ПКМ
	visible = on
	set_process(on)
	set_physics_process(on)
	set_process_input(on)
	release_all()
	_show_controls()
	var p: Player = _player()
	if p != null:
		p.touch_input = {"keys": _keys} if on else {}
	if on:
		_relayout()


## Контролы видны и принимают ввод (не погасли по бездействию).
func controls_shown() -> bool:
	return enabled and not controls_hidden and controls_alpha > 0.0


## Вернуть контролы сразу: альфа 1, отсчёт бездействия с нуля, ввод включён.
func _show_controls() -> void:
	idle_sec = 0.0
	controls_alpha = 1.0
	controls_hidden = false
	reveal_armed = false
	if _pad != null:
		_pad.modulate = Color(1, 1, 1, 1)
		_repaint()


## Погасить до конца: альфа 0, ввод выключен, следующее касание вернёт.
func _hide_controls() -> void:
	controls_alpha = 0.0
	controls_hidden = true
	reveal_armed = true
	release_all()
	if _pad != null:
		_pad.modulate = Color(1, 1, 1, 0)


## Отпустить все пальцы: смерть, пауза приложения, выключение.
func release_all() -> void:
	_fingers.clear()
	_btn_hold.clear()
	_btn_pulse.clear()
	_stick_finger = -1
	_world_finger = -1
	_world_ghost = 0
	_pinch_a = -1
	_pinch_b = -1
	aim_cell = NO_CELL
	aim_foe = false
	aim_star = false
	aim_turn = false
	_world_fresh = 0
	_star_swung = false
	aim_plant = null
	stick_vec = Vector2.ZERO
	for k in _keys:
		_keys[k] = false
	_use_cell = NO_CELL
	# Где палец последний раз коснулся мира — тоже палец: прицел стоит туда (_rest_point). Не
	# сбрасывали — касание переживало смерть, паузу и смену мира: после перелёта E у опоры канатки
	# целилась в рычаг рядом, куда палец тапал в другом мире, а плашка звала гондолу.
	_world_rest = Vector2.INF
	var p: Player = _player()
	if p != null:
		p.use_end()
		p.touch_input.erase("mouse_buttons")
		p.touch_input.erase("mouse")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		release_all()


func _player() -> Player:
	var p = Game.player
	if p == null or not is_instance_valid(p):
		return null
	return p


## Управление сейчас работает: герой жив, забег идёт. Автоскрытие сюда не входит:
## рисунок и условные Q/пауза живут как раньше, ввод глушит controls_hidden.
func _active() -> bool:
	var p: Player = _player()
	# В редакторе карты (ADR-011, этап М5) котика нет: джойстика и кнопок тоже — там своя панель.
	return enabled and p != null and not p.dead and Game.state == Game.State.PLAYING and not Game.editing \
			and not flight_screen()


## Тесты: 1 — «идёт полёт», 0 — «нет», −1 — как у котолёта.
var force_flight: int = -1


## Экран полёта котолёта (FlightFx, #1485): мир под звёздами, котик сидит в кабине — джойстика и
## кнопок нет, касания не жмут (прохождение на телефоне: кнопки висели поверх космоса). На отсчёте
## кнопки на месте: из кабины можно выскочить, и отсчёт отменится.
func flight_screen() -> bool:
	if force_flight >= 0:
		return force_flight == 1
	var v = Game.voyage
	return v != null and is_instance_valid(v) and bool(v.sees_flight())


## Открыто окно, которое забирает ввод, или экран финала/смерти. Пока так —
## контролы не гаснут: I и J в инвентаре и журнале ещё нужны, пауза глушит
## кнопки сама (_shown), а финал живёт выше и тап по нему не наш.
func _modal_open() -> bool:
	if UI.blocking():
		return true
	var sc: Node = get_tree().current_scene if get_tree() != null else null
	if sc == null:
		return false
	var end: Node = sc.get("end_screen")
	return end != null and is_instance_valid(end) and bool(end.visible)


# ------------------------------------------------------------------ РАСКЛАДКА

## Кнопка переклички G есть: сетевая игра и в ней есть товарищи.
func rollcall_shown() -> bool:
	return Net.is_online() and Game.players.size() > 1


## Кнопка «чат» есть: сетевая игра с товарищами и чат не выключен хозяином игры или
## настройкой устройства (docs/chat.md). На телефоне она — единственный вход в чат.
func chat_shown() -> bool:
	return rollcall_shown() and NetChat.closed_reason() == ""


## Идёт перекличка (кнопка G подсвечена: тап — ответить).
func _rollcall_on() -> bool:
	if not rollcall_shown():
		return false
	if _team == null or not is_instance_valid(_team):
		_team = get_tree().get_first_node_in_group("net_team")
	return _team != null and bool(_team.call("rollcall_on"))


## Товарищей на плашке команды HUD (её рисует HUD при игроках > 1): 0 — плашки нет.
## force_team_rows >= 0 — подстановка теста (headless сети не поднимает).
func _team_rows() -> int:
	if force_team_rows >= 0:
		return force_team_rows
	return mini(Game.players.size() - 1, HUD.TEAM_MAX) if Game.players.size() > 1 else 0


## Кнопку видно и она жмётся: G — только в сети, при открытом окне — ни одной.
## Q на месте всегда: перезарядка — дуга, не дырка. Клавишу Q на ПК читает
## Player._key из Input — видимость кнопки её не глушит.
func _shown(id: String, blocking: bool) -> bool:
	if UI.pause != null and UI.pause.visible:
		return false   # #119: в паузе — только её панель
	if blocking:
		# Открыто окно: оно занимает весь экран и закрывается своей кнопкой в шапке
		# («закрыть», ×) или «Назад» телефона. Круглые кнопки лежали бы поверх его строк.
		return false
	if id == "fw":
		return _fw_ready()
	if id == "pick":
		return _pick_ready()
	if id == "chat":
		return btn_center.has("chat") and chat_shown()
	if id == "fly" or id == "clock":
		return Game.creative and btn_center.has(id)   # кнопки мастерской
	if id == "edit":
		return MapEditor.waiting() and btn_center.has(id)   # котик гуляет по карте из редактора
	if id == "q" and MapEditor.waiting():
		return false   # на месте «импульса» — «редактор»
	return id != "g" or rollcall_shown()


## Кнопка «ракета»: фейерверк в рюкзаке. С элитрами — рывок вверх, без них — салют.
func _fw_ready() -> bool:
	var p: Player = _player()
	return p != null and p.inv != null and p.inv.count_of(IDs.I.FIREWORK) > 0


## Кнопка «забрать»: герой у своей постройки, которую можно снять, — то же условие, что
## делает плашку над хотбаром кнопкой «Забрать» (HUD). На компьютере для этого есть клавиша X;
## на телефоне была только плашка — строка высотой в два миллиметра (отзыв: «непонятно, как
## забирать»). Круглая кнопка — размером с [E] и рядом с ней.
func _pick_ready() -> bool:
	var hud: HUD = UI.hud
	return hud != null and is_instance_valid(hud) and hud._plate_is_pickup()


## Импульс готов; птичке отдаём сырой Q, чтобы удержание не сбрасывало ещё один плюх.
## Кнопку рисуем и на перезарядке — иначе дуга не видна.
func _q_ready() -> bool:
	var p: Player = _player()
	return p != null and (p.bird_splash_mode() or p.emp_cd <= 0.0)


## Множитель раскладки, заданный тестом (> 0): окно headless — 64×64 px, по нему dpi не посчитать.
var force_k: float = 0.0
## Отступы safe-area, заданные тестом (лево, верх, право, низ), px канваса. Отрицательное —
## читать DisplayServer. На desktop/headless безопасная область = весь экран.
var force_insets: Vector4 = Vector4(-1, -1, -1, -1)
## Строк плашки команды, заданных тестом. Отрицательное — считать по Game.players.
var force_team_rows: int = -1


## Множитель раскладки: кнопка не меньше MIN_MM на экране этого устройства.
func _scale() -> float:
	if force_k > 0.0:
		return force_k
	var dpi: int = DisplayServer.screen_get_dpi()
	var win: Vector2i = get_window().size
	var vp: Vector2 = get_viewport().get_visible_rect().size
	if dpi <= 0 or win.y <= 0 or vp.y <= 0.0:
		return 1.0
	var px_per_mm: float = float(dpi) / 25.4 * vp.y / float(win.y)
	return clampf(MIN_MM * px_per_mm / (BTN_R * 2.0), 1.0, 1.6)


func _relayout() -> void:
	_layout_size = get_viewport().get_visible_rect().size
	_layout_ui = UI.ui_scale
	_layout_team = _team_rows()
	_layout_chat = rollcall_shown()
	_layout_creative = Game.creative
	_layout_insets = safe_insets(_layout_size)
	_layout(_layout_size)
	_repaint()


## Портрет — как HUD._compute_layout: тач и высота > 1.2 ширины. Иначе ландшафт.
func _portrait(sz: Vector2) -> bool:
	return UI.touch_portrait(sz)


## Отступы safe-area в px канваса контрола: (лево, верх, право, низ).
## DisplayServer.get_display_safe_area() — экранные пиксели. В те же единицы
## канваса: (окно / экран) × (канвас / окно) = канвас / экран — окно сокращается,
## доли выреза от экрана переносятся на холст. На desktop/headless безопасная
## область = весь экран — отступы нулевые. Тест подставляет force_insets.
func safe_insets(canvas: Vector2) -> Vector4:
	if force_insets.x >= 0.0:
		return force_insets
	var screen: Vector2i = DisplayServer.screen_get_size()
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	if screen.x <= 0 or screen.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0:
		return Vector4.ZERO
	var win: Vector2i = DisplayServer.window_get_size()
	if win.x <= 0 or win.y <= 0:
		win = get_window().size
	if win.x <= 0 or win.y <= 0 or canvas.x <= 0.0 or canvas.y <= 0.0:
		return Vector4.ZERO
	# Экранные px → px окна (окно может быть меньше экрана), затем → px канваса.
	var to_canvas: Vector2 = Vector2(canvas.x / float(win.x), canvas.y / float(win.y))
	var win_over_screen: Vector2 = Vector2(float(win.x) / float(screen.x), float(win.y) / float(screen.y))
	var s: Vector2 = win_over_screen * to_canvas
	var left: float = maxf(0.0, float(safe.position.x) * s.x)
	var top: float = maxf(0.0, float(safe.position.y) * s.y)
	var right: float = maxf(0.0, float(screen.x - safe.end.x) * s.x)
	var bottom: float = maxf(0.0, float(screen.y - safe.end.y) * s.y)
	# Вырез больше канваса — не сдвигаем элементы за противоположный край.
	if left + right >= canvas.x:
		left = 0.0
		right = 0.0
	if top + bottom >= canvas.y:
		top = 0.0
		bottom = 0.0
	return Vector4(left, top, right, bottom)


func _layout(sz: Vector2) -> void:
	_k = _scale()
	var r: float = BTN_R * _k
	var jr: float = JUMP_R * _k
	var m: float = 24.0 * _k
	var g: float = 14.0 * _k
	var inset: Vector4 = safe_insets(sz)
	_layout_insets = inset
	stick_radius = STICK_R * _k
	var left: float = inset.x
	var top_in: float = inset.y
	var right: float = inset.z
	var bottom: float = inset.w
	if _portrait(sz):
		_layout_portrait(sz, r, m, g, left, top_in, right, bottom)
		return
	# Ландшафт. «копать»/«строить» — в ряду боя, не над стиком. Отступы нулевые
	# на desktop — колонка I/J/паузы на прежних местах.
	stick_center = Vector2(left + m + 10.0 * _k + stick_radius, sz.y - bottom - m - stick_radius)
	var jump: Vector2 = Vector2(sz.x - right - m - jr, sz.y - bottom - m - jr)
	var run: Vector2 = Vector2(jump.x - jr - g - r, sz.y - bottom - m - r)
	# Под миникартой HUD (HUD.right_column_bottom без товарищей) — I и J, под I — Q. G
	# (перекличка, только в сети) и чат стоят в ряду Q, слева от неё.
	# 126 — прежний якорь под миникартой; вырез только поднимает его, не опускает.
	# Места под плашку команды здесь нет: на телефоне HUD её не рисует (HUD._compute_layout —
	# только без тача). Раньше оно оставалось: с тремя товарищами при интерфейсе 250 % ряд
	# меню опускался на 220 px, упирался в прыжок, а ряд Q ложился на ряд боя.
	var top: float = maxf(126.0, top_in + m + r)
	top = maxf(top, HUD.right_column_bottom(sz.x / UI.ui_scale, 0) * UI.ui_scale + 8.0)
	var inv: Vector2 = Vector2(sz.x - right - m - r, top + r)
	var step: float = 2.0 * r + g
	var q: Vector2 = Vector2(inv.x, inv.y + step)
	# Нижняя треть экрана — место HUD: цель с кнопкой «?», плашка, хотбар. Колонка меню и
	# ряда Q туда не заходит, пока её можно поднять — не выше миникарты и суток телефона
	# (HUD.touch_strip_bottom) и выреза. С чатом и G ряд Q тянется влево до середины экрана,
	# и его круги садились на «?» у цели. На мониторе (100 %) колонка и так выше трети.
	var column: float = r + step + r * BTN_GRAB
	var roof: float = maxf(top_in + m + r, HUD.touch_strip_bottom() * UI.ui_scale + 8.0)
	var lifted: float = maxf(minf(top, sz.y * HUD.TOUCH_BAND - column), minf(top, roof))
	if lifted < top:
		top = lifted
		inv = Vector2(inv.x, top + r)
		q = Vector2(inv.x, inv.y + step)
	var e: Vector2 = Vector2(run.x - step, run.y)
	# «копать»/«строить» — четвёртая кнопка ряда боя, слева от E, размером с прыжок.
	# Над стиком её круг захвата пересекал джойстик (зазор около −10 px при k=1).
	# Центры I/J/паузы и Q/G не трогаем: сценарий стережёт колонку I.
	var build: Vector2 = Vector2(e.x - r - g - jr, e.y)
	# «ракета» — над прыжком: в полёте большой палец уже там. На низком экране телефона
	# ряд Q спускается к прыжку, и «ракета» ложилась на «импульс»: тогда она встаёт
	# в ряд Q рядом с «импульсом», а G и чат сдвигаются на место левее.
	var fw: Vector2 = Vector2(jump.x, jump.y - jr - g - r)
	var row_x: float = q.x
	if fw.y - r < q.y + r + g * 0.5:
		fw = Vector2(q.x - step, q.y)
		row_x = fw.x
	var gg: Vector2 = Vector2(row_x - step, q.y)
	btn_center = {
		"jump": jump,
		"run": run,
		"e": e,
		"inv": inv,
		"journal": Vector2(inv.x - step, inv.y),
		"pause": Vector2(inv.x - 2.0 * step, inv.y),   # #119
		"q": q,
		"g": gg,
		"build": build,
		"fw": fw,
		# «забрать» — над стиком, вплотную к его захвату. Рядом с E круга нет: на низком экране
		# ряд Q стоит прямо над рядом боя, и кнопка ложилась на него. Слева над стиком
		# пусто на любом экране. Видна только у своей постройки (_pick_ready).
		"pick": Vector2(stick_center.x, stick_center.y - stick_radius * STICK_GRAB - r * BTN_GRAB - 4.0 * _k),
	}
	# «чат» — в ряду Q и G, слева от G. Только в сети с товарищами: в одиночной игре
	# кнопки нет и в раскладке, HUD её место не обходит.
	if _layout_chat:
		btn_center["chat"] = Vector2((btn_center["g"] as Vector2).x - step, q.y)
	if _layout_creative:
		# Мастерская: «полёт» — на месте G, «время» — на месте чата.
		btn_center["fly"] = gg
		btn_center["clock"] = Vector2(gg.x - step, q.y)
		btn_center["edit"] = q   # «редактор» — на месте «импульса» (видна, пока котик гуляет по карте)
	btn_radius = {}
	for id in btn_center:
		btn_radius[id] = jr if id == "jump" or id == "build" else r


## Портрет: стик слева внизу, действия справа внизу, меню/пауза сверху справа.
## Ряд меню — под правым столбцом HUD: миникарта и, в сети, плашка команды
## (HUD.right_column_bottom). Нижний ряд — выше полосы хотбара (хотбар сидит
## над верхом стика/кнопок). Q и G — справа, ниже карточки «Сейчас» (HUD кладёт
## её под ряд меню): слева накрыли бы карточку, над стиком — полосу хотбара.
func _layout_portrait(sz: Vector2, r: float, m: float, g: float,
		left: float, top_in: float, right: float, bottom: float) -> void:
	var step: float = 2.0 * r + g
	var k: float = maxf(_k, (sz.x - left - right) * PORTRAIT_STICK_WIDTH / (2.0 * STICK_R))
	stick_radius = STICK_R * k
	var margin: float = 24.0 * k
	var action_r: float = BTN_R * k
	var jump_r: float = JUMP_R * k
	var action_step: float = jump_r + 14.0 * k + action_r
	stick_center = Vector2(left + margin + 10.0 * k + stick_radius, sz.y - bottom - margin - stick_radius)
	var jump: Vector2 = Vector2(sz.x - right - margin - jump_r, sz.y - bottom - margin - jump_r)
	var run: Vector2 = jump - Vector2(0, action_step)
	var e: Vector2 = jump - Vector2(action_step, 0)
	var build: Vector2 = Vector2(e.x, run.y)
	# Меню / журнал / инвентарь — правый верх, под вырезом и под правым столбцом
	# HUD (миникарта, плашка команды: HUD.right_column_bottom — как ландшафт).
	# При нуле товарищей низ столбца = низ миникарты, ряд не сдвигается. Карточка
	# задания опускается под этот ряд сама.
	var col_bottom: float = HUD.right_column_bottom(sz.x / UI.ui_scale, _layout_team) * UI.ui_scale
	var row_y: float = maxf(top_in + m + r, col_bottom + 8.0 + r)
	var inv: Vector2 = Vector2(sz.x - right - m - r, row_y)
	var journal: Vector2 = Vector2(inv.x - step, row_y)
	var pause: Vector2 = Vector2(inv.x - 2.0 * step, row_y)
	# Q и G — правый край, ниже карточки «Сейчас». HUD опускает её под ряд
	# pause/journal/inv (низ круга + 4 лог. px, высота CARD_H_TOUCH) и сам
	# этот ряд не двигает. Сразу под кругами кнопки накрыли бы карточку.
	var card_end: float = row_y + r + (4.0 + HUD.CARD_H_TOUCH) * UI.ui_scale
	var q: Vector2 = Vector2(inv.x, card_end + 8.0 * UI.ui_scale + r)
	var gg: Vector2 = Vector2(journal.x, q.y)
	btn_center = {
		"jump": jump,
		"run": run,
		"e": e,
		"inv": inv,
		"journal": journal,
		"pause": pause,
		"q": q,
		"g": gg,
		"build": build,
		# «ракета» — слева от E в нижнем ряду: выше — полоса хотбара.
		"fw": Vector2(e.x - (2.0 * action_r + 14.0 * k), e.y),
		# «забрать» — над «ракетой», слева от «копать»: в том же блоке под большим пальцем.
		"pick": Vector2(e.x - (2.0 * action_r + 14.0 * k), run.y),
	}
	if _layout_chat:
		btn_center["chat"] = Vector2(gg.x - step, q.y)   # слева от G, в том же ряду
	if _layout_creative:
		btn_center["fly"] = gg                             # мастерская: на месте G
		btn_center["clock"] = Vector2(gg.x - step, q.y)    # и чата
		btn_center["edit"] = q                             # «редактор» — на месте «импульса»
	btn_radius = {}
	for id in btn_center:
		btn_radius[id] = r
	for id in ["build", "e", "run", "fw", "pick"]:
		btn_radius[id] = action_r
	btn_radius["jump"] = jump_r


## Что под пальцем: "stick", id кнопки или "". При открытой панели живы только I и J,
## G — только в сети (_shown). Погасшие контролы палец не ловят: альфа 0 — control_at пуст.
## Первое касание после простоя сначала возвращает их (_input), потом спрашивает.
func control_at(pos: Vector2) -> String:
	if controls_hidden or controls_alpha <= 0.0:
		return ""
	return _hit_shown(pos)


## Геометрия кнопки или стика, без проверки альфы.
func _hit_shown(pos: Vector2) -> String:
	var blocking: bool = UI.blocking()
	var best: String = ""
	var best_d: float = INF
	for id in btn_center:
		if not _shown(id, blocking):
			continue
		var d: float = pos.distance_to(btn_center[id])
		if d <= float(btn_radius[id]) * BTN_GRAB and d < best_d:
			best = id
			best_d = d
	if best != "":
		return best
	if not blocking and pos.distance_to(stick_center) <= stick_radius * STICK_GRAB:
		return "stick"
	return ""


## Ячейка хотбара под пальцем или -1. Перебираем все слоты хотбара:
## на портрете они в два ряда, прятать крайние нельзя — там дверь и волокно.
## Вещь, которую тап в режиме «строить» пускает в дело, хотя её не ставят: еда (съесть),
## семечко (посадить), лепестки цветка света (вшить нитку в нашивку).
static func taps_use(id: int) -> bool:
	return DB.item_food(id) > 0.0 or World.seed_kind(id) != "" or LightThreads.kind_of(id) != 0


func hotbar_slot_at(pos: Vector2) -> int:
	var hud: HUD = UI.hud
	if hud == null:
		return -1
	var n: int = hud._hotbar_shown()
	for i in n:
		if hud.hotbar_slot_rect(i).grow(2.0).has_point(pos):
			return i
	return -1


# ------------------------------------------------------------------ КАСАНИЯ

func _input(event: InputEvent) -> void:
	if not enabled:
		return
	var eat: bool = false
	if event is InputEventMouse and event.device != InputEvent.DEVICE_ID_EMULATION:
		_real_mouse = not Input.emulate_touch_from_mouse   # с --touch мышь и есть палец
	if event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		_real_mouse = false
		if st.pressed and _modal_tap_frame == Engine.get_process_frames():
			# Этот палец уже отдан окну (его клик пришёл первым, см. ниже). Окно могло от него
			# закрыться — тогда тап по «закрыть» ложился на мир: сбрасывал прицел, рисовал кольцо
			# радиуса, а на экране, где под «закрыть» лежит кнопка «рюкзак», открывал окно снова.
			_modal_tap_frame = -1
			idle_sec = 0.0
			return
		if st.pressed and (reveal_armed or controls_hidden):
			# Первое касание после автоскрытия возвращает контролы — и дальше идёт как
			# обычное: после 15 с ни кнопка (#310), ни джойстик, ни хотбар, ни мир не
			# должны молчать. Контролы уже видны, так что control_at отвечает как всегда.
			_show_controls()
		idle_sec = 0.0
		eat = _finger_down(st.index, st.position) if st.pressed else _finger_up(st.index)
	elif event is InputEventScreenDrag:
		if controls_hidden:
			return
		idle_sec = 0.0
		var sd: InputEventScreenDrag = event
		eat = _finger_move(sd.index, sd.position)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		# Палец лёг на открытое окно: запоминаем до того, как окно получит клик.
		if mb.pressed and mb.device == InputEvent.DEVICE_ID_EMULATION and _modal_open():
			_modal_tap_frame = Engine.get_process_frames()
		# Клик (настоящий или эмулированный из касания) по нашей кнопке — не панелям.
		eat = controls_shown() and _active() and control_at(mb.position) != ""
	if eat:
		get_viewport().set_input_as_handled()


## Палец коснулся экрана. true — касание наше (кнопка, джойстик, хотбар).
func _finger_down(index: int, pos: Vector2) -> bool:
	if not _active() or controls_hidden:
		return false
	var hit: String = control_at(pos)
	if hit == "stick" and _stick_finger < 0:
		_stick_finger = index
		_fingers[index] = {"kind": "stick", "id": ""}
		_set_stick(pos)
		return true
	if hit != "" and hit != "stick":
		_fingers[index] = {"kind": "btn", "id": hit}
		_press(hit)
		return true
	if UI.blocking():
		return false   # тап по панели — панели (эмулированным кликом)
	# Карточка «Сейчас» и остальные плашки HUD не ловят касание (HUD пропускает мышь),
	# но нарисованы поверх мира. Палец, начатый на них, не копает и не ставит.
	var hud: HUD = UI.hud
	if hud != null and hud.covers_screen(pos):
		_fingers[index] = {"kind": "hud", "id": ""}
		# Плашка «Забрать» — кнопка в нижней трети. Тап по миру машину не снимает.
		if hud.has_method("pickup_plate_at") and hud.pickup_plate_at(pos):
			_pickup_from_plate()
		return true
	var slot: int = hotbar_slot_at(pos)
	if slot >= 0:
		var inv: Inventory = _player().inv
		inv.selected = slot
		# Взял блок или машину — строим, остальное — копаем (#149). Еду, семечко и лепестки цветка
		# света «ставят» тоже: тап их ест, сажает и вшивает (Player._do_place). В «копать» тап по
		# миру с яблоком в лапе ничего не делал, а с семечком — копал траву, куда его сажают.
		var st: ItemStack = inv.selected_stack()
		build_mode = not st.is_empty() and (DB.item_place(st.id) != "" or taps_use(st.id))
		_ghost_armed = false   # режим выбрал сам игрок
		_fingers[index] = {"kind": "hotbar", "id": ""}
		return true
	# Палец чуть выше или ниже кнопки «Забрать», в зазоре у карточки цели или хотбара: это
	# тоже она — строка в два миллиметра высотой, и мимо неё тап копал бы землю под героем.
	if hud != null and hud.has_method("pickup_plate_near") and hud.pickup_plate_near(pos):
		_fingers[index] = {"kind": "hud", "id": ""}
		_pickup_from_plate()
		return true
	if _world_finger >= 0 and _pinch_a < 0 and _zoom() != null:
		_pinch_start(index, pos)
		return true
	# Тап по вещи с действием — «использовать»: сундук открывается, житель говорит, дверь
	# открывается. Землю под такой вещью этот палец не копает и блок в неё не ставит.
	if _world_finger < 0 and _pinch_a < 0 and _use_tap(index, pos):
		return false
	# Могилка в лапах (перенос, Graves): тап по миру ставит её, как постройку.
	if _world_finger < 0 and _pinch_a < 0 and _grave_tap(index, pos):
		return false
	if _world_finger < 0 and _pinch_a < 0:
		_use_cell = NO_CELL   # новый тап по миру — новый прицел
		_world_finger = index
		_world_screen = pos
		_world_rest = world_point(pos)
		_world_wait = PINCH_WAIT
		_world_ghost = 0
		_world_fresh = STAR_TAP_FRAMES
		_star_swung = false
		_world_aim_reset(pos)
		aim_cell = NO_CELL   # новый тап не наследует клетку прошлого забора
		_fingers[index] = {"kind": "world", "id": ""}
		_ghost_tap()
	else:
		_fingers[index] = {"kind": "none", "id": ""}
	return false


func _finger_up(index: int) -> bool:
	if not _fingers.has(index):
		return false
	var f: Dictionary = _fingers[index]
	_fingers.erase(index)
	var kind: String = String(f["kind"])
	match kind:
		"stick":
			_stick_finger = -1
			stick_vec = Vector2.ZERO
		"btn":
			var id: String = String(f["id"])
			_btn_hold[id] = maxi(0, int(_btn_hold.get(id, 0)) - 1)
		"world":
			_world_finger = -1
			# Стройка подтверждается отпусканием: короткий тап и удержание
			# одинаково ставят один раз. Копка идёт, пока палец держит клетку,
			# и на отпускании не повторяется. Щипок уже снял этот палец.
			if build_mode and not _world_spent:
				_world_ghost = _tap_frames()
			elif _world_wait > 0 and not build_mode:
				_world_ghost = _tap_frames()   # короткий тап копки: отработает и отпущенный
			elif aim_turn and not build_mode:
				_world_ghost = _tap_frames()   # поворот в «копать» — на отпускании и после удержания
			_world_wait = 0
			if _world_ghost <= 0:
				aim_cell = NO_CELL
				aim_foe = false
		"use":
			var hero: Player = _player()
			if hero != null:
				hero.use_end()
		"pinch":
			var other: int = _pinch_b if index == _pinch_a else _pinch_a
			if _fingers.has(other):
				_fingers[other] = {"kind": "none", "id": ""}   # оставшийся палец не копает
			_pinch_a = -1
			_pinch_b = -1
	return kind == "stick" or kind == "btn" or kind == "hotbar" or kind == "pinch" or kind == "hud"


func _finger_move(index: int, pos: Vector2) -> bool:
	if not _fingers.has(index):
		return false
	var kind: String = String(_fingers[index]["kind"])
	if kind == "stick":
		_set_stick(pos)
	elif kind == "world":
		_world_screen = pos
		if World.world_to_cell(world_point(pos)) != _world_cell:
			_world_aim_reset(pos)   # палец ушёл на другую клетку — прицел заново
	elif kind == "pinch":
		_fingers[index]["pos"] = pos
		_pinch_update()
	return kind == "stick" or kind == "btn" or kind == "hotbar" or kind == "pinch" or kind == "hud"


## Палец лёг в точку экрана pos: если там вещь с действием E — это нажатие E. true — да.
## В режиме «строить» постройку, которую тап поворачивает, он по-прежнему поворачивает — кроме
## помятой или надкушенной, когда в лапе камень: её тап чинит, как и облачко над помятой.
func _use_tap(index: int, pos: Vector2) -> bool:
	var p: Player = _player()
	if p == null:
		return false
	var at: Vector2 = world_point(pos)
	var shown: Vector2 = at
	if p.take_to_mend(at, build_mode):
		_fingers[index] = {"kind": "use", "id": ""}
		return true
	var tg: Dictionary = p.use_target(at, build_mode)
	if tg.is_empty():
		# Значок «E» над вещью — тоже она: дети из Roblox жмут на сам значок. С блоком в лапе
		# в режиме «строить» клетка над вещью нужна стройке — там значок тап не ловит. Кроме
		# помятой: камень в лапе и чинит, и включает «строить», а значок висит над её облачком.
		var hand: ItemStack = p.inv.selected_stack()
		var building: bool = build_mode and not hand.is_empty() and DB.item_place(hand.id) != ""
		var hud: HUD = UI.hud
		if hud == null or not hud.use_key_at(at):
			return false
		tg = p.interact_target()
		var kind: String = String(tg.get("kind", ""))
		if tg.is_empty() or not (Player.USE_TAP.has(kind) or Player.USE_HOLD.has(kind)):
			return false
		if building and not (kind == Player.ET_REPAIR and tg["node"].raid_stopped):
			return false
		at = Vector2(tg["pos"])
	use_taps += 1
	p.use_begin(tg, at, shown)
	# Тапнули по облачку, а прицел — на постройке.
	_world_rest = Vector2(tg["pos"]) if String(tg["kind"]) == Player.ET_REPAIR else at
	_use_cell = Vector2i(tg["cell"]) if tg.get("node") is MachineBase else NO_CELL
	_fingers[index] = {"kind": "use", "id": ""}
	return true


## Прицел остаётся на постройке, по которой тапнули: она на месте и герой до неё дотягивается.
## Ушёл, забрал её или тапнул по миру — прицел снова свободен.
func _use_aim(p: Player) -> bool:
	if _use_cell == NO_CELL:
		return false
	if World.machines.has(_use_cell) and _in_reach(p.global_position, _use_cell):
		return true
	_use_cell = NO_CELL
	p.touch_input.erase("mouse")
	return false


## Прицел, когда палец не на мире: точка мира, где он его тронул последний раз. Её видят и плашка с
## рамкой (пальцев нет), и нажатая кнопка E — цель у них одна. Раньше без пальцев прицел шёл за
## курсором, эмулированным из последнего касания, а под кнопкой вставал в ту точку экрана, где палец
## трогал мир: плашка звала ближний рычаг, а E щёлкала соседний.
func _rest_point() -> Vector2:
	return _world_rest if _world_rest.is_finite() else world_point(Vector2.ZERO)


## Пальцев нет: прицел стоит, где палец оставил его. Настоящей мыши и геймпаду — свой прицел.
func _rest_aim(p: Player) -> void:
	if _real_mouse or GamePad.active:
		p.touch_input.erase("mouse")
	else:
		p.touch_input["mouse"] = _rest_point()


## Сколько кадров отпущенный тап держит кнопку шва. У клиента сети — на кадр дольше:
## пакет ввода уходит через кадр, и три кадра нередко попадали в один-единственный пакет —
## потерялся он в сети, пропал и тап.
func _tap_frames() -> int:
	return PULSE_FRAMES + 1 if Net.is_client() else PULSE_FRAMES


## Палец встал на свободную клетку призрака схемы: это «поставь сюда блок», в каком бы
## режиме ни была кнопка «копать/строить» и что бы ни лежало в лапе. Нужный блок берёт
## сам герой (Player._ghost_step); нет его — он же скажет, чего не хватает.
func _ghost_tap() -> void:
	var e: Dictionary = GhostPlan.cell_entry(_world_cell)
	if e.is_empty() or bool(e["done"]) or bool(e["busy"]) or build_mode:
		return
	build_mode = true
	_ghost_armed = true


## Стройку включил призрак, а в лапе больше нечего ставить (блок не нашёлся или стопка
## кончилась) — режим обратно в «копать». Пока в лапе блоки схемы, «строить» остаётся.
func _ghost_disarm(p: Player) -> void:
	if not _ghost_armed:
		return
	var st: ItemStack = p.inv.selected_stack()
	if st.is_empty() or DB.item_place(st.id) == "":
		build_mode = false
		_ghost_armed = false


## Палец по миру встал на новую клетку: допуск снова действует, постройка снова можно.
func _world_aim_reset(pos: Vector2) -> void:
	_world_cell = World.world_to_cell(world_point(pos))
	_world_loose = true
	_world_spent = false


func _set_stick(pos: Vector2) -> void:
	stick_vec = ((pos - stick_center) / stick_radius).limit_length(1.0)


## Путь в навыки ровно с теми подписями, которые видны на двух кнопках. Ведёт в рюкзак: его открывают
## всё время, и на его кнопке звезда; где в рюкзаке навыков нет (мастерская, глава) — в меню.
static func skills_path() -> String:
	var from: String = MENU_CAPTION if Game.creative or Game.in_mission() else BAG_CAPTION
	return Tr.f("«{меню}» → «{навыки}»", {
		"меню": Tr.s(from), "навыки": Skills.menu_label(),   # i18n: нет
	})


## Нажата кнопка: окна и защёлки — сразу, клавиши шва — пока палец на кнопке.
func _press(id: String) -> void:
	match id:
		"inv":
			UI.toggle_inventory()
		"journal":
			# Хозяйство зовёт (на кнопке счётчик): журнал открывается сразу списком, кто зовёт.
			if farm_asks() > 0 and not UI.journal.visible:
				UI.open_farm_page()
			else:
				UI.toggle_journal()
		"pause":
			UI.toggle_pause()   # #119
		"chat":
			UI.toggle_chat()    # чат по сети (docs/chat.md)
		"run":
			run_latched = not run_latched
		"build":
			build_mode = not build_mode
			_ghost_armed = false   # режим выбрал сам игрок
		"pick":
			# Как тап по плашке «Забрать»: снять постройку под прицелом — и она в лапе.
			_pickup_from_plate()
			_btn_pulse[id] = PULSE_FRAMES
		"fly":
			# Мастерская: взлететь или сложить лапки — то же, что прыжок дважды.
			var flyer: Player = _player()
			if flyer != null:
				flyer.set_flying(not flyer.flying)
		"clock":
			# Мастерская: следующее положение часов; что вышло — строкой в ленту.
			var said: String = Game.cycle_clock()
			if said != "":
				Game.notify(said, Color(1.0, 0.9, 0.6))
		"edit":
			# Котик погулял по карте — назад, в редактор (ADR-011, этап М5).
			if MapEditor.waiting():
				MapEditor.instance.set_cat(false)
		_:
			_btn_hold[id] = int(_btn_hold.get(id, 0)) + 1
			_btn_pulse[id] = PULSE_FRAMES


## Кнопка «нажата» для шва: палец на ней или короткий тап ещё не дожит.
func held(id: String) -> bool:
	return int(_btn_hold.get(id, 0)) > 0 or int(_btn_pulse.get(id, 0)) > 0


## Мировая точка под пальцем (та же формула, что get_global_mouse_position).
func world_point(screen: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screen


# ------------------------------------------------------------------ ЩИПОК

## Зум камеры своего героя или null.
func _zoom() -> ViewZoom:
	var p: Player = _player()
	return p.view_zoom if p != null and p.view_zoom != null and p.view_zoom.allowed() else null


## Второй палец лёг на мир, пока первый там: оба — щипок. Копка и ещё не
## подтверждённая стройка отменяются — материалы и направление машин целы (#310).
func _pinch_start(index: int, pos: Vector2) -> void:
	_pinch_a = _world_finger
	_pinch_b = index
	_fingers[_pinch_a] = {"kind": "pinch", "id": "", "pos": _world_screen}
	_fingers[_pinch_b] = {"kind": "pinch", "id": "", "pos": pos}
	_world_finger = -1
	_world_wait = 0
	_world_ghost = 0
	_world_spent = true
	aim_cell = NO_CELL
	aim_foe = false
	aim_star = false
	aim_turn = false
	_world_fresh = 0
	aim_plant = null
	_aim_dir = -1
	_mbtn[MOUSE_BUTTON_LEFT] = false
	_mbtn[MOUSE_BUTTON_RIGHT] = false
	_pinch_dist = maxf(_world_screen.distance_to(pos), 1.0)
	_pinch_zoom = _zoom().current


## Пальцы щипка сдвинулись: зум — во столько раз, во сколько изменилось расстояние.
func _pinch_update() -> void:
	var z: ViewZoom = _zoom()
	if z == null or not _fingers.has(_pinch_a) or not _fingers.has(_pinch_b):
		return
	var d: float = Vector2(_fingers[_pinch_a]["pos"]).distance_to(Vector2(_fingers[_pinch_b]["pos"]))
	z.set_now(_pinch_zoom * d / _pinch_dist)


# ------------------------------------------------------------------ ШОВ

func _physics_process(delta: float) -> void:
	_tick_autohide(delta)
	var p: Player = _player()
	if p == null:
		return
	if not _active() or controls_hidden:
		if not _fingers.is_empty() or bool(_keys.get(KEY_SHIFT, false)):
			release_all()
		if _active():
			_rest_aim(p)   # кнопки погасли, а плашка всё та же: E после касания — про неё
		return
	if not p.touch_input.has("keys"):
		p.touch_input["keys"] = _keys   # сценарий мог снять шов
	# На лиане палец редко держит джойстик ровно вверх. Пока наклон больше вверх-вниз, чем
	# вбок, котик лезет прямо и с лианы не сходит: раньше 20° в сторону — и он шёл мимо
	# лианы, а с высоты падал (плейтест новичка на телефоне, декабрь 2026). То же — пока котик
	# только берётся за лиану: «вверх и чуть вбок» у неё — «лезть», а не прыжок мимо
	# (Player._liana_grab: «вверх» вместе с «вбок» у земли лиану не хватает).
	var steady: bool = (p.on_liana() or p.liana_here()) and absf(stick_vec.y) > absf(stick_vec.x)
	_keys[KEY_A] = stick_vec.x < -DEAD and not steady
	_keys[KEY_D] = stick_vec.x > DEAD and not steady
	_keys[KEY_W] = stick_vec.y < -STICK_JUMP
	# Джойстик вниз — пике на элитрах (на земле S ничего не делает).
	_keys[KEY_S] = stick_vec.y > STICK_JUMP
	_keys[KEY_SPACE] = held("jump")
	_keys[KEY_SHIFT] = run_latched
	_keys[KEY_E] = held("e")
	# Скрытая кнопка палец не держит и шов не жмёт. Клавиатура идёт мимо: Player._key
	# читает Input, если шов не зажат.
	var blocking: bool = UI.blocking()
	# Импульс ждёт заряд; плюх сам читает фронт кнопки, даже если Q ещё не готов.
	_keys[KEY_Q] = _shown("q", blocking) and held("q") and _q_ready()
	_keys[KEY_G] = held("g")
	_keys[KEY_F] = _shown("fw", blocking) and held("fw")
	for id in _btn_pulse:
		_btn_pulse[id] = maxi(0, int(_btn_pulse[id]) - 1)
	# Забор плашкой в сети: X шва над клеткой машины — пакет ввода донесёт его до хоста.
	# Хост ответил — снял машину или сказал, почему нельзя, — второе нажатие не нужно.
	var x_said: bool = UI.hud != null and UI.hud.notes.size() > _x_notes
	if _x_pulse > 0 and (x_said or (not _x_grave and not World.machines.has(_x_cell))):
		_x_pulse = 0
	var x_phase: int = X_PULSE_NET - _x_pulse
	var x_again: bool = not _x_grave and x_phase >= X_AGAIN and x_phase < X_AGAIN + X_PRESS
	_keys[KEY_X] = _x_pulse > 0 and (x_phase < X_PRESS or x_again)
	if _x_pulse > 0:
		_x_pulse -= 1
		_mbtn[MOUSE_BUTTON_LEFT] = false
		_mbtn[MOUSE_BUTTON_RIGHT] = false
		p.touch_input["mouse_buttons"] = _mbtn
		p.touch_input["mouse"] = World.cell_to_world(_x_cell)
		return
	# «Использовать»: E за игрока жмёт сам герой, и курсор его стоит на вещи. Палец на ней
	# мир не копает и блок не ставит.
	if p.using():
		_mbtn[MOUSE_BUTTON_LEFT] = false
		_mbtn[MOUSE_BUTTON_RIGHT] = false
		p.touch_input["mouse_buttons"] = _mbtn
		return
	# Пока палец на экране, кнопки мыши — только наши: эмулированный клик
	# под джойстиком или кнопкой мир не копает.
	var sticky: bool = _use_aim(p)
	if _fingers.is_empty() and _world_ghost <= 0:
		_ghost_disarm(p)
		p.touch_input.erase("mouse_buttons")
		if sticky:
			p.touch_input["mouse"] = World.cell_to_world(_use_cell)
		else:
			_rest_aim(p)
		return
	var waiting: bool = _world_finger >= 0 and _world_wait > 0
	if waiting:
		_world_wait -= 1   # ждём второй палец щипка: копка пока не идёт
	_world_fresh = maxi(0, _world_fresh - 1)
	# Клетку считаем и в ожидании: иначе после PINCH_WAIT aim_cell остаётся
	# пустым и удержание так и не копает. ЛКМ — только когда ожидание кончилось.
	var world: bool = _world_finger >= 0 or _world_ghost > 0
	if world:
		_update_aim(p)
	if _world_finger >= 0:
		_world_rest = world_point(_world_screen)
	var aimed: bool = world and aim_cell != NO_CELL and not waiting
	# Копка — пока палец на клетке. Стройка — только подтверждение отпусканием
	# (_world_ghost): удержание показывает клетку и стрелку, не тратит стопку.
	# Звёздочку ниндзя тап отбивает взмахом в любом режиме.
	_mbtn[MOUSE_BUTTON_LEFT] = aimed and (aim_star or not build_mode) and not aim_turn
	_mbtn[MOUSE_BUTTON_RIGHT] = aimed and (build_mode or aim_turn) and _world_ghost > 0 and not aim_star
	p.touch_input["mouse_buttons"] = _mbtn
	if aimed:
		p.touch_input["mouse"] = _aim_point
	elif world:
		p.touch_input["mouse"] = world_point(_world_screen)
	elif sticky:
		p.touch_input["mouse"] = World.cell_to_world(_use_cell)
	else:
		p.touch_input["mouse"] = _rest_point()
	if _world_ghost > 0:
		_world_ghost -= 1
		if _world_ghost == 0:
			aim_cell = NO_CELL   # отпущенный тап отработал
			aim_foe = false
			aim_star = false
			aim_turn = false


# ------------------------------------------------------------------ УМНЫЙ ПРИЦЕЛ (#149)

## Цель пальца по миру на этот кадр: aim_cell, aim_foe, aim_star, _aim_point.
func _update_aim(p: Player) -> void:
	# Цель прошлого кадра отработана: выкопана — дальше копаем только строго по лучу;
	# поставлено или повёрнуто — ждём, пока палец уйдёт на другую клетку.
	if aim_cell != NO_CELL and not aim_foe:
		if build_mode and _world_ghost > 0:
			# Трата считается только на подтверждении. Пока палец держит клетку,
			# стрелка показывает будущий поворот — это не «уже повёрнуто».
			var m = World.machines.get(aim_cell)
			if _aim_dir >= 0:
				_world_spent = m == null or int(m.dir) == _aim_dir
			else:
				_world_spent = not p.can_place_at(aim_cell)
		elif not build_mode and not diggable(aim_cell):
			_world_loose = false
	aim_cell = NO_CELL
	aim_foe = false
	aim_star = false
	aim_turn = false
	aim_plant = null
	_aim_dir = -1
	var tap: Vector2 = world_point(_world_screen)
	# Звёздочка ниндзя летит рядом: свежий тап куда угодно по миру — взмах по ней. Пальцем в
	# летящую не попасть, а отбить её — главный способ расколдовать котика (на ПК это ЛКМ
	# по звёздочке). Пока она в досягаемости, тап держит её; отбил — клетку под пальцем
	# этот же тап уже не копает и не застраивает.
	if _world_fresh > 0 or _star_swung:
		var star: Vector2 = star_target(p, tap) if _world_fresh > 0 else Vector2.INF
		if star.is_finite():
			aim_cell = World.world_to_cell(star)
			_aim_point = star
			aim_foe = true
			aim_star = true
			_star_swung = true
			return
		if _star_swung:
			return
	# Удержание стройки только показывает клетку: «уже поставлено» не глушит
	# рамку. Трата — на отпускании, один раз (Player._place_cd и fresh).
	if build_mode and _world_spent and _world_ghost <= 0:
		return
	# Палец на работнике, что стоит у своего места, — тап по его месту: герой подскажет, чем
	# его забрать, а плашка заговорит о нём (Player._aim_cell). Котик заметнее удочки, и тап по
	# нему раньше не делал ничего — или копал пол под ним. С блоком или постройкой в лапе в
	# режиме «строить» клетка под котиком застраивается, как и раньше.
	var hand: ItemStack = p.inv.selected_stack()
	var building: bool = build_mode and not hand.is_empty() and DB.item_place(hand.id) != ""
	if not building and not World.machines.has(World.world_to_cell(tap)):
		var by_cat: Workplace = Workers.place_by_worker(tap)
		if by_cat != null:
			if _world_fresh > 0 and _in_reach(p.global_position, by_cat.cell):
				p._tip_pickup(by_cat.cell)
			return
	# Тап по миру копает или ставит. Свою машину он не забирает: забор —
	# тап по плашке «Забрать» в нижней трети, не по клетке машины.
	var t: Dictionary = place_target(p, tap) if build_mode else dig_target(p, tap, _world_loose)
	if t.is_empty():
		var mc: Vector2i = World.world_to_cell(tap)
		# «Копать»: постройка, которая поворачивается, а тапом не «используется» (зеркало), —
		# тап её поворачивает, как в «строить» (ADR-005 § 8.3: «повернуть зеркало — тап по
		# блоку»). Подсказка главы 2 «Тапни зеркало — оно повернётся» режима не называет, а тап
		# в «копать» раньше уходил в «как забрать» (#1418). Повернёт отпускание, один шаг.
		var here: MachineBase = World.machines.get(mc) as MachineBase
		if not build_mode and here != null and here.can_turn and _in_reach(p.global_position, mc):
			aim_cell = mc
			_aim_point = World.cell_to_world(mc)
			aim_turn = true
			var steps: int = here.turn_steps if here.turn_steps > 1 else 4
			_aim_dir = (here.dir + 1) % steps
			return
		# Тап по своей постройке её не снимает — герой подскажет, чем её забрать
		# (не чаще раза в Player.PICKUP_TIP_GAP с).
		if _world_fresh > 0 and World.machines.has(mc) and _in_reach(p.global_position, mc):
			p._tip_pickup(mc)
		return
	aim_cell = t["cell"]
	_aim_point = t["point"]
	aim_foe = t.has("foe")
	aim_plant = t.get("plant") as Plant
	var turn: MachineBase = World.machines.get(aim_cell) if build_mode else null
	if turn != null and turn.can_turn:
		# Стрелка — куда встанет машина после отпускания, не куда смотрит сейчас.
		var n: int = turn.turn_steps if turn.turn_steps > 1 else 4
		_aim_dir = (turn.dir + 1) % n


## Цель копки для тапа в мировой точке tap: {"cell", "point"[, "foe"]} или {} — копать
## нечего. Фантом рядом с тапом — удар; иначе первая твёрдая по лучу от героя к пальцу;
## иначе (loose) копаемая соседка не дальше AIM_SLOP от тапа — палец промахнулся на полклетки.
func dig_target(p: Player, tap: Vector2, loose: bool) -> Dictionary:
	var from: Vector2 = p.global_position
	# Фантом, потом ночная птица (элитры): тап рядом с ними — удар, а не копка.
	for group in ["phantom", "bird"]:
		for ph in get_tree().get_nodes_in_group(group):
			var pp: Vector2 = (ph as Node2D).global_position
			if pp.distance_to(tap) <= PHANTOM_GRAB and pp.distance_to(from) <= Player.REACH:
				return {"cell": World.world_to_cell(pp), "point": pp, "foe": true}
	# Ниндзя и червь (у червя — любое колечко тела): тап по ним — удар, а не копка
	# стены за спиной. Большой Мур — только рассерженный: мирного тап не обижает.
	for group in ["ninja", "worm", "giant_cat"]:
		for m in get_tree().get_nodes_in_group(group):
			var mob: CatMob = m as CatMob
			if mob == null or (mob.flags & CatMob.F_FREED) != 0:
				continue
			if group == "giant_cat" and (mob.flags & CatMob.F_ANGRY) == 0:
				continue
			var mp: Vector2 = mob.global_position
			if mob is GiantWorm:
				mp = (mob as GiantWorm).body_point(tap, PHANTOM_GRAB * 2.0)
			if mp.is_finite() and mp.distance_to(tap) <= PHANTOM_GRAB + mob.size.y * 0.5 \
					and mp.distance_to(from) <= Player.REACH:
				# С лакомством в лапе тап по червю — не удар и не копка: угощает кнопка [E].
				if mob is GiantWorm and WormPets.is_bait(p.inv.selected_stack().id):
					return {}
				return {"cell": World.world_to_cell(mp), "point": mp, "foe": true}
	# Дерево или куст под пальцем — рубим, как ЛКМ на компьютере (Player._chop_plant):
	# растения — узлы, не клетки, луч копки их не видит (после #408 деревьев-клеток нет —
	# на телефоне они не рубились вовсе). Ствол должен быть в досягаемости героя.
	var pl: Plant = World.plant_at(tap)
	if pl != null and pl.global_position.distance_to(from) <= Player.CHOP_REACH:
		return {"cell": World.world_to_cell(tap), "point": tap, "plant": pl}
	var c: Vector2i = World.world_to_cell(tap)
	var hit := p.dig_target(tap)
	if hit != NO_CELL:
		return _cell_target(hit)
	# Палец на постройке — не промах мимо клетки: породу под ней и рядом тап не копает
	# (раньше тап по сундуку грыз пол под ним).
	if not loose or World.machines.has(c):
		return {}
	var best: Vector2i = NO_CELL
	var best_d: float = AIM_SLOP
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var n: Vector2i = c + Vector2i(dx, dy)
			if n == c or not diggable(n) or not _in_reach(from, n):
				continue
			var r: Rect2 = Rect2(Vector2(n * World.TILE), Vector2(World.TILE, World.TILE))
			var d: float = tap.distance_to(tap.clamp(r.position, r.end))
			if d <= best_d:
				best_d = d
				best = n
	return _cell_target(best) if best != NO_CELL else {}


## Звёздочка ниндзя, которую отобьёт свежий тап: летит (не воткнулась, ещё не отражена)
## в досягаемости героя — Player.REACH, как взмах по ней на ПК. Несколько — та, что у
## пальца (PHANTOM_GRAB), иначе ближайшая к герою. Vector2.INF — отбивать нечего.
func star_target(p: Player, tap: Vector2) -> Vector2:
	var best: Vector2 = Vector2.INF
	var best_d: float = INF
	for s in get_tree().get_nodes_in_group("shuriken"):
		var sh: Shuriken = s as Shuriken
		if sh == null or sh.reflected or sh.stuck > 0.0 or sh.is_queued_for_deletion():
			continue
		var sp: Vector2 = sh.global_position
		var d: float = sp.distance_to(p.global_position)
		if d > Player.REACH:
			continue
		if sp.distance_to(tap) <= PHANTOM_GRAB:
			d -= Player.REACH
		if d < best_d:
			best_d = d
			best = sp
	return best


## Тап по плашке «Забрать»: снять машину под прицелом и сразу вооружить постановку.
## Постоянная постройка и непустой сундук остаются — герой скажет, почему.
func _pickup_from_plate() -> void:
	var p: Player = _player()
	if p == null or p.dead:
		return
	# Плашка «Забрать: могилка …» (перенос, Graves) — о могилке, а не о постройке рядом.
	var grave: Vector2i = _grave_plate_cell()
	var cell: Vector2i = grave if grave != NO_CELL else _plate_cell(p)
	if cell.x < 0:
		return
	_x_at(p, cell, grave != NO_CELL)


## X над клеткой cell за игрока: свой герой считает сам. Клиент сети машину сам не снимает
## (снос — событие хоста): раньше тап по плашке у него молча ничего не делал. Шлём хосту X
## над этой клеткой, как с клавиатуры. grave — X про могилку (_x_grave).
func _x_at(p: Player, cell: Vector2i, grave: bool) -> void:
	if p.net_role == Player.NetRole.OWNER:
		_x_cell = cell
		_x_grave = grave
		_x_pulse = X_PULSE_NET
		_x_notes = UI.hud.notes.size() if UI.hud != null else 0
		return
	p._try_pickup(cell)


## Клетка могилки, о которой говорит плашка «Забрать: могилка …» (HUD.plate_grave);
## NO_CELL — плашка не о могилке.
func _grave_plate_cell() -> Vector2i:
	var hud: HUD = UI.hud
	var gi: int = hud.plate_grave() if hud != null and is_instance_valid(hud) else -1
	var node: Node2D = World.grave_node(gi) if gi >= 0 else null
	if node == null or not is_instance_valid(node):
		return NO_CELL
	return World.world_to_cell(node.global_position + Vector2(0.0, -8.0))


## Могилка в лапах (перенос, Graves): тап по миру ставит её у клетки под пальцем — как
## постройку. Дальше, чем дотягиваются лапы, — герой говорит «Далеко», могилка остаётся в
## лапах. Землю этот палец не копает и блок не ставит. false — в лапах могилки нет.
func _grave_tap(index: int, pos: Vector2) -> bool:
	var p: Player = _player()
	if p == null or p.dead or World.grave_carried(p.grave_nick()) < 0:
		return false
	_fingers[index] = {"kind": "hud", "id": ""}
	var cell: Vector2i = World.world_to_cell(world_point(pos))
	if _in_reach(p.global_position, cell):
		_x_at(p, cell, true)
	else:
		p._notify(Player.DENY_FAR, Color(1.0, 0.6, 0.5))
	return true


## Клетка постройки, которую забирает тап по плашке «Забрать», — та же, о которой плашка
## говорит (HUD._hint_for): постройка под прицелом, иначе та, у которой сработает E героя,
## иначе ближайшая. Прицел годится, только если в его клетке стоит постройка: у телефона
## «прицел» — место последнего касания, и после тапа по пустой клетке рядом с героем (копал
## рядом) забор уходил в неё — плашка называла постройку, а тап по ней молчал (#972, #926).
func _plate_cell(p: Player) -> Vector2i:
	var cell: Vector2i = p.building_cell
	if cell.x >= 0 and World.machines.has(cell) and _in_reach(p.global_position, cell):
		return cell
	var target: Dictionary = p.interact_target()
	var at = target.get("cell")
	if target.get("node") is MachineBase and at is Vector2i and World.machines.has(at) and _in_reach(p.global_position, at):
		return at
	return _nearest_pickup(p)


## Ближайшая своя машина в радиусе, если курсор смотрит мимо клетки.
func _nearest_pickup(p: Player) -> Vector2i:
	var best: Vector2i = NO_CELL
	var best_d: float = Player.REACH + 1.0
	var r: int = int(ceil(Player.REACH / float(World.TILE))) + 1
	var pc: Vector2i = World.world_to_cell(p.global_position)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c: Vector2i = pc + Vector2i(dx, dy)
			if not World.machines.has(c) or not _in_reach(p.global_position, c):
				continue
			var d: float = World.cell_to_world(c).distance_to(p.global_position)
			if d < best_d:
				best_d = d
				best = c
	return best


## Цель постройки: лента или манипулятор под пальцем (повернуть), свободная клетка под
## пальцем в радиусе, иначе последняя свободная по лучу от героя к пальцу — до первого
## препятствия. {} — ставить некуда.
func place_target(p: Player, tap: Vector2) -> Dictionary:
	var from: Vector2 = p.global_position
	var c: Vector2i = World.world_to_cell(tap)
	# Звёздочка ниндзя в лапе: бросок туда, куда тапнули, — на любое расстояние, в воздух
	# и в стену одинаково (Player._throw_star берёт направление на точку тапа).
	if p.throws_in_hand():
		return {"cell": c, "point": tap}
	# Перо ночной птицы в лапе (ADR-025): взмах — тап куда угодно, клетка ни при чём.
	if p.waves_in_hand():
		return {"cell": c, "point": tap}
	# Шейпер (docs/ski.md): цель — снежная клетка под пальцем, тап меняет её форму.
	if DB.item_place(p.inv.selected_stack().id).begins_with("shape:"):
		return _cell_target(c) if p.can_shape_at(c) else {}
	# Ведро (свой пруд): клетка под пальцем — зачерпнуть воду или вылить её.
	if DB.item_place(p.inv.selected_stack().id).begins_with("bucket:") \
			or DB.item_place(p.inv.selected_stack().id).begins_with("flask:"):   # склянку наполняют, как ведро
		return _cell_target(c) if p.can_bucket_at(c) else {}
	# Гондола (канатка): клетка под пальцем — у опоры с канатом её и повесят.
	if DB.item_place(p.inv.selected_stack().id).begins_with("gondola:"):
		return _cell_target(c) if _in_reach(from, c) else {}
	# Клетка призрака схемы — ровно она: далеко или занято — герой скажет почему. Раньше
	# тап по дальнему призраку ставил блок в последнюю свободную клетку по лучу —
	# рядом с котиком, не там, где нарисовано.
	if not GhostPlan.cell_entry(c).is_empty():
		return _cell_target(c)
	if _in_reach(from, c):
		var m = World.machines.get(c)
		if (m != null and m.can_turn) or p.can_place_at(c):
			return _cell_target(c)
	var free: Vector2i = _ray(from, tap, p)
	return _cell_target(free) if free != NO_CELL else {}


## Копать клетку можно: твёрдая и не слишком крепкая (как Player._do_mining).
static func diggable(c: Vector2i) -> bool:
	var tid: int = World.get_tile_v(c)
	return tid != IDs.T.AIR and not DB.is_liquid(tid) and DB.tile_hard(tid) <= 100.0


static func _in_reach(from: Vector2, c: Vector2i) -> bool:
	return World.cell_to_world(c).distance_to(from) <= Player.REACH


static func _cell_target(c: Vector2i) -> Dictionary:
	return {"cell": c, "point": World.cell_to_world(c)}


## Луч от героя к пальцу (не дальше радиуса) для постройки: последняя клетка, куда можно
## поставить, до первой занятой. Копка идёт по World.first_solid_on_ray.
func _ray(from: Vector2, to: Vector2, p: Player) -> Vector2i:
	var d: Vector2 = to - from
	var dist: float = d.length()
	if dist < 0.01:
		return NO_CELL
	var dir: Vector2 = d / dist
	var length: float = minf(dist, Player.REACH + World.TILE * 0.5)
	var prev: Vector2i = NO_CELL
	var last_free: Vector2i = NO_CELL
	var t: float = 0.0
	while t <= length:
		var c: Vector2i = World.world_to_cell(from + dir * t)
		t += RAY_STEP
		if c == prev:
			continue
		prev = c
		var tid: int = World.get_tile_v(c)
		var solid: bool = tid != IDs.T.AIR and not DB.is_liquid(tid)
		if solid or World.machines.has(c):
			break
		# В клетку призрака схемы луч блок не кладёт: туда ставят тапом по ней самой.
		if _in_reach(from, c) and p.can_place_at(c) and GhostPlan.cell_entry(c).is_empty():
			last_free = c
	return last_free


# ------------------------------------------------------------------ РИСОВАНИЕ

func _process(delta: float) -> void:
	var vp_now: Vector2 = get_viewport().get_visible_rect().size
	var insets_now: Vector4 = safe_insets(vp_now)
	if vp_now != _layout_size or _team_rows() != _layout_team or UI.ui_scale != _layout_ui \
			or rollcall_shown() != _layout_chat or Game.creative != _layout_creative \
			or not insets_now.is_equal_approx(_layout_insets):
		_relayout()
	_fill_key()
	if _key != _last_key:
		_last_key = _key.duplicate()
		var look: PackedInt32Array = _look_key()
		if look != _last_look:
			_last_look = look
			_repaint()
		else:
			_arc_pad.queue_redraw()
			_aim_pad.queue_redraw()
	elif (_world_finger >= 0 or _world_ghost > 0) and _active():
		_aim_pad.queue_redraw()   # рамка цели и кольцо радиуса едут за камерой
	_knob.position = stick_center + stick_vec * (stick_radius - KNOB_R * stick_radius / STICK_R * 0.5)
	if _knob_held != (_stick_finger >= 0):
		_knob_held = _stick_finger >= 0
		_knob.queue_redraw()


## Ключ вида кнопок: без отклонения джойстика, заряда Q (кроме «плюха»), удержания E и пальца
## на мире — их рисуют ручка, слой дуг и слой рамки.
func _look_key() -> PackedInt32Array:
	var look: PackedInt32Array = _key.duplicate()
	look[2] = 0
	look[3] = 0
	look[9] = _key[9] & 224
	look[11] = 0
	look[12] = 0
	return look


## Отсчёт бездействия и плавное гашение. Тикает в физике: сценарии ждут
## sim_time, а headless не гарантирует кадры отрисовки. Палец на стике или
## кнопке, открытое окно и выключенное управление отсчёт не двигают. Погасшие
## контролы ждут касания (reveal_armed) и сами не возвращаются. Пока идёт fade,
## ввод ещё жив.
func _tick_autohide(delta: float) -> void:
	if not enabled or controls_hidden:
		return
	var holding: bool = _stick_finger >= 0 or _btn_down()
	if holding or _modal_open() or not _run_alive():
		idle_sec = 0.0
		return
	idle_sec += delta
	if idle_sec < AUTO_HIDE_SEC:
		return
	var step: float = delta / FADE_SEC
	controls_alpha = move_toward(controls_alpha, 0.0, step)
	if _pad != null:
		_pad.modulate = Color(1, 1, 1, controls_alpha)
	if controls_alpha <= 0.0:
		_hide_controls()


## Палец держит кнопку (не короткий импульс отпущенного тапа — тот отсчёт не держит).
func _btn_down() -> bool:
	for id in _btn_hold:
		if int(_btn_hold[id]) > 0:
			return true
	return false


## Забег идёт и герой жив. Мёртвый или финал — прятать контролы незачем, и
## отсчёт тогда не копится: после респауна они на месте.
func _run_alive() -> bool:
	var p: Player = _player()
	return p != null and not p.dead and Game.state == Game.State.PLAYING


## Ключ видимого состояния: перерисовываемся, только когда он сменился.
func _fill_key() -> void:
	var p: Player = _player()
	_key[0] = 1 if _active() else 0
	_key[1] = 1 if UI.blocking() else 0
	_key[2] = int(stick_vec.x * 32.0)
	_key[3] = int(stick_vec.y * 32.0)
	var mask: int = 0
	for i in BUTTONS.size():
		if held(String(BUTTONS[i]["id"])):
			mask |= 1 << i
	_key[4] = mask
	_key[5] = 1 if run_latched else 0
	_key[6] = (1 if build_mode else 0) | (2 if p != null and p.throws_in_hand() else 0) \
			| (4 if p != null and p.waves_in_hand() else 0) \
			| (8 if p != null and p.drinks_in_hand() else 0) \
			| (16 if p != null and p.wave_kind() == "cure" else 0)
	_key[7] = int(_layout_size.x)
	_key[8] = int(_layout_size.y)
	if p == null:
		return
	_key[9] = int(24.0 * p.impulse_charge()) + (32 if p.bird_splash_mode() else 0) \
			+ (64 if p.roars() else 128 if p.mix_voice() != 0 else 0)
	# Ячейка 15 была кнопкой «укрытие» (#705), теперь — счётчик зовов хозяйства. Номера остальных
	# не сдвигаем: их читают сценарии. Ячейка 10 — мастерская: режим, полёт и положение часов.
	_key[10] = (1 if Game.creative else 0) | (2 if p.flying else 0) | (Game.clock_mode << 2) \
			| (16 if MapEditor.waiting() else 0) \
			| (32 if Game.creative and Game.is_night() else 0) \
			| (64 if UI.pause != null and UI.pause.visible else 0)   # месяц на кнопке часов; пауза прячет кнопки
	_key[11] = int(p.task_progress * 24.0)
	# Палец на мире и отпущенный короткий тап (_world_ghost): пока идёт любой из них, рисуются
	# кольцо радиуса и рамка клетки. Без тапа в ключе кольцо после него оставалось на экране
	# до следующего нажатия: тап отработал, а перерисовать было некому.
	_key[12] = (1 if _world_finger >= 0 else 0) | (2 if _world_ghost > 0 else 0)
	_key[13] = (1 if rollcall_shown() else 0) | (2 if _rollcall_on() else 0) | (4 if chat_shown() else 0)
	# Q на месте всегда; дуга перезарядки — в _key[9].
	_key[14] = 1 if _player() != null else 0
	# Счётчик зовов на кнопке журнала (ADR-016, В9а): без него в ключе значок появлялся, только
	# когда круги перерисовывались по другой причине, — у стоящего героя мог не появиться вовсе.
	_key[15] = mini(farm_asks(), 9)
	_key[16] = 1 if _fw_ready() else 0
	_key[17] = 1 if _pick_ready() else 0
	_key[18] = 1 if _e_hold() else 0
	_key[19] = 1 if skill_star() else 0
	# Альфа в ключе не нужна: modulate круга не зависит от _draw_pad.


func _draw_pad() -> void:
	pad_paints += 1
	if not _active() or controls_alpha <= 0.0:
		return
	var font: Font = ThemeDB.fallback_font
	var blocking: bool = UI.blocking()
	var p: Player = _player()
	if not blocking:
		_draw_stick()
	for b in BUTTONS:
		var id: String = String(b["id"])
		if not _shown(id, blocking):
			continue
		var on: bool = held(id)
		if id == "run":
			on = run_latched
		elif id == "build":
			on = build_mode
		elif id == "g":
			on = on or _rollcall_on()   # идёт перекличка — G отвечает
		elif id == "inv":
			on = UI.panel.visible
		elif id == "journal":
			on = UI.journal.visible
		elif id == "fly":
			on = p != null and p.flying
		elif id == "clock":
			on = Game.clock_stopped()
		var cap: String = tr(String(b["cap"]))
		if id == "clock" and Game.clock_stopped():
			cap = tr(String(Creative.CLOCK_NAMES[Game.clock_mode]))   # часы стоят: на каком времени суток
		if id == "build" and build_mode:
			# Со звёздочкой ниндзя в лапе тап не строит, а бросает; с пером ночной птицы —
			# взмахивает им, и котик летит (ADR-025).
			cap = tr("бросить") if p != null and p.throws_in_hand() else tr("строить")
			if p != null and p.waves_in_hand():
				# С мышиным зельем (ADR-029) тап его выпивает.
				cap = tr("выпить") if p.drinks_in_hand() else tr("лететь")
				if p.wave_kind() == "cure":   # «Расколдунчик» (ADR-029 § 24)
					cap = tr("съесть")
		elif id == "e" and _e_hold():
			cap = tr("держи")
		_draw_button(font, id, String(b["glyph"]), cap, on, p)


## Цель E просит удержания (терминал, ядро, разбор, ремонт) — тогда кнопка подписана «держи»,
## иначе «действие». Раньше подпись всегда была «держать», и сундук дети держали пальцем.
func _e_hold() -> bool:
	var hud: HUD = UI.hud
	if hud == null:
		return false
	var hint: String = hud.hint_text
	# Подсказку HUD разбираем по русским словам: она ещё не переведена (ADR-013, этап Л1).
	return hint.contains("(держи)") or hint.contains("удерживать") or hint.contains("Удерживай")   # i18n: нет


## Подпись кнопки E сейчас (сценарии).
func e_caption() -> String:
	return tr("держи") if _e_hold() else tr("действие")


func _draw_aim_layer() -> void:
	if _active() and controls_alpha > 0.0 and not UI.blocking():
		_draw_aim(_player())


## Пока палец на мире: кольцо радиуса, рамка клетки и, в стройке, стрелка
## ориентации (#149, #310). Стрелка — куда встанет блок или куда повернётся
## машина после отпускания. До отпускания ничего не тратится.
func _draw_aim(p: Player) -> void:
	if p == null or (_world_finger < 0 and _world_ghost <= 0):
		return
	var xf: Transform2D = get_viewport().get_canvas_transform()
	var zoom: float = xf.get_scale().x
	var col: Color = C_BUILD if build_mode else C_DIG
	_aim_pad.draw_arc(xf * p.global_position, Player.REACH * zoom, 0.0, TAU, 64,
			Color(col, 0.22 if aim_cell != NO_CELL else 0.45), 1.5 * _k, true)
	if aim_cell == NO_CELL:
		return
	if aim_foe:
		col = C_FOE
	if aim_plant != null and is_instance_valid(aim_plant) and aim_plant.alive and not build_mode:
		# Рамка по дереву целиком: видно, что рубим именно его.
		var pr: Rect2 = aim_plant.hit_rect()
		var sr: Rect2 = Rect2(xf * pr.position, pr.size * zoom)
		_aim_pad.draw_rect(sr, Color(col, 0.10))
		_aim_pad.draw_rect(sr.grow(1.0), Color(col, 0.85), false, 2.0)
		return
	var r: Rect2 = Rect2(xf * Vector2(aim_cell * World.TILE), Vector2(World.TILE, World.TILE) * zoom)
	_aim_pad.draw_rect(r, Color(col, 0.18))
	_aim_pad.draw_rect(r.grow(1.0), Color(col, 0.95), false, 2.5)
	if build_mode and not aim_foe:
		_draw_aim_arrow(r, col)


## Стрелка из центра клетки. Новая машина встаёт dir 0 (вправо). Уже стоящая
## поворачиваемая — на (dir + 1) % n, это уже в _aim_dir.
func _draw_aim_arrow(r: Rect2, col: Color) -> void:
	var n: int = 4
	var step: int = 0
	var m = World.machines.get(aim_cell)
	if m != null and m.can_turn:
		n = m.turn_steps if m.turn_steps > 1 else 4
		step = _aim_dir if _aim_dir >= 0 else (m.dir + 1) % n
	var ang: float = TAU * float(step) / float(n)
	var dir: Vector2 = Vector2.RIGHT.rotated(ang)
	var c: Vector2 = r.get_center()
	var tip: Vector2 = c + dir * r.size.x * 0.38
	var back: Vector2 = c - dir * r.size.x * 0.12
	var side: Vector2 = Vector2(-dir.y, dir.x) * r.size.x * 0.16
	_aim_pad.draw_line(c - dir * r.size.x * 0.28, tip, Color(col, 0.95), maxf(2.0, 2.5 * _k))
	_aim_pad.draw_colored_polygon(PackedVector2Array([tip, back + side, back - side]), Color(col, 0.95))


func _draw_stick() -> void:
	var c: Vector2 = stick_center
	var r: float = stick_radius
	var k: float = r / STICK_R
	_pad.draw_circle(c, r, Color(1, 1, 1, 0.22))
	_pad.draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.62), 2.0 * k, true)
	# Стрелки: влево/вправо — идти, вверх — прыжок.
	var a: Color = Color(1, 1, 1, 0.35)
	var s: float = 9.0 * k
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP]:
		var tip: Vector2 = c + d * (r - 10.0 * k)
		var back: Vector2 = tip - d * s
		var side: Vector2 = Vector2(-d.y, d.x) * s * 0.8
		_pad.draw_colored_polygon(PackedVector2Array([tip, back + side, back - side]), a)


## Ручка джойстика вокруг начала координат своего слоя: место ей ставит _process.
func _draw_knob() -> void:
	if not _active() or controls_alpha <= 0.0 or UI.blocking():
		return
	var k: float = stick_radius / STICK_R
	_knob.draw_circle(Vector2.ZERO, KNOB_R * k, Color(0.75, 0.9, 1.0, 0.78 if _stick_finger >= 0 else 0.40))
	_knob.draw_arc(Vector2.ZERO, KNOB_R * k, 0.0, TAU, 32, Color(1, 1, 1, 0.55), 2.0 * k, true)


## Перезарядка импульса и прогресс удержания E — дугой по кромке кнопки.
func _draw_arcs() -> void:
	var p: Player = _player()
	if p == null or not _active() or controls_alpha <= 0.0:
		return
	var blocking: bool = UI.blocking()
	if _shown("q", blocking) and p.impulse_charge() < 1.0:
		_draw_arc_on("q", p.impulse_charge(), _k)
	if _shown("e", blocking) and p.task_progress > 0.0:
		_draw_arc_on("e", p.task_progress, stick_radius / STICK_R)


func _draw_arc_on(id: String, frac: float, k: float) -> void:
	_arc_pad.draw_arc(btn_center[id], float(btn_radius[id]) - 3.0 * k, -PI * 0.5,
			-PI * 0.5 + TAU * clampf(frac, 0.0, 1.0), 40, Color(0.4, 0.9, 1.0, 0.9), 4.0 * k, true)


func _draw_button(font: Font, id: String, glyph: String, cap: String, on: bool, p: Player) -> void:
	var splash: bool = id == "q" and p.bird_splash_mode()
	if splash:
		cap = tr("плюх")
	var roar: bool = id == "q" and p.roars()
	if roar:
		cap = tr("рык")
	var sneeze: bool = id == "q" and not roar and p.mix_voice() != 0
	if sneeze:
		cap = tr("чих")
	var c: Vector2 = btn_center[id]
	var r: float = float(btn_radius[id])
	var k: float = stick_radius / STICK_R if id in ["build", "e", "run", "jump", "fw", "pick"] else _k
	var fill: Color = Color(0.55, 0.85, 1.0, 0.36) if on else Color(1, 1, 1, 0.12)
	if id == "build" and not on:
		fill = Color(C_DIG, 0.3)   # режим виден и без подписи: «копать» — тёплый, «строить» — голубой
	elif id == "pick" and not on:
		fill = Color(C_PICK, 0.3)   # жёлтая, как рамка плашки «Забрать» над хотбаром
	_pad.draw_circle(c, r, fill)
	_pad.draw_arc(c, r, 0.0, TAU, 40, Color(1, 1, 1, 0.65 if on else 0.35), 2.0 * k, true)
	var ink: Color = Color(1, 1, 1, 0.92)
	var dy: float = -6.0 * k
	match id:
		"jump":
			var s: float = 16.0 * k
			var tip: Vector2 = c + Vector2(0, dy - s)
			_pad.draw_colored_polygon(PackedVector2Array([tip, c + Vector2(s, dy + s * 0.6),
					c + Vector2(-s, dy + s * 0.6)]), ink)
		"run":
			for i in 2:
				var x: float = (-8.0 + 12.0 * float(i)) * k
				_pad.draw_polyline(PackedVector2Array([c + Vector2(x - 5.0 * k, dy - 11.0 * k),
						c + Vector2(x + 5.0 * k, dy), c + Vector2(x - 5.0 * k, dy + 11.0 * k)]),
						ink, 3.0 * k, true)
		"build" when build_mode:
			# Блок из четырёх клеток — «строить».
			var q: float = 9.0 * k
			for i in 4:
				var o: Vector2 = Vector2(float(i % 2) - 1.0, float(i / 2) - 1.0) * (q + 2.0 * k)
				_pad.draw_rect(Rect2(c + Vector2(0, dy) + o + Vector2(1.0, 1.0) * k, Vector2(q, q)), ink)
		"build":
			# Свет из перчатки — «копать»: короткий столбик квадратов и вспышка.
			var beam: float = 4.0 * k
			var gap: float = 2.0 * k
			var mid: Vector2 = c + Vector2(0, dy)
			var glove: Vector2 = mid + Vector2(-beam, beam * 1.5)
			_pad.draw_rect(Rect2(glove, Vector2(beam, beam)), ink)
			for i in 2:
				var o: Vector2 = Vector2(float(i + 1) * (beam + gap), -float(i + 1) * (beam + gap))
				_pad.draw_rect(Rect2(glove + o, Vector2(beam, beam)), ink)
			var flare: Vector2 = glove + Vector2(3.0 * (beam + gap) - beam * 0.5, -3.0 * (beam + gap) - beam * 0.5)
			_pad.draw_rect(Rect2(flare, Vector2(beam * 2.0, beam * 2.0)), ink)
		"fw":
			# Ракета салюта: гильза, нос и искры — как иконка фейерверка.
			var w: float = 8.0 * k
			var top: Vector2 = c + Vector2(0, dy - 18.0 * k)
			_pad.draw_rect(Rect2(top + Vector2(-w * 0.5, 6.0 * k), Vector2(w, 16.0 * k)), Color("#FF7A5A"))
			_pad.draw_rect(Rect2(top + Vector2(-w * 0.5, 12.0 * k), Vector2(w, 3.0 * k)), ink)
			_pad.draw_colored_polygon(PackedVector2Array([top, top + Vector2(w * 0.5 + 1.0 * k, 6.0 * k),
					top + Vector2(-w * 0.5 - 1.0 * k, 6.0 * k)]), Color("#FFE27A"))
			_pad.draw_line(c + Vector2(0, dy + 4.0 * k), c + Vector2(0, dy + 13.0 * k), ink, 2.0 * k)
			for sp in [Vector2(-13, -10), Vector2(13, -12), Vector2(-11, 4), Vector2(12, 2)]:
				_pad.draw_rect(Rect2(c + Vector2(0, dy) + sp * k - Vector2(1.5, 1.5) * k,
						Vector2(3.0, 3.0) * k), ink)
		"pick":
			# Стрелка вверх из лотка — «поднять постройку»: тот же знак, что у плашки «Забрать».
			var o: Vector2 = c + Vector2(0, dy - 1.0 * k)
			var s: float = 4.5 * k
			_pad.draw_colored_polygon(PackedVector2Array([o + Vector2(0, -3.4 * s),
					o + Vector2(2.6 * s, -0.6 * s), o + Vector2(-2.6 * s, -0.6 * s)]), ink)
			_pad.draw_rect(Rect2(o + Vector2(-1.0 * s, -0.7 * s), Vector2(2.0 * s, 2.2 * s)), ink)
			_pad.draw_rect(Rect2(o + Vector2(-3.2 * s, 2.3 * s), Vector2(6.4 * s, 0.9 * s)), ink)
		"chat":
			# Облачко реплики: плашка с хвостиком и три точки.
			var o: Vector2 = c + Vector2(0, dy - 2.0 * k)
			var shade: Color = Color(0.05, 0.06, 0.10, 0.6)
			_pad.draw_rect(Rect2(o + Vector2(-15.0, -11.0) * k, Vector2(30.0, 20.0) * k), ink)
			_pad.draw_colored_polygon(PackedVector2Array([o + Vector2(-9.0, 8.0) * k,
					o + Vector2(-1.0, 8.0) * k, o + Vector2(-10.0, 16.0) * k]), ink)
			for x in [-8.0, 0.0, 8.0]:
				_pad.draw_rect(Rect2(o + Vector2(float(x) - 2.0, -3.0) * k, Vector2(4.0, 4.0) * k), shade)
		"pause":
			# Две полосы паузы.
			var bh: float = 12.0 * k
			for x in [-6.5, 2.5]:
				_pad.draw_rect(Rect2(c + Vector2(float(x) * k, dy - bh), Vector2(4.0 * k, bh * 2.0)), ink)
		"inv":
			# Рюкзак: ручка, корпус, клапан и карман.
			var o: Vector2 = c + Vector2(0, dy - 2.0 * k)
			var shade: Color = Color(0.05, 0.06, 0.10, 0.55)
			_pad.draw_arc(o + Vector2(0, -11.0 * k), 5.0 * k, PI, TAU, 12, ink, 3.0 * k, true)
			_pad.draw_rect(Rect2(o + Vector2(-12.0, -11.0) * k, Vector2(24.0, 24.0) * k), ink)
			_pad.draw_rect(Rect2(o + Vector2(-12.0, -3.0) * k, Vector2(24.0, 2.5) * k), shade)
			_pad.draw_rect(Rect2(o + Vector2(-7.0, 3.0) * k, Vector2(14.0, 7.0) * k), shade)
		"journal":
			# Раскрытая книга: две страницы и строчки.
			var o: Vector2 = c + Vector2(0, dy - 1.0 * k)
			var shade: Color = Color(0.05, 0.06, 0.10, 0.55)
			for side in [-1.0, 1.0]:
				var sx: float = float(side)
				_pad.draw_colored_polygon(PackedVector2Array([
						o + Vector2(sx * 1.5, -8.0) * k, o + Vector2(sx * 15.0, -11.0) * k,
						o + Vector2(sx * 15.0, 9.0) * k, o + Vector2(sx * 1.5, 12.0) * k]), ink)
				for row in 3:
					var ly: float = -4.0 + 5.0 * float(row)
					_pad.draw_line(o + Vector2(sx * 4.5, ly + 0.6) * k, o + Vector2(sx * 12.0, ly - 1.0) * k,
							shade, 1.6 * k)
		"fly":
			# Полёт: два крыла от спинки вверх и в стороны.
			var o: Vector2 = c + Vector2(0, dy)
			for side in [-1.0, 1.0]:
				var sx: float = float(side)
				_pad.draw_colored_polygon(PackedVector2Array([o + Vector2(sx * 2.0, 4.0) * k,
						o + Vector2(sx * 17.0, -12.0) * k, o + Vector2(sx * 15.0, -1.0) * k,
						o + Vector2(sx * 9.0, 6.0) * k]), ink)
			_pad.draw_circle(o + Vector2(0, 1.0) * k, 4.0 * k, ink)
		"clock":
			# Часы мастерской: ночью — месяц, иначе солнце; стоят — под ним полоска горизонта.
			var o: Vector2 = c + Vector2(0, dy - 1.0 * k)
			if Game.clock_mode == Creative.CLOCK_NIGHT or (not Game.clock_stopped() and Game.is_night()):
				_pad.draw_circle(o, 10.0 * k, ink)
				_pad.draw_circle(o + Vector2(5.0, -4.0) * k, 9.0 * k, Color(0.12, 0.14, 0.22, 0.95))
			else:
				_pad.draw_circle(o, 6.5 * k, ink)
				for i in 8:
					var ray: Vector2 = Vector2.RIGHT.rotated(TAU * float(i) / 8.0)
					_pad.draw_line(o + ray * 9.5 * k, o + ray * 14.0 * k, ink, 2.5 * k, true)
			if Game.clock_stopped():
				_pad.draw_rect(Rect2(o + Vector2(-13.0, 15.0) * k, Vector2(26.0, 2.5) * k), ink)
		"edit":
			# Редактор карты: карандаш.
			var o: Vector2 = c + Vector2(0, dy)
			_pad.draw_colored_polygon(PackedVector2Array([o + Vector2(-13.0, 13.0) * k, o + Vector2(-10.5, 4.0) * k,
					o + Vector2(6.0, -12.5) * k, o + Vector2(12.5, -6.0) * k, o + Vector2(-4.0, 10.5) * k]), ink)
			_pad.draw_line(o + Vector2(2.0, -8.5) * k, o + Vector2(8.5, -2.0) * k, Color(0.05, 0.06, 0.10, 0.6), 2.5 * k)
		"q":
			var o: Vector2 = c + Vector2(0, dy - 1.0 * k)
			if splash:
				_pad.draw_colored_polygon(PackedVector2Array([o + Vector2(-4, -9) * k,
						o + Vector2(4, -4) * k, o + Vector2(8, 2) * k,
						o + Vector2(4, 7) * k, o + Vector2(-8, 7) * k,
						o + Vector2(-10, 2) * k, o + Vector2(-5, -2) * k]), ink)
				_pad.draw_circle(o + Vector2(13, 2) * k, 2.0 * k, ink)
				_pad.draw_circle(o + Vector2(-14, -3) * k, 2.5 * k, ink)
			elif roar:
				# Пасть с зубами: верхняя челюсть, нижняя и две волны рыка.
				_pad.draw_colored_polygon(PackedVector2Array([o + Vector2(-15, -11) * k, o + Vector2(3, -11) * k,
						o + Vector2(7, -4) * k, o + Vector2(3, -5) * k, o + Vector2(1, 0) * k,
						o + Vector2(-2, -4) * k, o + Vector2(-5, 1) * k, o + Vector2(-8, -2) * k,
						o + Vector2(-15, 2) * k]), ink)
				_pad.draw_colored_polygon(PackedVector2Array([o + Vector2(-15, 4) * k, o + Vector2(-6, 6) * k,
						o + Vector2(-3, 3) * k, o + Vector2(-1, 7) * k, o + Vector2(3, 5) * k,
						o + Vector2(4, 11) * k, o + Vector2(-15, 11) * k]), ink)
				_pad.draw_arc(o + Vector2(2, 1) * k, 10.0 * k, -0.7, 0.7, 10, ink, 2.0 * k, true)
				_pad.draw_arc(o + Vector2(2, 1) * k, 15.0 * k, -0.7, 0.7, 12, Color(ink, 0.6), 2.0 * k, true)
			elif sneeze:
				# Облачко чиха: из точки-носа — три струйки, на концах клубы.
				_pad.draw_circle(o + Vector2(-13, 0) * k, 3.0 * k, ink)
				for ray in [Vector2(9, -9), Vector2(13, 0), Vector2(9, 9)]:
					_pad.draw_line(o + Vector2(-8, 0) * k + ray * 0.2 * k, o + ray * 0.6 * k, ink, 2.0 * k, true)
					_pad.draw_circle(o + ray * k, 3.5 * k, ink)
			else:
				_pad.draw_circle(o, 4.5 * k, ink)
				_pad.draw_arc(o, 10.0 * k, 0.0, TAU, 32, ink, 2.5 * k, true)
				_pad.draw_arc(o, 16.0 * k, 0.0, TAU, 40, Color(ink, 0.55), 2.0 * k, true)
		_:
			var fs: int = int(28.0 * k)
			_pad.draw_string(font, Vector2(c.x - r, c.y + dy + fs * 0.36), glyph,
					HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, fs, ink)
	# Подпись: 17 px на базовой кнопке (было 14 — на телефоне 6,1″ это 1,3 мм, не прочесть).
	# Длинное слово сжимается до ширины круга на высоте подписи, но не мельче FONT.small.
	var cs: int = maxi(int(UI.FONT["small"]), int(CAP_FONT * k))
	var cap_room: float = r * CAP_CHORD
	while cs > int(UI.FONT["small"]) and font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, cs).x > cap_room:
		cs -= 1
	_pad.draw_string(font, Vector2(c.x - r, c.y + r * 0.62), cap, HORIZONTAL_ALIGNMENT_CENTER,
			r * 2.0, cs, Color(1, 1, 1, 0.82))
	# Хозяйству нужна лапа хозяина — на кнопке журнала оранжевый значок с числом заторов
	# (доска: журнал, вкладка «Хозяйство»).
	if id == "journal" and farm_asks() > 0:
		var at: Vector2 = c + Vector2(r * 0.68, -r * 0.68)
		var br: float = 11.0 * k
		_pad.draw_circle(at, br, Color("#FFB24A"))
		_pad.draw_arc(at, br, 0.0, TAU, 24, Color(0.3, 0.18, 0.05), 1.5 * k, true)
		var bs: int = maxi(int(UI.FONT["small"]), int(15.0 * k))
		_pad.draw_string(font, Vector2(at.x - br, at.y + float(bs) * 0.36), str(mini(farm_asks(), 9)),
				HORIZONTAL_ALIGNMENT_CENTER, br * 2.0, bs, Color(0.2, 0.12, 0.04))
	# Рыбок хватает на навык — на рюкзаке золотая звезда: внутри такая же на кнопке «Навыки котика».
	if id == "inv" and skill_star():
		var at: Vector2 = c + Vector2(r * 0.68, -r * 0.68)
		var br: float = 11.0 * k
		_pad.draw_circle(at, br, Color("#FFD84A"))
		_pad.draw_arc(at, br, 0.0, TAU, 24, Color(0.3, 0.18, 0.05), 1.5 * k, true)
		var star: PackedVector2Array = PackedVector2Array()
		for i in 10:
			star.append(at + Vector2.UP.rotated(TAU * float(i) / 10.0) * br * (0.74 if i % 2 == 0 else 0.33))
		_pad.draw_colored_polygon(star, Color(0.36, 0.2, 0.02))


var _star_at: int = -1000000
var _star_rev: int = -1
var _star_path: String = ""
var _star_trips: int = -1
var _star_ready: bool = false


## Хватает ли рыбок на навык, который можно выучить прямо сейчас (там же, где кнопка навыков есть
## в рюкзаке — InventoryPanel.skills_on). Профиль — файл: читаем его, только когда он записан заново.
func skill_star() -> bool:
	var p: Player = _player()
	if p == null or Game.creative or Game.in_mission() or UI.pause == null or not UI.pause.can_pause():
		return false
	var now: int = Time.get_ticks_msec()
	if _star_rev == Profile.rev and _star_path == Skills.profile_path and now - _star_at < STAR_AGE_MS:
		return _star_ready
	_star_at = now
	var trips: int = WormPets.trips_of(p)
	if _star_rev == Profile.rev and _star_path == Skills.profile_path and _star_trips == trips:
		return _star_ready
	_star_rev = Profile.rev
	_star_path = Skills.profile_path
	_star_trips = trips
	var cheap: int = Skills.cheapest_next(Skills.load_profile(), trips)
	_star_ready = cheap > 0 and Profile.read_fish(Skills.profile_path) >= cheap
	return _star_ready


## Сколько заторов сейчас на доске хозяйства героя (её перечитывает журнал, и закрытый).
func farm_asks() -> int:
	var journal = UI.journal
	return int(journal.board.get("asks", 0)) if journal != null and is_instance_valid(journal) else 0

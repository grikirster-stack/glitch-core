class_name SchemeBook
extends Control
## Тетрадь схем (docs/logic.md, пакет 3): готовые схемы на лучах для ребёнка — картинка
## «что куда ставить», три-четыре шага и что нужно (иконки и сколько; есть в рюкзаке —
## зелёным). Открывается N или из журнала (J → вкладка «Тетрадь схем»; на телефоне —
## кнопка «журнал»). Схема «Кодовый замок» — задание Звездочёта (Game.lock_quest).
##
## «Построить по схеме» — призрак схемы перед котиком (GhostPlan): ставь блоки в
## призраки, они сами повернутся и настроятся. «Запомнить мою схему» — блоки логики
## вокруг котика становятся страницей «Мои схемы» (профиль, из мира в мир); «В мир» —
## схема в тетради этого мира (Game.world_schemes: сохранение и сеть — видят все).
##
## Открытая тетрадь, как журнал, забирает ввод у мира (UI.blocking()).

## Наименьшая раскладка: ПК, телефон лёжа (ниже — зато крупнее), экран стоя. Окно занимает
## весь экран (UI.place_window): лишнее достаётся чертежу схемы и списку.
const MIN_DESK: Vector2 = Vector2(880, 500)
const MIN_WIDE: Vector2 = Vector2(880, 400)
const MIN_TALL: Vector2 = Vector2(520, 800)
## Шире и выше окно не растягивается — излишек уходит в поля.
const MAX_COLS: Vector2 = Vector2(1200, 760)
const MAX_TALL: Vector2 = Vector2(640, 1400)
const LIST_W: float = 236.0
const ROW: float = 34.0
## Строка списка у пальца — выше.
const ROW_TOUCH: float = 38.0
## Клетка чертежа схемы: не крупнее.
const CELL: float = 44.0
## Доля клетки чертежа под иконку постройки.
const ICON_PART: float = 0.76
const C_TEXT: Color = Color(0.95, 0.9, 0.72)
const C_DIM: Color = Color(0.62, 0.65, 0.72)
const C_EDGE: Color = Color(0.75, 0.68, 0.45, 0.8)
const C_OK: Color = Color(0.55, 0.95, 0.6)
const C_MISS: Color = Color(1.0, 0.72, 0.5)
## Совет двору: его строка в списке и «почему» на странице.
const C_WHY: Color = Color(1.0, 0.86, 0.45)
## Ниже этого чертёж не сжимаем ради строки «где взять».
const BOX_MIN: float = 96.0
## «Нужно:» — место под слово и шаг иконки с числом.
const NEED_W: float = 64.0
const NEED_STEP: float = 62.0

## Нейрон «Рывка рыбака», как его пакует Neuron.pack: слева (отстаёшь) +1, сверху (рыбы мало) −1, порог 1.
const RUSH_NEURON: int = Neuron.PACKED | ((1 - Neuron.T_MIN) << 16) | (-Neuron.W_MIN) | (-Neuron.W_MIN << 4) \
		| ((1 - Neuron.W_MIN) << 8) | ((-1 - Neuron.W_MIN) << 12)

## Страница: title, line — что делает, cells — [x, y, предмет, подпись], beams —
## [x0, y0, x1, y1, цвет Beams], steps — шаги, quest — задание Звездочёта. Слова — ключи:
## по ним тетрадь узнаёт свою страницу в схеме из кода друга (_base_words); показ переводит.
# i18n: таблица
# TRANSLATORS: тетрадь схем: название, «что делает» и шаги встроенной схемы на лучах; подписи клеток — коротко, как на постройке («ДА» — YES, «ДО» — C, «1 с» — 1 s)
const PAGES: Array = [
	{"title": "Автодверь", "line": "Нажмёшь кнопку — дверь открыта 2 секунды.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.R], [2, 1, IDs.I.BUTTON, "", -1, -1],
			[5, 1, IDs.I.LIGHT_DOOR, "", -1, -1], [5, 0, IDs.I.LIGHT_DOOR, "", -1, -1]],
		"beams": [[0, 1, 5, 1, Beams.R]],
		"steps": ["Огонёк — носиком к двери (ПКМ поворачивает).", "Между ними — кнопка.",
			"E по кнопке — луч бежит в дверь, и она открывается вся.", "Две двери друг над другом — одна створка."]},
	{"title": "Подойдёшь — откроется", "line": "Встанешь на плитку перед дверью — дверь откроется.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.R], [2, 1, IDs.I.PLATE, "", -1, -1],
			[5, 1, IDs.I.LIGHT_DOOR, "", -1, -1], [5, 0, IDs.I.LIGHT_DOOR, "", -1, -1]],
		"beams": [[0, 1, 5, 1, Beams.R]],
		"steps": ["Нажимная плитка лежит на полу перед дверью.", "Огонёк светит сквозь плитку в дверь.",
			"Встанешь — луч пройдёт, дверь откроется. Уйдёшь — закроется.", "Добавь датчик «ДЕНЬ» — ночью не откроется."]},
	{"title": "Кодовый замок", "line": "Дверь открывается, только когда включены ОБА рычага.", "quest": true,
		"cells": [[0, 3, IDs.I.EMBER, "", 0, Beams.R], [2, 3, IDs.I.SHUTTER, "ДА", 0, Shutter.MODE_YES],
			[4, 3, IDs.I.SHUTTER, "ДА", 0, Shutter.MODE_YES],
			[7, 3, IDs.I.LIGHT_DOOR, "", -1, -1], [7, 2, IDs.I.LIGHT_DOOR, "", -1, -1],
			[2, 0, IDs.I.EMBER, "", 1, Beams.G], [2, 1, IDs.I.LEVER, "", -1, -1],
			[4, 0, IDs.I.EMBER, "", 1, Beams.G], [4, 1, IDs.I.LEVER, "", -1, -1]],
		"beams": [[0, 3, 7, 3, Beams.R], [2, 0, 2, 3, Beams.G], [4, 0, 4, 3, Beams.G]],
		"steps": ["Главный огонёк светит в дверь через две заслонки. E по заслонке — режим «ДА».",
			"Над каждой заслонкой — свой огонёк носиком вниз и рычаг.",
			"Включены оба рычага — луч проходит, дверь открыта. Один — закрыта.",
			"Хитрость: третья заслонка «НЕ» с рычагом-ловушкой запирает замок."]},
	{"title": "Выключатель с памятью", "line": "Нажмёшь — дверь открыта насовсем, нажмёшь ещё — закрыта.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.R], [2, 1, IDs.I.BUTTON, "", -1, -1], [4, 1, IDs.I.LATCH, "", -1, -1],
			[7, 1, IDs.I.LIGHT_DOOR, "", -1, -1], [7, 0, IDs.I.LIGHT_DOOR, "", -1, -1]],
		"beams": [[0, 1, 4, 1, Beams.R], [4, 1, 7, 1, Beams.R]],
		"steps": ["Огонёк → кнопка → защёлка → дверь.", "Импульс кнопки включает защёлку — она светит дальше сама.",
			"Второе нажатие выключает. Так же с плиткой: встанешь — свет насовсем.", "E по защёлке — переключить руками."]},
	{"title": "Мигалка", "line": "Лампа мигает сама: луч то есть, то нет.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.G], [2, 1, IDs.I.BLINKER, "1 с", 2, -1], [4, 1, IDs.I.SIGNAL_LAMP, "", -1, -1]],
		"beams": [[0, 1, 4, 1, Beams.G]],
		"steps": ["Огонёк → мигалка → цветная лампа.", "ПКМ по мигалке — чаще или реже: 0,2 · 0,5 · 1 · 2 с.",
			"Вместо лампы — салютница: салют каждую секунду!"]},
	{"title": "Мелодия", "line": "Пианино играют по очереди — сами, по кругу.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.B], [1, 1, IDs.I.BLINKER, "2 с", 3, -1], [3, 1, IDs.I.PIANO, "ДО", 0, -1],
			[4, 1, IDs.I.DELAY, "", 3, -1], [5, 1, IDs.I.PIANO, "МИ", 2, -1], [6, 1, IDs.I.DELAY, "", 3, -1],
			[7, 1, IDs.I.PIANO, "СОЛЬ", 4, -1], [8, 1, IDs.I.DELAY, "", 3, -1], [9, 1, IDs.I.PIANO, "ДО", 7, -1]],
		"beams": [[0, 1, 9, 1, Beams.B]],
		"steps": ["Луч идёт сквозь пианино дальше: пианино → задержка → пианино…",
			"ПКМ по пианино — нота, по задержке — пауза: 0,1 · 0,2 · 0,3 · 0,5 · 1 · 2 с.",
			"Мигалка в начале — мелодия звучит сама. Вместо неё кнопка — по нажатию.",
			"Звучит у всех по сети в один такт."]},
	{"title": "Сигнализация", "line": "Враг подошёл — «мяу!» и салют в небо.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.R], [2, 1, IDs.I.SENSOR, "ВРАГ", 2, -1], [4, 1, IDs.I.PIANO, "СИ", 6, -1],
			[6, 1, IDs.I.LAUNCHER, "", -1, -1]],
		"beams": [[0, 1, 6, 1, Beams.R]],
		"steps": ["Датчик: E — режим «ВРАГ» (враг ближе 8 клеток).", "Пианино мяукает и пропускает луч дальше — в салютницу.",
			"Поставь у входа в базу — услышишь, что идут тени."]},
	{"title": "Автомат с угощением", "line": "Встанешь на плитку — получишь яблоко.",
		"cells": [[0, 2, IDs.I.EMBER, "", 0, Beams.R], [2, 2, IDs.I.PLATE, "", -1, -1], [4, 2, IDs.I.DISPENSER, "→", 0, -1],
			[4, 1, IDs.I.CHEST, "", -1, -1], [6, 2, IDs.I.APPLE, "", -1, -1]],
		"beams": [[0, 2, 4, 2, Beams.R]],
		"steps": ["Раздатчик берёт предмет из сундука рядом и бросает вперёд (ПКМ — куда).",
			"Положи в сундук яблоки, вишни или фонари.", "Встанешь на плитку — одна штука. С мигалкой — раздаёт сам."]},
	{"title": "Нейрон: умная дверь", "line": "Дверь сама учится пускать котиков и не пускать теней.",
		"cells": [[0, 2, IDs.I.EMBER, "", 0, Beams.R], [2, 2, IDs.I.PLATE, "", -1, -1], [4, 2, IDs.I.NEURON, "", 0, -1],
			[4, 0, IDs.I.EMBER, "", 1, Beams.G], [4, 1, IDs.I.SENSOR, "ВРАГ", 2, -1],
			[6, 2, IDs.I.LIGHT_DOOR, "", -1, -1], [6, 1, IDs.I.LIGHT_DOOR, "", -1, -1]],
		"beams": [[0, 2, 4, 2, Beams.R], [4, 0, 4, 2, Beams.G], [4, 2, 6, 2, Beams.G]],
		"steps": ["Огонёк → плитка → нейрон → дверь. Носик нейрона — к двери (ПКМ).",
			"Над нейроном — огонёк носиком вниз и датчик «ВРАГ»: второй вход, сверху.",
			"E у нейрона — окно. Встань на плитку и жми, как надо: «НАДО: ГОРЕТЬ».",
			"Учи на примерах: котик, никого, тень рядом. Ошибок нет — нейрон выучил!"]},
	{"title": "Страж рассвета", "line": "Будильник: на рассвете «мяу-мяу-мяу» — и дверь открыта.",
		"cells": [[0, 2, IDs.I.EMBER, "", 0, Beams.R], [1, 2, IDs.I.SENSOR, "ДЕНЬ", 0, -1], [2, 2, IDs.I.NEURON, "", 0, -1],
			[2, 0, IDs.I.EMBER, "", 1, Beams.G], [2, 1, IDs.I.LEVER, "", -1, -1],
			[3, 2, IDs.I.PIANO, "ДО", 0, -1], [4, 2, IDs.I.DELAY, "", 3, -1], [5, 2, IDs.I.PIANO, "МИ", 2, -1],
			[6, 2, IDs.I.DELAY, "", 3, -1], [7, 2, IDs.I.PIANO, "СОЛЬ", 4, -1], [8, 2, IDs.I.DELAY, "", 3, -1],
			[9, 2, IDs.I.LIGHT_DOOR, "", -1, -1], [9, 1, IDs.I.LIGHT_DOOR, "", -1, -1]],
		"beams": [[0, 2, 2, 2, Beams.R], [2, 0, 2, 2, Beams.G], [2, 2, 9, 2, Beams.G]],
		"steps": ["Огонёк → датчик «ДЕНЬ» → нейрон: глаза Стража ждут рассвета.",
			"Над нейроном — огонёк носиком вниз и рычаг: это будильник.",
			"E у нейрона: порог 2, каждому входу вес +1. Горит, только когда рассвет И будильник.",
			"Дальше пианино и задержки — «мяу-мяу-мяу», и дверь открыта. В доме огонькам нужен уголь."]},
	{"title": "Охрана двора", "line": "Свет зажигает заряд, когда к двору подходит чужой игрок.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.R], [2, 0, IDs.I.SENSOR, "ЧУЖОЙ", 4, -1],
			[4, 0, IDs.I.DYNAMITE, "", -1, -1]],
		"beams": [[0, 0, 4, 0, Beams.R]],
		"steps": ["Направь огонёк на датчик. На ночь положи в огонёк уголь.",
			"Выбери «ЧУЖОЙ». В сети датчик видит чужих в радиусе 8 клеток. Друзей хозяйства пропускает.",
			"Проверь свет лампой. Затем поставь динамит или атомную бомбу на пути луча.",
			"Фитиль загорается один раз при включении света. У чужих домов взрывы запрещены."]},
	{"title": "Пруд дышит", "line": "Рыбы мало — удочка отдыхает, подросла — рыбак снова ловит.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.R], [2, 0, IDs.I.SENSOR, "ПУСТО", 5, -1], [3, 0, IDs.I.WORK_ROD, "", -1, -1]],
		"beams": [[0, 0, 3, 0, Beams.R]],
		"steps": ["Датчик «ПУСТО» — вплотную к удочке. Он смотрит, сколько рыбы в пруду.",
			"Красный луч рабочему месту — «стой». Рыбак уйдёт туда, где есть дело.",
			"В полупустом пруду рыба растёт быстрее всего: за день наловишь больше.",
			"Над землёй огонёк светит днём сам, на ночь положи уголь."]},
	{"title": "Заказ зовёт", "line": "Заказ не набран — работник сразу бежит к верстаку.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.G], [2, 1, IDs.I.SENSOR, "ПУСТО", 5, -1], [2, 0, IDs.I.ORDER_BOX, "", -1, -1],
			[4, 1, IDs.I.WORKBENCH, "", -1, -1]],
		"beams": [[0, 1, 4, 1, Beams.G]],
		"steps": ["Ящик заказа — вплотную к датчику «ПУСТО». Закажи в нём, что нужно.",
			"Зелёный луч рабочему месту — «сюда»: ближний котик приходит первым делом сюда.",
			"Набрали заказ — луч погас, и котик идёт к другим делам.",
			"Так же зови к корзине, пеньку и тележке: датчик рядом с сундуком ждёт, пока он опустеет."]},
	{"title": "Ночная смена", "line": "Днём копим солнце — ночью верстак работает под белым лучом.",
		"cells": [[0, 0, IDs.I.COLLECTOR, "", 0, -1], [2, 0, IDs.I.ACCUMULATOR, "", 0, -1], [4, 0, IDs.I.WORKBENCH, "", -1, -1]],
		"beams": [[0, 0, 2, 0, Beams.W], [2, 0, 4, 0, Beams.W]],
		"steps": ["Коллектор — под открытым небом, носиком к накопителю. Накопитель — носиком к верстаку.",
			"Стемнело — накопитель светит сам. Сильный белый луч — это ночная смена.",
			"За ночь работник берёт ещё рыбку. Нет дела или рыбок в обрез — он спит.",
			"Огонёк для ночной смены слаб, а горелка на угле светит красным — это «стой»."]},
	{"title": "Сначала заказ", "line": "Заказ не набран — прилавок закрыт, товар не уйдёт покупателям.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.R], [2, 1, IDs.I.SENSOR, "ПУСТО", 5, -1], [2, 0, IDs.I.ORDER_BOX, "", -1, -1],
			[4, 1, IDs.I.STALL, "", -1, -1]],
		"beams": [[0, 1, 4, 1, Beams.R]],
		"steps": ["Ящик заказа — вплотную к датчику «ПУСТО». Закажи то, что бережёшь для себя.",
			"Красный луч прилавку — «закрыто»: новые покупатели не придут.",
			"Тех, кто уже пришёл, продавец обслужит: звёзды хозяйства не пострадают.",
			"Заказ набран — луч погас, прилавок открыт, и лишнее идёт на продажу."]},
	{"title": "Заводной подвоз", "line": "Ящик неполон — заводной котик сам везёт вещи из сундука.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.G], [1, 0, IDs.I.BLINKER, "1 с", 2, -1], [2, 0, IDs.I.SENSOR, "ПУСТО", 5, -1],
			[3, 0, IDs.I.MIRROR, "", 1, -1], [2, 1, IDs.I.ORDER_BOX, "", -1, -1], [3, 1, IDs.I.CLOCKWORK, "", 0, 0],
			[5, 1, IDs.I.CHEST, "", -1, -1]],
		"beams": [[0, 0, 3, 0, Beams.G], [3, 0, 3, 1, Beams.G]],
		"steps": ["Пустой пульт получит готовую ленту: возьми, кругом, шаг, положи, кругом, шаг.",
			"В сундук клади один вид вещей и закажи его в ящике. Вещей много — покажи котику «берёт».",
			"Мигалка заводит котика снова и снова, пока датчик видит, что в ящике пусто.",
			"Вместо ящика — горелка или кормушка: рыбку за смену заводной котик не просит."]},
	{"title": "Копилка полна", "line": "Рыбки больше не влезают — пианино мяукает, лампа горит.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.R], [2, 1, IDs.I.SENSOR, "ЯЩИК", 3, -1], [2, 0, IDs.I.FISH_PAIL, "", -1, -1],
			[4, 1, IDs.I.PIANO, "ЛЯ", 5, -1], [6, 1, IDs.I.SIGNAL_LAMP, "", -1, -1]],
		"beams": [[0, 1, 6, 1, Beams.R]],
		"steps": ["Датчик «ЯЩИК» — вплотную к копилке. Он ждёт, когда места не останется.",
			"Копилка полна — «мяу!», и лампа горит, пока ты не заберёшь рыбок.",
			"Полная копилка улов не принимает: забери лишнее или поставь вторую.",
			"Так же следи за сундуком или бочкой: датчик рядом скажет, что полно."]},
	{"title": "Ночь под заказ", "line": "Ночью верстак работает, только пока заказ не набран.",
		"cells": [[0, 1, IDs.I.COLLECTOR, "", 0, -1], [2, 1, IDs.I.ACCUMULATOR, "", 0, -1], [4, 1, IDs.I.SENSOR, "ПУСТО", 5, -1],
			[4, 0, IDs.I.ORDER_BOX, "", -1, -1], [6, 1, IDs.I.WORKBENCH, "", -1, -1]],
		"beams": [[0, 1, 2, 1, Beams.W], [2, 1, 6, 1, Beams.W]],
		"steps": ["Коллектор — под небом, носиком к накопителю. Накопитель — носиком к верстаку.",
			"Между ними датчик «ПУСТО», над ним ящик заказа. Закажи, что нужно к утру.",
			"Стемнело, а заказ не набран — мастер работает и ночью, за ещё одну рыбку.",
			"Заказ набран — луч погас, мастер спит, и ночная рыбка остаётся в копилке."]},
	{"title": "Соперник впереди", "line": "Отстаёшь на ярмарке — пианино мяукает, продавец бежит к прилавку.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.G], [2, 0, IDs.I.SENSOR, "ГОНКА", 6, -1], [4, 0, IDs.I.PIANO, "ДО", 0, -1],
			[6, 0, IDs.I.STALL, "", -1, -1]],
		"beams": [[0, 0, 6, 0, Beams.G]],
		"steps": ["Включи ярмарку в журнале хозяйства. Датчик «ГОНКА» светит, пока ты отстаёшь.",
			"Во вражде он ждёт, когда ты обойдёшь прошлую смену соперника.",
			"Зелёный луч прилавку — «сюда»: продавец бросит другие дела и придёт.",
			"Луч погас — ты впереди! Ночную смену так не зови: плата за неё снимает очки."]},
	{"title": "Копилка под замком", "line": "Враг у двора — пианино мяукает, и красный луч запирает копилку.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.R], [2, 0, IDs.I.SENSOR, "ВРАГ", 2, -1], [4, 0, IDs.I.PIANO, "СИ", 6, -1],
			[6, 0, IDs.I.FISH_PAIL, "", -1, -1]],
		"beams": [[0, 0, 6, 0, Beams.R]],
		"steps": ["Красный луч на копилке — замок. Тени унесут за ночь две рыбки, а не пять.",
			"Хозяину и работникам замок не мешает. На ночь положи в огонёк уголь.",
			"В сети выбери датчику «ЧУЖОЙ»: налётчик унесёт одну рыбку, а не три.",
			"Сторож прогонит врагов совсем, но берёт рыбку за смену. Выбирай!"]},
	{"title": "Гости ночи", "line": "Счётчик запомнит, сколько раз ночью подходили враги.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.R], [2, 0, IDs.I.SENSOR, "ВРАГ", 2, -1], [4, 0, IDs.I.COUNTER, "", -1, -1]],
		"beams": [[0, 0, 4, 0, Beams.R]],
		"steps": ["Поставь датчик «ВРАГ» у копилки или грядки.", "Подошёл враг — луч прошёл, и счётчик прибавил один.",
			"Утром посмотри на число: гостей много — пора ставить сторожа или замок.",
			"Счётчик в другом месте покажет, откуда враги ходят чаще."]},
	{"title": "Рывок рыбака", "line": "Отстаёшь, а рыба в пруду есть — нейрон зовёт рыбака.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.G], [2, 1, IDs.I.SENSOR, "ГОНКА", 6, -1], [4, 1, IDs.I.NEURON, "", 0, RUSH_NEURON],
			[5, 1, IDs.I.WORK_ROD, "", -1, -1], [7, 0, IDs.I.EMBER, "", 2, Beams.G], [5, 0, IDs.I.SENSOR, "ПУСТО", 5, -1],
			[4, 0, IDs.I.MIRROR, "", 0, -1]],
		"beams": [[0, 1, 4, 1, Beams.G], [4, 1, 5, 1, Beams.G], [7, 0, 4, 0, Beams.G], [4, 0, 4, 1, Beams.G]],
		"steps": ["Поставь удочку у пруда и включи ярмарку в журнале хозяйства.",
			"Слева «ГОНКА»: отстаёшь — нейрону «за». Сверху «ПУСТО»: рыбы мало — «против».",
			"«За» без «против» — нейрон светит удочке, и рыбак бросает другие дела.",
			"Рыбы мало — рыбака не зовут: пруд отдохнёт, и улов завтра будет больше."]},
	{"title": "Светофор двора", "line": "Одна лампа: красная — копилка полна, зелёная — заказ не набран.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.R], [2, 1, IDs.I.SENSOR, "ЯЩИК", 3, -1], [2, 0, IDs.I.FISH_PAIL, "", -1, -1],
			[4, 1, IDs.I.MIXER, "", 3, -1], [4, 0, IDs.I.SIGNAL_LAMP, "", -1, -1], [8, 1, IDs.I.EMBER, "", 2, Beams.G],
			[6, 1, IDs.I.SENSOR, "ПУСТО", 5, -1], [6, 0, IDs.I.ORDER_BOX, "", -1, -1]],
		"beams": [[0, 1, 4, 1, Beams.R], [8, 1, 4, 1, Beams.G], [4, 1, 4, 0, Beams.R | Beams.G]],
		"steps": ["Слева датчик «ЯЩИК» под копилкой, справа «ПУСТО» под ящиком заказа.",
			"Смеситель носиком вверх складывает лучи, лампа показывает, что вышло.",
			"Красный — забери рыбок, зелёный — заказ ещё не набран, жёлтый — и то и другое.",
			"Лампа не горит — всё в порядке, можно идти играть."]},
	{"title": "Световой капкан", "line": "Лазутчик полез в копилку — и замок захлопнулся у него за спиной.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.R], [2, 0, IDs.I.SENSOR, "ВРАГ", 2, -1], [3, 0, IDs.I.DELAY, "2 с", 5, -1],
			[4, 0, IDs.I.DELAY, "2 с", 5, -1], [5, 0, IDs.I.PIANO, "СИ", 6, -1], [6, 0, IDs.I.FISH_PAIL, "", -1, -1]],
		"beams": [[0, 0, 6, 0, Beams.R]],
		"steps": ["Датчик видит врага, но две задержки по 2 с дают ему подойти к копилке.",
			"Замок захлопнулся, пока лазутчик возится, — пойман! Сосед платит три рыбки.",
			"Замок горел заранее или мигает — лазутчик не поверит и просто уйдёт.",
			"На ночь положи в огонёк уголь. Без схемы можно и рычагом — но не спи!"]},
	{"title": "Заводной сторож", "line": "Враг у копилки — заводной котик выходит в обход и ловит лазутчика.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.R], [2, 0, IDs.I.SENSOR, "ВРАГ", 2, -1], [4, 0, IDs.I.CLOCKWORK, "", 0, 1],
			[7, 0, IDs.I.FISH_PAIL, "", -1, -1]],
		"beams": [[0, 0, 4, 0, Beams.R]],
		"steps": ["Датчик увидел врага — луч завёл котика. Копилка — у него на пути.",
			"Готовая лента: девять раз четыре шага и кругом. Пол нужен ровный.",
			"Наехал на лазутчика — пойман, сосед откупается. Стоящий котик не ловит.",
			"На ночь положи в огонёк уголь. Рыбку за смену этот сторож не просит."]},
	{"title": "Заводной лазутчик", "line": "Ночью вражды котик сам снимет рыбок с крючков соседа.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.G], [1, 0, IDs.I.BUTTON, "", -1, -1], [2, 0, IDs.I.CLOCKWORK, "", 0, 2]],
		"beams": [[0, 0, 2, 0, Beams.G]],
		"steps": ["Поставь пульт за краем двора соседа, на уровне настила. Котик — носом к копилке.",
			"Готовая лента: дойти до копилки, «возьми» и семь «жди» — пять раз.",
			"Жми кнопку так, чтобы «возьми» пришлось на тёмный замок. Горел — пробуй ещё, всего три раза.",
			"Замок мигает чаще — вместо семи «жди» оставь три. Сам стой неподалёку."]},
	{"title": "Заводной шахтёр", "line": "Котик сам копает забой ряд за рядом — руда ложится в сундук.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.R], [1, 0, IDs.I.LEVER, "", -1, -1], [2, 0, IDs.I.BLINKER, "1 с", 2, -1],
			[3, 0, IDs.I.MIRROR, "", 1, -1], [3, 1, IDs.I.CLOCKWORK, "", 1, 3], [4, 1, IDs.I.CHEST, "", -1, -1]],
		"beams": [[0, 0, 3, 0, Beams.R], [3, 0, 3, 1, Beams.R]],
		"steps": ["Выкопай нишу 5 на 2 поглубже: там больше руды. В огонёк положи уголь.",
			"Рычаг вниз — котик копает ряд, а мигалка пускает его на следующий, ниже.",
			"Он дойдёт до конца поводка: двенадцать клеток вниз. Сундук полон — встанет.",
			"Забрал руду — ставь схему на дно забоя, там готовая ниша. Спускайся вдоль стенки: падать больно."]},
	{"title": "Шахтёр зовёт", "line": "Котик докопал — пианино мяукает, лампа мигает: забери руду.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.R], [1, 0, IDs.I.LEVER, "", -1, -1], [2, 0, IDs.I.BLINKER, "1 с", 2, -1],
			[3, 0, IDs.I.MIRROR, "", 1, 1], [3, 1, IDs.I.CLOCKWORK, "", 1, 3], [4, 0, IDs.I.SENSOR, "ЯЩИК", 3, -1],
			[4, 1, IDs.I.CHEST, "", -1, -1], [5, 0, IDs.I.PIANO, "ЛЯ", 5, -1], [6, 0, IDs.I.SIGNAL_LAMP, "", -1, -1]],
		"beams": [[0, 0, 6, 0, Beams.R], [3, 0, 3, 1, Beams.R]],
		"steps": ["Это «Заводной шахтёр» с голосом. Уже стоит такой — добавь датчик, пианино и лампу.",
			"Зеркало раздвой (E): половина луча пускает котика, половина идёт в датчик «ЯЩИК».",
			"Пока котик копает, тихо. Докопал и встал — «мяу!»: слышно за сорок клеток.",
			"Забрал руду — пианино молчит. Поставь схему на дно забоя, и он начнёт снова."]},
	{"title": "Червь сыт", "line": "Раздатчик сам кладёт лакомства в кормушку — червь не засыпает.",
		"cells": [[0, 1, IDs.I.EMBER, "", 0, Beams.G], [1, 1, IDs.I.BLINKER, "1 с", 2, -1], [2, 1, IDs.I.DISPENSER, "", 0, -1],
			[2, 0, IDs.I.CHEST, "", -1, -1], [3, 1, IDs.I.WORM_FEEDER, "", -1, -1]],
		"beams": [[0, 1, 2, 1, Beams.G]],
		"steps": ["Кормушка — у норы. Раздатчик — носиком к ней, сундук — на нём сверху.",
			"В сундук клади только лакомства: вишни, яблоки, кокосы, грибы, шишки.",
			"Кормушка полна — раздатчик ждёт, и ничего не пропадает.",
			"Одно лакомство — один рейс за рудой. На ночь положи в огонёк уголь."]},
	{"title": "Горелка на ночь", "line": "Днём огонёк велит горелке стоять, ночью она светит сама.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.R], [2, 0, IDs.I.SENSOR, "ДЕНЬ", 0, -1], [4, 0, IDs.I.BURNER, "", -1, -1]],
		"beams": [[0, 0, 4, 0, Beams.R]],
		"steps": ["Красный луч огонька для горелки — «стой»: пламя гаснет, уголь ждёт в топке.",
			"Огонёк ставь под открытым небом: днём он горит от солнца даром.",
			"Стемнело — датчик «ДЕНЬ» гасит луч, и горелка загорается сама.",
			"Углей за сутки уйдёт втрое меньше. Сундук рядом сам кладёт их в топку."]},
	{"title": "Заводная пекарня", "line": "Пироги кончились — заводной котик сам несёт плоды в печку.",
		"cells": [[1, 0, IDs.I.EMBER, "", 1, Beams.G], [1, 1, IDs.I.BLINKER, "1 с", 2, -1], [1, 2, IDs.I.SENSOR, "ПУСТО", 5, -1],
			[0, 2, IDs.I.ORDER_BOX, "", -1, -1], [0, 3, IDs.I.OVEN, "", -1, -1], [1, 3, IDs.I.CLOCKWORK, "", 0, 0],
			[3, 3, IDs.I.CHEST, "", -1, -1]],
		"beams": [[1, 0, 1, 3, Beams.G]],
		"steps": ["Закажи пироги в ящике над печкой. Муку, яйца и уголь положи в печку сам.",
			"В сундук клади только плоды: котик возьмёт четыре и отнесёт в печку.",
			"Испёкся пирог — лёг в ящик. Заказ набран — луч погас, и котик ждёт.",
			"Прилавок рядом продаёт пироги прямо из ящика — с третьей звезды хозяйства."]},
	{"title": "Отзовись!", "line": "Лампа и пианино зовут: коротко, коротко, длинно.",
		"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.B], [1, 0, IDs.I.BLINKER, "0,5 с", 1, -1], [2, 0, IDs.I.BLINKER, "2 с", 3, -1],
			[3, 0, IDs.I.PIANO, "СОЛЬ", 4, -1], [4, 0, IDs.I.SIGNAL_LAMP, "", -1, -1], [5, 0, IDs.I.PIANO, "ДО", 7, -1],
			[6, 0, IDs.I.DELAY, "2 с", 5, -1], [7, 0, IDs.I.BLINKER, "2 с", 3, -1], [8, 0, IDs.I.BLINKER, "1 с", 2, -1],
			[9, 0, IDs.I.EMBER, "", 2, Beams.B]],
		"beams": [[0, 0, 4, 0, Beams.B], [9, 0, 4, 0, Beams.B]],
		"steps": ["Две мигалки подряд светят, только когда горят обе: слева «коротко, коротко», справа «длинно».",
			"Задержка 2 с ставит длинный луч в паузу после коротких, а лампа складывает оба луча.",
			"Так мигал маяк Первой семёрки. Где снизу стучат в колокольчик, вечером ответят и лампе.",
			"На ночь положи в огоньки уголь. Мигать можно и самому: огонёк, рычаг и лампа."]},
]
## Своих схем в профиле не больше (каталог docs/schemes — двадцать четыре, и свои сверх того);
## схем мира (сервера) — не больше; блоков в схеме — не больше.
const MINE_MAX: int = 40
const WORLD_MAX: int = 24
const CELLS_MAX: int = 64

## Открытая страница — номер в pages(): сначала встроенные, потом «мои», потом схемы мира.
var page: int = 0
## Сдвиг списка слева (колесо или палец), строк.
var list_scroll: int = 0
var _drag_acc: float = 0.0
## «Сейчас пригодится»: советы двору (SchemeAdvice.picks) на миг, когда тетрадь открыли.
var advice: Array = []
## Советы, чью страницу тетрадь уже открывала сама: второй раз она остаётся там, где её закрыли.
var _advised: Dictionary = {}
## Последняя строка-ответ тетради («Запомнила!», «Рядом нет блоков…») — проверки.
var last_note: String = ""
## Последний код, который тетрадь положила в буфер обмена («Код»).
var last_code: String = ""
var _share_panel: FriendSharePanel


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


## Открыть тетрадь; p ≥ 0 — на этой странице. Пока задание Звездочёта не сдано —
## сразу на «Кодовом замке».
## Есть новый совет двору — на его странице: до «Пруд дышит» иначе двенадцать страниц.
func open(p: int = -1) -> void:
	advice = SchemeAdvice.picks(UI.player)
	if p >= 0:
		page = clampi(p, 0, pages().size() - 1)
	elif Game.lock_quest == 1:
		page = quest_page()
	elif not advice.is_empty() and not GhostPlan.any() and not _advised.has(String(advice[0]["title"])):
		page = int(advice[0]["page"])
		list_scroll = 0
	if not advice.is_empty() and int(advice[0]["page"]) == page:
		_advised[String(advice[0]["title"])] = true
	page = clampi(page, 0, pages().size() - 1)
	_opened_frame = Engine.get_physics_frames()
	cancel_rename()
	visible = true
	_reveal()
	queue_redraw()


## Закрыть тетрадь. Имя схемы, которое как раз писали, — записать: закрыть окно не значит
## передумать.
func close() -> void:
	close_share()
	if renaming():
		finish_rename(name_edit.text)
	visible = false


## Окно «Поделиться» поверх тетради открыто — закрыть только его: «Назад» Android, как Esc,
## возвращает в тетрадь, а не закрывает её. true — окно было открыто.
func close_share() -> bool:
	if is_instance_valid(_share_panel) and _share_panel.visible:
		_share_panel.hide()
		return true
	return false


static func quest_page() -> int:
	for i in PAGES.size():
		if bool(PAGES[i].get("quest", false)):
			return i
	return 0


## Все страницы: [{src: "base" | "mine" | "world", i: номер в своём списке, s: схема}].
static func pages() -> Array:
	var out: Array = []
	for i in PAGES.size():
		out.append({"src": "base", "i": i, "s": PAGES[i]})
	var mine: Array = Profile.read_schemes()
	for i in mine.size():
		if Net.is_online() and mine[i].has("offline_copy"):
			continue   # непроверенная копия остаётся в одиночной игре
		var c: Dictionary = clean(mine[i])
		if not c.is_empty():
			out.append({"src": "mine", "i": i, "s": c, "offline": mine[i].has("offline_copy")})
	for i in Game.world_schemes.size():
		out.append({"src": "world", "i": i, "s": Game.world_schemes[i]})
	return out


## Страница со схемой по её названию (−1 — такой нет): призрак помнит название, а не страницу.
static func page_titled(title: String) -> int:
	var ps: Array = pages()
	for i in ps.size():
		if String(ps[i]["s"].get("title", "")) == title:
			return i
	return -1


func current() -> Dictionary:
	var ps: Array = pages()
	return ps[clampi(page, 0, ps.size() - 1)]


## Что нужно для встроенной страницы i: предмет → сколько (без угощения).
static func need(i: int) -> Dictionary:
	return need_of(PAGES[i])


static func need_of(s: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for c in s.get("cells", []):
		var id: int = int(c[2])
		if GhostPlan.kind_of(id) == "" and not GhostPlan.TILE_ITEMS.has(id):
			continue
		out[id] = int(out.get(id, 0)) + 1
	return out


## Схема из файла, сети или профиля — только простые поля и в пределах: битое — {}.
static func clean(v) -> Dictionary:
	if not (v is Dictionary):
		return {}
	var d: Dictionary = v
	var cells: Array = []
	for c in d.get("cells", []):
		if not (c is Array) or (c as Array).size() < 4:
			continue
		var item: int = int(c[2])
		if not DB.item_defs.has(item) or item == IDs.I.NONE:
			continue
		var x: int = int(c[0])
		var y: int = int(c[1])
		if x < 0 or y < 0 or x > 24 or y > 16:
			continue
		cells.append([x, y, item, String(c[3]).left(6), int(c[4]) if c.size() > 4 else -1,
				int(c[5]) if c.size() > 5 else -1])
		if cells.size() >= CELLS_MAX:
			break
	if cells.is_empty():
		return {}
	var beams: Array = []
	for b in d.get("beams", []):
		if b is Array and (b as Array).size() >= 5 and beams.size() < 24:
			beams.append([clampi(int(b[0]), 0, 24), clampi(int(b[1]), 0, 16), clampi(int(b[2]), 0, 24),
					clampi(int(b[3]), 0, 16), int(b[4]) & 7])
	var steps: Array = []
	for st in d.get("steps", []):
		if steps.size() < 4:
			steps.append(String(st).left(120))
	return {"title": String(d.get("title", GhostPlan.UNTITLED)).left(40), "line": String(d.get("line", "")).left(120),
			"cells": cells, "beams": beams, "steps": steps, "by": String(d.get("by", "")).left(24)}


static var _own_title_re: RegEx = null


## Название, которое тетрадь даёт сама: «Моя схема 3», «Схема друга 2», «Схема на 7 блоков».
static func own_title(t: String) -> bool:
	if _own_title_re == null:
		_own_title_re = RegEx.new()
		_own_title_re.compile("^(Моя схема|Схема друга|Схема на \\d{1,2} блок(а|ов)?)( \\d{1,3})?$")   # i18n: нет — ключи названий
	return _own_title_re.search(t) != null


## Слова схемы — одной из встроенных страниц: их писали мы, а не игрок.
static func _base_words(c: Dictionary) -> bool:
	for p in PAGES:
		if String(p["title"]) == String(c["title"]) and String(p["line"]) == String(c["line"]) \
				and Array(p["steps"]) == Array(c["steps"]):
			return true
	return false


## Схема из чужих рук — код друга, тетрадь мира — в виде, который можно показать ребёнку.
## Название, строка «что делает» и шаги — такой же свой текст игрока, как в чате, только
## живёт он в тетради мира неделями и виден всем, кто туда зайдёт. Поэтому:
##  * подписи клеток — только те, что ставит сама игра (GhostPlan.label_ok);
##  * слова проходят фильтр чата (ChatFilter): грубое и личное заменяется на «мяу» и «мур»;
##  * free = false — своего текста здесь нет (режим игры или настройка «Чат по сети» —
##    «только готовые фразы» либо «выключен»): остаются слова, которые пишет сама тетрадь,
##    — встроенные страницы и «Моя схема 3»; прочее название заменяется на «Схема на 7
##    блоков», строка и шаги — на те, что тетрадь пишет в запомненную схему.
## Повторный вызов ничего не меняет. {} — схема битая.
static func tame(v, free: bool = true) -> Dictionary:
	var c: Dictionary = clean(v)
	if c.is_empty():
		return {}
	for cell in c["cells"]:
		if not GhostPlan.label_ok(String(cell[3])):
			cell[3] = ""
	LightScreen.tame_cells(c["cells"], free)
	c["by"] = String(ChatFilter.clean(String(c["by"]), 24)["text"])
	if _base_words(c):
		return c
	var n: int = (c["cells"] as Array).size()
	if not free:
		if not own_title(String(c["title"])):
			c["title"] = GhostPlan.TITLE_BLOCKS % GhostPlan.blocks_key(n)
		c["line"] = GhostPlan.auto_line(String(c["by"]), n)
		c["steps"] = Array(GhostPlan.AUTO_STEPS)
		return c
	c["title"] = String(ChatFilter.clean(String(c["title"]), 40)["text"])
	if String(c["title"]) == "":
		c["title"] = GhostPlan.UNTITLED
	c["line"] = String(ChatFilter.clean(String(c["line"]), 120)["text"])
	var steps: Array = []
	for st in c["steps"]:
		var shown: String = String(ChatFilter.clean(String(st), 120)["text"])
		if shown != "":
			steps.append(shown)
	c["steps"] = steps
	return c


## Наименьший размер окна для места room (px холста): по нему UI подбирает коэффициент.
static func min_size(room: Vector2, touch: bool) -> Vector2:
	if room.y > room.x * 1.1:
		return MIN_TALL
	return MIN_WIDE if touch else MIN_DESK


## Раскладка: окно, колонка списка и страница (координаты окна).
var _pr: Rect2 = Rect2(Vector2.ZERO, MIN_DESK)
var _list: Rect2 = Rect2()
var _pg: Rect2 = Rect2()
var _tall: bool = false
var _row_h: float = ROW
var _vis_rows: int = 12
var _lay_key: Array = []
## Кадр физики, на котором тетрадь открыли (UI.open_guard).
var _opened_frame: int = -100000


## Разложить окно под нынешний экран: лёжа — список слева и страница справа, стоя —
## список сверху и страница под ним. Считается заново, когда сменились размер или управление.
func _layout() -> void:
	var key: Array = [size, scale.x * UI.ui_scale, UI.touch_on, _rows().size()]
	if key == _lay_key:
		return
	_lay_key = key
	var touch: bool = UI.touch_on
	var room: Vector2 = UI.window_room().size
	_tall = room.y > room.x * 1.1
	_pr = UI.window_rect(self, MAX_TALL if _tall else MAX_COLS)
	_pr.size = _pr.size.max(min_size(room, touch))
	var o: Vector2 = _pr.position
	var top: float = o.y + (60.0 if touch else 56.0)
	var bottom: float = o.y + _pr.size.y - 28.0
	_row_h = ROW_TOUCH if touch else ROW
	var all_rows: int = _rows().size()
	if _tall:
		# Стоя: список — не больше половины высоты и не длиннее самих строк.
		_vis_rows = clampi(int(floor((bottom - top) * 0.45 / _row_h)), 3, all_rows)
		_list = Rect2(o.x + 16.0, top, _pr.size.x - 32.0, float(_vis_rows) * _row_h)
		_pg = Rect2(o.x + 16.0, _list.end.y + 14.0, _pr.size.x - 32.0, bottom - _list.end.y - 14.0)
	else:
		_vis_rows = maxi(3, int(floor((bottom - top) / _row_h)))
		_list = Rect2(o.x + 16.0, top, LIST_W, float(_vis_rows) * _row_h)
		_pg = Rect2(o.x + 16.0 + LIST_W + 18.0, top, _pr.size.x - 32.0 - LIST_W - 18.0, bottom - top)
	list_scroll = clampi(list_scroll, 0, _max_list_scroll())


func _max_list_scroll() -> int:
	return maxi(0, _rows().size() - _vis_rows)


func _panel_pos() -> Vector2:
	_layout()
	return _pr.position


func _panel_size() -> Vector2:
	_layout()
	return _pr.size


## «✕» — закрыть. У пальца кнопки шапки крупнее.
func _close_rect() -> Rect2:
	var s: Vector2 = Vector2(48.0, 44.0) if UI.touch_on else Vector2(30.0, 30.0)
	return Rect2(_panel_pos() + Vector2(_panel_size().x - 12.0 - s.x, 7.0), s)


## Вкладка «Журнал» — к журналу экспедиции.
func _tab_rect() -> Rect2:
	var s: Vector2 = Vector2(150.0, 44.0) if UI.touch_on else Vector2(152.0, 30.0)
	return Rect2(Vector2(_close_rect().position.x - 8.0 - s.x, _close_rect().position.y), s)


## Сверху списка — действия с открытой схемой, дальше страницы и заголовки разделов.
func _rows() -> Array:
	var out: Array = [{"kind": "capture", "text": tr("+ Запомнить мою схему")},
			{"kind": "paste", "text": tr("+ Вставить схему по коду")},
			{"kind": "friend_share", "text": tr("Поделиться")}]
	if not advice.is_empty():
		out.append({"kind": "head", "text": tr("СЕЙЧАС ПРИГОДИТСЯ")})
		for e in advice:
			out.append({"kind": "page", "page": int(e["page"]), "advice": true})
		out.append({"kind": "head", "text": tr("ВСЕ СХЕМЫ")})
	var ps: Array = pages()
	var last: String = ""
	for i in ps.size():
		var src: String = String(ps[i]["src"])
		if src != last and src != "base":
			out.append({"kind": "head", "text": tr("МОИ СХЕМЫ") if src == "mine" else tr("СХЕМЫ ЭТОГО МИРА")})
		last = src
		out.append({"kind": "page", "page": i})
	return out


## Прокрутить список так, чтобы строка открытой страницы была видна (новая своя схема
## встаёт в самый низ списка).
func _reveal() -> void:
	_layout()
	var rows: Array = _rows()
	for k in range(list_scroll, mini(list_scroll + _vis_rows, rows.size())):
		if rows[k]["kind"] == "page" and int(rows[k]["page"]) == page:
			return   # уже на виду — хотя бы в «Сейчас пригодится»
	for k in rows.size():
		if rows[k]["kind"] == "page" and int(rows[k]["page"]) == page and not rows[k].get("advice", false):
			if k < list_scroll:
				list_scroll = k
			elif k >= list_scroll + _vis_rows:
				list_scroll = k - _vis_rows + 1
			break
	list_scroll = clampi(list_scroll, 0, _max_list_scroll())


func _row_rect(k: int) -> Rect2:
	_layout()
	return Rect2(_list.position + Vector2(0, float(k) * _row_h), Vector2(_list.size.x, _row_h - 4.0))


## Кнопки страницы: построить (или убрать призрак), код схемы — у всех; поделиться с миром
## и удалить — у своих. Ширина — по надписи: в узком окне (экран стоя) ряд должен влезть.
func _buttons() -> Array:
	_layout()
	var cur: Dictionary = current()
	var building: bool = GhostPlan.active != null and is_instance_valid(GhostPlan.active)
	# В мастерской (ADR-011) схема встаёт целиком — и кнопка называется по делу.
	var list: Array = [["build", tr("Поставить схему") if Game.creative else tr("Построить по схеме")]]
	# Чего не хватает, кузнец пришлёт за рыбки (SchemeKit).
	var fish: int = _kit_cost(cur["s"])
	if fish > 0:
		list.append(["kit", tr("Детали за %s") % CityShop.price_text(fish)])
	if building:
		list.append(["stop", tr("Убрать") if _tall else tr("Убрать призрак")])
	list.append(["code", tr("Код", "кнопка схемы")])
	if String(cur["src"]) == "mine":
		if not cur.get("offline", false):
			list.append(["share", tr("В мир")])
		list.append(["del", tr("Удалить")])
	var out: Array = []
	var font: Font = ThemeDB.fallback_font
	var bh: float = _btn_h()
	var x: float = _pg.position.x
	var y: float = _pg.end.y - bh
	for e in list:
		var w: float = ceilf(font.get_string_size(String(e[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"]).x) + 24.0
		out.append({"id": String(e[0]), "text": String(e[1]), "r": Rect2(Vector2(x, y), Vector2(w, bh))})
		x += w + 8.0
	return out


## Сколько рыбок стоят детали, которых не хватает схеме s (0 — всё есть или здесь их не заказать).
func _kit_cost(s: Dictionary) -> int:
	var p = UI.player
	if p == null or not is_instance_valid(p) or not SchemeKit.open_here():
		return 0
	return SchemeKit.cost(SchemeKit.parts_for(s, p.inv, standing(advice_of(page))))


## Высота кнопок страницы: у пальца — крупнее.
func _btn_h() -> float:
	return 42.0 if UI.touch_on else 32.0


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if not mb.pressed:
			return
		_layout()
		# Пишут имя схемы, а нажали мимо строки ввода — имя записано; щелчок только для этого.
		if renaming():
			finish_rename(name_edit.text)
			if mb.button_index == MOUSE_BUTTON_LEFT:
				return
		var over_list: bool = _list.grow(8.0).has_point(mb.position)
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if over_list:
				list_scroll = maxi(0, list_scroll - 1)
			else:
				page = maxi(0, page - 1)
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if over_list:
				list_scroll = mini(list_scroll + 1, _max_list_scroll())
			else:
				page = mini(pages().size() - 1, page + 1)
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.device == InputEvent.DEVICE_ID_EMULATION and UI.open_guard(_opened_frame):
				return
			click(mb.position)
	elif event is InputEventScreenDrag:
		_layout()
		_drag_acc += (event as InputEventScreenDrag).relative.y
		while absf(_drag_acc) >= _row_h:
			var step: int = -1 if _drag_acc > 0.0 else 1
			_drag_acc -= _row_h * float(-step)
			list_scroll = clampi(list_scroll + step, 0, _max_list_scroll())
		queue_redraw()
	elif event is InputEventMouseMotion:
		queue_redraw()


func click(pos: Vector2) -> void:
	if renaming():
		finish_rename(name_edit.text)
		return
	if _close_rect().has_point(pos):
		close()
		return
	if _title_rect().has_point(pos):
		start_rename()
		return
	if _tab_rect().has_point(pos):
		close()
		UI.toggle_journal()
		return
	for b in _buttons():
		if (b["r"] as Rect2).has_point(pos):
			press(String(b["id"]))
			return
	var rows: Array = _rows()
	for k in _vis_rows:
		var ri: int = k + list_scroll
		if ri >= rows.size():
			break
		if _row_rect(k).has_point(pos):
			var row: Dictionary = rows[ri]
			if row["kind"] == "page":
				page = int(row["page"])
			elif row["kind"] == "capture":
				capture()
			elif row["kind"] == "paste":
				paste_code()
			elif row["kind"] == "friend_share":
				press("friend_share")
			queue_redraw()
			return


## Действия страницы: build — призрак; kit — призрак и детали за рыбки; stop — убрать; code — старый код схемы;
## friend_share — предпросмотр очищенной копии; share — схему в мир; del — удалить свою.
func press(id: String) -> void:
	var cur: Dictionary = current()
	match id:
		"code":
			copy_code()
		"friend_share":
			if is_instance_valid(_share_panel) and _share_panel.visible:
				return
			_share_panel = FriendSharePanel.new()
			add_child(_share_panel)
			_share_panel.open_send(FriendShare.scheme(cur["s"]))
		"build", "kit":
			var p = UI.player
			if p == null or not is_instance_valid(p):
				return
			var s: Dictionary = cur["s"]
			# Призрак этой схемы уже стоит — только дозаказать.
			if id == "kit" and SchemeKit.placed(s):
				close()
				p.scheme_kit_buy()
				return
			# Редактор карты (ADR-011, этап М5): котика нет — схема идёт к курсору, клик ставит
			# её целиком в это место, и можно ставить ещё.
			if Game.editing and MapEditor.instance != null and is_instance_valid(MapEditor.instance):
				close()
				MapEditor.instance.arm_stamp(s)
				last_note = tr("Схема «%s» — у курсора: клик ставит её целиком.") % GhostPlan.title_shown(String(s["title"]))
				return
			var pick: Dictionary = advice_of(page)
			var spot: Dictionary = GhostPlan.spot_for(p, s, pick.get("cell", GhostPlan.NO_CELL))
			var ghost: GhostPlan = GhostPlan.start(spot["s"], spot["at"])
			close()
			if Game.creative:
				# Мастерская (ADR-011, этап М3): схема встаёт целиком, блоки даром, огоньки с углём.
				var built: int = ghost.build_all(p)
				var left: int = ghost.pending()
				if left == 0:
					# В ленту про это уже сказал сам призрак («Схема … собрана! Включай и пробуй») —
					# второй строкой то же самое не повторяем.
					last_note = tr("Схема «%s» поставлена целиком: блоки даром, огоньки с углём.") % GhostPlan.title_shown(String(s["title"]))
				else:
					_say(tr("Схема «%s»: встало %s, ждёт %s. Освободи красные клетки и нажми на призрак — блок встанет сам.")
							% [GhostPlan.title_shown(String(s["title"])), GhostPlan.blocks(built), GhostPlan.blocks(left)])
				_reveal()
				queue_redraw()
				return
			if spot["join"] != GhostPlan.NO_CELL:
				_say(tr("Призрак схемы «%s» встал к твоей постройке: %s — %s. Нажимай на призраки: блоки встанут и настроятся сами!")
						% [GhostPlan.title_shown(String(s["title"])), join_name(spot["join"]), join_way(p, spot["join"])])
			else:
				_say(tr("Призрак схемы «%s» — рядом с тобой. Нажимай на призраки: нужный блок встанет и настроится сам!")
						% GhostPlan.title_shown(String(s["title"])))
			# Чего не хватает и что мешает — сразу, а не красными рамками без слов.
			if id == "kit":
				p.scheme_kit_buy()
			var lack: String = lack_text(GhostPlan.missing(s, p.inv)) if id == "build" else ""
			if lack != "":
				Game.notify(tr("Для схемы не хватает: %s") % lack, Color(1.0, 0.86, 0.45))
			if ghost.blocked() > 0:
				Game.notify(tr("Призраку тесно: красные клетки заняты (%d). Освободи их или встань на свободное место")
						% ghost.blocked(), Color(1.0, 0.75, 0.55))
		"stop":
			GhostPlan.stop()
			_say(tr("Призрак убран."))
		"share":
			if cur.get("offline", false):
				return
			var nick: String = String(UI.player.nick) if UI.player != null else tr("котик")
			Game.share_scheme(cur["s"], nick)
			_say(tr("Схема «%s» — в тетради этого мира: её увидят все, кто здесь играет.") % GhostPlan.title_shown(String(cur["s"]["title"])))
		"del":
			var mine: Array = Profile.read_schemes()
			var i: int = int(cur["i"])
			if i >= 0 and i < mine.size():
				mine.remove_at(i)
				Profile.write_schemes(mine)
			page = clampi(page - 1, 0, pages().size() - 1)
			_say(tr("Схема удалена."))
	_reveal()
	queue_redraw()


## «Пианино ×2, задержка» — список недостающих блоков (предмет → сколько) одной строкой.
static func lack_text(lack: Dictionary) -> String:
	var ids: Array = lack.keys()
	ids.sort()
	var parts: PackedStringArray = []
	for id in ids:
		var name: String = Tr.lower(Tr.s(DB.item_name(int(id))))
		parts.append(name if int(lack[id]) == 1 else "%s ×%d" % [name, int(lack[id])])
	return ", ".join(parts)


## «Запомнить мою схему»: блоки логики вокруг котика — новая страница «Моя схема N».
func capture() -> void:
	var p = UI.player
	if p == null or not is_instance_valid(p):
		return
	var nick: String = String(p.nick) if String(p.nick) != "" else tr("котик")
	# В редакторе карты котика нет: «рядом» — вокруг клетки, где был курсор.
	var editing: bool = Game.editing and MapEditor.instance != null and is_instance_valid(MapEditor.instance) \
			and MapEditor.instance.focus != MapEditor.NO_CELL
	var center: Vector2i = MapEditor.instance.focus if editing else World.world_to_cell(p.global_position)
	var s: Dictionary = GhostPlan.capture(center, nick)
	if s.is_empty():
		_say(tr("У курсора нет блоков логики. Наведи на низ своей схемы и открой тетрадь.") if editing
				else tr("Рядом нет блоков логики. Построй схему и встань рядом с ней."))
		return
	var mine: Array = Profile.read_schemes()
	s["title"] = GhostPlan.TITLE_MINE % (mine.size() + 1)
	mine.append(clean(s))
	while mine.size() > MINE_MAX:
		mine.remove_at(0)
	Profile.write_schemes(mine)
	page = PAGES.size() + mine.size() - 1
	_reveal()
	_say(tr("Запомнила «%s»: %s. Нажми на название — дай ей имя. «Код» — отправить другу, «В мир» — всем на сервере.") % [
			GhostPlan.title_shown(String(s["title"])), GhostPlan.blocks((s["cells"] as Array).size())])


# ------------------------------------------------------------------ КОД СХЕМЫ
## Схема одной строкой (SchemeCode): её отправляют другу, кладут в каталог и вставляют
## обратно — получается страница «Мои схемы» с призраком «Построить по схеме».

## Есть ли у системы буфер обмена (без окна — нет).
static func clipboard_ok() -> bool:
	return DisplayServer.get_name() != "headless" and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)


## «Код»: схема открытой страницы — в буфер обмена.
func copy_code() -> String:
	var s: Dictionary = current()["s"]
	last_code = SchemeCode.encode(s)
	if last_code == "":
		_say(tr("В этой схеме нет блоков — кода не получилось."))
		return ""
	if clipboard_ok():
		DisplayServer.clipboard_set(last_code)
	_say(tr("Код схемы «%s» скопирован. Отправь его другу: у него «+ Вставить схему по коду».") % GhostPlan.title_shown(String(s["title"])))
	return last_code


## «+ Вставить схему по коду»: код из буфера обмена (или из text) — новая страница «Мои схемы».
func paste_code(text: String = "") -> bool:
	if text == "" and clipboard_ok():
		text = DisplayServer.clipboard_get()
	if text.strip_edges() == "":
		_say(tr("Буфер обмена пуст. Скопируй код схемы — он начинается с «%s» — и нажми ещё раз.") % SchemeCode.PREFIX)
		return false
	var s: Dictionary = SchemeCode.decode(text)
	if s.is_empty():
		_say(tr("Схема не вставилась: %s.") % tr(SchemeCode.last_error))
		return false
	var mine: Array = Profile.read_schemes()
	if String(s["title"]) == "":
		s["title"] = GhostPlan.TITLE_FRIEND
	# Та же схема уже есть — открываем её; то же название у другой — добавляем номер.
	var base: String = String(s["title"])
	var n: int = 1
	var same: int = -1
	var taken: bool = true
	while taken:
		taken = false
		for i in mine.size():
			var c: Dictionary = clean(mine[i])
			if c.is_empty() or String(c["title"]) != String(s["title"]):
				continue
			if c["cells"] == s["cells"]:
				same = i
			else:
				taken = true
				n += 1
				# Название в сорок букв уступает место номеру: обрежь мы номер, искали бы свободное имя вечно.
				var number: String = " %d" % n
				s["title"] = base.left(NAME_MAX - number.length()) + number
			break
	if same >= 0:
		page = _mine_page(same)
		_reveal()
		_say(tr("Схема «%s» уже есть в тетради — открыла её.") % GhostPlan.title_shown(String(s["title"])))
		queue_redraw()
		return true
	if mine.size() >= MINE_MAX:
		_say(tr("В тетради уже %d своих схем — удали лишнюю, и место найдётся.") % MINE_MAX)
		return false
	mine.append(s)
	Profile.write_schemes(mine)
	page = _mine_page(mine.size() - 1)
	_reveal()
	if Game.creative:
		_say(tr("Схема «%s» в тетради: %s. «Поставить схему» — и она встанет рядом целиком.") % [
				GhostPlan.title_shown(String(s["title"])), GhostPlan.blocks((s["cells"] as Array).size())])
	else:
		_say(tr("Схема «%s» в тетради: %s. «Построить по схеме» поставит призрак.") % [
				GhostPlan.title_shown(String(s["title"])), GhostPlan.blocks((s["cells"] as Array).size())])
	queue_redraw()
	return true


## Номер страницы для своей схемы i (после встроенных).
func _mine_page(i: int) -> int:
	var ps: Array = pages()
	for k in ps.size():
		if String(ps[k]["src"]) == "mine" and int(ps[k]["i"]) == i:
			return k
	return clampi(PAGES.size() + i, 0, ps.size() - 1)


func _say(text: String) -> void:
	last_note = text
	Game.notify(text, Color(0.75, 0.95, 1.0))


# ------------------------------------------------------------------ ИМЯ СВОЕЙ СХЕМЫ
## Имя своей схемы с клавиатуры (docs/logic.md, «Мои схемы»): нажал на название своей схемы —
## на его месте строка ввода (на телефоне выезжает клавиатура). Enter, нажатие мимо или
## закрытая тетрадь — имя записано; Esc — как было. Имя — свой текст игрока: оно уходит другу
## в коде и всем на сервере («В мир»), поэтому сразу проходит фильтр чата (ChatFilter), как
## название схемы из кода друга и из тетради мира (tame).

## Самое длинное имя — как у названия схемы в clean.
const NAME_MAX: int = 40
## Ширина строки ввода, не шире страницы.
const NAME_W: float = 420.0
## Ответы тетради на новое имя (ключи: показ переводит).
const NAME_SET: String = "Схема теперь называется «%s». Так её увидит и друг по коду, и мир по кнопке «В мир»."   # i18n: таблица
const NAME_KEPT: String = "Имя схемы осталось прежним."   # i18n: таблица
## Строка ввода имени; null — ещё не открывали.
var name_edit: LineEdit = null
## Какую свою схему переименовывают — номер в Profile.read_schemes; −1 — никакую.
var _rename_i: int = -1


## Пишут ли сейчас имя схемы: буквы идут строке ввода, а не клавишам тетради (N закрыла бы
## её) и не герою (UI.typing).
func renaming() -> bool:
	return _rename_i >= 0 and name_edit != null and name_edit.visible


## Строка названия своей схемы на странице: нажатие по ней — переименовать. У пальца — выше.
## Пусто — страница не своя (встроенная или из тетради мира).
func _title_rect() -> Rect2:
	_layout()
	if not visible or String(current()["src"]) != "mine":
		return Rect2()
	var h: float = 44.0 if UI.touch_on else 28.0
	return Rect2(Vector2(_pg.position.x - 4.0, _pg.position.y - 6.0), Vector2(minf(_pg.size.x, NAME_W) + 8.0, h))


## Открыть строку ввода имени открытой своей схемы.
func start_rename() -> void:
	var cur: Dictionary = current()
	if String(cur["src"]) != "mine":
		return
	if name_edit == null:
		name_edit = LineEdit.new()
		name_edit.max_length = NAME_MAX
		name_edit.context_menu_enabled = false
		# Строка — в цветах тетради: тёмная, с золотистой рамкой, как кнопки страницы.
		for state in ["normal", "focus"]:
			var box: StyleBoxFlat = StyleBoxFlat.new()
			box.bg_color = Color(0.08, 0.09, 0.12, 0.98)
			box.border_color = C_EDGE if state == "focus" else Color(C_EDGE, 0.5)
			box.set_border_width_all(2 if state == "focus" else 1)
			box.set_content_margin_all(6.0)
			name_edit.add_theme_stylebox_override(state, box)
		name_edit.add_theme_color_override("font_color", C_TEXT)
		name_edit.add_theme_color_override("font_placeholder_color", C_DIM)
		name_edit.text_submitted.connect(func(t: String) -> void: finish_rename(t))
		# На телефоне клавиатуру прячут, а не жмут Enter: строка теряет фокус — имя записано.
		name_edit.focus_exited.connect(func() -> void:
			if renaming():
				finish_rename(name_edit.text))
		add_child(name_edit)
	_rename_i = int(cur["i"])
	var r: Rect2 = _title_rect()
	name_edit.position = r.position
	name_edit.size = r.size
	name_edit.add_theme_font_size_override("font_size", UI.FONT["body"])
	name_edit.placeholder_text = tr("Имя схемы")
	name_edit.text = GhostPlan.title_shown(String(cur["s"]["title"]))
	name_edit.visible = true
	name_edit.grab_focus()
	name_edit.select_all()
	queue_redraw()


## Записать имя: пустое и прежнее — как было; грубое и личное фильтр меняет на «мяу» и «мур».
func finish_rename(text: String) -> void:
	if _rename_i < 0:
		return
	var i: int = _rename_i
	_rename_i = -1
	if name_edit != null:
		name_edit.visible = false
		name_edit.release_focus()
	var mine: Array = Profile.read_schemes()
	if i >= mine.size() or not (mine[i] is Dictionary):
		queue_redraw()
		return
	var s: Dictionary = mine[i]
	var old: String = String(s.get("title", ""))
	var name: String = String(ChatFilter.clean(text, NAME_MAX)["text"]).strip_edges()
	if name == "" or name == old or name == GhostPlan.title_shown(old):
		_say(tr(NAME_KEPT))
		queue_redraw()
		return
	s["title"] = name
	Profile.write_schemes(mine)
	_say(tr(NAME_SET) % name)
	queue_redraw()


## Передумали (Esc): имя как было.
func cancel_rename() -> void:
	if _rename_i < 0:
		return
	_rename_i = -1
	if name_edit != null:
		name_edit.visible = false
		name_edit.release_focus()
	queue_redraw()


## Карандаш у названия своей схемы — знак «нажми, чтобы переименовать». at — левый нижний угол.
func _draw_pencil(at: Vector2, col: Color) -> void:
	for k in 7:
		draw_rect(Rect2(at + Vector2(2.0 + float(k), -3.0 - float(k)), Vector2(2.0, 2.0)), col)
	draw_rect(Rect2(at + Vector2(0.0, -2.0), Vector2(2.0, 2.0)), Color(1.0, 0.86, 0.45))
	draw_rect(Rect2(at + Vector2(9.0, -11.0), Vector2(2.0, 2.0)), Color(1.0, 0.6, 0.6))


## Стрелки ↑↓ листают (UI передаёт клавиши, пока тетрадь открыта).
func key(code: int) -> bool:
	if code == KEY_UP or code == KEY_W:
		page = maxi(0, page - 1)
	elif code == KEY_DOWN or code == KEY_S:
		page = mini(pages().size() - 1, page + 1)
	else:
		return false
	_reveal()
	queue_redraw()
	return true


func _draw() -> void:
	_layout()
	var o: Vector2 = _pr.position
	var font: Font = ThemeDB.fallback_font
	var touch: bool = UI.touch_on
	# Окно на весь экран: мир за ним гаснет, чтобы узкие поля по краям не отвлекали.
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.6))
	draw_rect(_pr, Color(0.06, 0.07, 0.09, 1.0))
	draw_rect(_pr, C_EDGE, false, 2.0)
	var tab_r: Rect2 = _tab_rect()
	var title_y: float = o.y + (34.0 if touch else 26.0)
	var head: String = tr("ТЕТРАДЬ СХЕМ")
	draw_string(font, Vector2(o.x + 16, title_y), head, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["body"], C_TEXT)
	# Подзаголовок: у пальца — в строку с названием (шапка одна), с мышью — под ним.
	var sub: String = tr("логика на лучах: что куда поставить")
	if touch:
		var tw: float = font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["body"]).x
		var room: float = tab_r.position.x - 12.0 - (o.x + 16.0 + tw + 14.0)
		if font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"]).x <= room:
			draw_string(font, Vector2(o.x + 16.0 + tw + 14.0, title_y), sub, HORIZONTAL_ALIGNMENT_LEFT, room, UI.FONT["small"], C_DIM)
	else:
		draw_string(font, Vector2(o.x + 16, o.y + 44), sub, HORIZONTAL_ALIGNMENT_LEFT, tab_r.position.x - o.x - 28.0, UI.FONT["small"], C_DIM)
	draw_rect(tab_r, Color(0.12, 0.12, 0.10))
	draw_rect(tab_r, C_EDGE, false, 1.0)
	draw_string(font, tab_r.position + Vector2(0, floorf(tab_r.size.y * 0.5) + 6.0), tab_text(), HORIZONTAL_ALIGNMENT_CENTER,
			tab_r.size.x, UI.FONT["small"], C_TEXT)
	var cr: Rect2 = _close_rect()
	draw_rect(cr, Color(0.12, 0.12, 0.10))
	draw_rect(cr, C_EDGE, false, 1.0)
	var cc: Vector2 = cr.get_center()
	draw_line(cc - Vector2(7, 7), cc + Vector2(7, 7), C_TEXT, 2.0)
	draw_line(cc + Vector2(7, -7), cc + Vector2(-7, 7), C_TEXT, 2.0)
	_draw_list(font)
	_draw_page(font)
	draw_string(font, o + Vector2(16, _pr.size.y - 10), help_line(touch),
			HORIZONTAL_ALIGNMENT_LEFT, _pr.size.x - 32.0, UI.FONT["small"], Color(0.7, 0.72, 0.78, 0.9))


## Подпись вкладки «‹ Журнал» в шапке.
func tab_text() -> String:
	return tr("‹ Журнал")


## Строка управления внизу окна.
func help_line(touch: bool) -> String:
	if GamePad.active and not touch:
		return tr("↑↓ — листать   B — закрыть   Back — журнал")
	return tr("Тап по схеме — открыть   палец — листать   × — закрыть") if touch \
			else HUD.device_words(tr("ЛКМ по схеме — открыть   ↑↓ — листать   N — закрыть   J — журнал"))


func _draw_list(font: Font) -> void:
	var mp: Vector2 = get_local_mouse_position()
	var rows: Array = _rows()
	var ps: Array = pages()
	for k in _vis_rows:
		var ri: int = k + list_scroll
		if ri >= rows.size():
			break
		var row: Dictionary = rows[ri]
		var r: Rect2 = _row_rect(k)
		var base: Vector2 = r.position + Vector2(8, floorf(r.size.y * 0.5) + 5.0)
		if row["kind"] == "head":
			draw_string(font, base, String(row["text"]), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 10,
					UI.FONT["small"], Color(0.85, 0.8, 0.6))
			continue
		if row["kind"] in ["capture", "paste", "friend_share"]:
			draw_rect(r, Color(0.10, 0.16, 0.14, 0.9) if not r.has_point(mp) else Color(0.14, 0.22, 0.18, 0.95))
			draw_rect(r, Color(0.55, 0.95, 0.6, 0.6), false, 1.0)
			draw_string(font, base, String(row["text"]), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 10, UI.FONT["small"], C_OK)
			continue
		var i: int = int(row["page"])
		if i == page:
			draw_rect(r, Color(0.22, 0.2, 0.12, 0.9))
		elif r.has_point(mp):
			draw_rect(r, Color(0.14, 0.14, 0.11, 0.9))
		var s: Dictionary = ps[i]["s"]
		var title: String = GhostPlan.title_shown(String(s["title"]))
		if String(ps[i]["src"]) == "base":
			title = "%d. %s" % [i + 1, title]
		var col: Color = C_TEXT
		if row.get("advice", false):
			title = GhostPlan.title_shown(String(s["title"]))
			col = C_WHY
		if bool(s.get("quest", false)) and Game.lock_quest == 1:
			title += "  ★"
			col = Color(1.0, 0.86, 0.45)
		elif bool(s.get("quest", false)) and Game.lock_quest >= 2:
			title += "  ✓"
		draw_string(font, base, title, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 10, UI.FONT["small"], col)
	if rows.size() > _vis_rows:
		var r0: Rect2 = _row_rect(0)
		var h: float = float(_vis_rows) * _row_h
		var bar_h: float = h * float(_vis_rows) / float(rows.size())
		var bar_y: float = r0.position.y + (h - bar_h) * float(list_scroll) / float(maxi(1, rows.size() - _vis_rows))
		draw_rect(Rect2(Vector2(r0.end.x + 4.0, bar_y), Vector2(3.0, bar_h)), Color(1, 1, 1, 0.25))


## Страница схемы: название и что она делает, чертёж, шаги, кнопки и «Нужно». В высоком
## окне чертёж над шагами, в низком (телефон лёжа) — чертёж слева, шаги справа.
func _draw_page(font: Font) -> void:
	var cur: Dictionary = current()
	var p: Dictionary = cur["s"]
	var r: Rect2 = _pg
	var x: float = r.position.x
	var w: float = r.size.x
	var fs: int = UI.FONT["small"]
	if not _tall:
		draw_line(Vector2(x - 9, r.position.y), Vector2(x - 9, r.end.y), Color(1, 1, 1, 0.1), 1.0)
	# Свою схему переименовывают нажатием на название: у него карандаш, под курсором — рамка.
	# Пока пишут имя, на месте названия строка ввода.
	var title: String = GhostPlan.title_shown(String(p["title"]))
	var tr_rect: Rect2 = _title_rect()
	if tr_rect.has_area() and not renaming():
		var tw: float = minf(font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["body"]).x, w - 24.0)
		if tr_rect.has_point(get_local_mouse_position()):
			draw_rect(tr_rect, Color(1, 1, 1, 0.06))
			draw_rect(tr_rect, Color(C_EDGE, 0.6), false, 1.0)
		_draw_pencil(Vector2(x + tw + 10.0, r.position.y + 15.0), C_TEXT)
		draw_string(font, Vector2(x, r.position.y + 16), title, HORIZONTAL_ALIGNMENT_LEFT, w - 24.0, UI.FONT["body"], C_TEXT)
	elif not renaming():
		draw_string(font, Vector2(x, r.position.y + 16), title, HORIZONTAL_ALIGNMENT_LEFT, w, UI.FONT["body"], C_TEXT)
	var line: String = page_line(cur)
	# Строка ввода имени выше строки названия: подпись под ней, пока пишут, не рисуем — иначе
	# из-под строки торчали бы её обрезки.
	if not renaming():
		draw_string(font, Vector2(x, r.position.y + 34), line, HORIZONTAL_ALIGNMENT_LEFT, w, fs, C_DIM)
	var side: bool = not _tall and r.size.y < 360.0
	var bh: float = _btn_h()
	var btns: Array = _buttons()
	# «Нужно»: в низком окне — в строке кнопок правее них, иначе — своей строкой над кнопками.
	var need_at: Vector2 = Vector2(x, r.end.y - bh - 8.0 - 28.0)
	if side:
		var last: Rect2 = btns[btns.size() - 1]["r"]
		# С «Детали за …» ряд длиннее: места справа нет — «Нужно» встаёт над кнопками.
		if last.end.x + 18.0 + NEED_W + NEED_STEP * float(need_of(p).size()) <= r.end.x + 8.0:
			need_at = Vector2(last.end.x + 18.0, r.end.y - bh + floorf((bh - 28.0) * 0.5))
	var top: float = r.position.y + 46.0
	var why: String = String(advice_of(page).get("why", ""))
	if why != "" and not renaming():
		draw_string(font, Vector2(x, r.position.y + 52), why, HORIZONTAL_ALIGNMENT_LEFT, w, fs, C_WHY)
		top += 18.0
	var bottom: float = (r.end.y - bh - 10.0) if need_at.x > x else (need_at.y - 8.0)
	# Шаги: перенос по словам, до трёх строк; высоту считаем заранее — чертёж берёт остальное.
	var steps_w: float = (w - floorf(w * 0.44) - 16.0) if side else w
	var steps: Array = []
	var steps_h: float = 0.0
	for st in p.get("steps", []):
		var text: String = HUD.device_words(Tr.s(String(st)))
		var h: float = minf(font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, steps_w - 22.0, fs).y,
				3.0 * font.get_height(fs))
		steps.append([text, maxf(20.0, h) + 4.0])
		steps_h += maxf(20.0, h) + 4.0
	var box: Rect2
	var sx: float = x
	var sy: float
	if side:
		box = Rect2(Vector2(x, top), Vector2(floorf(w * 0.44), bottom - top))
		sx = box.end.x + 16.0
		sy = top + 14.0
	else:
		# Чего не хватает и где это взять — строкой над «Нужно», если чертежу и шагам места довольно.
		var how: String = lack_how(p, standing(advice_of(page)))
		if how != "" and bottom - top - steps_h - 12.0 >= BOX_MIN + 20.0:
			draw_string(font, Vector2(x, bottom), how, HORIZONTAL_ALIGNMENT_LEFT, w, fs, C_MISS)
			bottom -= 20.0
		box = Rect2(Vector2(x, top), Vector2(w, clampf(bottom - top - steps_h - 12.0, BOX_MIN, 320.0)))
		sy = box.end.y + 24.0
	draw_rect(box, Color(0.10, 0.12, 0.16))
	draw_rect(box, Color(1, 1, 1, 0.08), false, 1.0)
	_draw_diagram(box, p, font)
	var n: int = 1
	for st in steps:
		if sy - 14.0 + float(st[1]) - 4.0 > bottom + 2.0:
			break   # не поместился целиком — не рисуем обрывок
		draw_string(font, Vector2(sx, sy), "%d." % n, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.86, 0.45))
		draw_multiline_string(font, Vector2(sx + 22, sy), String(st[0]), HORIZONTAL_ALIGNMENT_LEFT, steps_w - 22.0, fs, 3, C_TEXT)
		sy += float(st[1])
		n += 1
	var mp: Vector2 = get_local_mouse_position()
	for b in btns:
		var br: Rect2 = b["r"]
		var hot: bool = br.has_point(mp)
		var main: bool = b["id"] == "build"
		draw_rect(br, (Color(0.16, 0.30, 0.20) if main else Color(0.14, 0.14, 0.12)).lightened(0.12 if hot else 0.0))
		draw_rect(br, C_OK if main else C_EDGE, false, 1.0)
		draw_string(font, br.position + Vector2(0, floorf(br.size.y * 0.5) + 6.0), String(b["text"]), HORIZONTAL_ALIGNMENT_CENTER,
				br.size.x, fs, C_TEXT)
	_draw_need(need_at, font, p, r.end.x)


## Строка «что делает» страницы на языке игрока: у задания Звездочёта — с заданием, у схемы
## мира — чья она.
static func page_line(cur: Dictionary) -> String:
	var p: Dictionary = cur["s"]
	var line: String = GhostPlan.line_shown(String(p.get("line", "")))
	if bool(p.get("quest", false)) and Game.lock_quest == 1:
		return Tr.s("★ Задание Звездочёта: собери у обсерватории. ") + line
	if String(cur["src"]) == "world" and String(p.get("by", "")) != "":
		return Tr.s("Схема котика %s — из тетради этого мира.") % String(p["by"])
	return line


## Совет двору для страницы i ({} — её сейчас не советуют).
func advice_of(i: int) -> Dictionary:
	for e in advice:
		if int(e["page"]) == i:
			return e
	return {}


## «Огонёк: сделай лапками: уголь ×3, стекло» — первый блок схемы, которого не хватает, и где его взять.
## Рецепт закрыт — чем он откроется. "" — всё есть или сказать нечего.
## has — предмет, который уже стоит во дворе (standing): второй такой не нужен.
static func lack_how(s: Dictionary, has: int = -1) -> String:
	var p = UI.player
	if Game.creative or p == null or not is_instance_valid(p):
		return ""
	var lack: Dictionary = GhostPlan.missing(s, p.inv)
	var id: int = -1
	for c in s.get("cells", []):
		if lack.has(int(c[2])) and int(c[2]) != has:
			id = int(c[2])
			break
	if id < 0:
		return ""
	var how: String = ItemNotes.how_to_get(id)
	var r: Dictionary = ItemNotes.recipe_of(id)
	if not r.is_empty() and not DB.recipe_unlocked(r, p):
		var lines: Array = ItemNotes.where_lines(id, p)
		how = String(lines[0]) if not lines.is_empty() else how
	return "" if how == "" else "%s: %s" % [Tr.s(DB.item_name(id)), HUD.device_words(how)]


## Предмет постройки, о которой совет e (−1 — совет не о постройке): она уже стоит, и схема встанет к ней.
static func standing(e: Dictionary) -> int:
	var m = World.machines.get(e.get("cell", GhostPlan.NO_CELL))
	return MachineBase.machine_item_id(String(m.kind)) if m != null and is_instance_valid(m) else -1


## Имя постройки, к которой встала схема: «Удочка».
static func join_name(c: Vector2i) -> String:
	var m = World.machines.get(c)
	return Tr.s(DB.item_name(MachineBase.machine_item_id(String(m.kind)))) if m != null and is_instance_valid(m) else ""


## Где она от котика p: «рядом», «12 клеток →», «← 12 клеток».
static func join_way(p, c: Vector2i) -> String:
	var dx: int = c.x - World.world_to_cell(p.global_position).x
	if absi(dx) <= 6:
		return Tr.s("рядом")
	var n: String = "%d %s" % [absi(dx), Tr.n(absi(dx), ["клетка", "клетки", "клеток"])]
	return "%s →" % n if dx > 0 else "← %s" % n


## Клетки схемы по центру рамки: лучи линиями цвета, поверх — иконки построек. Большая
## своя схема — клетки мельче, чтобы влезла.
func _draw_diagram(box: Rect2, p: Dictionary, font: Font) -> void:
	var cols: int = 1
	var rows: int = 1
	for c in p.get("cells", []):
		cols = maxi(cols, int(c[0]) + 1)
		rows = maxi(rows, int(c[1]) + 1)
	var cell: float = floorf(minf(CELL, minf((box.size.x - 16.0) / float(cols), (box.size.y - 28.0) / float(rows))))
	var icon: float = floorf(cell * ICON_PART)
	var org: Vector2 = box.position + (box.size - Vector2(float(cols), float(rows)) * cell) * 0.5
	for gy in rows:
		for gx in cols:
			draw_rect(Rect2(org + Vector2(gx, gy) * cell, Vector2(cell, cell)), Color(1, 1, 1, 0.03), false, 1.0)
	for b in p.get("beams", []):
		var a: Vector2 = org + (Vector2(float(b[0]), float(b[1])) + Vector2(0.5, 0.5)) * cell
		var z: Vector2 = org + (Vector2(float(b[2]), float(b[3])) + Vector2(0.5, 0.5)) * cell
		var col: Color = Beams.COLOR[int(b[4]) & 7]
		draw_line(a, z, Color(col, 0.35), maxf(3.0, cell * 0.18))
		draw_line(a, z, col, 2.0)
	for c in p.get("cells", []):
		var at: Vector2 = org + Vector2(float(c[0]), float(c[1])) * cell
		var r: Rect2 = Rect2(at + Vector2(cell - icon, cell - icon) * 0.5, Vector2(icon, icon))
		draw_rect(r.grow(2.0), Color(0.06, 0.07, 0.09, 0.9))
		var tex: Texture2D = DB.item_texture(int(c[2]))
		var onscreen: Array = LightScreen.unpacked(int(c[4]), int(c[5])) if int(c[2]) == IDs.I.SCREEN else []
		if not onscreen.is_empty():
			# Экран — с тем, что на нём написано, и во всю клетку: слово читается прямо в тетради.
			draw_texture_rect(LightScreen.back(), Rect2(at, Vector2(cell, cell)), false)
			LightScreen.draw_dots(self, at, onscreen[0], cell / 8.0, Beams.COLOR[int(onscreen[1])])
		elif tex != null:
			draw_texture_rect(tex, r, false)
	# Подписи — поверх всех клеток: иначе «ПУСТО» прятался под постройкой ряда ниже.
	for c in p.get("cells", []):
		var tag: String = GhostPlan.label_shown(String(c[3]))
		if tag != "" and cell >= 24.0:
			var under: Vector2 = org + Vector2(float(c[0]), float(c[1]) + 1.0) * cell + Vector2(-8.0, 12.0)
			draw_string_outline(font, under, tag, HORIZONTAL_ALIGNMENT_CENTER, cell + 16.0, UI.FONT["small"], 5, Color(0.06, 0.07, 0.09))
			draw_string(font, under, tag, HORIZONTAL_ALIGNMENT_CENTER, cell + 16.0, UI.FONT["small"], Color(1.0, 0.86, 0.45))


## «Нужно:» — иконки и сколько; хватает в рюкзаке или постройка уже стоит — зелёным.
func _draw_need(at: Vector2, font: Font, p: Dictionary, right: float) -> void:
	var need: String = tr("Нужно:")
	draw_string(font, at + Vector2(0, 20), need, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], C_DIM)
	var x: float = at.x + maxf(NEED_W, font.get_string_size(need, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"]).x + 10.0)
	var inv = UI.player.inv if UI.player != null and is_instance_valid(UI.player) else null
	var nd: Dictionary = need_of(p)
	var stands: int = standing(advice_of(page))
	for id in nd.keys():
		var tex: Texture2D = DB.item_texture(int(id))
		var r: Rect2 = Rect2(Vector2(x, at.y + 2.0), Vector2(24, 24))
		if tex != null:
			draw_texture_rect(tex, r, false)
		var have: int = (inv.count_of(int(id)) if inv != null else 0) + (1 if int(id) == stands else 0)
		var enough: bool = have >= int(nd[id]) or Game.creative   # в мастерской блоки даром
		draw_string(font, Vector2(x + 26.0, at.y + 20.0), "×%d" % int(nd[id]), HORIZONTAL_ALIGNMENT_LEFT, -1,
				UI.FONT["small"], C_OK if enough else C_MISS)
		x += NEED_STEP
		if x > right - 56.0:
			break

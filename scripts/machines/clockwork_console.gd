class_name ClockworkConsole
extends MachineBase
## Пульт заводного котика (ADR-008, docs/clockwork.md) — исполнитель с лентой команд.
##
## У пульта стоит заводной котик. Он выполняет ленту — по одной команде, по порядку, ровно
## как записано. Не может — останавливается, показывает команду красным и говорит почему:
## программа себя не чинит, её чинит автор.
##
## Этап 1 — команды «шаг», «кругом», «жди». Ленту (до Balance.CLOCKWORK_TAPE клеток) собирают
## в окне пульта (E, ClockworkPanel); в мире она видна над пультом, выполняемая клетка — в
## рамке. Команда занимает такт (Balance.CLOCKWORK_TICK, «медленно» — CLOCKWORK_TICK_SLOW).
##
## Котик стоит на полу и смотрит влево или вправо. «Свободно», «стена» и «обрыв» — те же
## правила, по которым ходят работники (WorkerPath.passable, stands). Дальше
## Balance.CLOCKWORK_LEASH клеток от пульта он не отходит. Пол из-под котика убрали — он
## опускается на пол ниже, как упавшая вещь.
##
## «Пуск» читает ленту с первой клетки, а котик идёт оттуда, где стоит. «На место» возвращает
## его к пульту. ПКМ по пульту — с какой стороны стоит котик и куда смотрит.
##
## Этап 4 — пульт на лучах (ADR-008, § 3.3). Луч зажёгся в пульте — это «пуск», как от кнопки:
## кнопка, плитка, датчик или задержка заводят котика без хозяина. Луч горит дальше — второго
## пуска нет. Фронт ловится по тактам логики (Beams.clock), вход — прошлое перестроение луча,
## как у защёлки. Сам котик нажимает плитки: стоит в клетке плитки — луч сквозь неё проходит
## (PressurePlate.pressed_now ищет пульты по группе GROUP).
##
## Этап 3а — ступеньки и лапы (ADR-008, § 3.5). «Вверх» — на ступеньку в один блок, «вниз» —
## с уступа на пол ниже (не глубже Balance.CLOCKWORK_DROP клеток): котик ходит не только по
## ровному. «Возьми» — из сундука перед собой (нет — из того, в чьей клетке стоит) до
## Balance.CLOCKWORK_CARRY вещей одного вида; «положи» — в постройку перед собой, которая это
## примет: сундук, огонёк, горелку, кормушку, пресс, печку (WorkCart.takes_cargo). Приёмник
## полон — груз остаётся в лапах и лента идёт дальше: в следующий круг он отдаст. Отказ — когда
## взять негде или нечего и когда класть некуда вовсе. «На место» возвращает груз в сундук,
## из которого он взят. Котик ничего не добывает и не продаёт: это дело работников хозяйства.
##
## Этап 3б — образец груза (ADR-008, § 3.5). Без образца «возьми» берёт то, что лежит в сундуке
## первым. Образец — вещь, которую хозяин показал котику в окне пульта (кнопка «берёт»): тогда
## «возьми» берёт только такие, а нет их в сундуке — «не могу: нет такой вещи». Образец
## виден у ленты над пультом. Так один котик носит огоньку уголь из сундука, где лежит всё
## подряд, — как тележка с образцом груза (WorkCart.only).
##
## Этап 2 — повторы и условие (ADR-008, § 3.1). Блок — это заголовок, его команды и «конец»:
## «повтори N» выполняет команды N раз (от REP_MIN до REP_MAX), «пока» — снова и снова, пока
## впереди свободно, «если» — когда впереди стена, а после «иначе» — когда свободно. У котика
## один глаз (ahead_free): «свободно» — значит, «шаг» получится; «стена» — что не получится:
## блок, обрыв или кончился поводок. Блок в блоке — можно, глубже — нет (NEST_MAX). Клетки
## блоков такта не занимают: «повтори 3, шаг, конец» идёт столько же, сколько «шаг, шаг, шаг».
## Ленту, в которой блоки не сходятся, котик не понимает: «пуск» красит клетку, а котик говорит
## «Не понимаю: нет «конец»» — и с места не трогается (tape_check, parse).
##
## Этап 3 — дела (ADR-008, § 3.1). «Покрась» красит пол под котиком цветом пульта: краска —
## запись пульта (paint), а не тайл; «на место» её стирает, сняли пульт — её нет. «Поставь»
## ставит перед котиком блок из сундука у пульта — того, что стоит к нему вплотную (supply);
## показан образец груза — только такой блок. «Копай» убирает блок перед котиком в тот же
## сундук: копается то, что выкопал бы герой, постройки котик не разбирает. Дальше поводка он
## не ставит и не копает. Отказы: нет сундука, нет блоков (в сундуке), клетка занята, впереди
## пусто, блок не копается, сундук полон. «Рой» (шахта, docs/clockwork.md) — то же самое вниз: блок
## под котиком уходит в сундук, а котик опускается в вырытое. Так один пульт проходит ряд за рядом.
##
## Ночь вражды (docs/adr/0034-neighbor-rivalry.md): у копилки соседа котик останавливается, как у
## стены, и «возьми» снимает рыбку с её замка (FairHeist.toy). А лазутчика, на которого котик наехал
## на ходу, он ловит (FairSpy, patrols).
##
## Считает хост. Клиенту идёт хвост net_state: где котик, куда смотрит, что выполняет, почему
## отказался, что несёт, образец груза, счётчики повторов, сама лента и краска. Окно у клиента
## своё, команды — InvOp.NEURON (net_cmd).

## Команды ленты. Первый ряд — четыре младших бита клетки, все шестнадцать номеров заняты: блоки —
## подряд, с REPEAT по END (is_block); дела этапа 3 встали после них, чтобы номера прежних лент не
## сдвинулись. Второй ряд (этап 7: KICK и дальше) пишется байтом с пустыми младшими битами — в
## старших его номер, с единицы (byte_of, cmd_of). У KICK номер команды и байт совпадают: 16 = 0x10;
## дальше — нет: DELVE — команда 17, а байт её клетки 0x20.
enum Cmd { NONE, STEP, TURN, WAIT, UP, DOWN, TAKE, PUT, REPEAT, WHILE, IF, ELSE, END, PAINT, PLACE, DIG, KICK, DELVE }
enum St { IDLE, RUN, DONE, FAIL }
## Почему котик встал. С OPEN по NESTED — «не понимаю»: блоки ленты не сходятся (is_syntax).
## Остальное — «не могу»: команду не выполнить. Причины этапа 3 и 7 дописаны в конец: номер
## причины лежит в сохранении и идёт по сети.
enum Why { NONE, WALL, CLIFF, LEASH, NO_STEP, HIGH, CEIL, NO_DROP, DEEP, NO_BOX, EMPTY, BARE, NOWHERE, NO_SUCH,
		OPEN, STRAY_END, STRAY_ELSE, NESTED, NO_BLOCK, BUSY, NOTHING, HARD, FULL, NO_BALL,
		RED, SHUT }

## Команды окна (InvOp.NEURON: act, arg).
const ACT_INSERT: int = 1       ## arg: место << 4 | команда — поставить её перед клеткой «место» (add_cmd)
const ACT_ERASE: int = 2        ## arg: клетка — убрать её, лента смыкается (erase_cmd)
const ACT_CLEAR: int = 3        ## стереть ленту
const ACT_RUN: int = 4          ## пуск: лента с первой клетки
const ACT_STOP: int = 5         ## стоп: котик остаётся, где стоит
const ACT_HOME: int = 6         ## на место: котик у пульта
const ACT_SLOW: int = 7         ## arg: 1 — медленно, 0 — обычный такт
const ACT_WANT: int = 8         ## образец груза: arg — ячейка рюкзака героя с такой вещью, WANT_ANY — любой груз
const ACT_NUM: int = 9          ## arg: клетка << 4 | число — сколько раз повторяет «повтори» в этой клетке
const ACT_INSERT_X: int = 10    ## arg: место << 4 | номер во втором ряду с нуля — как ACT_INSERT для KICK и дальше
## Аргумент ACT_WANT «образца нет»: котик берёт то, что лежит в сундуке первым.
const WANT_ANY: int = 0xFF

## Группа узлов-пультов: по ней плитка узнаёт, стоит ли на ней заводной котик.
const GROUP: StringName = &"clockwork"

## Слова команд и причины отказа. Игроку их показывают переведёнными (cmd_word, why_word); в
## файле мира, в сценариях и в журнале лента пишется этими же словами как есть.
# i18n: таблица
const CMD_NAME: Array[String] = ["", "шаг", "кругом", "жди", "вверх", "вниз", "возьми", "положи",
		"повтори", "пока", "если", "иначе", "конец", "покрась", "поставь", "копай", "пни", "рой"]
# i18n: таблица
const WHY_TEXT: Array[String] = ["", "стена", "обрыв", "далеко от пульта", "нет ступеньки", "высоко", "потолок",
		"нет спуска", "глубоко", "нет сундука", "сундук пуст", "лапы пусты", "некуда положить", "нет такой вещи",
		"нет «конец»", "лишний «конец»", "нет «если»", "много блоков",
		"нет блоков", "клетка занята", "впереди пусто", "блок не копается", "сундук полон", "нет мячика",
		"замок горит", "копилка заперта"]
## Как починить ленту, которую котик не понял: строка окна пульта (Why — причина). Строки —
## русские ключи: окно переводит их, когда показывает (ClockworkPanel._say, status_line).
# i18n: таблица
const WHY_FIX: Dictionary = {
	Why.OPEN: "У блока нет «конец»: поставь его после команд блока.",
	Why.STRAY_END: "Этот «конец» ничего не закрывает: убери его.",
	Why.STRAY_ELSE: "«Иначе» ставят внутри «если» — и только один раз.",
	Why.NESTED: "Блок в блоке — можно, третий внутрь — нельзя.",
}
## Что окно отвечает на «пуск», когда котик ленту не понял: что он сказал (refusal_text) и как
## ленту починить (WHY_FIX) — одной строкой. Целая строка — ключ: её переведёт и окно клиента
## (сценарий i18n_clockwork сверяет её с частями на обоих языках).
# i18n: таблица
const RUN_NO: Dictionary = {
	Why.OPEN: "Не понимаю: нет «конец». У блока нет «конец»: поставь его после команд блока.",
	Why.STRAY_END: "Не понимаю: лишний «конец». Этот «конец» ничего не закрывает: убери его.",
	Why.STRAY_ELSE: "Не понимаю: нет «если». «Иначе» ставят внутри «если» — и только один раз.",
	Why.NESTED: "Не понимаю: много блоков. Блок в блоке — можно, третий внутрь — нельзя.",
}
## Ответы окну на его команды (net_cmd). Это русские ключи: ответ хоста клиент показывает на
## своём языке — переводит окно (ClockworkPanel._say, Tr.shown), как причины отказа сети.
## Строка с подстановкой одна — SAY_WANT, с названием вещи: она идёт Tr.pack (_cmd_want).
const SAY_UNKNOWN: String = "Такой команды котик не знает."   # i18n: таблица
const SAY_END_ALONE: String = "«Конец» встаёт сам — вместе со своим блоком."   # i18n: таблица
const SAY_NO_ROOM: String = "Блоку нужны две клетки: ему и его «конец». На ленте места нет."   # i18n: таблица
## Число в строке — Balance.CLOCKWORK_TAPE (сверяет сценарий i18n_clockwork): строка без
## подстановки — ключ, который переведёт и окно клиента.
const SAY_FULL: String = "Лента полна: на ней 16 команд."   # i18n: таблица
const SAY_EMPTY: String = "Лента пуста: сначала собери команды."   # i18n: таблица
const SAY_FIX: String = "Поправь ленту."   # i18n: таблица
const SAY_WANT_ANY: String = "Котик берёт то, что лежит в сундуке первым."   # i18n: таблица
const SAY_WANT_EMPTY: String = "В этой ячейке рюкзака пусто."   # i18n: таблица
const SAY_WANT_BAD: String = "Такую вещь котику не показать."   # i18n: таблица
const SAY_WANT: String = "Котик берёт только: %s."   # i18n: таблица
## Команды, которые есть в палитре окна: пять — как ходить и ждать, шесть — что делать, и «пни»
## (стоя это ряды по ClockworkPanel.TALL_COLS кнопок: последние две открывают ряд блоков).
const PALETTE: Array[int] = [Cmd.STEP, Cmd.TURN, Cmd.UP, Cmd.DOWN, Cmd.WAIT,
		Cmd.TAKE, Cmd.PUT, Cmd.PAINT, Cmd.PLACE, Cmd.DIG, Cmd.DELVE, Cmd.KICK]
## Блоки — свой ряд палитры: три заголовка и «иначе». Кнопки «конец» нет: он встаёт на ленту
## вместе с заголовком и уходит вместе с ним (add_cmd, erase_cmd).
const BLOCKS: Array[int] = [Cmd.REPEAT, Cmd.WHILE, Cmd.IF, Cmd.ELSE]
## «Повтори»: от скольких до скольких раз; столько, сколько REP_MIN, — у нового блока.
const REP_MIN: int = 2
const REP_MAX: int = 9
## Блок в блоке — можно, глубже — нет.
const NEST_MAX: int = 2
## Столько клеток блоков котик проходит за такт без единого дела: дальше он думает до
## следующего такта. Круг «пока» без единого дела кончает такт сразу (_advance): пустое «пока»
## поэтому не вешает игру, а ждёт, пока впереди свободно.
const THINK_MAX: int = 128
## Что делает команда — одной строкой: окно пульта показывает её, когда команду ставят на
## ленту и когда по её клетке тапают (cmd_help подставляет числа баланса).
# i18n: таблица
const CMD_HELP: Array[String] = ["",
	"Шаг — на клетку вперёд. Стена или обрыв — котик встанет.",
	"Кругом — котик поворачивается в другую сторону.",
	"Жди — котик пропускает такт.",
	"Вверх — на ступеньку высотой в один блок.",
	"Вниз — с уступа на пол ниже, не глубже %d клеток.",
	"Возьми — до %d вещей из сундука перед котиком.",
	"Положи — груз в сундук или постройку перед котиком.",
	"Повтори — команды до «конец» идут несколько раз.",
	"Пока — команды до «конец» идут, пока впереди свободно.",
	"Если — команды до «иначе» идут, когда впереди стена.",
	"Иначе — что делать, когда впереди свободно.",
	"Конец закрывает блок «повтори», «пока» или «если».",
	"Покрась — котик красит пол под собой. «На место» сотрёт.",
	"Поставь — блок из сундука у пульта встаёт перед котиком.",
	"Копай — блок перед котиком уходит в сундук у пульта.",
	"Пни — мячик перед котиком катится и ложится в %d клетках.",
	"Рой — блок под котиком уходит в сундук, котик — вниз.",
]

## Значки команд 5×5: строка — пять бит слева направо. Лапка, две встречные стрелки, пауза,
## стрелка наискосок вверх и вниз, стрелка из лотка и в лоток; знак «раз» (на ленте вместо
## него — «×N», draw_times), «вперёд до упора», вопрос, развилка и закрывающая скобка; кисть
## над покрашенным полом, блок и лопата; мячик; стрелка в пол.
const GLYPHS: Array = [
	[0, 0, 0, 0, 0],
	[21, 0, 14, 31, 14],
	[8, 31, 0, 31, 2],
	[0, 27, 27, 27, 0],
	[15, 3, 5, 9, 16],
	[16, 9, 5, 3, 15],
	[4, 14, 0, 17, 31],
	[14, 4, 0, 17, 31],
	[17, 10, 4, 10, 17],
	[17, 25, 29, 25, 17],
	[14, 17, 6, 0, 4],
	[17, 10, 4, 4, 4],
	[14, 2, 2, 2, 14],
	[2, 4, 8, 31, 31],
	[31, 17, 17, 17, 31],
	[4, 4, 4, 14, 14],
	[14, 17, 21, 17, 14],
	[4, 21, 14, 4, 31],
]
## Крестик 3×3 знака «×N» и цифры 3×5 (строка — три бита): число кругов на клетке «повтори».
const TIMES: Array = [5, 2, 5]
const DIGITS: Array = [
	[7, 5, 5, 5, 7], [2, 6, 2, 2, 7], [7, 1, 7, 4, 7], [7, 1, 7, 1, 7], [5, 5, 7, 1, 1],
	[7, 4, 7, 1, 7], [7, 4, 7, 5, 7], [7, 1, 2, 2, 2], [7, 5, 7, 5, 7], [7, 5, 7, 1, 7],
]
## Цвет блока по его заголовку: полоска на командах блока и заливка его клеток (заголовок,
## «иначе», «конец»). C_STRAY — «иначе» и «конец» без своего блока.
const BLOCK_BAND: Dictionary = {Cmd.REPEAT: Color("#E8A04A"), Cmd.WHILE: Color("#45C2B0"), Cmd.IF: Color("#B58AF0")}
const BLOCK_FILL: Dictionary = {Cmd.REPEAT: Color("#8A4E1C"), Cmd.WHILE: Color("#1D675E"), Cmd.IF: Color("#5A3C90")}
const C_STRAY: Color = Color("#5C4646")
## Заводной котик 12×12, смотрит вправо: рама, эмаль, блик, тень, нос, ключик, колёса. Глаза — EYES.
const CAT: Array[String] = [
	"....o.....o.",
	"...obo...obo",
	"...obboooobo",
	"...obhhhhbbo",
	"k..obbbbbbbo",
	"kk.obbbnbbbo",
	"koooobbbbbo.",
	".obhhbooooo.",
	".obbbbbbbdo.",
	".obbbbbbbdo.",
	"..owwoowwo..",
	"...ww..ww...",
]
## Ключик повернулся: вторая поза (строки 4–6), пока котик заведён.
const CAT_KEY_TURN: Array[String] = ["...obbbbbbbo", "kkkobbbnbbbo", ".oooobbbbbo."]
## Глаза поверх эмали — точки [столбец, ряд]. По ним издали видно, чем котик занят: без ленты спит, на «жди»
## оглядывается, дошёл до конца — рад, упёрся — зажмурился. Робота с лицом придумали шортсы «Робототехника с котиками».
enum Eyes { OPEN, SHUT, LEFT, RIGHT, GLAD, STUCK }
const EYES: Array = [
	[[5, 4], [9, 4], [5, 5], [9, 5]],
	[[4, 5], [5, 5], [9, 5], [10, 5]],
	[[4, 4], [8, 4], [4, 5], [8, 5]],
	[[6, 4], [10, 4], [6, 5], [10, 5]],
	[[5, 3], [9, 3], [4, 4], [6, 4], [8, 4], [10, 4]],
	[[4, 3], [10, 3], [5, 4], [9, 4], [4, 5], [10, 5]],
]
## Дошёл до конца: столько секунд котик рад и столько над ним звёздочка.
const GLAD_TIME: float = 3.0
const STAR_TIME: float = 1.2
const ZED: Array = ["####", "..#.", ".#..", "####"]
const C_SNORE: Color = Color(0.88, 0.92, 1.0)
const CatReactions = preload("res://scripts/core/cat_reactions.gd")
const C_INK: Color = Color("#FFE7A0")
const C_NOSE: Color = Color("#F2B8A0")
const C_FAIL: Color = Color("#B0392C")
## Готовые ленты: их ставит призрак схемы (GhostPlan.configure), номер ленты — режим клетки схемы.
## Встаёт только на пустой пульт: ленту игрока призрак не стирает. Номера — в кодах схем: новые
## дописываются в конец. «Возьми» стоит первым: сундук пуст — котик ждёт у сундука и по
## следующему лучу пробует снова, а не уходит с места.
##   0 — «подвоз»: сундук перед котиком, приёмник — с другой стороны пульта.
##   1 — «сторож»: четыре шага туда и обратно, девять раз;
##   2 — «лазутчик»: дойти до копилки соседа и снимать по рыбке раз в четыре секунды — столько длятся
##       красная и тёмная паузы её замка вместе;
##   3 — «шахтёр»: вниз на клетку, кругом и ряд в девять клеток. Один пуск — один ряд: мигалка пускает
##       котика снова и снова, и он проходит забой змейкой, пока не кончится поводок. «Рой» стоит первым:
##       упёрся в пещеру — следующий пуск уводит его рядом ниже и в другую сторону.
const STARTERS: Array[String] = ["возьми, кругом, шаг, положи, кругом, шаг",   # i18n: нет — слова команд
		"повтори 9, повтори 4, шаг, конец, кругом, конец",   # i18n: нет — слова команд
		"пока, шаг, конец, повтори 5, возьми, повтори 7, жди, конец, конец",   # i18n: нет — слова команд
		"рой, кругом, повтори 9, если, копай, конец, шаг, конец"]   # i18n: нет — слова команд
## Клетка ленты над пультом, px: значок 5×5 и поле в пиксель.
const TAPE_CELL: float = 7.0
## Сколько клеток ленты в ряду над пультом и в окне.
const TAPE_ROW: int = 8
## Котик едет из клетки в клетку столько секунд (рисунок); такт команды длиннее.
const SLIDE_TIME: float = 0.3
## Пауза между «пуск» и первой командой, с.
const START_DELAY: float = 0.2
## Копавший котик стоит дольше стольких секунд — ждёт, что руду заберут (ore_waits). Мигалка «2 с»
## пускает его раз в четыре секунды: у обрыва он снова пойдёт раньше, чем позовёт.
const ORE_CALL: float = 5.0
## Глубже стольких клеток котик за один такт не опускается.
const FALL_MAX: int = 24
## Вещь в лапах рисуется над спиной котика квадратом со стороной в столько px.
const HOLD_PX: float = 8.0
## Табличка с образцом груза у ленты: сторона, px (значок — на пиксель меньше с каждого края).
const WANT_PX: float = 10.0
const C_PLATE: Color = Color(0.13, 0.10, 0.13, 0.88)
const C_PAPER: Color = Color("#F0E4C8")
## Краска «покрась»: полоска по верху блока пола — толщина, px, и цвета (paint_color).
const PAINT_PX: float = 3.0
const PAINT_COLORS: Array[Color] = [Color("#F06A8C"), Color("#5AC8E8"), Color("#F2C84B"), Color("#8ADB6A"),
		Color("#B58AF0"), Color("#F29A4B")]

## Лента: Balance.CLOCKWORK_TAPE байт, команды подряд с начала, 0 — пусто. Младшие четыре
## бита — команда, старшие — её число (этап 2: «повтори N»).
var tape: PackedByteArray = PackedByteArray()
var state: int = St.IDLE
## Почему котик отказался (state = FAIL).
var why: int = Why.NONE
## Следующая команда ленты.
var pc: int = 0
## Счётчики повторов: сколько кругов осталось блоку «повтори», считая идущий, — по клетке его
## заголовка (0 — блок не начат или кончился).
var _reps: PackedByteArray = PackedByteArray()
## Клетка ленты, которую котик выполняет или на которой отказался (−1 — нет).
var cur: int = -1
## Котик стоит у пульта, как поставили: клетку и сторону даёт home().
var at_home: bool = true
## Клетка котика (смещение от пульта) и куда он смотрит — когда он не у пульта.
var cat: Vector2i = Vector2i.ZERO
var face: int = 1
var slow: bool = false
## Сколько команд выполнено с пуска и сколько раз жали «пуск» (проверки, съёмка, звук клиента).
var steps: int = 0
var runs: int = 0
## Сколько из этих пусков дал луч (проверки, съёмка).
var beam_runs: int = 0
## Что котик несёт в лапах: вещь и сколько (IDs.I.NONE, 0 — лапы пусты) и клетка сундука, из
## которого он это взял: туда груз вернётся по «на место».
var hold_id: int = IDs.I.NONE
var hold_n: int = 0
var hold_from: Vector2i = Vector2i(-1, -1)
## Образец груза: «возьми» берёт только такие вещи (IDs.I.NONE — то, что лежит первым).
var want_id: int = IDs.I.NONE
## Краска: клетки, где котик покрасил пол, — смещения от пульта, по порядку. Она принадлежит
## пульту: «на место» её стирает, сняли пульт — её нет. Отдельного тайла у краски нет.
var paint: Array[Vector2i] = []
## Счёт этого пуска — для задачек (ClockworkTasks): что котик успел от «пуска» до «готово».
## Ведёт тот, кто считает программу; в сохранение и по сети не идёт — загрузили посреди ленты,
## и этот пуск задачек не решает.
var run_stats: Dictionary = {}
## Кто дал этот пуск: 0 — хозяин мира или луч, иначе — гость сетевого мира из своего окна: его
## пир (−1 — гость, которому уже не ответить). Задачки за пуск гостя идут гостю, не хозяину.
var _run_peer: int = 0
## Луч в пульте: вход прошлого перестроения, вход идущего прохода и вход прошлого такта.
var _beam: bool = false
var _beam_now: bool = false
var _beam_prev: bool = false
## Вход прочитан хотя бы одним перестроением после постановки или загрузки: до этого фронт
## не ловим — пульт, поставленный в горящий луч или загруженный, сам не стартует.
var _primed: bool = false
var _rebuilt: bool = false
## До следующей команды, с.
var _left: float = 0.0
## Сколько секунд котик стоит после ленты или отказа (ore_waits).
var _stood: float = 0.0
## Последний отказ, который прозвучал: [причина, клетка ленты, клетка котика]. Тот же отказ
## подряд — молча; выполненная команда, «стоп», правка и пуск от игрока стирают запись.
var _fail_sig: Array = []
## Рисунок: откуда едет котик (px от пульта) и сколько проехал, 0…1.
var _from: Vector2 = Vector2.ZERO
var _slide: float = 1.0
var _t: float = 0.0


func _init() -> void:
	kind = "Clockwork"
	z_index = 3
	can_turn = true
	turn_steps = 2
	beam_passer = true
	beam_logic = true
	tape.resize(Balance.CLOCKWORK_TAPE)
	_reps.resize(Balance.CLOCKWORK_TAPE)


func _enter_tree() -> void:
	add_to_group(GROUP)


# ------------------------------------------------------------------ ЛЕНТА
## Сколько команд на ленте.
func tape_len() -> int:
	for i in tape.size():
		if tape[i] == 0:
			return i
	return tape.size()


## Команда в клетке i (Cmd.NONE — пусто).
func cmd_at(i: int) -> int:
	return cmd_of(int(tape[i])) if i >= 0 and i < tape.size() else Cmd.NONE


## Команда клетки по её байту b. Младшие четыре бита — команда первого ряда (у «повтори» в
## старших — число кругов); младшие пусты, старшие нет — команда второго ряда: DIG + старшие.
## Байт 0 — конец ленты.
static func cmd_of(b: int) -> int:
	var c: int = b & 0x0F
	if c == Cmd.NONE and b != 0:
		return Cmd.DIG + ((b >> 4) & 0x0F)
	return c


## Байт клетки команды c (у «повтори» с числом — rep()): первый ряд — сам номер, второй —
## номер в ряду в старших битах.
static func byte_of(c: int) -> int:
	return (c - Cmd.DIG) << 4 if c > Cmd.DIG else c


## Есть ли у котика такая команда: дело из PALETTE или клетка блока из BLOCKS.
static func known(c: int) -> bool:
	return c > Cmd.NONE and c <= Cmd.DELVE


## Клетка блока: заголовок, «иначе» или «конец». Такта она не занимает.
static func is_block(c: int) -> bool:
	return c >= Cmd.REPEAT and c <= Cmd.END


## Заголовок блока: «повтори», «пока» или «если».
static func opens(c: int) -> bool:
	return c == Cmd.REPEAT or c == Cmd.WHILE or c == Cmd.IF


## Котик ленту не понял (блоки не сходятся) — а не «не смог» выполнить команду.
static func is_syntax(reason: int) -> bool:
	return reason >= Why.OPEN and reason <= Why.NESTED


## Байт клетки «повтори n раз».
static func rep(n: int) -> int:
	return Cmd.REPEAT | (clampi(n, REP_MIN, REP_MAX) << 4)


## Байт клетки ленты из записи raw (сохранение, файл мира, сценарий): чужая команда — 0. Число
## в старших четырёх битах есть только у «повтори» (нет его — REP_MIN). raw — байт клетки или
## номер команды первого ряда; KICK — и то и другое (16 = 0x10).
static func cell_byte(raw: int) -> int:
	var c: int = cmd_of(raw)
	if not known(c):
		return 0
	# Число в старших битах держится только у «повтори»; у остальных команд первого ряда оно
	# срезается. Номер команды второго ряда передают её байтом (byte_of): 17 — это «шаг» с
	# мусором, а не семнадцатая команда.
	return rep((raw >> 4) & 0x0F) if c == Cmd.REPEAT else byte_of(c)


## Что делает команда c — одной строкой для окна пульта.
static func cmd_help(c: int) -> String:
	if not known(c):
		return ""
	match c:
		Cmd.DOWN:
			return Tr.s(CMD_HELP[c]) % Balance.CLOCKWORK_DROP
		Cmd.TAKE:
			return Tr.s(CMD_HELP[c]) % Balance.CLOCKWORK_CARRY
		Cmd.KICK:
			return Tr.s(CMD_HELP[c]) % Balance.CLOCKWORK_KICK_CELLS
	return Tr.s(CMD_HELP[c])


## Слово команды c на языке игрока — для кнопки палитры и строки состояния. Лента в файле
## мира пишется словами CMD_NAME как есть.
static func cmd_word(c: int) -> String:
	return Tr.s(CMD_NAME[c]) if known(c) else ""


## Причина отказа reason на языке игрока.
static func why_word(reason: int) -> String:
	return Tr.s(WHY_TEXT[reason]) if reason > Why.NONE and reason < WHY_TEXT.size() else ""


## Клетка ленты словом: «шаг», «повтори 3».
static func cell_text(b: int) -> String:
	var c: int = cmd_of(b)
	if not known(c):
		return ""
	return "%s %d" % [CMD_NAME[c], clampi(b >> 4, REP_MIN, REP_MAX)] if c == Cmd.REPEAT else CMD_NAME[c]


## То же на языке игрока — для окна: «step», «repeat 3». Файл мира и журнал пишут cell_text().
static func cell_shown(b: int) -> String:
	var c: int = cmd_of(b)
	if not known(c):
		return ""
	return "%s %d" % [cmd_word(c), clampi(b >> 4, REP_MIN, REP_MAX)] if c == Cmd.REPEAT else cmd_word(c)


## Сколько раз повторяет блок «повтори» в клетке i (0 — там не «повтори»).
func reps_at(i: int) -> int:
	return clampi(int(tape[i]) >> 4, REP_MIN, REP_MAX) if cmd_at(i) == Cmd.REPEAT else 0


## Лента словами: «шаг, шаг, кругом»; у «повтори» — число: «повтори 3, шаг, конец».
func tape_text() -> String:
	var out: PackedStringArray = PackedStringArray()
	for i in tape_len():
		out.append(cell_text(int(tape[i])))
	return ", ".join(out)


## Слова ленты — для списка «есть такие команды»: «шаг, кругом, …, повтори N, пока, …».
static func words_text() -> String:
	var out: PackedStringArray = PackedStringArray()
	for c in range(1, CMD_NAME.size()):
		out.append("%s N" % CMD_NAME[c] if c == Cmd.REPEAT else CMD_NAME[c])
	return ", ".join(out)


## Лента из слов: «повтори 3 шаг конец». Между словами — пробелы или запятые; число пишут
## после «повтори», можно слитно: «повтори3». Ответ — [клетки ленты, слово, которого котик не
## знает ("" — все слова понятны)].
static func words_to_tape(text: String) -> Array:
	var cells: Array = []
	# Прошлое слово — «повтори» без числа: число может идти следом.
	var bare: bool = false
	for raw in text.to_lower().replace(",", " ").split(" ", false):
		var word: String = String(raw)
		if word.is_valid_int():
			var n: int = int(word)
			if not bare or n < REP_MIN or n > REP_MAX:
				return [cells, word]
			cells[cells.size() - 1] = rep(n)
			bare = false
			continue
		var digits: String = ""
		while word.length() > 1 and word.substr(word.length() - 1).is_valid_int():
			digits = word.substr(word.length() - 1) + digits
			word = word.substr(0, word.length() - 1)
		var c: int = CMD_NAME.find(word)
		if c <= 0 or (digits != "" and (c != Cmd.REPEAT or int(digits) < REP_MIN or int(digits) > REP_MAX)):
			return [cells, String(raw)]
		cells.append(rep(int(digits)) if digits != "" else cell_byte(byte_of(c)))
		bare = c == Cmd.REPEAT and digits == ""
	return [cells, ""]


## Разбор блоков ленты bytes (команды подряд с начала, 0 — конец). Ответ — словарь:
##   n — сколько команд; why, at — первая ошибка и её клетка (Why.NONE и −1 — блоки сходятся);
##   head[i] — клетка заголовка блока, в котором стоит клетка i (заголовок, «иначе» и «конец»
##   стоят в своём блоке; −1 — вне блоков); parent[h] — заголовок блока, в который вложен блок
##   h (−1 — не вложен); close[h] и mid[h] — клетки «конец» и «иначе» блока h (−1 — нет);
##   depth[i] — сколько блоков обнимают клетку i.
static func parse(bytes: PackedByteArray) -> Dictionary:
	var n: int = 0
	while n < bytes.size() and bytes[n] != 0:
		n += 1
	var head: PackedInt32Array = PackedInt32Array()
	var parent: PackedInt32Array = PackedInt32Array()
	var close: PackedInt32Array = PackedInt32Array()
	var mid: PackedInt32Array = PackedInt32Array()
	var depth: PackedInt32Array = PackedInt32Array()
	head.resize(n)
	parent.resize(n)
	close.resize(n)
	mid.resize(n)
	depth.resize(n)
	head.fill(-1)
	parent.fill(-1)
	close.fill(-1)
	mid.fill(-1)
	var open: Array[int] = []
	var why: int = Why.NONE
	var at: int = -1
	for i in n:
		var c: int = cmd_of(int(bytes[i]))
		var top: int = open.back() if not open.is_empty() else -1
		if opens(c):
			if open.size() >= NEST_MAX and why == Why.NONE:
				why = Why.NESTED
				at = i
			parent[i] = top
			open.append(i)
			head[i] = i
		elif c == Cmd.ELSE:
			if top >= 0 and cmd_of(int(bytes[top])) == Cmd.IF and mid[top] < 0:
				mid[top] = i
			elif why == Why.NONE:
				why = Why.STRAY_ELSE
				at = i
			head[i] = top
		elif c == Cmd.END:
			head[i] = top
			depth[i] = open.size()
			if top >= 0:
				close[top] = i
				open.pop_back()
			elif why == Why.NONE:
				why = Why.STRAY_END
				at = i
			continue
		else:
			head[i] = top
		depth[i] = open.size()
	if not open.is_empty() and why == Why.NONE:
		why = Why.OPEN
		at = open.back()
	return {"n": n, "why": why, "at": at, "head": head, "parent": parent, "close": close, "mid": mid, "depth": depth}


## Сходятся ли блоки ленты: [Why.NONE, −1] — да; иначе [почему нет, клетка].
func tape_check() -> Array:
	var p: Dictionary = parse(tape)
	return [int(p["why"]), int(p["at"])]


## Заголовки блоков «повтори», которые обнимают клетку i: внешний — первым.
func rep_heads(i: int) -> Array:
	var out: Array = []
	if i < 0 or i >= tape_len():
		return out
	var p: Dictionary = parse(tape)
	var h: int = int(p["head"][i])
	while h >= 0 and out.size() < NEST_MAX:
		if cmd_at(h) == Cmd.REPEAT:
			out.push_front(h)
		h = int(p["parent"][h])
	return out


## Число на клетке «повтори» i: пока котик идёт по её блоку — сколько кругов осталось,
## считая идущий; иначе — сколько раз блок повторяет.
func reps_shown(i: int) -> int:
	if (state == St.RUN or state == St.FAIL) and int(_reps[i]) > 0 and rep_heads(cur).has(i):
		return int(_reps[i])
	return reps_at(i)


## Вставить команду перед клеткой at (at = длине ленты — в конец): c — команда Cmd первого ряда или
## байт клетки (rep(n), byte_of(c)). false — лента полна или такой команды нет. Правка останавливает программу.
func insert_cmd(at: int, c: int) -> bool:
	var n: int = tape_len()
	var b: int = cell_byte(c)
	if n >= tape.size() or b == 0:
		return false
	var i: int = clampi(at, 0, n)
	for k in range(n, i, -1):
		tape[k] = tape[k - 1]
	tape[i] = b
	_edited()
	return true


## Вставить блок перед клеткой at: заголовок c («повтори», «пока» или «если») и сразу за ним
## «конец» — команды блока встают между ними. false — на ленте нет двух свободных клеток или
## c — не заголовок.
func insert_block(at: int, c: int) -> bool:
	var n: int = tape_len()
	if n + 2 > tape.size() or not opens(cmd_of(c)):
		return false
	var i: int = clampi(at, 0, n)
	for k in range(n + 1, i + 1, -1):
		tape[k] = tape[k - 2]
	tape[i] = cell_byte(c)
	tape[i + 1] = Cmd.END
	_edited()
	return true


## Сколько раз повторяет блок «повтори» в клетке at. false — там не «повтори» или число не
## от REP_MIN до REP_MAX.
func set_num(at: int, n: int) -> bool:
	if cmd_at(at) != Cmd.REPEAT or n < REP_MIN or n > REP_MAX:
		return false
	if reps_at(at) != n:
		tape[at] = rep(n)
		_edited()
	return true


## Заголовки блоков, которые обнимают место перед клеткой at — туда встанет новая команда:
## внешний — первым. Блок без «конец» тянется до конца ленты.
func blocks_at(at: int) -> Array:
	var p: Dictionary = parse(tape)
	var out: Array = []
	for h in mini(at, int(p["n"])):
		if opens(cmd_at(h)) and (int(p["close"][h]) < 0 or int(p["close"][h]) >= at):
			out.append(h)
	return out


## Можно ли поставить команду c перед клеткой at так, как это делает окно: "" — можно, иначе
## строка для окна. Блок встаёт двумя клетками и не глубже NEST_MAX; «иначе» — только внутрь
## «если», и одно; «конец» отдельно не ставят.
func can_add(at: int, c: int) -> String:
	var n: int = tape_len()
	if not known(c):
		return SAY_UNKNOWN
	if c == Cmd.END:
		return SAY_END_ALONE
	var around: Array = blocks_at(clampi(at, 0, n))
	if opens(c):
		if around.size() >= NEST_MAX:
			return String(WHY_FIX[Why.NESTED])
		if n + 2 > tape.size():
			return SAY_NO_ROOM
		return ""
	if c == Cmd.ELSE:
		var h: int = int(around.back()) if not around.is_empty() else -1
		if h < 0 or cmd_at(h) != Cmd.IF or int(parse(tape)["mid"][h]) >= 0:
			return String(WHY_FIX[Why.STRAY_ELSE])
	if n >= tape.size():
		return SAY_FULL
	return ""


## Поставить команду c перед клеткой at — так, как это делает окно (can_add): заголовок
## блока встаёт вместе со своим «конец», команды блока потом ставят между ними. Ответ — ""
## или почему нельзя.
func add_cmd(at: int, c: int) -> String:
	var no: String = can_add(at, c)
	if no != "":
		return no
	if opens(c):
		insert_block(at, c)
	else:
		insert_cmd(at, byte_of(c))
	return ""


## Какие клетки уйдут с ленты вместе с клеткой at: заголовок блока и его «конец» уносят друг
## друга и «иначе» между ними — команды блока остаются на ленте. Остальные клетки уходят одни.
func erase_list(at: int) -> Array:
	if at < 0 or at >= tape_len():
		return []
	var c: int = cmd_at(at)
	if not opens(c) and c != Cmd.END:
		return [at]
	var p: Dictionary = parse(tape)
	var h: int = int(p["head"][at])
	if h < 0:
		return [at]
	var out: Array = [h]
	for k in [int(p["mid"][h]), int(p["close"][h])]:
		if k >= 0:
			out.append(k)
	return out


## Убрать клетку at: лента смыкается. Заголовок блока и его «конец» уходят вместе
## (erase_list). false — такой клетки нет.
func erase_cmd(at: int) -> bool:
	var gone: Array = erase_list(at)
	if gone.is_empty():
		return false
	var kept: PackedByteArray = PackedByteArray()
	for i in tape_len():
		if not gone.has(i):
			kept.append(tape[i])
	tape.fill(0)
	for i in kept.size():
		tape[i] = kept[i]
	_edited()
	return true


func clear_tape() -> void:
	tape.fill(0)
	_edited()


## Записать ленту целиком (сценарии, съёмка): клетки по порядку — команды Cmd (у «повтори» —
## rep(n)) или лента словами: «повтори 3, шаг, конец».
func set_tape(cmds) -> void:
	var cells: Array = []
	if cmds is String:
		cells = words_to_tape(String(cmds))[0]
	elif cmds is Array:
		cells = cmds
	tape.fill(0)
	var n: int = 0
	for c in cells:
		var b: int = cell_byte(int(c))
		if n < tape.size() and b != 0:
			tape[n] = b
			n += 1
	_edited()


## Номер готовой ленты на пульте (−1 — лента своя или пуста).
func starter() -> int:
	return STARTERS.find(tape_text())


## Поставить готовую ленту n. false — на пульте уже есть лента или такого номера нет.
func set_starter(n: int) -> bool:
	if tape_len() > 0 or n < 0 or n >= STARTERS.size():
		return false
	set_tape(STARTERS[n])
	return true


## Возит ли этот котик в постройку m: на ленте есть «возьми» и «положи», а m — на его полу и не
## дальше поводка. По этому ящик заказа говорит «везёт заводной котик» (FarmBoard._order_step).
func hauls_to(m: MachineBase) -> bool:
	if m.cell.y != cell.y or absi(m.cell.x - cell.x) > Balance.CLOCKWORK_LEASH:
		return false
	var takes: bool = false
	for i in tape_len():
		if cmd_at(i) == Cmd.TAKE:
			takes = true
		elif cmd_at(i) == Cmd.PUT and takes:
			return true
	return false


## Ленту правили: программа останавливается, котик остаётся, где стоит.
func _edited() -> void:
	if state != St.IDLE:
		state = St.IDLE
	pc = 0
	cur = -1
	why = Why.NONE
	_left = 0.0
	_fail_sig = []
	_reps.fill(0)
	queue_redraw()


# ------------------------------------------------------------------ КОТИК
## Куда котик смотрит у пульта: 1 — вправо, −1 — влево (ПКМ по пульту).
func home_face() -> int:
	return 1 if dir == 0 else -1


## Где котик стоит у пульта (смещение от него): сбоку, а если там не встать — у самого пульта.
func home() -> Vector2i:
	var side: Vector2i = Vector2i(home_face(), 0)
	return side if WorkerPath.stands(cell + side) else Vector2i.ZERO


## Где котик сейчас (смещение от пульта) и куда смотрит.
func where() -> Vector2i:
	return home() if at_home else cat


func facing() -> int:
	return home_face() if at_home else face


## Клетка мира, где стоит котик.
func cat_cell() -> Vector2i:
	return cell + where()


## Почему котику не шагнуть в клетку мира to (Why.NONE — можно).
func step_block(to: Vector2i) -> int:
	if not WorkerPath.passable(to):
		return Why.WALL
	if not WorkerPath.stands(to):
		return Why.CLIFF
	if rival_bank(to) != null:
		return Why.WALL
	var leash: int = Balance.CLOCKWORK_LEASH + (Balance.HEIST_TOY_LEASH if Game.fair.sites.site_at(to) != 0 else 0)
	if maxi(absi(to.x - cell.x), absi(to.y - cell.y)) > leash:
		return Why.LEASH
	return Why.NONE


## Копилка соседа-бота в клетке c; null — там другое. Перед ней котик встаёт сам: «пока — шаг»
## доводит его до неё с любого места.
static func rival_bank(c: Vector2i) -> FishPail:
	var m = World.machines.get(c)
	if not is_instance_valid(m) or not m is FishPail:
		return null
	return m as FishPail if Game.fair.sites.bot_id((m as FishPail).owner_uid) != 0 else null


## Котик сейчас на ходу: едет из клетки в клетку. Стоящий, хоть и заведённый, лазутчика не ловит.
func patrols() -> bool:
	return state == St.RUN and _slide < 1.0


## Где котик нарисован, в точках мира.
func cat_at() -> Vector2:
	return global_position + _cat_px()


## «Вверх»: на ступеньку в один блок — в клетку наискосок вперёд и вверх. Ответ — [почему
## нельзя (Why.NONE — можно), куда (смещение от пульта)].
func up_plan() -> Array:
	var at: Vector2i = cell + cat
	var front: Vector2i = at + Vector2i(face, 0)
	if WorkerPath.passable(front):
		return [Why.NO_STEP, cat]
	if not WorkerPath.passable(at + Vector2i(0, -1)):
		return [Why.CEIL, cat]
	var to: Vector2i = front + Vector2i(0, -1)
	if not WorkerPath.passable(to):
		return [Why.HIGH, cat]
	return [step_block(to), to - cell]


## «Вниз»: вперёд с уступа и на пол ниже — не глубже Balance.CLOCKWORK_DROP клеток. Ответ —
## как у up_plan.
func down_plan() -> Array:
	var front: Vector2i = cell + cat + Vector2i(face, 0)
	if not WorkerPath.passable(front):
		return [Why.WALL, cat]
	if WorkerPath.stands(front):
		return [Why.NO_DROP, cat]
	var c: Vector2i = front
	for k in Balance.CLOCKWORK_DROP:
		# Ниже не пол и не воздух (лава): приземлиться негде.
		if not WorkerPath.passable(c + Vector2i(0, 1)):
			return [Why.CLIFF, cat]
		c.y += 1
		if WorkerPath.stands(c):
			return [step_block(c), c - cell]
	return [Why.DEEP, cat]


## Глаз котика: свободно ли впереди — получится ли «шаг» с того места, где он стоит. Блок,
## обрыв и конец поводка — не свободно: «пока» на этом кончается, «если» идёт в первую ветку.
func ahead_free() -> bool:
	return step_block(cell + where() + Vector2i(facing(), 0)) == Why.NONE


func tick_time() -> float:
	return Balance.CLOCKWORK_TICK_SLOW if slow else Balance.CLOCKWORK_TICK


## Пуск: лента с первой клетки, котик — оттуда, где стоит. false — лента пуста или блоки в
## ней не сходятся: тогда котик её не понимает, стоит на месте и говорит почему (state — FAIL,
## cur — клетка). by_beam — пустил луч, а не игрок: тот же отказ на том же месте второй раз
## не звучит (_refuse).
func run(by_beam: bool = false) -> bool:
	if tape_len() == 0:
		return false
	if not by_beam:
		_fail_sig = []
	_reps.fill(0)
	var bad: Array = tape_check()
	if int(bad[0]) != Why.NONE:
		pc = 0
		cur = int(bad[1])
		_refuse(int(bad[0]))
		return false
	_leave_home()
	pc = 0
	cur = -1
	why = Why.NONE
	steps = 0
	runs = (runs + 1) & 0xFF
	run_stats = {"beam": by_beam, "from": cat}
	_run_peer = 0
	state = St.RUN
	_left = START_DELAY
	queue_redraw()
	return true


## Стоп: программа останавливается, котик остаётся, где стоит.
func stop() -> void:
	state = St.IDLE
	pc = 0
	cur = -1
	why = Why.NONE
	_left = 0.0
	_fail_sig = []
	_reps.fill(0)
	queue_redraw()


## На место: котик возвращается к пульту, лента — на первую клетку. Груз из лап — обратно
## в сундук, из которого взят. Краска стирается: следующий пуск рисует с чистого пола.
func go_home() -> void:
	var was: Vector2 = _cat_px()
	stop()
	_unload()
	_wipe_paint()
	at_home = true
	cat = Vector2i.ZERO
	face = 1
	_slide_from(was)


## Котик больше не «как поставили»: его клетка и сторона теперь свои.
func _leave_home() -> void:
	if not at_home:
		return
	cat = home()
	face = home_face()
	at_home = false


func _process(delta: float) -> void:
	super(delta)
	_t += delta
	if _slide < 1.0:
		_slide = minf(1.0, _slide + delta / SLIDE_TIME)
		queue_redraw()
	# Мигалка пускает котика и в отказе: пуск и новый отказ — один такт, сюда RUN не доходит.
	if state == St.DONE or state == St.FAIL:
		_stood += delta
	else:
		_stood = 0.0
	if state != St.RUN or not Net.is_authority():
		return
	_left -= delta
	if _left <= 0.0:
		_advance()


## Такт: следующая команда ленты. Клетки блоков по дороге к ней такта не занимают (_branch).
## После последней команды котик стоит ещё такт — и «готово».
func _advance() -> void:
	_fall()
	var p: Dictionary = parse(tape)
	if int(p["why"]) != Why.NONE:
		# Лента из сохранения, в которой блоки не сходятся: котик её не понимает.
		cur = int(p["at"])
		_refuse(int(p["why"]))
		return
	var n: int = int(p["n"])
	var thought: int = 0
	# Заголовки «пока», в которые котик в этот такт уже вошёл (бит — клетка ленты).
	var entered: int = 0
	while pc < n and is_block(cmd_at(pc)):
		var loops: bool = cmd_at(pc) == Cmd.WHILE and ahead_free()
		if thought >= THINK_MAX or (loops and (entered & (1 << pc)) != 0):
			# Круг без единого дела (пустое «пока»): мир за него не изменился, и следующий
			# был бы таким же. Котик думает до следующего такта.
			cur = pc
			_left += tick_time()
			queue_redraw()
			return
		thought += 1
		if loops:
			entered |= 1 << pc
		_branch(p)
	if pc >= n:
		state = St.DONE
		cur = -1
		_left = 0.0
		_reps.fill(0)
		queue_redraw()
		if ran_tape() and is_instance_valid(Game.star_echo):
			Game.star_echo.worked(self)
		_finished()
		return
	cur = pc
	match cmd_at(pc):
		Cmd.STEP:
			var to: Vector2i = cat + Vector2i(face, 0)
			var block: int = step_block(cell + to)
			if block != Why.NONE:
				_refuse(block)
				return
			_move(to)
			_count("moves")
		Cmd.TURN:
			face = -face
		Cmd.UP, Cmd.DOWN:
			var plan: Array = up_plan() if cmd_at(pc) == Cmd.UP else down_plan()
			if int(plan[0]) != Why.NONE:
				_refuse(int(plan[0]))
				return
			_move(plan[1])
			_count("moves")
			if cmd_at(pc) == Cmd.UP:
				_count("ups")
		Cmd.TAKE:
			var bank: FishPail = rival_bank(front_cell())
			if bank != null:
				var got: int = Game.fair.heist.toy(bank)
				if got == Game.fair.heist.Toy.RED or got == Game.fair.heist.Toy.NOT_NOW:
					_refuse(Why.RED if got == Game.fair.heist.Toy.RED else Why.SHUT)
					return
				if got == Game.fair.heist.Toy.WON:
					pc = n - 1   # рыбки у хозяина: остаток ленты не нужен
			else:
				var no_take: int = _take()
				if no_take != Why.NONE:
					_refuse(no_take)
					return
		Cmd.PUT:
			var had: int = hold_n
			var no_put: int = _put()
			if no_put != Why.NONE:
				_refuse(no_put)
				return
			_count("carried", had - hold_n)
		Cmd.PAINT:
			var fresh: bool = not paint.has(cat)
			_paint()
			if fresh:
				_count("paints")
		Cmd.PLACE, Cmd.DIG:
			var no_deed: int = _place() if cmd_at(pc) == Cmd.PLACE else _dig()
			if no_deed != Why.NONE:
				_refuse(no_deed)
				return
			_count("places" if cmd_at(pc) == Cmd.PLACE else "digs")
		Cmd.DELVE:
			var no_delve: int = _delve()
			if no_delve != Why.NONE:
				_refuse(no_delve)
				return
			_count("digs")
		Cmd.KICK:
			var no_kick: int = _kick()
			if no_kick != Why.NONE:
				_refuse(no_kick)
				return
			_count("kicks")
	_tick_sound(cmd_at(pc))
	_fail_sig = []
	pc += 1
	steps = (steps + 1) & 0xFF
	_left += tick_time()
	queue_redraw()


## Клетка блока под указателем: куда лента идёт дальше. p — разбор ленты, блоки в ней
## сходятся. «Повтори» заводит счётчик кругов, «пока» и «если» спрашивают глаз котика
## (ahead_free), «конец» возвращает к началу круга или выпускает из блока.
func _branch(p: Dictionary) -> void:
	var h: int = int(p["head"][pc])
	var close: int = int(p["close"][h])
	match cmd_at(pc):
		Cmd.REPEAT:
			_reps[pc] = reps_at(pc)
			pc += 1
		Cmd.WHILE:
			if ahead_free():
				_count("whiles")
				pc += 1
			else:
				pc = close + 1
		Cmd.IF:
			var mid: int = int(p["mid"][pc])
			if not ahead_free():
				_count("if_yes")
				pc += 1
			else:
				# «Иначе» есть — сработала вторая ветка; нет — блок просто пропущен.
				if mid >= 0:
					_count("if_no")
				pc = (mid if mid >= 0 else close) + 1
		Cmd.ELSE:
			# Первая ветка «если» дошла до «иначе»: вторая пропускается.
			pc = close + 1
		Cmd.END:
			match cmd_at(h):
				Cmd.REPEAT:
					_count("rounds")
					_reps[h] = maxi(0, int(_reps[h]) - 1)
					pc = h + 1 if int(_reps[h]) > 0 else pc + 1
				Cmd.WHILE:
					pc = h
				_:
					pc += 1


## В том числе после загрузки: у пуска есть исполненная команда и конец без отказа.
func ran_tape() -> bool:
	return state == St.DONE and steps > 0


## Прибавить к счёту этого пуска (run_stats): шаги, ступеньки, круги блоков, дела.
func _count(key: String, n: int = 1) -> void:
	if n > 0:
		run_stats[key] = int(run_stats.get(key, 0)) + n


## Лента пройдена до конца: счёт пуска идёт задачкам (ClockworkTasks). Считает тот, кто считает
## программу. Пустил хозяин мира или луч — задачки хозяина: котик называет их его герою (на
## выделенном сервере хозяина-игрока нет — решать некому). Пустил гость сетевого мира — задачки
## гостя: решённое лежит в его профиле, поэтому хозяин шлёт ему маску (NetCodec.Ev.TASKS), а
## записывает и говорит о них его устройство. Хозяину пуск гостя не засчитывается.
func _finished() -> void:
	if not is_inside_tree() or not Net.is_authority() or not run_stats.has("from"):
		return
	var stats: Dictionary = run_stats.duplicate()
	stats["cmds"] = steps
	stats["back"] = cat == stats["from"]
	_award(ClockworkTasks.solved_by(stats))


## Задачки solved (ключи) — тому, кто пустил котика последним: хозяину мира (и лучу) — его
## герою строкой, гостю — маской (NetCodec.Ev.TASKS). На выделенном сервере хозяина-игрока нет.
func _award(solved: Array) -> void:
	if solved.is_empty():
		return
	if _run_peer != 0:
		var mask: int = ClockworkTasks.mask_of(solved)
		# Гость ушёл, пока котик шёл по ленте, — сказать некому.
		if mask != 0 and Net.is_host() and Net.peers.has(_run_peer):
			Net.send_on(2, NetCodec.Msg.EVENT, NetCodec.encode_tasks(global_position, mask), _run_peer)
		return
	var hero = Game.player
	if Net.dedicated or hero == null or not is_instance_valid(hero):
		return
	for line in ClockworkTasks.note_keys(solved):
		hero._notify(String(line), ClockworkTasks.COLOR, IDs.I.CLOCKWORK)


## Мячик, который пнул котик, влетел в ворота (ToyGoal зовёт у хоста и в одиночной игре):
## задачка «Гол программой» — тому, кто пустил котика. Мячик мог докатиться и после конца
## ленты: гол засчитывается всё равно — пинок был программы.
func scored() -> void:
	if not is_inside_tree() or not Net.is_authority():
		return
	_count("goals")
	_award(["goal"])


## Отказ: команда не выполнена, программа стоит, клетка ленты — красная. Тот же отказ на том
## же месте подряд (луч пускает котика снова, а сундук всё ещё пуст) звучит один раз.
func _refuse(reason: int) -> void:
	state = St.FAIL
	why = reason
	_left = 0.0
	var sig: Array = [reason, cur, cat]
	if sig != _fail_sig:
		_fail_sig = sig
		anim = 1.0
		_fail_sound()
	queue_redraw()


## Пол из-под котика убрали: он опускается на пол ниже.
func _fall() -> void:
	var c: Vector2i = cell + cat
	var n: int = 0
	while n < FALL_MAX and WorkerPath.passable(c) and not WorkerPath.stands(c) \
			and WorkerPath.passable(c + Vector2i(0, 1)):
		c.y += 1
		n += 1
	if n > 0:
		_move(c - cell)


func _move(to: Vector2i) -> void:
	var was: Vector2 = _cat_px()
	cat = to
	_slide_from(was)


func _slide_from(was: Vector2) -> void:
	_from = was
	_slide = 0.0
	queue_redraw()


# ------------------------------------------------------------------ ЛАПЫ
## Постройка рядом с котиком, годная для дела: сначала та, что перед ним, потом та, в чьей
## клетке он стоит (сквозь постройки он проходит). Сам пульт не в счёт. fits(m) — годится ли.
func _near(fits: Callable) -> MachineBase:
	for off in [Vector2i(face, 0), Vector2i.ZERO]:
		var m = World.machines.get(cell + cat + off)
		if m != null and is_instance_valid(m) and m != self and not m.is_queued_for_deletion() and bool(fits.call(m)):
			return m
	return null


## «Возьми»: из сундука рядом — до Balance.CLOCKWORK_CARRY вещей одного вида. В лапах уже
## что-то есть — добирает того же. Лапы пусты: показан образец — берёт такие вещи, не показан —
## то, что лежит в сундуке первым. Why.NONE — в лапах есть груз; иначе почему нет.
func _take() -> int:
	var box: Chest = _near(func(m) -> bool: return m is Chest) as Chest
	if box == null:
		return Why.NO_BOX
	# Сундук ушедшего хозяина чужому котику не отдаёт (Chest.gives_to): для него он пуст —
	# котик ждёт груза, а тому, кто поставил пульт, об этом сказано словами.
	if not box.gives_to(self):
		return Why.EMPTY
	# Первая вещь сундука: её берут без образца; по ней же видно, пуст ли сундук.
	var first: int = IDs.I.NONE
	for s in box.slots:
		if not s.is_empty():
			first = int(s.id)
			break
	var id: int = hold_id if hold_n > 0 else want_id
	if id == IDs.I.NONE:
		id = first
	var got: int = 0
	while id != IDs.I.NONE and hold_n < Balance.CLOCKWORK_CARRY and box.take_any(id) == id:
		hold_n += 1
		got += 1
	if hold_n <= 0:
		# В сундуке что-то лежит, но не образец — отказ другой: котик ждёт свой груз.
		return Why.EMPTY if first == IDs.I.NONE else Why.NO_SUCH
	hold_id = id
	if got > 0:
		hold_from = box.cell
		InvOps.chest_changed(box)
	return Why.NONE


## «Положи»: в постройку рядом, которая принимает груз (WorkCart.takes_cargo). Что она не
## взяла — полна или ей это не нужно — остаётся в лапах, и это не отказ: лента идёт дальше, в
## следующий круг котик попробует снова. Отказ — когда нести нечего или класть некуда вовсе.
func _put() -> int:
	if hold_n <= 0:
		return Why.BARE
	var m: MachineBase = _near(func(x) -> bool: return WorkCart.takes_cargo(x))
	if m == null:
		return Why.NOWHERE
	# Груз из сундука ушедшего хозяина его котик кладёт только в его же постройки: чужой
	# сундук, подставленный на пути, груза не получит (NetLapse.cargo_barred).
	if NetLapse.cargo_barred(World.machines.get(hold_from), m):
		return Why.NOWHERE
	var left: int = hold_n
	if m is Chest:
		left = Workplace.stow(m as Chest, hold_id, hold_n)
		InvOps.chest_changed(m as Chest)
	elif m.input_accepts(hold_id):
		left = int(m.receive_item(hold_id, hold_n))
		# Кормушка червя помнит, из какого сундука её кормят без хозяина (счёт запаса, В9б).
		if m is WormFeeder and left < hold_n:
			(m as WormFeeder).fed_from(hold_from)
	# Пустил луч, и груз принят в дело (не просто переложен в сундук) — очки ярмарки (ADR-036).
	if left < hold_n and bool(run_stats.get("beam", false)) and (not m is Chest or m is OrderBox):
		Game.fair.note_light(placed_by)
	hold_n = clampi(left, 0, hold_n)
	if hold_n <= 0:
		hold_id = IDs.I.NONE
	return Why.NONE


## Лапы пустеют («на место», пульт сняли): груз — обратно в сундук, из которого взят, а что
## не влезло или сундука уже нет — на землю у пульта. Ничего не пропадает.
func _unload() -> void:
	if hold_n <= 0 or not Net.is_authority():
		return
	var left: int = hold_n
	var box = World.machines.get(hold_from)
	if box != null and is_instance_valid(box) and not box.is_queued_for_deletion() and box is Chest:
		left = Workplace.stow(box as Chest, hold_id, left, true)
		InvOps.chest_changed(box as Chest)
	if left > 0 and is_inside_tree():
		# Груз ждёт хозяина у пульта и не рассыпается по сроку уборки. Хозяина нет в мире — и в
		# лапы гостю не идёт: ленту «на место» у полного сундука может поставить любой.
		put_out(hold_id, left, global_position + Vector2(0.0, -6.0), box).keep()
	hold_id = IDs.I.NONE
	hold_n = 0
	queue_redraw()


# ------------------------------------------------------------------ ДЕЛА
## Сундук у пульта: тот, что стоит к нему вплотную. Из него «поставь» берёт блоки, в него
## «копай» складывает выкопанное. Их несколько — берётся первый: с той стороны, где котика
## нет, потом с его стороны, сверху и снизу. null — сундука нет.
func supply() -> Chest:
	for off in [Vector2i(-home_face(), 0), Vector2i(home_face(), 0), Vector2i(0, -1), Vector2i(0, 1)]:
		var m = World.machines.get(cell + off)
		if m != null and is_instance_valid(m) and not m.is_queued_for_deletion() and m is Chest:
			return m
	return null


## Копает ли лента: есть ли на ней «копай» или «рой».
func digs() -> bool:
	for i in tape_len():
		if cmd_at(i) == Cmd.DIG or cmd_at(i) == Cmd.DELVE:
			return true
	return false


## Котик докопал и стоит, а в сундуке у пульта что-то лежит: руду пора забрать. Это слышит датчик
## «ЯЩИК» у того же сундука (Chest.sense_full): полного сундука шахтёр почти никогда не набирает.
func ore_waits() -> bool:
	if _stood < ORE_CALL or not digs():
		return false
	var box: Chest = supply()
	if box != null:
		for s in box.slots:
			if not s.is_empty():
				return true
	return false


## Клетка мира перед котиком: туда он ставит блок и оттуда копает.
func front_cell() -> Vector2i:
	return cell + where() + Vector2i(facing(), 0)


## Покрашена ли клетка мира c краской этого пульта.
func painted(c: Vector2i) -> bool:
	return paint.has(c - cell)


## «Покрась»: пол под котиком — в цвет пульта. Отказа нет: покрашенное остаётся покрашенным.
## Больше Balance.CLOCKWORK_PAINT клеток пульт не помнит — стирается самая старая.
func _paint() -> void:
	if paint.has(cat):
		return
	paint.append(cat)
	while paint.size() > Balance.CLOCKWORK_PAINT:
		paint.remove_at(0)


## Краска стирается: «на место» и пульт сняли.
func _wipe_paint() -> void:
	if paint.is_empty():
		return
	paint.clear()
	queue_redraw()


## Тайл, которым встаёт вещь id (DB.item_place — «tile:N»); −1 — это не блок.
static func block_tile(id: int) -> int:
	var place: String = DB.item_place(id)
	return int(place.substr(5)) if place.begins_with("tile:") else -1


## Дальше поводка котик не ставит и не копает: пульт у чужого дома чужих стен не достанет.
func _out_of_reach(c: Vector2i) -> bool:
	return maxi(absi(c.x - cell.x), absi(c.y - cell.y)) > Balance.CLOCKWORK_LEASH


## Стоит ли в клетке мира c кто-то из героев: блок на голову котик не ставит.
static func _hero_in(c: Vector2i) -> bool:
	var box: Rect2 = Rect2(Vector2(c) * float(World.TILE), Vector2(World.TILE, World.TILE))
	for h in Game.players:
		if is_instance_valid(h) and box.intersects(Player.box_of(h as Node2D)):
			return true
	return false


## «Поставь»: блок из сундука у пульта — в клетку перед котиком. Показан образец груза —
## только такой блок. Клетка свободна, когда её занял бы и герой (Player.place_denial): в ней
## воздух или вода, нет постройки, открытой двери и героя. Why.NONE — блок встал.
func _place() -> int:
	var box: Chest = supply()
	if box == null:
		return Why.NO_BOX
	var c: Vector2i = front_cell()
	if _out_of_reach(c):
		return Why.LEASH
	var tid: int = World.get_tile_v(c) if World.in_bounds(c.x, c.y) else IDs.T.BEDROCK
	if tid == IDs.T.DOOR_OPEN or (tid != IDs.T.AIR and not DB.is_liquid(tid)) or World.machines.has(c) or _hero_in(c):
		return Why.BUSY
	# Сундук ушедшего хозяина чужому котику блоков не даёт (Chest.gives_to), как и груза.
	if not box.gives_to(self):
		return Why.NO_BLOCK
	for s in box.slots:
		if s.is_empty() or (want_id != IDs.I.NONE and int(s.id) != want_id):
			continue
		var id: int = int(s.id)
		var tile: int = block_tile(id)
		if tile < 0 or not World.tile_place_ok(c, tile):
			continue
		if box.take_any(id) != id:
			continue
		World.set_tile(c.x, c.y, tile)
		InvOps.chest_changed(box)
		_chip(c, tile)
		return Why.NONE
	return Why.NO_BLOCK


## «Копай»: блок перед котиком — в сундук у пульта. Копается то, что выкопал бы герой
## (Player.can_dig): не коренная порода и не фундамент Мурграда; постройки котик не разбирает.
## Сундук полон — блок остаётся на месте: выкопанное не пропадает. Why.NONE — выкопан.
func _dig() -> int:
	return _dig_at(front_cell())


## «Рой»: блок под котиком — в сундук у пульта, а котик опускается в вырытое. Отказы — те же, что у
## «копай», и ещё: внизу пещера, а её пол дальше поводка, или приземлиться не на что (лава). Из-под постройки, в клетке которой он стоит, пол не уходит: сундук и
## пульт остаются на месте.
func _delve() -> int:
	var c: Vector2i = cell + cat + Vector2i(0, 1)
	if World.machines.has(cell + cat):
		return Why.HARD
	var land: int = _landing(c)
	if land != Why.NONE:
		return land
	var no: int = _dig_at(c)
	if no == Why.NONE:
		_fall()
	return no


## Опустится ли котик, вырыв клетку c: Why.NONE — под ней пол, и он на поводке; иначе почему ему туда
## нельзя. Глубина не важна: котик опускается сам, как и когда пол из-под него убрали (_fall).
func _landing(c: Vector2i) -> int:
	var at: Vector2i = c
	while not _out_of_reach(at):
		var below: Vector2i = at + Vector2i(0, 1)
		if DB.tile_solid(World.get_tile_v(below)):
			return Why.NONE
		if not WorkerPath.passable(below):
			return Why.CLIFF
		at = below
	return Why.LEASH


## Выкопать клетку мира c в сундук у пульта (_dig, _delve). Why.NONE — выкопана.
func _dig_at(c: Vector2i) -> int:
	var box: Chest = supply()
	if box == null:
		return Why.NO_BOX
	if _out_of_reach(c):
		return Why.LEASH
	if World.machines.has(c):
		return Why.HARD
	var tid: int = World.get_tile_v(c) if World.in_bounds(c.x, c.y) else IDs.T.AIR
	if tid == IDs.T.AIR or DB.is_liquid(tid):
		return Why.NOTHING
	if not Player.can_dig(c):
		return Why.HARD
	var drop: int = DB.tile_drop(tid)
	if drop != IDs.I.NONE and not Workplace.chest_room(box, drop):
		return Why.FULL
	World.set_tile(c.x, c.y, IDs.T.AIR)
	_chip(c, tid)
	if drop != IDs.I.NONE:
		_keep(box, drop, 1, c)
	# Срубил ствол — крона без опоры падает, как у героя: брёвна упавших стеблей — туда же.
	var above: int = World.get_tile(c.x, c.y - 1)
	if tid == IDs.T.TREE or tid == IDs.T.LEAVES or above == IDs.T.TREE or above == IDs.T.LEAVES:
		for f in World.fix_floating_near(c):
			if int(f[1]) == IDs.T.TREE:
				_keep(box, IDs.I.LOG, 1, f[0])
	InvOps.chest_changed(box)
	return Why.NONE

# ------------------------------------------------------------------ МЯЧИК (этап 7)
## Мячик перед котиком: в его клетке или в соседней, куда он смотрит, на высоте его клетки
## (мячик под лапами — тоже перед ним). Ближайший к котику; null — бить нечего. Марионеток
## клиента не трогаем: мячик считает хост.
func ball_ahead() -> ToyBall:
	var feet: Vector2 = global_position + _cat_stand()
	var f: float = float(facing())
	var near_x: float = feet.x - f * float(World.TILE) * 0.5
	var far_x: float = feet.x + f * float(World.TILE) * 1.5
	var zone: Rect2 = Rect2(minf(near_x, far_x), feet.y - float(World.TILE) - 2.0, float(World.TILE) * 2.0,
			float(World.TILE) + 4.0)
	var best: ToyBall = null
	var best_d: float = INF
	for n in get_tree().get_nodes_in_group(ToyBall.GROUP):
		var b: ToyBall = n as ToyBall
		if b == null or b.net_puppet or b.is_queued_for_deletion() or not zone.has_point(b.global_position):
			continue
		var d: float = absf(b.global_position.x - feet.x)
		if d < best_d:
			best_d = d
			best = b
	return best


## «Пни»: мячик перед котиком летит вперёд — так, чтобы по ровному полу лечь в
## Balance.CLOCKWORK_KICK_CELLS клетках (ToyBall.lob_to_rest): по нему можно рассчитать ленту.
## Бьёт лапа котика, а не героя (ToyBall.bat): ворота запомнят, что забил котик (scored).
## Why.NONE — мячик полетел; Why.NO_BALL — бить нечего.
func _kick() -> int:
	var ball: ToyBall = ball_ahead()
	if ball == null:
		return Why.NO_BALL
	var dx: float = float(facing()) * float(Balance.CLOCKWORK_KICK_CELLS * World.TILE)
	ball.bat(self, ToyBall.lob_to_rest(dx, Balance.CLOCKWORK_KICK_UP))
	return Why.NONE



## Выкопанное — в сундук у пульта; что не влезло — на землю там, где выкопано.
func _keep(box: Chest, id: int, n: int, from: Vector2i) -> void:
	var left: int = Workplace.stow(box, id, n)
	if left > 0:
		put_out(id, left, World.cell_to_world(from), box)


## Крошка блока там, где котик его поставил или выкопал, — всем, кто рядом.
func _chip(c: Vector2i, tile: int) -> void:
	if not is_inside_tree():
		return
	var at: Vector2 = World.cell_to_world(c)
	NetPlayers.play_fx(NetCodec.Fx.CHIP_TILE, at, tile)
	if Net.is_host():
		NetPlayers.send_fx(NetCodec.Fx.CHIP_TILE, at, tile)


# ------------------------------------------------------------------ ОБРАЗЕЦ ГРУЗА
## Годится ли вещь в образец: настоящая, не снятая и не прокатная — как образец ящика заказа.
static func can_want(id: int) -> bool:
	return OrderBox.can_order(id)


## Показать котику образец: «возьми» берёт только такие вещи. IDs.I.NONE — образца нет:
## берёт то, что лежит первым. Это правка программы: она останавливается, котик остаётся,
## где стоит. false — такой образец не годится или он уже показан.
func set_want(id: int) -> bool:
	if id == want_id or (id != IDs.I.NONE and not can_want(id)):
		return false
	want_id = id
	_edited()
	return true


## Что берёт «возьми» — словами на языке игрока («уголь»; "" — образец не показан).
func want_text() -> String:
	return Tr.lower(Tr.s(DB.item_name(want_id))) if want_id != IDs.I.NONE else ""


## Что котик несёт — словами («уголь × 4»; "" — лапы пусты).
func hold_text() -> String:
	if hold_n <= 0 or hold_id == IDs.I.NONE:
		return ""
	return "%s × %d" % [Tr.lower(Tr.s(DB.item_name(hold_id))), hold_n]


func _on_destroyed() -> void:
	_unload()
	super()


func _tick_sound(c: int) -> void:
	if not is_inside_tree():
		return
	var at: Vector2 = global_position + Vector2(where()) * float(World.TILE)
	match c:
		Cmd.STEP:
			Sfx.play_at("place", at, -20.0, 1.7)
		Cmd.TURN:
			Sfx.play_at("place", at, -20.0, 1.3)
		Cmd.UP:
			Sfx.play_at("place", at, -18.0, 2.1)
		Cmd.DOWN:
			Sfx.play_at("place", at, -18.0, 1.0)
		Cmd.TAKE:
			Sfx.play_at("pickup", at, -16.0, 1.2)
		Cmd.PUT:
			Sfx.play_at("pickup", at, -16.0, 0.85)
		Cmd.PAINT:
			Sfx.play_at("place", at, -18.0, 2.6)
		Cmd.PLACE:
			Sfx.play_at("place", at, -12.0, 1.1)
		Cmd.DIG, Cmd.DELVE:
			Sfx.play_at("break", at, -12.0, 1.1)


func _fail_sound() -> void:
	if not is_inside_tree():
		return
	Sfx.play_at("power", global_position + Vector2(where()) * float(World.TILE), -12.0, 0.6)


# ------------------------------------------------------------------ ЛУЧ
func beam_reset_inputs() -> void:
	_beam = _beam_now
	_beam_now = false
	_rebuilt = true


## Луч гаснет в корпусе: пульт его только замечает.
func beam_pass(_in_dir: int, color: int) -> Array:
	if (color & 7) != 0:
		_beam_now = true
	return []


## Такт логики: луч зажёгся — «пуск». Пускает хост; клиент увидит это по хвосту net_state.
## Пока котик идёт по ленте, новый луч он не слышит: мигалка, которая чаще его круга, ленту не
## сбивает. Стоит в отказе — луч пускает его снова и первую команду он пробует сразу: «сундук
## пуст» не мигает, а как только в сундуке что-то появится, котик пойдёт.
func logic_step(_tick: int) -> void:
	if not _primed:
		if _rebuilt:
			_primed = true
			_beam_prev = _beam
		return
	if _beam and not _beam_prev and Net.is_authority() and state != St.RUN:
		var retry: bool = state == St.FAIL
		if run(true):
			beam_runs = (beam_runs + 1) & 0xFF
			if retry:
				_left = 0.0
				_advance()
	_beam_prev = _beam


## Горит ли в пульте луч (по прошлому перестроению).
func beam_lit() -> bool:
	return _beam


## ПКМ: котик встаёт с другой стороны пульта — и сразу на место.
func _on_turned() -> void:
	super()
	go_home()


func interact(_p) -> void:
	pass


# ------------------------------------------------------------------ ОКНО И СЕТЬ
## Команда окна у хоста (своё окно и InvOp.NEURON героя клиента). Ответ — строка для окна.
func net_cmd(p, act: int, arg: int) -> String:
	match act:
		ACT_INSERT:
			return add_cmd((arg >> 4) & 15, arg & 15)
		ACT_INSERT_X:
			return add_cmd((arg >> 4) & 15, Cmd.DIG + 1 + (arg & 15))
		ACT_NUM:
			set_num((arg >> 4) & 15, arg & 15)
		ACT_ERASE:
			erase_cmd(arg & 15)
		ACT_CLEAR:
			clear_tape()
		ACT_RUN:
			if tape_len() == 0:
				return SAY_EMPTY
			if not run():
				# Пуск не удался только у ленты, в которой блоки не сходятся (run): ответ — ключ.
				return String(RUN_NO.get(why, SAY_FIX))
			# Пустил гость сетевого мира из своего окна — задачки за этот пуск его, а не хозяина.
			_run_peer = _guest_peer(p)
		ACT_STOP:
			stop()
		ACT_HOME:
			go_home()
		ACT_SLOW:
			slow = arg != 0
			queue_redraw()
		ACT_WANT:
			return _cmd_want(p, arg)
	return ""


## Пир героя p, если он гость сетевого мира: 0 — свой герой хозяина (или никто), −1 — чужой
## герой, у которого пира нет.
func _guest_peer(p) -> int:
	if p == null or not is_instance_valid(p) or p == Game.player:
		return 0
	var peer = p.get("peer_id")
	return int(peer) if (peer is int and int(peer) > 1) else -1


## Команда окна «образец груза»: вещь из ячейки arg рюкзака героя (WANT_ANY — образца нет).
## Вещь остаётся у героя: котик её только запоминает. Ответ — строка для окна.
func _cmd_want(p, arg: int) -> String:
	if arg == WANT_ANY:
		set_want(IDs.I.NONE)
		return SAY_WANT_ANY
	var id: int = IDs.I.NONE
	if p != null and is_instance_valid(p) and p.get("inv") != null and arg >= 0 and arg < p.inv.slots.size():
		var st: ItemStack = p.inv.slots[arg]
		if st != null and not st.is_empty():
			id = int(st.id)
	if id == IDs.I.NONE:
		return SAY_WANT_EMPTY
	if not can_want(id):
		return SAY_WANT_BAD
	set_want(id)
	# Строка с подстановкой — Tr.pack: и своему герою, и герою клиента её переводит окно.
	return Tr.pack(SAY_WANT, [Tr.word(DB.item_name(want_id), true)])


## Команда из окна: хост и одиночная — сразу, клиент — хосту (InvOp.NEURON). cb(текст).
func command(p, act: int, arg: int, cb: Callable = Callable()) -> void:
	if Net.is_authority():
		var said: String = net_cmd(p, act, arg)
		if cb.is_valid():
			cb.call(said)
		return
	InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(cell), "act": act, "arg": arg},
			func(_ok: bool, reason: String) -> void:
				if cb.is_valid():
					cb.call(reason))


## Аргумент ACT_INSERT: место на ленте и команда; ACT_NUM: клетка и число.
static func insert_arg(at: int, c: int) -> int:
	return ((at & 15) << 4) | (c & 15)


## Команда окна «поставь c перед клеткой at»: [действие, аргумент] для command(). Номер
## команды второго ряда в четыре бита аргумента не входит — у неё своё действие ACT_INSERT_X.
static func insert_op(at: int, c: int) -> Array:
	if c > Cmd.DIG:
		return [ACT_INSERT_X, ((at & 15) << 4) | ((c - Cmd.DIG - 1) & 15)]
	return [ACT_INSERT, insert_arg(at, c)]


## Команды окна, которые собирают на пульте ленту cells (байты клеток; блоки в ней сходятся —
## такова лента перфокарты): стереть и поставить клетку за клеткой. «Конец» отдельно не
## ставится: он встаёт вместе со своим заголовком и к своей очереди уже стоит на месте.
## Ответ — [[действие, аргумент], …] для command().
static func load_ops(cells: Array) -> Array:
	var ops: Array = [[ACT_CLEAR, 0]]
	for i in cells.size():
		var b: int = int(cells[i])
		var c: int = cmd_of(b)
		if c == Cmd.END:
			continue
		ops.append(insert_op(i, c))
		if c == Cmd.REPEAT and (b >> 4) != REP_MIN:
			ops.append([ACT_NUM, insert_arg(i, b >> 4)])
	return ops


## Какими словами котик встал: «не могу» — команду не выполнить, «не понимаю» — блоки ленты
## не сходятся.
const REFUSAL: String = "не могу"   # i18n: таблица
const REFUSAL_SYNTAX: String = "не понимаю"   # i18n: таблица
func refusal_word() -> String:
	return Tr.s(REFUSAL_SYNTAX) if is_syntax(why) else Tr.s(REFUSAL)


## Что с программой — одной строкой (окно и плашка).
func status_text() -> String:
	var n: int = tape_len()
	match state:
		St.RUN:
			return Tr.f("идёт: команда {i} из {n}", {"i": mini(cur + 1, n) if cur >= 0 else 1, "n": n})
		St.DONE:
			return Tr.s("готово: лента пройдена до конца")
		St.FAIL:
			return Tr.f("{word}: {why} (команда {i} — «{cmd}»)", {"word": refusal_word(), "why": why_word(why),
					"i": cur + 1, "cmd": cmd_word(cmd_at(cur))})
	if n == 0:
		return Tr.s("лента пуста")
	return Tr.s("команд на ленте — %d") % n


func logic_hint() -> String:
	match state:
		St.RUN:
			return Tr.s("Пульт: %s · [E] — лента") % status_text()
		St.FAIL:
			# Ленту котик не понял: какой блок не сходится, говорят его облачко и окно.
			if is_syntax(why):
				return Tr.s("Пульт: не понимаю ленту · [E] — поправить")
			return Tr.s("Пульт: не могу — %s · [E] — лента") % why_word(why)
		St.DONE:
			return Tr.s("Пульт: готово · [E] — лента")
	if tape_len() == 0:
		return Tr.s("Пульт: лента пуста · [E] — собрать")
	return Tr.s("Пульт: %s · [E] — лента и пуск") % status_text()


# ------------------------------------------------------------------ ВИД
func has_time_animation() -> bool:
	return true   # котик моргает, а без ленты спит


## Где ноги котика сейчас (px от середины пульта): середина нижней кромки его клетки.
func _cat_stand() -> Vector2:
	var w: Vector2i = where()
	return Vector2(float(w.x * World.TILE), float(w.y * World.TILE) + 8.0)


## То же с ездой между клетками. На ступеньку котик сначала поднимается, потом едет вперёд;
## с уступа — сначала вперёд, потом вниз: наискосок он шёл бы сквозь угол блока. Дальний путь (_slide_soft) —
## быстро вначале и мягко в конце. Раньше доля пути шла от единицы к нулю: котик перескакивал к пульту, ехал
## оттуда назад и перескакивал ещё раз.
func _cat_px() -> Vector2:
	var to: Vector2 = _cat_stand()
	if _slide >= 1.0:
		return to
	var d: Vector2 = to - _from
	var lead: float = 1.0 - (1.0 - _slide) * (1.0 - _slide)
	if absf(d.x) > 0.5 and absf(d.x) <= float(World.TILE) + 0.5 and absf(d.y) > 0.5:
		var lag: float = _slide * _slide
		var up: bool = d.y < 0.0
		return Vector2(_from.x + d.x * (lag if up else lead), _from.y + d.y * (lead if up else lag)).round()
	return _from.lerp(to, lead if _slide_soft() else _slide).round()


## Шаг на клетку — ровно, возврат к пульту и падение — с мягкой посадкой.
func _slide_soft() -> bool:
	return _from.distance_to(_cat_stand()) > float(World.TILE) * 1.5


func _draw() -> void:
	if has_meta("icon"):
		_draw_icon()
		return
	_draw_paint()
	_draw_post()
	_draw_tape()
	_draw_want()
	_draw_cat(_cat_px(), facing(), state == St.RUN, _eyes())
	_draw_hold(_cat_px())
	_draw_mark(_cat_px(), facing())
	if state == St.FAIL and PixelCanvas.can_draw():
		Workers.draw_note(self, refusal_at(), refusal_text())


## Цвет краски этого пульта: свой у каждого, по клетке, — два пульта рядом красят разным.
func paint_color() -> Color:
	return PAINT_COLORS[posmod(cell.x * 7 + cell.y * 13, PAINT_COLORS.size())]


## Краска на полу: полоска по верху блока, на котором котик стоял, когда красил. Пол из-под
## краски убрали — её не видно.
func _draw_paint() -> void:
	if paint.is_empty():
		return
	var col: Color = paint_color()
	var t: float = float(World.TILE)
	for off in paint:
		if not World.is_solid_cell(cell + off + Vector2i(0, 1)):
			continue
		var at: Vector2 = Vector2(float(off.x) * t - t * 0.5, float(off.y) * t + t * 0.5)
		draw_rect(Rect2(at, Vector2(t, PAINT_PX)), col)
		draw_rect(Rect2(at, Vector2(t, 1.0)), col.lightened(0.4))


## Что котик говорит, когда встал: «Не могу: стена», «Не понимаю: нет «конец»».
func refusal_text() -> String:
	var word: String = refusal_word()
	return "%s: %s" % [Tr.cap(word), why_word(why)]


## Где встаёт его облачко (px от середины пульта; середина нижней кромки букв): над головой
## котика, а у самого пульта, где оно легло бы на ленту, — над лентой.
func refusal_at() -> Vector2:
	var at: Vector2 = _cat_px() + Vector2(0.0, -16.0 - (HOLD_PX + 1.0 if hold_n > 0 else 0.0))
	var strip: Rect2 = tape_rect()
	if strip.size.x <= 0.0:
		return at
	var box: Rect2 = Workers.label_box(at, refusal_text(), "")
	if box.intersects(strip.grow(1.0)):
		at.y -= box.end.y - strip.position.y + 1.0
	return at


## На сколько px лента, табличка образца и облачко отказа выше клетки пульта: клавиша «E»
## рисуется над ними (HUD), а не поверх — ленту видно и тогда, когда герой стоит у пульта.
func mark_lift() -> float:
	var top: float = -8.0
	for r in [tape_rect(), want_rect()]:
		if (r as Rect2).size.x > 0.0:
			top = minf(top, (r as Rect2).position.y)
	if state == St.FAIL:
		# Облачко котика, который стоит у пульта, висит над лентой: клавиша — ещё выше.
		var cloud: Rect2 = Workers.label_box(refusal_at(), refusal_text(), "")
		if cloud.position.x < 8.0 and cloud.end.x > -8.0:
			top = minf(top, cloud.position.y)
	return maxf(0.0, -8.0 - top + 1.0) if top < -8.0 else 0.0


## Место ленты над пультом (px от его середины); пустая лента — пустая рамка.
func tape_rect() -> Rect2:
	var n: int = tape_len()
	if n == 0:
		return Rect2()
	var s: float = TAPE_CELL * _tape_scale()
	var rows: int = (n + TAPE_ROW - 1) / TAPE_ROW
	var w: float = float(mini(n, TAPE_ROW)) * s
	return Rect2(-w * 0.5, -12.0 - float(rows) * s, w, float(rows) * s)


## На телефоне значки ленты вдвое крупнее.
func _tape_scale() -> float:
	return 2.0 if UI.touch_on else 1.0


## Табличка с образцом груза (px от середины пульта): слева от ленты, вровень с её верхним
## рядом; ленты нет — над пультом. Образец не показан — пустая рамка.
func want_rect() -> Rect2:
	if want_id == IDs.I.NONE:
		return Rect2()
	var side: float = WANT_PX * _tape_scale()
	var strip: Rect2 = tape_rect()
	if strip.size.x <= 0.0:
		return Rect2(-side * 0.5, -12.0 - side, side, side)
	return Rect2(strip.position.x - side - 1.0, strip.position.y, side, side)


## Образец груза — табличкой у ленты, как у тележки над столбиком: издали видно, что берёт
## этот котик.
func _draw_want() -> void:
	var r: Rect2 = want_rect()
	if r.size.x <= 0.0:
		return
	var k: float = _tape_scale()
	# Светлая бумажка в тёмной рамке: на ней видны и уголь, и стекло.
	draw_rect(r, C_PLATE)
	draw_rect(r.grow(-k * 0.5), C_PAPER)
	var tex: Texture2D = DB.item_texture(want_id) if PixelCanvas.can_draw() else null
	if tex != null:
		draw_texture_rect(tex, r.grow(-k), false)
	else:
		draw_rect(r.grow(-2.0 * k), DB.item_color(want_id))


## Столбик пульта: экран с огоньком состояния, щель ленты и ключик на боку.
func _draw_post() -> void:
	_draw_body(Rect2(-5.0, -8.0, 10.0, 16.0), true, false)
	draw_rect(Rect2(-3.0, -6.0, 6.0, 5.0), C_SCREEN)
	var lamp: Color = C_FRAME
	match state:
		St.RUN:
			lamp = C_BIO
		St.DONE:
			lamp = C_HAZARD
		St.FAIL:
			lamp = C_LAMP_OFF
	draw_rect(Rect2(-1.0, -5.0, 2.0, 3.0), lamp)
	draw_rect(Rect2(-3.0, 1.0, 6.0, 2.0), C_FRAME)
	draw_rect(Rect2(-2.0, 2.0, 4.0, 1.0), C_INK)
	draw_rect(Rect2(-3.0, 5.0, 6.0, 1.0), C_METAL_D)
	# Ключик — с той стороны, где котика нет.
	var kx: float = -7.0 if home_face() > 0 else 5.0
	if state == St.RUN and fmod(_t, 0.4) < 0.2:
		draw_rect(Rect2(kx, -1.0, 2.0, 2.0), C_HAZARD)
	else:
		draw_rect(Rect2(kx, -2.0, 2.0, 4.0), C_HAZARD)


## Лента над пультом: значки в ряд (длинная — в два ряда), выполняемая клетка — в рамке,
## клетка отказа — красная. Блок виден цветом: его заголовок, «иначе» и «конец» залиты, а
## команды блока подчёркнуты полоской — у вложенного блока она по верху клетки. На клетке
## «повтори» — число кругов. На телефоне значки вдвое крупнее.
func _draw_tape() -> void:
	var n: int = tape_len()
	if n == 0:
		return
	var k: float = _tape_scale()
	var s: float = TAPE_CELL * k
	var rows: int = (n + TAPE_ROW - 1) / TAPE_ROW
	var p: Dictionary = parse(tape)
	for i in n:
		var row: int = i / TAPE_ROW
		var in_row: int = mini(TAPE_ROW, n - row * TAPE_ROW)
		var x: float = -float(in_row) * s * 0.5 + float(i % TAPE_ROW) * s
		var y: float = -8.0 - 4.0 - float(rows - row) * s
		var r: Rect2 = Rect2(x, y, s, s)
		var failed: bool = state == St.FAIL and i == cur
		draw_rect(r, C_FAIL if failed else cell_fill(tape, p, i, C_SCREEN))
		var bands: Array = cell_bands(tape, p, i)
		if (bands[0] as Color).a > 0.0:
			draw_rect(Rect2(x, y + s - k, s, k), bands[0])
		if (bands[1] as Color).a > 0.0:
			draw_rect(Rect2(x, y, s, k), bands[1])
		var ink: Color = Color.WHITE if failed else C_INK
		if cmd_at(i) == Cmd.REPEAT:
			draw_times(self, reps_shown(i), r.position + Vector2(0.0, k), k, ink)
		else:
			draw_glyph(self, cmd_at(i), r.position + Vector2(k, k), k, ink)
		if state == St.RUN and i == cur:
			draw_rect(r, C_HAZARD, false, k)


## Чем залита клетка i ленты bytes (p — её разбор, parse): заголовок блока, «иначе» и
## «конец» — цветом своего блока, «иначе» и «конец» без блока — C_STRAY, команда — base.
static func cell_fill(bytes: PackedByteArray, p: Dictionary, i: int, base: Color) -> Color:
	if not is_block(cmd_of(int(bytes[i]))):
		return base
	var h: int = int(p["head"][i])
	return BLOCK_FILL[cmd_of(int(bytes[h]))] if h >= 0 else C_STRAY


## Полоски клетки i: цвета блоков, которые её обнимают, — [внешний, вложенный]; прозрачный —
## такого блока нет. Заголовок, «иначе» и «конец» свой блок полоской не показывают: они
## залиты его цветом целиком.
static func cell_bands(bytes: PackedByteArray, p: Dictionary, i: int) -> Array:
	var out: Array = [Color(0, 0, 0, 0), Color(0, 0, 0, 0)]
	var h: int = int(p["head"][i])
	if h >= 0 and is_block(cmd_of(int(bytes[i]))):
		h = int(p["parent"][h])
	while h >= 0:
		var level: int = int(p["depth"][h]) - 1
		if level >= 0 and level < out.size():
			out[level] = BLOCK_BAND[cmd_of(int(bytes[h]))]
		h = int(p["parent"][h])
	return out


## Значок команды c: левый верхний угол at, пиксель значка — квадрат со стороной px.
static func draw_glyph(canvas: CanvasItem, c: int, at: Vector2, px: float, col: Color) -> void:
	if c <= 0 or c >= GLYPHS.size():
		return
	var rows: Array = GLYPHS[c]
	for y in 5:
		for x in 5:
			if (int(rows[y]) >> (4 - x)) & 1:
				canvas.draw_rect(Rect2(at.x + float(x) * px, at.y + float(y) * px, px, px), col)


## «×n» 7×5 — столько кругов у блока «повтори»: крестик 3×3, зазор в пиксель и цифра 3×5.
## Левый верхний угол at, пиксель — квадрат со стороной px.
static func draw_times(canvas: CanvasItem, n: int, at: Vector2, px: float, col: Color) -> void:
	for y in 3:
		for x in 3:
			if (int(TIMES[y]) >> (2 - x)) & 1:
				canvas.draw_rect(Rect2(at.x + float(x) * px, at.y + float(y + 1) * px, px, px), col)
	draw_digit(canvas, n, at + Vector2(4.0 * px, 0.0), px, col)


## Цифра d (0…9) 3×5: левый верхний угол at, пиксель — квадрат со стороной px.
static func draw_digit(canvas: CanvasItem, d: int, at: Vector2, px: float, col: Color) -> void:
	var rows: Array = DIGITS[clampi(d, 0, DIGITS.size() - 1)]
	for y in 5:
		for x in 3:
			if (int(rows[y]) >> (2 - x)) & 1:
				canvas.draw_rect(Rect2(at.x + float(x) * px, at.y + float(y) * px, px, px), col)


## Какими глазами смотрит котик.
func _eyes() -> Eyes:
	if state == St.FAIL:
		return Eyes.STUCK
	if state == St.DONE and _stood < GLAD_TIME:
		return Eyes.GLAD
	if tape_len() == 0:
		return Eyes.SHUT
	if state == St.RUN and cmd_at(cur) == Cmd.WAIT:
		return Eyes.LEFT if fmod(_t, 1.2) < 0.6 else Eyes.RIGHT
	return Eyes.SHUT if fmod(_t + 0.4, 3.1) < 0.1 else Eyes.OPEN


## Значок над головой, а с грузом — над грузом: дошёл до конца — звёздочка, без ленты спит — «z».
func _draw_mark(feet: Vector2, to: int) -> void:
	var low: float = feet.y - float(CAT.size()) - (HOLD_PX + 1.0 if hold_n > 0 else 0.0)
	if state == St.DONE and _stood < STAR_TIME:
		var k: float = _stood / STAR_TIME
		CatReactions.draw_sign(self, CatReactions.STAR, Vector2(feet.x, low - 5.0 - 4.0 * k), CatReactions.GOLD, (1.0 - k) * 4.0)
	elif state == St.IDLE and tape_len() == 0:
		var k: float = fmod(_t * 0.4, 1.0)
		CatReactions.draw_sign(self, ZED, Vector2(feet.x + float(to) * (4.0 + 3.0 * k), low - 2.0 - 8.0 * k), C_SNORE,
				minf(k * 6.0, (1.0 - k) * 3.0))


## Заводной котик: feet — середина нижней кромки, to — куда смотрит, wound — заведён (ключик
## крутится, котик покачивается), eyes — какими глазами.
func _draw_cat(feet: Vector2, to: int, wound: bool, eyes: Eyes = Eyes.OPEN) -> void:
	var bob: float = 1.0 if wound and fmod(_t, 0.25) < 0.125 else 0.0
	var turn: bool = wound and fmod(_t, 0.4) < 0.2
	var w: int = CAT[0].length()
	var top: Vector2 = Vector2(feet.x - float(w) * 0.5, feet.y - float(CAT.size()) - bob)
	for y in CAT.size():
		var line: String = CAT_KEY_TURN[y - 4] if turn and y >= 4 and y <= 6 else CAT[y]
		for x in w:
			var col: Color = _cat_color(line[x])
			if col.a <= 0.0:
				continue
			var px: float = float(x) if to > 0 else float(w - 1 - x)
			draw_rect(Rect2(top.x + px, top.y + float(y), 1.0, 1.0), col)
	for dot: Array in EYES[eyes]:
		var px: float = float(dot[0]) if to > 0 else float(w - 1 - int(dot[0]))
		draw_rect(Rect2(top.x + px, top.y + float(dot[1]), 1.0, 1.0), C_SCREEN)


## Груз в лапах: вещь над спиной котика (feet — середина нижней кромки его клетки).
func _draw_hold(feet: Vector2) -> void:
	if hold_n <= 0 or hold_id == IDs.I.NONE:
		return
	var at: Vector2 = Vector2(feet.x - HOLD_PX * 0.5, feet.y - float(CAT.size()) - HOLD_PX - 1.0)
	var tex: Texture2D = DB.item_texture(hold_id) if PixelCanvas.can_draw() else null
	if tex != null:
		draw_texture_rect(tex, Rect2(at, Vector2(HOLD_PX, HOLD_PX)), false)
	else:
		draw_rect(Rect2(at + Vector2(1.0, 2.0), Vector2(HOLD_PX - 2.0, HOLD_PX - 3.0)), DB.item_color(hold_id))


static func _cat_color(ch: String) -> Color:
	match ch:
		"o":
			return C_FRAME
		"b":
			return C_METAL
		"h":
			return C_METAL_HI
		"d":
			return C_METAL_D
		"w":
			return C_SCREEN
		"n":
			return C_NOSE
		"k":
			return C_HAZARD
	return Color(0, 0, 0, 0)


## Значок предмета: столбик пульта и котик рядом, оба в одной клетке.
func _draw_icon() -> void:
	_draw_body(Rect2(-8.0, -8.0, 6.0, 16.0), true, false)
	draw_rect(Rect2(-7.0, -6.0, 4.0, 4.0), C_SCREEN)
	draw_rect(Rect2(-6.0, -5.0, 2.0, 2.0), C_BIO)
	draw_rect(Rect2(-7.0, 1.0, 4.0, 1.0), C_INK)
	_draw_cat(Vector2(3.0, 8.0), 1, false)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ
func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["tape"] = Array(tape.slice(0, tape_len()))
	d["run"] = state
	d["why"] = why
	d["pc"] = pc
	d["cur"] = cur
	d["at_home"] = at_home
	d["cat"] = cat
	d["face"] = face
	d["slow"] = slow
	d["steps"] = steps
	d["left"] = _left
	# Образец пишется всегда (0 — не показан): по нему сосед мира видит, что его штуку
	# перенастроили (World.pack_machine_same).
	d["want"] = want_id
	# Счётчики повторов: только пока программа идёт или стоит в отказе посреди блока.
	if state == St.RUN or state == St.FAIL:
		var reps: Array = Array(_reps.slice(0, tape_len()))
		if reps.any(func(v) -> bool: return int(v) > 0):
			d["reps"] = reps
	if hold_n > 0:
		d["hold"] = [hold_id, hold_n]
		d["hold_from"] = hold_from
	# Краска — числами подряд: dx, dy первой клетки, второй…
	if not paint.is_empty():
		var cells: Array = []
		for off in paint:
			cells.append(off.x)
			cells.append(off.y)
		d["paint"] = cells
	return d


## Файл без этих ключей — пульт с пустой лентой, котик на месте.
func load_state(d: Dictionary) -> void:
	super(d)
	tape.fill(0)
	var saved = d.get("tape", [])
	if saved is Array:
		var n: int = 0
		for c in saved:
			var b: int = cell_byte(int(c))
			if n < tape.size() and b != 0:
				tape[n] = b
				n += 1
	var n_cmds: int = tape_len()
	_reps.fill(0)
	var reps = d.get("reps", [])
	if reps is Array:
		for i in mini(reps.size(), n_cmds):
			if cmd_at(i) == Cmd.REPEAT:
				_reps[i] = clampi(int(reps[i]), 0, REP_MAX)
	state = clampi(int(d.get("run", St.IDLE)), St.IDLE, St.FAIL)
	why = clampi(int(d.get("why", Why.NONE)), Why.NONE, WHY_TEXT.size() - 1)
	pc = clampi(int(d.get("pc", 0)), 0, n_cmds)
	cur = clampi(int(d.get("cur", -1)), -1, n_cmds - 1)
	at_home = bool(d.get("at_home", true))
	var c = d.get("cat", Vector2i.ZERO)
	cat = c if c is Vector2i else Vector2i.ZERO
	face = -1 if int(d.get("face", 1)) < 0 else 1
	slow = bool(d.get("slow", false))
	steps = int(d.get("steps", 0)) & 0xFF
	_left = clampf(float(d.get("left", 0.0)), 0.0, Balance.CLOCKWORK_TICK_SLOW)
	# Груз в лапах: [вещь, сколько]. Чужая вещь или кривая запись — лапы пусты.
	hold_id = IDs.I.NONE
	hold_n = 0
	hold_from = Vector2i(-1, -1)
	var held = d.get("hold", [])
	if held is Array and held.size() == 2 and DB.item_defs.has(int(held[0])) and int(held[1]) > 0:
		hold_id = int(held[0])
		hold_n = mini(int(held[1]), Balance.CLOCKWORK_CARRY)
		var from = d.get("hold_from", Vector2i(-1, -1))
		hold_from = from if from is Vector2i else Vector2i(-1, -1)
	# Образец груза: чужая или снятая вещь — образца нет.
	var wanted: int = int(d.get("want", IDs.I.NONE))
	want_id = wanted if can_want(wanted) else IDs.I.NONE
	# Краска: пары чисел в пределах поводка; кривая запись — пол чистый.
	paint.clear()
	var painted_cells = d.get("paint", [])
	if painted_cells is Array and painted_cells.size() % 2 == 0:
		for i in range(0, mini(painted_cells.size(), Balance.CLOCKWORK_PAINT * 2), 2):
			var off: Vector2i = Vector2i(int(painted_cells[i]), int(painted_cells[i + 1]))
			if maxi(absi(off.x), absi(off.y)) <= Balance.CLOCKWORK_LEASH and not paint.has(off):
				paint.append(off)
	_slide = 1.0
	# Загруженный пульт в горящем луче сам не стартует: фронт — только после перестроения.
	_primed = false
	_rebuilt = false
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


const NET_TAIL: int = 13

## Хвост: смещение котика dx, dy (+128) · флаги (бит 0 — смотрит влево, биты 1–2 — состояние,
## 6 — медленно, 7 — у пульта) · клетка ленты + 1 · счётчик команд · счётчик пусков · причина
## отказа · вещь в лапах u16 и сколько её · образец груза u16 · счётчики повторов (_loops) ·
## лента (Balance.CLOCKWORK_TAPE байт) · краска: сколько клеток и по два байта на клетку —
## dx, dy (+128).
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var w: Vector2i = where()
	b.append(clampi(w.x, -127, 127) + 128)
	b.append(clampi(w.y, -127, 127) + 128)
	b.append((1 if facing() < 0 else 0) | ((state & 3) << 1) | ((1 if slow else 0) << 6) | ((1 if at_home else 0) << 7))
	b.append((cur + 1) & 0xFF)
	b.append(steps & 0xFF)
	b.append(runs & 0xFF)
	b.append(why & 0xFF)
	var held: int = clampi(hold_id, 0, 0xFFFF) if hold_n > 0 else 0
	b.append(held & 0xFF)
	b.append((held >> 8) & 0xFF)
	b.append(clampi(hold_n, 0, 0xFF))
	var wanted: int = clampi(want_id, 0, 0xFFFF)
	b.append(wanted & 0xFF)
	b.append((wanted >> 8) & 0xFF)
	b.append(_loops())
	b.append_array(tape)
	b.append(mini(paint.size(), 0xFF))
	for i in mini(paint.size(), 0xFF):
		b.append(clampi(paint[i].x, -127, 127) + 128)
		b.append(clampi(paint[i].y, -127, 127) + 128)
	return b


## Счётчики блоков «повтори», которые обнимают выполняемую клетку, одним байтом: внешний —
## младшие четыре бита, вложенный — старшие. Клиенту хватает их, чтобы показать число на
## клетке «повтори», пока котик идёт по блоку.
func _loops() -> int:
	var out: int = 0
	var k: int = 0
	if state == St.RUN or state == St.FAIL:
		for h in rep_heads(cur):
			out |= (int(_reps[h]) & 15) << (4 * k)
			k += 1
	return out


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	var n: int = tape.size()
	if o < 0 or b.size() < o + NET_TAIL + n + 1:
		return -1
	var spots: int = int(b[o + NET_TAIL + n])
	var end: int = o + NET_TAIL + n + 1 + spots * 2
	if b.size() < end:
		return -1
	var was: Vector2 = _cat_px()
	var stood: Vector2 = _cat_stand()
	var flags: int = int(b[o + 2])
	at_home = (flags & 0x80) != 0
	cat = Vector2i(int(b[o]) - 128, int(b[o + 1]) - 128)
	face = -1 if (flags & 1) != 0 else 1
	var st: int = (flags >> 1) & 3
	slow = (flags & 0x40) != 0
	cur = int(b[o + 3]) - 1
	var st_steps: int = int(b[o + 4])
	var failed: bool = st == St.FAIL and state != St.FAIL
	var stepped: bool = st_steps != steps and st == St.RUN
	state = st
	steps = st_steps
	runs = int(b[o + 5])
	why = clampi(int(b[o + 6]), Why.NONE, WHY_TEXT.size() - 1)
	var held: int = int(b[o + 7]) | (int(b[o + 8]) << 8)
	hold_n = int(b[o + 9]) if DB.item_defs.has(held) else 0
	hold_id = held if hold_n > 0 else IDs.I.NONE
	var wanted: int = int(b[o + 10]) | (int(b[o + 11]) << 8)
	want_id = wanted if DB.item_defs.has(wanted) else IDs.I.NONE
	for i in n:
		tape[i] = b[o + NET_TAIL + i]
	# Счётчики повторов — тем блокам «повтори», что обнимают выполняемую клетку.
	_reps.fill(0)
	var loops: int = int(b[o + 12])
	var k: int = 0
	for h in rep_heads(cur):
		_reps[h] = (loops >> (4 * k)) & 15
		k += 1
	if _cat_stand() != stood:
		_slide_from(was)
	if failed:
		var sig: Array = [why, cur, cat]
		if sig != _fail_sig:
			_fail_sig = sig
			anim = 1.0
			_fail_sound()
	elif stepped and cur >= 0:
		_fail_sig = []
		_tick_sound(cmd_at(cur))
	paint.clear()
	for i in spots:
		var at: int = o + NET_TAIL + n + 1 + i * 2
		paint.append(Vector2i(int(b[at]) - 128, int(b[at + 1]) - 128))
	queue_redraw()
	return end

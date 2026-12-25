class_name KeeperPost
extends MachineBase
## Пост хранителя мира (docs/adr/0009-living-universe.md, этап К1 «лапы»). Табличка с лапкой
## у сундука хранителя; у неё живёт котик-хранитель — её и рисует сама постройка, как рабочее
## место рисует работника. Моба нет, клиенту — хвост net_state.
##
## Для игроков он не «хранитель», а сосед: такой же котик с ником над головой, который живёт
## в этом мире. Так его и показывает игра — в подсказках, на табличке, в чате (ADR-009 § 5).
##
## Что делает хранитель (считает хост):
##   * раз в SCAN_EVERY секунд сверяет мир с эталоном (KeeperRules): постройки файла мира и
##     области устава, которые он держит;
##   * нашёл поломку — берёт из своего сундука нужные блоки (до carry штук), идёт к ней по
##     дороге (WorkerPath, как работник) и чинит по блоку за 1 / pace секунд всё, до чего
##     достаёт с места (REACH клеток): ставит недостающее, чужое снимает и уносит;
##   * вернулся — складывает находки и лишнее в сундук и идёт дальше;
##   * блоков нет — добывает сам, как игрок: камень и глину копает в своей шахте под постом
##     (порода в ней кончилась — открывает новую рядом), за брёвнами рубит дикое или своё
##     дерево и сажает на его месте своё — по своей нашивке, с табличкой «посадил котик …»
##     (#955); дерево, которое посадил игрок, он не трогает. Из воздуха блоки не берутся: чего
##     так не добыть (резина, стекло), он ждёт — игрок может положить блоки в его сундук;
##   * делать нечего — засевает гелем пустоты своих шахт: только клетки, которые выкопал сам, по
##     Balance.GEL_TRIP за ходку и не чаще раза в Balance.GEL_EVERY секунд; через
##     Balance.GEL_GROW секунд в геле прорастает то, что там было (ADR-009 § 21);
##   * здоровается с героем, которого увидел, и говорит, что делает, — фразами устава:
##     облачком над собой, а изредка и строкой чата, как игрок (CHAT_GAP и соседние числа
##     не дают ему частить);
##   * слышит готовые фразы чата и отвечает на них, как ответил бы игрок: на «Привет!» —
##     приветствием, на «Спасибо!» — «Мяу!» (REPLIES). Свой текст игроков он не читает;
##   * вышивает себе нашивку на грудке — как игрок в ателье (Atelier): ниток у него столько,
##     сколько заработал (PATCH_WORK, PATCH_DAY), шьёт по клетке, готовый рисунок носит
##     PATCH_WEAR смен и берётся за следующий из устава (keeper.patches);
##   * строит своё (голова, этап К3г): всё в порядке и он отдохнул keeper.rest минут — просит у
##     головы (KeeperHead, служба на сервере) новую постройку, получает рисунок, проверяет его
##     и собирает по блоку на своей площадке (keeper.sites) так же, как чинит. Площадки
##     кончились — перестраивает самую старую. Головы нет — живёт, как жил.
##
## Чего не делает: не трогает клетки вне эталона и постройки игроков; не ставит блок в
## клетку, где стоит герой; не дерётся и урона не получает. Постройку нельзя забрать.

enum St { HOME, GO, FIX, BACK, WAIT }
## Зачем он вышел из дома: чинить и строить, копать в своей шахте, рубить дерево или засевать
## гелем пустоты своих шахт.
## TAKE — берёт блоки из ничьего сундука (ферма, ставшая общей по сроку, NetLapse; ADR-018 § 3.5).
enum Job { FIX, DIG, CHOP, SOW, TAKE }

## Хвост net_state после базы: состояние и занятие ходки u8 · цель ходки dx, dy s16 · что несёт (тайл) u8 ·
## случай фразы u8 · номер фразы u8 · счётчик фраз u8 · к кому обращается (слот игрока, NO_SLOT —
## ни к кому) u8 · номер нашивки u8 · сколько её клеток вышито u8 · за сколько построек
## библиотеки он уже взялся u8 · чего он ждёт от игроков: ASKS_MAX раз предмет u16 и сколько u8
## (предмет NONE — пусто). Доля пути — в progress базы.
const NET_TAIL: int = 13 + ASKS_MAX * 3
## Чего он ждёт от игроков — не больше стольких видов предметов (табличка и страница «Мир»).
const ASKS_MAX: int = 3
const NO_SLOT: int = NetCodec.TEAM_NO_SLOT
## Случай «готовая фраза чата» (в say_case и в кадре CHAT.NPC): номер фразы — ChatRules.PHRASES.
const CASE_READY: int = 100
## Где хранитель стоит у поста: ноги, px от середины клетки.
const HOME: Vector2 = Vector2(-11.0, 8.0)
## Сверка мира с эталоном, с.
const SCAN_EVERY: float = 2.0
## С места чинит клетки не дальше стольких клеток от цели ходки.
const REACH: int = 4
## Поломок в одной сверке разбирает не больше стольких (остальные — в следующую).
const SCAN_MAX: int = 96
## Здоровается облачком с героем ближе стольких px от таблички и не чаще раза в столько секунд.
const HELLO_DIST: float = 72.0
const HELLO_EVERY: float = 45.0
## «Видит» героя ближе стольких px от себя (не от таблички): с ним здоровается в чате и при нём
## говорит в чат, чем занят.
const SEE_DIST: float = 240.0
## Чат (docs/chat.md): сказанное облачком изредка идёт и строкой чата, как у игрока. Чтобы он
## не частил: любая его строка — не чаще раза в CHAT_GAP секунд; с одним и тем же игроком
## здоровается в чате раз в CHAT_HELLO_AGAIN; о деле — раз в CHAT_CASE_GAP на случай и только
## когда кого-то видит. Случая нет в таблице («готово») — только облачко.
const CHAT_GAP: float = 45.0
const CHAT_HELLO_AGAIN: float = 600.0
const CHAT_CASE_GAP: Dictionary = {"fix": 240.0, "tidy": 360.0, "wait": 300.0, "patch": 600.0, "new": 60.0, "fuel": 600.0,
		"idea": 60.0, "dig": 300.0, "mine": 60.0, "sow": 600.0, "farm": 300.0}
## Голова (KeeperHead): рисунок, который не подошёл, он просит заново не больше стольких раз
## подряд — потом отдыхает и просит уже новый.
const HEAD_RETRIES: int = 2
## Мяч площадки (structures.ball): выкатывает его, когда герой или мяч не дальше стольких клеток от
## края постройки.
const BALL_NEAR: int = 10
## Помнит стольких, с кем здоровался.
const CHAT_MEMORY: int = 64
## Слышит готовые фразы чата от героев не дальше стольких px и отвечает, как ответил бы игрок:
## что сказали → чем ответить (готовая фраза; "" — приветствием из устава, по имени).
const HEAR_DIST: float = 480.0
# i18n: нет — ключи готовых фраз чата (ChatRules.PHRASES): сверка и номер фразы, показ переводит чат
const REPLIES: Dictionary = {"Привет!": "", "Пока!": "Пока!", "Спасибо!": "Мяу!", "Где ты?": "Я тут!",
		"Давай строить!": "Да", "Молодец!": "Спасибо!", "Мяу!": "Мяу!"}
## Отвечает не сразу — через столько секунд, как тот, кто набирает ответ, — и не чаще раза в REPLY_GAP.
const REPLY_DELAY: float = 1.4
const REPLY_GAP: float = 8.0
## Нашивка: нитка — за столько починенных или убранных блоков и PATCH_DAY ниток за каждую
## прожитую миром смену; первые Atelier.GIFT — в подарок, как игроку.
const PATCH_WORK: int = 4
const PATCH_DAY: int = 2
## Вышивает по клетке раз в столько секунд, пока стоит у таблички.
const PATCH_STITCH: float = 12.0
## Готовый рисунок носит столько смен, потом распарывает и берётся за следующий.
const PATCH_WEAR: int = 2
## Что у него в лапах, когда он несёт машину (плитку, пульт): цвет этого тайла.
const MACHINE_LOOK: int = IDs.T.STEEL
## За блоками к ничьему сундуку (Ф4) он ходит не дальше стольких клеток от поста — по каждой оси.
const FARM_REACH: int = 120
## Ник над головой — на этой высоте над макушкой, облачко — над ником (как у героя в чате).
const NICK_LIFT: float = 9.0
const SAY_LIFT: float = 22.0
## О нехватке блоков напоминает не чаще, с.
const WAIT_SAY_EVERY: float = 30.0
## Блок в шахте он копает столько секунд на единицу твёрдости породы (камень — около трёх).
const DIG_SLOW: float = 2.0
## Свою постройку, которую нечем достроить, он через столько секунд оставляет как есть.
const HEAD_STALL: float = 120.0
## Сколько блоков, которые он добудет сам, голова может взять в рисунок сверх лежащих в сундуке.
const HEAD_GATHER: int = 80
const SAY_TIME: float = 5.0
const SAY_COLS: int = 26
## Клетку, занятую героем, обходит столько раз, потом оставляет до следующей ходки.
const SKIP_TRIES: int = 3
## Сундук закрыт: помнит, чей блок стоит на клетке его постройки, не больше чем для стольких
## клеток; строка «твоё: …» называет столько видов вещей, остальное — «и ещё N».
const PLACED_MAX: int = 512
const MINE_SHOWN: int = 3
## Что игрок положил в сундук, а соседу не пригодится, он через столько секунд выставляет у
## таблички: сундук — для его запаса, а не чужой склад. До этого «Забрать своё» вернёт всё разом.
const JUNK_WAIT: float = 20.0
## Помнит, что было в выкопанных им клетках шахт, не больше чем для стольких клеток — всех клеток
## всех его шахт.
const DUG_MAX: int = KeeperRules.MINES_MAX * KeeperRules.MINE_W * KeeperRules.MINE_DEPTH
## Чего он ждёт от других миров, пересчитывается не чаще, мс.
const WORLD_ORDERS_EVERY: int = 10000
const C_MINE: Color = Color(0.8, 0.92, 1.0)
const C_POST: Color = Color("#8E623E")
const C_POST_D: Color = Color("#5E3F27")
const C_BOARD: Color = Color("#E9D7A8")
const C_PAW: Color = Color("#8E623E")
## Таблички помощников (ADR-009, К6, § 24): ников на табличке — не больше; табличка — дощечка цвета
## поста с тёмными буквами, на стене постройки слева внизу.
const PLAQUE_NAMES: int = 3
const PLAQUE_FONT: int = 8
const C_PLAQUE_TEXT: Color = Color("#3A2616")
## Сколько табличек построек библиотеки помнит запись поста (их не больше, чем построек в файле мира).
const PLAQUES_MAX: int = 12

## Сценарии: режим чата игры для названий его построек в хронике (shown_name); −1 — как в игре.
static var test_chat_mode: int = -1

var state: int = St.HOME
## Цель ходки: смещение от поста, клетки.
var trip_cells: Vector2i = Vector2i.ZERO
## Что несёт в лапах: тайл блока (AIR — ничего).
var carry_tile: int = IDs.T.AIR
## Чего он ждёт от игроков: предметы, которых не хватило в последней сверке и которые ему самому
## не добыть (резина, стекло, машины), — [[предмет, на сколько клеток], …], не больше ASKS_MAX,
## сначала то, чего нужно больше. Считает хост; клиенту — в хвосте net_state: по ним подсказка
## у таблички и страница «Мир» журнала говорят, что принести.
var asks: Array = []
## Сколько клеток починил, сколько чужих блоков убрал и сколько ходок сделал — за всю
## жизнь мира (из этого складывается строка хроники).
var fixed: int = 0
var tidied: int = 0
var trips: int = 0
## Сколько раз подкинул уголь в огоньки своих построек.
var fed: int = 0
## Чем занята ходка (Job) и сколько он за жизнь мира выкопал блоков и срубил деревьев: блоки
## для построек он добывает сам.
var job: int = Job.FIX
var dug: int = 0
var chopped: int = 0
## Сколько блоков он взял из ничьих сундуков (Ф4) — за эту жизнь узла, для проверок.
var taken: int = 0
## До какой по счёту шахты он дошёл: первая — под постом; порода в ней кончилась — открывает
## следующую рядом (KeeperRules.mine_rect, не больше KeeperRules.MINES_MAX).
var mines: int = 1
## Сколько клеток геля он посеял в своих шахтах и сколько из них проросло породой — за жизнь мира.
var sown: int = 0
var grown: int = 0
## Какой по счёту запас файла мира (keeper.kit) уже лежал в его сундуке.
var kit_n: int = 0
## Хост: что из запаса файла не влезло в его сундук (предмет → штук): доложит, когда место будет.
var _kit_left: Dictionary = {}
## Хост: в какую смену он в последний раз выкладывал мяч на площадку постройки (имя → смена).
var _ball_days: Dictionary = {}
## Снимки областей устава: какими хранитель их застал (по порядку keeper.areas).
var area_shots: Array = []
## Снимок площадки порта (port_rect): пусто — ещё не снят или порта нет.
var port_shot: PackedByteArray = PackedByteArray()
## Последняя фраза: случай (номер в WorldPack.KEEPER_CASES), номер фразы, счётчик фраз.
var say_case: int = 0
var say_i: int = 0
var say_n: int = 0
var say_text: String = ""
var say_t: float = 0.0
## К кому он обращается этой фразой: слот игрока (клиенту — в хвосте) и его ник — на место
## «{nick}» во фразе.
var say_to: int = NO_SLOT
var say_nick: String = ""
## Сколько строк он написал в чат (замер сценариев).
var chat_lines: int = 0
## Нашивка на грудке: какой рисунок устава он сейчас вышивает, сколько его клеток вышито и в
## какую смену он закончен (0 — ещё шьёт).
var patch_no: int = 0
var patch_done: int = 0
var patch_day: int = 0
## Библиотека «на вырост» (keeper.library): за сколько её построек он уже взялся, в какую смену
## закончил последнюю (0 — ещё не начинал считать) и строит ли сейчас.
var lib_n: int = 0
var lib_day: int = 0
var lib_busy: bool = false
## Голова (этап К3г, KeeperHead): его собственные постройки на площадках устава. Номер
## площадки → запись {rect: [x, y, ширина, высота], fill — где подсыпать землю, name, rows,
## legend, n — которая по счёту, busy — ещё строит}. Название в игре не показывается.
var works: Dictionary = {}
## Номер последней просьбы к голове; ждёт ли он ответа, для какой площадки и где она встанет.
var head_seq: int = 0
var head_wait: bool = false
var head_site: int = -1
var head_rect: Rect2i = Rect2i()
## Сколько раз подряд рисунок не подошёл и чем: текст уходит в следующую просьбу.
var head_tries: int = 0
var head_error: String = ""
## Сколько своих построек он начал за жизнь мира и их названия — последние, чтобы голова
## не повторялась.
var head_n: int = 0
var head_names: Array = []
## Секунд отдыха после своей последней постройки (свою следующую начнёт через keeper.rest минут).
var head_rest: float = 0.0

var _t: float = 0.0
var _timer: float = 0.0
var _trip: float = 1.0
var _fix_t: float = 0.0
var _scan_t: float = 1.0
var _hello_t: float = 3.0
var _wait_say_t: float = 0.0
## Хост: свои часы (секунды работы) и до какой их отметки молчит в чате — вообще, по случаям
## и с кем уже здоровался (ник → отметка).
var _clock: float = 0.0
var _chat_until: float = 3.0
var _case_until: Dictionary = {}
var _greeted: Dictionary = {}
## Хост: кому и чем он собирается ответить в чате (готовая фраза; "" — приветствие), через
## сколько секунд, и до какой отметки своих часов больше не отвечает.
var _reply_to: Node2D = null
var _reply_text: String = ""
var _reply_t: float = 0.0
var _reply_until: float = 0.0
## Нашивка: до следующего стежка, с; полоски для рисования и для чего они посчитаны.
var _stitch_t: float = PATCH_STITCH
var _patch_runs: Array = []
var _patch_key: int = -1
## Хост: эталон «клетка → тайл» и собран ли он.
var _bp: Dictionary = {}
var _bp_ready: bool = false
## Хост: что в сумке (предмет → штук), находки и клетки этой ходки по порядку.
var _bag: Dictionary = {}
var _finds: Dictionary = {}
var _todo: Array = []
var _skips: Dictionary = {}
## Хост: чего не хватило в последней сверке — предмет → на сколько клеток. За этим он идёт
## сам; что добывает сейчас, сколько нужно и сколько уже добыл; какое дерево рубит.
var _short: Dictionary = {}
var _want_item: int = IDs.I.NONE
var _want_n: int = 0
var _got_n: int = 0
var _tree_i: int = -1
## Хост: в какой из своих шахт он копает в этой ходке.
var _trip_mine: int = 0
## Хост: клетка ничьего сундука, к которому он идёт за блоками (Job.TAKE).
var _farm_box: Vector2i = Vector2i(-1, -1)
## Хост, почта между мирами (Links.card): чего он ждёт от других миров и когда это считано
## (мс, Time.get_ticks_msec): карточка пишется раз в три секунды, а считать заново шахты
## незачем чаще, чем раз в WORLD_ORDERS_EVERY.
var _world_orders: Array = []
var _world_orders_ms: int = -1000000
## Хост, обмен между мирами (#1078): чего у него в избытке (world_gives) и когда это считано.
var _world_gives: Array = []
var _world_gives_ms: int = -1000000
## Хост, гель (ADR-009 § 21): клетки шахт, которые он выкопал сам, и что в них было (клетка →
## тайл) — их пустоту он засевает гелем; где гель уже посеян — когда он прорастёт (клетка →
## отметка своих часов _clock); до следующей ходки с гелем и до следующей проверки всходов, с.
var _dug: Dictionary = {}
var _gel: Dictionary = {}
var _sow_t: float = Balance.GEL_EVERY
var _grow_t: float = 1.0
## Хост: сколько секунд свою постройку нечем достроить.
var _head_stall: float = 0.0
## Хост, помощь игроков: что ему пригодится (предмет → true), сколько нужных блоков игрок
## положил за вычетом взятых назад (ник → штук) и сколько из этого уже записано в хронику.
var _wanted: Dictionary = {}
var _wanted_ready: bool = false
var _gave: Dictionary = {}
var _noted: Dictionary = {}
## Таблички помощников (ADR-009, К6, § 24). Хост: кто помогал блоками, пока он строил (ник → штук,
## за вычетом взятого назад), — их ники встанут на табличку постройки, когда она будет готова.
## Готовые таблички: у построек библиотеки — здесь (имя постройки → ники), у своих — в записи
## площадки (works[i]["helpers"]). Ники клиентам идут записью поста — снимком входа и повтором
## записи, когда табличка встала (NetMachines.resend).
var _build_help: Dictionary = {}
var plaques: Dictionary = {}
## Хост, сундук закрыт (ADR-009, § 21): что в его сундуке не его. uid героя → {предмет → штук}.
##   _back — блоки героя, которые он снял со своих построек: их он бережёт и сам не тратит;
##   _lent — что герой положил в сундук сам: пока сосед не пустил это в дело, можно забрать.
## Оба счёта пишутся в сохранение (owes) и клиентам не идут: «Забрать своё» выполняет хост.
var _back: Dictionary = {}
var _lent: Dictionary = {}
## Хост: кто поставил блок на клетку его постройки (клетка → [uid, тайл]) и чьи блоки он несёт
## домой в этой ходке (uid → {предмет → штук}).
var _placed: Dictionary = {}
var _finds_of: Dictionary = {}
## Хост: через сколько секунд он выставит у таблички положенное игроками, что ему не
## пригодится (JUNK_WAIT с последнего такого вклада; −1 — выставлять нечего).
var _junk_t: float = -1.0
var _say_lines: PackedStringArray = PackedStringArray()
## Дорога ходки (WorkerPath) в px от середины поста и для какой цели она считана.
var _path: PackedVector2Array = PackedVector2Array()
var _path_len: float = 0.0
var _path_for: Vector2i = Vector2i(9999, 9999)
var _face: int = 1


func _init() -> void:
	kind = "KeeperPost"
	z_index = 3
	permanent = true


func has_time_animation() -> bool:
	return true


## Устав хранителя этого мира ({} — мир без устава: пост стоит, котика нет).
func rules() -> Dictionary:
	return WorldPack.keeper()


func keeper_name() -> String:
	return String(rules().get("name", "Котик"))   # i18n: нет — имя соседа: из устава, как ник


## Имя соседа на языке игрока: соседей наших миров зовут по каталогу («Пончик» — «Donut»), имя
## из чужого файла мира остаётся как есть (WorldPack.shown). keeper_name — ключ: им ведут
## хронику, «не слушать» и карточку созвездия.
func keeper_shown() -> String:
	return WorldPack.shown(keeper_name())


## ДНК хранителя (Dna, ADR-019): с нашивки, которую он вышил к этому часу, — её вышитая часть,
## и с его окраса из устава (ген коры). Не вышил ни клетки — ДНК нет (0): его дерево растёт
## обычным.
func own_dna() -> int:
	var drawing: PackedByteArray = patch_drawing()
	if drawing.is_empty() or patch_done <= 0:
		return Dna.NONE
	return Dna.with_coat(Dna.from_patch(KeeperRules.patch_cells(drawing, patch_done)),
			Avatar.resolve(KeeperRules.look(rules()), Profile.Look.COLOR))


## Сундук хранителя: стоит вплотную к посту, справа, — его ставит мир вместе с постом
## (World._place_keeper), и забрать его нельзя. Своим он считает именно его: сундук, который
## игрок поставил у таблички с другой стороны, остаётся сундуком игрока. В мире, где справа
## такого сундука нет (старое сохранение), — ближний, как раньше.
func chest() -> Chest:
	var own = World.machines.get(cell + Vector2i(1, 0))
	if own is Chest and is_instance_valid(own) and bool((own as Chest).permanent):
		return own
	return Workplace.chest_near(cell)


func pickup_denied_for(_hero) -> String:
	if rules().is_empty():
		return "Эту табличку не забрать"   # i18n: таблица
	return Tr.pack("Это табличка: тут живёт %s", [Tr.word(keeper_name())])


## Хранителя и его пост тени и налёты не берут.
func take_damage(_amount: float) -> void:
	pass


# ------------------------------------------------------------------ ХОСТ: ЦИКЛ

func _process(delta: float) -> void:
	super(delta)
	_t += delta
	if say_t > 0.0:
		say_t = maxf(0.0, say_t - delta)
	if not Net.is_authority() or rules().is_empty():
		return
	_clock += delta
	_hello_t -= delta
	_wait_say_t -= delta
	if not head_wait and not head_busy():
		head_rest += delta
	_tick_reply(delta)
	if _junk_t > 0.0:
		_junk_t = maxf(0.0, _junk_t - delta)
	_sow_t = maxf(0.0, _sow_t - delta)
	if not _gel.is_empty():
		_grow_t -= delta
		if _grow_t <= 0.0:
			_grow_t = 1.0
			_grow()
	match state:
		St.HOME, St.WAIT:
			if _junk_t == 0.0:
				_junk_out()
			_greet()
			_tick_patch(delta)
			_scan_t -= delta
			if _scan_t <= 0.0:
				_scan_t = SCAN_EVERY
				_plan()
		St.GO:
			_timer -= delta
			progress = clampf(1.0 - _timer / maxf(0.1, _trip), 0.0, 1.0)
			if _timer <= 0.0:
				progress = 1.0
				state = St.FIX
				_fix_t = _step()
		St.FIX:
			_fix_t -= delta
			if _fix_t <= 0.0:
				_fix_t = _step()
				if not _work_one():
					state = St.BACK
					_timer = _trip
					carry_tile = IDs.T.AIR
		St.BACK:
			_timer -= delta
			progress = clampf(_timer / maxf(0.1, _trip), 0.0, 1.0)
			if _timer <= 0.0:
				_come_home()


## Один шаг ходки на месте: починить, добыть или посеять. false — тут больше делать нечего.
func _work_one() -> bool:
	match job:
		Job.FIX:
			return _fix_one()
		Job.SOW:
			return _sow_one()
	return _gather_one()


## Секунд на один блок.
func _step() -> float:
	return 1.0 / maxf(0.25, float(rules().get("pace", 1.0)))


## Эталон: постройки файла и области устава. Областям без снимка снимок делается сейчас —
## какими хранитель их застал, такими и держит.
func blueprint() -> Dictionary:
	if _bp_ready:
		return _bp
	_bp_ready = true
	_wanted_ready = false
	var k: Dictionary = rules()
	_bp = KeeperRules.structures_blueprint(k, lib_n)
	var areas: Array = k.get("areas", [])
	if area_shots.size() != areas.size():
		area_shots.clear()
	for i in areas.size():
		var r: Array = areas[i]["rect"]
		var rect: Rect2i = Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3])).intersection(Rect2i(0, 0, World.W, World.H))
		if i >= area_shots.size():
			area_shots.append(KeeperRules.area_shot(rect))
		KeeperRules.add_area(_bp, rect, area_shots[i])
	# Порт котолётов (keeper.port): пол под котолётом, место его корпуса и небо над носом —
	# такими, какими хранитель их застал. Засыпанную площадку он расчистит, подкопанную — вернёт.
	if World.port_cell.x >= 0:
		var pr: Rect2i = port_rect()
		if port_shot.size() != pr.get_area():
			port_shot = KeeperRules.area_shot(pr)
		KeeperRules.add_area(_bp, pr, port_shot)
	# Свои постройки (голова): площадка целиком — рисунок и воздух вокруг него.
	for i in works:
		var part: Dictionary = KeeperHead.cells(works[i])
		for c in part:
			_bp[c] = part[c]
	# Свои клетки — пост и сундук — он не «чинит».
	_bp.erase(cell)
	var box: Chest = chest()
	if box != null:
		_bp.erase(box.cell)
	return _bp


## Клетки порта, которые держит хранитель: три колонки под котолётом — от неба над носом
## (Voyage.SKY_NEED) до пола площадки.
static func port_rect() -> Rect2i:
	var c: Vector2i = World.port_cell
	var top: int = maxi(0, c.y - Rocket.H_TILES - Voyage.SKY_NEED + 1)
	return Rect2i(c.x - 1, top, 3, c.y + 2 - top).intersection(Rect2i(0, 0, World.W, World.H))


## Сверка и план ходки: ближняя поломка, которую есть чем чинить, и соседние с ней. Чинить
## нечем — идёт добывать сам (_gather); добыть негде — ждёт, пока блоки принесут.
func _plan() -> void:
	_kit_check()
	_ball_step()
	var faults: Array = KeeperRules.faults(blueprint(), cell, SCAN_MAX)
	_short.clear()
	if faults.is_empty():
		asks = []
		if state == St.WAIT:
			_say("done")
		state = St.HOME
		trip_cells = Vector2i.ZERO
		progress = 0.0
		if not _library_step() and not lib_busy:
			_head_step()
		# Делать нечего — засеять гелем пустоты своих шахт, если пора.
		if not lib_busy and not head_wait:
			_sow()
		return
	var box: Chest = chest()
	var have: Dictionary = own_stock()
	# Запас, который ещё не влез в сундук, — тоже его.
	for item in _kit_left:
		have[item] = int(have.get(item, 0)) + int(_kit_left[item])
	var limit: int = clampi(int(rules().get("carry", 8)), 1, 24)
	var target: Vector2i = Vector2i(-9999, -9999)
	var picked: Array = []
	var take: Dictionary = {}
	# О чём он скажет, уходя: чинит (блок или машина), подкидывает уголь или только убирает.
	var mends: bool = false
	var fuels: bool = false
	# Всё стоит, просят только угля: это не повод бросать стройку.
	var built: bool = faults.size() < SCAN_MAX
	for f in _free_first(faults):
		var c: Vector2i = f["cell"]
		built = built and String(f.get("fix", "")) == "fuel"
		var need: Dictionary = KeeperRules.needs(f)
		var item: int = int(need["item"])
		var short: bool = item != IDs.I.NONE and int(have.get(item, 0)) <= 0
		if short:
			# Этого в сундуке нет: сколько не хватает — по предметам (за ними он пойдёт сам).
			_short[item] = int(_short.get(item, 0)) + 1
			continue
		if picked.size() >= limit:
			continue
		if target.x > -9999 and (absi(c.x - target.x) > REACH or absi(c.y - target.y) > REACH):
			continue
		if item != IDs.I.NONE:
			have[item] = int(have[item]) - 1
			take[item] = int(take.get(item, 0)) + 1
		if String(f.get("fix", "")) == "fuel":
			fuels = true
		elif int(f["want"]) != IDs.T.AIR or f.has("mach"):
			mends = true
		if target.x <= -9999:
			target = c
			carry_tile = MACHINE_LOOK if f.has("mach") else int(f["want"])
		picked.append(c)
	asks = _asks_now()
	if picked.is_empty():
		if built and _library_step():
			return
		# Чинить есть что, а нечем. Что копается или растёт — добывает сам; остального ждёт, а
		# пока ждёт — засевает гелем пустоты своих шахт, если пора.
		if _gather() or _sow():
			return
		state = St.WAIT
		trip_cells = Vector2i.ZERO
		progress = 0.0
		if _wait_say_t <= 0.0:
			_wait_say_t = WAIT_SAY_EVERY
			_say("wait")
		# Пока ждёт — своё не бросает: недостроенное оставит как есть, новое придумает.
		if not lib_busy:
			_head_stalled()
			_head_step()
		return
	_head_stall = 0.0
	for item in take:
		var spare: int = mini(int(_kit_left.get(int(item), 0)), int(take[item]))
		if spare > 0:
			_kit_left[int(item)] = int(_kit_left[int(item)]) - spare
			if int(_kit_left[int(item)]) <= 0:
				_kit_left.erase(int(item))
		if int(take[item]) > spare:
			_take_from(box, int(item), int(take[item]) - spare)
		_bag[int(item)] = int(_bag.get(int(item), 0)) + int(take[item])
	_owes_fit()
	_todo = picked
	_skips.clear()
	job = Job.FIX
	_set_out(target - cell)
	# Строит своё — об этом он уже сказал («придумал»): «чиню» и «убираю чужое» тут не к месту.
	if not head_busy():
		_say("fix" if mends else ("fuel" if fuels else "tidy"))


## Те же поломки, но клетки, где кто-то стоит, — в конце: блок на голову он не ставит, и один
## зритель посреди площадки не должен держать всю стройку.
func _free_first(faults: Array) -> Array:
	var free: Array = []
	var taken: Array = []
	for f in faults:
		var want: int = int(f["want"])
		if want != IDs.T.AIR and DB.tile_solid(want) and _someone_in(f["cell"]):
			taken.append(f)
		else:
			free.append(f)
	free.append_array(taken)
	return free


## Выйти из дома к клетке to (смещение от поста): дорога, время в пути, счёт ходок.
func _set_out(to: Vector2i) -> void:
	trip_cells = to
	_path_for = Vector2i(9999, 9999)
	_trip = maxf(0.5, float(maxi(1, path_cells())) * Balance.WORKER_STEP)
	if path_cells() == 0:
		# Дороги нет: идёт напрямик «дымовым шагом», как работник.
		_trip = maxf(0.5, Vector2(trip_cells).length() * Balance.WORKER_STEP)
	_timer = _trip
	progress = 0.0
	state = St.GO
	trips += 1


## Чего он ждёт от игроков после этой сверки: то, чего не хватило и что ему самому не добыть —
## ни выкопать в шахте, ни срубить.
func _asks_now() -> Array:
	var out: Array = []
	for item in _short:
		if KeeperRules.mine_cell(cell, int(item), blueprint()).x >= 0 or KeeperRules.tree_for(cell, int(item)) >= 0 \
				or free_chest_for(int(item)) != null:
			continue
		out.append([int(item), clampi(int(_short[item]), 1, 255)])
	out.sort_custom(func(a: Array, b: Array) -> bool:
		return int(a[1]) > int(b[1]) if int(a[1]) != int(b[1]) else int(a[0]) < int(b[0]))
	if out.size() > ASKS_MAX:
		out.resize(ASKS_MAX)
	return out


## То же словами: «Резиновый блок ×12, Стекло ×4» ("" — он ничего не ждёт).
func asks_text() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for a in asks:
		parts.append("%s ×%d" % [Tr.s(DB.item_name(int(a[0]))), int(a[1])])
	return ", ".join(parts)


# ------------------------------------------------------------------ ДОБЫЧА: САМ, КАК ИГРОК

## Чинить нечем — добыть самому. Из воздуха блоки не берутся: что лежит в ничьем сундуке
## (ферма, ставшая общей по сроку, — free_chest_for), он берёт оттуда первым; камень, глину и
## прочее, что копается лапами, копает в своей шахте под постом (KeeperRules.mine_cell), за
## брёвнами и шляпками рубит ближнее взрослое дерево — оно вырастет снова (KeeperRules.tree_for).
## Чего так не добыть (резина, стекло, машины) — ждёт, пока принесут. true — пошёл добывать.
func _gather() -> bool:
	# Ничья ферма (ADR-018 § 3.5, Ф4): хозяйство давно стало общим — его сундук не пустует зря.
	for item in _short:
		var free: Chest = free_chest_for(int(item))
		if free != null:
			_farm_box = free.cell
			_gather_start(Job.TAKE, int(item), free.cell - cell, "farm")
			return true
	for item in _short:
		var spot: Vector2i = KeeperRules.mine_cell(cell, int(item), blueprint())
		if spot.x >= 0:
			# В прежних шахтах такой породы больше нет — он открывает следующую, рядом.
			_trip_mine = maxi(0, KeeperRules.mine_of(cell, spot))
			var opened: bool = _trip_mine >= mines
			if opened:
				mines = _trip_mine + 1
				Chronicle.note("mine", "", "", mines)
			_gather_start(Job.DIG, int(item), spot - cell, "mine" if opened else "dig")
			return true
		var tree: int = KeeperRules.tree_for(cell, int(item))
		if tree >= 0:
			_tree_i = tree
			_gather_start(Job.CHOP, int(item),
					World.world_to_cell((World.plants[tree] as Node2D).global_position) + Vector2i(0, -1) - cell)
			return true
	return false


func _gather_start(kind: int, item: int, to: Vector2i, case: String = "dig") -> void:
	job = kind
	_want_item = item
	_want_n = clampi(int(_short.get(item, 1)), 1, clampi(int(rules().get("carry", 8)), 1, 24))
	_got_n = 0
	carry_tile = IDs.T.AIR
	_head_stall = 0.0
	_set_out(to)
	_say(case)


## Ничий сундук с предметом item (null — такого нет): сундук фермы, которая по сроку стала
## общей (NetLapse.is_free), не дальше FARM_REACH клеток от поста, ближний первым. Сундуки
## хозяев, чей срок не вышел, тайники руин и свой сундук сюда не попадают: это не ничья ферма.
func free_chest_for(item: int) -> Chest:
	var best: Chest = null
	var best_d: int = 1 << 30
	for c in NetLapse.cells.keys():
		var m = World.machines.get(c)
		if not (m is Chest) or not NetLapse.is_free(m) or m == chest():
			continue
		var at: Vector2i = (m as Chest).cell
		if absi(at.x - cell.x) > FARM_REACH or absi(at.y - cell.y) > FARM_REACH:
			continue
		if int(stock_of(m as Chest).get(item, 0)) <= 0:
			continue
		var d: int = absi(at.x - cell.x) + absi(at.y - cell.y)
		if d < best_d:
			best_d = d
			best = m as Chest
	return best


## Взять из ничьего сундука на месте ходки столько, сколько не хватает (не больше, чем есть).
## Пока он шёл, сундук могли опустошить или забрать — тогда идёт домой с чем есть.
func _take_one() -> bool:
	var box = World.machines.get(_farm_box)
	if not (box is Chest) or not NetLapse.is_free(box):
		return false
	var n: int = mini(_want_n - _got_n, int(stock_of(box as Chest).get(_want_item, 0)))
	if n <= 0:
		return false
	_take_from(box as Chest, _want_item, n)
	_finds[_want_item] = int(_finds.get(_want_item, 0)) + n
	_got_n += n
	taken += n
	var place: String = DB.item_place(_want_item)
	carry_tile = int(place.substr(5)) if place.begins_with("tile:") else MACHINE_LOOK
	var at: Vector2 = (box as Chest).global_position
	Sfx.play_at("pickup", at, -10.0, 0.9)
	if Net.is_host():
		NetPlayers.send_sound(at, "pickup", -10.0, 0.9)
	return false


## Один шаг добычи на месте: выкопать блок в шахте или срубить дерево. Добытое идёт в сумку и
## дома — в сундук. false — тут больше делать нечего.
func _gather_one() -> bool:
	if job == Job.TAKE:
		return _take_one()
	if job == Job.CHOP:
		# На месте срубленного он сажает своё дерево: по своей нашивке, со своим именем (#955).
		var got: Array = Game.plant_fell(_tree_i, own_dna(), keeper_name())
		for e in got:
			_finds[int(e[0])] = int(_finds.get(int(e[0]), 0)) + int(e[1])
		if not got.is_empty():
			chopped += 1
			carry_tile = IDs.T.LOG
			var tree_at: Vector2 = World.cell_to_world(cell + trip_cells)
			Sfx.play_at("place", tree_at, -8.0, 0.7)
			if Net.is_host():
				NetPlayers.send_sound(tree_at, "place", -8.0, 0.7)
		_tree_i = -1
		return false
	if _got_n >= _want_n:
		return false
	var c: Vector2i = KeeperRules.mine_cell(cell, _want_item, blueprint())
	# Порода в этой шахте кончилась посреди ходки — домой: в соседнюю он пойдёт отдельно.
	if c.x < 0 or KeeperRules.mine_of(cell, c) != _trip_mine:
		return false
	var t: int = World.get_tile_v(c)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	_note_dug(c, t)
	_finds[_want_item] = int(_finds.get(_want_item, 0)) + 1
	_got_n += 1
	dug += 1
	carry_tile = t
	# Копает столько, сколько копал бы игрок: твёрдую породу — дольше.
	_fix_t = maxf(0.4, DB.tile_hard(t) * DIG_SLOW)
	var at: Vector2 = World.cell_to_world(c)
	NetPlayers.play_fx(NetCodec.Fx.CHIP_TILE, at, t)
	Sfx.play_at("place", at, -12.0, 0.8)
	if Net.is_host():
		NetPlayers.send_fx(NetCodec.Fx.CHIP_TILE, at, t)
		NetPlayers.send_sound(at, "place", -12.0, 0.8)
	return _got_n < _want_n


# ------------------------------------------------------------------ ПОЧТА МЕЖДУ МИРАМИ

## Чего он ждёт от других миров (карточка созвездия, Links.card; ADR-009 § 7, этап К5): то, что
## можно прислать почтой (Mail.WORLD_GOODS) и что сам он не добудет — ни в шахте, ни с дерева.
## Сначала — чего он ждёт сейчас (asks), потом — чего в его сундуке меньше стартового запаса
## (keeper.stock). [[предмет, сколько], …], не больше Mail.WORLD_ASKS строк.
func world_orders() -> Array:
	var now: int = Time.get_ticks_msec()
	if now - _world_orders_ms < WORLD_ORDERS_EVERY:
		return _world_orders
	_world_orders_ms = now
	# Сколько не хватает до стартового запаса — того, что сам он не добудет.
	var have: Dictionary = own_stock()
	var deficit: Dictionary = {}
	for e in rules().get("stock", []):
		var item: int = int(e[0])
		var need: int = int(e[1]) - int(have.get(item, 0))
		if need <= 0 or Mail.world_good(item).is_empty():
			continue
		if KeeperRules.mine_cell(cell, item, blueprint()).x >= 0 or KeeperRules.tree_for(cell, item) >= 0:
			continue
		deficit[item] = need
	var out: Array = []
	var seen: Dictionary = {}
	# Чего он ждёт сейчас — первым; сколько — с запасом, если запаса тоже не хватает.
	for a in asks:
		var item2: int = int(a[0])
		if seen.has(item2) or Mail.world_good(item2).is_empty():
			continue
		seen[item2] = true
		out.append([item2, clampi(maxi(int(a[1]), int(deficit.get(item2, 0))), 1, 255)])
	var short: Array = []
	for item3 in deficit:
		if not seen.has(item3):
			short.append([int(item3), clampi(int(deficit[item3]), 1, 255)])
	short.sort_custom(func(a: Array, b: Array) -> bool:
		return int(a[1]) > int(b[1]) if int(a[1]) != int(b[1]) else int(a[0]) < int(b[0]))
	out.append_array(short)
	if out.size() > Mail.WORLD_ASKS:
		out.resize(Mail.WORLD_ASKS)
	_world_orders = out
	return out


## Чего у него в избытке (карточка созвездия, Links.card; ADR-009 § 7, «Обмен излишками»,
## #1078): то, что можно прислать почтой (Mail.WORLD_GOODS), когда в сундуке сверх стартового
## запаса и того, чего он ждёт сейчас, лежит хотя бы партия заказа (WORLD_GOODS — сколько). Этим
## он расплачивается за посылки из других миров (send_back). [[предмет, сколько сверх запаса], …],
## самое обильное первым, не больше Mail.WORLD_GIVES строк.
func world_gives() -> Array:
	var now: int = Time.get_ticks_msec()
	if now - _world_gives_ms < WORLD_ORDERS_EVERY:
		return _world_gives
	_world_gives_ms = now
	var out: Array = []
	for item in Mail.WORLD_GOODS:
		var spare: int = spare_of(int(item))
		if spare >= int(Mail.WORLD_GOODS[item][0]):
			out.append([int(item), clampi(spare, 1, 255)])
	out.sort_custom(func(a: Array, b: Array) -> bool:
		return int(a[1]) > int(b[1]) if int(a[1]) != int(b[1]) else int(a[0]) < int(b[0]))
	if out.size() > Mail.WORLD_GIVES:
		out.resize(Mail.WORLD_GIVES)
	_world_gives = out
	return out


## Сколько предмета item у него сверх запаса: стартового (keeper.stock) и того, что он ждёт сейчас
## (asks). Свой запас он не раздаёт.
func spare_of(item: int) -> int:
	var keep: int = 0
	for e in rules().get("stock", []):
		if int(e[0]) == item:
			keep += int(e[1])
	for a in asks:
		if int(a[0]) == item:
			keep += int(a[1])
	return int(own_stock().get(item, 0)) - keep


## Расплатиться за посылку из мира from_id (Links.deliver_parcels; #1078): там заказ был с
## обменом — back = {uid, item, n, fish}. Излишек ещё есть — n предметов item уходят из сундука
## посылкой игроку uid того мира; нет (излишек забрали, пока посылка летела) — уходят рыбки fish,
## тот мир положит их в почтовый ящик. Заказ оплачен в любом случае. true — что-то ушло.
func send_back(from_id: String, world_name: String, back: Dictionary) -> bool:
	if not Net.is_authority():
		return false
	var uid: int = int(back.get("uid", -1))
	var item: int = int(back.get("item", IDs.I.NONE))
	var n: int = int(back.get("n", 0))
	var fish: int = clampi(int(back.get("fish", 0)), 0, Balance.MAIL_TILL)
	if uid < 0 or from_id == "":
		return false
	var box: Chest = chest()
	if n > 0 and box != null and not Mail.world_good(item).is_empty() and spare_of(item) >= n:
		_take_from(box, item, n)
		InvOps.chest_changed(box)
		_world_gives_ms = -1000000
		if Links.send_back(from_id, uid, [[item, n]], 0):
			print("СОЗВЕЗДИЕ: %s отправил в мир «%s»: %s × %d" % [keeper_name(), world_name, DB.item_name(item), n])
			return true
		_stow(box, item, n)   # папка того мира не приняла — излишек остаётся у него
		InvOps.chest_changed(box)
	return Links.send_back(from_id, uid, [], fish)


## Посылка почтой из мира world_name от игрока nick (Links.deliver_parcels): items — [[предмет,
## сколько], …]. Нужное — в сундук, как подарок: ни за кем не числится, забрать его нельзя; что
## ему не пригодится — к табличке, бери кто хочет. Хроника мира пишет, откуда и от кого.
func receive_parcel(world_name: String, nick: String, items: Array) -> void:
	if not Net.is_authority():
		return
	var box: Chest = chest()
	var need: Dictionary = wanted()
	var total: int = 0
	for e in items:
		var item: int = int(e[0])
		var n: int = int(e[1])
		if n <= 0 or not DB.item_defs.has(item):
			continue
		if need.has(item) and box != null:
			_stow(box, item, n)
		else:
			_lay_out(item, n)
		total += n
	if total <= 0:
		return
	if box != null:
		InvOps.chest_changed(box)
	_owes_fit()
	_world_orders_ms = -1000000
	_scan_t = minf(_scan_t, 0.5)
	Chronicle.note("post", nick, world_name, total)


# ------------------------------------------------------------------ ГЕЛЬ: ШАХТА ЗАРАСТАЕТ

## Клетку шахты c он выкопал, в ней был тайл t: её пустоту он потом засеет гелем, и в геле
## прорастёт то же самое.
func _note_dug(c: Vector2i, t: int) -> void:
	if not _dug.has(c) and _dug.size() >= DUG_MAX:
		_dug.erase(_dug.keys()[0])
	_dug[c] = t


## Засеять гелем пустоты своих шахт (зовёт _plan, когда чинить нечего или нечем): не чаще раза в
## Balance.GEL_EVERY секунд, не больше Balance.GEL_TRIP клеток за ходку и только там, где он
## копал сам. Чужие пустоты — пещеры, ходы и комнаты игроков — он не трогает: засыпал бы чужое.
## true — пошёл сеять.
func _sow() -> bool:
	if _sow_t > 0.0 or _dug.is_empty():
		return false
	var cells: Array = _sow_cells()
	if cells.is_empty():
		return false
	_sow_t = Balance.GEL_EVERY
	job = Job.SOW
	_todo = cells
	_skips.clear()
	_set_out(cells[0] - cell)
	carry_tile = IDs.T.GEL
	_say("sow")
	return true


## Куда сеять в эту ходку: выкопанные им клетки, где пусто, — сначала самая глубокая (шахта
## зарастает снизу, и ход сверху открыт дольше), и рядом с ней, с одного места, ещё до
## Balance.GEL_TRIP штук.
func _sow_cells() -> Array:
	var free: Array = []
	for c in _dug:
		if _sow_ok(c):
			free.append(c)
	if free.is_empty():
		return []
	var post_x: int = cell.x
	free.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y > b.y if a.y != b.y else absi(a.x - post_x) < absi(b.x - post_x))
	var first: Vector2i = free[0]
	var out: Array = [first]
	for c in free:
		if out.size() >= Balance.GEL_TRIP:
			break
		if c != first and absi(c.x - first.x) <= REACH and absi(c.y - first.y) <= REACH:
			out.append(c)
	return out


## Можно ли посеять гель в выкопанную им клетку c: там пусто (не вода, не чей-то блок), нет ни
## машины, ни героя, это не клетка его постройки, и гелю есть к чему прилипнуть — рядом твёрдое.
## Клетка без твёрдого соседа ждёт, пока зарастут соседние.
func _sow_ok(c: Vector2i) -> bool:
	if World.get_tile_v(c) != IDs.T.AIR or _gel.has(c) or World.machines.has(c) or blueprint().has(c):
		return false
	if _someone_in(c):
		return false
	for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if DB.tile_solid(World.get_tile_v(c + d)):
			return true
	return false


## Посеять гель в одну клетку ходки. false — на этом месте дел больше нет.
func _sow_one() -> bool:
	while not _todo.is_empty():
		var c: Vector2i = _todo.pop_front()
		if not _dug.has(c):
			continue
		if World.get_tile_v(c) == IDs.T.AIR and _someone_in(c):
			# В клетке кто-то стоит: гель на голову не льёт. Подождёт и обойдёт.
			var tries: int = int(_skips.get(c, 0)) + 1
			_skips[c] = tries
			if tries <= SKIP_TRIES:
				_todo.append(c)
				return true
			continue
		if not _sow_ok(c):
			continue
		World.set_tile(c.x, c.y, IDs.T.GEL)
		_gel[c] = _clock + Balance.GEL_GROW
		sown += 1
		carry_tile = IDs.T.GEL
		var at: Vector2 = World.cell_to_world(c)
		NetPlayers.play_fx(NetCodec.Fx.CHIP_TILE, at, IDs.T.GEL)
		Sfx.play_at("place", at, -12.0, 1.3)
		if Net.is_host():
			NetPlayers.send_fx(NetCodec.Fx.CHIP_TILE, at, IDs.T.GEL)
			NetPlayers.send_sound(at, "place", -12.0, 1.3)
		return not _todo.is_empty()
	return false


## Гель, которому вышел срок, твердеет тем, что было в клетке, пока он её не выкопал. Гель
## выкопали — клетка снова пустая, и он засеет её ещё раз: с геля ничего не падает, копать его
## незачем.
func _grow() -> void:
	for c in _gel.keys():
		if World.get_tile_v(c) != IDs.T.GEL:
			_gel.erase(c)   # гель выкопали: клетка снова пустая, и он засеет её ещё раз
			continue
		if _clock < float(_gel[c]):
			continue
		_gel.erase(c)
		var t: int = int(_dug.get(c, IDs.T.STONE))
		_dug.erase(c)
		World.set_tile(c.x, c.y, t)
		grown += 1
		var at: Vector2 = World.cell_to_world(c)
		NetPlayers.play_fx(NetCodec.Fx.CHIP_TILE, at, t)
		if Net.is_host():
			NetPlayers.send_fx(NetCodec.Fx.CHIP_TILE, at, t)


## Гель в сохранении ({} — писать нечего): выкопанные им клетки — одной строкой (номер клетки ×
## 256 + тайл, int32, base64), посеянный гель — [[x, y, секунд до всхода], …], счёт — [посеяно,
## проросло]. Клиентам запись не идёт (MachineBase.for_client): им она незачем.
func _gel_save() -> Dictionary:
	if _dug.is_empty() and _gel.is_empty() and sown == 0 and grown == 0:
		return {}
	var packed: PackedInt32Array = PackedInt32Array()
	for c in _dug:
		packed.append(((c as Vector2i).y * World.W + (c as Vector2i).x) * 256 + (int(_dug[c]) & 0xFF))
	var rows: Array = []
	for c in _gel:
		rows.append([(c as Vector2i).x, (c as Vector2i).y, maxi(0, ceili(float(_gel[c]) - _clock))])
	var out: Dictionary = {"n": [sown, grown]}
	if not packed.is_empty():
		out["dug"] = Marshalls.raw_to_base64(packed.to_byte_array())
	if not rows.is_empty():
		out["grow"] = rows
	return out


## Гель из сохранения. Кривые клетки и тайлы пропускаются; срок всхода — не больше полного.
func _gel_load(v) -> void:
	_dug.clear()
	_gel.clear()
	sown = 0
	grown = 0
	_sow_t = Balance.GEL_EVERY
	if not (v is Dictionary):
		return
	var packed = v.get("dug", "")
	if packed is String and packed != "":
		var raw: PackedByteArray = Marshalls.base64_to_raw(packed)
		if raw.size() % 4 == 0:
			for k in raw.to_int32_array():
				var i: int = k >> 8
				var t: int = k & 0xFF
				if i >= 0 and i < World.W * World.H and t > 0 and t < IDs.TILE_COUNT and _dug.size() < DUG_MAX:
					_dug[Vector2i(i % World.W, i / World.W)] = t
	var rows = v.get("grow", [])
	if rows is Array:
		for row in rows:
			if not (row is Array) or (row as Array).size() != 3:
				continue
			var c: Vector2i = Vector2i(int(row[0]), int(row[1]))
			if c.x >= 0 and c.x < World.W and c.y >= 0 and c.y < World.H:
				_gel[c] = _clock + clampf(float(row[2]), 0.0, Balance.GEL_GROW)
	var n = v.get("n", [])
	if n is Array and (n as Array).size() == 2:
		sown = maxi(0, int(n[0]))
		grown = maxi(0, int(n[1]))


## Запас файла мира (keeper.stock) — стартовый: сундук получает его один раз. Номер запаса в
## файле вырос (keeper.kit) — сундук получает запас ещё раз: так живому миру выдают новое,
## не раздавая блоки без счёта.
## В сундуке нет места — остаток ждёт у него и ложится туда, как место появится.
func _kit_check() -> void:
	var kit: int = int(rules().get("kit", 0))
	if kit > kit_n:
		kit_n = kit
		for e in rules().get("stock", []):
			_kit_left[int(e[0])] = int(_kit_left.get(int(e[0]), 0)) + int(e[1])
	if _kit_left.is_empty():
		return
	var box: Chest = chest()
	if box == null:
		return
	var put: bool = false
	for item in _kit_left.keys():
		var left: int = Inventory.stack_into(box.slots, int(item), int(_kit_left[item]))
		put = put or left < int(_kit_left[item])
		if left > 0:
			_kit_left[item] = left
		else:
			_kit_left.erase(item)
	if put:
		box.queue_redraw()
		_owes_fit()


# ------------------------------------------------------------------ МЯЧ НА ПЛОЩАДКЕ

## Мяч площадки (structures.ball файла мира): постройка с кольцом или воротами готова, рядом
## герой, а мяча там нет — сосед выкатывает свой, из сундука. Раз в смену на площадку: унесли —
## следующий завтра; мячи в сундуке кончились — ждёт, пока подарят. Зовёт _plan.
func _ball_step() -> void:
	if not WorldPack.active():
		return
	var defs: Array = WorldPack.data["structures"]
	var library: Array = rules().get("library", [])
	var keeps: Array = rules().get("keeps", [])
	for i in mini(defs.size(), World.pack_structures.size()):
		var item: int = int(defs[i].get("ball", IDs.I.NONE))
		var nm: String = String(defs[i]["name"])
		var rec: Dictionary = World.pack_structures[i]
		if item == IDs.I.NONE or not bool(rec["ok"]) or int(_ball_days.get(nm, -1)) == Game.day_number:
			continue
		if (not keeps.is_empty() and not keeps.has(nm)) or library.find(nm) >= lib_n:
			continue
		if lib_busy and thing_name() == nm:
			continue   # ещё строит: мяч — когда закончит
		var rect: Rect2i = rec["rect"]
		var at: Vector2 = World.cell_to_world(rect.get_center())
		var reach: float = float((rect.size.x / 2 + BALL_NEAR) * World.TILE)
		if not _hero_near(at, reach) or _ball_near(at, reach) or int(own_stock().get(item, 0)) <= 0:
			continue
		# Свободная клетка над полом у середины площадки.
		var spot: Vector2i = _ball_spot(rect)
		if spot.x < 0:
			continue
		_take_from(chest(), item, 1)
		_owes_fit()
		_ball_days[nm] = Game.day_number
		var ball: ToyBall = ToyBall.create(World.cell_to_world(spot), Vector2(0.0, -120.0))
		ball.basket = item == IDs.I.BASKETBALL
		World.add_world_node(ball)
		Sfx.play_at("boing", ball.global_position, -10.0, 1.4)
		if Net.is_host():
			NetPlayers.send_sound(ball.global_position, "boing", -10.0, 1.4)
		return


## Есть ли живой герой ближе reach px от точки at.
static func _hero_near(at: Vector2, reach: float) -> bool:
	for h in Game.players:
		if _alive(h) and (h as Node2D).global_position.distance_to(at) <= reach:
			return true
	return false


## Лежит ли у площадки мяч — на поле или предметом на земле.
func _ball_near(at: Vector2, reach: float) -> bool:
	if ToyBall.near(get_tree(), at, reach) != null:
		return true
	for e in Save._item_nodes():
		if ((e as ItemEntity).item_id == IDs.I.BALL or (e as ItemEntity).item_id == IDs.I.BASKETBALL) \
				and (e as ItemEntity).global_position.distance_to(at) <= reach:
			return true
	return false


## Куда положить мяч: пустая клетка на полу, ближняя к середине постройки rect ((-1, -1) — нет).
static func _ball_spot(rect: Rect2i) -> Vector2i:
	for d in rect.size.x:
		for x in [rect.get_center().x + d, rect.get_center().x - d]:
			if x < rect.position.x or x >= rect.end.x:
				continue
			for y in range(rect.end.y, rect.position.y, -1):
				var c: Vector2i = Vector2i(x, y)
				if World.get_tile_v(c) == IDs.T.AIR and World.get_tile(x, y - 1) == IDs.T.AIR \
						and not World.machines.has(c) and DB.tile_solid(World.get_tile(x, y + 1)):
					return c
	return Vector2i(-1, -1)


## Починить одну клетку ходки. false — на этом месте дел больше нет.
func _fix_one() -> bool:
	while not _todo.is_empty():
		var c: Vector2i = _todo.pop_front()
		var bp: Dictionary = blueprint()
		if not bp.has(c):
			continue
		var f: Dictionary = KeeperRules.fault_at(c, bp[c])
		if f.is_empty():
			continue   # уже в порядке: кто-то починил раньше
		if f.has("mach"):
			if not _fix_machine(c, f):
				continue   # машины в сумке нет — в следующую ходку
			return not _todo.is_empty()
		var want: int = int(f["want"])
		var need: Dictionary = KeeperRules.needs(f)
		var item: int = int(need["item"])
		if item != IDs.I.NONE and int(_bag.get(item, 0)) <= 0:
			continue   # блок кончился в сумке — в следующую ходку
		if want != IDs.T.AIR and DB.tile_solid(want) and _someone_in(c):
			# В клетке кто-то стоит: блок на голову не ставит. Подождёт и обойдёт.
			var tries: int = int(_skips.get(c, 0)) + 1
			_skips[c] = tries
			if tries <= SKIP_TRIES:
				_todo.append(c)
				return true
			continue
		if want != IDs.T.AIR and not World.tile_place_ok(c, want):
			continue
		if int(f["have"]) != IDs.T.AIR:
			var find: int = int(need["find"])
			if find != IDs.I.NONE:
				_keep_find(c, int(f["have"]), find)
			tidied += 1
		World.set_tile(c.x, c.y, want)
		if item != IDs.I.NONE:
			_bag[item] = int(_bag[item]) - 1
		if want != IDs.T.AIR:
			fixed += 1
		carry_tile = want
		# Крошка и стук — тем, кто рядом: стройка идёт на глазах.
		var at: Vector2 = World.cell_to_world(c)
		var shown: int = want if want != IDs.T.AIR else int(f["have"])
		NetPlayers.play_fx(NetCodec.Fx.CHIP_TILE, at, shown)
		Sfx.play_at("place", at, -12.0, 1.1)
		if Net.is_host():
			NetPlayers.send_fx(NetCodec.Fx.CHIP_TILE, at, shown)
			NetPlayers.send_sound(at, "place", -12.0, 1.1)
		return not _todo.is_empty()
	return false


## Клетка машины его постройки: поставить машину из сумки (чужой блок на её месте снять и
## унести), настроить ту, что стоит, как в файле мира — повернуть, вернуть ленту пульта,
## отвести заводного котика к пульту — или подкинуть уголь в огонёк. false — нечем.
func _fix_machine(c: Vector2i, f: Dictionary) -> bool:
	var spec: Dictionary = f["mach"]
	var how: String = String(f.get("fix", ""))
	if how == "fuel":
		var ember = World.machines.get(c)
		if not (ember is Ember) or int(_bag.get(IDs.I.COAL, 0)) <= 0 or (ember as Ember).add_coal(1) <= 0:
			return false
		_bag[IDs.I.COAL] = int(_bag[IDs.I.COAL]) - 1
		fed += 1
		carry_tile = IDs.T.COAL_ORE
		var ember_at: Vector2 = World.cell_to_world(c)
		Sfx.play_at("craft", ember_at, -12.0)
		if Net.is_host():
			NetPlayers.send_sound(ember_at, "craft", -12.0, 1.0)
		return true
	if how == "set":
		var m = World.machines.get(c)
		if m == null or not is_instance_valid(m):
			return false
		World.pack_machine_apply(m, spec)
	else:
		var item: int = int(spec["item"])
		if int(_bag.get(item, 0)) <= 0:
			return false
		if int(f["have"]) != IDs.T.AIR:
			var find: int = int(KeeperRules.needs(f)["find"])
			if find != IDs.I.NONE:
				_keep_find(c, int(f["have"]), find)
			tidied += 1
			World.set_tile(c.x, c.y, IDs.T.AIR)
		if not World.pack_machine_put(c, spec, true):
			return false
		_bag[item] = int(_bag[item]) - 1
	fixed += 1
	carry_tile = MACHINE_LOOK
	var at: Vector2 = World.cell_to_world(c)
	NetPlayers.play_fx(NetCodec.Fx.CHIP_TILE, at, MACHINE_LOOK)
	Sfx.play_at("place", at, -12.0, 1.1)
	if Net.is_host():
		NetPlayers.send_fx(NetCodec.Fx.CHIP_TILE, at, MACHINE_LOOK)
		NetPlayers.send_sound(at, "place", -12.0, 1.1)
	return true


# ------------------------------------------------------------------ БИБЛИОТЕКА «НА ВЫРОСТ»

## Что он сейчас строит или построил последним из библиотеки устава ("" — ещё ничего).
func thing_name() -> String:
	var lib: Array = rules().get("library", [])
	return String(lib[lib_n - 1]) if lib_n >= 1 and lib_n <= lib.size() else ""


## Всё в порядке, а со дня, когда он закончил прошлую постройку, прошло library_days смен —
## берётся за следующую из библиотеки устава: её рисунок встаёт в эталон, дальше он строит её
## так же, как чинит, — по блоку из сундука. true — взялся за новую.
func _library_step() -> bool:
	var lib: Array = rules().get("library", [])
	if lib_busy:
		# Стройка закончена: поломок нет. Отсюда считаем смены до следующей.
		lib_busy = false
		lib_day = Game.day_number
		Chronicle.note("lib", thing_name())   # хроника мира: название — из файла мира
		var helpers: Array = _plaque_names()
		if not helpers.is_empty() and thing_name() != "" and plaques.size() < PLAQUES_MAX:
			plaques[thing_name()] = helpers
			_plaque_sync()
		return false
	if lib_n >= lib.size():
		return false
	if lib_day <= 0:
		lib_day = Game.day_number   # первый день хранителя в этом мире
		return false
	if Game.day_number < lib_day + int(rules().get("library_days", 3)):
		return false
	lib_n += 1
	lib_busy = true
	_bp_ready = false
	_scan_t = 0.5
	_say("new")
	return true


# ------------------------------------------------------------------ ГОЛОВА: СВОИ ПОСТРОЙКИ

## Отдых между своими постройками, с (keeper.rest — минуты).
func head_rest_need() -> float:
	return float(rules().get("rest", 10.0)) * 60.0


## Строит ли он сейчас своё.
func head_busy() -> bool:
	for i in works:
		if bool((works[i] as Dictionary).get("busy", false)):
			return true
	return false


## Есть ли в мире хоть один игрок: без зрителей он нового не затевает (и голову не зовёт).
static func _anyone() -> bool:
	for h in Game.players:
		if _alive(h):
			return true
	return false


## Свои постройки (зовёт _plan, когда чинить нечего или нечем): на площадке нет поломок —
## постройка готова; просил у головы рисунок — посмотреть, пришёл ли ответ; отдохнул и есть
## из чего строить — попросить новый.
func _head_step() -> void:
	for i in works:
		var w: Dictionary = works[i]
		if bool(w.get("busy", false)) and KeeperRules.faults(KeeperHead.cells(w), cell, 1).is_empty():
			_work_done(int(i))
	if not KeeperHead.on(rules()) or head_busy():
		return
	if head_wait:
		_head_take(KeeperHead.read_plan())
		return
	if head_rest < head_rest_need() or not _anyone():
		return
	if not _head_pick_site():
		if rules().has("auto_sites"):
			# Не сканировать всю поляну каждые две секунды, пока она занята.
			head_rest = maxf(0.0, head_rest_need() - 30.0)
		return
	# Строить не из чего — голову не зовёт: блоков на постройку у него нет.
	var have: Dictionary = head_have(head_site)
	var total: int = 0
	for key in have:
		total = 9999 if int(have[key]) < 0 else total + int(have[key])
	if total < KeeperHead.BLOCKS_MIN * 2:
		return
	head_tries = 0
	head_error = ""
	_head_ask()


## Своя постройка на площадке i готова: отдых заново, запись в журнал головы и в хронику мира;
## помогали блоками — их ники на табличке постройки.
func _work_done(i: int) -> void:
	var w: Dictionary = works[i]
	w["busy"] = false
	head_rest = 0.0
	_head_stall = 0.0
	KeeperHead.journal({"event": "built", "site": i, "name": String(w.get("name", "")),
			"blocks": KeeperHead.block_count(w.get("rows", []))})
	Chronicle.note("own", shown_name(String(w.get("name", ""))))
	var helpers: Array = _plaque_names()
	if not helpers.is_empty():
		w["helpers"] = helpers
		_plaque_sync()


## Сколько каких блоков он может пустить на постройку площадки site: ключ блока → штук (−1 —
## сколько угодно: блок ставится даром, с него ничего не падает). В счёт идут сундук, блоки
## прежней постройки на этой площадке и то, что он добудет сам, — не больше HEAD_GATHER штук.
func head_have(site: int) -> Dictionary:
	var out: Dictionary = {}
	var stock: Dictionary = own_stock()
	var old: Dictionary = {}
	if works.has(site):
		var standing: Dictionary = KeeperHead.cells(works[site])
		for c in standing:
			var item0: int = KeeperRules.cost_item(int(standing[c]))
			if item0 != IDs.I.NONE and World.get_tile_v(c) == int(standing[c]):
				old[item0] = int(old.get(item0, 0)) + 1
	var pal: Dictionary = KeeperHead.palette(rules())
	for key in pal:
		var item: int = KeeperRules.cost_item(int(pal[key]))
		if item == IDs.I.NONE:
			out[key] = -1
			continue
		var n: int = int(stock.get(item, 0)) + int(old.get(item, 0))
		var gather: int = KeeperRules.mine_count(cell, item, blueprint(), HEAD_GATHER)
		if KeeperRules.tree_for(cell, item) >= 0:
			gather += int(KeeperRules.tree_gives(KeeperRules.tree_for(cell, item)).get(item, 0))
		out[key] = n + mini(HEAD_GATHER, gather)
	return out


## Свою постройку нечем достроить и добыть блоки негде (зовёт _plan, пока он ждёт): через
## HEAD_STALL секунд он оставляет её такой, какая вышла, — как игрок, у которого кончились
## блоки. Рисунок обрезается до того, что стоит, и площадка снова в порядке.
func _head_stalled() -> void:
	if not head_busy():
		_head_stall = 0.0
		return
	_head_stall += SCAN_EVERY
	if _head_stall < HEAD_STALL:
		return
	_head_stall = 0.0
	for i in works:
		var w: Dictionary = works[i]
		if not bool(w.get("busy", false)):
			continue
		var rect: Rect2i = KeeperHead.work_rect(w)
		var rows: Array = w.get("rows", [])
		var legend: Dictionary = w.get("legend", {})
		var width: int = 0
		for r in rows:
			width = maxi(width, String(r).length())
		var origin: Vector2i = Vector2i(rect.position.x + (rect.size.x - width) / 2, rect.end.y - rows.size())
		var kept: int = 0
		for ry in rows.size():
			var row: String = String(rows[ry])
			var cut: String = ""
			for cx in row.length():
				var ch: String = row[cx]
				var stands: bool = ch != "." and legend.has(ch) \
						and World.get_tile_v(origin + Vector2i(cx, ry)) == WorldPack.tile_id(String(legend[ch]))
				cut += ch if stands else "."
				if stands:
					kept += 1
			rows[ry] = cut
		w["busy"] = false
		KeeperHead.journal({"event": "trimmed", "site": int(i), "name": String(w.get("name", "")), "blocks": kept})
		if kept > 0:
			Chronicle.note("own", shown_name(String(w.get("name", ""))))
	head_rest = 0.0
	_bp_ready = false


## Прямоугольники площадок, на которых уже стоит его постройка.
func _head_taken() -> Array:
	var out: Array = []
	for i in works:
		out.append(KeeperHead.work_rect(works[i]))
	return out


## Куда строить новое (head_site, head_rect): первая площадка устава, для которой нашлось
## место; все заняты — та, где стоит самая старая его постройка: её он перестроит на том же
## месте. false — строить негде.
func _head_pick_site() -> bool:
	var k: Dictionary = rules()
	var taken: Array = _head_taken()
	for i in KeeperHead.site_count(k):
		if works.has(i):
			continue
		var rect: Rect2i = KeeperHead.site_place(k, i, cell, taken)["rect"]
		if rect.size.x > 0:
			head_site = i
			head_rect = rect
			return true
		if k.has("auto_sites"):
			break  # Все свободные номера ищут на одной и той же поляне.
	var oldest: int = -1
	for i in works:
		if oldest < 0 or int((works[i] as Dictionary).get("n", 0)) < int((works[oldest] as Dictionary).get("n", 0)):
			oldest = int(i)
	if oldest < 0:
		return false
	head_site = oldest
	head_rect = KeeperHead.work_rect(works[oldest])
	return head_rect.size.x > 0


## Положить просьбу к голове: новый номер, названия прежних построек и — если прошлый рисунок
## не подошёл — что в нём было не так.
func _head_ask() -> void:
	head_seq += 1
	var k: Dictionary = rules()
	var built: Array = []
	if WorldPack.active():
		var keeps: Array = k.get("keeps", [])
		for s in WorldPack.data["structures"]:
			if keeps.is_empty() or keeps.has(String(s["name"])):
				built.append(String(s["name"]))
	built.append_array(head_names)
	head_wait = KeeperHead.write_ask(KeeperHead.ask(k, head_seq, built, head_error, head_have(head_site)))
	if head_wait:
		KeeperHead.journal({"event": "ask", "seq": head_seq, "site": head_site, "try": head_tries})


## Ответ головы: тот ли номер и годится ли рисунок (KeeperHead.check). Годится — рисунок
## встаёт в эталон на площадке, и дальше он строит его так же, как чинит: по блоку из
## сундука. Не годится — просит заново, HEAD_RETRIES раз; потом отдыхает и просит уже новое.
func _head_take(plan: Dictionary) -> void:
	if plan.is_empty() or int(plan.get("seq", -1)) != head_seq:
		return
	if rules().has("auto_sites") and not works.has(head_site) \
			and not KeeperHead.auto_free(rules(), head_rect, cell, _head_taken()):
		# Рисунок ещё можно поставить на другой свободной площадке того же размера.
		head_rect = KeeperHead.site_place(rules(), head_site, cell, _head_taken())["rect"]
		if not head_rect.has_area():
			head_wait = false
			head_rest = 0.0
			return
	var res: Dictionary = KeeperHead.check(plan, rules(), head_have(head_site))
	var why: String = String(res["error"])
	if why == "" and head_rect.size.x <= 0:
		why = "площадке не нашлось места"   # i18n: нет — журнал головы соседа (KeeperHead.journal)
	if why != "":
		KeeperHead.journal({"event": "rejected", "seq": head_seq, "site": head_site, "why": why})
		head_tries += 1
		if head_tries > HEAD_RETRIES or head_rect.size.x <= 0:
			head_wait = false
			head_tries = 0
			head_error = ""
			head_rest = 0.0
			return
		head_error = why
		_head_ask()
		return
	var fill: Array = (works[head_site] as Dictionary).get("fill", []) if works.has(head_site) \
			else KeeperHead.site_fill(head_rect)
	works[head_site] = {"rect": [head_rect.position.x, head_rect.position.y, head_rect.size.x, head_rect.size.y],
			"fill": fill, "name": String(res["name"]), "rows": res["rows"], "legend": res["legend"], "n": head_n,
			"busy": true}
	head_n += 1
	if String(res["name"]) != "":
		head_names.append(String(res["name"]))
		while head_names.size() > KeeperHead.BUILT_MAX:
			head_names.pop_front()
	head_wait = false
	head_tries = 0
	head_error = ""
	head_rest = 0.0
	_bp_ready = false
	_scan_t = 0.5
	KeeperHead.journal({"event": "accepted", "seq": head_seq, "site": head_site, "name": String(res["name"]),
			"note": String(res["note"]), "by": KeeperHead.clean_text(plan.get("by", ""), 40), "blocks": int(res["blocks"])})
	_say("idea")


## Голова в сохранении ({} — писать нечего): свои постройки, номер просьбы и чего он ждёт.
func _head_save() -> Dictionary:
	if works.is_empty() and head_seq == 0 and head_names.is_empty():
		return {}
	var all: Dictionary = {}
	for i in works:
		all[str(i)] = (works[i] as Dictionary).duplicate(true)
	var out: Dictionary = {"seq": head_seq, "n": head_n, "rest": int(head_rest), "names": head_names.duplicate(),
			"works": all}
	if head_wait:
		out["wait"] = {"site": head_site, "rect": [head_rect.position.x, head_rect.position.y, head_rect.size.x,
				head_rect.size.y], "tries": head_tries, "error": head_error}
	return out


## Голова из сохранения. Запись кривая или площадки в файле мира больше нет — постройка
## остаётся в мире как есть, но он её больше не держит.
func _head_load(v) -> void:
	works.clear()
	head_seq = 0
	head_wait = false
	head_site = -1
	head_rect = Rect2i()
	head_tries = 0
	head_error = ""
	head_n = 0
	head_names.clear()
	head_rest = 0.0
	if not (v is Dictionary):
		return
	head_seq = maxi(0, int(v.get("seq", 0)))
	head_n = maxi(0, int(v.get("n", 0)))
	head_rest = maxf(0.0, float(v.get("rest", 0.0)))
	var names = v.get("names", [])
	if names is Array:
		for nm in names:
			if head_names.size() < KeeperHead.BUILT_MAX:
				head_names.append(KeeperHead.clean_text(String(nm), KeeperHead.NAME_MAX))
	var sites_n: int = KeeperHead.site_count(rules())
	var all = v.get("works", {})
	if all is Dictionary:
		for key in all:
			var w = all[key]
			var i: int = int(String(key)) if String(key).is_valid_int() else -1
			if i < 0 or i >= sites_n or not (w is Dictionary):
				continue
			var rect: Rect2i = KeeperHead.work_rect(w)
			var rows: Array = []
			if w.get("rows", null) is Array:
				for r in w["rows"]:
					rows.append(String(r).substr(0, KeeperHead.SITE_MAX.x))
			var legend: Dictionary = {}
			if w.get("legend", null) is Dictionary:
				for ch in w["legend"]:
					legend[String(ch)] = String(w["legend"][ch])
			if rect.size.x <= 0 or rows.is_empty() or rows.size() > rect.size.y:
				continue
			var fill: Array = []
			if w.get("fill", null) is Array:
				for e in w["fill"]:
					if e is Array and e.size() == 2:
						fill.append([int(e[0]), clampi(int(e[1]), 0, KeeperHead.FILL_DEPTH)])
			works[i] = {"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y], "fill": fill,
					"name": KeeperHead.clean_text(String(w.get("name", "")), KeeperHead.NAME_MAX), "rows": rows,
					"legend": legend, "n": maxi(0, int(w.get("n", 0))), "busy": bool(w.get("busy", false))}
			var helpers: Array = _clean_nicks(w.get("helpers", []))
			if not helpers.is_empty():
				works[i]["helpers"] = helpers
	var wait = v.get("wait", null)
	if wait is Dictionary:
		head_site = int(wait.get("site", -1))
		head_rect = KeeperHead.work_rect(wait)
		head_tries = clampi(int(wait.get("tries", 0)), 0, HEAD_RETRIES)
		head_error = KeeperHead.clean_text(String(wait.get("error", "")), 200)
		head_wait = head_site >= 0 and head_site < sites_n and head_rect.size.x > 0


## Вернулся: лишнее и находки, которые ему пригодятся, — в сундук (не влезло — на землю у
## поста); что не пригодится — у таблички: сундук для его запаса. Сразу новая сверка.
func _come_home() -> void:
	var box: Chest = chest()
	var need: Dictionary = wanted()
	var sowed: bool = job == Job.SOW
	for item in _bag:
		if int(_bag[item]) > 0:
			_stow(box, int(item), int(_bag[item]))
	# Находки: добытое и чужие блоки, о которых неизвестно, чьи они. Что с дерева упало сверх
	# брёвен (семечки, плоды) и блоки, которыми он не строит, — к табличке: бери кто хочет.
	for item in _finds:
		if int(_finds[item]) <= 0:
			continue
		if need.has(item):
			_stow(box, int(item), int(_finds[item]))
		else:
			_lay_out(int(item), int(_finds[item]))
	# Блоки игроков, снятые с его построек: нужные ему лежат в сундуке и числятся за теми, кто
	# их ставил; остальные ждут хозяев у таблички.
	for who in _finds_of:
		var kept: Dictionary = {}
		var laid: Dictionary = {}
		for item in (_finds_of[who] as Dictionary):
			var n: int = int(_finds_of[who][item])
			if not need.has(item):
				_lay_out(int(item), n, int(who))
				laid[int(item)] = n
				continue
			var got: int = _stow(box, int(item), n)
			if got > 0:
				_owe(_back, int(who), int(item), got)
				kept[int(item)] = got
		_tell_back(int(who), kept, laid)
	_owes_fit()
	_finds.clear()
	_finds_of.clear()
	_bag.clear()
	_todo.clear()
	job = Job.FIX
	trip_cells = Vector2i.ZERO
	carry_tile = IDs.T.AIR
	progress = 0.0
	state = St.HOME
	_scan_t = 0.4
	# «Вот, как новое» — после починки или добычи; посеял гель — говорить нечего.
	if not sowed and KeeperRules.faults(blueprint(), cell, 1).is_empty():
		_say("done")


## Здоровается с героем, которого видит. С тем, с кем ещё не здоровался (или давно), — по имени:
## облачком и строкой в чат. Тому, кто подошёл к табличке вплотную, — только облачком и не чаще
## HELLO_EVERY: одно и то же в чат он по сто раз не пишет.
func _greet() -> void:
	if say_t > 0.0:
		return
	if _clock >= _chat_until:
		var here: Vector2 = keeper_world_pos()
		for h in Game.players:
			if not _alive(h) or (h as Node2D).global_position.distance_to(here) > SEE_DIST:
				continue
			var key: String = _nick_of(h)
			if _clock < float(_greeted.get(key, -1.0)):
				continue
			_remember(key)
			_hello_t = HELLO_EVERY
			_say("hello", h)
			# Ждёт блоков — после «Привет» говорит и о деле, когда облачко погаснет: раньше о нужде
			# говорили только плашка таблички и страница «Мир» (агентский прогон, #908).
			if state == St.WAIT:
				_wait_say_t = minf(_wait_say_t, SAY_TIME)
			return
	if _hello_t > 0.0:
		return
	for h in Game.players:
		if _alive(h) and (h as Node2D).global_position.distance_to(global_position) <= HELLO_DIST:
			_hello_t = HELLO_EVERY
			_say("hello", h, false)
			return


## Живой герой, а не невидимый герой выделенного сервера.
static func _alive(h) -> bool:
	return h != null and is_instance_valid(h) and not bool(h.get("dead")) and not bool(h.get("server_ghost"))


## Кого он сейчас видит: ближний живой герой не дальше SEE_DIST от него самого (null — никого).
func _seen() -> Node2D:
	var here: Vector2 = keeper_world_pos()
	var best: Node2D = null
	var best_d: float = SEE_DIST
	for h in Game.players:
		if not _alive(h):
			continue
		var d: float = (h as Node2D).global_position.distance_to(here)
		if d <= best_d:
			best_d = d
			best = h
	return best


## Ник героя: в одиночной игре у героя ника нет — берётся из профиля.
static func _nick_of(h) -> String:
	if h == null or not is_instance_valid(h):
		return ""
	var nick: String = String(h.get("nick"))
	if nick == "" and h == Game.local_player:
		nick = String(Net.local_profile.get("nick", ""))
	return nick


## Слот героя в сетевой игре (NO_SLOT — одиночная или героя нет): по нему клиент узнаёт ник.
static func _slot_of(h) -> int:
	if h == null or not is_instance_valid(h) or not Net.is_online():
		return NO_SLOT
	return int(Net.peers.get(int(h.get("peer_id")), {}).get("slot", NO_SLOT))


## Запомнить, что с этим игроком поздоровался: снова — через CHAT_HELLO_AGAIN секунд.
func _remember(key: String) -> void:
	if _greeted.size() >= CHAT_MEMORY:
		var oldest: String = ""
		for k in _greeted.keys():
			if _clock >= float(_greeted[k]):
				_greeted.erase(k)
			elif oldest == "" or float(_greeted[k]) < float(_greeted[oldest]):
				oldest = k
		if _greeted.size() >= CHAT_MEMORY:
			_greeted.erase(oldest)
	_greeted[key] = _clock + CHAT_HELLO_AGAIN


## Стоит ли кто-то из героев в клетке c.
func _someone_in(c: Vector2i) -> bool:
	var box: Rect2 = Rect2(Vector2(c) * float(World.TILE), Vector2(World.TILE, World.TILE))
	for h in Game.players:
		if not is_instance_valid(h):
			continue
		if box.intersects(Player.box_of(h as Node2D)):
			return true
	return false


## Что лежит в сундуке: предмет → штук.
static func stock_of(box: Chest) -> Dictionary:
	var out: Dictionary = {}
	if box == null:
		return out
	for s in box.slots:
		if not s.is_empty():
			out[s.id] = int(out.get(s.id, 0)) + s.count
	return out


static func _take_from(box: Chest, item: int, n: int) -> void:
	if box == null:
		return
	for s in box.slots:
		if n <= 0:
			break
		if not s.is_empty() and s.id == item:
			var k: int = mini(n, s.count)
			s.take(k)
			n -= k
	box.queue_redraw()


# ------------------------------------------------------------------ ПОМОЩЬ ИГРОКОВ

## Что ему пригодится (предмет → true): чем ставятся блоки и машины его построек, из чего он
## строит своё (palette) и уголь, если в его постройках есть огоньки. Считается вместе с эталоном.
func wanted() -> Dictionary:
	if _wanted_ready:
		return _wanted
	var bp: Dictionary = blueprint()
	_wanted_ready = true
	_wanted = {}
	for c in bp:
		var want = bp[c]
		if want is Dictionary:
			_wanted[int(want["item"])] = true
			if String(want.get("kind", "")) == "Ember":
				_wanted[IDs.I.COAL] = true
		else:
			var item: int = KeeperRules.cost_item(int(want))
			if item != IDs.I.NONE:
				_wanted[item] = true
	for def in (WorldPack.data["structures"] if WorldPack.active() else []):
		if int((def as Dictionary).get("ball", IDs.I.NONE)) != IDs.I.NONE:
			_wanted[int(def["ball"])] = true
	var pal: Dictionary = KeeperHead.palette(rules())
	for key in pal:
		var block: int = KeeperRules.cost_item(int(pal[key]))
		if block != IDs.I.NONE:
			_wanted[block] = true
	return _wanted


## Помощь героя с ником nick изменилась на d нужных соседу блоков: положил их в сундук сам
## (note_put) или забрал положенное назад (take_mine). В хронику мира идёт помощь за вычетом
## взятого: положить и забрать — не помощь. Что привезла постройка (тележка, заводной котик),
## в помощь не идёт: чья она, не видно.
func _note_help(nick: String, d: int) -> void:
	if nick == "" or d == 0:
		return
	_gave[nick] = int(_gave.get(nick, 0)) + d
	var diff: int = maxi(0, int(_gave[nick])) - int(_noted.get(nick, 0))
	if diff != 0:
		_noted[nick] = int(_noted.get(nick, 0)) + Chronicle.gift(nick, diff)
	# Он строит — помощь идёт и на табличку этой постройки.
	if lib_busy or head_busy():
		var n: int = maxi(0, int(_build_help.get(nick, 0)) + d)
		if n > 0:
			_build_help[nick] = n
		else:
			_build_help.erase(nick)


## Постройка готова: ники тех, кто помогал блоками, пока он её строил, — больше всех первым, при
## равенстве по алфавиту; не больше PLAQUE_NAMES. Счёт стройки начинается заново.
func _plaque_names() -> Array:
	var all: Array = []
	for nick in _build_help:
		if int(_build_help[nick]) > 0:
			all.append([String(nick), int(_build_help[nick])])
	all.sort_custom(func(a: Array, b: Array) -> bool:
		return int(a[1]) > int(b[1]) or (int(a[1]) == int(b[1]) and String(a[0]) < String(b[0])))
	_build_help.clear()
	var out: Array = []
	for e in all.slice(0, PLAQUE_NAMES):
		out.append(String(e[0]))
	return out


## Табличка встала: запись поста — клиентам заново (ники в ней), иначе вошедшие раньше её не увидят.
func _plaque_sync() -> void:
	if Net.is_host() and Game.net_machines != null:
		Game.net_machines.resend(self)


# ------------------------------------------------------------------ СУНДУК ЗАКРЫТ: ЧУЖОЕ В НЁМ
## Сундук соседа закрыт (ADR-009, § 21): положить в него можно, взять — только своё. Запас он
## добывал сам, как игрок, и унести его из открытого сундука было халявой. «Своё» — это:
##   * блоки героя, которые сосед снял со своих построек (_back): он их бережёт и сам не тратит;
##   * то, что герой положил в сундук сам (_lent): пока сосед не пустил это в дело, можно
##     забрать назад — положил не то или промахнулся кнопкой «Сложить всё».
## Забирают кнопкой «Забрать своё» в окне сундука (take_mine). Чей блок стоял на клетке, чьей
## не видно (поставил не игрок, сервер перезапускали), — находка соседа, как раньше. Что в
## сундук привезла постройка (тележка, заводной котик), ни за кем не числится: это подарок.

## Игрок поставил блок tile на клетку c (Player). Клетка его постройки — он запомнит, чей
## это блок: снимет — в сундуке блок будет числиться за хозяином. Хост.
static func note_block(c: Vector2i, tile: int, hero) -> void:
	if not Net.is_authority():
		return
	var post: KeeperPost = World.keeper_post()
	if post == null or not is_instance_valid(post) or post.rules().is_empty() or not post.blueprint().has(c):
		return
	if post._placed.size() >= PLACED_MAX:
		post._placed.clear()
	post._placed[c] = [WormPets.uid_of(hero), tile]


## Чужой блок have с клетки c снят, с него упал предмет find. Известно, кто ставил именно
## этот блок, — в сундуке он числится за ним. Нет — находка соседа.
func _keep_find(c: Vector2i, have: int, find: int) -> void:
	var mark = _placed.get(c)
	_placed.erase(c)
	if not (mark is Array) or int(mark[1]) != have:
		_finds[find] = int(_finds.get(find, 0)) + 1
		return
	var theirs: Dictionary = _finds_of.get(int(mark[0]), {})
	theirs[find] = int(theirs.get(find, 0)) + 1
	_finds_of[int(mark[0])] = theirs


## Положить n предметов item в сундук; что не влезло — на землю у поста. Сколько легло в сундук.
func _stow(box: Chest, item: int, n: int) -> int:
	var left: int = Inventory.stack_into(box.slots, item, n) if box != null else n
	if box != null and left != n:
		box.queue_redraw()
	if left > 0:
		ItemEntity.drop(item, left, global_position + Vector2(0.0, -4.0))
	return n - left


## Счёт book: за героем uid числится на n предметов item больше (n < 0 — меньше; до нуля).
static func _owe(book: Dictionary, uid: int, item: int, n: int) -> void:
	var mine: Dictionary = book.get(uid, {})
	var now: int = int(mine.get(item, 0)) + n
	if now > 0:
		mine[item] = now
	else:
		mine.erase(item)
	if mine.is_empty():
		book.erase(uid)
	else:
		book[uid] = mine


## Сколько предмета item числится в счёте book за всеми героями.
static func _owed(book: Dictionary, item: int) -> int:
	var n: int = 0
	for who in book:
		n += int((book[who] as Dictionary).get(item, 0))
	return n


## Чем он располагает сам: сундук без блоков игроков, которые он бережёт для них (_back).
## По этому он планирует ходку и считает запас для своих построек.
func own_stock() -> Dictionary:
	var out: Dictionary = stock_of(chest())
	for who in _back:
		for item in (_back[who] as Dictionary):
			if out.has(item):
				out[item] = maxi(0, int(out[item]) - int(_back[who][item]))
	return out


## Герой сам положил вещи в сундук — окном сундука, а герой клиента — командой, которую
## выполнил хост. before — что лежало в сундуке до этого действия: что прибавилось, числится
## за героем (_lent), пока сосед не пустит это в дело. Считается по самому действию, а не по
## сверке раз в полсекунды: чужая тележка, которая привезла блоки в ту же секунду, в счёт
## героя не попадёт, и двое у одного сундука друг другу не мешают.
func note_put(hero, before: Dictionary) -> void:
	if not Net.is_authority() or hero == null or not is_instance_valid(hero):
		return
	var uid: int = WormPets.uid_of(hero)
	var need: Dictionary = wanted()
	var now: Dictionary = stock_of(chest())
	var help: int = 0
	for item in now:
		var d: int = int(now[item]) - int(before.get(item, 0))
		if d > 0:
			_owe(_lent, uid, int(item), d)
			if need.has(item):
				help += d
			else:
				_junk_t = JUNK_WAIT   # не пригодится: полежит и будет выставлено у таблички
	_note_help(_nick_of(hero), help)


## Счёт чужого — не больше того, что лежит в сундуке. Блоки игроков с его построек (_back) он
## не тратит: их меньше не становится. Положенное игроками (_lent) он берёт в дело, как своё,
## — и тогда оно уже не их: счёт убывает у того, за кем числится больше.
func _owes_fit() -> void:
	if _back.is_empty() and _lent.is_empty():
		return
	var room: Dictionary = stock_of(chest())
	# Что из положенного героями сосед пустил в дело: uid → {предмет: штук} (только счёт _lent).
	var spent: Dictionary = {}
	for k in 2:
		var book: Dictionary = _back if k == 0 else _lent
		var items: Dictionary = {}
		for who in book:
			for item in (book[who] as Dictionary):
				items[item] = true
		for item in items:
			var over: int = _owed(book, int(item)) - int(room.get(item, 0))
			while over > 0:
				var top: int = -1
				var top_n: int = 0
				for who in book:
					var n: int = int((book[who] as Dictionary).get(item, 0))
					if n > top_n or (n == top_n and n > 0 and int(who) < top):
						top = int(who)
						top_n = n
				if top_n <= 0:
					break
				_owe(book, top, int(item), -1)
				if k == 1:
					_owe(spent, top, int(item), 1)
				over -= 1
			# Что числится в этом счёте, следующему не достаётся.
			room[item] = maxi(0, int(room.get(item, 0)) - _owed(book, int(item)))
	_tell_spent(spent)


## Положенное героем сосед пустил в дело — герою строка. Раньше положил три фонаря, «Забрать своё»
## вернуло два, и куда делся третий, никто не говорил (агентский прогон сундука соседа, #908).
func _tell_spent(spent: Dictionary) -> void:
	for who in spent:
		var hero: Node = _hero_by(int(who))
		if hero != null:
			hero.tell(Tr.pack("%s пустил в дело твоё: %s. Спасибо за помощь!", [Tr.word(keeper_name()), list_pack(spent[who])]), C_MINE)


## Что в сундуке сейчас числится за героем: предмет → штук (не больше, чем лежит).
func mine_of(hero) -> Dictionary:
	var out: Dictionary = {}
	var uid: int = WormPets.uid_of(hero)
	var now: Dictionary = stock_of(chest())
	for book in [_back, _lent]:
		for item in (book.get(uid, {}) as Dictionary):
			out[int(item)] = int(out.get(int(item), 0)) + int(book[uid][item])
	for item in out.keys():
		out[item] = mini(int(out[item]), int(now.get(item, 0)))
		if int(out[item]) <= 0:
			out.erase(item)
	return out


## «Забрать своё» — кнопка окна его сундука (у клиента — команда TAKE_ALL): всё, что в
## сундуке числится за героем, — ему в рюкзак, сколько влезет. Сначала его блоки с построек
## соседа, потом то, что он положил сам. Итог — как у InvOps.take_all: {n, text, tone}.
func take_mine(hero) -> Dictionary:
	var box: Chest = chest()
	if box == null or hero == null or not is_instance_valid(hero) or hero.get("inv") == null:
		return {"n": 0, "text": "", "tone": InvOps.Tone.DIM}
	_owes_fit()
	var uid: int = WormPets.uid_of(hero)
	var need: Dictionary = wanted()
	var books: Array = [_back, _lent]
	var got: Dictionary = {}
	var total: int = 0
	var help_back: int = 0
	var waits: bool = false
	for k in books.size():
		var book: Dictionary = books[k]
		var mine: Dictionary = (book.get(uid, {}) as Dictionary).duplicate()
		for item in mine:
			var n: int = mini(int(mine[item]), int(stock_of(box).get(item, 0)))
			if n <= 0:
				continue
			var fit: int = n - int(hero.inv.add(int(item), n))
			if fit < n:
				waits = true
			if fit <= 0:
				continue
			_take_from(box, int(item), fit)
			_owe(book, uid, int(item), -fit)
			got[int(item)] = int(got.get(int(item), 0)) + fit
			total += fit
			if k == 1 and need.has(int(item)):
				help_back += fit
	# Взятое назад — уже не помощь.
	_note_help(_nick_of(hero), -help_back)
	if total > 0:
		var line: String = Tr.pack("Твоё из сундука соседа: %s.", [list_pack(got)])
		if waits:
			line = Tr.join([line, Tr.word("Рюкзак полон — остальное подождёт.")], " ")
		return InvOps.op_said(total, line, InvOps.Tone.WARN if waits else InvOps.Tone.OK)
	if waits:
		return InvOps.op_said(0, "Рюкзак полон: твоё подождёт в сундуке соседа.", InvOps.Tone.WARN)   # i18n: таблица
	# i18n: таблица
	return InvOps.op_said(0, "Твоего тут нет: это запас соседа. Положить можно, взять — только своё.", InvOps.Tone.DIM)


## «Камень ×5, Доски ×3» — не больше MINE_SHOWN видов, сначала те, которых больше; остальное —
## «и ещё N шт.». На языке игрока.
static func list_text(items: Dictionary) -> String:
	return Tr.shown(list_pack(items))


## То же для строки другому (Tr.pack): хост говорит её и герою клиента — названия вещей
## переведёт тот, кто прочтёт.
static func list_pack(items: Dictionary) -> String:
	var rows: Array = []
	for item in items:
		if int(items[item]) > 0:
			rows.append([int(item), int(items[item])])
	rows.sort_custom(func(a: Array, b: Array) -> bool:
		return int(a[1]) > int(b[1]) if int(a[1]) != int(b[1]) else int(a[0]) < int(b[0]))
	var parts: Array = []
	var rest: int = 0
	for i in rows.size():
		if i < MINE_SHOWN:
			parts.append(Tr.pack("%s ×%d", [Tr.word(DB.item_name(int(rows[i][0]))), int(rows[i][1])]))
		else:
			rest += int(rows[i][1])
	var line: String = Tr.join(parts)
	# Без точки после «шт»: список всегда стоит перед точкой своей фразы («…: %s.») — с ней
	# выходило «и ещё 2 шт..».
	return line if rest <= 0 else Tr.pack("%s и ещё %d шт", [line, rest])


## Что сказать герою, который открыл его сундук: взять нельзя — или что тут лежит его. Ключ или
## Tr.pack: строку слышит и герой клиента (Player._notify), переведёт он сам.
func chest_note(hero) -> String:
	var mine: Dictionary = mine_of(hero)
	if mine.is_empty():
		return "Сундук соседа: положить можно, взять — только своё."   # i18n: таблица
	return Tr.pack("В сундуке соседа лежит твоё: %s. Вернёт кнопка «Забрать своё».", [list_pack(mine)])


## Блоки героя uid сняты с построек соседа: kept легли в его сундук, laid — у таблички.
## Сказать герою, если он в мире.
func _tell_back(uid: int, kept: Dictionary, laid: Dictionary = {}) -> void:
	var hero: Node = _hero_by(uid)
	if hero == null:
		return
	if not kept.is_empty():
		hero.tell(Tr.pack("Твои блоки с постройки соседа — в его сундуке: %s. Вернёт кнопка «Забрать своё».",
				[list_pack(kept)]), C_MINE)
	if not laid.is_empty():
		if _hero_at_plaque(hero):
			hero.tell(Tr.pack("Твои блоки с постройки соседа вернулись тебе в рюкзак: %s.", [list_pack(laid)]), C_MINE)
		else:
			hero.tell(Tr.pack("Твои блоки с постройки соседа лежат у его таблички: %s.", [list_pack(laid)]), C_MINE)


## Герой стоит у таблички, и место в рюкзаке есть: выставленное тут же прыгнет ему в лапы
## (ItemEntity.magnet_dist). Тогда «лежит у таблички» разошлось бы с тем, что он видит (#908).
## Запас в четверть — вещь падает не точно в середину таблички.
func _hero_at_plaque(hero) -> bool:
	if not (hero is Node2D) or not is_instance_valid(hero):
		return false
	var inv = hero.get("inv")
	if inv is Inventory and (inv as Inventory).is_full():
		return false
	return (hero as Node2D).global_position.distance_to(global_position) <= ItemEntity.magnet_dist(hero) * 0.75


## Живой герой с таким uid, который может услышать строку (null — его нет в мире).
static func _hero_by(uid: int) -> Node:
	for h in Game.players:
		if _alive(h) and WormPets.uid_of(h) == uid and h.has_method("tell"):
			return h
	return null


## Выставить у таблички n предметов item: ему они не пригодятся. uid >= 0 — вещь героя: она
## его ждёт и по сроку уборки не рассыпается (на выделенном сервере взять её может только он).
## Ничья вещь лежит, как любая находка: не подобрали — рассыплется.
func _lay_out(item: int, n: int, uid: int = -1) -> void:
	if n <= 0:
		return
	var e: ItemEntity = ItemEntity.drop(item, n, global_position + Vector2(0.0, -4.0))
	if uid >= 0:
		e.keep()
		e.wait_for(uid)


## Что игроки положили в сундук, а ему не пригодится, — к табличке (срок JUNK_WAIT вышел, он
## дома). Хозяину сказано, где это лежит. Сундук остаётся для его запаса: чужим складом и
## сейфом он не становится, и забить его ненужным нельзя.
func _junk_out() -> void:
	_junk_t = -1.0
	var box: Chest = chest()
	if box == null or _lent.is_empty():
		return
	_owes_fit()
	var need: Dictionary = wanted()
	var changed: bool = false
	for who in _lent.keys():
		var laid: Dictionary = {}
		for item in (_lent[who] as Dictionary).keys():
			if need.has(item):
				continue
			var n: int = mini(int(_lent[who][item]), int(stock_of(box).get(item, 0)))
			if n <= 0:
				continue
			_take_from(box, int(item), n)
			_lay_out(int(item), n, int(who))
			laid[int(item)] = n
		for item in laid:
			_owe(_lent, int(who), int(item), -int(laid[item]))
		if laid.is_empty():
			continue
		changed = true
		var hero: Node = _hero_by(int(who))
		if hero != null and _hero_at_plaque(hero):
			hero.tell(Tr.pack("Соседу это не пригодится — вернулось тебе в рюкзак: %s.", [list_pack(laid)]), C_MINE)
		elif hero != null:
			hero.tell(Tr.pack("Соседу это не пригодится — лежит у его таблички: %s.", [list_pack(laid)]), C_MINE)
	if changed:
		InvOps.chest_changed(box)


## Постройка игрока (раздатчик, тележка, заводной котик, прилавок) хотела взять из его
## сундука. Не даёт — и говорит об этом тому, кто её поставил: один раз на постройку.
func tell_no_take(taker) -> void:
	if taker == null or not is_instance_valid(taker):
		return
	var hero: Node = _hero_by(NetLapse.keeper_of(taker))
	if not NetLapse._tell_once("neighbour:%d" % taker.get_instance_id(), hero):   # i18n: нет — ключ памяти
		return
	var item: int = MachineBase.machine_item_id(String(taker.get("kind")))
	var what: String = Tr.word(DB.item_name(item) if item != IDs.I.NONE else "Постройка")   # i18n: таблица
	hero.tell(Tr.pack("%s из сундука соседа не берёт: это его запас.", [what]), C_MINE)


## Название своей постройки для хроники мира ("" — она будет там без названия). Название
## придумала модель, а прочтут его дети, поэтому с ним — как со своим текстом игрока: только в
## игре, где свой текст в чате разрешён (--chat=text, docs/chat.md), только буквы, цифры,
## пробел и дефис, и только если такое имя пускает фильтр чата. chat_mode — режим чата игры
## (−1 — этой игры).
static func shown_name(raw: String, chat_mode: int = -1) -> String:
	var mode: int = chat_mode
	if mode < 0:
		mode = test_chat_mode if test_chat_mode >= 0 else NetChat.server_mode()
	if mode != ChatRules.Mode.TEXT:
		return ""
	var nm: String = ChatFilter.tidy(raw, KeeperHead.NAME_MAX)
	var letters: int = 0
	for i in nm.length():
		var c: String = nm[i]
		var u: int = c.unicode_at(0)
		var letter: bool = (u >= 0x410 and u <= 0x44F) or u == 0x401 or u == 0x451 \
				or (u >= 0x41 and u <= 0x5A) or (u >= 0x61 and u <= 0x7A)
		if letter:
			letters += 1
		elif not ((u >= 0x30 and u <= 0x39) or c == " " or c == "-"):
			return ""
	if letters < 2 or not ChatFilter.name_ok(nm):
		return ""
	return nm


# ------------------------------------------------------------------ ФРАЗЫ

## Сказать фразу на случай case: по кругу из фраз устава — облачком над собой. to — к кому он
## обращается (null — к тому, кого видит): его ник встанет на место «{nick}». chat — можно ли
## ещё и строкой в чат (если пришло время, _chat_ok; force — это ответ на слова игрока, перерывы
## не в счёт). Клиенты получат номер фразы и слот адресата в net_state, строку чата — кадром CHAT.
func _say(case: String, to: Node2D = null, chat: bool = true, force: bool = false) -> void:
	var lines: Array = KeeperRules.phrases(rules(), case)
	if lines.is_empty():
		return
	var whom: Node2D = to if to != null else _seen()
	say_case = maxi(0, WorldPack.KEEPER_CASES.find(case))
	say_i = (say_n + cell.x) % lines.size()
	if to != null and chat:
		# Обращается лично и в чат: если в уставе есть фразы с именем — берёт одну из них.
		var named: Array = []
		for i in lines.size():
			if String(lines[i]).contains(WorldPack.KEEPER_NICK):
				named.append(i)
		if not named.is_empty():
			say_i = int(named[say_n % named.size()])
	say_n = (say_n + 1) % 250
	say_to = _slot_of(whom)
	say_nick = _nick_of(whom)
	_show_phrase()
	if chat and whom != null and (force or _chat_ok(case)):
		_chat_line(case)


## Сказать готовую фразу чата номер i (ChatRules.PHRASES) герою to — облачком и строкой в чат:
## так он отвечает на готовые фразы игроков, теми же словами, что есть у всех.
func _say_ready(i: int, to: Node2D) -> void:
	if i < 0 or i >= ChatRules.PHRASES.size():
		return
	say_case = CASE_READY
	say_i = i
	say_n = (say_n + 1) % 250
	say_to = _slot_of(to)
	say_nick = _nick_of(to)
	_show_phrase()
	if NetChat.resident_say(keeper_name(), say_text, keeper_world_pos(), say_case, say_i, say_to):
		chat_lines += 1


func _show_phrase() -> void:
	if say_case == CASE_READY:
		if say_i < 0 or say_i >= ChatRules.PHRASES.size():
			return
		say_text = ChatRules.PHRASES[say_i]
	else:
		var case: String = String(WorldPack.KEEPER_CASES[clampi(say_case, 0, WorldPack.KEEPER_CASES.size() - 1)])
		var lines: Array = KeeperRules.phrases(rules(), case)
		if lines.is_empty():
			return
		say_text = KeeperRules.fill(String(lines[posmod(say_i, lines.size())]), say_nick,
				"" if case == "idea" else WorldPack.shown(thing_name()))
	say_t = SAY_TIME
	_say_lines = SpeechBubble.wrap(say_text, SAY_COLS)
	queue_redraw()


# ------------------------------------------------------------------ ОТВЕТЫ В ЧАТЕ

## Герой сказал в чате готовую фразу номер phrase (зовёт NetChat на хосте). Если это фраза, на
## которую отвечают (REPLIES), а герой недалеко — он ответит через REPLY_DELAY секунд. Свой
## текст игроков сюда не попадает: его он не читает.
func hear(hero: Node2D, phrase: int) -> void:
	if not Net.is_authority() or rules().is_empty() or not _alive(hero) or phrase < 0 \
			or phrase >= ChatRules.PHRASES.size():
		return
	if _reply_to != null or _clock < _reply_until:
		return
	var said: String = ChatRules.PHRASES[phrase]
	if not REPLIES.has(said) or hero.global_position.distance_to(keeper_world_pos()) > HEAR_DIST:
		return
	_reply_to = hero
	_reply_text = String(REPLIES[said])
	_reply_t = REPLY_DELAY


func _tick_reply(delta: float) -> void:
	if _reply_to == null:
		return
	_reply_t -= delta
	if _reply_t > 0.0:
		return
	var hero: Node2D = _reply_to
	var ready: String = _reply_text
	_reply_to = null
	_reply_until = _clock + REPLY_GAP
	if not _alive(hero):
		return
	if ready == "":
		# «Привет!»: с кем ещё не здоровался — фразой устава, по имени; остальным — «Привет!».
		var key: String = _nick_of(hero)
		if _clock >= float(_greeted.get(key, -1.0)):
			_remember(key)
			_hello_t = HELLO_EVERY
			_say("hello", hero, true, true)
			_chat_until = maxf(_chat_until, _clock + REPLY_GAP)
			return
		ready = ChatRules.PHRASES[0]
	_say_ready(ChatRules.PHRASES.find(ready), hero)
	_chat_until = maxf(_chat_until, _clock + REPLY_GAP)


# ------------------------------------------------------------------ НАШИВКА

## Сколько у него ниток: подарок, как игроку, по нитке за PATCH_WORK сделанных блоков и по
## PATCH_DAY за каждую смену, прожитую миром. Больше холста не нужно.
func threads() -> int:
	return mini(Atelier.CELLS, Atelier.GIFT + (fixed + tidied) / PATCH_WORK + maxi(0, Game.day_number - 1) * PATCH_DAY)


## Рисунок, который он сейчас вышивает (пустой массив — нашивок в уставе нет).
func patch_drawing() -> PackedByteArray:
	var list: Array = KeeperRules.patches(rules())
	if list.is_empty():
		return PackedByteArray()
	return list[posmod(patch_no, list.size())]


## Стежок: раз в PATCH_STITCH секунд у таблички — ещё одна клетка, пока хватает ниток. Готовый
## рисунок он носит PATCH_WEAR смен, потом распарывает и начинает следующий из устава.
func _tick_patch(delta: float) -> void:
	_stitch_t -= delta
	if _stitch_t > 0.0:
		return
	_stitch_t = PATCH_STITCH
	var list: Array = KeeperRules.patches(rules())
	if list.is_empty():
		return
	var total: int = Atelier.used(list[posmod(patch_no, list.size())])
	if patch_done < total:
		if patch_done < threads():
			patch_done += 1
			queue_redraw()
			if patch_done >= total:
				patch_day = Game.day_number
				_say("patch")
		return
	if patch_day <= 0:
		patch_day = Game.day_number   # запись без отметки: считаем, что закончил сегодня
	if list.size() > 1 and Game.day_number >= patch_day + PATCH_WEAR:
		patch_no = (patch_no + 1) % list.size()
		patch_done = 0
		patch_day = 0
		queue_redraw()


## Полоски нашивки для Avatar (state["stitch"]): вышитая часть рисунка. Считаются заново, только
## когда рисунок или число стежков изменились.
func patch_runs() -> Array:
	var key: int = patch_no * 256 + patch_done
	if key != _patch_key:
		_patch_key = key
		var drawing: PackedByteArray = patch_drawing()
		_patch_runs = Atelier.runs(KeeperRules.patch_cells(drawing, patch_done)) if not drawing.is_empty() else []
	return _patch_runs


## Пора ли этой фразе в чат: общий перерыв между его строками прошёл, а о деле — ещё и перерыв
## этого случая. Здороваться с кем и как часто, решает _greet.
func _chat_ok(case: String) -> bool:
	if _clock < _chat_until:
		return false
	if case == "hello":
		return true
	return CHAT_CASE_GAP.has(case) and _clock >= float(_case_until.get(case, 0.0))


## Только что сказанное — строкой в чат (NetChat): себе и тем, кто рядом. Чат в этой игре
## выключен — строки нет, и перерывы не тратятся.
func _chat_line(case: String) -> void:
	if not NetChat.resident_say(keeper_name(), say_text, keeper_world_pos(), say_case, say_i, say_to,
			0 if case == "idea" else lib_n):
		return
	_chat_until = _clock + CHAT_GAP
	if CHAT_CASE_GAP.has(case):
		_case_until[case] = _clock + float(CHAT_CASE_GAP[case])
	chat_lines += 1


# ------------------------------------------------------------------ ИГРОК

## E у поста: хранитель говорит, чем занят (считает хост: счёт починок — у него).
## E у таблички — хроника мира: свой герой открывает журнал на странице «Мир»
## (Player._local_interaction_input), там и записи смен, и чем сосед занят сейчас. Отдельной
## строки-уведомления больше нет: она закрывалась бы окном.
func interact(_p) -> void:
	pass


## Подсказка у таблички (HUD): чья она и что даёт E. Слова «хранитель» тут нет: для игрока
## он — сосед с ником. Род имени неизвестен — фразы без «он» и «его».
func logic_hint() -> String:
	if rules().is_empty():
		return tr("Табличка: тут пока никто не живёт")
	# Плашка подсказки короткая: длинная строка обрезается, поэтому главное — в начале.
	if not asks.is_empty():
		return tr("%s ждёт: %s — в сундук рядом") % [keeper_shown(), asks_text()]
	return tr("%s. [E] — хроника мира. Блоки — в сундук рядом") % keeper_shown()


## Чем он занят сейчас — коротко и без счёта: строка страницы «Мир» журнала. Считают и хост,
## и клиент: состояние и занятие ходки приходят в хвосте net_state.
func now_line() -> String:
	match state:
		St.GO, St.FIX:
			if job == Job.DIG:
				return tr("копает в своей шахте")
			if job == Job.CHOP:
				return tr("рубит дерево")
			if job == Job.SOW:
				return Tr.s("засевает гелем пустоты своей шахты")
			if job == Job.TAKE:
				return Tr.s("берёт блоки из ничьего сундука")
			return tr("чинит и строит")
		St.BACK:
			return tr("несёт находки в сундук")
		St.WAIT:
			return tr("ждёт блоки: нужных в сундуке нет")
	return tr("следит за порядком")


func status_line() -> String:
	if rules().is_empty():
		return tr("Табличка: тут пока никто не живёт")
	var nm: String = keeper_shown()
	match state:
		St.GO, St.FIX:
			if job == Job.DIG:
				return tr("%s добывает блоки сам: копает в своей шахте. Выкопано блоков: %d") % [nm, dug]
			if job == Job.CHOP:
				return tr("%s добывает блоки сам: рубит дерево. Срублено деревьев: %d") % [nm, chopped]
			if job == Job.SOW:
				return Tr.s("%s засевает гелем пустоты своей шахты: в геле прорастает порода. Посеяно: %d, проросло: %d") \
						% [nm, sown, grown]
			if job == Job.TAKE:
				return Tr.s("%s берёт блоки из ничьего сундука: это хозяйство давно стало общим") % nm
			if head_busy():
				return tr("%s строит кое-что новое. Поставлено блоков: %d, убрано чужих: %d") % [nm, fixed, tidied]
			return tr("%s чинит постройки. Починено блоков: %d, убрано чужих: %d") % [nm, fixed, tidied]
		St.BACK:
			return tr("%s несёт находки в сундук. Починено блоков: %d, убрано чужих: %d") % [nm, fixed, tidied]
		St.WAIT:
			return tr("%s ждёт: нужных блоков в сундуке нет, а добыть их негде. Положи в сундук — починит") % nm
	return tr("%s следит за порядком. Починено блоков: %d, убрано чужих: %d") % [nm, fixed, tidied]


# ------------------------------------------------------------------ РИСУНОК

## Дорога ходки в px от середины поста (WorkerPath). Считают и хост, и клиент.
func _trip_path() -> PackedVector2Array:
	if _path_for == trip_cells:
		return _path
	_path_for = trip_cells
	_path = PackedVector2Array()
	_path_len = 0.0
	if trip_cells == Vector2i.ZERO or not is_inside_tree():
		return _path
	var cells: Array[Vector2i] = WorkerPath.find(cell, cell + trip_cells)
	if cells.size() < 2:
		return _path
	_path.append(HOME)
	for i in range(1, cells.size()):
		var d: Vector2i = cells[i] - cell
		var p: Vector2 = Vector2(float(d.x * World.TILE), float(d.y * World.TILE) + HOME.y)
		_path_len += p.distance_to(_path[_path.size() - 1])
		_path.append(p)
	return _path


func path_cells() -> int:
	return maxi(0, _trip_path().size() - 1)


## Где сейчас хранитель: {"at": ноги, px от середины поста; "face"; "walk"; "smoke" — дороги
## нет, идёт напрямик}.
func keeper_spot() -> Dictionary:
	if state == St.HOME or state == St.WAIT or trip_cells == Vector2i.ZERO:
		return {"at": HOME, "face": 1, "walk": false, "smoke": false}
	var back: bool = state == St.BACK
	var f: float = clampf(progress, 0.0, 1.0)
	var path: PackedVector2Array = _trip_path()
	if path.size() < 2 or _path_len <= 0.0:
		var side: int = signi(trip_cells.x) if trip_cells.x != 0 else 1
		return {"at": (HOME + Vector2(trip_cells) * float(World.TILE) * f).round(),
				"face": side * (-1 if back else 1), "walk": state != St.FIX, "smoke": true}
	var want: float = _path_len * f
	var at: Vector2 = path[path.size() - 1]
	var run: float = 0.0
	for i in range(1, path.size()):
		var seg: float = path[i].distance_to(path[i - 1])
		if run + seg >= want or i == path.size() - 1:
			at = path[i - 1].lerp(path[i], clampf((want - run) / maxf(0.001, seg), 0.0, 1.0))
			var dx: float = path[i].x - path[i - 1].x
			if absf(dx) > 0.5:
				_face = (1 if dx > 0.0 else -1) * (-1 if back else 1)
			break
		run += seg
	return {"at": at.round(), "face": _face, "walk": state != St.FIX, "smoke": false}


## Где хранитель в мире, px (ноги) — для сценариев и камеры.
func keeper_world_pos() -> Vector2:
	return global_position + (keeper_spot()["at"] as Vector2)


func _draw() -> void:
	_apply_draw_offset()
	# Столбик с дощечкой и отпечатком лапы.
	draw_rect(Rect2(-1.0, -2.0, 3.0, 10.0), C_POST_D)
	draw_rect(Rect2(-1.0, -2.0, 2.0, 10.0), C_POST)
	draw_rect(Rect2(-7.0, -8.0, 14.0, 9.0), C_POST_D)
	draw_rect(Rect2(-6.0, -7.0, 12.0, 7.0), C_BOARD)
	draw_rect(Rect2(-2.0, -3.0, 4.0, 2.0), C_PAW)
	draw_rect(Rect2(-4.0, -5.0, 2.0, 2.0), C_PAW)
	draw_rect(Rect2(-1.0, -6.0, 2.0, 2.0), C_PAW)
	draw_rect(Rect2(2.0, -5.0, 2.0, 2.0), C_PAW)
	if rules().is_empty() or not PixelCanvas.can_draw():
		return
	_draw_plaques()
	_apply_draw_offset()
	var spot: Dictionary = keeper_spot()
	var at: Vector2 = spot["at"]
	var face: int = int(spot["face"])
	if bool(spot["smoke"]) and not WorkerPath.passable(World.world_to_cell(to_global(at + Vector2(0.0, -6.0)))):
		# Сквозь стену — дымком, как работник без дороги.
		for i in 3:
			var o: Vector2 = Vector2(float(i - 1) * 4.0, -5.0 - float(i) * 4.0 - fmod(_t * 2.5, 1.0) * 3.0)
			draw_rect(Rect2((at + o - Vector2(3.0, 3.0)).round(), Vector2(6.0, 6.0)), Color(0.82, 0.84, 0.92, 0.5))
		return
	var walking: bool = bool(spot["walk"])
	var working: bool = state == St.FIX
	var carrying: bool = carry_tile != IDs.T.AIR and (state == St.GO or working)
	var look: int = KeeperRules.look(rules())
	var lay: Dictionary = Avatar.layout(look, face, _t * 12.0 if walking else 0.0, _t, 1.0 if walking else 0.0,
			false, carrying or working)
	var mid: Vector2 = (at - Vector2(0.0, Avatar.SIZE.y * 0.5)).round()
	draw_set_transform(draw_offset() + mid, 0.0, Vector2.ONE)
	Avatar.draw(self, lay, look, {"breath": _t, "outfit": BiomeStyle.outfit(World.biome), "stitch": patch_runs()})
	if carrying:
		# Блок в вытянутых лапках — цвета того тайла, который он ставит.
		var g: Rect2 = lay["glove"]
		var f: float = -1.0 if face < 0 else 1.0
		var c: Vector2 = Vector2(g.get_center().x + 2.0 * f - 2.0, g.position.y - 1.0).round()
		var col: Color = DB.tile_color(carry_tile)
		draw_rect(Rect2(c - Vector2(1.0, 1.0), Vector2(6.0, 6.0)), Color("#2A1E24"))
		draw_rect(Rect2(c, Vector2(4.0, 4.0)), col)
		draw_rect(Rect2(c, Vector2(4.0, 1.0)), col.lightened(0.3))
	draw_set_transform(draw_offset(), 0.0, Vector2.ONE)
	# Ник — как у товарища по сети (NetPlayers.NickTag): буквы с тенью в тон его скафандра, без
	# плашки работника. Облачко — над ником, на той же высоте, что у героя в чате.
	var head: float = at.y - Avatar.SIZE.y
	NetPlayers.draw_nick(self, Vector2(at.x, head - NICK_LIFT), keeper_shown(), look)
	# Того, кого игрок «не слушает» в чате, он не слышит и облачком — как любого игрока.
	if say_t > 0.0 and not _say_lines.is_empty() and not NetChat.muted.has(keeper_name()):
		draw_set_transform(draw_offset() + Vector2(at.x, 0.0), 0.0, Vector2.ONE)
		SpeechBubble.draw(self, _say_lines, head - SAY_LIFT, clampf(say_t / SpeechBubble.FADE, 0.0, 1.0),
				(SAY_TIME - say_t) / SpeechBubble.GROW)
		draw_set_transform(draw_offset(), 0.0, Vector2.ONE)


# ------------------------------------------------------------------ ТАБЛИЧКИ ПОМОЩНИКОВ

## Строка таблички: кто помогал строить.
static func plaque_text(names: Array) -> String:
	return Tr.f("Помогали строить: {names}", {"names": ", ".join(PackedStringArray(names))})


## Таблички помощников, что стоят сейчас: [где низ таблички слева — px мира, строка]. Она висит
## на стене постройки слева внизу, над нижним рядом. Свои постройки — по записи площадки (пока он
## её строит, таблички нет), постройки библиотеки — там, где их поставил мир (World.pack_structures).
func plaque_spots() -> Array:
	var out: Array = []
	for i in works:
		var w: Dictionary = works[i]
		var helpers: Array = w.get("helpers", [])
		var r: Array = w.get("rect", [])
		if helpers.is_empty() or bool(w.get("busy", false)) or r.size() != 4:
			continue
		out.append([_plaque_at(Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))), plaque_text(helpers)])
	if plaques.is_empty() or not WorldPack.active():
		return out
	var defs: Array = WorldPack.data.get("structures", [])
	for k in mini(defs.size(), World.pack_structures.size()):
		var nm: String = String((defs[k] as Dictionary).get("name", ""))
		var rec: Dictionary = World.pack_structures[k]
		if plaques.has(nm) and bool(rec.get("ok", false)):
			out.append([_plaque_at(rec["rect"]), plaque_text(plaques[nm])])
	return out


## Низ таблички слева на постройке rect (клетки): два пикселя от левого края, над нижним рядом.
static func _plaque_at(rect: Rect2i) -> Vector2:
	return Vector2(float(rect.position.x * World.TILE) + 2.0, float((rect.end.y - 1) * World.TILE) - 2.0)


## Дощечка с тёмными буквами: рамка цвета столбика, доска — как у поста.
func _draw_plaques() -> void:
	var spots: Array = plaque_spots()
	if spots.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	for s in spots:
		var text: String = String(s[1])
		var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, PLAQUE_FONT).x
		draw_set_transform(to_local(s[0] as Vector2).round(), 0.0, Vector2.ONE)
		var board: Rect2 = Rect2(0.0, -11.0, ceilf(tw) + 6.0, 11.0)
		draw_rect(board.grow(1.0), C_POST_D)
		draw_rect(board, C_BOARD)
		draw_string(font, Vector2(3.0, -3.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, PLAQUE_FONT, C_PLAQUE_TEXT)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

## В файл идут счёт и снимки областей. Ходка — нет: после загрузки хранитель начинает от
## поста, а что было в сумке, возвращается в сундук при записи (сумка в файл не пишется
## пустой — её содержимое кладётся в сохранение отдельным списком).
func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["fixed"] = fixed
	d["tidied"] = tidied
	d["trips"] = trips
	if fed != 0:
		d["fed"] = fed
	if dug != 0 or chopped != 0:
		d["got"] = [dug, chopped]
	if mines > 1:
		d["mines"] = mines
	var gel: Dictionary = _gel_save()
	if not gel.is_empty():
		d["gel"] = gel
	if kit_n != 0:
		d["kit"] = kit_n
	if not _kit_left.is_empty():
		d["kitl"] = _kit_left.duplicate()
	if not _ball_days.is_empty():
		d["balls"] = _ball_days.duplicate()
	if patch_no != 0 or patch_done != 0:
		d["patch"] = [patch_no, patch_done, patch_day]
	if lib_n != 0 or lib_day != 0:
		d["lib"] = [lib_n, lib_day, 1 if lib_busy else 0]
	var head: Dictionary = _head_save()
	if not head.is_empty():
		d["head"] = head
	if not area_shots.is_empty():
		var shots: Array = []
		for s in area_shots:
			shots.append(Marshalls.raw_to_base64(s as PackedByteArray))
		d["areas"] = shots
	if not port_shot.is_empty():
		d["port"] = Marshalls.raw_to_base64(port_shot)
	var bag: Dictionary = {}
	var carried: Array = [_bag, _finds]
	carried.append_array(_finds_of.values())
	for src in carried:
		for item in (src as Dictionary):
			if int(src[item]) > 0:
				bag[int(item)] = int(bag.get(int(item), 0)) + int(src[item])
	if not bag.is_empty():
		d["bag"] = bag
	var owes: Dictionary = _owes_save()
	if not owes.is_empty():
		d["owes"] = owes
	if not plaques.is_empty():
		d["plaques"] = plaques.duplicate(true)
	if not _build_help.is_empty():
		d["bhelp"] = _build_help.duplicate()
	return d


## Ники таблички из записи (сохранение, сеть): строки через фильтр имён, как в хронике, пустые и
## повторы мимо, не больше PLAQUE_NAMES. Хост мог быть чужим (docs/chat.md).
static func _clean_nicks(v) -> Array:
	var out: Array = []
	if not (v is Array):
		return out
	for nick in v:
		var nm: String = Chronicle.clean_text(nick, Chronicle.NICK_MAX) if nick is String else ""
		if nm != "" and not out.has(nm) and out.size() < PLAQUE_NAMES:
			out.append(nm)
	return out


## Счёт чужого в его сундуке для сохранения: {"back": {uid: {предмет: штук}}, "lent": {…}}.
## Блоки игроков, которые он несёт домой, — уже в счёте: после загрузки они лягут в сундук
## вместе с сумкой. Клиентам запись не идёт (MachineBase.for_client): в ней uid игроков.
func _owes_save() -> Dictionary:
	var back: Dictionary = {}
	for who in _back:
		back[int(who)] = (_back[who] as Dictionary).duplicate()
	for who in _finds_of:
		var mine: Dictionary = back.get(int(who), {})
		for item in (_finds_of[who] as Dictionary):
			mine[int(item)] = int(mine.get(int(item), 0)) + int(_finds_of[who][item])
		back[int(who)] = mine
	var lent: Dictionary = {}
	for who in _lent:
		lent[int(who)] = (_lent[who] as Dictionary).duplicate()
	var out: Dictionary = {}
	if not back.is_empty():
		out["back"] = back
	if not lent.is_empty():
		out["lent"] = lent
	return out


## Один счёт из сохранения: ключи (uid, предмет) и числа приводятся к int.
static func _owes_load(v) -> Dictionary:
	var out: Dictionary = {}
	if v is Dictionary:
		for who in v:
			var mine: Dictionary = MachineBase.load_counts(v[who])
			if not mine.is_empty():
				out[int(who)] = mine
	return out


func load_state(d: Dictionary) -> void:
	super(d)
	fixed = maxi(0, int(d.get("fixed", 0)))
	tidied = maxi(0, int(d.get("tidied", 0)))
	trips = maxi(0, int(d.get("trips", 0)))
	fed = maxi(0, int(d.get("fed", 0)))
	var got = d.get("got", [])
	dug = maxi(0, int(got[0])) if got is Array and got.size() == 2 else 0
	chopped = maxi(0, int(got[1])) if got is Array and got.size() == 2 else 0
	mines = clampi(int(d.get("mines", 1)), 1, KeeperRules.MINES_MAX)
	_gel_load(d.get("gel", null))
	kit_n = maxi(0, int(d.get("kit", 0)))
	_kit_left = MachineBase.load_counts(d.get("kitl", {}))
	_ball_days = {}
	var balls = d.get("balls", {})
	if balls is Dictionary:
		for spot in balls:
			_ball_days[String(spot)] = int(balls[spot])
	job = Job.FIX
	var patch = d.get("patch", [])
	var has_patch: bool = patch is Array and patch.size() == 3
	patch_no = maxi(0, int(patch[0])) if has_patch else 0
	patch_done = clampi(int(patch[1]), 0, Atelier.CELLS) if has_patch else 0
	patch_day = maxi(0, int(patch[2])) if has_patch else 0
	_patch_key = -1
	var lib = d.get("lib", [])
	var has_lib: bool = lib is Array and lib.size() == 3
	lib_n = maxi(0, int(lib[0])) if has_lib else 0
	lib_day = maxi(0, int(lib[1])) if has_lib else 0
	lib_busy = int(lib[2]) != 0 if has_lib else false
	_head_load(d.get("head", null))
	area_shots.clear()
	var shots = d.get("areas", [])
	if shots is Array:
		for s in shots:
			area_shots.append(Marshalls.base64_to_raw(String(s)))
	port_shot = Marshalls.base64_to_raw(String(d["port"])) if d.has("port") else PackedByteArray()
	# Что было в сумке на момент записи — вернётся в сундук с первой ходкой домой.
	_bag.clear()
	_finds = MachineBase.load_counts(d.get("bag", {}))
	var owes = d.get("owes", {})
	_back = _owes_load(owes.get("back", {})) if owes is Dictionary else {}
	_lent = _owes_load(owes.get("lent", {})) if owes is Dictionary else {}
	plaques = {}
	var plq = d.get("plaques", {})
	if plq is Dictionary:
		for nm in plq:
			var helpers: Array = _clean_nicks(plq[nm])
			if nm is String and String(nm) != "" and not helpers.is_empty() and plaques.size() < PLAQUES_MAX:
				plaques[String(nm)] = helpers
	_build_help = {}
	var bh = d.get("bhelp", {})
	if bh is Dictionary:
		for nick in bh:
			var nm2: String = Chronicle.clean_text(nick, Chronicle.NICK_MAX) if nick is String else ""
			if nm2 != "" and int(bh[nick]) > 0:
				_build_help[nm2] = int(bh[nick])
	_placed.clear()
	_finds_of.clear()
	# Срок «выставить ненужное» в файл не идёт: после загрузки он начинается заново.
	_junk_t = JUNK_WAIT if not _lent.is_empty() else -1.0
	state = St.HOME
	trip_cells = Vector2i.ZERO
	progress = 0.0
	_bp_ready = false
	if not _finds.is_empty():
		state = St.BACK
		_trip = 0.2
		_timer = 0.2
	queue_redraw()


func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	# Младшие три бита — состояние, следующие три — чем занята ходка (Job). TAKE (4) — с декабря
	# 2026: прежняя сборка читает два бита и видит в нём починку — он и правда работает лапами.
	b[o] = (state & 7) | ((job & 7) << 3)
	b.encode_s16(o + 1, clampi(trip_cells.x, -32000, 32000))
	b.encode_s16(o + 3, clampi(trip_cells.y, -32000, 32000))
	b[o + 5] = carry_tile & 0xFF
	b[o + 6] = say_case & 0xFF
	b[o + 7] = say_i & 0xFF
	b[o + 8] = say_n & 0xFF
	b[o + 9] = say_to & 0xFF
	b[o + 10] = patch_no & 0xFF
	b[o + 11] = patch_done & 0xFF
	b[o + 12] = lib_n & 0xFF
	for i in ASKS_MAX:
		var ask: Array = asks[i] if i < asks.size() else [IDs.I.NONE, 0]
		b.encode_u16(o + 13 + i * 3, clampi(int(ask[0]), 0, 0xFFFF))
		b[o + 15 + i * 3] = clampi(int(ask[1]), 0, 255)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	state = clampi(int(b[o]) & 7, St.HOME, St.WAIT)
	job = clampi((int(b[o]) >> 3) & 7, Job.FIX, Job.TAKE)
	var to: Vector2i = Vector2i(b.decode_s16(o + 1), b.decode_s16(o + 3))
	if to != trip_cells:
		trip_cells = to
		_path_for = Vector2i(9999, 9999)
	carry_tile = int(b[o + 5])
	var n: int = int(b[o + 8])
	say_case = int(b[o + 6])
	say_i = int(b[o + 7])
	say_to = int(b[o + 9])
	patch_no = int(b[o + 10])
	patch_done = int(b[o + 11])
	lib_n = int(b[o + 12])
	asks = []
	for i in ASKS_MAX:
		var item: int = b.decode_u16(o + 13 + i * 3)
		if item != IDs.I.NONE and DB.item_defs.has(item):
			asks.append([item, int(b[o + 15 + i * 3])])
	if n != say_n:
		say_n = n
		# К кому он обращается — ник по слоту из списка игроков этой игры.
		say_nick = "" if say_to == NO_SLOT else NetTeam.nick_of_slot(say_to)
		_show_phrase()
	queue_redraw()
	return o + NET_TAIL

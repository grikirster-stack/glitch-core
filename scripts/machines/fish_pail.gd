class_name FishPail
extends MachineBase
## Копилка (docs/workers.md, этап 1): казна хозяйства — кошка-копилка с прорезью. На
## рассвете каждый работник, чьё место стоит в зоне копилки, берёт рыбку за смену. Копилки
## одного хозяина — общая казна: в этой пусто — рыбка берётся из другой его копилки, где бы
## та ни стояла. В казне пусто — работники сидят и ждут, но не уходят.
##
## Зона течёт по клеткам (flood): клетки, до которых от копилки можно дойти не больше чем за
## reach() шагов; шаг — на соседнюю клетку по стороне, сквозь твёрдое зона не идёт, двери её
## пускают. Большое хозяйство накрывают сетью копилок — и ведут к ним проходы. Копилку можно
## вырастить: копилка в лапе, E по стоящей (grow) — уровень выше, зона шире.
##
## Зона на экране — только когда игрок хочет её видеть (_zone_wanted): копилка в лапе — зоны
## всех своих копилок и будущая зона под курсором (BuildFx); курсор на копилке (на телефоне —
## тап по ней) — её зона; только что поставил или вырастил — её зона на несколько секунд.
##
## E — положить рыбки из своего кошелька (PAIL_STEP за нажатие). Кошелёк живёт в профиле
## игрока, поэтому платит свой герой (Player._pail_put), а хосту идёт команда «положил n».
## Снял свою копилку — рыбки вернулись в кошелёк. Чужую копилку не открыть и не забрать.
## (Прежде называлась «ведёрко»; с ведром для воды его путали — и по имени, и по рисунку.)

## Команды героя клиента (net_cmd): положил рыбки; вложил копилку из лапы (уровень выше).
const ACT_PUT: int = 1
const ACT_GROW: int = 2
const NET_TAIL: int = 3
## В байте рыбок сети младшие шесть бит — рыбки, старшие два — уровень копилки без единицы.
const NET_FISH_MASK: int = 0x3F
const NET_LEVEL_SHIFT: int = 6
const C_BODY: Color = Color("#F4EEE6")
const C_BODY_D: Color = Color("#C9C3B5")
const C_BODY_HI: Color = Color("#FFFFFF")
const C_EAR: Color = Color("#FF9AB0")
const C_SLOT: Color = Color("#2A1E24")
const C_COLLAR: Color = Color("#E0483E")
const C_BELL: Color = Color("#FFD24A")
const C_FISH: Color = Color("#6FB8E8")
const C_FISH_D: Color = Color("#4E8FC0")
## Зона появляется, когда курсор простоял на копилке столько секунд (проведённый мимо курсор
## её не зажигает), и гаснет через столько секунд после того, как курсор ушёл. На телефоне
## «курсор» — последнее касание: тап короткий, поэтому там зона держится дольше.
const ZONE_DWELL: float = 0.25
const ZONE_LINGER: float = 1.5
const ZONE_LINGER_TOUCH: float = 3.0
## Только что поставленная или выращенная копилка показывает свою зону столько секунд.
const ZONE_FLASH: float = 5.0
## Слой зоны — над постройками, работниками и их подписями (z копилки — 3).
const ZONE_Z: int = 30
## Зону считаем заново, когда в мире сменилась твёрдость клетки (World.solid_rev), и на всякий
## случай раз в столько кадров физики: не всё, что меняет клетки, идёт через World.set_tile.
const ZONE_KEEP: int = 600
const SIDES: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(0, 1)]
## Флаг хозяйства (ADR-010, А4, § 7в): над копилкой на древке — наряд хозяйства её хозяина, тот же,
## что вышит на фартуках его работников (Workers.crew_of). Наряда нет — флага нет. Полотнище —
## холст ателье 8 × 7, клетка — пиксель; левый верхний угол — FLAG_AT от середины клетки копилки.
const FLAG_AT: Vector2 = Vector2(8.0, -16.0)
const C_POLE: Color = Color("#8E623E")
const C_CLOTH: Color = Color("#F4F0E6")
const C_FLAG_EDGE: Color = Color("#2A1E24")
## Как часто копилка сверяет свой флаг с нарядом хозяина, с: хозяин мог войти в игру или сменить
## наряд в ателье, а рисуется копилка только по перемене.
const FLAG_CHECK: float = 1.0
## Флажки побед хозяина на ярмарке (ADR-034, «Флажки в мире»): красные вымпелы на тонких древках
## над копилкой (у ботов — на вывеске двора). Над копилкой до WINS_SHOWN вымпелов, больше — число.
## WINS_AT — середина ряда у оснований древков: левее флага хозяйства, чтобы его не заслонять.
const WINS_SHOWN: int = 3
const WINS_STEP: float = 7.0
const WINS_AT: Vector2 = Vector2(-4.0, -9.0)
## Вымпел по рядам сверху вниз: столько пикселей в ряду, острие вправо.
const PENNANT_ROWS: Array = [2, 4, 5, 4, 2]
const C_PENNANT: Color = Color("#E0483E")
const C_PENNANT_HI: Color = Color("#FF7A5C")
const C_WINS_PLATE: Color = Color("#392538")

var fish: int = 0
## Часть остатка пришла с почты. Перекладывание в казну ещё не выдача
## в кошелёк. До разбора сохраняем источник, включая частичный перевод.
var mail_fish: int = 0
## Флаг хозяйства: полоски, с которыми копилка нарисована, и до следующей сверки, с.
var _flag_runs: Array = []
var _flag_t: float = 0.0
## Флажки побед хозяина, с которыми копилка нарисована (NeighborFair.flags_of): сверка — с флагом.
var wins: int = 0
var owner_uid: int = -1
var owner_nick: String = ""
## Сколько рыбок тени вытащили этой ночью (не больше PAIL_NIGHT_LOSS) и в какую смену.
var robbed: int = 0
var robbed_day: int = -1
## Замок (ADR-036): на копилку светит чистый красный луч, хватит и огонька. Тени под ним вытащат за
## ночь не больше PAIL_LOCK_LOSS, сетевой налётчик — не больше NeighborFair.RAID_LOCK_MAX. Хозяину и
## работникам замок не мешает. Луч каждый считает у себя, в сеть замок не ходит.
var locked: bool = false
var _lock_now: bool = false
## В какую ночь тень таскала рыбок из-под замка: утренняя строка скажет, что он помог.
var _lock_day: int = -1
## Чем прогнать тень-воровку — словами того, что хозяин сейчас может сделать (#1516). Птичке импульс
## недоступен, зато клякса сверху гонит воровку (BirdSplash._react, ADR-025 § 12); остальным —
## импульс, сирена, взрывная волна заряда (Blast.wave) и звон сторожа.
const ROB_HINT: String = "Тень таскает рыбки из копилки! Прогони её — импульсом, сиреной, взрывом или звоном сторожа, — и она их бросит."   # i18n: таблица
const ROB_HINT_BIRD: String = "Тень таскает рыбки из копилки! Плюхни на неё сверху — и она их бросит."   # i18n: таблица
## В какую смену хозяину-птичке уже сказано про плюх: не чаще раза за ночь.
var _bird_told_day: int = -1
## Уровень копилки, 1…PAIL_REACH.size(): чем выше, тем шире зона (reach). Растёт, когда в
## неё вкладывают ещё одну копилку (grow); снял — вложенные копилки вернутся в рюкзак.
var level: int = 1
## Зона: клетка → шагов до неё от копилки. Считается по требованию (zone) и помнится, пока
## мир вокруг не изменился: _zone_key — уровень, счёт World.solid_rev и кадр расчёта.
var _zone: Dictionary = {}
var _zone_key: Array = []
## Нарисована ли сейчас зона копилки (_zone_wanted).
var _zone_on: bool = false
## Сколько секунд курсор стоит на копилке и сколько ещё держать зону после него.
var _zone_hover: float = 0.0
var _zone_t: float = 0.0
## Слой зоны: выше построек и работников, иначе подпись прячется за соседним сундуком. И с
## какой зоной он нарисован (зона изменилась — перерисовать).
var _zone_layer: Node2D = null
var _zone_drawn: Array = []


func _init() -> void:
	kind = "Pail"
	z_index = 3
	beam_passer = true   # луч доходит до beam_pass; насквозь не идёт
	beam_logic = true    # и тонкий луч огонька


func owned_by(uid: int) -> bool:
	if owner_uid < 0:
		return true
	return owner_uid == uid or (Net.is_client() and owner_uid == Chest.owner_tag(uid))


func is_owner(hero) -> bool:
	var uid: int = WormPets.uid_of(hero)
	if owner_uid == uid:
		return true
	if owner_uid == 0 and WormPets.is_local(hero):
		owner_uid = uid
		return true
	return false


func mine(hero) -> bool:
	if owner_uid < 0:
		return true
	return is_owner(hero) if Net.is_authority() else owned_by(WormPets.uid_of(hero))


func stamp(hero) -> void:
	owner_uid = WormPets.uid_of(hero)
	owner_nick = String(hero.get("nick")) if hero != null and hero.get("nick") != null else ""
	# Поставил свой герой — зона на несколько секунд: видно, что в неё попало (на телефоне
	# призрака под пальцем нет, и это единственный показ зоны при постановке).
	if WormPets.is_local(hero):
		_zone_t = ZONE_FLASH


func room() -> int:
	return maxi(0, Balance.PAIL_CAP - fish)


## Датчику вплотную (ADR-036): «ЯЩИК» — копилка полна, «ПУСТО» — в казне не хватает на смену всем.
func sense_full() -> bool:
	return room() == 0


func sense_low() -> bool:
	var mouths: int = workers_near()
	return mouths > 0 and treasury(owner_uid) < mouths * Balance.WORKER_PAY


## Положить n рыбок (хост). Возвращает, сколько легло.
func put(n: int, from_mail: bool = false) -> int:
	var take: int = clampi(n, 0, room())
	if take > 0:
		fish += take
		if from_mail:
			mail_fish += take
		queue_redraw()
	return take


## Работник берёт n рыбок (хост). false — столько нет.
func take(n: int) -> bool:
	if n <= 0 or fish < n:
		return false
	fish -= n
	mail_fish = mini(mail_fish, fish)
	queue_redraw()
	return true


# ------------------------------------------------------------------ НОЧЬ И ТЕНИ
## Ночью тень (не та, что боится света) тянется к копилке и вытаскивает по рыбке. За ночь из
## одной копилки — не больше PAIL_NIGHT_LOSS. Прогонишь тень сиреной, звоном сторожа или
## рассеешь — она бросит рыбки, и они вернутся. (Phantom._shade_tick, docs/workers.md § 8.)

func _robbed_now() -> int:
	return robbed if robbed_day == Game.day_number else 0


## Сколько рыбок тени могут вытащить за эту ночь: под замком — меньше.
func night_loss() -> int:
	return Balance.PAIL_LOCK_LOSS if locked else Balance.PAIL_NIGHT_LOSS


func beam_reset_inputs() -> void:
	if locked != _lock_now:
		locked = _lock_now
		queue_redraw()
	_lock_now = false


## Замок — только чистый красный: зелёный и белый здесь ничего не значат, жёлтый — тоже.
func beam_pass(_in_dir: int, color: int) -> Array:
	if (color & 7) == Beams.R:
		_lock_now = true
	return []


## Видна ли зона копилки герою этого экрана. Не всегда — только когда он хочет её видеть
## («зону надо видеть не всегда, чтоб не мешала», владелец, декабрь 2026):
##  * копилка в лапе — выбирает, куда поставить следующую, и видит зоны всех, что стоят;
##  * курсор на копилке (на телефоне — последнее касание мира) — её зона, и ещё немного после;
##  * копилку только что поставил (stamp) или вырастил (grow) он сам.
func _zone_wanted(delta: float) -> bool:
	var me = Game.player
	if me == null or not is_instance_valid(me) or has_meta("icon") or not is_inside_tree():
		_zone_hover = 0.0
		_zone_t = 0.0
		return false
	_zone_t = maxf(0.0, _zone_t - delta)
	if me.get("building_cell") == cell:
		_zone_hover += delta
		if _zone_hover >= ZONE_DWELL:
			_zone_t = maxf(_zone_t, ZONE_LINGER_TOUCH if UI.touch_on else ZONE_LINGER)
	else:
		_zone_hover = 0.0
	if _zone_t > 0.0:
		return true
	var inv = me.get("inv")
	if inv == null:
		return false
	# Чужие копилки свои места не накроют: с копилкой в лапе горят зоны только своей казны.
	var st: ItemStack = inv.selected_stack()
	return st != null and not st.is_empty() and st.id == IDs.I.FISH_PAIL and mine(me)


## Утро после кражи (хост): хозяину — сколько унесли и как это остановить.
func _process(delta: float) -> void:
	super(delta)
	_flag_t -= delta
	if _flag_t <= 0.0:
		_flag_t = FLAG_CHECK
		var runs: Array = flag_runs()
		var won: int = Game.fair.flags_of(owner_uid)
		if runs != _flag_runs or won != wins:
			_flag_runs = runs
			wins = won
			queue_redraw()
	var show: bool = _zone_wanted(delta)
	if show != _zone_on:
		_zone_on = show
		_show_zone(show)
	# Пока зона на экране, она следит за миром: пробили стену — потекла дальше.
	if _zone_on and _zone_layer != null:
		zone()
		if _zone_key != _zone_drawn:
			_zone_drawn = _zone_key.duplicate()
			_zone_layer.queue_redraw()
	if robbed > 0 and robbed_day >= 0 and robbed_day < Game.day_number and Net.is_authority():
		var held: bool = _lock_day == robbed_day and robbed == Balance.PAIL_LOCK_LOSS
		_tell_owner(Tr.pack("Ночью тени унесли из копилки %s. Замок не дал взять больше.", [fishes_word(robbed)]) if held
				else Tr.pack("Ночью тени унесли из копилки %s. Поможет пост сторожа или красный луч на копилку.", [fishes_word(robbed)]),
				Color(1.0, 0.8, 0.6))
		robbed = 0


## Флаг хозяйства: полоски наряда хозяйства хозяина (Atelier.runs); пусто — флага нет. Ничья
## копилка флага не несёт.
func flag_runs() -> Array:
	return Workers.crew_of(self) if owner_uid >= 0 else []


## Есть ли тени что тащить: ночь, рыбки есть, ночной предел не выбран — и хозяин в игре
## (на сервере копилку того, кто вышел, тени не трогают: защитить её некому).
func can_be_robbed() -> bool:
	return fish > 0 and Game.is_night() and _robbed_now() < night_loss() and _owner_hero() != null


## Тень вытащила рыбку (хост). false — тащить нечего.
func rob() -> bool:
	if not Net.is_authority() or not can_be_robbed():
		return false
	var first: bool = _robbed_now() == 0
	robbed = _robbed_now() + 1
	robbed_day = Game.day_number
	if locked:
		_lock_day = robbed_day
	fish -= 1
	mail_fish = mini(mail_fish, fish)
	Farm.note(owner_uid, "lost", 1)
	Sfx.play_at("pickup", global_position, -10.0, 0.6)
	# Птичкой хозяин мог стать и после первой кражи: про плюх ему говорим один раз за ночь.
	var bird: bool = _owner_splashes()
	if first or (bird and _bird_told_day != Game.day_number):
		if bird:
			_bird_told_day = Game.day_number
		_tell_owner(ROB_HINT_BIRD if bird else ROB_HINT, Color(1.0, 0.75, 0.55))
	queue_redraw()
	return true


## Хозяин сейчас птичка, которой доступен плюх (одиночная игра, Player.bird_splash_mode).
func _owner_splashes() -> bool:
	var h: Node2D = _owner_hero()
	return h != null and h.has_method("bird_splash_mode") and h.bird_splash_mode()


## Тень бросила n рыбок (хост): обратно в копилку, что не влезло — хозяину в кошелёк.
func give_back(n: int) -> void:
	if not Net.is_authority() or n <= 0:
		return
	var got: int = put(n)
	if got < n:
		Game.give_fish(_owner_hero(), n - got, "", 0, "back")
	robbed = maxi(0, _robbed_now() - n)
	Farm.note(owner_uid, "lost", -n)
	Sfx.play_at("coin", global_position, -8.0, 1.2)
	_tell_owner(Tr.pack("Тень бросила рыбки: %s — снова в копилке.", [fishes_word(n)]) if got >= n
			else Tr.pack("Тень бросила рыбки: %s — тебе в кошелёк.", [fishes_word(n)]), Color(0.75, 1.0, 0.7))


## Герой-хозяин копилки, если он в игре (null — нет).
func _owner_hero() -> Node2D:
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h != null and is_instance_valid(h) and owner_uid >= 0 and is_owner(h):
			return h
	return null


func _tell_owner(text: String, color: Color) -> void:
	var h: Node2D = _owner_hero()
	if h != null and h.has_method("tell"):
		h.tell(text, color)


## Хост принимает целый вклад. При отказе клиент отменяет только собственное
## списание. Начислять «сдачу» по переданному числу нельзя.
func deposit(p, n: int) -> bool:
	if n <= 0 or n > Balance.PAIL_STEP or n > room() or not is_owner(p):
		return false
	return put(n) == n


func net_cmd(p, act: int, _arg: int) -> String:
	if act == ACT_GROW and is_owner(p):
		return grow(p)
	return ""


# ------------------------------------------------------------------ ОБЩАЯ КАЗНА

## Копилки хозяина uid — его казна (ничья копилка — общая, как ничьё рабочее место). У клиента
## в owner_uid построек — метка хоста: сравнивать можно только постройку с постройкой. Список
## копилок мира помнит Workers.pails: о зонах спрашивают часто, а перебор всех построек
## большого мира стоит больше миллисекунды.
static func of_owner(uid: int) -> Array:
	var out: Array = []
	for m in Workers.pails():
		if not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		var p: FishPail = m
		if (p.owner_uid < 0 and Game.fair.sites.bot_id(uid) == 0) or uid < 0 or p.owner_uid == uid:
			out.append(p)
	return out


## Сколько рыбок в казне хозяина uid: во всех его копилках.
static func treasury(uid: int) -> int:
	var n: int = 0
	for p in of_owner(uid):
		n += (p as FishPail).fish
	return n


## Работник берёт n рыбок из казны хозяина uid (хост): из копилки near, в чьей зоне стоит его
## место, а если там столько нет — из самой полной копилки хозяина. false — в казне пусто.
static func pay(near: FishPail, uid: int, n: int) -> bool:
	if near != null and near.take(n):
		return true
	var best: FishPail = null
	for m in of_owner(uid):
		var p: FishPail = m
		if p.fish >= n and (best == null or p.fish > best.fish):
			best = p
	return best != null and best.take(n)


## Плата n рыбок из казны хозяина uid частями (хост): сначала из самой полной копилки. false — в
## казне меньше n, и тогда не взято ничего.
static func pay_all(uid: int, n: int) -> bool:
	if n <= 0 or treasury(uid) < n:
		return false
	var all: Array = of_owner(uid)
	all.sort_custom(func(a, b) -> bool: return int(a.fish) > int(b.fish))
	var left: int = n
	for m in all:
		var part: int = mini(left, (m as FishPail).fish)
		if part > 0 and (m as FishPail).take(part):
			left -= part
	return left == 0


## Копилка хозяина uid, в зоне которой стоит клетка c: ближняя (по шагам) с рыбкой на смену,
## а если все пусты — ближняя пустая. null — клетка вне зон его копилок.
static func zone_of(c: Vector2i, uid: int) -> FishPail:
	var best: FishPail = null
	var best_d: int = 1 << 30
	for m in of_owner(uid):
		var p: FishPail = m
		if not p.covers(c):
			continue
		# С рыбкой — лучше пустой; среди равных — ближняя.
		var d: int = int(p.zone()[c]) + (0 if p.fish >= Balance.WORKER_PAY else 100000)
		if d < best_d:
			best_d = d
			best = p
	return best


## Сколько рыбок ещё влезет в казну хозяина uid: во все его копилки.
static func room_of(uid: int) -> int:
	var n: int = 0
	for p in of_owner(uid):
		n += (p as FishPail).room()
	return n


## Выручка — в казну хозяина uid (хост): в копилку near, в чьей зоне стоит место, а что не
## влезло — в другие его копилки, с самой пустой. Возвращает, сколько рыбок легло: остаток
## идёт хозяину в кошелёк. Место вне зон копилок (near == null) в казну не кладёт.
static func bank(near: FishPail, uid: int, n: int, from_mail: bool = false) -> int:
	if near == null or n <= 0:
		return 0
	var left: int = n - near.put(n, from_mail)
	if left <= 0:
		return n
	var rest: Array = of_owner(uid)
	# Порядок один у всех: рыбок меньше — раньше, равные — слева направо, сверху вниз.
	rest.sort_custom(func(a, b) -> bool:
		if int(a.fish) != int(b.fish):
			return int(a.fish) < int(b.fish)
		var ca: Vector2i = a.cell
		var cb: Vector2i = b.cell
		return ca.x < cb.x or (ca.x == cb.x and ca.y < cb.y))
	for m in rest:
		if left <= 0:
			break
		left -= (m as FishPail).put(left, from_mail)
	return n - left


## «копилка полна» — а когда копилок у хозяина uid несколько, «копилки полны»: выручка
## ложится в любую, и ждать приходится, только когда места нет ни в одной.
static func full_text(uid: int) -> String:
	return Tr.shown(full_word(uid))


## То же словом для Tr.pack.
static func full_word(uid: int) -> String:
	return Tr.word("копилки полны") if of_owner(uid).size() > 1 else Tr.word("копилка полна")


# ------------------------------------------------------------------ ЗОНА ТЕЧЁТ ПО КЛЕТКАМ

## Сколько уровней у копилки.
static func max_level() -> int:
	return Balance.PAIL_REACH.size()


## На сколько шагов по клеткам тянется зона копилки уровня lv.
static func reach_of(lv: int) -> int:
	return int(Balance.PAIL_REACH[clampi(lv, 1, max_level()) - 1])


func reach() -> int:
	return reach_of(level)


## «1 шаг», «22 шага», «12 шагов».
static func steps_text(n: int) -> String:
	return "%d %s" % [n, Lore._plural(n, PackedStringArray(["шаг", "шага", "шагов"]))]


## То же для Tr.pack: число и слово по числу выберет тот, кому строку покажут.
static func steps_word(n: int) -> String:
	return Tr.join([n, Tr.plural(n, ["шаг", "шага", "шагов"])], " ")


## Течёт ли зона сквозь тайл t: сквозь всё нетвёрдое (воздух, вода, заросли; постройки стоят в
## таких же клетках) и сквозь двери. Закрытая дверь зону не режет: иначе хозяйство за дверью
## на луче выпадало бы из зоны на ночь, вместе с замком.
static func zone_passable(t: int) -> bool:
	return not DB.tile_solid(t) or t == IDs.T.DOOR or t == IDs.T.LIGHT_DOOR or t == IDs.T.AIRLOCK


## Зона от клетки from на steps шагов: клетка → шагов до неё. Шаг — на соседнюю клетку по
## стороне (не наискосок: в щель между двумя углами зона не протекает). Поиск в ширину;
## считают и хост, и клиент — мир у них один, зона выходит одинаковой. Учебный двор
## даёт свою карту, ничего не меняя в World.
static func flood(from: Vector2i, steps: int, tile_at: Callable = Callable()) -> Dictionary:
	var local_map: bool = tile_at.is_valid()
	var dist: Dictionary = {from: 0}
	var queue: Array[Vector2i] = [from]
	var head: int = 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		var d: int = int(dist[c])
		if d >= steps:
			continue
		for s in SIDES:
			var n: Vector2i = c + s
			if dist.has(n):
				continue
			var tile: int = int(tile_at.call(n)) if local_map else World.get_tile_v(n)
			if not zone_passable(tile):
				continue
			dist[n] = d + 1
			queue.append(n)
	return dist


## Зона этой копилки: клетка → шагов до неё. Помнится, пока уровень тот же и в мире не менялась
## твёрдость клеток (World.solid_rev); на всякий случай считается заново раз в ZONE_KEEP кадров.
func zone() -> Dictionary:
	var frame: int = Engine.get_physics_frames()
	if _zone_key.size() == 4 and int(_zone_key[0]) == level and int(_zone_key[1]) == World.solid_rev \
			and _zone_key[2] == cell and frame >= int(_zone_key[3]) and frame - int(_zone_key[3]) < ZONE_KEEP:
		return _zone
	_zone = flood(cell, reach())
	_zone_key = [level, World.solid_rev, cell, frame]
	return _zone


## Стоит ли клетка c в зоне этой копилки.
func covers(c: Vector2i) -> bool:
	var dc: Vector2i = c - cell
	if absi(dc.x) + absi(dc.y) > reach():
		return false   # по прямой дальше, чем шагов в зоне: и считать нечего
	return zone().has(c)


## Зона, которую даст новая копилка в клетке c (призрак под курсором, BuildFx): помнится, пока
## курсор на той же клетке и мир не менялся.
static var _preview: Dictionary = {}
static var _preview_key: Array = []


static func preview(c: Vector2i) -> Dictionary:
	var key: Array = [c, World.solid_rev]
	if key != _preview_key:
		_preview_key = key
		_preview = flood(c, reach_of(1)) if zone_passable(World.get_tile_v(c)) else {}
	return _preview


## Вложить в копилку ещё одну — из рюкзака героя p (хост и одиночная): уровень выше, зона
## шире. Возвращает строку герою ("" — не его копилка).
func grow(p) -> String:
	if p == null or not is_instance_valid(p) or not is_owner(p):
		return ""
	# Ответ — ключ или Tr.pack: вырастить копилку просит и герой клиента (InvOp.NEURON).
	if level >= max_level():
		return Tr.pack("Копилка уже самая большая: зона — %s.", [steps_word(reach())])
	var inv = p.get("inv")
	if inv == null or not inv.remove_id(IDs.I.FISH_PAIL, 1):
		return "Чтобы вырастить копилку, вложи в неё ещё одну: копилка в лапе и E."   # i18n: таблица — ключ, переводит показ
	level += 1
	_zone_key = []
	queue_redraw()
	if WormPets.is_local(p):
		_zone_t = ZONE_FLASH
	Sfx.play_at("coin", global_position, -6.0, 1.3)
	return Tr.pack("Копилка выросла: уровень %d из %d, зона — %s.", [level, max_level(), steps_word(reach())])


## Сколько работников хозяина кормится из казны: те, чьи места стоят в зоне его копилок.
func workers_near() -> int:
	var pails: Array = of_owner(owner_uid)
	var n: int = 0
	for m in Workers.places():
		var w: Workplace = m
		if w.worker <= 0 or (owner_uid >= 0 and w.owner_uid >= 0 and w.owner_uid != owner_uid):
			continue
		for p in pails:
			if (p as FishPail).covers(w.cell):
				n += 1
				break
	return n


## «1 рыбка», «3 рыбки», «5 рыбок».
static func fishes(n: int) -> String:
	return "%d %s" % [n, Lore._plural(n, PackedStringArray(["рыбка", "рыбки", "рыбок"]))]


## То же для Tr.pack: число и слово по числу выберет тот, кому строку покажут.
static func fishes_word(n: int) -> String:
	return Tr.join([n, Tr.plural(n, ["рыбка", "рыбки", "рыбок"])], " ")


## «на 1 смену», «на 3 смены», «на 5 смен».
static func shifts(n: int) -> String:
	return "%d %s" % [n, Lore._plural(n, PackedStringArray(["смену", "смены", "смен"]))]


## На сколько смен казны хватит работникам хозяина: 0 — на смену мало, −1 — работников в
## зонах копилок нет. n — рыбок в этой копилке (после взноса, который хост ещё не подтвердил,
## клиент знает больше, чем написано в копилке): остальные копилки казны прибавляются сами.
func shifts_left(n: int) -> int:
	var workers: int = workers_near()
	if workers <= 0:
		return -1
	return int((treasury(owner_uid) - fish + n) / (workers * Balance.WORKER_PAY))


## То же коротко, для подсказки: «на 4 смены», «на смену мало», «работников нет».
func lasts(n: int) -> String:
	var left: int = shifts_left(n)
	if left < 0:
		return tr("работников нет")
	return tr("на %s") % shifts(left) if left > 0 else tr("на смену мало")


## И фразой, для строки герою, который положил рыбки. Копилок несколько — называет казну:
## рыбки из любой копилки идут всем работникам хозяйства.
func lasts_line(n: int) -> String:
	var left: int = shifts_left(n)
	var pool: String = ""
	if of_owner(owner_uid).size() > 1:
		pool = tr("В казне %s: копилки общие. ") % fishes(treasury(owner_uid) - fish + n)
	if left < 0:
		return pool + tr("Работников в зоне копилок пока нет.")
	return pool + (tr("Работникам хватит на %s.") % shifts(left) if left > 0 else tr("Работникам на смену пока мало."))


## Плашка ПК вмещает около 60 знаков вместе с « · [X] — забрать» (сценарий workers). «На
## сколько смен» — по всей казне: у каждой копилки хозяина это число одно.
func logic_hint() -> String:
	# Копилка в лапе у хозяина: E вложит её в эту — уровень выше, зона шире.
	var me = Game.player
	if me != null and is_instance_valid(me) and me.get("inv") != null \
			and int(me.inv.selected_stack().id) == IDs.I.FISH_PAIL and mine(me):
		if level >= max_level():
			return tr("Копилка самая большая: зона — %s") % steps_text(reach())
		return tr("[E] — вложить копилку: зона %d → %s") % [reach(), steps_text(reach_of(level + 1))]
	if fish >= Balance.PAIL_CAP:
		return tr("Копилка полна: %s, %s") % [fishes(fish), lasts(fish)]
	if locked:
		return tr("Копилка под замком · [E] — положить: %d из %d") % [fish, Balance.PAIL_CAP]
	return tr("[E] — положить рыбки: %d из %d, %s") % [fish, Balance.PAIL_CAP, lasts(fish)]


## Чужую копилку не забрать: у хоста её снимает и прокси клиента, а не только свой герой.
func pickup_denied_for(hero) -> String:
	if owner_uid >= 0 and hero != null and is_instance_valid(hero) and not mine(hero):
		return Tr.pack("Это копилка котика %s", [owner_nick if owner_nick != "" else Tr.word("другого игрока")])
	return super(hero)


func _return_fish(hero) -> void:
	if mail_fish > 0:
		Game.cash_out(hero, mail_fish, "mail_%d" % owner_uid)
	if fish > mail_fish:
		Game.cash_out(hero, fish - mail_fish, "pail_%d" % NetCodec.cell_idx(cell))
	mail_fish = 0


## Ничью копилку снимает герой hero (хост): рыбки из неё — ему. Так забирают копилку ушедшего
## хозяина, когда его хозяйство стало общим (NetLapse); у своей рыбки идут хозяину (_on_destroyed).
func loot(hero) -> void:
	if owner_uid < 0 and fish > 0 and Net.is_authority():
		_return_fish(hero)
		fish = 0


func _on_destroyed() -> void:
	# Рыбки — хозяину в кошелёк (он в игре: чужую копилку не снять).
	if fish > 0 and Net.is_authority():
		var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
		for h in heroes:
			if h != null and is_instance_valid(h) and is_owner(h):
				_return_fish(h)
				break
	fish = 0
	super()


func _draw() -> void:
	Game.fair.sites.draw_sign(self)
	# Кошка-копилка: ушки, прорезь на макушке, красный ошейник с бубенчиком. Из прорези
	# торчит рыбий хвост — чем больше рыбок, тем выше.
	for s in [-1.0, 1.0]:
		# Ушко: три ступеньки к кончику, внутри розовое (s — сторона; рисунок зеркален
		# относительно середины между клетками −1 и 0).
		var x0: float = -6.0 if s < 0.0 else 2.0
		var tip: float = -5.0 if s < 0.0 else 4.0
		draw_rect(Rect2(x0, -5.0, 4.0, 2.0), C_BODY_D)
		draw_rect(Rect2(tip - 1.0, -6.0, 3.0, 1.0), C_BODY_D)
		draw_rect(Rect2(tip, -7.0, 1.0, 1.0), C_BODY_D)
		draw_rect(Rect2(tip, -6.0, 1.0, 2.0), C_EAR)
	draw_rect(Rect2(-6.0, -3.0, 12.0, 11.0), C_BODY_D)
	draw_rect(Rect2(-5.0, -3.0, 10.0, 10.0), C_BODY)
	draw_rect(Rect2(-5.0, -3.0, 1.0, 10.0), C_BODY_HI)
	draw_rect(Rect2(-2.0, -3.0, 4.0, 1.0), C_SLOT)
	draw_rect(Rect2(-3.0, 0.0, 1.0, 2.0), C_SLOT)
	draw_rect(Rect2(2.0, 0.0, 1.0, 2.0), C_SLOT)
	draw_rect(Rect2(-1.0, 2.0, 2.0, 1.0), C_EAR)
	draw_rect(Rect2(-5.0, 4.0, 10.0, 1.0), C_COLLAR)
	# Бубенчиков на ошейнике — по уровню копилки: выросшую видно издали.
	var bells: int = 1 if has_meta("icon") else clampi(level, 1, 3)
	for i in bells:
		draw_rect(Rect2(roundf(-1.0 + (float(i) - float(bells - 1) * 0.5) * 3.0), 5.0, 2.0, 2.0), C_BELL)
	var level: int = 3 if has_meta("icon") else clampi(int(ceil(float(fish) / 8.0)), 0, 4) if fish > 0 else 0
	if level > 0:
		var top: float = -3.0 - float(level)
		draw_rect(Rect2(-2.0, top, 1.0, 1.0), C_FISH_D)
		draw_rect(Rect2(1.0, top, 1.0, 1.0), C_FISH_D)
		if level > 1:
			draw_rect(Rect2(-2.0, top + 1.0, 4.0, float(level) - 1.0), C_FISH)
	# Замок под красным лучом: дужка и корпус на мордочке, под прорезью. Корпус — точного цвета
	# луча (он в Emission.glow_colors): замок нужен ночью, и ночью он не тускнеет.
	if locked and not has_meta("icon"):
		draw_rect(Rect2(-2.0, -2.0, 4.0, 1.0), C_SLOT)
		draw_rect(Rect2(-2.0, -1.0, 1.0, 1.0), C_SLOT)
		draw_rect(Rect2(1.0, -1.0, 1.0, 1.0), C_SLOT)
		draw_rect(Rect2(-3.0, 0.0, 6.0, 4.0), C_SLOT)
		draw_rect(Rect2(-2.0, 0.0, 4.0, 3.0), Beams.COLOR[Beams.R])
		draw_rect(Rect2(-1.0, 1.0, 2.0, 1.0), C_SLOT)
	if not has_meta("icon") and not _flag_runs.is_empty():
		draw_flag(self, Vector2.ZERO, _flag_runs)
	# Флажки побед хозяина; у ботов они на вывеске двора (FairYards.draw_sign).
	if not has_meta("icon") and wins > 0 and not Game.fair.sites.has_sign(cell):
		draw_wins(self, WINS_AT, wins, WINS_SHOWN, 1.0, 8)


## Флаг хозяйства в точке at (середина клетки копилки): древко справа от копилки, шарик на
## макушке, полотнище в тёмной кайме — ткань и вышитый на ней наряд хозяйства.
static func draw_flag(canvas: CanvasItem, at: Vector2, runs: Array) -> void:
	var o: Vector2 = at + FLAG_AT
	canvas.draw_rect(Rect2(o.x - 1.0, o.y - 2.0, 1.0, 8.0 - o.y + 2.0 + at.y), C_POLE)
	canvas.draw_rect(Rect2(o.x - 1.0, o.y - 3.0, 1.0, 1.0), C_BELL)
	canvas.draw_rect(Rect2(o.x, o.y - 1.0, float(Atelier.W) + 1.0, float(Atelier.H) + 2.0), C_FLAG_EDGE)
	canvas.draw_rect(Rect2(o.x, o.y, float(Atelier.W), float(Atelier.H)), C_CLOTH)
	for run in runs:
		canvas.draw_rect(Rect2(o.x + float(run[0]), o.y + float(run[1]), float(run[2]), 1.0), Atelier.PALETTE[int(run[3]) & 15])


## Ряд флажков побед: at — середина ряда у оснований древков, s — размер пикселя рисунка (у копилки
## 1, на вывеске 2). Вымпел — треугольник остриём вправо на древке с шариком. Флажков не больше
## most — столько вымпелов; больше — на один вымпел меньше и слева число всех («×7») на тёмной
## плашке. centre_group — по at встаёт середина всего ряда с числом (на вывеске он так не вылезает
## за рейку), иначе вымпелы стоят на месте, а число — левее.
static func draw_wins(canvas: CanvasItem, at: Vector2, n: int, most: int, s: float, font_size: int,
		centre_group: bool = false) -> void:
	var counted: bool = n > most
	var shown: int = most - 1 if counted else n
	var step: float = WINS_STEP * s
	var pole: float = 9.0 * s
	var font: Font = ThemeDB.fallback_font
	var label: String = "×%d" % n
	var width: float = ceilf(font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x) if counted else 0.0
	var x0: float = roundf(at.x - float(shown - 1) * step * 0.5 - 3.0 * s)
	if counted and centre_group:
		var total: float = float(shown - 1) * step + 11.0 * s + width
		x0 = roundf(at.x - total * 0.5 + 5.0 * s + width)
	for i in shown:
		var x: float = x0 + float(i) * step
		canvas.draw_rect(Rect2(x, at.y - pole, s, pole), C_POLE)
		canvas.draw_rect(Rect2(x, at.y - pole - s, s, s), C_BELL)
		for row in PENNANT_ROWS.size():
			canvas.draw_rect(Rect2(x + s, at.y - pole + float(row) * s, float(PENNANT_ROWS[row]) * s, s),
					C_PENNANT_HI if row < 2 else C_PENNANT)
	if counted:
		# Число — на тёмной плашке, как надпись вывески: на светлом небе одни буквы не читались.
		var spot := Vector2(x0 - 3.0 * s - width, at.y - 3.0 * s)
		var top: float = spot.y - ceilf(font.get_ascent(font_size))
		canvas.draw_rect(Rect2(spot.x - 2.0 * s, top - s, width + 4.0 * s, ceilf(font.get_height(font_size)) + s), C_WINS_PLATE)
		canvas.draw_string(font, spot, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, C_CLOTH)


## Показать или убрать зону. Слой заводится при первом показе: у копилки, чью зону ни разу
## не смотрели, лишнего узла нет.
func _show_zone(on: bool) -> void:
	if on and _zone_layer == null:
		_zone_layer = Node2D.new()
		_zone_layer.z_index = ZONE_Z
		_zone_layer.draw.connect(_draw_zone_layer)
		add_child(_zone_layer)
	if _zone_layer != null:
		_zone_layer.visible = on


func _draw_zone_layer() -> void:
	if PixelCanvas.can_draw():
		draw_zone(_zone_layer, Vector2.ZERO, zone_shapes(zone(), cell), C_BELL, zone_label())


## Подпись зоны над копилкой: «зона: 12 шагов», у выросшей — с уровнем.
func zone_label() -> String:
	var text: String = tr("зона: %s") % steps_text(reach())
	return text if level <= 1 else tr("%s · уровень %d") % [text, level]


## Что рисовать для зоны zone копилки в клетке origin, px от середины этой клетки. "fill" —
## полосы клеток по рядам; "rim" — стороны клеток, где зона кончилась, потому что кончились
## шаги (пары точек); "wall" — где она упёрлась в твёрдое.
static func zone_shapes(zone: Dictionary, origin: Vector2i) -> Dictionary:
	var t: float = float(World.TILE)
	var rows: Dictionary = {}
	for c in zone:
		var cc: Vector2i = c
		if not rows.has(cc.y):
			rows[cc.y] = []
		(rows[cc.y] as Array).append(cc.x)
	var fill: Array[Rect2] = []
	for y in rows:
		var xs: Array = rows[y]
		xs.sort()
		var x0: int = int(xs[0])
		var prev: int = x0
		for i in range(1, xs.size() + 1):
			# За последней клеткой ряда — мнимая, не соседняя: она закрывает последнюю полосу.
			var x: int = int(xs[i]) if i < xs.size() else prev + 2
			if x != prev + 1:
				fill.append(Rect2((float(x0 - origin.x) - 0.5) * t, (float(int(y) - origin.y) - 0.5) * t,
						float(prev - x0 + 1) * t, t))
				x0 = x
			prev = x
	var rim: PackedVector2Array = PackedVector2Array()
	var wall: PackedVector2Array = PackedVector2Array()
	for c in zone:
		var cc: Vector2i = c
		# Левый верхний угол клетки.
		var o: Vector2 = (Vector2(cc - origin) - Vector2(0.5, 0.5)) * t
		for s in SIDES:
			var n: Vector2i = cc + s
			if zone.has(n):
				continue
			var a: Vector2 = o
			var b: Vector2 = o + Vector2(t, 0.0)
			if s.x > 0:
				a = o + Vector2(t, 0.0)
				b = o + Vector2(t, t)
			elif s.x < 0:
				b = o + Vector2(0.0, t)
			elif s.y > 0:
				a = o + Vector2(0.0, t)
				b = o + Vector2(t, t)
			if zone_passable(World.get_tile_v(n)):
				rim.append(a)
				rim.append(b)
			else:
				wall.append(a)
				wall.append(b)
	return {"fill": fill, "rim": rim, "wall": wall}


## Зона копилки на экране: клетки зоны чуть подсвечены, там, где кончились шаги, — штрихи по
## сторонам клеток, вдоль стен — тонкая линия. Рисуют её и стоящая копилка, и призрак копилки
## под курсором (BuildFx, без подписи). c — середина клетки копилки на canvas, shapes —
## zone_shapes, label — подпись над копилкой ("" — без неё).
static func draw_zone(canvas: CanvasItem, c: Vector2, shapes: Dictionary, col: Color, label: String = "") -> void:
	var ink: Color = Color(col, 0.95)
	var shade: Color = Color(C_SLOT, 0.5)
	for r in shapes["fill"]:
		canvas.draw_rect(Rect2(c + (r as Rect2).position, (r as Rect2).size), Color(col, 0.17))
	var wall: PackedVector2Array = shapes["wall"]
	for i in range(0, wall.size(), 2):
		canvas.draw_line(c + wall[i], c + wall[i + 1], Color(col, 0.45), 1.0)
	var rim: PackedVector2Array = shapes["rim"]
	for i in range(0, rim.size(), 2):
		var a: Vector2 = c + rim[i]
		var b: Vector2 = c + rim[i + 1]
		# Штрих короче стороны клетки: край зоны — пунктир по клеткам. Под ним тёмная тень:
		# видно и на песке, и на тёмной породе.
		var cut: Vector2 = (b - a).normalized() * 3.0
		canvas.draw_line(a + cut + Vector2.ONE, b - cut + Vector2.ONE, shade, 1.0)
		canvas.draw_line(a + cut, b - cut, ink, 1.0)
	if label == "":
		return
	var font: Font = ThemeDB.fallback_font
	var lw: float = ceilf(font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x)
	# Выше клавиши «E», которую HUD рисует над постройкой под прицелом.
	var at: Vector2 = (c + Vector2(-(lw + 6.0) * 0.5, -44.0)).round()
	canvas.draw_rect(Rect2(at, Vector2(lw + 6.0, 11.0)), Color(0.12, 0.09, 0.14, 0.8))
	canvas.draw_string(font, at + Vector2(3.0, 9.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, ink)


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["fish"] = fish
	if mail_fish > 0:
		d["mail_fish"] = mail_fish
	if level > 1:
		d["level"] = level
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
	d["owner_nick"] = owner_nick
	if robbed > 0:
		d["robbed"] = [robbed, robbed_day]
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	fish = clampi(int(d.get("fish", 0)), 0, Balance.PAIL_CAP)
	mail_fish = clampi(int(d.get("mail_fish", 0)), 0, fish)
	level = clampi(int(d.get("level", 1)), 1, max_level())
	_zone_key = []
	owner_uid = int(d.get("owner_uid", -1))
	owner_nick = String(d.get("owner_nick", "")).substr(0, 24)
	var rb = d.get("robbed")
	robbed = clampi(int(rb[0]), 0, Balance.PAIL_NIGHT_LOSS) if rb is Array and (rb as Array).size() >= 2 else 0
	robbed_day = int(rb[1]) if rb is Array and (rb as Array).size() >= 2 else -1
	queue_redraw()


## Хвост после базы: байт «рыбки и уровень» (младшие шесть бит — рыбок, PAIL_CAP ≤ 63;
## старшие два — уровень без единицы) · метка хозяина u16 (0xFFFF — ничьё).
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b[o] = clampi(fish, 0, NET_FISH_MASK) | (clampi(level - 1, 0, 3) << NET_LEVEL_SHIFT)
	b.encode_u16(o + 1, 0xFFFF if owner_uid < 0 else Chest.owner_tag(owner_uid))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	var got_fish: int = int(b[o]) & NET_FISH_MASK
	var got_level: int = clampi((int(b[o]) >> NET_LEVEL_SHIFT) + 1, 1, max_level())
	if got_fish != fish:
		fish = got_fish
		queue_redraw()
	var u: int = b.decode_u16(o + 1)
	owner_uid = -1 if u == 0xFFFF else u
	if got_level != level:
		# Копилка выросла (вложил её хозяин — у себя он увидит новую зону сразу).
		var grown: bool = got_level > level
		level = got_level
		_zone_key = []
		queue_redraw()
		if grown and Game.player != null and is_instance_valid(Game.player) and mine(Game.player):
			_zone_t = ZONE_FLASH
	return o + NET_TAIL

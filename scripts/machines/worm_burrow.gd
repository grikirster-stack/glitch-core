class_name WormBurrow
extends MachineBase
## Нора ручного червя (docs/worms.md). Дом одного червя: отсюда он уходит в рейс под
## землю и сюда возвращается с грузом. Пока червь в рейсе, в мире его нет — ни пути, ни
## строки в сети; дома он выглядывает из норы (рисует сама нора).
##
## Рейс: рядом (PET_LINK_CELLS) нужны кормушка с лакомством и ящик червя, где есть
## место. Червь съедает одно лакомство, уходит под землю и кладёт в ящик груз по образцу
## ящика. Нет еды — спит, не пропадает; нет ящика, он полон или образец червю не по
## зубам — ждёт.
##
## Рост: с PET_LEVEL_TRIPS рейсов червь второго и третьего уровня — носит больше.
## Снаряжение (E у норы с ним в лапе): Каменный зуб — рейсы в средние пещеры за железом,
## Кристальный бур — в глубину за кристаллами и серой; глубже — дольше (PET_TRIPS). Каждый
## PET_SCALE_EVERY-й рейс — чешуйка в ящик. Пирог из кормушки: PET_PIE_TRIPS рейсов груз
## больше и червь сторожит ящик от диких. Чешуйка в лапе у своей норы — украшение.
##
## Копатель (ADR-024, «Тени и червь»): они делят одни тоннели и не дружат. Червь дома (не в
## рейсе) шипит на копателя ближе PET_SCARE_R — «ШШ!», и тот бежит от норы, как от Мура.
##
## Червя, его рейсы и снаряжение хранит нора: сохранение и сеть — общим путём машин.
## Нору с червём не разобрать и не сломать; переезд — E по своей пустой норе («позвать»).
## Считает хост; клиент рисует по состоянию из net_state.

enum St { EMPTY, HOME, AWAY, SLEEP, WAIT }
## Почему червь не уходит в рейс (подсказка и значок над норой). ENOUGH — в ящике червя уже
## столько груза, сколько просили держать (RequestBox.keep): делать ничего не надо.
enum Why { NONE, NO_FEEDER, HUNGRY, NO_BOX, BOX_FULL, NO_GEAR, ENOUGH }

const C_EARTH: Color = Color("#8A6A50")
const C_EARTH_HI: Color = Color("#A8845F")
const C_EARTH_D: Color = Color("#5E4636")
const C_HOLE: Color = Color("#2A1E24")
const C_OUT: Color = Color("#2A1E24")
const C_HEART: Color = Color("#FF6A8A")
const C_STAR: Color = Color("#FFD84A")
const NET_TAIL: int = 9
## Флаги в девятом байте хвоста: червь шипит на копателя («ШШ!» у клиента).
const NF_HISS: int = 1
## Герою рядом с норой о копателе говорят раз в смену (как о Муре и тенях).
const SCARE_TELL_DIST: float = 240.0
const SCARE_TELL_GAP: float = 240.0

## Хозяин: uid профиля героя (одиночная игра — 0); -1 — ничья (поставлена не игроком).
## У клиента здесь метка хоста (Chest.owner_tag), как у сундука.
var owner_uid: int = -1
var owner_nick: String = ""
## Окрас хозяина (Avatar.CAT_COATS) — цвет бантика червя и флажка норы.
var coat: int = 0
var has_worm: bool = false
var name_i: int = 0
## Рейсов сделано: рост червя и мастерство хозяина.
var trips: int = 0
var state: int = St.EMPTY
var why: int = Why.NONE
## Что несёт из рейса.
var cargo_id: int = IDs.I.NONE
## Снаряжение червя: 0 — нет, 1 — Каменный зуб, 2 — Кристальный бур (слой рейса).
var gear: int = 0
## Сколько ещё рейсов действует пирог (груз больше, червь сторожит ящик).
var boost: int = 0
## Украшений норы (WormPets.DECOR по порядку).
var decor: int = 0
## Хост: до конца рейса или до следующей попытки уйти, с; сколько длится этот рейс.
var _timer: float = 0.0
var _trip: float = float(Balance.PET_TRIPS[0])
## Этот рейс — с пирогом.
var _rich: bool = false
## Сколько груза нести в этом рейсе, если ящик просит меньше целого (0 — целый груз).
var _load_cap: int = 0
## Слой текущего рейса (0 — верхний): по нему клиент считает, сколько рейсу осталось.
var trip_layer: int = 0
## Хост: E по пустой норе, когда у героя есть место для нового червя, — переспросить.
var _call_t: float = 0.0
var _t: float = 0.0
var _pet_t: float = 0.0
var _hungry_said: bool = false
## Хост: о каком снаряжении (слой) хозяину уже сказано, пока червь ждёт. −1 — не говорили.
var _gear_said: int = -1
## Копатель у норы: до следующего взгляда на теней и до следующего «ШШ!», с; сколько копателей
## червь отогнал (проверки); «ШШ!» над норой ещё столько секунд (у клиента — по флагу сети).
var _scare_scan: float = 0.0
var _scare_cd: float = 0.0
var burrowers_scared: int = 0
var _hiss_t: float = 0.0
## Кому из героев уже сказано о копателе: id героя → время забега (раз в SCARE_TELL_GAP).
static var _scare_told: Dictionary = {}


func _init() -> void:
	kind = "WormBurrow"
	z_index = 3


func has_time_animation() -> bool:
	return has_worm or _pet_t > 0.0 or _hiss_t > 0.0


func worm_name() -> String:
	return WormPets.worm_name(name_i)


## Кличка словом для Tr.pack (WormPets.worm_word).
func worm_word() -> String:
	return WormPets.worm_word(name_i)


## Уровень червя: 1, 2 или 3 (по рейсам).
func level() -> int:
	return WormPets.level_of(trips)


## Своя ли нора герою с таким uid (у клиента в owner_uid — метка хоста; ничья — своя всем).
func owned_by(uid: int) -> bool:
	if owner_uid < 0:
		return true
	return owner_uid == uid or (Net.is_client() and owner_uid == Chest.owner_tag(uid))


## Хозяин ли hero — для того, кто считает нору (хост, одиночная). Нора из одиночной игры
## (хозяин 0) — героя этого компьютера: в сетевой игре у него свой uid, и нора
## переписывается на него, иначе свой червь стал бы чужим.
func is_owner(hero) -> bool:
	var uid: int = WormPets.uid_of(hero)
	if owner_uid == uid:
		return true
	if owner_uid == 0 and WormPets.is_local(hero):
		owner_uid = uid
		return true
	return false


## Своя ли нора герою — и у того, кто её считает, и у клиента (по метке хоста).
func mine(hero) -> bool:
	if owner_uid < 0:
		return false
	return is_owner(hero) if Net.is_authority() else owned_by(WormPets.uid_of(hero))


## Игрок поставил нору: она помнит, чья.
func stamp(hero) -> void:
	owner_uid = WormPets.uid_of(hero)
	owner_nick = String(hero.get("nick")) if hero != null and hero.get("nick") != null else ""
	coat = _coat_of(hero)
	queue_redraw()


static func _coat_of(hero) -> int:
	if hero == null or hero.get("look") == null:
		return 0
	return clampi(Avatar.resolve(int(hero.get("look")), Profile.Look.COLOR), 0, Avatar.CAT_COATS.size() - 1)


## Приручённый червь заселяется (хост): хозяин — hero, имя — по seed из свободных.
func adopt(hero, seed: int) -> void:
	stamp(hero)
	name_i = WormPets.free_name(hero, seed)
	has_worm = true
	trips = 0
	gear = 0
	boost = 0
	cargo_id = IDs.I.NONE
	_hungry_said = false
	_gear_said = -1
	_settle()
	_pet_t = 1.6


## Червь переезжает сюда из другой норы того же хозяина (хост): с рейсами и снаряжением.
## Украшения остаются норе.
func move_in(from: WormBurrow) -> void:
	owner_uid = from.owner_uid
	owner_nick = from.owner_nick
	coat = from.coat
	has_worm = true
	name_i = from.name_i
	trips = from.trips
	gear = from.gear
	boost = from.boost
	cargo_id = IDs.I.NONE
	_hungry_said = false
	_gear_said = -1
	from.clear()
	_settle()
	_pet_t = 1.6


## Хозяин не вернулся в срок (NetLapse, ADR-018, этап С2): нора станет ничьей, а червь
## возвращается к диким — место в мире под ручных червей не вечное (Balance.PET_WORLD_MAX).
func lapse() -> void:
	if has_worm:
		clear()


## Нора опустела: червь переехал.
func clear() -> void:
	has_worm = false
	trips = 0
	gear = 0
	boost = 0
	cargo_id = IDs.I.NONE
	progress = 0.0
	_go(St.EMPTY, Why.NONE)


func _settle() -> void:
	progress = 0.0
	_timer = Balance.PET_REST
	_go(St.HOME, Why.NONE)


func _go(s: int, w: int) -> void:
	if s == state and w == why:
		return
	state = s
	why = w
	queue_redraw()


func _process(delta: float) -> void:
	super(delta)
	_t += delta
	_pet_t = maxf(0.0, _pet_t - delta)
	_call_t = maxf(0.0, _call_t - delta)
	_hiss_t = maxf(0.0, _hiss_t - delta)
	if not has_worm or not Net.is_authority():
		return
	_scare_cd = maxf(0.0, _scare_cd - delta)
	_scare_scan -= delta
	if _scare_scan <= 0.0:
		_scare_scan = 0.33
		if state != St.AWAY:
			_scare_burrowers()
	_timer -= delta
	if state == St.AWAY:
		progress = clampf(1.0 - _timer / maxf(1.0, _trip), 0.0, 1.0)
		if _timer <= 0.0:
			_come_back()
	elif _timer <= 0.0:
		_timer = 1.0
		_try_leave()


## Копатели ближе PET_SCARE_R бегут от норы PET_SCARE_TIME секунд (Phantom.force_flee, как от Мура
## и сирены); пока копатель в круге, гон продлевается. «ШШ!» — не чаще раза в PET_SCARE_CD. Спящий
## червь шипит тоже. Других теней и копателей налёта и осады червь не трогает: у них своя игра.
func _scare_burrowers() -> void:
	var scared: int = 0
	for p in get_tree().get_nodes_in_group("phantom"):
		if String(p.get("kind")) != "burrower" or not bool(p.get("alive")) or bool(p.get("net_puppet")) \
				or bool(p.get("raid")) or p._on_siege():
			continue
		if (p as Node2D).global_position.distance_to(global_position) > Balance.PET_SCARE_R:
			continue
		p.force_flee(Balance.PET_SCARE_TIME, global_position)
		scared += 1
	if scared == 0 or _scare_cd > 0.0:
		return
	_scare_cd = Balance.PET_SCARE_CD
	burrowers_scared += scared
	_hiss_t = 1.6
	_sound("cat_meow", -6.0, 0.6)
	queue_redraw()
	_tell_scare()


## Герою рядом — одна строка, что случилось: раз в смену, не на каждое «ШШ!».
func _tell_scare() -> void:
	var hero: Node2D = CatMob.nearest_hero(global_position, SCARE_TELL_DIST)
	if hero == null or not hero.has_method("tell"):
		return
	var key: int = hero.get_instance_id()
	# Отметка из будущего — часы забега начались заново (новый мир): она не в счёт.
	var since: float = Game.game_time - float(_scare_told.get(key, -1.0e9))
	if since >= 0.0 and since < SCARE_TELL_GAP:
		return
	if _scare_told.size() > 64:
		_scare_told.clear()
	_scare_told[key] = Game.game_time
	hero.tell(Tr.pack("Червь %s шипит на копателя: к норе он не подойдёт.", [worm_word()]), Color(0.75, 1.0, 0.85))


## Уйти в рейс, если есть куда нести, что есть и образец червю по зубам.
func _try_leave() -> void:
	var box: RequestBox = linked_box()
	if box == null:
		_go(St.WAIT, Why.NO_BOX)
		return
	# Груз — из выбранных в ящике, по очереди: первый, что червю по зубам, влезет в ящик и
	# которого там меньше, чем просили держать. В один ящик носят и соседи (WormPets.inbound):
	# за грузом, за которым уже ушёл другой червь, идём, только если больше не за чем, а груз в
	# пути — в счёт числа «держать». Раньше пять червей у одного ящика уходили за одним и тем
	# же: угля — на три ящика, песка — ни горсти (стенд farm_factory).
	var inbound: Dictionary = WormPets.inbound(box, self)
	var want: int = IDs.I.NONE
	var layer: int = 0
	var no_gear: int = 0
	var full: bool = false
	var enough: bool = false
	var cap: int = 0
	for fresh_only in [true, false]:
		for id in box.ask_ids():
			if fresh_only and inbound.has(int(id)):
				continue
			var l: int = WormPets.layer_of(int(id))
			if l > gear:
				no_gear = l if no_gear == 0 else mini(no_gear, l)
				continue
			var load: int = load_of(int(id), boost > 0)
			if not box.has_room(int(id), load):
				full = true
				continue
			var bring: int = box.load_under_keep(int(id), load, int(inbound.get(int(id), 0)))
			if bring <= 0:
				enough = true
				continue
			want = int(id)
			layer = l
			cap = bring if bring < load else 0
			break
		if want != IDs.I.NONE or inbound.is_empty():
			break
	if want == IDs.I.NONE and no_gear > 0 and not full and not enough:
		_go(St.WAIT, Why.NO_GEAR)
		# Один раз на образец: червь встал — хозяин должен знать почему и что делать. Раньше
		# над норой появлялся только «?», а про зуб говорила подсказка, если подойти.
		if _gear_said != no_gear:
			_gear_said = no_gear
			for line in gear_help_packs(no_gear):
				_tell_owner(line, Color(1.0, 0.8, 0.6))
		return
	_gear_said = -1
	if want == IDs.I.NONE:
		# Ящик полон — затор; груза просто хватает — червь отдыхает, пока его не убудет.
		_go(St.WAIT, Why.BOX_FULL if full else Why.ENOUGH)
		return
	box.set_current(want)
	var feeder: WormFeeder = linked_feeder()
	if feeder == null:
		_go(St.WAIT, Why.NO_FEEDER)
		return
	var ate: int = feeder.eat_one()
	if ate == IDs.I.NONE:
		_go(St.SLEEP, Why.HUNGRY)
		if not _hungry_said:
			_hungry_said = true
			# Тележка везёт плоды мимо кормушки — сказать, почему кормушка пуста и что с этим делать.
			var miss: String = bypass_word()
			if miss != "":
				_tell_owner(Tr.pack("%s проголодался и уснул: %s. Поставь кормушку ближе к тележке.", [worm_word(), miss]),
						Color(1.0, 0.8, 0.6))
			else:
				_tell_owner(Tr.pack("%s проголодался и уснул. Положи лакомство в кормушку у норы.", [worm_word()]),
						Color(1.0, 0.8, 0.6))
		return
	_hungry_said = false
	if ate == IDs.I.PIE:
		boost = Balance.PET_PIE_TRIPS
		_tell_owner(Tr.pack("%s съел пирог! %d рейса несёт больше и сам сторожит ящик.", [worm_word(), boost]),
				Color(0.75, 1.0, 0.7))
	_rich = boost > 0
	_load_cap = cap
	cargo_id = want
	trip_layer = layer
	_trip = WormPets.trip_time(layer)
	_timer = _trip
	progress = 0.0
	_go(St.AWAY, Why.NONE)
	_sound("pickup", -10.0, 0.7)


## Сколько штук червь несёт из рейса сейчас (0 — он дома).
func coming() -> int:
	if state != St.AWAY or cargo_id == IDs.I.NONE:
		return 0
	var n: int = load_of(cargo_id, _rich)
	return mini(n, _load_cap) if _load_cap > 0 else n


## Сколько предмета id червь принесёт за рейс: по уровню, с пирогом — больше.
func load_of(id: int, rich: bool) -> int:
	var n: int = WormPets.cargo_count(id, level())
	return floori(float(n) * Balance.PET_PIE_K) if rich else n


## Вернулся: груз — в ящик червя (не влезло или ящик сняли — у норы на земле).
## Каждый PET_SCALE_EVERY-й рейс — ещё и чешуйка.
func _come_back() -> void:
	var n: int = load_of(cargo_id, _rich)
	if _load_cap > 0:
		n = mini(n, _load_cap)
	_load_cap = 0
	var was: int = level()
	_put(cargo_id, n)
	trips += 1
	if is_instance_valid(Game.star_echo):
		Game.star_echo.worked(self)
	if _rich:
		boost = maxi(0, boost - 1)
		_rich = false
	if trips == 1:
		_tell_owner(Tr.pack("%s вернулся из первого рейса: %s × %d. Загляни в ящик червя!",
				[worm_word(), Tr.word(DB.item_name(cargo_id)), n]), Color(0.75, 1.0, 0.7))
	if trips % Balance.PET_SCALE_EVERY == 0:
		_put(IDs.I.WORM_SCALE, 1)
		_tell_owner(Tr.pack("%s принёс чешуйку! Она в ящике червя: на снаряжение или украшение норы.", [worm_word()]),
				Color(1.0, 0.85, 0.9))
	if level() > was:
		_pet_t = 1.6
		var next: String = WormPets.gear_word(level() - 1)
		_tell_owner(Tr.pack("%s подрос! Теперь носит больше%s.", [worm_word(),
				Tr.pack(" и ему впору %s", [next]) if next != "" else ""]), Color(0.75, 1.0, 0.7))
	# Выбрано несколько грузов — следующий рейс за следующим из них. Очередь двигает тот, чей
	# груз на этикетке: соседи по ящику ушли позже и уже поставили свой.
	var box: RequestBox = linked_box()
	if box != null and box.wanted() == cargo_id:
		box.advance()
	cargo_id = IDs.I.NONE
	_settle()
	_sound("pickup", -8.0, 1.2)


## Положить n штук в ящик червя; что не влезло (или ящика нет) — на землю у норы.
func _put(id: int, n: int) -> void:
	var left: int = n
	var box: RequestBox = linked_box()
	if box != null:
		left = box.put(id, n)
	if left > 0:
		put_out(id, left, global_position + Vector2(0.0, -6.0))


## Репетиция зова закрытой игры (CallDeeds.worms): всё, что меняют рейсы, — взять и вернуть как
## было. Новое поле, которое меняют _try_leave и _come_back, — сюда же.
func paper_take() -> Array:
	return [state, why, _timer, _trip, trips, boost, cargo_id, _rich, _load_cap, trip_layer, progress,
			_hungry_said, _gear_said, _pet_t]


func paper_put(a: Array) -> void:
	state = int(a[0])
	why = int(a[1])
	_timer = float(a[2])
	_trip = float(a[3])
	trips = int(a[4])
	boost = int(a[5])
	cargo_id = int(a[6])
	_rich = bool(a[7])
	_load_cap = int(a[8])
	trip_layer = int(a[9])
	progress = float(a[10])
	_hungry_said = bool(a[11])
	_gear_said = int(a[12])
	_pet_t = float(a[13])
	queue_redraw()


## Ближайшая кормушка не дальше PET_LINK_CELLS клеток.
func linked_feeder() -> WormFeeder:
	return _linked(true) as WormFeeder


## Ближайший ящик червя не дальше PET_LINK_CELLS клеток.
func linked_box() -> RequestBox:
	return _linked(false) as RequestBox


func _linked(feeder: bool) -> MachineBase:
	# Счёт на бумаге (AwayFarm): постройки в это время не ставят и не снимают, а нора спрашивает
	# о кормушке и ящике на каждый рейс — ответ помнится на весь счёт.
	if Game.on_paper:
		var key: Vector3i = Vector3i(cell.x, cell.y, 1 if feeder else 0)
		if not paper_links.has(key):
			paper_links[key] = _find_linked(feeder)
		return paper_links[key]
	return _find_linked(feeder)


static var paper_links: Dictionary = {}


func _find_linked(feeder: bool) -> MachineBase:
	var best: MachineBase = null
	var best_d: int = 1 << 30
	var r: int = Balance.PET_LINK_CELLS
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var m = World.machines.get(cell + Vector2i(dx, dy))
			if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
				continue
			if (feeder and not (m is WormFeeder)) or (not feeder and not (m is RequestBox)):
				continue
			# Пока хозяина червя нет в мире, червь носит в его ящик и ест из его кормушки: чужие,
			# поставленные ближе, нора пропускает — иначе груз шёл бы гостю, а пустая чужая
			# кормушка укладывала червя спать до возвращения хозяина (NetLapse.stranger_to).
			if NetLapse.stranger_to(self, m):
				NetLapse.tell_skipped(self, m)
				continue
			var d: int = dx * dx + dy * dy
			if d < best_d:
				best_d = d
				best = m
	return best


func _owner_hero() -> Node2D:
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h != null and is_instance_valid(h) and is_owner(h):
			return h
	return null


## Хозяин сейчас в этом мире (null — не в игре).
func owner_hero() -> Node2D:
	return _owner_hero()


func _tell_owner(text: String, color: Color) -> void:
	if Game.on_paper:
		return   # счёт на бумаге: хозяина тут нет; что случилось, скажет карточка «С возвращением!»
	var h: Node2D = _owner_hero()
	if h != null and h.has_method("tell"):
		h.tell(text, color)


func _sound(id: String, db: float, pitch: float) -> void:
	if Game.on_paper:
		return
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


# ------------------------------------------------------------------ ИГРОК

## E у норы (хост и одиночная): погладить своего червя, надеть на него снаряжение,
## украсить нору чешуйкой, позвать червя в пустую нору.
func interact(p) -> void:
	if p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	if not has_worm:
		if owner_uid >= 0 and not is_owner(p):
			p.tell(Tr.pack("Это нора другого котика%s.", [" — %s" % owner_nick if owner_nick != "" else ""]),
					Color(1.0, 0.8, 0.6))
			return
		if _decorate(p):
			return
		_call(p)
		return
	if not is_owner(p):
		p.tell(Tr.pack("Здесь живёт %s — червь котика %s.", [worm_word(), owner_nick if owner_nick != "" else Tr.word("по соседству")]),
				Color(0.85, 0.9, 1.0))
		return
	if _equip(p) or _decorate(p):
		return
	_pet_t = 1.2
	_sound("cat_meow", -12.0, 1.6)
	# Ждёт снаряжения: не одна строка «нужен каменный зуб», а что это и что делать сейчас.
	if state == St.WAIT and why == Why.NO_GEAR:
		var box: RequestBox = linked_box()
		var layer: int = box.missing_gear() if box != null else 1
		for line in gear_help_packs(maxi(1, layer)):
			p.tell(line, Color(1.0, 0.85, 0.9))
		return
	p.tell(status_pack(), Color(1.0, 0.85, 0.9))


## E по своей пустой норе: позвать ближайшего своего червя, который сейчас дома. Если у
## героя ещё есть место для нового червя, нора может ждать его — переспрашиваем: переезд
## по второму E.
func _call(p) -> void:
	var homes: Array = WormPets.homes_of(p)
	if homes.is_empty():
		p.tell("Нора пуста. Найди червя в глубине и угости его три раза — он поселится здесь.",
				Color(0.85, 0.9, 1.0))
		return
	var from: WormBurrow = null
	var best_d: float = INF
	for b in homes:
		var d: float = (b as Node2D).global_position.distance_to(global_position)
		if b.state != St.AWAY and d < best_d:
			best_d = d
			from = b
	if from == null:
		p.tell(Tr.pack("%s в рейсе. Позови его, когда вернётся.", [(homes[0] as WormBurrow).worm_word()]), Color(1.0, 0.8, 0.6))
		return
	if homes.size() < WormPets.limit(p) and _call_t <= 0.0:
		_call_t = 4.0
		p.tell(Tr.pack("Нора ждёт нового червя. Переселить сюда %s — нажми E ещё раз.", [from.worm_word()]),
				Color(0.85, 0.9, 1.0))
		return
	_call_t = 0.0
	move_in(from)
	_sound("pickup", -8.0, 1.2)
	p.tell(Tr.pack("%s переехал в эту нору!", [worm_word()]), Color(0.75, 1.0, 0.7))


## Снаряжение в лапе — надеть на червя. true — E занято этим (надел или объяснил, почему нет).
func _equip(p) -> bool:
	var inv = p.get("inv")
	var sel: ItemStack = inv.selected_stack() if inv != null else null
	var layer: int = WormPets.gear_layer(sel.id) if sel != null and not sel.is_empty() else 0
	if layer <= 0:
		return false
	var who: String = worm_word()
	if gear >= layer:
		p.tell(Tr.pack("У %s уже есть %s.", [who, WormPets.gear_word(gear, true)]), Color(1.0, 0.8, 0.6))
		return true
	var need: int = int(Balance.PET_GEAR_LEVEL[layer])
	if level() < need:
		p.tell(Tr.pack("%s ещё мал для этого: %s впору червю %d-го уровня. До роста рейсов: %d.",
				[who, Tr.word(DB.item_name(sel.id), true), need, WormPets.trips_to_grow(trips)]), Color(1.0, 0.8, 0.6))
		return true
	if state == St.AWAY:
		p.tell(Tr.pack("%s в рейсе. Надень, когда вернётся.", [who]), Color(1.0, 0.8, 0.6))
		return true
	inv.remove_at(inv.selected, 1)
	if gear > 0:
		# Прежнее снаряжение возвращается хозяину.
		var back: int = inv.add(WormPets.gear_item(gear), 1)
		if back > 0:
			ItemEntity.drop(WormPets.gear_item(gear), back, global_position + Vector2(0.0, -6.0))
	gear = layer
	_gear_said = -1
	_pet_t = 1.6
	_sound("place_machine", -8.0, 1.3)
	queue_redraw()
	p.tell(Tr.pack("%s надел %s! Теперь в ящике червя можно выбрать: %s.", [who, WormPets.gear_word(layer, true),
			_unlocked_word(layer)]), Color(0.75, 1.0, 0.7))
	return true


## Что открывает снаряжение слоя layer — словами для Tr.pack: названия переведёт тот, кому
## строку покажут.
static func _unlocked_word(layer: int) -> String:
	var names: Array = []
	for c in WormPets.CARGO:
		if int(c[1]) == layer:
			names.append(Tr.word(DB.item_name(int(c[0])), true))
	return Tr.join(names)


## Образец червю не по зубам: почему и что делать — двумя короткими строками (длинная одна
## не влезает в оповещение). Первая — про груз и что делать сейчас, вторая — про снаряжение:
## сколько червю расти или из чего его сделать. На языке игрока.
func gear_help_lines(layer: int) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for line in gear_help_packs(layer):
		out.append(Tr.shown(line))
	return out


## То же строками хозяину (Tr.pack): хост говорит их и герою клиента — переведёт он сам.
func gear_help_packs(layer: int) -> PackedStringArray:
	var tool_word: String = WormPets.gear_word(layer)
	var out: PackedStringArray = PackedStringArray()
	out.append(Tr.pack("Груз «%s» — для червя, у которого есть %s. Пока выбери в ящике червя другой груз.",
			[_unlocked_word(layer), WormPets.gear_word(layer, true)]))
	var need: int = int(Balance.PET_GEAR_LEVEL[clampi(layer, 0, Balance.PET_GEAR_LEVEL.size() - 1)])
	if level() < need:
		var left: int = _trips_to_level(need)
		out.append(Tr.pack("%s впору червю %d-го уровня: %s подрастёт через %d %s.", [tool_word, need, worm_word(), left,
				Tr.plural(left, ["рейс", "рейса", "рейсов"])]))
		return out
	var recipe: Dictionary = ItemNotes.recipe_of(WormPets.gear_item(layer))
	var parts: Array = []
	for k in recipe.get("in", {}).keys():
		var n: int = int(recipe["in"][k])
		var word: String = Tr.word(DB.item_name(int(k)), true)
		parts.append(Tr.pack("%s ×%d", [word, n]) if n > 1 else word)
	out.append(Tr.pack("%s уже дорос. %s делают лапками: %s. Чешуйку червь приносит каждый %d-й рейс. Надеть — E у норы.",
			[worm_word(), tool_word, Tr.join(parts), Balance.PET_SCALE_EVERY]))
	return out


## Сколько рейсов до уровня lv (0 — уже дорос).
func _trips_to_level(lv: int) -> int:
	var k: int = clampi(lv - 2, 0, Balance.PET_LEVEL_TRIPS.size() - 1)
	return maxi(0, int(Balance.PET_LEVEL_TRIPS[k]) - trips) if lv >= 2 else 0


## Хозяину о снаряжении слоя layer уже сказано (ящик червя — при смене образца): нора не
## повторяет то же, когда червь встаёт ждать.
func gear_told(layer: int) -> void:
	_gear_said = layer


## Чего норе не хватает, чтобы червь пошёл в рейс, — одной фразой (её говорят новому
## хозяину). Раньше после приручения всегда звучало «поставь рядом кормушку и ящик
## запроса» — и когда они уже стояли. На языке игрока.
func setup_hint() -> String:
	return Tr.shown(setup_pack())


## То же для строки хозяину (Tr.pack): приручает и герой клиента — переведёт он сам.
func setup_pack() -> String:
	var feeder: WormFeeder = linked_feeder()
	var box: RequestBox = linked_box()
	if feeder == null and box == null:
		return Tr.word("Поставь рядом кормушку и ящик червя.")
	if feeder == null:
		return Tr.pack("Поставь рядом кормушку — не дальше %d клеток от норы.", [Balance.PET_LINK_CELLS])
	if box == null:
		return Tr.pack("Поставь рядом ящик червя — не дальше %d клеток от норы.", [Balance.PET_LINK_CELLS])
	if feeder.food() <= 0:
		return Tr.word("Положи лакомство в кормушку — и он пойдёт в рейс.")
	return Tr.word("Кормушка и ящик червя рядом — он уже собирается в рейс.")


## Чешуйка в лапе у своей норы — следующее украшение. true — E занято этим.
func _decorate(p) -> bool:
	var inv = p.get("inv")
	var sel: ItemStack = inv.selected_stack() if inv != null else null
	if sel == null or sel.is_empty() or sel.id != IDs.I.WORM_SCALE:
		return false
	if decor >= Balance.PET_DECOR_MAX:
		p.tell("Нора уже украшена целиком.", Color(1.0, 0.8, 0.6))
		return true
	inv.remove_at(inv.selected, 1)
	decor += 1
	_pet_t = 1.2
	_sound("place", -10.0, 1.4)
	queue_redraw()
	p.tell(Tr.pack("Нора украшена: %s (%d из %d).", [Tr.word(String(WormPets.DECOR[decor - 1])), decor, Balance.PET_DECOR_MAX]),
			Color(0.75, 1.0, 0.7))
	return true


## Что сейчас делает червь — одной фразой хозяину, на языке игрока.
func status_line() -> String:
	return Tr.shown(status_pack())


## То же для строки хозяину (Tr.pack): E жмёт и герой клиента — переведёт он сам.
func status_pack() -> String:
	var who: String = worm_word()
	match state:
		St.AWAY:
			return Tr.pack("%s в рейсе: несёт %s. Вернётся через %d с.", [who, Tr.word(DB.item_name(cargo_id), true),
					int(ceil(maxf(0.0, _timer)))])
		St.SLEEP:
			var miss: String = bypass_word()
			if miss != "":
				return Tr.pack("%s голоден и спит: %s. Поставь кормушку ближе к тележке.", [who, miss])
			return Tr.pack("%s голоден и спит. Положи лакомство в кормушку у норы.", [who])
		St.WAIT:
			return Tr.pack("%s ждёт: %s.", [who, _why_word()])
	var grow: int = WormPets.trips_to_grow(trips)
	return Tr.pack("Мур! %s доволен. Рейсов: %d%s.", [who, trips, Tr.pack(", до роста: %d", [grow]) if grow > 0 else ""])


## Почему кормушка у норы пуста, если её обходит тележка (WormFeeder.cart_bypass): «плоды
## тележки забирает сундук перед кормушкой» — для Tr.pack; "" — тележки мимо нет. Раньше червь
## «голоден, положи лакомство», а рядом тележка весь день возила плоды в сундук перед кормушкой.
func bypass_word() -> String:
	var feeder: WormFeeder = linked_feeder()
	if feeder == null:
		return ""
	var miss: Dictionary = feeder.cart_bypass()
	if miss.is_empty():
		return ""
	return Tr.pack("плоды тележки забирает %s перед кормушкой", [WormFeeder.taker_word(miss["chest"])])


## Почему червь ждёт — на языке игрока (доска «Хозяйства»).
func _why_text() -> String:
	return Tr.shown(_why_word())


## То же словом для Tr.pack.
func _why_word() -> String:
	match why:
		Why.NO_FEEDER:
			return Tr.word("рядом нет кормушки")
		Why.NO_BOX:
			return Tr.word("рядом нет ящика червя")
		Why.BOX_FULL:
			return Tr.word("ящик червя полон")
		Why.ENOUGH:
			return Tr.word("груза в ящике хватает")
		Why.NO_GEAR:
			var box: RequestBox = linked_box()
			var layer: int = box.missing_gear() if box != null else 1
			return Tr.pack("для этого образца нужен %s", [WormPets.gear_word(layer, true)])
	return Tr.word("кормушка пуста")


## Подсказка HUD (ET_LOGIC): читает и клиент — только то, что ходит по сети.
func logic_hint() -> String:
	var me = UI.player
	var own: bool = owner_uid < 0 or mine(me)
	if not has_worm:
		return tr("[E] — нора пуста: приручи или позови червя") if own else tr("Нора другого котика")
	if not own:
		return tr("Здесь живёт %s — червь другого котика") % worm_name()
	# В лапе снаряжение или чешуйка — E делает с ними своё.
	var inv = me.get("inv") if me != null and is_instance_valid(me) else null
	var sel: ItemStack = inv.selected_stack() if inv != null else null
	if sel != null and not sel.is_empty():
		if WormPets.gear_layer(sel.id) > gear:
			return gear_hint(sel.id)
		if sel.id == IDs.I.WORM_SCALE and decor < Balance.PET_DECOR_MAX:
			return decor_hint(decor)
	# Состояние — в самой фразе, без « · »: телефон показывает подсказку только до точки-
	# разделителя, и «ждёт: ящик полон» там пропадало.
	match state:
		St.AWAY:
			return tr("[E] — %s в рейсе, ещё %d с") % [worm_name(), int(ceil((1.0 - progress) * WormPets.trip_time(trip_layer)))]
		St.SLEEP:
			return tr("[E] — %s спит: кормушка пуста") % worm_name()
		St.WAIT:
			var box: RequestBox = linked_box() if why == Why.NO_GEAR else null
			return wait_hint(worm_name(), why, box.missing_gear() if box != null else 1)
	return tr("[E] — погладить: %s · рейсов: %d") % [worm_name(), trips]


## Подсказки норы, что зависят от вещи в лапе и причины простоя, — отдельными функциями: их
## длину сторожит сценарий hint_fit (плашка ПК вмещает около 45 знаков с « · [X] — забрать»;
## «ждёт: для этого образца нужен кристальный бур» обрывалось на самом снаряжении).
static func gear_hint(item_id: int) -> String:
	return Tr.s("[E] — надеть на червя: %s") % Tr.lower(Tr.s(DB.item_name(item_id)))


static func decor_hint(i: int) -> String:
	return Tr.s("[E] — украсить нору: %s") % Tr.s(String(WormPets.DECOR[clampi(i, 0, WormPets.DECOR.size() - 1)]))


static func wait_hint(who: String, reason: int, gear_layer: int) -> String:
	var what: String = Tr.s("кормушка пуста")
	match reason:
		Why.NO_FEEDER:
			what = Tr.s("рядом нет кормушки")
		Why.NO_BOX:
			what = Tr.s("нет ящика червя")
		Why.BOX_FULL:
			what = Tr.s("ящик червя полон")
		Why.ENOUGH:
			what = Tr.s("груза хватает")
		Why.NO_GEAR:
			what = Tr.s("нужен %s") % Tr.lower(WormPets.gear_name(gear_layer))
	return Tr.s("[E] — %s ждёт: %s") % [who, what]


## Нору с червём не забрать: сначала переезд.
func pickup_denied_for(hero) -> String:
	return Tr.pack("В норе живёт %s. Позови его в другую нору — тогда эту можно забрать.", [worm_word()]) if has_worm \
			else super(hero)


## Червя в норе не достать: тени и налёт её не ломают.
func take_damage(amount: float) -> void:
	if has_worm:
		return
	super(amount)


## Сняли пустую нору — чешуйки украшений возвращаются.
func _on_destroyed() -> void:
	if decor > 0:
		ItemEntity.drop(IDs.I.WORM_SCALE, decor, global_position + Vector2(0.0, -4.0))
		decor = 0


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	var icon: bool = has_meta("icon")
	# Тёмный вход с брёвнышками по бокам; холмик спереди рисуется поверх головы червя.
	draw_rect(Rect2(-5.0, -3.0, 10.0, 9.0), C_HOLE)
	draw_rect(Rect2(-4.0, -4.0, 8.0, 1.0), C_HOLE)
	draw_rect(Rect2(-3.0, -5.0, 6.0, 1.0), C_HOLE)
	draw_rect(Rect2(-6.0, -3.0, 1.0, 9.0), C_EARTH_D)
	draw_rect(Rect2(5.0, -3.0, 1.0, 9.0), C_EARTH_D)
	if icon:
		_draw_head(Vector2(0.0, -2.0), BiomeStyle.WORMS["meadow"], Avatar.CAT_COATS[0]["base"], false, 1, 0)
		_draw_mound()
		return
	var bow: Color = Avatar.CAT_COATS[clampi(coat, 0, Avatar.CAT_COATS.size() - 1)]["base"]
	_draw_decor_back(bow)
	if not has_worm or state == St.AWAY:
		_draw_mound()
		_draw_decor_front()
		if has_worm:
			_draw_progress(-9.0)   # в рейсе: полоска «скоро вернётся»
		refresh_plate()   # имени нет — слой таблички пустеет
		return
	var style: Dictionary = BiomeStyle.worm(World.biome)
	# Шипит на копателя — проснулся и высунулся повыше.
	var hiss: bool = _hiss_t > 0.0
	var asleep: bool = state == St.SLEEP and not hiss
	var bob: float = 3.0 if asleep else roundf(sin(_t * 2.4) * 1.0)
	var lv: int = level()
	# Подросший червь высовывается выше: видно ещё колечко.
	var rise: float = (float(lv - 1) * 2.0 if not asleep else 0.0) + (3.0 if hiss else 0.0)
	if rise > 0.0:
		_draw_ring(Vector2(0.0, -1.0 + bob), style)
	_draw_head(Vector2(0.0, -3.0 + bob - rise), style, bow, asleep, lv, gear)
	_draw_mound()
	_draw_decor_front()
	var font: Font = ThemeDB.fallback_font
	if asleep:
		var ph: float = fmod(_t * 0.5, 1.0)
		draw_string(font, Vector2(7.0, -5.0 - roundf(ph * 6.0)), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 8,
				Color(0.85, 0.9, 1.0, 1.0 - ph))
	elif state == St.WAIT and why != Why.ENOUGH:
		# Груза в ящике хватает — знака нет: лапа хозяина не нужна.
		draw_string(font, Vector2(7.0, -6.0 - rise), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#FFD84A"))
	if boost > 0:
		# Сыт пирогом: искорки у головы — сторожит ящик.
		var tw: float = roundf(sin(_t * 6.0) * 1.0)
		draw_rect(Rect2(-9.0, -9.0 - rise + tw, 2.0, 2.0), C_STAR)
		draw_rect(Rect2(8.0, -11.0 - rise - tw, 2.0, 2.0), C_STAR)
	# Имя, сердечко и «ШШ!» — слоем таблички над постройками (draw_plate).
	refresh_plate()


## Имя на тёмной плашке над норой, под ним — звёздочки уровня; над ним — сердечко, когда червя
## гладят, и «ШШ!», когда он шипит (слой таблички, MachineBase.draw_plate). Норы рядом — имена
## лесенкой (MachinePlates): пять нор вплотную раньше писали имена в одну строку поверх друг друга.
func draw_plate(ci: CanvasItem, r: Rect2, lift: float) -> void:
	var font: Font = ThemeDB.fallback_font
	var lv: int = level()
	var top: float = r.position.y - lift
	ci.draw_rect(Rect2(r.position.x, top, r.size.x, r.size.y), Color(0.12, 0.09, 0.14, 0.75))
	ci.draw_string(font, Vector2(r.position.x + 3.0, top + 9.0), worm_name(), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#FFF2D8"))
	if lv > 1:
		for k in lv:
			ci.draw_rect(Rect2(-float(lv) * 2.0 + float(k) * 4.0, top + 11.0, 2.0, 2.0), C_STAR)
	if _pet_t > 0.0:
		var up: float = roundf((1.0 - _pet_t / 1.6) * 8.0)
		_heart(ci, Vector2(-3.0, top - 9.0 - up))
	if _hiss_t > 0.0:
		# «ШШ!» над плашкой с именем — как у Мура, только поменьше.
		var hs: String = tr("ШШ!")
		var hw: float = ceilf(font.get_string_size(hs, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x)
		ci.draw_rect(Rect2(-roundf(hw * 0.5) - 3.0, top - 13.0, hw + 6.0, 11.0), Color(1.0, 0.97, 0.9))
		ci.draw_string(font, Vector2(-roundf(hw * 0.5), top - 4.0), hs, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#C8323C"))


## Плашка имени над норой (MachineBase.plate_rect): червь дома. Подросший червь высовывается
## выше, и плашка у него выше на столько же — всегда, а не только когда он не спит: иначе
## лесенка соседей дрожала бы, когда он засыпает и просыпается.
func plate_rect() -> Rect2:
	if has_meta("icon") or not has_worm or state == St.AWAY:
		return Rect2()
	var lw: float = ceilf(ThemeDB.fallback_font.get_string_size(worm_name(), HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x)
	var lv: int = level()
	return Rect2(-roundf(lw * 0.5) - 3.0, -27.0 - float(lv - 1) * 2.0, lw + 6.0, 11.0 + (4.0 if lv > 1 else 0.0))


## Холмик земли у входа: закрывает низ головы — червь выглядывает из норы.
func _draw_mound() -> void:
	draw_rect(Rect2(-8.0, 3.0, 16.0, 5.0), C_EARTH_D)
	draw_rect(Rect2(-7.0, 2.0, 14.0, 5.0), C_EARTH)
	draw_rect(Rect2(-6.0, 2.0, 12.0, 1.0), C_EARTH_HI)
	draw_rect(Rect2(-4.0, 5.0, 3.0, 1.0), C_EARTH_D)
	draw_rect(Rect2(2.0, 4.0, 2.0, 1.0), C_EARTH_D)


## Украшения за норой: фонарик на столбике (2) и флажок цвета хозяина (3).
func _draw_decor_back(bow: Color) -> void:
	if decor >= 2:
		draw_rect(Rect2(-11.0, -6.0, 1.0, 14.0), C_EARTH_D)
		draw_rect(Rect2(-13.0, -9.0, 5.0, 4.0), C_OUT)
		draw_rect(Rect2(-12.0, -8.0, 3.0, 2.0), Color("#FFE27A"))
	if decor >= 3:
		draw_rect(Rect2(10.0, -10.0, 1.0, 18.0), C_EARTH_D)
		draw_rect(Rect2(11.0, -10.0, 5.0, 4.0), C_OUT)
		draw_rect(Rect2(11.0, -9.0, 4.0, 2.0), bow)


## Украшения перед норой: цветы у входа (1) и табличка с сердечком (4).
func _draw_decor_front() -> void:
	if decor >= 1:
		for fx in [-9.0, -6.0, 7.0]:
			draw_rect(Rect2(fx, 5.0, 1.0, 3.0), Color("#5CA83A"))
			draw_rect(Rect2(fx - 1.0, 3.0, 3.0, 2.0), Color("#F7B6CF"))
			draw_rect(Rect2(fx, 4.0, 1.0, 1.0), Color("#FFD39A"))
	if decor >= 4:
		draw_rect(Rect2(3.0, 1.0, 7.0, 6.0), C_OUT)
		draw_rect(Rect2(4.0, 2.0, 5.0, 4.0), Color("#C89260"))
		draw_rect(Rect2(5.0, 3.0, 1.0, 1.0), C_HEART)
		draw_rect(Rect2(7.0, 3.0, 1.0, 1.0), C_HEART)
		draw_rect(Rect2(5.0, 4.0, 3.0, 1.0), C_HEART)
		draw_rect(Rect2(6.0, 5.0, 1.0, 1.0), C_HEART)


## Колечко тела под головой подросшего червя.
func _draw_ring(at: Vector2, style: Dictionary) -> void:
	var body: Color = style.get("body", Color("#C9779E"))
	var dark: Color = style.get("dark", Color("#8E4A72"))
	draw_rect(Rect2(at + Vector2(-5.0, -3.0), Vector2(11.0, 7.0)), C_OUT)
	draw_rect(Rect2(at + Vector2(-4.0, -2.0), Vector2(9.0, 5.0)), body)
	draw_rect(Rect2(at + Vector2(-4.0, -2.0), Vector2(9.0, 1.0)), dark)


## Голова ручного червя: круглое колечко, как у дикого, брюшко, усики с огоньками, бантик.
## Он слепой — глазки зажмурены: дома улыбается, во сне — ровные чёрточки. Взрослый
## (третий уровень) — с золотыми кончиками усиков. Снаряжение — клык под мордой: серый
## Каменный зуб или бирюзовый Кристальный бур.
func _draw_head(at: Vector2, style: Dictionary, bow: Color, asleep: bool, lv: int, tool_layer: int) -> void:
	var body: Color = style.get("body", Color("#C9779E"))
	var belly: Color = style.get("belly", Color("#E8A7C2"))
	var dark: Color = style.get("dark", Color("#8E4A72"))
	var spot: Color = C_STAR if lv >= 3 else style.get("spot", Color("#7FE6D2"))
	# Усики — за головой.
	var wig: float = 0.0 if asleep else roundf(sin(_t * 5.0) * 1.0)
	for s in [-1.0, 1.0]:
		var root: Vector2 = at + Vector2(2.0 * s - (1.0 if s < 0.0 else 0.0), -7.0)
		draw_rect(Rect2(root, Vector2(1.0, 3.0)), C_OUT)
		draw_rect(Rect2(root + Vector2(s + wig * s - (1.0 if s < 0.0 else 0.0), -2.0), Vector2(2.0, 2.0)), spot)
	# Круглая голова: контур и колечко тремя прямоугольниками.
	for r in [Rect2(-3.0, -6.0, 7.0, 11.0), Rect2(-4.0, -5.0, 9.0, 9.0), Rect2(-5.0, -4.0, 11.0, 7.0)]:
		draw_rect(Rect2(at + (r as Rect2).position, (r as Rect2).size), C_OUT)
	for r2 in [Rect2(-2.0, -5.0, 5.0, 9.0), Rect2(-3.0, -4.0, 7.0, 7.0), Rect2(-4.0, -3.0, 9.0, 5.0)]:
		draw_rect(Rect2(at + (r2 as Rect2).position, (r2 as Rect2).size), body)
	draw_rect(Rect2(at + Vector2(-3.0, 0.0), Vector2(7.0, 2.0)), belly)
	draw_rect(Rect2(at + Vector2(-2.0, 2.0), Vector2(5.0, 1.0)), belly)
	draw_rect(Rect2(at + Vector2(-2.0, -5.0), Vector2(3.0, 1.0)), body.lightened(0.25))
	# Зажмуренные глазки и рот.
	for ex in [-3.0, 1.0]:
		if asleep:
			draw_rect(Rect2(at + Vector2(ex, -2.0), Vector2(3.0, 1.0)), C_OUT)
		else:
			draw_rect(Rect2(at + Vector2(ex, -2.0), Vector2(1.0, 1.0)), C_OUT)
			draw_rect(Rect2(at + Vector2(ex + 1.0, -3.0), Vector2(1.0, 1.0)), C_OUT)
			draw_rect(Rect2(at + Vector2(ex + 2.0, -2.0), Vector2(1.0, 1.0)), C_OUT)
	draw_rect(Rect2(at + Vector2(-1.0, 0.0), Vector2(3.0, 1.0)), dark)
	# Снаряжение: клык под мордой.
	if tool_layer > 0:
		var fang: Color = Color("#7FE6D2") if tool_layer >= 2 else Color("#C6CCD8")
		draw_rect(Rect2(at + Vector2(-2.0, 1.0), Vector2(4.0, 4.0)), C_OUT)
		draw_rect(Rect2(at + Vector2(-1.0, 1.0), Vector2(2.0, 2.0)), fang)
		draw_rect(Rect2(at + Vector2(-1.0, 3.0), Vector2(1.0, 1.0)), fang.darkened(0.2))
	# Бантик цвета хозяина — сбоку.
	draw_rect(Rect2(at + Vector2(4.0, -6.0), Vector2(5.0, 4.0)), C_OUT)
	draw_rect(Rect2(at + Vector2(5.0, -5.0), Vector2(1.0, 2.0)), bow)
	draw_rect(Rect2(at + Vector2(7.0, -5.0), Vector2(1.0, 2.0)), bow)
	draw_rect(Rect2(at + Vector2(6.0, -5.0), Vector2(1.0, 1.0)), bow.darkened(0.3))


func _heart(ci: CanvasItem, p: Vector2) -> void:
	ci.draw_rect(Rect2(p + Vector2(0, 0), Vector2(2, 1)), C_HEART)
	ci.draw_rect(Rect2(p + Vector2(3, 0), Vector2(2, 1)), C_HEART)
	ci.draw_rect(Rect2(p + Vector2(-1, 1), Vector2(7, 2)), C_HEART)
	ci.draw_rect(Rect2(p + Vector2(0, 3), Vector2(5, 1)), C_HEART)
	ci.draw_rect(Rect2(p + Vector2(1, 4), Vector2(3, 1)), C_HEART)
	ci.draw_rect(Rect2(p + Vector2(2, 5), Vector2(1, 1)), C_HEART)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func save_state() -> Dictionary:
	var d: Dictionary = super()
	# -1 не пишем: нора без ключа — ничья (как сундук).
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
	d["owner_nick"] = owner_nick
	d["coat"] = coat
	if decor > 0:
		d["decor"] = decor
	if has_worm:
		d["worm"] = {"name": name_i, "trips": trips, "state": state, "why": why, "cargo": cargo_id,
				"timer": _timer, "trip": _trip, "layer": trip_layer, "gear": gear, "boost": boost, "rich": _rich}
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	owner_uid = int(d.get("owner_uid", -1))
	owner_nick = String(d.get("owner_nick", "")).substr(0, 24)
	coat = clampi(int(d.get("coat", 0)), 0, Avatar.CAT_COATS.size() - 1)
	decor = clampi(int(d.get("decor", 0)), 0, Balance.PET_DECOR_MAX)
	var w = d.get("worm")
	has_worm = w is Dictionary
	if has_worm:
		name_i = posmod(int(w.get("name", 0)), WormPets.NAMES.size())
		trips = maxi(0, int(w.get("trips", 0)))
		state = clampi(int(w.get("state", St.HOME)), St.HOME, St.WAIT)
		why = clampi(int(w.get("why", Why.NONE)), Why.NONE, Why.ENOUGH)
		cargo_id = int(w.get("cargo", IDs.I.NONE))
		gear = clampi(int(w.get("gear", 0)), 0, WormPets.GEAR_ITEMS.size() - 1)
		boost = clampi(int(w.get("boost", 0)), 0, Balance.PET_PIE_TRIPS)
		_rich = bool(w.get("rich", false))
		trip_layer = clampi(int(w.get("layer", 0)), 0, Balance.PET_TRIPS.size() - 1)
		_trip = clampf(float(w.get("trip", Balance.PET_TRIPS[0])), 1.0, 600.0)
		_timer = clampf(float(w.get("timer", 0.0)), 0.0, _trip)
		if state == St.AWAY and WormPets.cargo_count(cargo_id) <= 0:
			state = St.HOME   # груз из другой версии игры: рейс заново
	else:
		state = St.EMPTY
		why = Why.NONE
		gear = 0
		boost = 0
	queue_redraw()


# ------------------------------------------------------------------ СЕТЬ
## Хвост после базы (NET_TAIL): состояние u8 (биты 0–2 — St, бит 3 — червь есть, биты
## 4–6 — Why, бит 7 — сердечко: погладили, надели, подрос) · имя u8 · окрас хозяина u8 ·
## метка хозяина u16 (0xFFFF — ничья) · рейсы u16 · снаряжение и украшения u8 (биты 0–1 —
## снаряжение, 2–4 — украшения, 5 — сыт пирогом, 6–7 — слой рейса) · флаги u8 (NF_HISS — шипит
## на копателя). Доля рейса идёт в progress базы.

func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b[o] = (state & 7) | (8 if has_worm else 0) | ((why & 7) << 4) | (0x80 if _pet_t > 0.4 else 0)
	b[o + 1] = name_i & 0xFF
	b[o + 2] = coat & 0xFF
	b.encode_u16(o + 3, 0xFFFF if owner_uid < 0 else Chest.owner_tag(owner_uid))
	b.encode_u16(o + 5, clampi(trips, 0, 0xFFFF))
	b[o + 7] = (gear & 3) | ((decor & 7) << 2) | (0x20 if boost > 0 else 0) | ((trip_layer & 3) << 6)
	b[o + 8] = NF_HISS if _hiss_t > 0.4 else 0
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	has_worm = (b[o] & 8) != 0
	state = clampi(b[o] & 7, St.EMPTY, St.WAIT)
	why = clampi((b[o] >> 4) & 7, Why.NONE, Why.ENOUGH)
	name_i = posmod(int(b[o + 1]), WormPets.NAMES.size())
	coat = clampi(int(b[o + 2]), 0, Avatar.CAT_COATS.size() - 1)
	var u: int = b.decode_u16(o + 3)
	owner_uid = -1 if u == 0xFFFF else u
	trips = b.decode_u16(o + 5)
	gear = clampi(int(b[o + 7]) & 3, 0, WormPets.GEAR_ITEMS.size() - 1)
	decor = clampi((int(b[o + 7]) >> 2) & 7, 0, Balance.PET_DECOR_MAX)
	boost = 1 if (int(b[o + 7]) & 0x20) != 0 else 0
	trip_layer = clampi((int(b[o + 7]) >> 6) & 3, 0, Balance.PET_TRIPS.size() - 1)
	if (b[o] & 0x80) != 0 and _pet_t <= 0.0:
		_pet_t = 1.2
	if (int(b[o + 8]) & NF_HISS) != 0 and _hiss_t <= 0.0:
		_hiss_t = 1.2
	queue_redraw()
	return o + NET_TAIL

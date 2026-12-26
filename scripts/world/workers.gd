class_name Workers
extends RefCounted
## Хозяйство, этап 1 (docs/workers.md): работники. Расколдованный котик-ниндзя остаётся
## работать, если у того, кто его расколдовал, есть свободное рабочее место — корзина
## или тележка. Работу задаёт постройка: никаких окон с расписанием. Работник живёт в
## постройке (Workplace): она считает таймер, носит предметы и сама рисует котика —
## как нора рисует червя. Мобов и строки в сети нет; ходит он по дороге (WorkerPath).
##
## Работу работники берут сами (reassign): у места нет дела — котик уходит на свободное
## место хозяина, где дело есть; место, где дело заждалось, забирает работника у занятого
## после ходки. Раньше котик был привязан к месту, у которого его расколдовали: «два кота
## стоят и ничего не делают, хотя я рядом поставил удочку» (плейтест, декабрь 2026).
##
## Раздача по важности (стенд farm_factory, декабрь 2026). Мест больше, чем работников, —
## заждавшееся есть всегда, и котик уходил после каждой ходки: четверть светового дня
## хозяйство шло, а не работало, а покупатель ждал продавца в общей очереди и уходил. Теперь:
##   * срочное место (Workplace.urgent) зовёт ближнего работника сразу (answer_call);
##   * пришёл на место — стоит вахту WORKER_WATCH секунд и только потом уходит (after_trip);
##   * дорога в счёт: секунда ходу стоит WORKER_WALK_WEIGHT секунд ожидания (reassign).
##
## Зарплата — рыбка за смену из копилки рядом (FishPail). Нет рыбки — работник отдыхает
## и не уходит. Ночью работники спят.
##
## В мире без ниндзя («Космосклон», «Резиновый лес», «Заводной двор») расколдовывать некого: там котики
## приходят работать сами, на рассвете (come_alone, dawn_guests).

## Имена работников: по номеру (у расколдованного — от клетки, где его расколдовали). В
## сохранении и сети — номер, имя переводит показ (worker_name).
# i18n: таблица
# TRANSLATORS: клички котиков-работников: по смыслу, где выходит кошачье имя, иначе как есть
const NAMES: Array[String] = ["Уголёк", "Тишка", "Шорох", "Сумрак", "Плюш", "Мурзик", "Кексик", "Пончик",
		"Дымок", "Лапка", "Черныш", "Барсик", "Орешек", "Сверчок", "Топтыжка", "Ниндзюк"]

## Вид работника (просьба детей): тот же котик, что был ниндзя, — та же голова, ушки и
## повязка клана, — только шубка белая («Снежок»), маски нет, на нём фартук, а над
## головой табличка с именем. Голова, одёжка и «за спиной» — как у NinjaCat.LOOK_PARTS
## (равенство сторожит сценарий workers).
const LOOK_PARTS: Array = [5, 4, 2, 3]
## Фартуки по номеру имени: своих работников видно издали.
const APRONS: Array[Color] = [Color("#E8954A"), Color("#5CC870"), Color("#4A90E8"), Color("#E05A7A"),
		Color("#B48CFF")]
const NAME_FONT: int = 8
const C_NAME_BG: Color = Color(0.13, 0.10, 0.13, 0.88)
const C_NAME: Color = Color(1.0, 0.97, 0.86)
## Подпись «чего ждёт» над именем работника: жёлтая, как значок «?».
const C_NOTE: Color = Color(1.0, 0.86, 0.4)

## Почему расколдованный котик не остался (строки герою; переводит hire — строку дописывают
## к «Котик-ниндзя расколдован: …»).
const NOTE_NO_PLACE: String = "Поставь корзину, тележку, удочку или верстак — и следующий расколдованный котик останется работать."   # i18n: таблица
const NOTE_BUSY: String = "Все твои рабочие места заняты — поставь ещё корзину, тележку, удочку или верстак, и следующий котик останется."   # i18n: таблица
## Первому работнику вслед: где видно всё хозяйство сразу (доска, FarmBoard).
const NOTE_BOARD: String = "Кто чем занят и где затор — в журнале, вкладка «Хозяйство»."   # i18n: таблица
const NOTE_FAR: String = "Свободное рабочее место слишком далеко — расколдуй котика поближе к нему, и он останется."   # i18n: таблица
## Мир без ниндзя: первый гость рассвета — с ним открываются рецепты хозяйства.
const GUEST_FIRST: String = "Утром заглянул котик: «Мур! Ищу работу». В рецептах появились корзина и тележка: поставь — и завтра он останется."   # i18n: таблица
const GUEST_COLOR: Color = Color(0.75, 1.0, 0.7)


static func worker_name(i: int) -> String:
	return Tr.s(NAMES[posmod(i, NAMES.size())])


## Имя словом для Tr.pack: его переведёт тот, кому строку покажут.
static func worker_word(i: int) -> String:
	return Tr.word(NAMES[posmod(i, NAMES.size())])


## Вид работника для Avatar (Profile.Look).
static func look() -> int:
	return Profile.Look.pack(PackedInt32Array(LOOK_PARTS))


static func apron(i: int) -> Color:
	return APRONS[posmod(i, APRONS.size())]


## Работник номер i (номер имени) на canvas: lay — раскладка Avatar под его позу,
## flash — вспышка 0…1, crew — вышивка на фартуке (полоски Atelier.runs наряда, который хозяин
## выбрал работникам; пусто — фартук простой). Повязку клана поверх рисует NinjaCat.draw_band.
static func draw_cat(canvas: CanvasItem, lay: Dictionary, i: int, breath: float, flash: float = 0.0,
		crew: Array = []) -> void:
	var st: Dictionary = {"breath": breath, "outfit": {"body": "apron", "apron": apron(i)}}
	if flash > 0.0:
		st["flash"] = flash
	if not crew.is_empty():
		st["apron_stitch"] = crew
	Avatar.draw(canvas, lay, look(), st)


# ------------------------------------------------------------------ НАРЯД РАБОТНИКАМ (ADR-010, А4)
## Какой наряд вышит на фартуках работников — решает хозяин в ателье (Atelier.crew). Свой —
## local_crew: его кладёт main.gd из профиля при старте игры (ателье — в меню, в игре выбор не
## меняется). Чужой — запись crew в списке игроков (Net.peers): хост узнаёт хозяина по uid, клиент
## — по метке хозяина otag (её же место шлёт в net_state). Рисунки выключены или скрыты — пусто.

## Полоски наряда работникам героя этого устройства.
static var local_crew: Array = []
## Чужие наряды по ключу записи списка: {ключ: [запись crew, блестящие нитки, полоски]} —
## полоски считаются один раз на рисунок, а не каждый кадр каждого работника.
static var _crew_cache: Dictionary = {}


## Вышивка на фартуках работников места place: полоски наряда его хозяина.
static func crew_of(place) -> Array:
	if place == null or int(place.get("owner_uid")) < 0:
		return []
	var uid: int = int(place.get("owner_uid"))
	if not Net.is_online():
		# Дворы ботов ярмарки — не хозяйство героя: у копилки Снежка и Ириски флага хозяйства нет, у
		# их работников вышивки — тоже, как в сетевой игре (раньше в одиночной там висел наряд героя).
		return [] if uid == NetCodec.FAIR_FISHER_UID or uid == NetCodec.FAIR_TRADER_UID else local_crew
	if Net.is_client():
		if uid == Chest.owner_tag(int(Net.local_profile.get("uid", 0))):
			return local_crew if Net.patterns_on() else []
		return _crew_of_entry(_peer_by_tag(uid))
	# Хост: свой герой — свой наряд; иначе запись игрока по uid.
	if uid == int(Net.local_profile.get("uid", 0)):
		return local_crew if Net.patterns_on() else []
	for id in Net.peers:
		if int((Net.peers[id] as Dictionary).get("uid", -1)) == uid:
			return _crew_of_entry(Net.peers[id])
	return []


## «Рисунки других котиков» на этом экране: скрыты — и на чужих фартуках их нет (NetPlayers сцены).
## Скрыт рисунок именно этого игрока (ADR-010, § 7е) — и его фартуки простые.
static func _show_art_of(e: Dictionary) -> bool:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var scene: Node = tree.current_scene if tree != null else null
	var np = scene.get("net_players") if scene != null else null
	if np == null:
		return true
	return bool(np.get("show_patterns")) and not Atelier.hides(np.get("hidden_patterns"), e)


static func _peer_by_tag(tag: int) -> Dictionary:
	for id in Net.peers:
		var e: Dictionary = Net.peers[id]
		if int(e.get("otag", -1)) == tag:
			return e
	return {}


## Полоски наряда работникам из записи списка игроков. Чужие рисунки скрыты на этом экране (все
## или этого игрока) — пусто.
static func _crew_of_entry(e: Dictionary) -> Array:
	if e.is_empty() or not Net.patterns_on() or not _show_art_of(e):
		return []
	var code: String = String(e.get("crew", ""))
	if code == "":
		return []
	var shine: int = Atelier.shine_clean(int(e.get("shine", 0)))
	var key: String = String(e.get("nick", ""))
	var hit: Array = _crew_cache.get(key, [])
	if hit.size() == 3 and String(hit[0]) == code and int(hit[1]) == shine:
		return hit[2]
	var runs: Array = Atelier.runs(Atelier.decode(code), 0, shine)
	_crew_cache[key] = [code, shine, runs]
	return runs


## Табличка с именем: тёмная плашка и светлые буквы (кегль — как у ников товарищей,
## на светлом небе читается). at — середина нижней кромки букв.
static func draw_name(canvas: CanvasItem, at: Vector2, text: String) -> void:
	_draw_label(canvas, at, text, C_NAME)


## Во сколько раз подписи над работниками крупнее обычного: на телефоне интерфейс больше в
## два-три раза, а мир — нет, и имена с подписями было не прочесть (плейтест, декабрь 2026).
static func label_scale() -> float:
	return Balance.WORLD_LABEL_TOUCH if UI.touch_on else 1.0


static func _draw_label(canvas: CanvasItem, at: Vector2, text: String, color: Color) -> void:
	var k: float = label_scale()
	var size: int = roundi(float(NAME_FONT) * k)
	var font: Font = ThemeDB.fallback_font
	var w: float = ceilf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)
	var x: float = roundf(at.x - w * 0.5)
	canvas.draw_rect(Rect2(x - 2.0, at.y - roundf(8.0 * k), w + 4.0, roundf(10.0 * k)), C_NAME_BG)
	canvas.draw_string(font, Vector2(x, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## Подпись над табличкой имени: чего ждёт работник («нет сундука», «жду рыбку»).
static func draw_note(canvas: CanvasItem, at: Vector2, text: String) -> void:
	_draw_label(canvas, at, text, C_NOTE)


# ------------------------------------------------------------------ ТАБЛИЧКИ НЕ ЛОЖАТСЯ ДРУГ НА ДРУГА

## Таблички работников, как они стоят сейчас: место (instance id) → [рамка в px мира, идёт ли
## работник, низ таблички на обычной высоте]. По ним табличка поднимается над чужой, а не
## ложится поверх («непонятно, какой котик что делает»). Раньше высоту задавал номер места в
## цепочке соседей слева: работники этажом выше или ниже и те, кто идёт мимо, в счёт не шли —
## их имена и подписи сливались.
##
## Кто кому уступает (порядок не зависит от того, кого кадр нарисовал первым):
##   * табличка того, кто на экране ниже, стоит на месте, верхняя встаёт над ней — так подпись
##     не уезжает далеко от своего котика (этаж — 16 px, табличка с подписью — 21);
##   * на одном этаже стоящий главнее идущего: тот пройдёт мимо, а табличка стоящего не прыгает;
##   * равные — по старшинству места.
static var _label_boxes: Dictionary = {}
## Таблички построек (MachinePlates): постройка (instance id) → рамка в px мира, как её нарисовали.
## Они стоят на месте, а имена работников обходят их сверху — как таблички тех, кто на экране
## ниже: счёт ящика и образец верстака не прячутся под именем котика, идущего мимо.
static var _fixed_boxes: Dictionary = {}
## Зазор между табличками, px мира.
const LABEL_GAP: float = 1.0
## Работники на одном этаже: низ их табличек отличается меньше чем на столько px (мастер у
## верстака покачивается на пиксель — этаж от этого не меняется).
const LABEL_SAME_FLOOR: float = 6.0
## Сколько раз табличка обходит мешающие (над одной может стоять другая).
const LABEL_TRIES: int = 6


## Сколько px от низа букв имени до низа букв подписи над ним.
static func note_rise() -> float:
	var k: float = label_scale()
	return roundf(16.0 * k) - roundf(5.0 * k)


## Рамка таблички на обычной высоте: имя и (если есть) подпись над ним — те же плашки, что
## рисует _draw_label. base — середина нижней кромки букв имени.
static func label_box(base: Vector2, name: String, note: String) -> Rect2:
	var k: float = label_scale()
	var size: int = roundi(float(NAME_FONT) * k)
	var font: Font = ThemeDB.fallback_font
	var w: float = ceilf(font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)
	var top: float = base.y - roundf(8.0 * k)
	if note != "":
		w = maxf(w, ceilf(font.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x))
		top -= note_rise()
	return Rect2(roundf(base.x - w * 0.5) - 2.0, top, w + 4.0, base.y - roundf(8.0 * k) + roundf(10.0 * k) - top)


## Поставить табличку работника места owner_id: box — её рамка на обычной высоте (px мира).
## Табличка встаёт над теми, кому уступает (см. выше), вплотную, но не выше max_lift px:
## дальше она оторвалась бы от котика. Рамка запоминается. Возвращает подъём в px.
static func label_lift(owner_id: int, box: Rect2, walking: bool, max_lift: float) -> float:
	var lift: float = 0.0
	var placed: Rect2 = box
	var gone: int = 0
	var gone_fixed: int = 0
	for attempt in LABEL_TRIES:
		# Верх самой высокой из табличек, что мешают на этой высоте.
		var top: float = INF
		for id in _label_boxes:
			if id == owner_id:
				continue
			if not is_instance_id_valid(id):
				gone = id
				continue
			var e: Array = _label_boxes[id]
			if not _label_first(e, id, box.end.y, walking, owner_id):
				continue
			var r: Rect2 = (e[0] as Rect2).grow(LABEL_GAP)
			if r.intersects(placed):
				top = minf(top, r.position.y)
		for key in _fixed_boxes:
			if not is_instance_id_valid(key):
				gone_fixed = key
				continue
			var fixed: Rect2 = (_fixed_boxes[key] as Rect2).grow(LABEL_GAP)
			if fixed.intersects(placed):
				top = minf(top, fixed.position.y)
		if top == INF:
			break
		lift = minf(max_lift, ceilf(box.end.y - top))
		placed = Rect2(box.position - Vector2(0.0, lift), box.size)
		if lift >= max_lift:
			break
	# Место удалили мимо дерева сцены: его табличку убираем (по одной за раз — реже не бывает).
	if gone != 0:
		_label_boxes.erase(gone)
	if gone_fixed != 0:
		_fixed_boxes.erase(gone_fixed)
	var mine = _label_boxes.get(owner_id)
	if mine is Array:
		mine[0] = placed
		mine[1] = walking
		mine[2] = box.end.y
	else:
		_label_boxes[owner_id] = [placed, walking, box.end.y]
	return lift


## Уступает ли табличка места my_id табличке e места id.
static func _label_first(e: Array, id: int, my_base: float, my_walking: bool, my_id: int) -> bool:
	var dy: float = float(e[2]) - my_base
	if absf(dy) >= LABEL_SAME_FLOOR:
		return dy > 0.0
	if bool(e[1]) != my_walking:
		return my_walking
	return id < my_id


## Таблички нет: работника нет, он за кадром или идёт сквозь стену.
static func label_drop(owner_id: int) -> void:
	_label_boxes.erase(owner_id)


## Табличка постройки key встала в rect (px мира; пустая рамка — таблички больше нет): имена
## работников её обходят (MachineBase.plate_lift). Снятые постройки уходят из учёта сами.
static func label_fixed(key: int, rect: Rect2) -> void:
	if rect.has_area():
		_fixed_boxes[key] = rect
	else:
		_fixed_boxes.erase(key)


## Рамка таблички места owner_id, как она стоит сейчас (пустая — таблички нет).
static func label_rect(owner_id: int) -> Rect2:
	var e = _label_boxes.get(owner_id)
	return e[0] if e is Array else Rect2()


## Список рабочих мест живёт не дольше стольких кадров физики (и пока число построек то же).
const PLACES_KEEP: int = 10
static var _places: Array = []
static var _pails: Array = []
static var _places_count: int = -1
static var _places_frame: int = -1000000
## Сколько раз постройки мира перебирались заново (сторожит сценарий workers_jobs).
static var places_scans: int = 0


## Все рабочие места мира. Место продавца — не постройка: его держит прилавок (Stall.seller); так
## же место носильщика держит ящик заказа (OrderBox.carrier).
##
## Список помнится: работа сама находит работника, и спрашивают о местах часто — каждый
## простаивающий работник раз в секунду, подсказка свободного места каждый кадр. Перебор всех
## построек на большом мире стоил больше миллисекунды за вызов (1400 построек — 1,3 мс; замер,
## декабрь 2026). Заново перебираем, когда поставили постройку (forget_places), когда место из
## списка сняли, когда изменилось число построек или когда список старше PLACES_KEEP кадров —
## последнее на случай, если World.machines правят мимо MachineBase.
static func places() -> Array:
	_refresh_lists()
	return _places.duplicate()


## Все копилки мира — из того же перебора построек, что и рабочие места, и с той же памятью: о
## зонах копилок спрашивают так же часто (FishPail.of_owner — каждое свободное место, к
## которому примеряется работник, и подсказка места каждый кадр). Список не копия: не менять.
static func pails() -> Array:
	_refresh_lists()
	return _pails


static func _refresh_lists() -> void:
	var frame: int = Engine.get_physics_frames()
	var fresh: bool = World.machines.size() == _places_count and frame >= _places_frame \
			and frame - _places_frame < PLACES_KEEP
	if fresh:
		for m in _places:
			if not _stands(m):
				fresh = false
				break
	if fresh:
		for p in _pails:
			if not is_instance_valid(p) or p.is_queued_for_deletion() or World.machines.get((p as FishPail).cell) != p:
				fresh = false
				break
	if not fresh:
		_places = _scan_places()
		_places_count = World.machines.size()
		_places_frame = frame


## Забыть списки мест и копилок: поставили постройку (MachineBase.place_machine) или мир
## сменился (загрузка, новый мир). Следующий вопрос переберёт постройки заново.
static func forget_places() -> void:
	_places = []
	_pails = []
	_places_count = -1


## Место из списка всё ещё стоит в мире: постройка — на своей клетке, продавец — при своём
## прилавке. Снятую постройку из World.machines вынимают сразу, а узел живёт до конца кадра.
static func _stands(m) -> bool:
	if not is_instance_valid(m) or m.is_queued_for_deletion():
		return false
	if m is WorkSeller:
		var stall = (m as WorkSeller).stall
		return stall != null and is_instance_valid(stall) and World.machines.get(stall.cell) == stall
	if m is WorkCarrier:
		var box = (m as WorkCarrier).box
		return box != null and is_instance_valid(box) and World.machines.get(box.cell) == box
	return World.machines.get((m as Workplace).cell) == m


## Один перебор построек мира: рабочие места — ответом, копилки — в _pails.
static func _scan_places() -> Array:
	places_scans += 1
	var out: Array = []
	_pails = []
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		if m is Workplace:
			out.append(m)
		elif m is Stall and (m as Stall).seller != null:
			out.append((m as Stall).seller)
		elif m is OrderBox and (m as OrderBox).carrier != null:
			out.append((m as OrderBox).carrier)
		elif m is FishPail:
			_pails.append(m)
	return out


## Сколько работников у героя с таким uid в этом мире.
static func count_of(hero) -> int:
	var n: int = 0
	for m in places():
		if (m as Workplace).worker > 0 and (m as Workplace).is_owner(hero):
			n += 1
	return n


## Ждёт ли хозяйство героя первого работника: своё место свободно, а не нанят ещё никто.
static func waits_first(hero) -> bool:
	if hero == null or not is_instance_valid(hero) or not waiting_of(WormPets.uid_of(hero)).is_empty():
		return false
	var free: bool = false
	for m in places():
		var w: Workplace = m
		if not w.mine(hero):
			continue
		if w.worker > 0:
			return false
		free = free or w.open_for_hire()
	return free


static func count_world() -> int:
	var n: int = 0
	for m in places():
		if (m as Workplace).worker > 0:
			n += 1
	return n


## Рабочее место, чей работник стоит под точкой мира at (ждёт, отдыхает, спит у места).
## null — под точкой никого. Котик крупнее и заметнее самой удочки или корзины: курсор и
## палец на нём — это «про его место» (подсказка, E, забор). Смотрим только места в клетках
## вокруг точки: работник стоит не дальше клетки от своего места, продавец — в полутора.
static func place_by_worker(at: Vector2) -> Workplace:
	var c: Vector2i = World.world_to_cell(at)
	for dy in range(-1, 3):
		for dx in range(-2, 3):
			var m = World.machines.get(c + Vector2i(dx, dy))
			if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
				continue
			# У прилавка под точкой может стоять его продавец, у ящика заказа — носильщик.
			var w: Workplace = null
			if m is Stall:
				w = (m as Stall).seller
			elif m is OrderBox:
				w = (m as OrderBox).carrier
			else:
				w = m as Workplace
			if w != null and w.worker_box().has_point(at):
				return w
	return null


# ------------------------------------------------------------------ РАБОТА САМА НАХОДИТ РАБОТНИКА

## Сколько работников у хозяина места place ходит туда, где есть дело (без сторожей). Хозяина
## сравниваем по записи места: у клиента в ней метка хоста, и у всех его мест она одна.
static func pool_size(place: Workplace) -> int:
	if place == null or place.owner_uid < 0:
		return 0
	var n: int = 0
	for m in places():
		var w: Workplace = m
		if w.worker > 0 and w.owner_uid == place.owner_uid and w.joins_pool():
			n += 1
	return n


## Есть ли у хозяина места place работник, который может прийти сюда прямо сейчас: не спит,
## получил рыбку за смену и стоит не дальше WORKER_SWITCH_CELLS клеток (без сторожей). По
## этому прилавок без хозяина рядом решает, открыт ли он (Stall).
static func pool_ready(place: Workplace) -> bool:
	if place == null or place.owner_uid < 0:
		return false
	for m in places():
		var w: Workplace = m
		if w.worker <= 0 or w.owner_uid != place.owner_uid or not w.joins_pool() or w._destroyed:
			continue
		if w.state != Workplace.St.IDLE and w.state != Workplace.St.WORK and w.state != Workplace.St.COME:
			continue
		var dc: Vector2i = w.cell - place.cell
		if maxi(absi(dc.x), absi(dc.y)) <= Balance.WORKER_SWITCH_CELLS:
			return true
	return false


## Свободные места того же хозяина, куда может уйти работник места from: не дальше
## WORKER_SWITCH_CELLS клеток, без сторожевых постов — и только в зоне копилок хозяина: там,
## где рыбку за смену взять негде, работнику делать нечего (Workplace.pail_problem).
static func _open_places(from: Workplace) -> Array:
	var out: Array = []
	for m in places():
		var w: Workplace = m
		if w == from or w.worker > 0 or w.owner_uid != from.owner_uid or not w.joins_pool() or w._destroyed \
				or not w.open_for_hire():
			continue
		var dc: Vector2i = w.cell - from.cell
		if maxi(absi(dc.x), absi(dc.y)) <= Balance.WORKER_SWITCH_CELLS and w.pail_problem() == "":
			out.append(w)
	return out


## Сколько секунд работнику идти с места a на место b: клетка — WORKER_STEP секунд. Считаем
## по прямой (шаги по сторонам клеток): дорогу в обход стен знает WorkerPath, а выбирать место
## по ней на каждую ходку дорого.
static func walk_secs(a: Workplace, b: Workplace) -> float:
	var dc: Vector2i = b.cell - a.cell
	return float(absi(dc.x) + absi(dc.y)) * Balance.WORKER_STEP


## Работник места from уходит туда, где есть дело (хост). min_wait — сколько секунд дело на
## свободном месте должно прождать: 0 — у from дела нет, годится любое место с делом;
## WORKER_FAIR_WAIT — у from дело есть, но другое место заждалось. Из подходящих — то, что
## ждёт дольше; дорога в счёт: секунда ходу стоит WORKER_WALK_WEIGHT секунд ожидания. Раньше
## расстояние только рассуживало равных, и котик шёл через всё хозяйство мимо места в пяти
## клетках, которое прождало на секунду меньше. У from дело есть — уходит, только если идти
## стоит: место прождало дольше, чем стоит дорога до него. true — ушёл.
static func reassign(from: Workplace, min_wait: float) -> bool:
	if not Net.is_authority() or from == null or from.worker <= 0 or from.owner_uid < 0 or not from.joins_pool():
		return false
	var best: Workplace = null
	var best_score: float = -INF
	var night: bool = Game.is_night()
	for m in _open_places(from):
		var w: Workplace = m
		if w.want_time() < min_wait or w.job_why() != Workplace.Why.NONE:
			continue
		# Ночью работают только под белым лучом (ADR-036): в темноте он лёг бы спать.
		if night and not w.told_night():
			continue
		var score: float = w.want_time() - Balance.WORKER_WALK_WEIGHT * walk_secs(from, w)
		if min_wait > 0.0 and score <= 0.0:
			continue
		if score > best_score:
			best_score = score
			best = w
	if best == null:
		return false
	var who: String = from.worker_word()
	from.send_worker(best)
	_teach_switch(best, who)
	return true


## Ходка на месте from сделана (хост): зовёт срочное место — туда; иначе работник стоит вахту
## (WORKER_WATCH секунд), и только потом уходит туда, где дело заждалось. true — ушёл.
static func after_trip(from: Workplace) -> bool:
	if answer_call(from):
		return true
	if from == null or from.watch_time() < Balance.WORKER_WATCH:
		return false
	# Зелёный луч держит: пока тут есть дело, работник не уходит туда, где заждались.
	if from.told_call() and from.job_why() == Workplace.Why.NONE:
		return false
	return reassign(from, Balance.WORKER_FAIR_WAIT)


## Срочное место зовёт (Workplace.urgent): работник места from идёт туда, если он ближний из
## тех, кто может прийти, — остальные остаются при своём деле. Зовут и того, кто стоит без
## дела, и того, кто только что кончил ходку; вахта тут не в счёт. true — ушёл.
static func answer_call(from: Workplace) -> bool:
	if not Net.is_authority() or from == null or from.worker <= 0 or from.owner_uid < 0 or not from.joins_pool():
		return false
	# Сам на срочном деле — не уходит: покупатель ждёт его тут.
	if from.urgent() and from.job_why() == Workplace.Why.NONE:
		return false
	var best: Workplace = null
	var best_walk: float = INF
	var night: bool = Game.is_night()   # ночью зовут только места под белым лучом
	# Срочных мест мало (продавец у прилавка) — сначала дешёвое «зовёт ли», потом всё остальное:
	# спрашивают каждую секунду у каждого работника без дела.
	for m in places():
		var w: Workplace = m
		if w == from or w.worker > 0 or not w.urgent() or w.owner_uid != from.owner_uid or w._destroyed \
				or not w.joins_pool() or not w.open_for_hire() \
				or (night and not w.told_night()):
			continue
		var dc: Vector2i = w.cell - from.cell
		if maxi(absi(dc.x), absi(dc.y)) > Balance.WORKER_SWITCH_CELLS or w.job_why() != Workplace.Why.NONE \
				or w.pail_problem() != "":
			continue
		var walk: float = walk_secs(from, w)
		if walk < best_walk and not _closer_hand(w, from, walk):
			best_walk = walk
			best = w
	if best == null:
		return false
	var who: String = from.worker_word()
	from.send_worker(best)
	_teach_switch(best, who)
	return true


## Есть ли у хозяина работник ближе к месту place, чем me (идти me — my_walk секунд), который
## тоже может прийти: работает или ждёт, не спит и не занят срочным делом сам. Кто уже идёт на
## другое место, не в счёт — он дойдёт и возьмётся за своё.
static func _closer_hand(place: Workplace, me: Workplace, my_walk: float) -> bool:
	for m in places():
		var w: Workplace = m
		if w == me or w == place or w.worker <= 0 or w.owner_uid != place.owner_uid or not w.joins_pool() or w._destroyed:
			continue
		if w.state != Workplace.St.IDLE and w.state != Workplace.St.WORK:
			continue
		if w.urgent() and w.job_why() == Workplace.Why.NONE:
			continue
		var dc: Vector2i = w.cell - place.cell
		if maxi(absi(dc.x), absi(dc.y)) > Balance.WORKER_SWITCH_CELLS:
			continue
		if walk_secs(w, place) < my_walk:
			return true
	return false


## Первый переход работника — слово хозяину, раз за игру: работники ходят за делом сами.
## who — имя словом (Workplace.worker_word): строку переводит тот, кому её покажут.
static func _teach_switch(to: Workplace, who: String) -> void:
	var hero: Node2D = to._owner_hero()
	if hero == null or hero.has_meta("jobs_taught") or not hero.has_method("tell"):
		return
	hero.set_meta("jobs_taught", true)
	hero.tell(Tr.pack("%s пошёл туда, где есть дело: теперь %s. Работники сами меняют место, когда на своём делать нечего.",
			[who, to.job_word()]), Color(0.75, 1.0, 0.7))


## Куда перейти работнику места from, которое снимают: свободное место хозяина рядом —
## лучше то, где есть дело, иначе ближнее. null — некуда (сторож своего поста не меняет).
static func spare_place(from: Workplace) -> Workplace:
	if from == null or not from.joins_pool():
		return null
	var best: Workplace = null
	var best_d: int = 1 << 30
	for m in _open_places(from):
		var w: Workplace = m
		var dc: Vector2i = w.cell - from.cell
		var d: int = absi(dc.x) + absi(dc.y) + (0 if w.job_why() == Workplace.Why.NONE else 1000)
		if d < best_d:
			best_d = d
			best = w
	return best


## Работники снятых мест, которым некуда было перейти: очередь хозяина uid в
## Game.workers_waiting — [[номер имени, оплаченная смена, звёзды — если есть], …]. Раньше там помещался один:
## снял два места подряд — второй работник затирал первого.
static func waiting_of(uid: int) -> Array:
	var list = Game.workers_waiting.get(uid)
	return list if list is Array else []


static func push_waiting(uid: int, name_i: int, paid: int, stars: int = 0) -> void:
	var list: Array = waiting_of(uid).duplicate()
	list.append([name_i, paid, stars] if stars > 0 else [name_i, paid])
	Game.workers_waiting[uid] = list


## Первый из ждущих работников хозяина uid ([] — никто не ждёт).
static func pop_waiting(uid: int) -> Array:
	var list: Array = waiting_of(uid).duplicate()
	if list.is_empty():
		return []
	var first: Array = list.pop_front()
	if list.is_empty():
		Game.workers_waiting.erase(uid)
	else:
		Game.workers_waiting[uid] = list
	return first


# ------------------------------------------------------------------ УЧЁБА РАБОТНИКОВ
## Рыбки, что копятся в копилках сверх зарплаты, учат работников: звезда — ходка быстрее на
## Balance.WORKER_SKILL_SPEED, мастеру ночь под белым лучом даром. Учёба остаётся с котиком, где бы
## он ни работал. Покупают строкой доски хозяйства (FarmBoard._school).

## Сколько раз за игру напомнить, что рыбок хватает на учёбу (раз в день, пока никто не учён).
const SCHOOL_TIPS: int = 3


## Рыбок на рассвете: по одной каждому работнику хозяина uid, и сторожам тоже.
static func wages(uid: int) -> int:
	var n: int = 0
	for m in places():
		if (m as Workplace).worker > 0 and (m as Workplace).owner_uid == uid:
			n += Balance.WORKER_PAY
	return n


## Кого учить следующим из мест одного хозяина: у кого звёзд меньше, а при равенстве — чей номер
## имени меньше: строка доски не прыгает, пока на ней палец. null — некого: все мастера. Сторож не
## учится: он ходит дозором, а не за грузом.
static func pupil(mine: Array) -> Workplace:
	var best: Workplace = null
	for m in mine:
		var w: Workplace = m
		if w.worker <= 0 or w.is_master() or not w.joins_pool():
			continue
		if best == null or w.skill < best.skill or (w.skill == best.skill and w.worker < best.worker):
			best = w
	return best


## Цена следующей звезды работника места w (0 — мастер или места без работника).
static func school_price(w: Workplace) -> int:
	return 0 if w == null or w.worker <= 0 or w.is_master() else Balance.WORKER_SKILL_PRICE[w.skill]


## Команда учёбы одним байтом: номер имени и звезда, которую учим. По имени, а не по месту: работник
## мог перейти; звезда — чтобы второй такой же тап не купил следующую.
static func school_arg(w: Workplace) -> int:
	return (w.worker - 1) | ((w.skill + 1) << 4)


## Научить работника героя p (хост). Плата — из всех копилок, рыбки на рассвет каждому работнику
## остаются. Итог {"ok", "text"}: строка — ключ или Tr.pack, переведёт тот, кто прочтёт.
static func teach(p, arg: int) -> Dictionary:
	var res: Dictionary = {"ok": false, "text": ""}
	if not Net.is_authority() or p == null or not is_instance_valid(p):
		return res
	var w: Workplace = null
	for m in places():
		var one: Workplace = m
		if one.worker == (arg & 15) + 1 and one.skill + 1 == arg >> 4 and one.joins_pool() \
				and not one.is_master() and one.is_owner(p):
			w = one
			break
	if w == null:
		return res
	var uid: int = w.owner_uid
	var price: int = school_price(w)
	var need: int = price + wages(uid)
	if FishPail.treasury(uid) < need or not FishPail.pay_all(uid, price):
		res["text"] = Tr.pack("На учёбу мало рыбок: в копилках %d, а нужно %d — вместе с зарплатой на рассвете.",
				[FishPail.treasury(uid), need])
		return res
	w.skill += 1
	w._pet_t = 1.6
	w._sound("coin", -6.0, 1.2)
	w.queue_redraw()
	PlayDiary.act(p, "teach", w.worker - 1)
	res["ok"] = true
	if w.is_master():
		res["text"] = Tr.pack("%s теперь мастер ★★★: ходка быстрее на %d %%, а ночью под белым лучом он работает даром.",
				[w.worker_word(), roundi(Balance.WORKER_SKILL_SPEED * 100.0 * float(w.skill))])
	else:
		res["text"] = Tr.pack("%s выучился %s: ходка быстрее на %d %%.",
				[w.worker_word(), "★".repeat(w.skill), roundi(Balance.WORKER_SKILL_SPEED * 100.0 * float(w.skill))])
	return res


## Работник места w взял рыбку за смену, а в копилках ещё много (хост): хозяину — что с ними делать.
## Не чаще раза в день, SCHOOL_TIPS раз за игру и пока никто не учён; рыбок — с запасом на три рассвета.
static func tip_school(w: Workplace) -> void:
	if Game.on_paper:
		return
	var hero: Node2D = w._owner_hero()
	if hero == null or not hero.has_method("tell"):
		return
	var mine: Array = places().filter(func(m) -> bool: return (m as Workplace).owner_uid == w.owner_uid)
	if YardFeast.ripe(mine):
		YardFeast.tip(w, hero)
		return
	var said: int = int(hero.get_meta("school_tips", 0))
	if said >= SCHOOL_TIPS or int(hero.get_meta("school_tip_day", -1)) == Game.day_number or pupil(mine) == null:
		return
	var have: int = FishPail.treasury(w.owner_uid)
	if have < Balance.WORKER_SKILL_PRICE[0] + wages(w.owner_uid) * 3:
		return
	hero.set_meta("school_tips", said + 1)
	hero.set_meta("school_tip_day", Game.day_number)
	hero.tell(Tr.pack("В копилках накопилось рыбок: %d. Научи работника — журнал, вкладка «Хозяйство».", [have]), Color(0.75, 1.0, 0.7))


## Ближайшее к точке свободное рабочее место героя (не дальше WORKER_HIRE_CELLS клеток).
## Место в зоне копилки — раньше места вне зон, даже если то ближе: вне зон рыбку за смену
## взять негде, и нанятый туда после первой смены сел бы ждать.
static func free_place(hero, at: Vector2) -> Workplace:
	var best: Workplace = null
	var best_d: float = INF
	var best_zone: bool = false
	var reach: float = float(Balance.WORKER_HIRE_CELLS * World.TILE)
	for m in places():
		var w: Workplace = m
		if w.worker > 0 or not w.is_owner(hero) or not w.open_for_hire():
			continue
		var d: float = w.global_position.distance_to(at)
		if d > reach:
			continue
		var zone: bool = w.pail_problem() == ""
		if best == null or (zone and not best_zone) or (zone == best_zone and d <= best_d):
			best_d = d
			best = w
			best_zone = zone
	return best


## Котика расколдовал hero в точке at (хост): есть свободное место — остаётся работать.
## Итог: {"place": рабочее место, куда он нанялся (null — не остался), "text": строка
## герою — кто остался и чем занят или почему не остался ("" — сказать нечего)}. Строка — ключ
## или Tr.pack: хост говорит её и герою клиента, переведёт тот, кто прочтёт (Tr.shown).
static func hire(hero, at: Vector2) -> Dictionary:
	var res: Dictionary = {"place": null, "text": ""}
	if not Net.is_authority() or hero == null or not is_instance_valid(hero):
		return res
	var place: Workplace = free_place(hero, at)
	if place == null:
		res["text"] = _why_no_place(hero)
		return res
	# Работники, что ждут новое место, тоже в счёт: иначе снял места — и нанял сверх предела.
	if count_of(hero) + waiting_of(WormPets.uid_of(hero)).size() >= limit_of(hero):
		res["text"] = _note_limit(hero)
		return res
	if count_world() >= Balance.WORKERS_PER_WORLD:
		res["text"] = Tr.pack("В этом мире уже работают %d котиков — новым места нет.", [Balance.WORKERS_PER_WORLD])
		return res
	var c: Vector2i = World.world_to_cell(at)
	place.hire(hero, free_name(hero, c.x * 31 + c.y * 17 + Game.ninjas_freed))
	res["place"] = place
	# Первый работник — ещё и где смотреть за хозяйством.
	var board: String = Tr.word(NOTE_BOARD) if count_of(hero) == 1 else ""
	# TRANSLATORS: имя работника, чем он занят («собирает плоды у корзины»); в конце — совет с пробелом или пусто
	res["text"] = Tr.pack("%s остался работать: %s. Первая смена — даром, дальше — рыбка за смену из копилки.%s",
			[place.worker_word(), place.job_word(), Tr.pack(" %s", [board]) if board != "" else ""])
	return res


## Ниндзя в этом мире не водятся (файл мира: rules.mobs.ninja — false), и работники приходят сами. Иначе
## хозяйство там не начиналось бы никогда: рецепты корзины, тележки, копилки, верстака, поста, ящика
## заказа и пенька открывает первый расколдованный котик, а доска хозяйства велела расколдовать его ночью.
## В мастерской место занимают тапом — там гостей нет.
static func come_alone() -> bool:
	return not Game.creative and not WorldPack.mob_on("ninja")


## Рассвет в мире без ниндзя (хост): к каждому живому герою заглядывает один котик. Есть свободное место —
## остаётся работать, где бы ни был хозяин; с первым гостем открываются рецепты хозяйства, как с первым
## расколдованным ниндзя (NinjaCat._free_cat). Места нет — молчит: зовут к нему карточка и доска.
## Итог — строки героям [герой, строка, цвет]: их говорит Game._farm_tell после строки «День N».
static func dawn_guests(heroes: Array) -> Array:
	var said: Array = []
	if not Net.is_authority() or not come_alone() or Game.in_mission():
		return said
	for h in heroes:
		if h == null or not is_instance_valid(h) or h.dead or h.server_ghost or h.get("inv") == null:
			continue
		var res: Dictionary = {}
		for m in places():
			var w: Workplace = m
			if w.worker <= 0 and w.is_owner(h) and w.open_for_hire():
				res = hire(h, w.global_position)
				break
		var first: bool = not h.inv.has_seen(IDs.I.WORK_BASKET)
		if first:
			h.inv.mark_seen(IDs.I.WORK_BASKET)
		if res.get("place") != null:
			said.append([h, Tr.pack("Утром пришёл котик: «Мур! Помогу?» %s", [res["text"]]), GUEST_COLOR])
		elif first:
			said.append([h, GUEST_FIRST, GUEST_COLOR])
	return said


## Номер имени новому работнику: по seed, но не тот, что уже носит работник этого хозяина
## (и тот, что ждёт переезда). Без этого два котика, расколдованные рядом, выходили тёзками:
## 31 ≡ −1 по модулю числа имён, и клетка правее со следующим счётом давала тот же номер (#593).
## Имя, которое здесь уже носит житель или хранитель мира (known_here), достаётся последним:
## по Мурграду ходили бы два Уголька — разведчик и грузчик (ADR-039, правило 10).
static func free_name(hero, seed: int) -> int:
	var n: int = NAMES.size()
	var taken: Dictionary = {}
	for m in places():
		var w: Workplace = m
		if w.worker > 0 and w.is_owner(hero):
			taken[w.worker - 1] = true
	for rec in waiting_of(WormPets.uid_of(hero)):
		taken[posmod(int(rec[0]), n)] = true
	for with_known in [false, true]:
		for k in n:
			var i: int = posmod(seed + k, n)
			if not taken.has(i) and (with_known or not known_here(i)):
				return i
	return posmod(seed, n)


## Имя номер i здесь уже знают: так зовут жителя деревни («Уголёк-разведчик») или хранителя
## нашего мира (Пончик в Мурграде).
static func known_here(i: int) -> bool:
	var name: String = NAMES[posmod(i, NAMES.size())]
	for k in Village.count():
		if Village.npc_name(k).contains(name):
			return true
	return String(WorldPack.keeper().get("name", "")) == name


## То же одной строкой — как её прочтёт герой.
static func try_hire(hero, at: Vector2) -> String:
	return Tr.shown(String(hire(hero, at)["text"]))


## Сколько работников может держать hero: WORKERS_PER_HERO и ещё по одному за каждую звезду
## его прилавка со второй (Farm.WORKER_STARS, docs/workers.md § 8).
static func limit_of(hero) -> int:
	return Balance.WORKERS_PER_HERO + Farm.worker_bonus(Farm.stars_of(WormPets.uid_of(hero)))


static func _note_limit(hero) -> String:
	var n: int = limit_of(hero)
	var stars: int = Farm.stars_of(WormPets.uid_of(hero))
	var more: String = ""
	for need in Farm.WORKER_STARS:
		if stars < int(need):
			more = Tr.pack(" Ещё одного откроет %s звезда прилавка.", [Tr.word(Farm.STAR_WORDS[int(need)])])
			break
	# TRANSLATORS: сколько работников, слово «работник» по числу; в конце — совет со звездой или пусто
	return Tr.pack("У тебя уже %d %s — больше котиков хозяйству не прокормить.%s", [n,
			Tr.plural(n, ["работник", "работника", "работников"]), more])


## Свободного места в досягаемости нет: своих мест нет вовсе, все заняты или свободное
## дальше WORKER_HIRE_CELLS клеток. Все заняты и работников уже предел — про предел.
static func _why_no_place(hero) -> String:
	var own: int = 0
	var free: int = 0
	for m in places():
		var w: Workplace = m
		if not w.is_owner(hero):
			continue
		own += 1
		if w.worker <= 0:
			free += 1
	# Слово каталога, а не ключ как есть: строку вставляют и в «Котик-ниндзя расколдован! %s».
	if own == 0:
		return Tr.word(NOTE_NO_PLACE)
	if free > 0:
		return Tr.word(NOTE_FAR)
	return _note_limit(hero) if own - free >= limit_of(hero) else Tr.word(NOTE_BUSY)

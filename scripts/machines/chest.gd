class_name Chest
extends MachineBase
## Сундук для хранения: 24 ячейки. Кладут и забирают сами раздатчик, пресс, тележка возчика
## и ручной червь; огонёк и горелка рядом берут из него топливо.

const CAP: int = 24

var slots: Array[ItemStack] = []
## Кто поставил. -1 — ещё ничей (свой для просящего перенос метки). Чужой uid отказывает.
var owner_uid: int = -1
## Клиент: пуст ли сундук по слову хоста — 0 не сказано (хост прежней сборки), FILL_EMPTY
## или FILL_SOME. Содержимое клиенту идёт, только пока сундук открыт (InvOps), а подсказке
## и кнопке «Забрать» надо знать это всегда: ящик червя наполняет червь, сундук — тележка.
## Без этого на телефоне в сети кнопка «Забрать» горела у ящика с грузом, а тап по ней
## отвечал «сундук не пуст».
const FILL_EMPTY: int = 1
const FILL_SOME: int = 2
var net_fill: int = 0
## Клиент: слово хоста о замке (NetLapse, ADR-018 § 3.5) — в том же байте, старшие биты.
## NF_AWAY — хозяина нет в мире выделенного сервера: сундук заперт для всех, кто сейчас в нём
## (хозяин бы открыл). Следом четыре бита — через сколько дней сундук станет общим, когда
## осталось меньше NetLapse.SOON_DAYS (0 — не скоро или срока нет). Раньше клиент узнавал о
## замке только из отказа хоста: ячейки и кнопка «Забрать» выглядели как обычно.
## Сборка без этих битов читала байт числом 0…2: запертый пустой сундук она видит непустым —
## забрать его всё равно нельзя.
const FILL_MASK: int = 3
const NF_AWAY: int = 4
const NF_DAYS_SHIFT: int = 3
const NF_DAYS_MASK: int = 15
var net_locked: bool = false
var net_days: int = 0
## Клиент: сундук хозяйский (NetLapse.guarded, Ф1 эпика #1516): на выделенном сервере брать из него
## может только хозяин — и при нём, и без него. Бит в байте флагов базы (№ 1): база пишет туда
## только поворот (биты 4–5), рубильник генератора (2–3) у сундука не бывает. Свой ли это сундук,
## клиент решает сам по метке хозяина (owned_by): хозяину — открыт, остальным — заперт. Прежняя
## сборка бит не читает: при хозяине сундук у неё выглядит открытым, а взять не даёт хост, словами.
const NF_GUARD: int = 64
var net_guard: bool = false
## Клиент, сундук соседа (ADR-009 § 21): что в нём числится за героем этого экрана — предмет →
## штук. Приходит хвостом кадра CHEST (InvOps); у хоста и в одиночной игре — KeeperPost.mine_of.
var client_mine: Dictionary = {}
## Клиент: хост прислал содержимое закрытого сундука, пока герой рядом (InvOps, «что внутри»). Без
## этого ячейки закрытого сундука у клиента — прошлогодние, и говорить по ним нельзя.
var net_peek: bool = false
## «Замочек» (ADR-007, этап 2): личный запас хозяина — хозяйство сундук не трогает. Работники не
## берут из него и не кладут в него, прилавок не продаёт, ракета не грузит, гондола и печка
## пропускают (Workplace.chests_near). Постройки вплотную — раздатчик, тележка, горелка, огонёк,
## пресс, кормушка, заводной котик — берут, как раньше: их ставят к сундуку нарочно. Вешает и
## снимает хозяин кнопкой в окне сундука (set_stash); только у обычного сундука: у ящиков червя
## и заказа свой смысл. Клиенту — бит NF_STASH в байте записи сети.
var stash: bool = false
## Бит замочка в байте записи сети (№ 2): младшие семь заняты наполнением, замком и сроком.
const NF_STASH: int = 128
## Команда окна (InvOp.NEURON: клетка, действие, аргумент): повесить замочек (arg 1) или снять (0).
## Аргумент — нужное состояние, а не «переключить»: повторная команда из-за задержки сети не
## снимет только что повешенный замочек.
const ACT_STASH: int = 1
## Ответы на кнопку замочка (Tr.pack не нужен: строки целиком, переводит тот, кто показывает).
const STASH_ON: String = "Замочек повешен: работники, прилавок и ракета этот сундук не трогают"   # i18n: таблица
const STASH_OFF: String = "Замочек снят: хозяйство снова берёт из сундука и кладёт в него"   # i18n: таблица
const STASH_FOREIGN: String = "Замочек вешает хозяин сундука"   # i18n: таблица
const STASH_FIXED: String = "На этот сундук замочек не вешают"   # i18n: таблица
## Цвет своего замочка — латунь, как засов на крышке; чужой замок (сундук другого игрока) — сталь.
const C_STASH: Color = Color("#FFC94A")
## Замок со значками (LockSigns; ADR-018 § 3.5, решение владельца 25.12.2026, #984) — на выделенном сервере
## вместо «сундук только хозяину»: три значка, 64 варианта, кто угадал, тот пользуется. Номер замка
## 1…64, 0 — замка нет и сундук открыт всем, −1 — файл старше замков (NetLapse.adopt_locks). Номер знает
## хост; хозяину и тем, кто угадал, он идёт личным кадром (NetLapse.lock_view), остальным — только «замок
## висит» (NF_GUARD). Только у обычного сундука: ящики червя и заказа — как раньше, своего хозяина.
var lock: int = 0
## uid тех, кто угадал значки: им сундук открыт, пока хозяин значки не сменит.
var solved: Array = []
const SOLVED_MAX: int = 16
## Команды окна (InvOp.NEURON): хозяин вешает замок arg (0 — снять), гость пробует arg.
const ACT_LOCK: int = 2
const ACT_TRY: int = 3
## Ответы: строки целиком, переводит тот, кто показывает.
const LOCK_ON: String = "Замок повешен: кто угадает три значка, тот и пользуется"   # i18n: таблица
const LOCK_OFF: String = "Замок снят: сундук открыт всем"   # i18n: таблица
const LOCK_FOREIGN: String = "Замок вешает хозяин сундука"   # i18n: таблица
const LOCK_FIXED: String = "На этот сундук замок со значками не вешают"   # i18n: таблица
const LOCK_RIGHT: String = "Щёлк! Значки верные: теперь сундук открыт и для тебя"   # i18n: таблица
const LOCK_WRONG: String = "Не подошло — попробуй другие значки"   # i18n: таблица
const LOCK_SLOW: String = "Замок ещё щёлкает — подожди секунду"   # i18n: таблица
const LOCK_FREE: String = "Сундук и так открыт"   # i18n: таблица


func _init() -> void:
	kind = "Chest"
	z_index = 3
	slots.resize(CAP)
	for i in CAP:
		slots[i] = ItemStack.new()


## Датчику вплотную (ADR-036): «ЯЩИК» — нет пустой ячейки (BeamSensor.full_box) или заводной шахтёр
## докопал и ждёт, что руду заберут; «ПУСТО» — пусто всё.
func sense_full() -> bool:
	return BeamSensor.full_box(self) or waiting_miner() != null


## Пульт вплотную, чей котик докопал в этот сундук и стоит (ClockworkConsole.ore_waits). null — нет.
## Ящик заказа и ящик червя о себе говорят числами, их забирает не хозяин — их это не касается.
func waiting_miner() -> ClockworkConsole:
	if kind != "Chest":
		return null
	for d in BeamSensor.SIDES:
		var m = World.machines.get(cell + d)
		if m is ClockworkConsole and is_instance_valid(m) and (m as ClockworkConsole).supply() == self \
				and (m as ClockworkConsole).ore_waits():
			return m
	return null


func sense_low() -> bool:
	for s in slots:
		if not s.is_empty():
			return false
	return true


func receive_item(item_id: int, count: int) -> int:
	for s in slots:
		if s.is_empty():
			s.id = item_id
			s.count = count
			queue_redraw()
			return 0
		if s.id == item_id and s.count < DB.item_max_stack(item_id):
			var room: int = DB.item_max_stack(item_id) - s.count
			var take: int = mini(room, count)
			s.count += take
			queue_redraw()
			return count - take
	return count


## Выдать один предмет манипулятору (#30). filter — только этот id (NONE — любой);
## accepts — дополнительная проверка «возьмёт ли приёмник» (пустой Callable — да).
## Возвращает id выданного предмета или IDs.I.NONE.
func take_any(filter: int = IDs.I.NONE, accepts: Callable = Callable()) -> int:
	for s in slots:
		if s.is_empty():
			continue
		if filter != IDs.I.NONE and s.id != filter:
			continue
		if accepts.is_valid() and not bool(accepts.call(s.id)):
			continue
		var id: int = s.id
		s.take(1)
		queue_redraw()
		return id
	return IDs.I.NONE


## Прямой маршрут корзины: свой обычный сундук, не склад соседа или ящик заказа.
func stores_garden_crop(owner: int) -> bool:
	return kind == "Chest" and owner >= 0 and owner_uid == owner and not kept and not permanent


## Пуст ли сундук (ни одного предмета). У клиента — по слову хоста, если оно пришло:
## свои ячейки закрытого сундука у него устаревают.
func is_empty() -> bool:
	if net_fill != 0 and Net.is_client():
		return net_fill == FILL_EMPTY
	for s in slots:
		if s != null and not s.is_empty():
			return false
	return true


## Свой ли это склад для героя hero: сундук или ящик заказа, который поставил он, ничей сундук из
## старого мира или сундук лагеря. Тайник руины и небесный, сундук соседа, запертый и соперника по
## ярмарке — нет: про них говорит только открытая крышка. Ящик червя — тоже нет: в нём груз рейса.
func home_for(hero) -> bool:
	if (kind != "Chest" and not (self is OrderBox)) or is_queued_for_deletion() or locked_to(hero):
		return false
	if cell == World.camp_chest_cell:
		return true
	if permanent or kept or neighbour() != null or not owned_by(WormPets.uid_of(hero)):
		return false
	return owner_uid >= 0 or not _treasure()


## Тайник руины или небесный: что в нём, игрок узнаёт, открыв.
func _treasure() -> bool:
	for found in World.ruin_caches:
		if is_same(found.get("chest"), self):
			return true
	return is_same(World.sky_cache.get("chest"), self)


## Сколько видов вещей помещается на плашке над сундуком.
const PEEK_KINDS: int = 5


## Что лежит в закрытом сундуке — для плашки над ним (HUD): [[предмет, штук], …], чего больше — то
## раньше, не длиннее PEEK_KINDS; остальные виды — последней парой [NONE, сколько видов]. Пустой
## сундук — [[NONE, 0]]. Пусто — говорить нечего: сундук не свой (home_for), у него своя табличка
## (ящики заказа и червя) или хост ещё не сказал, что внутри. Игра ребёнка 23.12.2026: 43 окна
## сундука за партию, почти все по 3–6 секунд — заглянуть и закрыть.
func peek_for(hero) -> Array:
	if kind != "Chest" or not home_for(hero) or (Net.is_client() and not net_peek):
		return []
	var sums: Dictionary = {}
	for s in slots:
		if not s.is_empty():
			sums[s.id] = int(sums.get(s.id, 0)) + s.count
	if sums.is_empty():
		return [[IDs.I.NONE, 0]]
	var out: Array = []
	for id in sums:
		out.append([int(id), int(sums[id])])
	out.sort_custom(func(a, b) -> bool:
		return int(a[1]) > int(b[1]) or (int(a[1]) == int(b[1]) and int(a[0]) < int(b[0])))
	var more: int = out.size() - PEEK_KINDS
	if more > 0:
		out.resize(PEEK_KINDS)
		out.append([IDs.I.NONE, more])
	return out


## Лежит ли в сундуке вещь id.
func holds(id: int) -> bool:
	for s in slots:
		if not s.is_empty() and s.id == id:
			return true
	return false


## Цвет замка на сундуке, запертом для того, кто смотрит: холодная сталь вместо жёлтого.
const C_LOCKED: Color = Color("#8FA6C4")


func _draw() -> void:
	# Кремовый ящик-контейнер: крышка отделена рамой, жёлтый замок по центру,
	# рёбра жёсткости по бокам.
	_draw_body(BODY, true, false)
	draw_rect(Rect2(-7.0, -3.0, 14.0, 2.0), C_FRAME)
	draw_rect(Rect2(-5.0, 0.0, 1.0, 6.0), C_METAL_D)
	draw_rect(Rect2(4.0, 0.0, 1.0, 6.0), C_METAL_D)
	if locked_to(Game.player):
		# Чужой сундук (хозяин в мире или нет): замок стальной и с дужкой — издали видно, что взять
		# нельзя.
		_draw_padlock(Vector2(0.0, -2.0))
		if sign_lock():
			_draw_lock_dots(C_LOCKED)
		return
	if sign_lock():
		_draw_lock_dots(C_STASH)
	if stash:
		# Замочек хозяина: тот же замок с дужкой, но латунный — «моё, хозяйство не трогает».
		_draw_padlock(Vector2(0.0, -2.0), C_STASH)
		return
	draw_rect(Rect2(-2.0, -3.0, 4.0, 4.0), C_HAZARD)
	draw_rect(Rect2(-1.0, -2.0, 2.0, 1.0), C_FRAME)


## Замок с дужкой — знак «чужое: взять нельзя» (сталь) на сундуке и на ящиках
## запроса и заказа (у них свой рисунок) и замочек хозяина (латунь, stash). at — середина замка.
func _draw_padlock(at: Vector2, col: Color = C_LOCKED) -> void:
	draw_rect(Rect2(at.x - 2.0, at.y - 4.0, 4.0, 1.0), col)
	draw_rect(Rect2(at.x - 2.0, at.y - 3.0, 1.0, 2.0), col)
	draw_rect(Rect2(at.x + 1.0, at.y - 3.0, 1.0, 2.0), col)
	draw_rect(Rect2(at.x - 3.0, at.y - 1.0, 6.0, 5.0), col)
	draw_rect(Rect2(at.x - 1.0, at.y + 1.0, 2.0, 2.0), C_FRAME)


## Три точки под крышкой — «замок со значками»: стальные, пока не угадал, латунные — открыт для тебя.
func _draw_lock_dots(col: Color) -> void:
	draw_rect(Rect2(-5.0, 3.0, 10.0, 3.0), C_FRAME)
	for i in LockSigns.PLACES:
		draw_rect(Rect2(-4.0 + float(i) * 3.0, 4.0, 2.0, 1.0), col)


## Висит ли на сундуке замок со значками. У клиента — по слову хоста (NF_GUARD).
func sign_lock() -> bool:
	return kind == "Chest" and neighbour() == null and (net_guard if Net.is_client() else lock > 0 and NetLapse.guarded(self))


## Сундук соседа по миру (KeeperPost, ADR-009 § 21): тот, что мир поставил справа от его
## таблички. Положить в него можно, взять — только своё (KeeperPost.take_mine): запас сосед
## добывал сам. null — обычный сундук. Считают и хост, и клиент: табличка и сундук — в мире у
## обоих. В мастерской замка нет: там мир правят, а не играют.
func neighbour() -> KeeperPost:
	if not permanent or Game.creative:
		return null
	var post = World.machines.get(cell + Vector2i(-1, 0))
	if not (post is KeeperPost) or not is_instance_valid(post) or (post as KeeperPost).rules().is_empty():
		return null
	return post if (post as KeeperPost).chest() == self else null


## Заперт ли сундук для героя hero: положить можно, взять и забрать сам сундук — нет. Заперт
## сундук соседа по миру (для всех, всегда) и сундук игрока на выделенном сервере для всех, кроме
## хозяина и его друзей хозяйства, — и при хозяине, и без него (NetLapse, Ф1 и Ф2): у хоста — по
## правилу, у клиента — по слову хоста (NF_GUARD, Msg.FRIENDS) и метке хозяина.
func locked_to(hero) -> bool:
	if neighbour() != null:
		return true
	if Net.is_client():
		# Хозяин делит хозяйство с этим игроком (Ф2) — сундук у него на экране открыт, и пока хозяина
		# нет в мире тоже: о друзьях клиенту говорит хост (Msg.FRIENDS, NetLapse.shares_with_me).
		if not (net_locked or net_guard) or NetLapse.shares_with_me(owner_uid) or NetLapse.net_open.has(cell):
			return false
		return not owned_by(WormPets.uid_of(hero))
	return NetLapse.locked(self, hero)


## Хозяина этого сундука сейчас нет в мире выделенного сервера: тогда слова о замке говорят и об
## этом, и о сроке. У хоста — по правилу, у клиента — по слову хоста.
func owner_away() -> bool:
	return net_locked if Net.is_client() else NetLapse.away(self)


## Через сколько дней запертый сундук станет общим, когда осталось меньше NetLapse.SOON_DAYS
## (0 — не скоро, срока нет или сундук не заперт). У клиента — по слову хоста.
func days_to_free() -> int:
	if neighbour() != null:
		return 0   # сундук соседа общим не станет
	return net_days if Net.is_client() else NetLapse.days_left(self)


## Что сказать о запертом сундуке: чей он, что с ним можно (pickup — хотели забрать его самого)
## и — когда срок близко — через сколько дней он станет общим. Ник хозяина знает только хост.
func locked_line(pickup: bool = false) -> String:
	return Tr.shown(locked_pack(pickup))


## То же для Tr.pack: хост отвечает так и герою клиента (команда в окне сундука) — переведёт он сам.
func locked_pack(pickup: bool = false) -> String:
	if neighbour() != null:
		# i18n: таблица
		return "Это сундук соседа: забрать его нельзя." if pickup \
				else "Это запас соседа: положить можно, взять — нет. Своё вернёт кнопка «Забрать своё»."
	var line: String = NetLapse.sign_pack(0 if Net.is_client() else owner_uid) if sign_lock() and not pickup \
			else NetLapse.locked_pack(0 if Net.is_client() else owner_uid, pickup, owner_away())
	var soon: String = NetLapse.soon_pack(days_to_free())
	return line if soon == "" else Tr.join([Tr.part(line), soon], " ")


## Подсказка у запертого сундука (плашка над хотбаром): взять нельзя, открыть и положить —
## можно; срок близко — через сколько дней он станет общим. Состояние — первым: на телефоне от
## плашки остаётся кусок до « · ».
func locked_hint() -> String:
	if neighbour() != null:
		return Tr.s("Сундук соседа: взять — только своё · [E] — открыть")
	if sign_lock():
		var left: String = NetLapse.soon_short(days_to_free())
		return Tr.s("Замок: угадай три значка · [E] — открыть") if left == "" \
				else Tr.f("Замок, {soon} · [E] — открыть", {"soon": left})
	if not owner_away():
		return Tr.s("Заперт: чужой сундук · [E] — открыть")
	var soon: String = NetLapse.soon_short(days_to_free())
	if soon != "":
		return Tr.f("Заперт, {soon} · [E] — открыть", {"soon": soon})
	return Tr.s("Заперт: хозяина нет в мире · [E] — открыть")


## Почему герою hero нельзя менять настройки ящика — что носить червю и сколько держать (ящик
## запроса), заказы (ящик заказа), образец поворотом: ящик заперт — он чужой (хозяин в мире или
## нет, Ф1). "" — можно. Настройки — часть хозяйства: пока хозяина нет, оно работает так, как он его
## оставил; при нём их меняет он сам.
func settings_denied(hero) -> String:
	return Tr.shown(settings_pack(hero))


## То же ключом или Tr.pack: отказ команде окна клиента хост шлёт ему — переведёт он сам.
func settings_pack(hero) -> String:
	if not locked_to(hero):
		return ""
	return NetLapse.settings_pack(0 if Net.is_client() else owner_uid, days_to_free(), owner_away())


## Можно ли герою hero повесить или снять замочек: "" — можно, иначе ключ отказа (переводит тот,
## кто показывает: хост шлёт его и герою клиента). Замочек — только у обычного сундука хозяина:
## не у ящиков червя и заказа, не у сундука лагеря, тайника руины и сундука соседа; чужому —
## нет; пока хозяина нет в мире выделенного сервера — тоже нет (settings_pack): хозяйство без
## него работает так, как он его оставил.
func stash_pack(hero) -> String:
	if kind != "Chest" or permanent or cell == World.camp_chest_cell or neighbour() != null:
		return STASH_FIXED
	var denied: String = settings_pack(hero)
	if denied != "":
		return denied
	if not owned_by(WormPets.uid_of(hero)):
		return STASH_FOREIGN
	return ""


## Повесить (on) или снять замочек по просьбе героя hero (хост и одиночная игра; клиент шлёт
## команду окна ACT_STASH). Ответ — ключ строки для окна: что теперь с сундуком или почему нельзя.
func set_stash(hero, on: bool) -> String:
	var denied: String = stash_pack(hero)
	if denied != "":
		return denied
	if stash != on:
		stash = on
		queue_redraw()
	return STASH_ON if on else STASH_OFF


## Можно ли герою hero повесить, сменить или снять замок со значками: "" — можно, иначе ключ отказа.
## Замок — правило выделенного сервера (NetLapse), и вешает его только хозяин обычного сундука.
func lock_pack(hero) -> String:
	if kind != "Chest" or permanent or cell == World.camp_chest_cell or neighbour() != null or not NetLapse.friends_on():
		return LOCK_FIXED
	return "" if owner_uid >= 0 and owned_by(WormPets.uid_of(hero)) else LOCK_FOREIGN


## Повесить замок code (0 — снять) по просьбе героя hero (хост). Сменил значки — угадывать заново.
func set_lock(hero, code: int) -> String:
	var denied: String = lock_pack(hero)
	if denied != "":
		return denied
	if code != lock:
		lock = LockSigns.clean(code)
		solved = []
		queue_redraw()
		NetLapse.publish_friends()
	return LOCK_ON if lock > 0 else LOCK_OFF


## Гость hero пробует значки code (хост). Подошло — сундук открыт ему, а хозяину об этом говорят.
func try_lock(hero, code: int) -> String:
	if not sign_lock() or not locked_to(hero):
		return LOCK_FREE
	var uid: int = WormPets.uid_of(hero)
	if not NetLapse.may_try(uid):
		return LOCK_SLOW
	if code != lock:
		return LOCK_WRONG
	solved.append(uid)
	while solved.size() > SOLVED_MAX:
		solved.pop_front()
	queue_redraw()
	NetLapse.tell_solved(self, hero)
	NetLapse.publish_friends()
	return LOCK_RIGHT


## Команда окна сундука от героя клиента (InvOps, InvOp.NEURON): у обычного сундука — замочек и замок со
## значками. Ящики червя и заказа отвечают своими командами (их net_cmd).
func net_cmd(p, act: int, arg: int) -> String:
	match act:
		ACT_STASH:
			return set_stash(p, arg != 0)
		ACT_LOCK:
			return set_lock(p, arg)
		ACT_TRY:
			return try_lock(p, arg)
	return ""


## Отдаёт ли сундук вещи постройке taker (раздатчик, горелка, огонёк, пресс, тележка, верстак,
## прилавок, почтовая площадка, кормушка, заводной котик). Нет — когда хозяина сундука нет в
## мире выделенного сервера, а постройка чужая (NetLapse.locked_for): замок закрывает сундук и
## от машин. Тому, кто поставил постройку, об отказе говорится один раз. Класть в такой сундук
## можно всем.
func gives_to(taker) -> bool:
	var owner_bot: int = Game.fair.sites.bot_id(owner_uid)
	# Хозяин постройки — owner_uid, а у пульта, огонька и раздатчика — кто поставил (keeper_of).
	var buyer: int = Game.fair.sites.bot_id(NetLapse.keeper_of(taker))
	if owner_bot != 0 or buyer != 0:
		return owner_bot == buyer
	# Сундук соседа по миру отдаёт только машинам его же построек: иначе замок обходился бы
	# раздатчиком, тележкой или заводным котиком у его сундука.
	var post: KeeperPost = neighbour()
	if post != null:
		if taker != null and is_instance_valid(taker) and bool(taker.get("kept")):
			return true
		post.tell_no_take(taker)
		return false
	if not NetLapse.locked_for(self, taker):
		return true
	NetLapse.tell_refused(self, taker)
	return false


## Сундук хозяина, которого сейчас нет в мире выделенного сервера, чужому не забрать: в него
## можно только положить (NetLapse). Хост спрашивает про героя, который снимает; клиент знает
## о замке из записи сети — плашка «Забрать» у такого сундука молчит. Другу хозяйства (Ф2) замка
## нет: пустой сундук он уносит, как сам хозяин, — как и другие постройки хозяина (Ф5).
func pickup_denied_for(hero) -> String:
	if locked_to(hero):
		return locked_pack(true)
	return super(hero)


## Сундук соседа по миру тени и налёты не берут, как и его табличку: иначе запас высыпался бы
## на землю — бери кто хочет.
func take_damage(amount: float) -> void:
	if neighbour() != null:
		return
	super(amount)


## Сундук сняли или снесли — содержимое на землю, ничего не пропадает: высыпанное ждёт
## хозяина и не рассыпается по сроку уборки (MachineBase._spill).
## (Разбирают пустой сундук, но правило работает и для сноса фантомами.)
func _on_destroyed() -> void:
	for s in slots:
		if s.is_empty():
			continue
		ItemEntity.drop(s.id, s.count, global_position + Vector2(0.0, -4.0))
		s.take(s.count)


# ------------------------------------------------------------- СОХРАНЕНИЕ (#37)
## Слоты по порядку: [[id, число], ...] — и сундуки игрока, и тайники руин; у семечка с
## памятью (ItemStack.dna, #955) третье поле — ДНК дерева.
func save_state() -> Dictionary:
	var d: Dictionary = super()
	var out: Array = []
	for s in slots:
		out.append([s.id, s.count] if s.dna == 0 else [s.id, s.count, s.dna])
	d["slots"] = out
	if not Net.is_online() and stores_garden_crop(owner_uid):
		var crop: Dictionary = {}
		for index in slots.size():
			var stack: ItemStack = slots[index]
			if not stack.is_empty() and stack.garden_crop > 0:
				crop[index] = mini(stack.count, stack.garden_crop)
		if not crop.is_empty():
			d["garden_crop"] = crop
	# -1 не пишем: старый файл без ключа читается как ничей.
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
	# Замочек — только когда висит: старый файл без ключа читается как сундук без него.
	if stash:
		d["stash"] = true
	# Замок со значками. На сервере пишем и ноль: сундук без ключа — из файла старше замков, и ему хост даст
	# замок наугад (NetLapse.adopt_locks), а с нулём хозяин сам решил, что сундук открыт всем.
	if lock > 0 or (lock == 0 and owner_uid > 0 and NetLapse.active()):
		d["lk"] = lock
	if not solved.is_empty():
		d["lw"] = solved.duplicate()
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	var src = d.get("slots", [])
	if not (src is Array):
		return
	for i in CAP:
		var e = src[i] if i < src.size() else null
		if e is Array and e.size() >= 2 and int(e[1]) > 0:
			slots[i] = ItemStack.new(int(e[0]), int(e[1]), Plant.seed_memory(int(e[0]), int(e[2]) if e.size() > 2 else 0))
		else:
			slots[i] = ItemStack.new()
	# Ключа нет — сундук ничей, как до штампа.
	owner_uid = int(d.get("owner_uid", -1))
	stash = bool(d.get("stash", false))
	lock = LockSigns.clean(int(d["lk"])) if d.get("lk") is int else -1
	solved = []
	var openers: Variant = d.get("lw")
	if openers is Array:
		for uid in openers:
			if uid is int and uid > 0 and not solved.has(uid) and solved.size() < SOLVED_MAX:
				solved.append(uid)
	var crop: Variant = d.get("garden_crop")
	if crop is Dictionary and not Net.is_online() and stores_garden_crop(owner_uid):
		for index in slots.size():
			var verified: Variant = crop.get(index)
			if verified is int and not slots[index].is_empty():
				slots[index].garden_crop = clampi(verified, 0, slots[index].count)
	queue_redraw()


# ------------------------------------------------------------- СЕТЬ (PROTO 24, #315)
## Хвост после базы: метка владельца u16 (owner_tag). 0xFFFF — ничей (-1). Длина базы
## не меняется. В резервном байте базы (№ 2, раньше всегда 0) — пуст ли сундук
## (FILL_EMPTY / FILL_SOME) и замок (NF_AWAY, дни до общего хозяйства): длина записи та же. В
## байте флагов базы (№ 1) — «сундук хозяйский» (NF_GUARD, Ф1): брать из него может только хозяин.


## Метка владельца для клиентов: 0…0xFFFE из uid. Сам uid клиентам не ходит — он ключ к
## герою на сервере (Net.roster_for). Да и в u16 он не помещался: настоящий uid профиля
## (62 бита) обрезался до 0xFFFE, и у клиента чужим выглядел любой сундук, даже свой —
## кнопка «Сделать меткой базы» была серой.
static func owner_tag(uid: int) -> int:
	return int(hash(uid) % 0xFFFF)


## Свой ли это сундук для героя с таким uid. У клиента в owner_uid — метка с хоста.
func owned_by(uid: int) -> bool:
	if owner_uid < 0:
		return true
	return owner_uid == uid or (Net.is_client() and owner_uid == owner_tag(uid))


## Можно ли карточке и тетради звать героя hero за вещью из этого сундука: он свой или ничей и не
## заперт. Ящики заказа и запроса — для своих дел, к ним не зовут. Тайник — тоже нет: что в нём, игрок узнаёт,
## открыв, а карточка выдавала стрелкой и руину, где котик ещё не был (схема, сид 777), и обломок в небе
## (горелка для ядра, сид 7).
func calls_to(hero) -> bool:
	return kind == "Chest" and owned_by(WormPets.uid_of(hero)) and not locked_to(hero) and not _treasure()


func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var u: int = 0xFFFF if owner_uid < 0 else owner_tag(owner_uid)
	b[2] = FILL_EMPTY if is_empty() else FILL_SOME
	if NetLapse.away(self):
		b[2] |= NF_AWAY | ((NetLapse.days_left(self) & NF_DAYS_MASK) << NF_DAYS_SHIFT)
	if stash:
		b[2] |= NF_STASH
	if NetLapse.guarded(self):
		b[1] |= NF_GUARD
	b.resize(b.size() + 2)
	b.encode_u16(MachineBase.NET_BASE_BYTES, u)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var n: int = super(b)
	if n < 0 or b.size() < n + 2:
		return n
	net_fill = clampi(int(b[2]) & FILL_MASK, 0, FILL_SOME)
	var locked: bool = (int(b[2]) & NF_AWAY) != 0
	var days: int = (int(b[2]) >> NF_DAYS_SHIFT) & NF_DAYS_MASK if locked else 0
	var guard: bool = (int(b[1]) & NF_GUARD) != 0
	if locked != net_locked or days != net_days or guard != net_guard:
		net_locked = locked
		net_days = days
		net_guard = guard
		queue_redraw()   # замок на сундуке — другого цвета
	var hung: bool = (int(b[2]) & NF_STASH) != 0
	if hung != stash:
		stash = hung
		queue_redraw()   # латунный замочек на сундуке
	var u: int = b.decode_u16(n)
	owner_uid = -1 if u == 0xFFFF else u
	return n + 2

class_name MailPad
extends MachineBase
## Почтовая площадка (docs/workers.md § 5, этап 4 хозяйства): на ней стоит маленькая ракета,
## над ней — доска с тремя заказами других краёв. На рассвете ракета забирает заказанное из
## сундуков рядом (и два угля на старт) и улетает; на следующем рассвете возвращается с
## рыбками и письмом. Рыбки ложатся в почтовый ящик, а оттуда — в копилку хозяина рядом.
## Сундуки — все в WORK_CHEST_CELLS клетках, и ящики червя тоже (Mail).
## Правила и состояние хозяина — Mail (Farm.state(uid)["mail"]). Работает и без хозяина
## рядом: собрал цепочку — и она торгует сама. Считает хост; клиенту — хвост net_state.

## Что мешает площадке работать.
enum Why { READY, NO_CHEST, SPARE, NOBODY }

const NET_HEAD: int = 4
## Заказ по сети: край u8 · предмет u16 · сколько u8 · рыбок u8 · флаги u8 · обмен (#1078):
## излишек соседа мира u16 (0 — обмена нет) · сколько его u8.
const NET_ORDER: int = 9
const NET_TAIL: int = NET_HEAD + NET_ORDER * Balance.MAIL_ORDERS
## Флаги заказа по сети: товар уже лежит в сундуке, цена выше или ниже обычной; товара хватает
## в сундуках хозяйства, но они дальше WORK_CHEST_CELLS клеток — его нужно только донести.
const OF_READY: int = 1
const OF_UP: int = 2
const OF_DOWN: int = 4
const OF_STOCK: int = 8
## Старший бит номера края в хвосте: заказ настоящего мира созвездия.
const WORLD_BIT: int = 0x80
const ROW_H: float = 18.0
const BOARD_W: float = 78.0

const C_PAD: Color = Color("#6B7486")
const C_PAD_D: Color = Color("#4A5262")
const C_HAZARD_Y: Color = Color("#FFD24A")
const C_HULL: Color = Color("#F4EEE6")
const C_HULL_D: Color = Color("#C9C3B5")
const C_RED: Color = Color("#E0483E")
const C_GLASS: Color = Color("#6FB8E8")
const C_FLAME: Color = Color("#FFB24A")
const C_PLATE: Color = Color(0.13, 0.10, 0.13, 0.9)
const C_PAPER: Color = Color("#F4EAD8")
const C_OUT: Color = Color("#2A1E24")
const C_GOLD: Color = Color("#FFD24A")
const C_OK: Color = Color("#5CC870")
const C_UP: Color = Color("#3F9A52")
const C_DOWN: Color = Color("#B0503C")
const C_FISH: Color = Color("#6FB8E8")
const C_FISH_D: Color = Color("#4E8FC0")

## Чья площадка: uid профиля (−1 — ничья, 0 — из одиночной игры), ник для подписи.
var owner_uid: int = -1
var owner_nick: String = ""
var why: int = Why.NOBODY
## Зеркало Mail для рисунка и подсказок (клиенту приходит по сети): ракета в пути, рыбок в
## ящике, заказы [край, предмет, сколько, рыбок сейчас, флаги OF_*, каким краем отмечен]. Заказ
## мира созвездия: край — «@имя» (у клиента просто «@»: имени мира он не знает), отмечен — биомом
## того мира.
var away: bool = false
var till: int = 0
var orders: Array = []
var _slow_t: float = 0.0
var _t: float = 0.0
## Взлёт (доля 0…1 растёт) или посадка (убывает): 0 — анимации нет.
var _fly_t: float = 0.0
var _fly_up: bool = true
var _tell_i: int = 0
var _pail_t: int = 0
## Была ли доска заказов видна герою этого экрана в прошлом кадре (_board_shown).
var _board_near: bool = false
## Хост: сколько заказанного лежит в сундуках хозяйства вокруг ({предмет: сколько}) и через
## сколько тактов пересчитать (раз в две секунды: перебор построек мира — не для каждого такта).
var _stock: Dictionary = {}
var _stock_t: int = 0


func _init() -> void:
	kind = "Mail"
	z_index = 3


func has_time_animation() -> bool:
	return _fly_t > 0.0


# ------------------------------------------------------------------ ХОЗЯИН

func owned_by(uid: int) -> bool:
	if owner_uid < 0:
		return true
	return owner_uid == uid or (Net.is_client() and owner_uid == Chest.owner_tag(uid))


func is_owner(hero) -> bool:
	var uid: int = WormPets.uid_of(hero)
	if owner_uid == uid:
		return true
	if owner_uid == 0 and WormPets.is_local(hero):
		if Game.farm.has(0) and not Game.farm.has(uid):
			Game.farm[uid] = Game.farm[0]
			Game.farm.erase(0)
		owner_uid = uid
		return true
	return false


func mine(hero) -> bool:
	if owner_uid < 0:
		return false
	return is_owner(hero) if Net.is_authority() else owned_by(WormPets.uid_of(hero))


func stamp(hero) -> void:
	owner_uid = WormPets.uid_of(hero)
	owner_nick = String(hero.get("nick")) if hero != null and hero.get("nick") != null else ""
	_slow_t = 0.0
	queue_redraw()


func _owner_hero() -> Node2D:
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h != null and is_instance_valid(h) and is_owner(h):
			return h
	return null


func _tell_owner(text: String, color: Color = Color(1.0, 0.9, 0.6)) -> void:
	var h: Node2D = _owner_hero()
	if h != null and h.has_method("tell"):
		h.tell(text, color)


func _sound(id: String, db: float, pitch: float) -> void:
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


## Работает одна площадка хозяина: та, что поставлена первой (Mail помнит её клетку).
func _is_primary(st: Dictionary) -> bool:
	var c = st.get("cell", Vector2i(-1, -1))
	if c is Vector2i and c != cell:
		var other = World.machines.get(c)
		if other is MailPad and is_instance_valid(other) and not other.is_queued_for_deletion() \
				and (other as MailPad).owner_uid == owner_uid:
			return false
	st["cell"] = cell
	return true


# ------------------------------------------------------------------ СЧЁТ (ХОСТ)

func _process(delta: float) -> void:
	super(delta)
	_t += delta
	if _fly_t > 0.0:
		_fly_t = maxf(0.0, _fly_t - delta / Balance.MAIL_FLY_TIME)
		queue_redraw()
	# Доску заказов видно только вблизи: герой подошёл или отошёл — перерисовать. Раньше она
	# появлялась, только если площадка менялась, пока герой стоял рядом: пришёл издалека —
	# доски нет, а клавиша «E» висит над пустым местом, где ей положено быть.
	var near: bool = _board_shown()
	if near != _board_near:
		_board_near = near
		queue_redraw()
	if not Net.is_authority() or _destroyed:
		return
	_slow_t -= delta
	if _slow_t <= 0.0:
		_slow_t = 0.5
		_refresh()


## Сундуки, из которых ракета берёт заказанное: все рядом, ближние первыми; ящики червя —
## тоже: груз червя уходит почтой сам. Сундук ушедшего хозяина чужой площадке не отдаёт
## (Chest.gives_to): иначе его товар улетал бы с чужой ракетой.
func stores() -> Array:
	var out: Array = []
	for m in Workplace.chests_near(cell, true):
		if (m as Chest).gives_to(self):
			out.append(m)
	return out


## Раз в полсекунды: рассвет (возврат, старт, новые заказы), рыбки — в копилку, зеркало.
func _refresh() -> void:
	var was: Array = [why, away, till, orders.hash()]
	if owner_uid < 0:
		why = Why.NOBODY
		return
	var st: Dictionary = Mail.state(owner_uid)
	var chests: Array = stores()
	if not _is_primary(st):
		why = Why.SPARE
	else:
		why = Why.READY if not chests.is_empty() else Why.NO_CHEST
		if int(st["day"]) != Game.day_number and not Game.is_night():
			if int(st["till"]) > 0:
				_to_pail(st)   # сначала освободить ящик, если в копилках есть место
			var res: Dictionary = Mail.dawn(owner_uid, Game.day_number, chests)
			_dawn(res)
			for m in res["chests"]:
				InvOps.chest_changed(m)
			_pail_t = 0
		# Копилку ищем раз в две секунды: перебор построек мира — не для каждого такта.
		_pail_t -= 1
		if _pail_t <= 0:
			_pail_t = 4
			_to_pail(st)
		# Расплата соседа другого мира (обмен, #1078): вещи — в сундуки у площадки, новости — хозяину.
		if not (st["inbox"] as Array).is_empty():
			_unload(st, chests)
		if not (st["news"] as Array).is_empty() and _owner_hero() != null:
			for s in st["news"]:
				_tell_owner(String(s), Color(0.75, 0.95, 1.0))
			st["news"] = []
	away = bool(st["away"])
	till = int(st["till"])
	orders = []
	if why != Why.SPARE:
		var list: Array = st["orders"]
		var ok: Array = Mail.ready(list, chests)
		_stock_t -= 1
		if _stock_t <= 0:
			_stock_t = 4
			_stock = _farm_stock(list)
		# Запас делится по порядку заказов, как в Mail.ready; уголь на старт — в запасе.
		var spent: Dictionary = {IDs.I.COAL: Balance.MAIL_FUEL}
		for i in list.size():
			var o: Array = list[i]
			var id: int = int(o[1])
			var m: float = Mail.demand(st, id)
			var flags: int = (OF_READY if bool(ok[i]) else 0) | (OF_UP if m > 1.05 else 0) | (OF_DOWN if m < 0.95 else 0)
			# Заказ не готов, а товара в сундуках хозяйства хватает: его нужно только донести.
			# Раньше доска писала «положи в сундук», и 70 углей этажом выше лежали без дела, пока
			# края два дня ждали двадцать (плейтест башни, декабрь 2026).
			if int(_stock.get(id, 0)) - int(spent.get(id, 0)) >= int(o[2]):
				spent[id] = int(spent.get(id, 0)) + int(o[2])
				if not bool(ok[i]):
					flags |= OF_STOCK
			var row: Array = [String(o[0]), id, int(o[2]), Mail.payout(int(o[3]), m), flags, Mail.biome_of(String(o[0]))]
			# Обмен: чем ещё расплатится сосед мира — предмет и сколько (7-е и 8-е поля зеркала).
			var deal: Dictionary = Mail.barter_of(o)
			if not deal.is_empty():
				row.append_array([int(deal["item"]), int(deal["n"])])
			orders.append(row)
	if was != [why, away, till, orders.hash()]:
		queue_redraw()


## Посылка соседа другого мира (Mail.receive_back) — в сундуки у площадки, ближние первыми; что
## не влезло (или сундука рядом нет) — на площадку, рядом с ракетой. Ящик пустеет.
func _unload(st: Dictionary, chests: Array) -> void:
	for e in st["inbox"]:
		var left: int = int(e[1])
		for m in chests:
			if left <= 0:
				break
			var was: int = left
			left = Inventory.stack_into((m as Chest).slots, int(e[0]), left)
			if left != was:
				(m as Chest).queue_redraw()
				InvOps.chest_changed(m)
		if left > 0:
			ItemEntity.drop(int(e[0]), left, global_position + Vector2(0.0, -8.0))
	st["inbox"] = []
	_sound("coin", -8.0, 1.2)


## Сколько заказанного лежит в сундуках хозяйства вокруг площадки: {предмет: сколько}. Свои и
## ничьи сундуки и ящики червя не дальше MAIL_STOCK_CELLS клеток — и те, что рядом с
## площадкой, тоже; тайники руин (permanent) и чужие сундуки — не запас хозяина.
func _farm_stock(list: Array) -> Dictionary:
	var out: Dictionary = {}
	for o in list:
		out[int(o[1])] = 0
	if out.is_empty():
		return out
	var reach: int = Balance.MAIL_STOCK_CELLS
	for m in World.machines.values():
		if not (m is Chest) or not is_instance_valid(m) or m.is_queued_for_deletion() or bool(m.permanent):
			continue
		var chest: Chest = m
		var dc: Vector2i = chest.cell - cell
		if absi(dc.x) > reach or absi(dc.y) > reach or not chest.owned_by(owner_uid):
			continue
		for s in chest.slots:
			if not s.is_empty() and out.has(int(s.id)):
				out[int(s.id)] = int(out[int(s.id)]) + int(s.count)
	return out


## Что случилось на рассвете — анимация, звук и строка хозяину.
func _dawn(res: Dictionary) -> void:
	var sent: Array = res["sent"]
	if not sent.is_empty():
		var parcels: int = 0
		for o in sent:
			# Заказ настоящего мира: посылка улетает туда по-настоящему — в папку созвездия.
			if Mail.is_world(String(o[0])):
				if Links.send_parcel(Mail.world_id(String(o[0])), owner_nick, [[int(o[1]), int(o[2])]], _back_of(o)):
					parcels += 1
				else:
					Mail.barter_unsent(owner_uid, o)   # обмен: не ушла — часть соседа платит ракета
		# Посылка ушла — мир записывается сразу: на рассвете он записан раньше, чем улетела почта.
		if parcels > 0:
			Links.save_world("посылка почтой ушла")   # i18n: нет — повод для журнала сервера
		_fly(true)
		_sound("firework_whoosh", -8.0, 0.8)
	elif int(res["back"]) >= 0:
		_fly(false)
		_sound("coin", -8.0, 0.9)
	var said: String = dawn_text(res)
	if said != "":
		_tell_owner(said, Color(0.75, 0.95, 1.0))
	queue_redraw()


## Строка хозяину о рассвете ("" — сказать нечего): ракета вернулась с рыбками и письмом,
## улетела с заказами, не улетела без угля. Tr.pack: хозяин площадки бывает героем клиента,
## и переводит строку он сам.
static func dawn_text(res: Dictionary) -> String:
	var said: Array = []
	if int(res["back"]) >= 0:
		said.append(Tr.pack("Почтовая ракета вернулась: %s.", [FishPail.fishes_word(int(res["back"]))]))
		if String(res["letter"]) != "":
			said.append(Tr.pack("Письмо из %s: «%s»", [Mail.from_word(String(res["from"])), String(res.get("letter_word", ""))]))
	var sent: Array = res["sent"]
	if not sent.is_empty():
		var parts: Array = []
		for o in sent:
			parts.append(Tr.pack("%s — %s", [Mail.to_word(String(o[0])), Mail.order_word(o)]))
		said.append(Tr.pack("Ракета улетела: %s. Вернётся на рассвете с рыбками.", [Tr.join(parts)]))
	# Книга товаров (#1371): краю посылка улетела впервые — отметка.
	var first: Array = res.get("new", [])
	if not first.is_empty():
		var names: Array = []
		for b in first:
			names.append(Tr.word(Biomes.name_of(String(b))))
		said.append(Tr.pack("Первая посылка: %s! Новая отметка в книге товаров.", [Tr.join(names)]))
	if String(res["why"]) == "full" or (int(res["back"]) >= 0 and int(res.get("waiting", 0)) > 0):
		said.append(Tr.pack("Почтовый ящик полон. Забери рыбок или освободи место в копилке рядом."))
	if String(res["why"]) == "fuel":
		said.append(Tr.pack("Ракета не улетела: на старт нужно %d угля в сундуке у площадки.", [Balance.MAIL_FUEL]))
	return Tr.join(said, " ") if not said.is_empty() else ""


## Рассвет у того, кто считает мир, раньше старта ракеты: каким вчерашним заказам хозяина uid
## не хватило товара в сундуках у его площадки (Mail.shortage) — причина недобора в итоге смены
## хозяйства (Farm.shift_line). Без угля на старт ракета не летит вовсе, и про уголь площадка
## скажет сама (dawn_text) — тогда пусто. Площадки нет или заказов ещё не было — тоже пусто.
static func short_of(uid: int) -> Array:
	if uid < 0 or not Game.farm.has(uid):
		return []
	var st: Dictionary = Mail.state(uid)
	var pad = World.machines.get(st.get("cell", Vector2i(-1, -1)))
	if not is_instance_valid(pad) or not (pad is MailPad) or (pad as MailPad).owner_uid != uid \
			or int(st["day"]) < 0 or (st["orders"] as Array).is_empty():
		return []
	var chests: Array = (pad as MailPad).stores()
	if Mail.ready(st["orders"], chests).has(true) and not Mail.fuel_ok(chests):
		return []
	return Mail.shortage(st, chests)


## Заказ мира с обменом (#1078): чем сосед того мира расплатится с хозяином — для посылки.
func _back_of(o: Array) -> Dictionary:
	var deal: Dictionary = Mail.barter_of(o)
	if deal.is_empty() or owner_uid < 0:
		return {}
	deal["uid"] = owner_uid
	return deal


func _fly(up: bool) -> void:
	_fly_t = 1.0
	_fly_up = up


## Рыбки из почтового ящика — в казну хозяина (из неё платят работникам): площадка стоит в
## зоне его копилки — рыбки ложатся в неё, а полна — в другую его копилку (FishPail.bank).
func _to_pail(st: Dictionary) -> void:
	if owner_uid < 0:
		return
	var held: int = int(st["till"])
	if held > 0:
		st["till"] = held - FishPail.bank(FishPail.zone_of(cell, owner_uid), owner_uid, held, true)
	Mail.settle_till(owner_uid, st)
	if bool(st["away"]) and int(st["till"]) < held:
		Game.fair.mail_view_changed(owner_uid)


# ------------------------------------------------------------------ ИГРОК

## E у площадки (хост и одиночная): хозяин забирает рыбки из ящика; иначе — что просят
## края (по заказу за нажатие) и как устроена почта.
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	if why == Why.NOBODY or why == Why.SPARE:
		p.tell(status_line(), Color(0.85, 0.9, 1.0))
		return
	var st: Dictionary = Mail.state(owner_uid)
	var owns_pad: bool = is_owner(p)
	if owns_pad:
		Mail.settle_till(owner_uid, st)
	if owns_pad and int(st["till"]) > 0:
		var n: int = int(st["till"])
		if not Game.cash_out(p, n, "mail_%d" % owner_uid):
			return
		st["till"] = 0
		Mail.settle_till(owner_uid, st)
		till = int(st["till"])
		if bool(st["away"]):
			Game.fair.mail_view_changed(owner_uid)
		_sound("coin", -8.0, 1.1)
		p.tell(Tr.pack("Из почтового ящика — в кошелёк: %s.", [FishPail.fishes_word(n)]), Color(0.75, 1.0, 0.7))
		queue_redraw()
		return
	# Нажатие — заказ; его части — своими строками ленты: одной строкой хвост уходил за «…».
	var packs: Array = info_packs()
	for line in packs[_tell_i % packs.size()]:
		p.tell(String(line), Color(0.85, 0.9, 1.0))
	_tell_i += 1


## Телефон: пока в ящике рыбки хозяина, плашка над хотбаром зовёт забрать их, а не площадку
## («Забрать: Почтовая площадка» рядом с рыбками читалось как «забрать рыбки»).
func touch_busy() -> bool:
	return till > 0 and why != Why.NOBODY and why != Why.SPARE and mine(Game.player)


## Нажатие E — один заказ, но несколько строк ленты: кому, что, сколько заплатят и куда класть;
## дальше своими строками ход цены, «зелье варят в котле», «это настоящий мир», обмен излишками и
## уголь на старт. Одной строкой заказ мира с обменом — 192 знака, а развёрнутая строка ленты —
## три ряда: хвост уходил за «…» и на ПК (прогон почты харнессом, #908, декабрь 2026). Последние
## нажатия — нет сундука и как летает ракета. Всё — Tr.pack: хост говорит это и герою клиента,
## переведёт тот, кому покажут.
func info_packs() -> Array:
	var out: Array = []
	for o in orders:
		var where: String = Tr.word("положи в сундук рядом")
		if (int(o[4]) & OF_READY) != 0:
			where = Tr.word("уже лежит в сундуке рядом")
		elif (int(o[4]) & OF_STOCK) != 0:
			where = Tr.pack("есть в твоих сундуках, но дальше %d клеток от площадки: донеси", [Balance.WORK_CHEST_CELLS])
		# TRANSLATORS: заказ почты: кому (край или мир), что, сколько рыбок заплатят и куда класть
		var parts: Array = [Tr.pack("%s нужно: %s — заплатят %s, %s.", [Mail.to_word(String(o[0])), Mail.order_word(o),
				FishPail.fishes_word(int(o[3])), where])]
		if (int(o[4]) & OF_UP) != 0:
			parts.append(Tr.word("Давно не возили — платят больше."))
		elif (int(o[4]) & OF_DOWN) != 0:
			parts.append(Tr.word("Возили недавно — платят меньше."))
		# Заказ зелья края (ADR-029 § 20): зелье — только из котла, своими лапами. Когда зелья уже лежат
		# в сундуке, напоминание лишнее (агентский прогон Т2, #908).
		if Mail.is_potion_order(o) and (int(o[4]) & OF_READY) == 0:
			parts.append(Tr.word("Зелье варят в котле: рецепт этого края уже найден."))
		if Mail.is_world(String(o[0])):
			var keeper: String = Mail.world_keeper(Mail.world_id(String(o[0])))
			parts.append(Tr.pack("Это настоящий мир: посылку получит его сосед — %s.", [keeper]) if keeper != ""
					else Tr.word("Это настоящий мир: посылку получит его сосед."))
		# Обмен: ещё часть платы — излишком соседа того мира.
		if o.size() >= 8:
			parts.append(Tr.pack("И ещё пришлют из его излишков: %s × %d.", [Tr.word(DB.item_name(int(o[6]))), int(o[7])]))
		# Заказ угля: ракета держит ещё свой уголь на старт — тридцати углей в сундуке на заказ
		# «уголь × 30» не хватает (стенд завода, декабрь 2026). Своей строкой и последней: с этой
		# припиской заказ угля от мира из дальних сундуков не влезал в три ряда на телефоне
		# (es, pt, id), а на телефоне видно развёрнутую строку ленты и последнюю.
		if int(o[1]) == IDs.I.COAL and (int(o[4]) & OF_READY) == 0:
			parts.append(Tr.pack("Ракете на старт нужно ещё %d угля.", [Balance.MAIL_FUEL]))
		out.append(parts)
	if why == Why.NO_CHEST:
		out.append([Tr.word("Поставь рядом с площадкой сундук: ракета берёт посылки из него.")])
	var flight: Array = []
	if away:
		flight.append(Tr.word("Ракета в пути — вернётся на рассвете с рыбками и письмом."))
	flight.append(Tr.pack("Ракета улетает на рассвете и берёт из сундуков рядом заказанное и %d угля на старт.", [Balance.MAIL_FUEL]))
	out.append(flight)
	return out


## То же одной строкой на нажатие — части через пробел (сценарии и переводы).
func info_lines() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for parts in info_packs():
		out.append(String(parts[0]) if (parts as Array).size() == 1 else Tr.join(parts, " "))
	return out


## Почему площадка не работает — её говорит E (p.tell): строку целиком переводит сток у того,
## кому её показали.
func status_line() -> String:
	if why == Why.NOBODY:
		return "Площадка ничья. Сними её и поставь заново — тогда почта будет твоей."   # i18n: таблица — переводит сток p.tell
	return "Работает только одна твоя почтовая площадка — та, что поставлена первой. Эта закрыта."   # i18n: таблица


## Подсказка над хотбаром (плашка ПК вмещает около 60 знаков вместе с « · [X] — забрать»).
func logic_hint() -> String:
	match why:
		Why.NOBODY:
			return tr("Площадка ничья: сними и поставь заново")
		Why.SPARE:
			return tr("Площадка закрыта: работает другая твоя")
	if till > 0 and mine(Game.player):
		return tr("[E] — забрать рыбки из ящика: %d") % till
	if why == Why.NO_CHEST:
		return tr("Поставь рядом сундук для посылок")
	if away:
		return tr("[E] — ракета в пути, вернётся на рассвете")
	return tr("[E] — почта: что просят другие края")


## Чужую площадку не забрать (у хоста спрашивают про героя, который снимает).
func pickup_denied_for(hero) -> String:
	if owner_uid >= 0 and hero != null and is_instance_valid(hero) and not mine(hero):
		return Tr.pack("Это почтовая площадка котика %s", [owner_nick if owner_nick != "" else Tr.word("другого игрока")])
	return super(hero)


## Сняли площадку — рыбки из ящика хозяину; ракета в пути вернётся на новую площадку.
func _on_destroyed() -> void:
	if Net.is_authority() and owner_uid >= 0:
		var st: Dictionary = Mail.state(owner_uid)
		if int(st["till"]) > 0 and st.get("cell") == cell:
			var h: Node2D = _owner_hero()
			if h != null and Game.cash_out(h, int(st["till"]), "mail_%d" % owner_uid):
				st["till"] = 0
	super()


# ------------------------------------------------------------------ РИСУНОК

## На сколько px доска заказов выше клетки площадки: клавиша «E» рисуется над ней (HUD).
func mark_lift() -> float:
	return (34.0 + ROW_H * float(orders.size()) + 6.0) if _board_shown() else 28.0


## Доску видно, когда герой этого экрана рядом (не дальше MAIL_BOARD_CELLS клеток). Доску соседа-бота —
## только вплотную (MAIL_BOARD_BOT): у Ириски за ней пряталась заводная пекарня, которую игрок подсматривает.
func _board_shown() -> bool:
	if orders.is_empty():
		return false
	var me = Game.player
	if me == null or not is_instance_valid(me):
		return false
	var cells: int = Balance.MAIL_BOARD_BOT if owner_uid in [NetCodec.FAIR_FISHER_UID, NetCodec.FAIR_TRADER_UID] \
			else Balance.MAIL_BOARD_CELLS
	return (me as Node2D).global_position.distance_to(global_position) <= float(cells * World.TILE)


func _draw() -> void:
	# Площадка: плита с жёлтой разметкой и почтовый ящик сбоку.
	draw_rect(Rect2(-8.0, 4.0, 16.0, 4.0), C_PAD_D)
	draw_rect(Rect2(-8.0, 4.0, 16.0, 1.0), C_PAD)
	for k in 4:
		draw_rect(Rect2(-7.0 + float(k) * 4.0, 6.0, 2.0, 1.0), C_HAZARD_Y)
	var icon: bool = has_meta("icon")
	# Ракета: дома — на площадке, в пути — площадка пуста, взлёт и посадка — в воздухе.
	var lift: float = 0.0
	var shown: bool = icon or not away
	if _fly_t > 0.0 and not icon:
		var k2: float = (1.0 - _fly_t) if _fly_up else _fly_t
		lift = roundf(k2 * k2 * 150.0)
		shown = true
	if shown:
		_draw_rocket(Vector2(0.0, 4.0 - lift), _fly_t > 0.0 and not icon)
	if icon or not PixelCanvas.can_draw():
		return
	if till > 0:
		# Рыбки в почтовом ящике: значок и счёт сбоку от площадки.
		# Над площадкой, под доской заказов: сундук и копилка рядом её не закрывают.
		var text: String = "%d" % till
		var w: float = PixelCanvas.glyphs_width(text, 2.0)
		var x0: float = -roundf((w + 14.0) * 0.5)
		draw_rect(Rect2(x0, -33.0, w + 14.0, 14.0), C_PLATE)
		draw_rect(Rect2(x0 + 2.0, -28.0, 5.0, 4.0), C_FISH)
		draw_rect(Rect2(x0 + 7.0, -30.0, 2.0, 8.0), C_FISH_D)
		PixelCanvas.draw_glyphs(self, Vector2(x0 + 11.0, -31.0), text, C_GOLD, 2.0)
	# Пока ракета взлетает или садится, доска не заслоняет её.
	if _board_shown() and _fly_t <= 0.0:
		_draw_board()


## Ракета на точке base (низ): белый корпус, красные нос и стабилизаторы, окошко; в полёте —
## пламя.
func _draw_rocket(base: Vector2, flame: bool) -> void:
	var x: float = base.x
	var y: float = base.y
	draw_rect(Rect2(x - 4.0, y - 17.0, 8.0, 17.0), C_OUT)
	draw_rect(Rect2(x - 3.0, y - 16.0, 6.0, 15.0), C_HULL)
	draw_rect(Rect2(x + 1.0, y - 16.0, 2.0, 15.0), C_HULL_D)
	draw_rect(Rect2(x - 3.0, y - 20.0, 6.0, 4.0), C_OUT)
	draw_rect(Rect2(x - 2.0, y - 19.0, 4.0, 3.0), C_RED)
	draw_rect(Rect2(x - 1.0, y - 21.0, 2.0, 2.0), C_RED)
	draw_rect(Rect2(x - 2.0, y - 12.0, 4.0, 4.0), C_OUT)
	draw_rect(Rect2(x - 1.0, y - 11.0, 2.0, 2.0), C_GLASS)
	draw_rect(Rect2(x - 6.0, y - 5.0, 3.0, 5.0), C_RED)
	draw_rect(Rect2(x + 3.0, y - 5.0, 3.0, 5.0), C_RED)
	# Конвертик на борту.
	draw_rect(Rect2(x - 2.0, y - 6.0, 4.0, 3.0), C_PAPER)
	draw_rect(Rect2(x - 1.0, y - 5.0, 2.0, 1.0), C_RED)
	if flame:
		var f: float = roundf(sin(_t * 30.0)) + 4.0
		draw_rect(Rect2(x - 2.0, y, 4.0, f), C_FLAME)
		draw_rect(Rect2(x - 1.0, y, 2.0, f + 2.0), C_HAZARD_Y)


## Доска заказов над ракетой: значок края, товар и сколько, рыбка и цена; зелёная строка —
## товар уже в сундуке, жёлтая — он есть в хозяйстве, но далеко от площадки; цена зелёная —
## платят больше обычного, красная — меньше.
func _draw_board() -> void:
	var n: int = orders.size()
	var h: float = ROW_H * float(n) + 4.0
	var x0: float = -roundf(BOARD_W * 0.5)
	var y0: float = -34.0 - h
	draw_rect(Rect2(x0 - 1.0, y0 - 1.0, BOARD_W + 2.0, h + 2.0), C_OUT)
	draw_rect(Rect2(x0, y0, BOARD_W, h), C_PAPER)
	if till <= 0:
		draw_rect(Rect2(-1.0, y0 + h + 1.0, 2.0, 6.0), C_OUT)
	for i in n:
		var o: Array = orders[i]
		var y: float = y0 + 2.0 + ROW_H * float(i)
		var ready: bool = (int(o[4]) & OF_READY) != 0
		if ready:
			draw_rect(Rect2(x0 + 1.0, y, BOARD_W - 2.0, ROW_H - 1.0), Color(C_OK, 0.22))
		elif (int(o[4]) & OF_STOCK) != 0:
			# Товар в хозяйстве есть, осталось донести: строка жёлтая.
			draw_rect(Rect2(x0 + 1.0, y, BOARD_W - 2.0, ROW_H - 1.0), Color(C_GOLD, 0.3))
		# Значок края — снежинка, пламя, домик, гриб, горы, дерево: по цветному квадратику
		# край не узнать, название было слышно только по E (аудит декабря 2026, § 15).
		Biomes.draw_mark(self, Vector2(x0 + 2.0, y + 4.0), _row_biome(o))
		if Mail.is_world(String(o[0])) or String(o[0]) == Mail.WORLD:
			# Заказ настоящего мира: над значком края — золотая звёздочка.
			draw_rect(Rect2(x0 + 6.0, y, 1.0, 1.0), C_GOLD)
			draw_rect(Rect2(x0 + 5.0, y + 1.0, 3.0, 1.0), C_GOLD)
			draw_rect(Rect2(x0 + 5.0, y + 2.0, 1.0, 1.0), C_GOLD)
			draw_rect(Rect2(x0 + 7.0, y + 2.0, 1.0, 1.0), C_GOLD)
		var tex: Texture2D = DB.item_texture(int(o[1]))
		if tex != null:
			draw_texture_rect(tex, Rect2(x0 + 11.0, y, 16.0, 16.0), false)
		var count: String = "%d" % int(o[2])
		PixelCanvas.draw_glyphs(self, Vector2(x0 + 29.0, y + 3.0), count, C_OUT, 2.0)
		# Обмен (#1078): ещё часть платы — излишком соседа того мира: его значок перед рыбками.
		if o.size() >= 8:
			var give_tex: Texture2D = DB.item_texture(int(o[6]))
			if give_tex != null:
				draw_rect(Rect2(x0 + 44.0, y + 2.0, 12.0, 12.0), Color(C_GOLD, 0.5))
				draw_texture_rect(give_tex, Rect2(x0 + 45.0, y + 3.0, 10.0, 10.0), false)
		# Рыбка и цена — у правого края.
		var price: String = "%d" % int(o[3])
		var pw: float = PixelCanvas.glyphs_width(price, 2.0)
		var px: float = x0 + BOARD_W - 3.0 - pw
		var col: Color = C_UP if (int(o[4]) & OF_UP) != 0 else (C_DOWN if (int(o[4]) & OF_DOWN) != 0 else C_OUT)
		PixelCanvas.draw_glyphs(self, Vector2(px, y + 3.0), price, col, 2.0)
		draw_rect(Rect2(px - 10.0, y + 6.0, 5.0, 4.0), C_FISH)
		draw_rect(Rect2(px - 5.0, y + 4.0, 2.0, 8.0), C_FISH_D)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func save_state() -> Dictionary:
	var d: Dictionary = super()
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
	d["owner_nick"] = owner_nick
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	owner_uid = int(d.get("owner_uid", -1))
	owner_nick = String(d.get("owner_nick", "")).substr(0, 24)
	_slow_t = 0.0
	queue_redraw()


## Каким краем отмечен заказ (6-й элемент строки зеркала; старые строки — по краю).
static func _row_biome(o: Array) -> String:
	return String(o[5]) if o.size() > 5 else String(o[0])


## Хвост после базы: метка хозяина u16 · флаги u8 (причина — биты 0–1, ракета в пути — 4) ·
## рыбок в ящике u8 · MAIL_ORDERS заказов по NET_ORDER: край u8 (номер в Biomes.ORDER, 0xFF —
## нет; старший бит — заказ мира созвездия, тогда номер — биом того мира) · предмет u16 ·
## сколько u8 · рыбок u8 · флаги u8 (OF_*) · излишек соседа мира u16 и сколько u8 (обмен, 0 — нет).
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	for i in NET_TAIL:
		b[o + i] = 0
	b.encode_u16(o, 0xFFFF if owner_uid < 0 else Chest.owner_tag(owner_uid))
	b[o + 2] = (why & 3) | (4 if away else 0)
	b[o + 3] = clampi(till, 0, 255)
	for k in Balance.MAIL_ORDERS:
		var p: int = o + NET_HEAD + k * NET_ORDER
		if k >= orders.size():
			b[p] = 0xFF
			continue
		var row: Array = orders[k]
		var world: bool = Mail.is_world(String(row[0])) or String(row[0]) == Mail.WORLD
		b[p] = maxi(0, Biomes.ORDER.find(_row_biome(row))) | (WORLD_BIT if world else 0)
		b.encode_u16(p + 1, int(row[1]))
		b[p + 3] = clampi(int(row[2]), 0, 255)
		b[p + 4] = clampi(int(row[3]), 0, 255)
		b[p + 5] = int(row[4]) & 15
		if row.size() >= 8:
			b.encode_u16(p + 6, int(row[6]))
			b[p + 8] = clampi(int(row[7]), 0, 255)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	var u: int = b.decode_u16(o)
	owner_uid = -1 if u == 0xFFFF else u
	why = int(b[o + 2]) & 3
	var gone: bool = (int(b[o + 2]) & 4) != 0
	if gone != away:
		# Ракета улетела или вернулась — у клиента та же анимация.
		_fly(gone)
		away = gone
	till = int(b[o + 3])
	orders = []
	for k in Balance.MAIL_ORDERS:
		var p: int = o + NET_HEAD + k * NET_ORDER
		var bi: int = int(b[p])
		if bi == 0xFF or (bi & ~WORLD_BIT) >= Biomes.ORDER.size():
			continue
		var biome: String = Biomes.ORDER[bi & ~WORLD_BIT]
		var row: Array = [Mail.WORLD if (bi & WORLD_BIT) != 0 else biome, b.decode_u16(p + 1), int(b[p + 3]), int(b[p + 4]),
				int(b[p + 5]), biome]
		var give: int = b.decode_u16(p + 6)
		if give != 0 and DB.item_defs.has(give) and int(b[p + 8]) > 0:
			row.append_array([give, int(b[p + 8])])
		orders.append(row)
	queue_redraw()
	return o + NET_TAIL

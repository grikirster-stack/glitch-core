extends ScenarioBase
## Фармилка зовёт (docs/adr/0016-come-back.md, § 5.2, этап В9а): где-то нужна лапа хозяина —
## это видно отовсюду.
##  * хозяйства нет — колокольчика нет;
##  * червь проголодался вдали от героя — один зов: колокольчик со счётом на мониторе слева от
##    строки суток, один звонок; в списке — кто, почему и где: «→ 15 шагов»;
##  * после звонка карточка «Сейчас» двадцать секунд ведёт к зовущему (кто, что сделать,
##    стрелка с числом шагов) и возвращается к цели;
##  * зов не гаснет, и второй раз по той же причине звонка нет, пока её не убрали;
##  * положили лакомство — зов пропал сам; проголодался после рейса — это новый зов, снова звонок;
##  * зов рядом с героем считается, но не звенит: он на виду;
##  * та же причина с другим числом — тот же зов: рыбка в копилке, а на смену всё равно мало;
##  * класть некуда (рядом только ящик заказа) — строка говорит «поставь сундук рядом», и звенит
##    такой затор раз в игровой день, сколько бы урожаев ни созрело; назавтра — снова;
##  * не зовёт то, что решится само: работник утром идёт за рыбкой, которая в копилке есть;
##    покупатель берёт заказ из сундука. Нет товара в сундуке — покупатель зовёт;
##  * груза в ящике столько, сколько просили, — не зов; ящик полон — зов; пустая копилка при
##    работнике — зов; у заводного котика встала лента — зов, поправили — пропал;
##  * зов, который мигает, — один: котик на мигалке идёт заново и упирается в то же самое;
##  * пустой сундук курьера — не зов: нести нечего, лента цела;
##  * строителю нечего ставить (в сундуке у пульта нет блоков) — зов: лента цела, строка шлёт
##    к сундуку; блок положили — зов пропал;
##  * колокольчик и кнопка журнала со счётчиком (телефон) открывают журнал сразу на странице
##    «Хозяйство»; строка «?» там говорит, где зовущий; тап по ней закрывает журнал и ведёт
##    карточку к зовущему, а палец, который листает доску, дороги не просит; тап по строке без
##    «?» — тоже дорога («Дорога: …»): подпись строки сменилась — к той же постройке, постройку
##    сняли — карточка возвращается к цели;
##  * целей поважнее нет — карточка «Сейчас» ведёт к тому, кто зовёт;
##  * в мастерской колокольчика нет; мир, загруженный с зовом, считает его молча.

const FEEDER_DX: int = 15
const BURROW_DX: int = 16
const BOX_DX: int = 17
const BASKET_DX: int = 12
const PAIL_DX: int = 11
const CONSOLE_DX: int = 9
const STALL_DX: int = 5

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _hud: HUD = null
var _journal: JournalPanel = null
var _who: String = ""


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(0)
	_row = _base - 1
	_bx = World.beacon_cell.x
	_hud = UI.hud
	_journal = UI.journal
	Game.farm.clear()
	Game.workers_waiting.clear()
	await wait(0.3)
	_quiet()
	_hungry()
	_card_after_ring()
	_same_reason()
	_cleared_and_again()
	_near()
	_same_cause_other_number()
	_nowhere_to_put()
	_solves_itself()
	_box_keep_and_full()
	_console()
	_courier()
	_builder()
	_open_list()
	_card()
	_modes()
	_cleanup()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _at(dx: int) -> MachineBase:
	return World.machines.get(Vector2i(_bx + dx, _row)) as MachineBase


func _burrow() -> WormBurrow:
	return _at(BURROW_DX) as WormBurrow


func _feeder() -> WormFeeder:
	return _at(FEEDER_DX) as WormFeeder


func _box() -> RequestBox:
	return _at(BOX_DX) as RequestBox


## Доска перечитана, колокольчик пересчитан — как это делают журнал и HUD по своим часам.
func _look() -> void:
	_journal.refresh_board()
	_hud._note_calls()
	_hud._lay = {}
	_hud._ensure_layout()


## Прошло sec секунд по часам колокольчика; хозяйство то же.
func _later(sec: float) -> void:
	for k in int(ceil(sec / HUD.STATE_RECHECK_SEC)):
		_hud._note_calls()


## Строка доски по началу имени ({} — такой строки нет).
func _board_row(name_part: String) -> Dictionary:
	for s in _journal.board.get("sections", []):
		for r in s["rows"]:
			if String(r["name"]).contains(name_part):
				return r
	return {}


## Строка зова по началу имени ({} — такого зова нет).
func _call(name_part: String) -> Dictionary:
	for c in _hud.call_list():
		if String(c["name"]).contains(name_part):
			return c
	return {}


## Нажали и отпустили в точке at окна журнала; drag — между нажатием и отпусканием вели пальцем.
func _tap(at: Vector2, drag: bool = false) -> void:
	var down: InputEventMouseButton = InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = at
	_journal._gui_input(down)
	if drag:
		var move: InputEventScreenDrag = InputEventScreenDrag.new()
		move.position = at
		move.relative = Vector2(0.0, 30.0)
		_journal._gui_input(move)
	var up: InputEventMouseButton = InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = at
	_journal._gui_input(up)


func _stand(dx: int) -> void:
	player.global_position = Vector2(float((_bx + dx) * World.TILE) + 8.0, float(_base * World.TILE) - 11.0)
	player.vel = Vector2.ZERO


# ------------------------------------------------------------------ ЗОВ

func _quiet() -> void:
	_hud.reset_calls()
	_look()
	ok("хозяйства нет — никто не зовёт, колокольчика нет", _hud.calls == 0 and not _hud.layout_rect("bell").has_area()
			and not _hud._bell_btn.visible and _hud.bell_wanted())
	# Тишина после входа в мир кончилась: дальше новые зовы звенят.
	_hud._call_mute = 0.0


func _hungry() -> void:
	_place("WormFeeder", FEEDER_DX)
	_place("WormBurrow", BURROW_DX)
	_place("RequestBox", BOX_DX)
	_burrow().adopt(player, 0)
	_who = _burrow().worm_name()
	_stand(1)
	var rings0: int = _hud.call_rings
	_burrow()._try_leave()
	_look()
	var bell: Rect2 = _hud.layout_rect("bell")
	var apart: bool = true
	for key in ["day", "map", "countdown", "card", "hp"]:
		var other: Rect2 = _hud.layout_rect(key)
		if other.has_area() and other.intersects(bell):
			apart = false
	ok("червь проголодался вдали — один зов и один звонок", _burrow().why == WormBurrow.Why.HUNGRY and _hud.calls == 1
			and _hud.call_rings == rings0 + 1, "зовут %d, звонков %d" % [_hud.calls, _hud.call_rings - rings0])
	ok("колокольчик на мониторе — слева от строки суток, ни на что не ложится, со счётом в подсказке", bell.has_area()
			and _hud._bell_btn.visible and apart and bell.end.x <= _hud.layout_rect("day").position.x
			and _hud._bell_btn.tooltip_text.contains("Хозяйство зовёт: 1"), "%s · %s" % [str(bell), _hud._bell_btn.tooltip_text])
	var call: Dictionary = _call(_who)
	var steps: int = BURROW_DX - 1
	ok("в списке — кто зовёт, почему и где он", not call.is_empty() and String(call["name"]) == "%s · червь" % _who
			and String(call["text"]).contains("лакомство") and String(call["where"]) == "→ %d шагов" % steps
			and call["cell"] == _burrow().cell, str(call))


## Звонок — и карточка «Сейчас» двадцать секунд ведёт к зовущему, потом возвращается к цели.
func _card_after_ring() -> void:
	_hud._compute_tracker()
	var led: bool = _hud.card_text == "Зовёт: %s" % _who and _hud.card_icon == IDs.I.WORM_BURROW \
			and _hud.card_at.distance_to(World.cell_to_world(_burrow().cell)) < 1.0
	var caption: String = _hud._call_caption
	var line: String = _hud._card_line_text()
	ok("после звонка карточка «Сейчас» ведёт к зовущему: кто, что сделать и сколько шагов; без номера этапа и счёта",
			led and caption.contains("лакомство") and line == _hud.card_text and _hud.card_need <= 1
			and _hud._card_distance() == BURROW_DX - 1, "«%s» · «%s» · шагов %d" % [line, caption, _hud._card_distance()])
	_later(HUD.CALL_CARD_SEC + 1.0)
	_hud._compute_tracker()
	ok("через двадцать секунд карточка возвращается к цели, зов остаётся на колокольчике",
			not _hud.card_text.begins_with("Зовёт") and not _hud._call_card_active and _hud.calls == 1, "«%s»" % _hud.card_text)
	_hud._state_t = 0.0


func _same_reason() -> void:
	var rings0: int = _hud.call_rings
	for k in 4:
		_hud._ring_t = 0.0
		_look()
	ok("зов не гаснет, и второй раз по той же причине не звенит", _hud.calls == 1 and _hud.call_rings == rings0)


func _cleared_and_again() -> void:
	_feeder().receive_item(IDs.I.APPLE, 1)
	_burrow()._try_leave()
	_look()
	ok("положили лакомство — червь ушёл в рейс, зов пропал сам, колокольчика нет", _burrow().state == WormBurrow.St.AWAY
			and _hud.calls == 0 and not _hud.layout_rect("bell").has_area() and not _hud._bell_btn.visible)
	# Рейс — минута с лишним: зова не было дольше, чем колокольчик его помнит.
	_later(HUD.CALL_FORGET + 1.0)
	var rings0: int = _hud.call_rings
	_burrow()._come_back()
	_burrow()._try_leave()
	_hud._ring_t = 0.0
	_look()
	ok("вернулся из рейса и снова голоден — это новый зов: снова звонок", _hud.calls == 1
			and _hud.call_rings == rings0 + 1, "зовут %d, звонков %d" % [_hud.calls, _hud.call_rings - rings0])


func _near() -> void:
	# Герой у хозяйства; работник у корзины без рыбки за смену, копилка пуста — два зова рядом.
	_stand(14)
	var pail: FishPail = _place("Pail", PAIL_DX) as FishPail
	var basket: WorkBasket = _place("Basket", BASKET_DX) as WorkBasket
	basket.hire(player, 4)
	basket.state = Workplace.St.REST
	basket.why = Workplace.Why.NO_PAY
	var rings0: int = _hud.call_rings
	_hud._ring_t = 0.0
	_look()
	var worker: Dictionary = _call(basket.worker_name())
	ok("работник ждёт рыбку, копилка пуста — зовут оба, а всего трое", _hud.calls == 3 and not worker.is_empty()
			and not _call("Копилка").is_empty() and pail.fish == 0, "зовут %d: %s" % [_hud.calls, str(_hud.call_list())])
	ok("зов рядом с героем не звенит: он на виду", _hud.call_rings == rings0 and String(worker["where"]) == "рядом",
			"звонков %d, где: %s" % [_hud.call_rings - rings0, String(worker.get("where", "?"))])
	basket.worker = 0
	remove_machine(Vector2i(_bx + BASKET_DX, _row))
	remove_machine(Vector2i(_bx + PAIL_DX, _row))
	Game.workers_waiting.clear()
	_stand(1)
	_look()


## Рыбак принёс рыбку, а работников двое: на смену всё равно мало. Строка копилки теперь
## другая, зов — тот же: второй раз он не звенит.
func _same_cause_other_number() -> void:
	# Прежние копилку и работника колокольчик уже забыл: их нет дольше, чем он помнит.
	_later(HUD.CALL_FORGET + 1.0)
	_stand(PAIL_DX - 20)
	var pail: FishPail = _place("Pail", PAIL_DX) as FishPail
	var crew: Array = []
	for dx in [BASKET_DX, BASKET_DX + 1]:
		var basket: WorkBasket = _place("Basket", dx) as WorkBasket
		basket.hire(player, 4 + crew.size())
		basket.state = Workplace.St.REST
		basket.why = Workplace.Why.NO_PAY
		crew.append(basket)
	var rings0: int = _hud.call_rings
	_hud._ring_t = 0.0
	_look()
	var before: String = String(_call("Копилка").get("text", ""))
	var rang: int = _hud.call_rings - rings0
	pail.fish = 1
	_hud._ring_t = 0.0
	_look()
	var after: String = String(_call("Копилка").get("text", ""))
	ok("копилка пуста вдали — звонок; рыбка в копилке, а на смену мало — строка другая, зов тот же, звонка нет",
			rang == 1 and before.begins_with("0 рыбок") and after.begins_with("1 рыбка") and after.contains("на смену мало")
			and _hud.call_rings == rings0 + 1, "«%s» → «%s», звонков %d" % [before, after, _hud.call_rings - rings0])
	pail.fish = 6
	_look()
	ok("положили рыбки — копилка и работники больше не зовут, остался червь", _hud.calls == 1 and _call("Копилка").is_empty()
			and _call("корзина").is_empty() and not _call(_who).is_empty(), "зовут %d: %s" % [_hud.calls, str(_hud.call_list())])
	for basket in crew:
		(basket as WorkBasket).worker = 0
		remove_machine((basket as WorkBasket).cell)
	remove_machine(Vector2i(_bx + PAIL_DX, _row))
	Game.workers_waiting.clear()
	_stand(1)
	_look()


## Рядом с корзиной только ящик заказа, а поспевшее в нём не заказано. Плоды зреют раз в 40–70 с:
## зов появляется с каждым урожаем и пропадает дольше, чем его помнит колокольчик.
func _nowhere_to_put() -> void:
	_later(HUD.CALL_FORGET + 1.0)
	_stand(PAIL_DX - 20)
	var pail: FishPail = _place("Pail", PAIL_DX - 1) as FishPail
	pail.fish = 6
	_place("OrderBox", BASKET_DX - 1)
	var basket: WorkBasket = _place("Basket", BASKET_DX) as WorkBasket
	var day: int = Game.day_number
	var rings: Array = []
	var said: String = ""
	for crop in 4:
		if crop == 3:
			Game.day_number = day + 1
		# Каждый раз зовёт другой котик: корзин во дворе несколько, а затор один.
		basket.hire(player, 4 + crop)
		basket.state = Workplace.St.IDLE
		basket.why = Workplace.Why.CHEST_FULL
		var rings0: int = _hud.call_rings
		_hud._ring_t = 0.0
		_look()
		said = String(_call(basket.worker_name()).get("text", ""))
		rings.append(_hud.call_rings - rings0)
		basket.why = Workplace.Why.NOTHING
		_look()
		_later(HUD.CALL_FORGET + 1.0)
	ok("класть некуда — зов говорит, что сделать: поставить сундук", said == "ждёт: ящик не берёт — поставь сундук рядом", said)
	ok("три урожая за день у разных котиков — один звонок, назавтра ещё один", rings == [1, 0, 0, 1], str(rings))
	Game.day_number = day
	basket.worker = 0
	for dx in [BASKET_DX, BASKET_DX - 1, PAIL_DX - 1]:
		remove_machine(Vector2i(_bx + dx, _row))
	Game.workers_waiting.clear()
	_stand(1)
	_look()


## То, что решится без хозяина, не зовёт. Утром работник заглядывает в копилку не сразу: эти
## секунды он «ждёт рыбку», но она там есть. Покупатель, чей заказ лежит в сундуке, возьмёт сам.
func _solves_itself() -> void:
	_later(HUD.CALL_FORGET + 1.0)
	_stand(STALL_DX - 20)
	var before: int = _hud.calls
	var rings0: int = _hud.call_rings
	var pail: FishPail = _place("Pail", PAIL_DX) as FishPail
	pail.fish = 5
	var basket: WorkBasket = _place("Basket", BASKET_DX) as WorkBasket
	basket.hire(player, 4)
	basket.state = Workplace.St.REST
	basket.why = Workplace.Why.NO_PAY
	_hud._ring_t = 0.0
	_look()
	var worker: Dictionary = _board_row(basket.worker_name())
	ok("утро: работник идёт за рыбкой, а она в копилке есть — возьмёт сам: не зов, звонка нет", basket.pay_ready()
			and _hud.calls == before and _hud.call_rings == rings0 and String(worker.get("text", "")) == "берёт рыбку за смену"
			and int(worker.get("mark", -1)) == FarmBoard.Mark.OK, "%s · зовут %d" % [str(worker.get("text", "")), _hud.calls - before])
	basket.worker = 0
	remove_machine(Vector2i(_bx + BASKET_DX, _row))
	remove_machine(Vector2i(_bx + PAIL_DX, _row))
	Game.workers_waiting.clear()
	# Прилавок: покупатель ждёт. Заказ в сундуке — не зов; товара нет — зов.
	var stall: Stall = _place("Stall", STALL_DX) as Stall
	stall.set_process(false)
	stall.why = Stall.Why.OPEN
	stall.has_chest = true
	stall.came = 1
	stall.plan_size = 4
	stall.queue = [{"st": Stall.Cs.WAIT, "who": 0, "id": IDs.I.COAL, "n": 5, "price": 1, "left": 40.0, "full": 70.0,
			"t": 0.2, "pay": 0, "x": 24.0, "goods": true}]
	_hud._ring_t = 0.0
	_look()
	var buyers: Dictionary = _board_row("Покупатели")
	var self_serve: bool = _hud.calls == before and _hud.call_rings == rings0 \
			and String(buyers.get("text", "")).ends_with("берёт из сундука") and int(buyers.get("mark", -1)) == FarmBoard.Mark.OK
	stall.queue[0]["goods"] = false
	_look()
	var call: Dictionary = _call("Покупатели")
	ok("покупатель берёт заказ из сундука — не зов; товара в сундуке нет — зовёт и звенит", self_serve
			and _hud.calls == before + 1 and _hud.call_rings == rings0 + 1 and String(call.get("text", "")).contains("просит"),
			"сам: %s · %s · зовут %d, звонков %d" % [str(self_serve), str(call.get("text", "")), _hud.calls - before,
			_hud.call_rings - rings0])
	stall.queue = []
	remove_machine(Vector2i(_bx + STALL_DX, _row))
	_stand(1)
	_look()


func _box_keep_and_full() -> void:
	var home: WormBurrow = _burrow()
	var box: RequestBox = _box()
	_feeder().stock.clear()
	_feeder().receive_item(IDs.I.APPLE, 2)
	# Груза столько, сколько просили держать: червь отдыхает молча.
	box.keep = 10
	box.slots[0].id = IDs.I.COAL
	box.slots[0].count = 8
	home._settle()
	home._try_leave()
	_look()
	ok("груза в ящике столько, сколько просили, — червь не зовёт", home.why == WormBurrow.Why.ENOUGH and _hud.calls == 0)
	# Ящик забит под крышку: это затор.
	box.keep = 0
	for s in box.slots:
		s.id = IDs.I.STONE
		s.count = DB.item_max_stack(IDs.I.STONE)
	home._settle()
	home._try_leave()
	_hud._ring_t = 0.0
	var rings0: int = _hud.call_rings
	_look()
	var call: Dictionary = _call(_who)
	ok("ящик червя полон — червь зовёт: звонок и строка, что сделать", home.why == WormBurrow.Why.BOX_FULL
			and _hud.calls == 1 and _hud.call_rings == rings0 + 1 and String(call.get("text", "")).contains("ящик"), str(call))
	for s in box.slots:
		s.take(s.count)
	home._settle()
	home._try_leave()
	_look()
	ok("ящик разгрузили — червь ушёл в рейс, зов пропал", home.state == WormBurrow.St.AWAY and _hud.calls == 0
			and _call(_who).is_empty(), "зовут %d" % _hud.calls)


func _console() -> void:
	var before: int = _hud.calls
	_stand(CONSOLE_DX - 20)
	var console: ClockworkConsole = _place("Clockwork", CONSOLE_DX) as ClockworkConsole
	_look()
	var blank: bool = _board_row("Заводной котик").is_empty()
	console.set_tape([ClockworkConsole.Cmd.TURN, ClockworkConsole.Cmd.TURN])
	_look()
	var ready: Dictionary = _board_row("Заводной котик")
	console.run()
	_look()
	var going: Dictionary = _board_row("Заводной котик")
	console._advance()
	console._advance()
	console._advance()
	_look()
	var done: Dictionary = _board_row("Заводной котик")
	ok("пульт без ленты на доску не идёт; с лентой — ждёт пуска, идёт по ней, прошёл её: ни один не зовёт", blank
			and String(ready.get("text", "")).begins_with("ждёт пуска") and int(ready.get("mark", -1)) == FarmBoard.Mark.IDLE
			and String(going.get("text", "")).begins_with("идёт") and int(going.get("mark", -1)) == FarmBoard.Mark.OK
			and console.state == ClockworkConsole.St.DONE and String(done.get("text", "")) == "лента пройдена: ждёт пуска"
			and int(done.get("mark", -1)) == FarmBoard.Mark.IDLE and _hud.calls == before,
			"без ленты нет строки: %s · «%s» · «%s» · «%s»" % [str(blank), str(ready.get("text", "")), str(going.get("text", "")),
			str(done.get("text", ""))])
	console.set_tape([ClockworkConsole.Cmd.TAKE])
	console.run()
	console._advance()
	var rings0: int = _hud.call_rings
	_hud._ring_t = 0.0
	_look()
	var call: Dictionary = _call("Заводной котик")
	ok("у заводного котика встала лента — он зовёт: на какой команде, почему и что сделать",
			console.state == ClockworkConsole.St.FAIL and _hud.calls == before + 1 and _hud.call_rings == rings0 + 1
			and String(call.get("text", "")) == "встал на команде 1 — нет сундука: поправь ленту", str(call))
	# Мигалка пускает ленту заново: котик идёт — зова нет, упёрся в то же самое — зов тот же.
	console.run()
	_look()
	var went: bool = console.state == ClockworkConsole.St.RUN and _hud.calls == before
	_later(3.0)
	console._advance()
	_hud._ring_t = 0.0
	_look()
	ok("зов мигнул — котик пошёл заново и встал там же: это тот же зов, второго звонка нет", went
			and console.state == ClockworkConsole.St.FAIL and _hud.calls == before + 1 and _hud.call_rings == rings0 + 1,
			"шёл: %s, зовут %d, звонков %d" % [str(went), _hud.calls - before, _hud.call_rings - rings0])
	console.set_tape([ClockworkConsole.Cmd.TURN])
	_look()
	ok("ленту поправили — зов пропал; котик, что ждёт пуска, не зовёт", _hud.calls == before
			and _call("Заводной котик").is_empty() and int(_board_row("Заводной котик").get("mark", -1)) == FarmBoard.Mark.IDLE)
	remove_machine(Vector2i(_bx + CONSOLE_DX, _row))
	_stand(1)
	_look()


## Курьер у пустого сундука: «возьми» не выполнить, но лента цела — нести нечего, как тележке
## без груза. Это не зов; позовёт тот, кому он носил.
func _courier() -> void:
	var before: int = _hud.calls
	_stand(CONSOLE_DX - 20)
	var console: ClockworkConsole = _place("Clockwork", CONSOLE_DX) as ClockworkConsole
	var chest_at: Vector2i = console.cell + console.cat + Vector2i(console.face, 0)
	var chest: Chest = put_machine("Chest", chest_at, 0) as Chest
	console.set_tape([ClockworkConsole.Cmd.TAKE])
	console.run()
	console._advance()
	var rings0: int = _hud.call_rings
	_hud._ring_t = 0.0
	_look()
	var row: Dictionary = _board_row("Заводной котик")
	ok("курьер у пустого сундука ждёт груз и не зовёт: лента цела", chest != null and console.state == ClockworkConsole.St.FAIL
			and console.why == ClockworkConsole.Why.EMPTY and _hud.calls == before and _hud.call_rings == rings0
			and String(row.get("text", "")) == "ждёт груз: сундук пуст" and int(row.get("mark", -1)) == FarmBoard.Mark.IDLE,
			"%s · зовут %d" % [str(row.get("text", "")), _hud.calls - before])
	remove_machine(chest_at)
	remove_machine(Vector2i(_bx + CONSOLE_DX, _row))
	_stand(1)
	_look()


## Строитель без блоков: «поставь» не выполнить, лента цела, а нести блоки в сундук у пульта
## некому, кроме хозяина. Это зов, и строка говорит не «поправь ленту», а куда заглянуть.
func _builder() -> void:
	var before: int = _hud.calls
	_stand(CONSOLE_DX - 20)
	var console: ClockworkConsole = _place("Clockwork", CONSOLE_DX) as ClockworkConsole
	var chest: Chest = put_machine("Chest", console.cell + Vector2i(-1, 0), 0) as Chest
	var front: Vector2i = console.front_cell()
	console.set_tape([ClockworkConsole.Cmd.PLACE])
	console.run()
	console._advance()
	var rings0: int = _hud.call_rings
	_hud._ring_t = 0.0
	_look()
	var call: Dictionary = _call("Заводной котик")
	ok("строителю нечего ставить — он зовёт: лента цела, строка шлёт к сундуку у пульта", chest != null
			and console.supply() == chest and console.state == ClockworkConsole.St.FAIL
			and console.why == ClockworkConsole.Why.NO_BLOCK and _hud.calls == before + 1 and _hud.call_rings == rings0 + 1
			and String(call.get("text", "")) == "встал на команде 1 — нет блоков: загляни в сундук у пульта",
			"причина %d · %s" % [console.why, str(call)])
	Workplace.stow(chest, IDs.I.STONE, 1)
	console.run()
	console._advance()
	_look()
	ok("блок в сундук положили — котик поставил его, зов пропал", console.state != ClockworkConsole.St.FAIL
			and World.get_tile_v(front) == IDs.T.STONE and _hud.calls == before and _call("Заводной котик").is_empty(),
			"состояние %d, тайл %d, зовут %d" % [console.state, World.get_tile_v(front), _hud.calls - before])
	World.set_tile(front.x, front.y, IDs.T.AIR)
	remove_machine(chest.cell)
	remove_machine(Vector2i(_bx + CONSOLE_DX, _row))
	_stand(1)
	_look()


# ------------------------------------------------------------------ СПИСОК

func _open_list() -> void:
	_feeder().stock.clear()
	_burrow()._settle()
	_burrow()._try_leave()
	_look()
	_hud._on_bell()
	var row_text: String = ""
	for s in _journal.board.get("sections", []):
		for r in s["rows"]:
			if int(r["mark"]) == FarmBoard.Mark.ASK:
				row_text = FarmBoard.row_text(r)
	ok("клик по колокольчику открывает журнал на странице «Хозяйство»; строка «?» говорит, где зовущий",
			_journal.visible and _journal.page == JournalPanel.PAGE_FARM and row_text.contains("лакомство")
			and row_text.ends_with("· → %d шагов" % (BURROW_DX - 1)), row_text)
	# Тап по строке «?» — дорога к зовущему. Заголовок раздела и палец, который листает, — нет.
	var asked: Vector2 = Vector2.INF
	var other: Vector2 = Vector2.INF
	for p in _journal.farm_placed():
		var line: Dictionary = _journal._farm_lines[int(p["i"])]
		var at: Vector2 = (p["rect"] as Rect2).get_center()
		if String(line["kind"]) == "row" and int(line["row"]["mark"]) == FarmBoard.Mark.ASK:
			asked = at
		elif String(line["kind"]) != "row" and other == Vector2.INF:
			other = at
	_hud._call_card_t = 0.0
	_tap(other)
	var idle: bool = _journal.visible and _hud._call_card_t <= 0.0
	_tap(asked, true)
	var scrolled: bool = _journal.visible and _hud._call_card_t <= 0.0
	_tap(asked)
	_hud._compute_tracker()
	ok("тап по строке «?» закрывает журнал и ведёт карточку к зовущему; заголовок и палец, который листает, — нет",
			asked != Vector2.INF and other != Vector2.INF and idle and scrolled and not _journal.visible
			and _hud._call_card_t > 0.0 and _hud.card_text == "Зовёт: %s" % _who,
			"мимо: %s, листал: %s, журнал открыт: %s, карточка «%s»" % [str(idle), str(scrolled), str(_journal.visible),
			_hud.card_text])
	_hud._call_card_t = 0.0
	_hud._state_t = 0.0
	# Строка без «?» с местом (раньше дороги не было) — тоже дорога: «Дорога: …», что с постройкой
	# сейчас и стрелка. Копилка с рыбками ни о чём не просит — её строка без «?».
	var pail: FishPail = _place("Pail", PAIL_DX) as FishPail
	pail.fish = 12
	_journal.refresh_board()
	_hud._on_bell()
	var plain: Vector2 = Vector2.INF
	var plain_row: Dictionary = {}
	for p in _journal.farm_placed():
		var line: Dictionary = _journal._farm_lines[int(p["i"])]
		if String(line["kind"]) == "row" and line["row"]["cell"] == pail.cell:
			plain = (p["rect"] as Rect2).get_center()
			plain_row = line["row"]
	_tap(plain)
	_hud._compute_tracker()
	var led_plain: bool = not _journal.visible and _hud._lead_t > 0.0 and _hud.card_text == "Дорога: Копилка" \
			and _hud.card_at == World.cell_to_world(pail.cell) and _hud._call_caption == String(plain_row.get("text", "?"))
	ok("тап по строке без «?» (раньше — ничего) тоже показывает дорогу: «Дорога: …», что с постройкой и стрелка",
			plain != Vector2.INF and int(plain_row.get("mark", -1)) != FarmBoard.Mark.ASK and led_plain,
			"карточка «%s» · «%s», строка %s" % [_hud.card_text, _hud._call_caption, str(plain_row)])
	# Подпись строки сменилась (работник ушёл на другое место, заказ набран) — дорога ведёт к той
	# же постройке; строка о вещи называет постройку («Горам» на почте → «Ракета»).
	_hud._lead_row["name"] = "Другая подпись"
	_hud._compute_tracker()
	var renamed: bool = _hud._lead_t > 0.0 and _hud.card_text == "Дорога: Копилка"
	var titles: bool = FarmBoard.place_title({"name": "Горам", "place": "Ракета"}) == "Ракета" \
			and FarmBoard.place_title({"name": "Уголёк · корзина"}) == "Уголёк"
	ok("подпись строки сменилась — дорога к той же постройке; строка о вещи называет постройку", renamed and titles,
			"карточка «%s»" % _hud.card_text)
	# Постройку сняли, пока шёл: на свежей доске её нет — карточка возвращается к цели.
	remove_machine(pail.cell)
	_journal.refresh_board()
	_hud._compute_tracker()
	ok("постройку сняли, пока шёл, — карточка возвращается к цели", _hud._lead_t <= 0.0
			and not _hud.card_text.begins_with("Дорога: "), "карточка «%s»" % _hud.card_text)
	_hud._lead_t = 0.0
	_hud._state_t = 0.0
	_journal.show_page(JournalPanel.PAGE_DIARY)
	_journal.close()
	# Телефон: на кнопке журнала счётчик — тап открывает сразу «Хозяйство».
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	if tc == null:
		ok("сенсорное управление создано", false)
		return
	var touch0: bool = UI.touch_on
	tc.set_enabled(true)
	UI.touch_on = true
	tc._press("journal")
	var farm_first: bool = _journal.visible and _journal.page == JournalPanel.PAGE_FARM and tc.farm_asks() == 1
	_journal.show_page(JournalPanel.PAGE_DIARY)
	tc._press("journal")
	var closed: bool = not _journal.visible
	ok("телефон: кнопка журнала со счётчиком открывает «Хозяйство», второй тап закрывает", farm_first and closed,
			"счётчик %d" % tc.farm_asks())
	_hud._lay = {}
	_hud._ensure_layout()
	ok("на телефоне колокольчика-кнопки нет: счётчик стоит на кнопке журнала", not _hud.layout_rect("bell").has_area())
	# Зовов нет — кнопка журнала открывает его как обычно.
	_feeder().receive_item(IDs.I.APPLE, 1)
	_burrow()._try_leave()
	_journal.refresh_board()
	tc._press("journal")
	ok("никто не зовёт — журнал открывается на прежней странице", _journal.visible and _journal.page == JournalPanel.PAGE_DIARY
			and tc.farm_asks() == 0)
	_journal.close()
	tc.set_enabled(false)
	UI.touch_on = touch0
	_hud._lay = {}


func _card() -> void:
	_burrow()._come_back()
	_burrow()._try_leave()
	_look()
	var set_card: bool = _hud._set_call_card()
	ok("целей поважнее нет — карточка «Сейчас» ведёт к тому, кто зовёт", set_card and _hud.card_text == "Зовёт: %s" % _who
			and _hud.card_at.distance_to(World.cell_to_world(_burrow().cell)) < 1.0 and _hud.card_icon == IDs.I.WORM_BURROW,
			"«%s»" % _hud.card_text)
	_feeder().receive_item(IDs.I.APPLE, 1)
	_burrow()._try_leave()
	_look()
	ok("никто не зовёт — карточка остаётся цели", not _hud._set_call_card())
	_hud._state_t = 0.0


func _modes() -> void:
	_burrow()._come_back()
	_burrow()._try_leave()
	_look()
	var one: bool = _hud.calls == 1 and _hud.layout_rect("bell").has_area()
	Game.creative = true
	_look()
	var none: bool = _hud.calls == 0 and not _hud.layout_rect("bell").has_area() and _hud.call_list().is_empty()
	Game.creative = false
	ok("в мастерской хозяйство не зовёт", one and none)
	# Новый мир или загрузка (World.explored_reset): зовы, с которыми мир пришёл, считаются молча —
	# и когда тишина кончилась, о них уже сказано.
	var rings0: int = _hud.call_rings
	_hud._call_mute = 0.0
	World.explored_reset.emit()
	var muted: bool = _hud._call_mute > 0.0 and _hud._call_keys.is_empty()
	_look()
	var counted: bool = _hud.calls == 1 and _hud.call_rings == rings0
	_hud._call_mute = 0.0
	_hud._ring_t = 0.0
	_look()
	ok("мир загружен с зовом — счётчик есть, звонка нет: ни сразу, ни когда тишина кончилась", muted and counted
			and _hud.calls == 1 and _hud.call_rings == rings0, "тишина: %s, счёт: %s, звонков %d" % [str(muted), str(counted),
			_hud.call_rings - rings0])


func _cleanup() -> void:
	for dx in [FEEDER_DX, BURROW_DX, BOX_DX, BASKET_DX, BASKET_DX + 1, PAIL_DX, CONSOLE_DX, STALL_DX]:
		var m = _at(dx)
		if m == null or not is_instance_valid(m):
			continue
		if m is Workplace:
			(m as Workplace).worker = 0
		if m is WormBurrow:
			(m as WormBurrow).clear()
		if m is WormFeeder:
			(m as WormFeeder).stock.clear()
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		remove_machine(Vector2i(_bx + dx, _row))
	Game.farm.clear()
	Game.workers_waiting.clear()
	_journal.close()
	_journal.refresh_board()
	_hud.reset_calls()
	_hud._lay = {}
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()

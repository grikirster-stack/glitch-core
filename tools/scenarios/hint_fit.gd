extends ScenarioBase
## Подсказки построек целиком влезают в плашку над хотбаром на ПК — вместе с хвостом
## « · [X] — забрать» (плашка не шире 600 px, тексту — 584). Плейтест башни, декабрь 2026:
## у огонька счёт угля обрывался на «угл…», у раздатчика (88 знаков) не было видно ни «повернуть»,
## ни «сундук пуст», ни «ждёт» — подсказка есть, а до игрока не доходит.
##  * каждая постройка в обычном состоянии;
##  * логика на лучах во всех настройках: заслонка, пианино, защёлка, задержка, мигалка,
##    нейрон, датчик, плитка, рычаг, лампа, стекло, огонёк (цвета, уголь, солнце, уголь в лапе);
##  * раздатчик: пуст, ждёт — с каждым предметом игры;
##  * опора канатки и нора червя: все их строки, с самым длинным именем червя.

## Все виды построек (MachineBase.create): новый вид — дописать сюда.
const KINDS: Array = ["Chest", "Burner", "Pharos", "Mirror", "Mixer", "Prism", "Collector", "Accumulator", "Siren",
		"RainbowCore", "SporeBed", "Press", "Storage", "CatBed", "Ember", "ColorGlass", "Shutter", "Lever", "Button",
		"Pylon", "Scoreboard", "SkiRental", "Plate", "Sensor", "SignalLamp", "Piano", "Launcher", "Latch", "Delay",
		"Blinker", "Dispenser", "Neuron", "WormBurrow", "WormFeeder", "RequestBox", "Basket", "Cart", "Pail", "Stall",
		"Rod", "Barrel", "Mail", "Bench", "Guard"]
## Ширина текста в плашке ПК: HUD даёт подсказке hint_max − 16, а hint_max — не больше 600.
const PLATE_W: float = 584.0


func run() -> void:
	var hud: HUD = UI.hud
	if hud == null:
		ok("есть HUD", false)
		finish()
		return
	var cut: Array = []
	var seen: int = 0
	var none: Array = []
	for kind in KINDS:
		var m: MachineBase = MachineBase.create(String(kind))
		if m == null:
			none.append(kind)
			continue
		for h in _hints(String(kind), m):
			if String(h) == "":
				continue
			seen += 1
			var full: String = String(h) + HUD.HINT_PICKUP_TAIL
			if hud._fit_text(full, UI.FONT["body"], PLATE_W) != full:
				cut.append("%s: «%s» — %d px" % [kind, h, int(hud._tw(full, UI.FONT["body"]))])
		m.free()
	ok("все виды построек из списка создаются", none.is_empty(), str(none))
	# Строки самого HUD, что кончаются забором: «[E] — открыть сундук · [X] — забрать» и другие.
	var consts: Dictionary = (HUD as Script).get_script_constant_map()
	for name in consts.keys():
		var v = consts[name]
		if not (v is String) or not String(name).begins_with("HINT_") or String(name) == "HINT_PICKUP_TAIL":
			continue
		seen += 1
		if hud._fit_text(String(v), UI.FONT["body"], PLATE_W) != String(v):
			cut.append("HUD.%s: «%s» — %d px" % [name, v, int(hud._tw(String(v), UI.FONT["body"]))])
	ok("подсказки построек (%d строк) влезают в плашку ПК вместе с « · [X] — забрать»" % seen, cut.is_empty() and seen > 150,
			"обрезано %d: %s" % [cut.size(), " | ".join(PackedStringArray(cut.slice(0, 6)))])
	# Что говорит раздатчик: состояние видно, а не обрезано.
	ok("раздатчик говорит, что ждёт и что сундук пуст", Dispenser.hint_for(false, true, IDs.I.APPLE).contains("ждёт")
			and Dispenser.hint_for(false, true, IDs.I.APPLE).contains("яблоко") and Dispenser.hint_for(true, false, IDs.I.NONE).contains("пуст")
			and Dispenser.hint_for(false, false, IDs.I.NONE).contains("повернуть"))
	ok("огонёк с углём в лапе зовёт подкинуть, без угля — сменить цвет и повернуть",
			Ember.hint_for(Beams.R, 3, false, true).contains("подкинуть уголь") and Ember.hint_for(Beams.R, 3, false, false).contains("угля 3")
			and Ember.hint_for(Beams.G, 0, true, false).contains("солнце") and Ember.hint_for(Beams.B, 0, false, false).contains("ПКМ — повернуть"))
	finish()


## Все строки, что постройка вида kind говорит в плашке: обычное состояние и настройки.
func _hints(kind: String, m: MachineBase) -> Array:
	var out: Array = []
	if m.has_method("logic_hint"):
		out.append(String(m.call("logic_hint")))
	match kind:
		"Shutter":
			for mode in [Shutter.MODE_YES, Shutter.MODE_NOT]:
				m.set("mode", mode)
				out.append(m.logic_hint())
		"Piano":
			for d in MeowPiano.NOTES.size():
				m.dir = d
				out.append(m.logic_hint())
		"Latch", "Lever", "Plate":
			for on in [false, true]:
				m.set("on", on)
				out.append(m.logic_hint())
		"Delay":
			for d in Balance.DELAY_TICKS.size():
				m.dir = d
				out.append(m.logic_hint())
		"Blinker":
			for d in Balance.BLINK_TICKS.size():
				m.dir = d
				out.append(m.logic_hint())
		"Neuron":
			for on in [false, true]:
				m.set("firing", on)
				out.append(m.logic_hint())
		"Sensor":
			for d in BeamSensor.MODES.size():
				m.dir = d
				out.append(m.logic_hint())
		"SignalLamp":
			for c in [0, Beams.W]:
				m.set("lit_color", c)
				out.append(m.logic_hint())
		"ColorGlass":
			for c in range(1, Beams.NAME.size()):
				m.set("filter", c)
				out.append(m.logic_hint())
		"Ember":
			for c in Ember.COLORS:
				for coal in [0, Balance.EMBER_FUEL_MAX]:
					for sun in [false, true]:
						for paw in [false, true]:
							out.append(Ember.hint_for(int(c), coal, sun, paw))
		"Dispenser":
			out.append(Dispenser.hint_for(true, false, IDs.I.NONE))
			out.append(Dispenser.hint_for(false, true, IDs.I.NONE))
			for id in DB.item_defs.keys():
				out.append(Dispenser.hint_for(false, true, int(id)))
		"Pylon":
			out.append_array([Pylon.HINT_CABLE, Pylon.HINT_BARE, Pylon.HINT_NO_CABIN, Pylon.HINT_CALL, Pylon.HINT_CALL_LIT])
		"RequestBox":
			# Один груз, все грузы разом (« и ещё 6») и груз, на который червю нужно снаряжение.
			var box: RequestBox = m as RequestBox
			var all: int = (1 << WormPets.CARGO.size()) - 1
			for i in WormPets.CARGO.size():
				for asks in [1 << i, all]:
					box.asks = asks
					box.dir = i
					out.append(box.chest_hint())
		"SkiRental":
			# Свой прокат (бесплатно) и чужой (за рыбки): каждая вещь с витрины.
			var rental: SkiRental = m as SkiRental
			for d in SkiRental.GEAR.size():
				rental.dir = d
				for uid in [WormPets.uid_of(player), 987654]:
					rental.owner_uid = uid
					out.append(rental.hint())
		"WormBurrow":
			var burrow: WormBurrow = m as WormBurrow
			burrow.has_worm = true
			burrow.trips = 999
			for i in WormPets.NAMES.size():
				burrow.name_i = i
				for st in [WormBurrow.St.AWAY, WormBurrow.St.SLEEP, WormBurrow.St.HOME]:
					burrow.state = int(st)
					burrow.progress = 0.0
					out.append(burrow.logic_hint())
				for why in [WormBurrow.Why.NONE, WormBurrow.Why.NO_FEEDER, WormBurrow.Why.NO_BOX, WormBurrow.Why.BOX_FULL]:
					out.append(WormBurrow.wait_hint(burrow.worm_name(), int(why), 1))
				for layer in [1, 2]:
					out.append(WormBurrow.wait_hint(burrow.worm_name(), WormBurrow.Why.NO_GEAR, layer))
			for layer in [1, 2]:
				out.append(WormBurrow.gear_hint(int(WormPets.GEAR_ITEMS[layer])))
			for i in WormPets.DECOR.size():
				out.append(WormBurrow.decor_hint(i))
			burrow.owner_uid = 987654
			out.append(burrow.logic_hint())
	return out

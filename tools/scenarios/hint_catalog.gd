class_name HintCatalog
extends RefCounted
## Что постройки говорят в плашке над хотбаром: каждая постройка в обычном состоянии и во
## всех настройках. Один список на две проверки: hint_fit — строки целиком входят в плашку
## ПК, phone_plate — на телефоне из них получается понятный хвост кнопки «Забрать».

## Все виды построек (MachineBase.create): новый вид — дописать сюда.
const KINDS: Array = ["Chest", "Burner", "Pharos", "Mirror", "Mixer", "Prism", "Collector", "Accumulator", "Siren",
		"RainbowCore", "SporeBed", "Press", "Storage", "CatBed", "Ember", "ColorGlass", "Shutter", "Lever", "Button",
		"Pylon", "Scoreboard", "SkiRental", "Plate", "Sensor", "SignalLamp", "Piano", "Launcher", "Latch", "Delay",
		"Blinker", "Dispenser", "Neuron", "WormBurrow", "WormFeeder", "RequestBox", "Basket", "Cart", "Pail", "Stall",
		"Rod", "Barrel", "Mail", "Bench", "Guard", "Oven", "OrderBox", "Counter", "Lumber", "Clockwork", "LightBud",
		"FlowerLamp", "Cauldron", "Goal", "Hoop", "Dynamite", "AtomBomb", "Screen", "Statue"]


## Все строки, что постройка вида kind говорит в плашке: обычное состояние и настройки.
## hero_uid — герой проверки: свой прокат бесплатный, чужой — за рыбки.
static func hints(kind: String, m: MachineBase, hero_uid: int) -> Array:
	var out: Array = []
	if m.has_method("logic_hint"):
		out.append(String(m.call("logic_hint")))
	match kind:
		"Dynamite", "AtomBomb":
			# Фитиль горит: самый длинный отсчёт.
			var charge: Dynamite = m as Dynamite
			out.append(Dynamite.hint_for(true, charge.fuse_time(), charge.fuse_time()))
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
		"Counter":
			# Каждое основание с самой широкой цифрой.
			for d in Balance.COUNTER_BASES.size():
				m.dir = d
				m.set("value", int(Balance.COUNTER_BASES[d]) - 1)
				out.append(m.logic_hint())
		"Clockwork":
			# Полная лента: идёт последняя команда, готово и отказ с самой длинной причиной.
			var full: Array = []
			for i in Balance.CLOCKWORK_TAPE:
				full.append(ClockworkConsole.Cmd.STEP)
			m.call("set_tape", full)
			out.append(m.logic_hint())
			m.set("cur", Balance.CLOCKWORK_TAPE - 1)
			for st in [ClockworkConsole.St.RUN, ClockworkConsole.St.DONE]:
				m.set("state", st)
				out.append(m.logic_hint())
			m.set("state", ClockworkConsole.St.FAIL)
			for why in range(1, ClockworkConsole.WHY_TEXT.size()):
				m.set("why", why)
				out.append(m.logic_hint())
		"Neuron":
			for on in [false, true]:
				m.set("firing", on)
				out.append(m.logic_hint())
		"Goal":
			# Самый широкий счёт.
			m.set("score", Balance.GOAL_MAX)
			out.append(m.logic_hint())
		"Statue":
			# Свой на каждой ступени, у готового — самый широкий счёт; чужой с длинным ником: пустой и отлитый.
			var figure: CatStatue = m as CatStatue
			figure.owner_uid = WormPets.uid_of(Game.player)
			figure.rubs = CatStatue.RUBS_MAX
			for lv in CatStatue.max_level() + 1:
				figure.level = lv
				out.append(figure.logic_hint())
			figure.owner_uid = 1
			figure.owner_nick = "Снежинка Мур"
			for lv in [0, 1]:
				figure.level = lv
				out.append(figure.logic_hint())
		"Hoop":
			m.set("score", Balance.HOOP_MAX)
			out.append(m.logic_hint())
		"Sensor":
			for d in BeamSensor.MODES.size():
				m.dir = d
				out.append(m.logic_hint())
		"SignalLamp":
			for c in [0, Beams.W]:
				m.set("lit_color", c)
				out.append(m.logic_hint())
		"LightBud":
			# Ждёт луч (с процентами и без), растёт под каждым цветом с самым широким числом,
			# раскрылся каждым цветом, помят налётом.
			var bud: LightBud = m as LightBud
			bud.grow = 0.99
			out.append(bud.logic_hint())
			for c in range(1, Beams.NAME.size()):
				bud.bloom = 0
				bud.lit = c
				bud.grow = 1.0
				out.append(bud.logic_hint())
				bud.bloom = c
				out.append(bud.logic_hint())
			bud.bloom = LightBud.RAINBOW
			out.append(bud.logic_hint())
			bud.bloom = 0
			bud.raid_stopped = true
			out.append(bud.logic_hint())
		"FlowerLamp":
			# Пуст и светит каждым цветом, радужным тоже.
			for c in range(0, LightBud.RAINBOW + 1):
				m.set("petal", c)
				out.append(m.logic_hint())
		"Mirror":
			for split in [false, true]:
				m.set("half", split)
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
			m.raid_stopped = true
			out.append(m.logic_hint())
		"Dispenser":
			out.append(Dispenser.hint_for(true, false, IDs.I.NONE))
			out.append(Dispenser.hint_for(true, false, IDs.I.NONE, true))
			out.append(Dispenser.hint_for(false, true, IDs.I.NONE))
			out.append(Dispenser.hint_for(false, false, IDs.I.NONE, false, true))
			for id in DB.item_defs.keys():
				out.append(Dispenser.hint_for(false, true, int(id)))
		"Pylon":
			out.append_array([Pylon.HINT_CABLE, Pylon.HINT_BARE, Pylon.HINT_NO_CABIN, Pylon.HINT_CALL, Pylon.HINT_CALL_LIT])
			# Гондола с грузом: каждая вещь игры полной кабинкой и с «+12» (два заказа пополам).
			for id in DB.item_defs.keys():
				if not OrderBox.can_order(int(id)):
					continue
				var half: int = Balance.CABIN_CARGO / 2
				out.append(Pylon.hint_cargo(Cableway.cargo_brief({"cargo": [[int(id), Balance.CABIN_CARGO, -1]]})))
				out.append(Pylon.hint_cargo(Cableway.cargo_brief(
						{"cargo": [[int(id), half, -1], [IDs.I.COAL, Balance.CABIN_CARGO - half, -1]]})))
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
				for uid in [hero_uid, 987654]:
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
				for why in [WormBurrow.Why.NONE, WormBurrow.Why.NO_FEEDER, WormBurrow.Why.NO_BOX, WormBurrow.Why.BOX_FULL,
						WormBurrow.Why.ENOUGH]:
					out.append(WormBurrow.wait_hint(burrow.worm_name(), int(why), 1))
				for layer in [1, 2]:
					out.append(WormBurrow.wait_hint(burrow.worm_name(), WormBurrow.Why.NO_GEAR, layer))
			for layer in [1, 2]:
				out.append(WormBurrow.gear_hint(int(WormPets.GEAR_ITEMS[layer])))
			for i in WormPets.DECOR.size():
				out.append(WormBurrow.decor_hint(i))
			burrow.owner_uid = 987654
			out.append(burrow.logic_hint())
		"OrderBox":
			# Без заказов; заказ на каждую вещь игры — пустой и набранный до 99 (самая длинная
			# строка: длинное имя и «99/99»); четыре заказа сразу («+3»).
			var obox: OrderBox = m as OrderBox
			out.append(obox.chest_hint())
			for id in DB.item_defs.keys():
				if not OrderBox.can_order(int(id)):
					continue
				obox.want_id[0] = int(id)
				obox.want_n[0] = OrderBox.MAX_COUNT
				out.append(obox.chest_hint())
				Inventory.stack_into(obox.slots, int(id), OrderBox.MAX_COUNT)
				out.append(obox.chest_hint())
				for k in OrderBox.ROWS - 1:
					obox.want_id[k + 1] = [IDs.I.COAL, IDs.I.GLASS, IDs.I.APPLE][k]
					obox.want_n[k + 1] = 5
				out.append(obox.chest_hint())
				for k in OrderBox.ROWS:
					obox.want_id[k] = IDs.I.NONE
					obox.want_n[k] = 0
				for s in obox.slots:
					s.take(s.count)
		"Oven":
			# Печётся (печка свободна и полна), остановлена налётом — и рецепт каждого края:
			# плод в нём свой (вишня, шишка, гриб).
			var oven: Oven = m as Oven
			var here: String = World.biome
			for b in Biomes.ORDER:
				World.biome = String(b)
				out.append(oven.logic_hint())
			World.biome = here
			oven.baking = true
			oven.progress = 1.0
			out.append(oven.logic_hint())
			oven.stock = {IDs.I.FLOUR: 99, IDs.I.EGG: 99, IDs.I.CHERRY: 99, IDs.I.COAL: 99}
			oven._net_sets = Balance.OVEN_SETS
			out.append(oven.logic_hint())
			# Остальная выпечка (#1203): что заложит E, печётся и печка полна.
			for b in range(1, Oven.BAKES.size()):
				out.append(Oven.idle_hint(b))
				oven.bake = b
				oven.in_oven = b
				oven.stock = {IDs.I.FLOUR: 1}
				out.append(oven.logic_hint())
				oven.stock = {IDs.I.FLOUR: 99, IDs.I.EGG: 99, IDs.I.APPLE: 99, IDs.I.COCONUT: 99, IDs.I.MILK: 99,
						IDs.I.COAL: 99}
				out.append(oven.logic_hint())
			oven.bake = Oven.PIE
			oven.in_oven = Oven.PIE
			oven.raid_stopped = true
			out.append(oven.logic_hint())
		"Cauldron":
			# Помят налётом, варит — и в каждом краю с самыми длинными именами его даров: два дара
			# в котле, рецепт края, прошлая варка с каждым счётом. Свой мир сервера, где кладовая
			# добрана тем, что в земле, — тоже.
			out.append(Cauldron.hint_for(true, false, 0, [], [], [], -1))
			out.append(Cauldron.hint_for(false, true, 100, [], [], [], -1))
			var pools: Array = [Brew.larder("meadow", ["palm"])]
			for b in Biomes.ORDER:
				pools.append(Brew.larder(String(b)))
			for pool in pools:
				var long: Array = (pool as Array).duplicate()
				long.sort_custom(func(a, b) -> bool: return DB.item_name(int(a)).length() > DB.item_name(int(b)).length())
				out.append(Cauldron.hint_for(false, false, 0, long.slice(0, 2), [], [], -1))
				out.append(Cauldron.hint_for(false, false, 0, [], long.slice(0, 3), [], -1))
				for hits in Brew.PARTS:
					out.append(Cauldron.hint_for(false, false, 0, [], [], long.slice(0, 3), hits))
	return out

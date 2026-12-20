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
	for kind in HintCatalog.KINDS:
		var m: MachineBase = MachineBase.create(String(kind))
		if m == null:
			none.append(kind)
			continue
		for h in HintCatalog.hints(String(kind), m, WormPets.uid_of(player)):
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
	var sensor := BeamSensor.new()
	sensor.dir = BeamSensor.MODE_STRANGER
	var previous: String = Tr.language()
	for language in Tr.languages():
		Tr.set_language(language, false)
		var full: String = sensor.logic_hint() + Tr.s(HUD.HINT_PICKUP_TAIL)
		var width: float = hud._tw(full, UI.FONT["body"])
		ok("датчик чужого игрока влезает с действиями (%s)" % language,
				hud._fit_text(full, UI.FONT["body"], PLATE_W) == full,
				"%.1f px из %.0f px" % [width, PLATE_W])
	Tr.set_language(previous, false)
	sensor.free()
	finish()

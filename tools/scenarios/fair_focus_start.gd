extends ScenarioBase
## Первое дело на ярмарке и подсказка про бонус (#1516). Зонд вражды по сети: гость с одним прилавком так
## и не взял бонус — делом стоял пруд, а журнал звал «ещё 3 по делу «Пруд»» и «начни с удочки».
##  * у игрока только прилавок с продавцом — записался на ярмарку, первое дело — прилавок;
##  * удочка с рыбаком — пруд; только почтовая площадка — почта; ничего нет — пруд, как раньше;
##  * в Адском краю воды нет (ни озера, ни дождя): журнал вместо «начни с удочки» говорит, что пруд не
##    налить, и зовёт к прилавку или почте, — и эта строка переведена;
##  * выбранное на завтра дело на бонус не набирает, а рыбки сегодня идут с другого — журнал говорит
##    выбрать его на завтра; выбрал — подсказки нет;
##  * подсказка переведена на все языки игры.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const HINT: String = "Бонус +%d даёт только выбранное дело, а сегодня рыбки идут с дела «%s» — выбери его на завтра."
const DRY: String = "Воды здесь нет — пруд не налить. Начни с прилавка или почты."
const ROD_START: String = "Начни с удочки у пруда и копилки рядом."

var _uid: int = 0
var _base: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.rivalry_pilot = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	_base = World.world_to_cell(player.global_position)
	var stall: Stall = _put("Stall", 3) as Stall
	if stall == null:
		finish()
		return
	stall.seller.hire(player, Workers.free_name(player, 7))
	ok("у игрока только прилавок с продавцом — первое дело на ярмарке прилавок", _join_lane() == 1, _said())
	remove_machine(stall.cell)
	var rod: WorkRod = _put("Rod", 3) as WorkRod
	if rod == null:
		finish()
		return
	rod.worker = 1
	ok("удочка с рыбаком — первое дело пруд", _join_lane() == 0, _said())
	remove_machine(rod.cell)
	var pad: MailPad = _put("Mail", 3) as MailPad
	if pad == null:
		finish()
		return
	ok("только почтовая площадка — первое дело почта", _join_lane() == 2, _said())
	remove_machine(pad.cell)
	ok("ничего нет — пруд, как раньше", _join_lane() == 0, _said())
	_dry_hell()
	# Подсказка: на завтра выбран пруд, а рыбки сегодня идут с прилавка.
	_dawn()
	Game.fair.record(_uid, "stall", 4)
	var hint: String = HINT % [Fair.FOCUS_POINTS, Tr.s("Прилавок")]
	ok("на завтра выбран пруд, а рыбки идут с прилавка — журнал говорит выбрать прилавок", _has_row(hint), hint)
	ok("выбрал прилавок на завтра — подсказки нет", Game.fair.command(player, Fair.Act.FOCUS, 1)["ok"]
			and not _has_row(hint))
	Game.fair.command(player, Fair.Act.FOCUS, 0)
	Game.fair.record(_uid, "fish", 3)
	ok("пруд тоже набрал на бонус — подсказки нет", not _has_row(hint))
	var missing: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		if lang == Tr.SOURCE:
			continue
		Tr.set_language(lang, false)
		var shown: String = Tr.s(HINT)
		if shown == HINT or has_cyrillic(shown) or shown.count("%") != HINT.count("%"):
			missing.append(lang)
	Tr.set_language(language, false)
	ok("подсказка переведена на все языки игры", missing.is_empty(), ", ".join(missing))
	Game.fair.command(player, Fair.Act.LEAVE)
	player.invuln = 0.0
	finish()


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)


## Адский край: ни озера, ни лужи, и дождевая бочка не копит (Fair.pond_world). Край меняем только на
## время проверки — мир тот же, решает край.
func _dry_hell() -> void:
	var biome0: String = World.biome
	World.biome = Biomes.MEADOW
	var wet_row: bool = _has_row(ROD_START) and not _has_row(DRY)
	World.biome = Biomes.HELL
	var dry_row: bool = _has_row(DRY) and not _has_row(ROD_START)
	World.biome = biome0
	ok("Адский край: без удочек журнал не зовёт к пруду, а пишет, что пруд не налить; в Мурграде — «начни с удочки»",
			wet_row and dry_row, "Мурград %s, Ад %s" % [str(wet_row), str(dry_row)])
	var missing: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		if lang == Tr.SOURCE:
			continue
		Tr.set_language(lang, false)
		var shown: String = Tr.s(DRY)
		if shown == DRY or has_cyrillic(shown):
			missing.append(lang)
	Tr.set_language(language, false)
	ok("строка «пруд не налить» переведена на все языки игры", missing.is_empty(), ", ".join(missing))


func _put(kind: String, dx: int):
	var m = put_machine(kind, _base + Vector2i(dx, 0), 0)
	if m == null:
		return null
	m.stamp(player)
	return m


## Записаться заново и вернуть первое дело (выбранное на завтра — то же).
func _join_lane() -> int:
	Game.fair.command(player, Fair.Act.LEAVE)
	if not Game.fair.command(player, Fair.Act.JOIN)["ok"]:
		return -1
	var view: Dictionary = Game.fair.view(player)
	return int(view.get("focus", -1)) if int(view.get("focus", -1)) == int(view.get("next", -2)) else -2


func _said() -> String:
	var view: Dictionary = Game.fair.view(player)
	return "дело %s, на завтра %s" % [view.get("focus", "—"), view.get("next", "—")]


func _has_row(part: String) -> bool:
	var sections: Array = FarmBoard.build(player).get("sections", [])
	if sections.is_empty():
		return false
	for row in sections[0].get("rows", []):
		if String(row.get("text", "")) == part:
			return true
	return false

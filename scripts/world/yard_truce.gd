extends RefCounted
## Учебная вывеска Пушка: опция на мир, один обычный обмен и обратимая ссора.
## Ни один переход не строит и не разбирает блоки, не трогает кошелёк и зачёт.

const WAIT_DAWNS: int = 2
const WHEAT_COST: int = 2
const REPAIR_LOGS: int = 1

var enrolled: bool = false
var upset: bool = false
var wait_left: int = 0
var rested: bool = false  # После примирения вывеска закрыта для повторной пробы до рассвета.
var traded: bool = false
var reserved: bool = false  # Уже обещанное яблоко не пропадает из-за ссоры.


func can_prank() -> bool:
	return enrolled and not upset and not rested


func prank() -> bool:
	if not can_prank():
		return false
	upset = true
	wait_left = WAIT_DAWNS
	return true


func next_shift() -> void:
	wait_left = maxi(0, wait_left - 1)
	rested = false
	traded = false


func settle(inv: Inventory) -> bool:
	if not enrolled or not upset:
		return false
	if wait_left > 0 and not inv.remove_id(IDs.I.LOG, REPAIR_LOGS):
		return false
	upset = false
	wait_left = 0
	rested = true
	return true


func can_reserve() -> bool:
	return enrolled and not upset and not traded and not reserved


func reserve() -> bool:
	if not can_reserve():
		return false
	reserved = true  # Не берём залог и не кладём яблоко в рюкзак до обмена.
	return true


func cancel_reservation() -> bool:
	if not enrolled or not reserved:
		return false
	reserved = false
	return true


func can_trade(inv: Inventory) -> bool:
	if not enrolled or traded or (upset and not reserved) or inv.count_of(IDs.I.WHEAT) < WHEAT_COST:
		return false
	# Яблоко принимает только открытая ячейка, в том числе освободившаяся при оплате.
	for index in mini(inv.open, inv.size):
		var stack: ItemStack = inv.get_slot(index)
		if stack.is_empty() or (stack.same(IDs.I.APPLE, 0) and stack.count < DB.item_max_stack(IDs.I.APPLE)):
			return true
	# Тот же порядок, что у Inventory.remove_id: сначала обычные стопки, потом с памятью.
	var cost_left: int = WHEAT_COST
	for plain in [true, false]:
		for index in inv.size:
			var stack: ItemStack = inv.get_slot(index)
			if stack.id != IDs.I.WHEAT or stack.is_empty() or (stack.dna == 0) != plain:
				continue
			if stack.count <= cost_left and inv.is_open(index):
				return true
			cost_left -= stack.count
			if cost_left <= 0:
				return false
	return false


func trade(inv: Inventory) -> bool:
	if not can_trade(inv):
		return false
	traded = true
	reserved = false
	inv.remove_id(IDs.I.WHEAT, WHEAT_COST)
	inv.add(IDs.I.APPLE, 1)
	return true


func save_state() -> Dictionary:
	if not enrolled and not upset and not rested and not traded and not reserved:
		return {}
	return {"enrolled": enrolled, "upset": upset, "wait": wait_left, "rested": rested, "traded": traded,
			"reserved": reserved}


func load_state(raw: Variant) -> void:
	if not raw is Dictionary:
		return
	enrolled = raw.get("enrolled") == true
	upset = raw.get("upset") == true
	rested = raw.get("rested") == true and not upset
	traded = raw.get("traded") == true
	reserved = raw.get("reserved") == true and not traded
	var wait: Variant = raw.get("wait")
	wait_left = clampi(wait, 0, WAIT_DAWNS) if upset and wait is int else 0

class_name ItemStack
extends RefCounted
## Стопка предметов в инвентаре.

var id: int = IDs.I.NONE
var count: int = 0
## Память стопки (ADR-019 § 4.6, #955): семечко, упавшее с дерева с ДНК, помнит её (Dna); 0 —
## памяти нет. Стопки с разной памятью не складываются (Inventory.stack_into, InvOps.xfer), а
## опустевшая стопка память теряет. Что можно помнить, решает Plant.seed_memory.
var dna: int = 0

func _init(p_id: int = IDs.I.NONE, p_count: int = 0, p_dna: int = 0) -> void:
	id = p_id
	count = p_count
	dna = p_dna if p_id != IDs.I.NONE else 0

func is_empty() -> bool:
	return id == IDs.I.NONE or count <= 0

## Ляжет ли предмет p_id с памятью p_dna в эту стопку (та же вещь, та же память).
func same(p_id: int, p_dna: int) -> bool:
	return id == p_id and dna == p_dna

func add(amount: int) -> int:
	count += amount
	return 0

func take(amount: int) -> int:
	var taken: int = mini(amount, count)
	count -= taken
	if count <= 0:
		id = IDs.I.NONE
		count = 0
		dna = 0
	return taken

func _to_string() -> String:
	return "ItemStack(%d x%d%s)" % [id, count, (" dna %d" % dna) if dna != 0 else ""]

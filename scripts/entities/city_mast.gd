class_name CityMast
extends Node2D
## Мачта городской канатки (docs/city.md): решётчатый столб от мостовой до опоры, что висит
## над крышами. Только рисунок: мимо него ходят, как мимо фонаря. Высоту задаёт World.

const C_STEEL: Color = Color("#5E6B78")
const C_STEEL_HI: Color = Color("#8C97AA")
const C_STEEL_D: Color = Color("#3A3F4A")

## Высота от мостовой до низа клетки опоры, px.
var height: float = 320.0
## Башня лифта у конца линии: гондола ходит внутри неё вверх и вниз, стойки шире кабинки,
## а внизу — проём, где в гондолу садятся.
var shaft: bool = false
## Полуширина башни лифта и высота проёма, px (кабинка — Cableway.CAB_W на CAB_H).
const SHAFT_HALF: float = 11.0
const SHAFT_GATE: float = 44.0


func _ready() -> void:
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _draw() -> void:
	if shaft:
		_draw_shaft()
		return
	# Две стойки сходятся кверху, между ними — раскосы; у земли — башмак.
	var half_low: float = 5.0
	var half_top: float = 2.0
	draw_rect(Rect2(-7.0, -3.0, 14.0, 3.0), C_STEEL_D)
	var step: float = 12.0
	var y: float = 0.0
	var flip: bool = false
	while y < height:
		var y1: float = minf(height, y + step)
		var k0: float = y / height
		var k1: float = y1 / height
		var h0: float = roundf(lerpf(half_low, half_top, k0))
		var h1: float = roundf(lerpf(half_low, half_top, k1))
		draw_line(Vector2(-h0, -y), Vector2(-h1, -y1), C_STEEL, 1.0)
		draw_line(Vector2(h0, -y), Vector2(h1, -y1), C_STEEL_D, 1.0)
		if flip:
			draw_line(Vector2(-h0, -y), Vector2(h1, -y1), C_STEEL_HI, 1.0)
		else:
			draw_line(Vector2(h0, -y), Vector2(-h1, -y1), C_STEEL_HI, 1.0)
		draw_line(Vector2(-h1, -y1), Vector2(h1, -y1), C_STEEL, 1.0)
		flip = not flip
		y = y1


## Башня лифта: две прямые стойки, над проёмом — перемычки и раскосы до самой опоры.
func _draw_shaft() -> void:
	for side in [-1.0, 1.0]:
		draw_rect(Rect2(side * SHAFT_HALF - 2.0, -3.0, 4.0, 3.0), C_STEEL_D)
		draw_line(Vector2(side * SHAFT_HALF, 0.0), Vector2(side * SHAFT_HALF, -height),
				C_STEEL if side < 0.0 else C_STEEL_D, 1.0)
	var step: float = 16.0
	var y: float = minf(SHAFT_GATE, height)
	var flip: bool = false
	while y < height:
		var y1: float = minf(height, y + step)
		draw_line(Vector2(-SHAFT_HALF, -y), Vector2(SHAFT_HALF, -y), C_STEEL, 1.0)
		if flip:
			draw_line(Vector2(-SHAFT_HALF, -y), Vector2(SHAFT_HALF, -y1), C_STEEL_HI, 1.0)
		else:
			draw_line(Vector2(SHAFT_HALF, -y), Vector2(-SHAFT_HALF, -y1), C_STEEL_HI, 1.0)
		flip = not flip
		y = y1
	draw_line(Vector2(-SHAFT_HALF, -height), Vector2(SHAFT_HALF, -height), C_STEEL, 1.0)

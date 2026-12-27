//! Мебель домика (`HouseInterior._item`). То, что на ней шевелится, — в [`live`](super::live).

use super::{c, GLOW, OUT, SIDE, WOOD, WOOD_D, WOOD_DD};
use crate::{
    catalog::Rgba,
    math::Vec2,
    pixels::{Grid, Sheet},
    room::{Fixture, Room, Shop, Thing},
};
use core::f64::consts::PI;

/// Левый нижний угол клеток вещи.
pub(super) fn corner(thing: &Thing) -> (i32, i32) {
    (thing.column * SIDE, Room::slab(thing.floor) * SIDE)
}

pub(super) fn paint(sheet: &mut Sheet, thing: &Thing, room: &Room, roof: Rgba) {
    use Fixture::*;
    let at = corner(thing);
    let (x, y) = at;
    let spot = |right: f64, down: f64| Vec2::new(f64::from(x) + right, f64::from(y) + down);
    match thing.kind {
        Bed => {
            sheet.bars(
                at,
                &[
                    (1, -12, 30, 12, OUT),
                    (3, -10, 26, 8, roof),
                    (3, -10, 26, 2, roof.lightened(0.3)),
                    (4, -15, 10, 5, OUT),
                    (5, -14, 8, 3, c(0xFFFCF6)),
                ],
            );
        }
        Bowl => {
            sheet.bars(
                at,
                &[
                    (2, -6, 12, 6, OUT),
                    (3, -5, 10, 4, c(0x5CA8E8)),
                    (5, -8, 6, 3, c(0xF09A4A)),
                ],
            );
        }
        Secret => {
            sheet.bars(
                at,
                &[
                    (1, -10, 14, 10, OUT),
                    (2, -9, 12, 8, c(0xFFAEC9)),
                    (2, -9, 12, 2, c(0xFFD0E4)),
                ],
            );
        }
        Shelf => {
            sheet.bars(
                at,
                &[
                    (1, -40, 14, 40, OUT),
                    (2, -39, 12, 38, WOOD_D),
                    (3, -37, 2, 9, c(0xD84A5A)),
                    (6, -37, 2, 9, c(0x4A90E8)),
                    (9, -37, 2, 9, c(0xFFD84A)),
                    (12, -37, 2, 9, c(0x5CB88A)),
                    (2, -28, 12, 2, WOOD_DD),
                    (3, -25, 2, 9, c(0xFFD84A)),
                    (6, -25, 2, 9, c(0x5CB88A)),
                    (9, -25, 2, 9, c(0xB07AE0)),
                    (12, -25, 2, 9, c(0xD84A5A)),
                    (2, -16, 12, 2, WOOD_DD),
                    (3, -13, 2, 9, c(0xB07AE0)),
                    (6, -13, 2, 9, c(0xD84A5A)),
                    (9, -13, 2, 9, c(0x4A90E8)),
                    (12, -13, 2, 9, c(0xFFD84A)),
                    (2, -4, 12, 2, WOOD_DD),
                ],
            );
        }
        Chair => {
            sheet.bars(
                at,
                &[
                    (2, -24, 4, 20, OUT),
                    (3, -23, 2, 18, WOOD),
                    (2, -12, 13, 4, OUT),
                    (3, -11, 11, 2, c(0xD84A5A)),
                ],
            );
            sheet.arc(spot(8., -12.), 9., (PI * 0.2, PI * 0.8), 8, WOOD_DD, 2);
        }
        Anvil => {
            sheet.bars(
                at,
                &[
                    (0, -13, 16, 6, OUT),
                    (1, -12, 14, 4, c(0x7A8794)),
                    (4, -8, 8, 8, OUT),
                    (5, -8, 6, 7, c(0x5E6B78)),
                ],
            );
        }
        Forge => {
            sheet.bars(
                at,
                &[
                    (2, -22, 28, 22, OUT),
                    (4, -20, 24, 20, c(0x8E4A3A)),
                    (9, -12, 14, 9, c(0x3A2020)),
                    (12, -40, 8, 18, OUT),
                    (13, -40, 6, 18, c(0x6A3428)),
                ],
            );
        }
        Chest => {
            sheet.bars(
                at,
                &[
                    (0, -13, 16, 13, OUT),
                    (1, -12, 14, 11, WOOD),
                    (1, -8, 14, 1, WOOD_DD),
                    (7, -9, 2, 3, c(0xE3B341)),
                ],
            );
        }
        Easel => {
            // Рисунок ребёнка: розовый домик с треугольной крышей и кустом.
            sheet.line(spot(3., 0.), spot(8., -30.), WOOD_D, 2);
            sheet.line(spot(13., 0.), spot(8., -30.), WOOD_D, 2);
            sheet.bars(at, &[(-1, -30, 18, 16, OUT), (0, -29, 16, 14, c(0xFFFCF6))]);
            sheet.polygon(
                &[spot(3., -22.), spot(8., -27.), spot(13., -22.)],
                c(0xFBC4DE),
            );
            sheet.bars(
                at,
                &[
                    (4, -22, 8, 6, c(0xE6CCDA)),
                    (5, -21, 2, 2, GLOW),
                    (9, -20, 2, 4, c(0xF7B8D6)),
                    (1, -19, 3, 3, c(0xB5E61D)),
                ],
            );
        }
        Pots => {
            sheet.bars(
                at,
                &[
                    (2, -9, 11, 9, OUT),
                    (3, -8, 9, 8, c(0xB8705A)),
                    (7, -15, 1, 6, c(0x3E8E3A)),
                    (17, -9, 11, 9, OUT),
                    (18, -8, 9, 8, c(0xB8705A)),
                    (22, -15, 1, 6, c(0x3E8E3A)),
                ],
            );
        }
        Console => {
            sheet.bars(
                at,
                &[
                    (1, -16, 30, 16, OUT),
                    (2, -15, 28, 14, c(0x22B14C)),
                    (6, -30, 20, 13, OUT),
                    (7, -29, 18, 11, c(0x103A20)),
                ],
            );
        }
        Chart => {
            sheet.bars(
                at,
                &[(1, -46, 30, 20, WOOD_D), (3, -44, 26, 16, c(0xF2E6CC))],
            );
            sheet.line(spot(6., -32.), spot(14., -40.), c(0xD84A5A), 1);
            sheet.line(spot(14., -40.), spot(24., -34.), c(0xD84A5A), 1);
            sheet.bars(
                at,
                &[(23, -36, 3, 3, c(0xD84A5A)), (8, -42, 3, 3, c(0x5CB88A))],
            );
        }
        Backpack => {
            sheet.bars(
                at,
                &[
                    (2, -14, 12, 14, OUT),
                    (3, -13, 10, 12, WOOD_D),
                    (3, -13, 10, 4, WOOD),
                ],
            );
        }
        Telescope => {
            sheet.line(spot(8., 0.), spot(3., -14.), c(0x5E6B78), 2);
            sheet.line(spot(8., 0.), spot(13., -14.), c(0x5E6B78), 2);
            sheet.line(spot(2., -14.), spot(18., -28.), OUT, 6);
            sheet.line(spot(2., -14.), spot(18., -28.), c(0xE3DDCD), 4);
        }
        Globe => {
            sheet.bars(at, &[(6, -6, 4, 6, WOOD_D)]);
            sheet.circle(spot(8., -14.), 7., OUT);
            sheet.circle(spot(8., -14.), 6., c(0x4A90E8));
            sheet.bars(
                at,
                &[(5, -17, 4, 3, c(0x5CB88A)), (9, -13, 3, 3, c(0x5CB88A))],
            );
        }
        Stove => {
            // Чугунная печка с трубой в потолок.
            sheet.bars(
                at,
                &[
                    (1, -18, 14, 18, OUT),
                    (2, -17, 12, 16, c(0x4E4A56)),
                    (2, -17, 12, 2, c(0x6A6676)),
                    (4, -11, 8, 6, c(0x2A1E24)),
                    (6, -64, 4, 46, OUT),
                    (7, -64, 2, 46, c(0x5E5A66)),
                    (2, -1, 2, 1, OUT),
                    (12, -1, 2, 1, OUT),
                ],
            );
        }
        Picks => {
            // Стойка на стене: две кирки крест-накрест и два самородка.
            sheet.bars(at, &[(1, -24, 14, 3, WOOD_DD)]);
            sheet.line(spot(3., -24.), spot(12., -40.), WOOD_D, 2);
            sheet.line(spot(13., -24.), spot(4., -40.), WOOD_D, 2);
            sheet.line(spot(8., -43.), spot(15., -38.), c(0x9CA6B4), 2);
            sheet.line(spot(8., -43.), spot(1., -38.), c(0xC8885A), 2);
            nugget(sheet, (x + 4, y - 18), c(0xE2CDB2));
            nugget(sheet, (x + 10, y - 18), c(0xFFA862));
        }
        Fan => {
            sheet.circle(spot(8., -40.), 8., OUT);
            sheet.circle(spot(8., -40.), 7., c(0x9CA6B4));
            sheet.circle(spot(8., -40.), 5., c(0x3E3A44));
            sheet.bars(at, &[(7, -33, 2, 6, OUT)]);
        }
        LavaLamp => {
            sheet.bars(
                at,
                &[
                    (2, -6, 12, 6, OUT),
                    (3, -5, 10, 4, WOOD),
                    (4, -24, 8, 18, OUT),
                    (5, -23, 6, 16, c(0x5A1E28)),
                    (5, -26, 6, 2, c(0xC8A040)),
                ],
            );
        }
        Glowcaps => {
            sheet.bars(
                at,
                &[
                    (2, -6, 12, 6, OUT),
                    (3, -5, 10, 4, c(0xB8705A)),
                    (4, -11, 1, 6, c(0xF4EBCF)),
                    (9, -15, 1, 10, c(0xF4EBCF)),
                    (12, -9, 1, 4, c(0xF4EBCF)),
                ],
            );
        }
        Clock => {
            sheet.circle(spot(8., -44.), 7., OUT);
            sheet.circle(spot(8., -44.), 6., c(0xFFF8EA));
            sheet.bars(
                at,
                &[
                    (13, -44, 1, 1, OUT),
                    (8, -40, 1, 1, OUT),
                    (4, -44, 1, 1, OUT),
                    (8, -49, 1, 1, OUT),
                ],
            );
        }
        Oven => {
            // Кирпичный купол, топка с огнём, на полке пирог.
            sheet.bars(
                at,
                &[
                    (-1, -27, 34, 27, OUT),
                    (0, -26, 32, 26, c(0xC0603A)),
                    (0, -22, 32, 1, c(0xC0603A).darkened(0.25)),
                    (0, -16, 32, 1, c(0xC0603A).darkened(0.25)),
                    (0, -10, 32, 1, c(0xC0603A).darkened(0.25)),
                    (0, -4, 32, 1, c(0xC0603A).darkened(0.25)),
                    (9, -14, 14, 10, OUT),
                    (10, -13, 12, 9, c(0x3A1E14)),
                    (12, -8, 8, 4, c(0xFF8A2A)),
                    (14, -10, 4, 3, c(0xFFE27A)),
                    (4, -31, 24, 4, c(0xE0A458)),
                    (8, -32, 3, 1, c(0xD81E50)),
                    (16, -32, 3, 1, c(0xD81E50)),
                ],
            );
        }
        Counter(Shop::Fish) => {
            seller(sheet, at, Shop::Fish);
            counter(sheet, at, c(0x4A8EC8));
            sheet.bars(
                at,
                &[(4, -18, 24, 3, c(0xDDF2FF)), (4, -18, 24, 1, c(0xFFFFFF))],
            );
            small_fish(sheet, (x + 5, y - 21), c(0xF09A4A), true);
            small_fish(sheet, (x + 13, y - 22), c(0x8EA8C0), true);
            small_fish(sheet, (x + 21, y - 21), c(0x5CA8E8), true);
        }
        Aquarium => {
            sheet.bars(
                at,
                &[
                    (3, -10, 26, 10, OUT),
                    (4, -9, 24, 8, WOOD_D),
                    (1, -32, 30, 22, OUT),
                    (2, -31, 28, 20, c(0x3E8ED8)),
                    (2, -31, 28, 2, c(0x8EC8F4)),
                    (2, -14, 28, 3, c(0xE8D49A)),
                    (6, -23, 1, 9, c(0x3E9E6A)),
                    (8, -20, 1, 6, c(0x5CB88A)),
                    (24, -21, 1, 7, c(0x3E9E6A)),
                ],
            );
        }
        Barrel => {
            sheet.bars(
                at,
                &[
                    (2, -16, 12, 16, OUT),
                    (3, -15, 10, 14, WOOD_D),
                    (5, -15, 6, 14, WOOD),
                    (3, -12, 10, 1, c(0x5E6B78)),
                    (3, -5, 10, 1, c(0x5E6B78)),
                    (7, -19, 2, 3, c(0x8EA8C0)),
                    (5, -21, 6, 2, c(0x8EA8C0)),
                ],
            );
        }
        Counter(Shop::Green) => {
            seller(sheet, at, Shop::Green);
            counter(sheet, at, c(0x3E9E6A));
            sheet.bars(
                at,
                &[
                    (4, -19, 4, 4, c(0xD8383E)),
                    (4, -19, 1, 1, c(0xFFC8C0)),
                    (9, -19, 4, 4, c(0xD8383E)),
                    (9, -19, 1, 1, c(0xFFC8C0)),
                    (6, -23, 4, 4, c(0xD8383E)),
                    (6, -23, 1, 1, c(0xFFC8C0)),
                    (16, -18, 3, 3, c(0xC8283A)),
                    (19, -17, 3, 3, c(0xC8283A)),
                    (18, -20, 1, 2, c(0x4E9E3A)),
                    (24, -20, 5, 5, c(0x7A5A3A)),
                    (25, -18, 1, 1, OUT),
                    (27, -18, 1, 1, OUT),
                ],
            );
        }
        Crates => {
            sheet.bars(
                at,
                &[
                    (1, -9, 14, 9, OUT),
                    (2, -8, 12, 7, WOOD),
                    (2, -5, 12, 1, WOOD_DD),
                    (2, -17, 12, 8, OUT),
                    (3, -16, 10, 6, WOOD),
                    (3, -13, 10, 1, WOOD_DD),
                    (4, -19, 2, 3, c(0xF08A2A)),
                    (7, -19, 2, 3, c(0xF08A2A)),
                    (4, -21, 2, 2, c(0x4E9E3A)),
                    (7, -21, 2, 2, c(0x4E9E3A)),
                    (10, -20, 3, 4, c(0x8ED06A)),
                ],
            );
        }
        Teller => {
            // Окошко кассира: решётка, за ней он сам.
            counter(sheet, at, c(0xE0A030));
            sheet.bars(
                at,
                &[
                    (11, -27, 10, 12, c(0x9AA4B0)),
                    (11, -30, 3, 3, c(0x9AA4B0)),
                    (18, -30, 3, 3, c(0x9AA4B0)),
                    (13, -24, 1, 2, OUT),
                    (18, -24, 1, 2, OUT),
                    (15, -21, 2, 1, c(0xFFAEC9)),
                    (6, -42, 1, 20, c(0xC8A040)),
                    (11, -42, 1, 20, c(0xC8A040)),
                    (16, -42, 1, 20, c(0xC8A040)),
                    (21, -42, 1, 20, c(0xC8A040)),
                    (26, -42, 1, 20, c(0xC8A040)),
                    (2, -44, 2, 29, WOOD_DD),
                    (28, -44, 2, 29, WOOD_DD),
                    (1, -47, 30, 5, OUT),
                    (2, -46, 28, 3, c(0xC8A040)),
                ],
            );
            sheet.circle(spot(16., -44.5), 4., OUT);
            sheet.circle(spot(16., -44.5), 3., c(0xF2C84A));
        }
        Safe => {
            sheet.bars(
                at,
                &[
                    (1, -21, 14, 20, OUT),
                    (2, -20, 12, 18, c(0x5E6B78)),
                    (3, -19, 10, 16, c(0x7A8794)),
                ],
            );
            sheet.circle(spot(7., -11.), 3.5, OUT);
            sheet.circle(spot(7., -11.), 2.5, c(0xC8D0DC));
            sheet.bars(
                at,
                &[
                    (11, -13, 2, 5, c(0xE3B341)),
                    (2, -1, 3, 1, OUT),
                    (11, -1, 3, 1, OUT),
                ],
            );
        }
        Coins => {
            sheet.bars(
                at,
                &[
                    (1, -9, 14, 2, WOOD_DD),
                    (3, -7, 2, 7, WOOD_D),
                    (11, -7, 2, 7, WOOD_D),
                    (3, -15, 3, 6, c(0xF2C84A)),
                    (3, -10, 3, 1, c(0xB88A20)),
                    (3, -12, 3, 1, c(0xB88A20)),
                    (3, -14, 3, 1, c(0xB88A20)),
                    (7, -19, 3, 10, c(0xF2C84A)),
                    (7, -10, 3, 1, c(0xB88A20)),
                    (7, -12, 3, 1, c(0xB88A20)),
                    (7, -14, 3, 1, c(0xB88A20)),
                    (7, -16, 3, 1, c(0xB88A20)),
                    (7, -18, 3, 1, c(0xB88A20)),
                    (11, -13, 3, 4, c(0xF2C84A)),
                    (11, -10, 3, 1, c(0xB88A20)),
                    (11, -12, 3, 1, c(0xB88A20)),
                ],
            );
        }
        Counter(Shop::Toys) => {
            seller(sheet, at, Shop::Toys);
            counter(sheet, at, c(0x9A6AC8));
            sheet.circle(spot(18., -18.), 3., c(0xE8483A));
            sheet.bars(
                at,
                &[
                    (15, -19, 6, 1, c(0xFFFFFF)),
                    (23, -17, 7, 2, c(0x4A90E8)),
                    (24, -19, 5, 2, c(0xFFD84A)),
                    (25, -21, 3, 2, c(0x5CB88A)),
                    (26, -22, 1, 1, c(0xED1C24)),
                ],
            );
        }
        ToyShelf => {
            sheet.bars(
                at,
                &[
                    (1, -40, 14, 40, OUT),
                    (2, -39, 12, 38, WOOD_D),
                    (2, -28, 12, 2, WOOD_DD),
                    (2, -16, 12, 2, WOOD_DD),
                    (2, -4, 12, 2, WOOD_DD),
                    (6, -37, 3, 2, c(0xE8483A)),
                    (6, -35, 3, 7, c(0xE9E2D0)),
                    (5, -30, 1, 2, c(0xE8483A)),
                    (9, -30, 1, 2, c(0xE8483A)),
                    (5, -25, 2, 2, WOOD),
                    (9, -25, 2, 2, WOOD),
                    (5, -23, 6, 7, WOOD),
                    (6, -21, 1, 1, OUT),
                    (9, -21, 1, 1, OUT),
                    (5, -12, 4, 4, c(0xED1C24)),
                    (3, -8, 4, 4, c(0x4A90E8)),
                    (8, -8, 4, 4, c(0xFFD84A)),
                ],
            );
        }
        Counter(Shop::Pie) => {
            seller(sheet, at, Shop::Pie);
            counter(sheet, at, c(0xD8483E));
            sheet.bars(
                at,
                &[
                    (6, -19, 9, 4, c(0xE0A458)),
                    (7, -21, 7, 2, c(0xF2C888)),
                    (8, -22, 2, 1, c(0xD81E50)),
                    (11, -22, 2, 1, c(0xD81E50)),
                    (17, -19, 9, 4, c(0xE0A458)),
                    (18, -21, 7, 2, c(0xF2C888)),
                    (19, -22, 2, 1, c(0xD81E50)),
                    (22, -22, 2, 1, c(0xD81E50)),
                    (3, -28, 27, 1, c(0xC8D0DC)),
                    (3, -28, 1, 13, c(0xC8D0DC)),
                    (29, -28, 1, 13, c(0xC8D0DC)),
                    (6, -26, 4, 1, c(0xFFFFFF)),
                ],
            );
        }
        Counter(Shop::Snow) => {
            seller(sheet, at, Shop::Snow);
            counter(sheet, at, c(0x6FA8DC));
            sheet.bars(
                at,
                &[
                    (8, -26, 1, 4, OUT),
                    (6, -27, 5, 1, OUT),
                    (3, -23, 11, 8, OUT),
                    (4, -22, 9, 6, c(0xD8483E)),
                    (5, -21, 3, 2, c(0xBFE3F8)),
                    (9, -21, 3, 2, c(0xBFE3F8)),
                    (4, -17, 9, 1, c(0xA8302A)),
                    (15, -20, 6, 5, OUT),
                    (16, -19, 4, 3, c(0x8E9AA8)),
                    (17, -18, 2, 1, c(0x3A4250)),
                    (16, -19, 2, 1, c(0xC8D0DC)),
                ],
            );
        }
        Counter(Shop::Home) => {
            seller(sheet, at, Shop::Home);
            counter(sheet, at, c(0x4FA890));
            sheet.circle(spot(7., -19.), 4.5, OUT);
            sheet.circle(spot(7., -19.), 3.5, c(0xE8762C));
            sheet.bars(
                at,
                &[
                    (4, -19, 6, 1, c(0x8A3E14)),
                    (7, -22, 1, 6, c(0x8A3E14)),
                    (13, -19, 8, 4, OUT),
                    (14, -18, 4, 2, c(0x4A5A8C)),
                    (18, -18, 2, 2, c(0xFFE27A)),
                ],
            );
        }
        Flour => {
            sheet.bars(
                at,
                &[
                    (1, -11, 14, 11, OUT),
                    (2, -10, 12, 9, c(0xF2E6CC)),
                    (7, -8, 2, 5, c(0xE0A030)),
                    (6, -7, 4, 1, c(0xE0A030)),
                    (3, -19, 11, 8, OUT),
                    (4, -18, 9, 6, c(0xFFF8EA)),
                    (12, -17, 2, 4, c(0xC8B48A)),
                ],
            );
        }
        Desk => {
            sheet.bars(
                at,
                &[
                    (1, -14, 30, 14, OUT),
                    (2, -13, 28, 12, WOOD_D),
                    (2, -13, 28, 2, WOOD),
                    (11, -9, 10, 9, c(0x3A2A30)),
                    (5, -7, 2, 1, c(0xE3B341)),
                    (25, -7, 2, 1, c(0xE3B341)),
                    (4, -16, 9, 2, c(0xFFFCF6)),
                    (19, -20, 2, 4, WOOD_DD),
                    (17, -16, 6, 2, c(0xC8283A)),
                    (28, -23, 1, 9, OUT),
                    (23, -23, 5, 3, c(0x4A8EC8)),
                ],
            );
        }
        Board => {
            // Доска объявлений: пробка в раме, листки на кнопках.
            sheet.bars(
                at,
                &[
                    (1, -50, 30, 26, OUT),
                    (2, -49, 28, 24, WOOD_DD),
                    (4, -47, 24, 20, c(0xD8A868)),
                    (5, -46, 8, 8, c(0xFFFCF6)),
                    (6, -43, 6, 1, c(0xFFFCF6).darkened(0.3)),
                    (9, -46, 1, 1, c(0xD81E50)),
                    (15, -45, 7, 6, c(0xFFE27A)),
                    (16, -42, 5, 1, c(0xFFE27A).darkened(0.3)),
                    (18, -45, 1, 1, c(0xD81E50)),
                    (8, -36, 9, 7, c(0xFFAEC9)),
                    (9, -33, 7, 1, c(0xFFAEC9).darkened(0.3)),
                    (12, -36, 1, 1, c(0xD81E50)),
                    (19, -37, 7, 8, c(0x9ED8F0)),
                    (20, -34, 5, 1, c(0x9ED8F0).darkened(0.3)),
                    (22, -37, 1, 1, c(0xD81E50)),
                ],
            );
        }
        Flagpole => {
            sheet.bars(
                at,
                &[
                    (1, -4, 8, 4, OUT),
                    (2, -3, 6, 2, c(0x7A8794)),
                    (4, -50, 2, 46, c(0xC8A040)),
                    (4, -50, 1, 46, c(0xF2C84A)),
                    (3, -53, 4, 3, c(0xF2C84A)),
                ],
            );
        }
        Gears => {
            // Циферблат с изнанки и станина. Шестерёнки и маятник живые.
            sheet.circle(spot(15., -36.), 14., OUT);
            sheet.circle(spot(15., -36.), 13., c(0xFFF2C8));
            sheet.bars(
                at,
                &[
                    (26, -36, 1, 1, c(0xB88A20)),
                    (25, -31, 1, 1, c(0xB88A20)),
                    (21, -26, 1, 1, c(0xB88A20)),
                    (15, -25, 1, 1, c(0xB88A20)),
                    (10, -26, 1, 1, c(0xB88A20)),
                    (5, -31, 1, 1, c(0xB88A20)),
                    (4, -36, 1, 1, c(0xB88A20)),
                    (5, -42, 1, 1, c(0xB88A20)),
                    (10, -46, 1, 1, c(0xB88A20)),
                    (15, -47, 1, 1, c(0xB88A20)),
                    (21, -46, 1, 1, c(0xB88A20)),
                    (25, -42, 1, 1, c(0xB88A20)),
                    (1, -5, 46, 5, OUT),
                    (2, -4, 44, 3, WOOD_D),
                    (38, -33, 3, 3, OUT),
                ],
            );
        }
        Picture => {
            // Рама шире клетки на две точки с каждой стороны: у стены она сдвигается в комнату.
            let (from, to) = room.spans[thing.floor as usize];
            let aside = if thing.column == from {
                1
            } else if thing.column + 1 == to {
                -5
            } else {
                -2
            };
            sheet.bars(
                (x + aside, y),
                &[
                    (-1, -53, 22, 18, OUT),
                    (0, -52, 20, 16, c(0xC8A040)),
                    (2, -50, 16, 12, c(0x9ED8F0)),
                    (3, -49, 14, 1, c(0xED1C24)),
                    (3, -48, 14, 1, c(0xFFD84A)),
                    (3, -47, 14, 1, c(0x5CB88A)),
                    (6, -42, 8, 3, c(0x8E9AA8)),
                    (9, -45, 2, 3, c(0xFFFFFF)),
                ],
            );
        }
        // Клубок катается, его рисуют каждый кадр. Кресла и приборы стоят в кабине котолёта.
        Yarn | Seat | Map | Gauge | Button => {}
    }
}

/// Кто стоит за прилавком: шерсть, фартук, глаза и что на голове.
struct Seller {
    fur: Rgba,
    apron: Rgba,
    eyes: Rgba,
    hat: Hat,
}

enum Hat {
    None,
    Baker,
    Ushanka,
}

/// Голова продавца с рамкой — квадрат, верх головы над полом.
const HEAD: i32 = 10;
const TOP: i32 = 31;

fn behind(shop: Shop) -> Seller {
    let seller = |fur, apron| Seller {
        fur: c(fur),
        apron: c(apron),
        eyes: OUT,
        hat: Hat::None,
    };
    match shop {
        Shop::Fish => seller(0xE8A15A, 0x4A8EC8),
        Shop::Green => seller(0xF2E6CC, 0x3E9E6A),
        // У чёрного кота глаза жёлтые: тёмных на такой шерсти не видно.
        Shop::Toys => Seller {
            eyes: c(0xF2C84A),
            ..seller(0x3A3238, 0x9A6AC8)
        },
        Shop::Pie => Seller {
            hat: Hat::Baker,
            ..seller(0xD8B890, 0xFFF8EA)
        },
        Shop::Snow => Seller {
            hat: Hat::Ushanka,
            ..seller(0xB8B4BE, 0x7A5038)
        },
        Shop::Home => seller(0xE2C08A, 0x4FA890),
    }
}

/// Где голова продавца: он стоит у правого края прилавка.
fn head((x, y): (i32, i32)) -> (i32, i32) {
    (x + 2 * SIDE - HEAD, y - TOP)
}

/// Продавец. Прилавок и товар рисуют после него, они закрывают его снизу.
fn seller(sheet: &mut Sheet, at: (i32, i32), shop: Shop) {
    let Seller {
        fur,
        apron,
        eyes,
        hat,
    } = behind(shop);
    let head = head(at);
    let body = [
        (-1, 9, 12, 9, OUT),
        (0, 10, 10, 8, apron),
        (0, 0, 10, 10, OUT),
        (1, 1, 8, 8, fur),
    ];
    sheet.bars(head, &body);
    match hat {
        Hat::None => sheet.bars(
            head,
            &[
                (1, -3, 3, 4, OUT),
                (2, -2, 1, 3, fur),
                (6, -3, 3, 4, OUT),
                (7, -2, 1, 3, fur),
            ],
        ),
        Hat::Baker => sheet.bars(
            head,
            &[
                (0, -6, 10, 7, OUT),
                (1, -5, 8, 5, c(0xFFFCF6)),
                (1, -1, 8, 1, c(0xE0D6C4)),
            ],
        ),
        Hat::Ushanka => {
            const TRIM: Rgba = c(0xEFE4CF);
            let hat = [
                (0, -5, 10, 7, OUT),
                (1, -4, 8, 3, c(0x6B4A34)),
                (1, -1, 8, 2, TRIM),
                (1, 1, 1, 4, TRIM),
                (8, 1, 1, 4, TRIM),
            ];
            sheet.bars(head, &hat);
        }
    }
    let face = [
        (3, 4, 1, 2, eyes),
        (6, 4, 1, 2, eyes),
        (4, 7, 2, 1, c(0xFFAEC9)),
    ];
    sheet.bars(head, &face);
}

/// Продавец моргнул: верх глаз цвета шерсти.
pub(super) fn blink(grid: &mut impl Grid, at: (i32, i32), shop: Shop) {
    let fur = behind(shop).fur;
    grid.bars(head(at), &[(3, 4, 1, 1, fur), (6, 4, 1, 1, fur)]);
}

/// Дощатый прилавок в две клетки, сверху скатерть в полоску.
fn counter(sheet: &mut Sheet, at: (i32, i32), cloth: Rgba) {
    let boards = [
        (1, -15, 30, 15, OUT),
        (2, -14, 28, 13, WOOD),
        (8, -10, 1, 9, WOOD_D),
        (15, -10, 1, 9, WOOD_D),
        (22, -10, 1, 9, WOOD_D),
        (2, -14, 28, 3, cloth),
        (2, -11, 28, 1, cloth.darkened(0.25)),
    ];
    sheet.bars(at, &boards);
    for x in (4..27).step_by(6) {
        sheet.bars(at, &[(x, -14, 3, 3, c(0xFFF8EA))]);
    }
}

/// Рыбка в шесть точек, `at` — левый верхний угол тела. `is_left` — смотрит влево, хвост справа.
pub(super) fn small_fish(grid: &mut impl Grid, at: (i32, i32), color: Rgba, is_left: bool) {
    let (tail, eye) = if is_left { (6, 1) } else { (-2, 4) };
    let fish = [
        (0, 0, 6, 3, color),
        (1, -1, 3, 1, color.darkened(0.15)),
        (tail, -1, 2, 5, color.darkened(0.2)),
        (eye, 1, 1, 1, OUT),
    ];
    grid.bars(at, &fish);
}

/// Самородок на полочке у кирок.
fn nugget(sheet: &mut Sheet, at: (i32, i32), color: Rgba) {
    let nugget = [
        (-2, -2, 5, 4, OUT),
        (-1, -1, 3, 2, color),
        (-1, -1, 1, 1, color.lightened(0.5)),
    ];
    sheet.bars(at, &nugget);
}

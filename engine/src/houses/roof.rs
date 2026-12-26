//! Крыши: полоса ската со свесами, черепица, дёрн, плоская с зубцами, карниз и купол.

use super::{
    c, cornice,
    ledges::{dome, height},
    look::{dice, Fabric, Roofing, Season},
    overhang, roof_line, Painter, OUT, SNOW, SNOW_SHADE, STONE,
};
use crate::{
    catalog::Rgba,
    math::{round, sin, Vec2},
    pixels::{edge, Grid},
    terrain::Biome,
    worldgen::house::{Block, Chimney, Kind, Roof},
};
use alloc::vec::Vec;
use core::f64::consts::PI;

/// Та же ломаная, опущенная на `by`.
pub(super) fn lowered(line: &[Vec2], by: f64) -> Vec<Vec2> {
    line.iter().map(|point| point.offset(0., by)).collect()
}

/// `roundf` из GDScript.
pub(super) fn whole(x: f64) -> f64 {
    round(x).into()
}

impl Painter<'_> {
    /// Высокая труба на скате с шапкой цвета крыши.
    pub(super) fn chimney(&mut self, chimney: &Chimney) {
        let Chimney { x, top, base, .. } = *chimney;
        let right = x + chimney.width;
        // У сруба труба каменная, у кузнеца кирпичная, от горна.
        let (color, fabric) = match &self.look.cabin {
            None => (self.look.wall, Fabric::Brick),
            Some(_) if self.house.kind == Kind::Smith => (c(0xA2604C), Fabric::Brick),
            Some(_) => (STONE, Fabric::Stone),
        };
        let body = [
            (x, top),
            (right, top - 1.),
            (right + 1., base),
            (x + 1., base),
        ];
        self.shape(&body.map(|(x, y)| Vec2::new(x, y)), color, Some(fabric));
        let cap = [
            (x - 3., top - 5.),
            (right + 3., top - 6.),
            (right + 3., top + 1.),
            (x - 3., top + 1.),
        ];
        let shingles = self.look.shingles();
        self.shape(
            &cap.map(|(x, y)| Vec2::new(x, y)),
            self.look.roof,
            Some(shingles),
        );
        if self.look.is_snowy() {
            self.bar(x - 3., top - 8., chimney.width + 6., 3., SNOW);
        }
    }

    pub(super) fn roof(&mut self, block: &Block) {
        let wall = block.area();
        let [start, end, top] = [wall.x, wall.right(), wall.y].map(f64::from);
        match block.roof {
            Roof::Flat => self.flat_roof(block),
            Roof::Ledge => {
                let out = cornice(self.house);
                self.slab(start - out, end + out, top - 3., top + 6.);
            }
            Roof::None | Roof::Dome | Roof::Observatory => (),
            _ => self.slope(block),
        }
    }

    /// Плита цвета крыши.
    fn slab(&mut self, left: f64, right: f64, top: f64, bottom: f64) {
        let corners = [(left, top), (right, top), (right, bottom), (left, bottom)];
        let shingles = self.look.shingles();
        self.shape(
            &corners.map(|(x, y)| Vec2::new(x, y)),
            self.look.roof,
            Some(shingles),
        );
    }

    fn flat_roof(&mut self, block: &Block) {
        let wall = block.area();
        let [start, end, top] = [wall.x, wall.right(), wall.y].map(f64::from);
        let (left, right) = overhang(self.house, block);
        let (from, to) = (start - left * 0.5, end + right * 0.5);
        self.slab(from, to, top - 9., top + 4.);
        if self.look.biome == Biome::Snow && !block.crenel {
            self.bar(from, top - 12., to - from, 3., SNOW);
            self.bar(from, top - 9., to - from, 1., SNOW_SHADE);
        }
        let mut x = from + 2.;
        while block.crenel && x + 9. < to {
            self.slab(x, x + 9., top - 16., top - 9.);
            x += 16.;
        }
    }

    /// Полоса ската: кладка, светлая кромка сверху и снег.
    fn slope(&mut self, block: &Block) {
        let line = roof_line(self.house, block);
        let (thick, roof) = (self.look.thickness(), self.look.roof);
        let mut band = lowered(&line, -thick * 0.4);
        band.extend(lowered(&line, thick * 0.6).into_iter().rev());
        let roofing = self.look.cabin.as_ref().map(|cabin| cabin.roofing);
        // Доски и черепица сруба — гладкая заливка со штрихами, как на рисунке детей.
        let is_smooth = matches!(roofing, Some(Roofing::Boards | Roofing::Scales));
        let shingles = self.look.shingles();
        self.shape(&band, roof, (!is_smooth).then_some(shingles));
        if let Some(roofing) = roofing {
            self.courses(&line, thick, roofing);
        }
        let top = lowered(&line, -thick * 0.4 + 1.);
        self.polyline(&top, roof.lightened(0.25));
        match (self.look.season(), self.look.biome) {
            (Some(Season::Summer), _) => (),
            (Some(season), _) => {
                self.deep_snow(&line, thick, season == Season::Winter);
            }
            (None, Biome::Snow) => self.snow_cap(&line, thick),
            (None, Biome::Mushroom) => self.mushroom_spots(&line, thick),
            _ => (),
        }
    }

    /// Штрихи поперёк ската от одной глубины до другой: через `step`, первый — на `shift`.
    fn ticks(&mut self, line: &[Vec2], deep: (f64, f64), step: f64, shift: f64, color: Rgba) {
        for pair in line.windows(2) {
            let (from, to) = (pair[0], pair[1]);
            let long = (to.x() - from.x()).abs().max(1.);
            let mut at = shift;
            while at < long {
                let point = from.lerp(to, at / long);
                let (x, y) = (whole(point.x()), whole(point.y() + deep.0));
                self.bar(x, y, 1., (deep.1 - deep.0).max(1.), color);
                at += step;
            }
        }
    }

    /// Кладка крыши сруба: доски, черепица чешуёй, листы с заклёпками или дёрн.
    fn courses(&mut self, line: &[Vec2], thick: f64, roofing: Roofing) {
        let roof = self.look.roof;
        let dark = roof.darkened(0.24);
        match roofing {
            Roofing::Boards => {
                for depth in [-1., 3.] {
                    self.polyline(&lowered(line, depth), dark);
                }
            }
            Roofing::Scales => {
                for depth in [-1., 3.] {
                    self.polyline(&lowered(line, depth), dark);
                }
                let light = roof.lightened(0.16);
                self.ticks(line, (-4., -1.), 6., 1., dark);
                self.ticks(line, (0., 3.), 6., 4., dark);
                self.ticks(line, (4., 7.), 6., 1., dark);
                self.ticks(line, (-3., -2.), 6., 3., light);
                self.ticks(line, (1., 2.), 6., 0., light);
            }
            Roofing::Slate => {
                let rivet = roof.lightened(0.3);
                self.polyline(&lowered(line, 1.), dark);
                self.ticks(line, (-4., 7.), 18., 9., dark);
                self.ticks(line, (-1., 0.), 6., 2., rivet);
                self.ticks(line, (3., 4.), 6., 5., rivet);
            }
            Roofing::Sod => {
                let board = c(0x6A4A34);
                self.polyline(&lowered(line, thick * 0.6 - 2.), board);
                self.polyline(&lowered(line, thick * 0.6 - 1.), board.darkened(0.2));
                if self.look.season() == Some(Season::Summer) {
                    self.tufts(line, thick);
                }
            }
        }
    }

    /// Травинки и редкие цветы по верху дёрна.
    fn tufts(&mut self, line: &[Vec2], thick: f64) {
        let (first, last) = (line[0].x(), line[line.len() - 1].x());
        let mut rng = dice(self.house.seed, 2 + first as i64);
        let mut x = first + 2.;
        while x < last - 2. {
            let y = whole(height(line, x) - thick * 0.4);
            let tall = f64::from(rng.int(1, 3));
            let light = rng.between(0.12, 0.34);
            self.bar(
                whole(x),
                y - tall,
                1.,
                tall,
                self.look.roof.lightened(light),
            );
            if rng.chance(0.14) {
                let flower = [0xFFF8EE, 0xFFD84A, 0xFF8AC0][rng.int(0, 2) as usize];
                self.bar(whole(x) - 1., y - tall - 2., 2., 2., c(flower));
            }
            x += f64::from(rng.int(1, 3));
        }
    }

    /// Крыша-шляпка гриба: пятнышки через неравные промежутки.
    fn mushroom_spots(&mut self, line: &[Vec2], thick: f64) {
        let color = c(0xFFF4EA);
        for (side, pair) in (0..).zip(line.windows(2)) {
            let (from, to) = (pair[0], pair[1]);
            let count = ((from.distance_to(to) / 14.) as i32).max(1);
            for k in 0..count {
                let wave = 0.3 * sin(f64::from(k * 7 + side));
                let share = (f64::from(k) + 0.5 + wave) / f64::from(count);
                let deep = -thick * 0.4 + 4. + f64::from(k * 5 % 7);
                let spot = from.lerp(to, share.clamp(0.05, 0.95)).offset(0., deep);
                let (x, y) = (round(spot.x()), round(spot.y()));
                if (k + side) % 2 == 0 {
                    self.bars((x, y), &[(0, 0, 3, 2, color), (1, -1, 1, 1, color)]);
                } else {
                    self.bars((x, y), &[(0, 0, 2, 2, color)]);
                }
            }
        }
    }

    /// Стеклянный купол Зелёнчика с антеннами или обсерватория звездочёта.
    pub(super) fn dome(&mut self, block: &Block) {
        let (center, radius) = dome(block);
        let roof = self.look.roof;
        let at = |x: f64, y: f64| center.offset(x, y);
        if block.roof == Roof::Observatory {
            let seam = roof.darkened(0.18);
            self.circle(center, radius + 1., edge(roof));
            self.circle(center, radius, roof);
            for side in [-1., 1.] {
                let foot = at(side * radius * 0.4, -6.);
                self.line(foot, at(side * radius * 0.16, -radius * 0.75), seam, 2);
            }
            let (x, y) = (center.x(), center.y());
            self.bar(x - 4., y - radius, 8., radius * 0.6, OUT);
            let (eye, tip) = (at(0., -radius * 0.6), at(radius * 0.5, -radius - 10.));
            self.line(eye, tip, OUT, 6);
            self.line(eye, tip, c(0xE3DDCD), 3);
            return;
        }
        let ball = c(0x7AD85A);
        for side in [-1., 1.] {
            let foot = at(side * radius * 0.35, -radius * 0.9);
            let tip = foot.offset(side * 6., -14.);
            self.line(foot, tip, edge(self.look.wall), 2);
            self.circle(tip, 4., edge(ball));
            self.circle(tip, 3., ball);
        }
        self.circle(center, radius + 1., edge(roof));
        self.circle(center, radius, roof);
        let glare = Rgba::WHITE.alpha(0.7);
        self.arc(center, radius * 0.7, (PI * 1.15, PI * 1.45), 8, glare, 2);
    }
}

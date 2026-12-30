//! Хозяйство на экране: имена работников и чего они ждут, приказы света, образец груза у тележки,
//! облачка над помятыми постройками, зона копилки и всё, что хозяйство говорит игроку
//! (scripts/machines/workplace.gd, scripts/machines/fish_pail.gd, scripts/world/workers.gd).
use super::Scene;
use crate::{text, tr::Lang};
use mur_glitch_core::{
    art::SIZE,
    body::{cell_of, center},
    canvas::{Canvas, Rect},
    catalog::{balance::PAIL_REACH, Item, Rgba},
    machines::{self, Ladder, Plate},
    math::Vec2,
    paws,
    world::{
        work::{words, Duty, Worker},
        GameWorld, Work, STEP,
    },
    worldgen::Cell,
};

/// Низ букв имени над лапками: у того, кто на ногах, и у спящего.
const NAME: f32 = 35.;
const ASLEEP: f32 = 17.;
/// На столько подпись выше имени.
const NOTE: i32 = 11;
/// Выше табличка не поднимется: оторвалась бы от котика.
const HIGHEST: f32 = 66.;
/// Столько раз она обходит чужие.
const TRIES: usize = 6;
/// Работник и покупатель дальше стольких точек от места не уходят, а табличка — от работника.
pub(super) const REACH: f32 = 200.;

const PLATE: Rgba = Rgba::rgb(0.13, 0.10, 0.13);
const INK: Rgba = Rgba::rgb(1., 0.97, 0.86);
const GOLD: Rgba = Rgba::rgb(1., 0.86, 0.4);
const ZONE: Rgba = Rgba::opaque(0xFFD24A);
pub(super) const FITS: Rgba = Rgba::rgb(0.45, 1., 0.6);
pub(super) const DENIED: Rgba = Rgba::rgb(1., 0.4, 0.35);
const SHADE: Rgba = Rgba::opaque(0x2A1E24);

/// Когда видна зона копилки: не всегда, а то мешала бы.
#[derive(Default)]
pub(super) struct Zones {
    /// Копилка под курсором, сколько секунд он на ней и какого она была уровня.
    aimed: Option<(Cell, f64, u8)>,
    /// Зоны, которые горят, и сколько секунд им осталось.
    lit: Vec<(Cell, f64)>,
}

impl Zones {
    /// Курсор задержался, а потом ушёл.
    pub const DWELL: f64 = 0.25;
    pub const LINGER: f64 = 1.5;
    /// Палец коснулся копилки и убрался, а зону ещё надо рассмотреть.
    pub const TOUCHED: f64 = 3.;
    /// Копилку только что поставили или вырастили.
    const FRESH: f64 = 5.;

    fn light(&mut self, cell: Cell, seconds: f64) {
        match self.lit.iter_mut().find(|(lit, _)| *lit == cell) {
            Some((_, left)) => *left = left.max(seconds),
            None => self.lit.push((cell, seconds)),
        }
    }
}

/// Табличка над работником. Слова уже на языке игрока.
struct Tag {
    /// Середина низа букв имени.
    base: Vec2,
    name: String,
    note: Option<String>,
}

impl Tag {
    fn area(&self) -> Rect {
        let wide = |words: &str| text::width(words, 1);
        let wide = self.note.as_deref().map_or(0, wide).max(wide(&self.name));
        let top = self.base.y - 9. - self.note.as_ref().map_or(0., |_| NOTE as f32);
        let left = (self.base.x - (wide / 2) as f32).floor() - 2.;
        Rect::new(left, top, (wide + 3) as f32, self.base.y + 2. - top)
    }

    /// Облачко заводного котика, который встал: над его головой, а у самого пульта, где оно легло бы на
    /// ленту, — над ней (`refusal_at`). «Не могу: стена» собираем из переведённых слов, как Godot.
    fn refusal(world: &GameWorld, i: usize, middle: Vec2, phone: bool, lang: Lang) -> Option<Self> {
        let console = world.console(i)?;
        let load = if console.cargo.is_empty() { 0. } else { 9. };
        let head = world.clockwork_cat(i)?.0.offset(0., -16. - load);
        let name = match console.why() {
            Some(why) if lang != Lang::default() => {
                format!("{}: {}", lang.text(why.refusal()), lang.text(why.words()))
            }
            _ => console.cloud()?,
        };
        let mut cloud = Self {
            base: middle + head,
            name,
            note: None,
        };
        let area = cloud.area();
        let strip = machines::signs(world, i, phone).next();
        if let Some(strip) = strip.map(|strip| strip.moved(middle)) {
            if area.intersects(strip.grow(1.)) {
                let up = area.bottom() - strip.y + 1.;
                cloud.base = cloud.base.offset(0., f64::from(-up));
            }
        }
        Some(cloud)
    }

    fn draw(&self, sketch: &mut Canvas, lang: Lang) {
        sketch.move_to(self.base);
        label(sketch, lang, 0, &self.name, INK);
        if let Some(note) = &self.note {
            label(sketch, lang, -NOTE, note, GOLD);
        }
    }
}

/// Кличка работника на языке игрока, у учёного — со звёздами.
fn worker_tag(cat: &Worker, lang: Lang) -> String {
    cat.tag().replacen(cat.nick(), lang.text(cat.nick()), 1)
}

/// Что подписано во дворе.
pub(super) struct Tags {
    /// Где в мире подписи и облачка: клавиша E встаёт над ними.
    pub placed: Vec<Rect>,
    /// Облачка помятых построек: середина клетки и на сколько облачко поднято.
    dents: Vec<(Vec2, f32)>,
}

/// Строка на тёмной плашке. `low` — низ букв.
fn label(sketch: &mut Canvas, lang: Lang, low: i32, words: &str, color: Rgba) {
    let wide = text::width(words, 1);
    let left = -wide / 2;
    let plate = Rect::new((left - 2) as f32, (low - 9) as f32, (wide + 3) as f32, 11.);
    sketch.rect(plate, PLATE.alpha(0.88));
    text::write_in(sketch, lang, (left, low - 7), words, color);
}

/// На сколько точек поднять табличку, чтобы она не легла на чужие. Больше чем на `most` — не поднимем.
pub(super) fn lift(tag: Rect, placed: &[Rect], most: f32) -> f32 {
    let mut up = 0.;
    for _ in 0..TRIES {
        let now = tag.moved(Vec2::new(0., f64::from(-up)));
        let others = placed.iter().map(|other| other.grow(1.));
        let tops = others
            .filter(|other| other.intersects(now))
            .map(|other| other.y);
        let Some(top) = tops.min_by(f32::total_cmp) else {
            break;
        };
        up = (tag.bottom() - top).ceil().min(most);
        if up >= most {
            break;
        }
    }
    up
}

impl Scene {
    /// Хозяйство заговорило или в кошельке прибавилось: всё это — в ленту.
    pub(super) fn hear_crew(&mut self) {
        let mut news = std::mem::take(&mut self.world.said);
        let purse = &self.world.purse;
        let earned = purse.earned > 0;
        if let (true, Some(fish)) = (earned, purse.fish) {
            let earned = words::fishes(purse.earned as i32);
            news.push(if purse.map.is_some() {
                format!("+{earned} — на этой карте {fish}")
            } else {
                format!("+{earned} — всего {fish}")
            });
        }
        self.pass_news(news);
        if earned && self.world.purse.map.is_none() {
            self.hint_skill();
        }
    }

    /// Мир ответил на дело из окна и сказал, что из этого вышло. По сети дела идут за шагом мира, и слова доживают до
    /// [`Self::hear_crew`], а в одиночной игре следующий шаг их уже забыл бы.
    pub(super) fn hear_answer(&mut self) {
        self.cues.append(&mut self.world.ear.cues);
        let news = std::mem::take(&mut self.world.said);
        self.pass_news(news);
    }

    fn pass_news(&mut self, news: Vec<String>) {
        for words in news {
            self.touched = true;
            let ink = self.paw_ink(&words);
            self.say_with_ink(&words, ink);
        }
    }

    /// На копилку навели курсор, её поставили или вырастили — видно, докуда тянется зона.
    pub(super) fn watch_pails(&mut self) {
        let aim = self.world.aim_cell(self.aimed());
        let linger = if self.by_touch() {
            Zones::TOUCHED
        } else {
            Zones::LINGER
        };
        let level = |cell| {
            let i = self.world.building_at(cell)?;
            self.world.pail(i).map(|pail| pail.level)
        };
        let mut zones = std::mem::take(&mut self.zones);
        zones.lit.retain_mut(|(cell, left)| {
            *left -= STEP;
            *left > 0. && level(*cell).is_some()
        });
        let seen = level(aim).filter(|_| !self.has_window());
        let before = zones.aimed.filter(|&(cell, ..)| cell == aim);
        zones.aimed = seen.map(|level| (aim, before.map_or(0., |(_, time, _)| time + STEP), level));
        if let Some((cell, time, now)) = zones.aimed {
            if time >= Zones::DWELL {
                zones.light(cell, linger);
            }
            if before.is_some_and(|(_, _, level)| now > level) {
                zones.light(cell, Zones::FRESH);
            }
        }
        for event in &self.world.paws.events {
            if let &paws::Event::Foreign { cell: (x, y), item } = event {
                if item == Item::FISH_PAIL && self.world.denied.is_none() {
                    zones.light(Cell { x, y }, Zones::FRESH);
                }
            }
        }
        self.zones = zones;
    }

    /// Зоны копилок поверх мира. С копилкой в лапе видны все свои и та, что потекла бы из-под
    /// курсора: где между ними щель и куда дотянется новая.
    pub(super) fn draw_zones(&self, sketch: &mut Canvas) {
        let world = &self.world;
        let held = world.bag.selected_stack().item == Item::FISH_PAIL;
        let lit = |cell| self.zones.lit.iter().any(|&(known, _)| known == cell);
        for building in &world.buildings {
            let Work::Pail(pail) = &building.work else {
                continue;
            };
            if !(lit(building.cell) || held && pail.is_ours(world.uid)) {
                continue;
            }
            self.draw_zone(sketch, building.cell, pail.reach(), ZONE);
            let lang = self.lang;
            let reach = pail.reach().to_string();
            let mut words = lang.fill("зона: {n} {#шаг|шага|шагов}", &[("n", &reach)]);
            if pail.level > 1 {
                let level = pail.level.to_string();
                let slots = [("zone", words.as_str()), ("level", &level)];
                words = lang.fill("{zone}, уровень {level}", &slots);
            }
            label(sketch, lang, -35, &words, ZONE);
        }
        let (x, y) = cell_of(self.aimed());
        let cell = Cell { x, y };
        let free = world.building_at(cell).is_none() && world.lets_zone_in(cell);
        if held && free && !self.by_touch() {
            let near = center((x, y)).distance_to(world.hero.position) <= paws::REACH;
            let color = if near && world.fits(Item::FISH_PAIL, cell) {
                FITS
            } else {
                DENIED
            };
            self.draw_zone(sketch, cell, PAIL_REACH[0], color);
        }
        sketch.move_to(Vec2::default());
    }

    /// Клетки зоны чуть светятся. Где кончились шаги — штрихи, вдоль стен — тонкая линия. Начало
    /// координат остаётся в середине копилки.
    fn draw_zone(&self, sketch: &mut Canvas, middle: Cell, reach: i32, color: Rgba) {
        const SIDES: [(i32, i32); 4] = [(1, 0), (-1, 0), (0, -1), (0, 1)];
        let side = SIZE as f32;
        let zone = self.world.zone(middle, reach);
        sketch.move_to(center((middle.x, middle.y)));
        for Cell { x, y } in zone.cells() {
            let corner = |from: i32, to: i32| ((from - to) as f32 - 0.5) * side;
            let (left, top) = (corner(x, middle.x), corner(y, middle.y));
            sketch.rect(Rect::new(left, top, side, side), color.alpha(0.17));
            for (dx, dy) in SIDES {
                let next = Cell {
                    x: x + dx,
                    y: y + dy,
                };
                if zone.steps(next).is_some() {
                    continue;
                }
                let (x, y) = (
                    left + dx.max(0) as f32 * side,
                    top + dy.max(0) as f32 * side,
                );
                let line = |cut: f32| match dy {
                    0 => Rect::new(x, y + cut, 1., side - 2. * cut),
                    _ => Rect::new(x + cut, y, side - 2. * cut, 1.),
                };
                if self.world.lets_zone_in(next) {
                    // Под штрихом тёмная тень: видно и на песке, и на тёмной породе.
                    let dash = line(3.);
                    sketch.rect(dash.moved(Vec2::new(1., 1.)), SHADE.alpha(0.5));
                    sketch.rect(dash, color.alpha(0.95));
                } else {
                    sketch.rect(line(0.), color.alpha(0.45));
                }
            }
        }
    }

    /// Имена работников, приказы света и таблички мест: образцы и заказы. Они выше котиков: сосед,
    /// который идёт мимо, чужую табличку не закроет. Облачкам только находит место: ночь их не
    /// гасит, поэтому рисует их [`Self::draw_dents`].
    pub(super) fn draw_tags(&self, sketch: &mut Canvas, frame: Rect) -> Tags {
        let world = &self.world;
        let near = frame.grow(REACH);
        let mut ladder = Ladder::new(world);
        let (mut placed, mut dents) = (Vec::new(), Vec::new());
        let mut tags = Vec::new();
        let mut homes = Vec::new();
        for (i, building) in world.buildings.iter().enumerate() {
            let middle = center((building.cell.x, building.cell.y));
            if !near.contains(middle.x, middle.y) {
                continue;
            }
            let signs = machines::signs(world, i, self.phone);
            placed.extend(signs.map(|sign| sign.moved(middle)));
            sketch.move_to(middle);
            if let Work::Place(_) = building.work {
                machines::order(sketch, building.kind, world.order(i));
            }
            if let Some((plate, lift)) = ladder.plate(i) {
                if building.broken {
                    dents.push((middle, lift));
                } else {
                    plate.draw(sketch, self.gallery.album.icon(plate.item), lift);
                }
                placed.push(plate.area().moved(middle.offset(0., f64::from(-lift))));
            }
            let place = match &building.work {
                Work::Place(place) => place,
                // Над помятой норой облачко, а не кличка.
                Work::Burrow(home) if !building.broken => {
                    homes.push((middle, &**home));
                    continue;
                }
                Work::Console(_) => {
                    if let Some(cloud) = Tag::refusal(world, i, middle, self.phone, self.lang) {
                        sketch.move_to(cloud.base);
                        label(sketch, self.lang, 0, &cloud.name, GOLD);
                        placed.push(cloud.area());
                    }
                    continue;
                }
                _ => continue,
            };
            let Some(cat) = place.worker.filter(|_| !world.is_worker_inside(i)) else {
                continue;
            };
            let asleep = place.duty == Duty::Sleeps;
            let up = if asleep { ASLEEP } else { NAME };
            let note = world.note_over(i).filter(|_| !asleep);
            let tag = Tag {
                base: (middle + place.feet()).offset(0., f64::from(-up)),
                name: worker_tag(&cat, self.lang),
                note: note.map(|note| self.lang.text(note).to_owned()),
            };
            tags.push((place.stand.walks, tag));
        }
        self.draw_worms(sketch, homes, &mut placed);
        // Нижняя табличка стоит на месте, верхняя встаёт над ней, а идущий уступает стоящему.
        tags.sort_by_key(|(walks, tag)| (-(tag.base.y as i32) / SIZE, *walks));
        for (_, tag) in &mut tags {
            let area = tag.area();
            let up = lift(area, &placed, HIGHEST);
            tag.base = tag.base.offset(0., f64::from(-up));
            placed.push(tag.area());
            tag.draw(sketch, self.lang);
        }
        sketch.move_to(Vec2::default());
        Tags { placed, dents }
    }

    /// Облачка «почини»: камень и молоток над постройками, которые помял налёт.
    pub(super) fn draw_dents(&self, sketch: &mut Canvas, tags: &Tags) {
        let stone = self.gallery.album.icon(Plate::MEND.item);
        for &(middle, lift) in &tags.dents {
            sketch.move_to(middle);
            Plate::MEND.draw(sketch, stone, lift);
        }
        sketch.move_to(Vec2::default());
    }
}

#[cfg(test)]
pub(super) mod tests {
    use super::*;
    use crate::{
        scene::{light::Material, Gallery, Press},
        screen::Device,
        worlds, Action, App,
    };
    use mur_glitch_core::{
        canvas::Draw,
        cat::Look,
        catalog::Machine,
        godot::ConfigFile,
        inventory::Stack,
        machines::Pen,
        profile::Profile,
        terrain::Biome,
        world::{work::Job, GameWorld},
    };
    use std::rc::Rc;

    /// Клетка посреди чистого неба: вокруг ни растений, ни домов.
    const YARD: Cell = Cell { x: 200, y: 14 };

    pub fn at(right: i32) -> Cell {
        Cell {
            x: YARD.x + right,
            ..YARD
        }
    }

    /// Котик в небе на стальном полу и эти постройки, считая клетки вправо от него.
    pub fn yard(kinds: &[(Machine, i32)]) -> Scene {
        let profile = Profile::read(&ConfigFile::default());
        let player = worlds::player(&profile, Device::Keys);
        let mut world = GameWorld::new(31337, Biome::Meadow, player);
        for x in YARD.x - 20..YARD.x + 20 {
            for y in 0..=YARD.y {
                world.set_tile(x, y, 0);
            }
            world.set_tile(x, YARD.y + 1, 2);
        }
        for &(kind, right) in kinds {
            world.build(kind, at(right)).unwrap();
        }
        world.hero.position = center((YARD.x, YARD.y)).offset(0., -3.);
        world.clock.time = 0.3;
        Scene::new(Rc::new(Gallery::new()), world, Look(0), None)
    }

    /// Курсор над клеткой двора. `held` — клавиши, которые держат.
    pub fn look(scene: &mut Scene, right: i32, seconds: f64, held: &[Action]) {
        for _ in 0..(seconds / STEP).ceil() as usize {
            let (left, top) = scene.corner();
            let point = |cell: i32, corner: i32| cell * SIZE + SIZE / 2 - corner;
            let press = Press {
                at: (point(at(right).x, left), point(YARD.y, top)),
                ..Press::default()
            };
            scene.step(|action| held.contains(&action), press);
        }
    }

    /// Гасит ли ночь эти команды: кадр рисует их подряд.
    pub fn material_of(scene: &Scene, part: &[Draw]) -> Material {
        let mut parts = scene.sketch.list.windows(part.len());
        let from = parts.position(|list| list == part);
        let from = from.expect("этого в кадре нет");
        let mut seams = scene.seams.iter();
        seams.find(|(end, _)| *end > from).unwrap().1
    }

    /// Налёт помял постройку в стольких клетках справа.
    pub fn dent(scene: &mut Scene, right: i32) {
        let i = scene.world.building_at(at(right)).unwrap();
        scene.world.buildings[i].broken = true;
    }

    #[test]
    fn a_zone_shows_while_the_cursor_is_on_the_pail_and_a_little_longer() {
        let mut scene = yard(&[(Machine::Pail, 2)]);
        let lit = |scene: &Scene| scene.zones.lit.len();
        look(&mut scene, 2, 0.2, &[]);
        assert_eq!(lit(&scene), 0, "курсор просто проехал мимо");
        look(&mut scene, 2, 0.1, &[]);
        assert_eq!(lit(&scene), 1);
        look(&mut scene, 5, 1.4, &[]);
        assert_eq!(lit(&scene), 1);
        look(&mut scene, 5, 0.2, &[]);
        assert_eq!(lit(&scene), 0);

        // С копилкой в лапе зона видна всё время, а под курсором — и та, что будет у новой.
        let zones = |scene: &mut Scene| {
            let mut sketch = Canvas::default();
            scene.draw_zones(&mut sketch);
            sketch.list.len()
        };
        assert_eq!(zones(&mut scene), 0);
        scene.world.bag.slots[0] = Stack::new(Item::FISH_PAIL, 1);
        look(&mut scene, 2, 0.02, &[]);
        let one = zones(&mut scene);
        look(&mut scene, 4, 0.02, &[]);
        assert!(one > 300 && zones(&mut scene) > one * 3 / 2);
    }

    #[test]
    fn neighbours_tags_stand_in_a_ladder() {
        let mut scene = yard(&[(Machine::Cart, -2), (Machine::Cart, 0), (Machine::Cart, 2)]);
        for _ in 0..3 {
            let at = scene.world.hero.position;
            assert!(scene.world.hire(at).0.is_some());
        }
        look(&mut scene, 6, 2., &[]);
        let mut sketch = Canvas::default();
        let frame = scene.frame();
        scene.draw_tags(&mut sketch, frame);
        let plates = sketch.list.iter().filter_map(|draw| match draw {
            Draw::Rect(rect, color) if *color == PLATE.alpha(0.88) => Some(*rect),
            _ => None,
        });
        let plates: Vec<Rect> = plates.collect();
        assert_eq!(plates.len(), 6, "у каждого имя и чего он ждёт");
        for (i, plate) in plates.iter().enumerate() {
            // Имя и подпись одного котика стоят вплотную, чужие не касаются.
            let mut others = plates.iter().skip(i + 1 + (i + 1) % 2);
            assert!(others.all(|other| !other.intersects(*plate)), "{plates:?}");
        }
    }

    #[test]
    fn a_dented_building_asks_for_a_stone_and_night_does_not_hide_it() {
        let kinds = [(Machine::Chest, 2), (Machine::OrderBox, 3)];
        let mut scene = yard(&kinds);
        let clouds = |scene: &Scene| {
            let mut sketch = Canvas::default();
            let tags = scene.draw_tags(&mut sketch, scene.frame());
            sketch.clear();
            scene.draw_dents(&mut sketch, &tags);
            let lifts = tags.dents.iter().map(|(_, lift)| *lift);
            (sketch.list, lifts.collect::<Vec<_>>())
        };
        assert_eq!(clouds(&scene), (vec![], vec![]));
        for (_, right) in kinds {
            dent(&mut scene, right);
        }
        look(&mut scene, 2, 0.05, &[]);
        scene.settle();
        let (list, lifts) = clouds(&scene);
        assert_eq!(lifts, [0., 19.], "соседние облачка встают лесенкой");
        assert!(material_of(&scene, &list) == Material::Lit);
        // Буква E — над облачком.
        let (_, (_, key)) = scene.marked().unwrap();
        let (_, top) = scene.corner();
        let cloud = YARD.y * SIZE + SIZE / 2 - top - 30;
        assert!(key + 14 <= cloud, "буква {key}, облачко {cloud}");
    }

    #[test]
    fn a_robot_without_a_tape_snores_and_night_does_not_hide_it() {
        let mut scene = yard(&[(Machine::Clockwork, 2)]);
        scene.settle();
        let world = &scene.world;
        let i = world.building_at(at(2)).unwrap();
        let mut sketch = Canvas::default();
        sketch.move_to(center((YARD.x + 2, YARD.y)));
        let time = world.clock.seconds;
        Pen::new(&mut sketch, (0, 0), time).robot_eyes(world, i);
        let eyes = sketch.list.len();
        Pen::new(&mut sketch, (0, 0), time).robot_sign(world, i);
        let (eyes, sign) = sketch.list.split_at(eyes);
        assert!(!sign.is_empty(), "без ленты он спит");
        assert!(material_of(&scene, eyes) == Material::Glowing);
        assert!(material_of(&scene, sign) == Material::Lit);
    }

    #[test]
    fn a_stall_asks_for_the_order_and_the_plate_hands_it_over() {
        let mut scene = yard(&[(Machine::Stall, 2)]);
        scene.world.bag.slots[12] = Stack::new(Item::STONE, 20);
        look(&mut scene, 2, 15., &[]);
        let (lines, _) = scene.plate_words().unwrap();
        assert_eq!(lines, ["Просят: Камень × 8", "E - отдать, X - забрать"]);

        // На телефоне плашка — кнопка, и прилавок она не снимет, пока покупатель ждёт.
        scene.fit(scene.shape, Device::Touch);
        let (lines, is_button) = scene.plate_words().unwrap();
        assert_eq!(lines, ["Просят: Камень × 8", "E - отдать"]);
        assert!(is_button && scene.takeable().is_none());
        look(&mut scene, 2, 0.05, &[Action::Use]);
        assert_eq!(scene.world.bag.count_of(Item::STONE), 12);
        assert!(scene.takeable().is_some());
    }

    #[test]
    fn the_key_stands_over_the_mail_board_and_takes_the_fish_first() {
        let mut scene = yard(&[(Machine::Mail, 2)]);
        look(&mut scene, 2, 1., &[]);
        let words = |scene: &Scene| scene.plate_words().unwrap().0;
        let ask = "E - спросить, X - забрать";
        assert_eq!(words(&scene), ["Поставь рядом сундук для посылок", ask]);

        let pad = scene.world.building_at(at(2)).unwrap();
        let Work::Mail(pad) = &mut scene.world.buildings[pad].work else {
            panic!("это площадка")
        };
        pad.till = 12;
        let take = "E - забрать рыбок, X - забрать";
        assert_eq!(words(&scene), ["В почтовом ящике 12 рыбок", take]);
        // Над ракетой ящик, над ним доска: три строки по 18 точек. Выше — буква.
        scene.settle();
        let (_, (_, key)) = scene.marked().unwrap();
        let (_, top) = scene.corner();
        let board = YARD.y * SIZE + SIZE / 2 - top - 34 - 58;
        assert!(key + 14 <= board, "буква {key}, доска {board}");
        scene.fit(scene.shape, Device::Touch);
        assert!(scene.takeable().is_none());
    }

    /// Тележка с сундуком угля, и окно «что возить» уже открыто.
    fn cart() -> Scene {
        let mut scene = yard(&[(Machine::Chest, 1), (Machine::Cart, 2)]);
        let chest = scene.world.building_at(at(1)).unwrap();
        let slots = &mut scene.world.buildings[chest].chest.as_mut().unwrap().slots;
        slots[0] = Stack::new(Item::COAL, 5);
        look(&mut scene, 2, 0.05, &[Action::Use]);
        scene
    }

    /// Что она возит.
    fn only(scene: &Scene) -> Item {
        let cart = scene.world.building_at(at(2)).unwrap();
        match scene.world.workplace(cart).unwrap().job {
            Job::Cart(cart) => cart.only,
            _ => panic!("это тележка"),
        }
    }

    #[test]
    fn a_cart_asks_what_to_carry_until_the_cat_leaves() {
        let mut scene = cart();
        let silent = scene.notes.notes().is_empty();
        assert!(scene.has_window() && silent, "слова ему не нужны");
        look(&mut scene, 2, 0.05, &[]);
        // Вторая клетка списка — уголь из сундука за тележкой.
        scene.press_window((270, 115), false, false);
        assert_eq!(only(&scene), Item::COAL);
        scene.press_window((150, 115), false, false);
        assert_eq!(only(&scene), Item::NONE);
        scene.world.hero.position = center((YARD.x - 9, YARD.y)).offset(0., -3.);
        look(&mut scene, 2, 0.05, &[]);
        assert!(!scene.has_window());
    }

    /// Клетка списка под мышью: столбец и ряд.
    fn choice(column: i32, row: i32) -> (i32, i32) {
        (150 + column * 122, 115 + row * 23)
    }

    #[test]
    fn a_bench_keeps_a_queue_of_samples() {
        let mut scene = yard(&[(Machine::Bench, 2)]);
        let bench = scene.world.building_at(at(2)).unwrap();
        for item in [Item::SAND, Item::COAL, Item::COPPER_ORE] {
            scene.world.bag.seen.insert(item); // по находкам открываются рецепты
        }
        look(&mut scene, 2, 0.05, &[Action::Use]);
        assert!(scene.has_window());
        let choices = scene.world.sample_choices(bench);
        assert_eq!(choices[0], Item::NONE);
        let queue = |scene: &Scene| scene.world.bench(bench).unwrap().queue.clone();
        scene.press_window(choice(1, 0), false, false);
        scene.press_window(choice(2, 0), false, false);
        assert_eq!(
            queue(&scene),
            choices[1..3],
            "окно не закрылось, и образцы встали в очередь"
        );
        scene.press_window(choice(1, 0), false, false);
        assert_eq!(
            queue(&scene),
            [choices[2]],
            "ещё раз — и образец ушёл из очереди"
        );
        scene.press_window(choice(0, 0), false, false);
        assert_eq!(queue(&scene), []);
    }

    #[test]
    fn an_order_box_asks_what_to_keep() {
        let mut scene = yard(&[(Machine::OrderBox, 2)]);
        let i = scene.world.building_at(at(2)).unwrap();
        scene.world.bag.seen.insert(Item::COAL);
        look(&mut scene, 2, 0.05, &[Action::Use]);
        assert!(scene.has_window());
        look(&mut scene, 2, 0.05, &[]);
        let order = |scene: &Scene, row: usize| {
            let order = scene.world.buildings[i].orders().unwrap().rows[row];
            order.map(|order| (order.item, order.count))
        };
        let press = |scene: &mut Scene, at| scene.press_window(at, false, false);
        let (first, second) = ((70, 143), (93, 143));

        // Пустая строка открывает список. Его закрывает клавиша, а окно ящика остаётся.
        press(&mut scene, first);
        assert!(scene.sample.is_some());
        scene.choose(Action::Use);
        assert!(scene.sample.is_none() && scene.has_window());
        press(&mut scene, first);
        press(&mut scene, choice(0, 0));
        assert_eq!(order(&scene, 0), Some((Item::COAL, 10)));
        assert!(scene.sample.is_none(), "выбрали — список закрылся");

        // Число выбранной строки меняют «+» и «−», а вещь из лапы — образец соседней.
        press(&mut scene, (272, 143));
        assert_eq!(order(&scene, 0), Some((Item::COAL, 12)));
        press(&mut scene, (256, 143));
        press(&mut scene, (256, 143));
        assert_eq!(order(&scene, 0), Some((Item::COAL, 8)));
        scene.world.hand = Stack::new(Item::STONE, 3);
        press(&mut scene, second);
        assert_eq!(order(&scene, 1), Some((Item::STONE, 10)));
        assert_eq!(scene.world.hand.count, 3, "вещь осталась в лапе");

        // Без мыши: рамка спускается по ячейкам ящика, мимо кнопок, к первой строке.
        scene.world.hand = Stack::EMPTY;
        scene.steer((-1, 0));
        for _ in 0..4 {
            scene.steer((0, 1));
        }
        scene.press_steered(false, false);
        scene.press_steered(false, false);
        assert!(scene.sample.is_some());
        scene.step_back();
        assert!(scene.sample.is_none() && scene.has_window());

        // Ящик сломали, и окну больше не о чем спрашивать.
        press(&mut scene, second);
        assert!(scene.sample.is_some());
        scene.world.damage(i, 1e6, 1.);
        look(&mut scene, 2, 0.05, &[]);
        assert!(scene.sample.is_none());
    }

    #[test]
    fn a_frame_walks_over_the_list_of_the_cart() {
        let mut scene = cart();
        for way in [(0, 1), (1, 0)] {
            scene.steer(way);
        }
        scene.press_steered(false, false);
        assert_eq!(only(&scene), Item::COAL);
        // Выше списка — только крестик.
        scene.steer((0, -1));
        scene.press_steered(false, false);
        assert!(!scene.has_window());
    }

    #[test]
    fn the_purse_is_one_for_all_worlds_and_outlives_the_program() {
        let dir = std::env::temp_dir().join(format!("mur-purse-{}", std::process::id()));
        let enter = |dir| {
            let mut app = App::open(dir).unwrap();
            app.gallery = Some(Rc::new(Gallery::new()));
            app.toggle_atlas();
            app.enter(None);
            app
        };
        let mut app = enter(&dir);
        let fish = |app: &App| app.scene.as_ref().unwrap().world.purse.fish;
        assert_eq!(fish(&app), Some(0));
        let world = &mut app.scene.as_mut().unwrap().world;
        world.clock.time = 0.039;
        for _ in 0..120 {
            app.advance(17);
        }
        assert_eq!(fish(&app), Some(3), "котик встретил рассвет");
        let scene = app.scene.as_ref().unwrap();
        assert!(scene
            .visible_notes()
            .any(|note| note == "+3 рыбки — всего 3"));
        // Программу закрыли без записи мира, а кошелёк уже на диске.
        drop(app);
        assert_eq!(fish(&enter(&dir)), Some(3));
        std::fs::remove_dir_all(dir).unwrap();
    }
}

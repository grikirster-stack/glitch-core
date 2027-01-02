//! Как выглядит мир: небо, тайлы, декор, домики, растения, лианы, постройки, вещи на земле,
//! котик, лучи и кнопки.
mod editor;
mod glitch;
mod statue;

use super::{
    balls, crew, fair,
    indoors::{lamplight, BACKDROP},
    light::{Light, Material, Painted},
    ninja::{Pins, PINNED},
    react::{draw_dig, Gear},
    Scene,
};
use crate::render::{blend, Canvas, DIGITS};
use crate::{
    screen::{Device, LONGEST},
    text,
};
use mur_glitch_core::{
    art::{decor, hollow, plank_wall, Atlas, Picture, Style, SIZE},
    beams::{Beams, Cell},
    body::cell_of,
    campaign::scenery::Layer,
    canvas::{self, Draw, Rect},
    cat::{self, patch::Sewn, Gait, Look, Outfit, Pose, Stance},
    catalog::{Catalog, Item, Machine, Rgba, Tile},
    decor::Decor,
    echo,
    flora::{self, Flora},
    fog, glow, graves,
    hero::{self, Hero},
    inventory::Stack,
    machines::{self, marks, Album, Pen},
    math::Vec2,
    nap::{self, Doze},
    night::Shadow,
    pixels::Image,
    reactions::Reactions,
    shades::{self, Shade},
    shadow,
    skis::{Ride, Stand},
    sky::{Hour, Label},
    street::Street,
    terrain::{self, Biome},
    volcanic, weather,
    world::{Grave, Phantom, Spot, Work},
    worldgen::{Liana, World},
};
use std::ops::Range;
use std::rc::Rc;

/// Как WorldFX._queue_beads, пересчитываем места знаков лишь при перемене
/// лучей. При движении камеры меняется только видимая часть.
#[derive(Default)]
pub(super) struct Beads {
    revision: Option<u64>,
    points: Vec<(Cell, u8)>,
}

impl Beads {
    fn draw(&mut self, canvas: &mut canvas::Canvas, beams: &Beams, [low, high]: [Cell; 2]) {
        if self.revision != Some(beams.changed()) {
            self.points = marks::beads(beams);
            self.revision = Some(beams.changed());
        }
        for &(cell, mask) in &self.points {
            if (0..2).all(|i| (low[i] - 2..=high[i] + 2).contains(&cell[i])) {
                marks::draw(canvas, cell, mask);
            }
        }
    }
}

/// Крона выходит за корень не дальше стольких точек вбок и вверх (`Plant.DRAWN`).
const CROWN: (i32, i32) = (160, 260);
/// Постройка не выходит дальше за середину своей клетки: табло вбок, кольцо вверх.
const TALL: (i32, i32) = (56, 72);
/// То же для копилки соседа по ярмарке: над ней вывеска двора с флажками.
const SIGN: (i32, i32) = (80, 104);
/// Тень со всем, что над ней нарисовано, и могилка не выходят дальше за свою точку.
pub(super) const SHADE: f32 = 50.;
/// Экран игры — 1280×720 точек, кадр клиента вдвое меньше.
const ZOOM: f64 = 2.;

/// Имя над двойником.
const NAME: Rgba = Rgba::rgb(0.85, 0.92, 1.).alpha(0.85);

/// Котик, каким его рисуют: свой или друга.
#[derive(Clone, Copy)]
pub(super) struct Shown<'a> {
    pub hero: &'a Hero,
    pub gait: &'a Gait,
    pub doze: &'a Doze,
    pub reactions: &'a Reactions,
    pub look: Look,
    pub gear: Gear,
}

impl Shown<'_> {
    /// Рисуют ли сейчас птичку вместо котика. Перед концом рисунок мигает.
    pub fn is_plumed(&self) -> bool {
        self.hero.is_bird() && !self.hero.blinks()
    }
}

/// Камни могилок: номер, место и окрас — и картинка по ним.
#[derive(Default)]
pub(super) struct Stones(Vec<((i64, Spot, u8), Rc<Image>)>);

impl Stones {
    fn of(&mut self, grave: &Grave, biome: Biome) -> Rc<Image> {
        const MOST: usize = 64;
        let key = (grave.seed, grave.spot, grave.coat);
        if let Some((_, stone)) = self.0.iter().find(|(known, _)| *known == key) {
            return stone.clone();
        }
        if self.0.len() == MOST {
            self.0.remove(0);
        }
        let stone = Rc::new(graves::bake(grave, biome));
        self.0.push((key, stone.clone()));
        stone
    }
}

/// Картинки тайлов, растений и предметов. Рисуются кодом один раз на все края.
pub(crate) struct Gallery {
    /// Как выглядят свои блоки мира, для которого всё это нарисовано.
    styles: [Style; 8],
    pub(super) tiles: Atlas,
    /// С какого номера в атласе за тайлами лежат картинки декора.
    decor: u16,
    /// Фоны клеток по их кодам: обшивка, дощатая стенка, дупло.
    backs: [Picture; 3],
    flora: Flora,
    pub(super) album: Album,
    /// Звёздочки, что торчат из стен.
    pins: Pins,
    /// Лапа из озера и всё, что видно рядом с ней.
    pub(super) echo: echo::Art,
}

/// Замочек в углу вещи, которая ждёт другого котика (`ItemEntity._draw_padlock`). Такой же висит на чужом сундуке.
fn draw_lock(sketch: &mut canvas::Canvas) {
    let shade = Rgba::rgb(0.05, 0.06, 0.09).alpha(0.8);
    sketch.rect(Rect::new(1., -1., 6., 8.), shade);
    let parts = [
        (3., 0., 2., 1.),
        (2., 1., 1., 2.),
        (5., 1., 1., 2.),
        (2., 3., 4., 3.),
    ];
    for (x, y, wide, tall) in parts {
        sketch.rect(Rect::new(x, y, wide, tall), machines::LOCKED);
    }
}

impl Gallery {
    #[cfg(test)]
    pub fn new() -> Self {
        Self::dressed([Style::default(); 8])
    }

    /// Картинки для мира с этим каталогом. Прежние годятся всем, пока свои блоки в мирах одинаковы.
    pub fn of(catalog: &Catalog, known: &mut Option<Rc<Self>>) -> Rc<Self> {
        let styles = catalog.styles();
        match known {
            Some(gallery) if gallery.styles == styles => gallery.clone(),
            _ => known.insert(Rc::new(Self::dressed(styles))).clone(),
        }
    }

    fn dressed(styles: [Style; 8]) -> Self {
        let mut tiles = Atlas::new(&styles);
        let first = tiles.tiles.len() as u16;
        tiles.tiles.extend(decor());
        // Обшивка — панель комнаты сквозь полупрозрачный зелёный (`World._build_sheath_layer`).
        let mut sheath = tiles.tiles[usize::from(tiles.slot(Tile::ROOM_PANEL.0, 0))].clone();
        for pixel in &mut sheath.0 {
            for (part, share) in pixel.iter_mut().zip([0.55, 0.72, 0.48, 0.55]) {
                *part = (f32::from(*part) * share).round() as u8;
            }
        }
        let album = Album::new(&tiles, &Catalog::new(Biome::Meadow));
        Self {
            styles,
            backs: [sheath, plank_wall(), hollow()],
            flora: Flora::new(&tiles),
            pins: Pins::new(album.icon(PINNED)),
            echo: echo::Art::default(),
            album,
            tiles,
            decor: first,
        }
    }

    /// Значок вещи на странице меню: квадрат с такой стороной.
    pub(crate) fn show(&self, canvas: &mut Canvas, item: Item, (x, y): (i32, i32), side: i32) {
        let to = Rect::new(x as f32, y as f32, side as f32, side as f32);
        let whole = Rect::new(0., 0., SIZE as f32, SIZE as f32);
        canvas.picture(self.album.icon(item), to, whole, [255; 4], (0, 0));
    }

    /// Что стоит в мире. Фасады домов пекутся здесь же.
    pub fn street(&self, land: &World) -> Street {
        Street::new(land, &self.tiles)
    }

    /// Мешок погибшего (`ItemEntity._draw_bag`): куль с завязкой и значок первой вещи в нём.
    fn draw_sack(&self, sketch: &mut canvas::Canvas, item: Item) {
        let cloth = Rgba::rgb(0.30, 0.24, 0.18);
        sketch.disk(Vec2::new(0., 1.), 7., cloth);
        sketch.rect(Rect::new(-3., -8., 6., 4.), cloth);
        sketch.rect(Rect::new(-4., -5., 8., 1.5), Rgba::rgb(0.85, 0.30, 0.28));
        let whole = Rect::new(0., 0., SIZE as f32, SIZE as f32);
        let to = Rect::new(-4., -2., 8., 8.);
        let icon = self.album.icon(item);
        sketch.region(icon, to, whole, Rgba::WHITE.alpha(0.9));
    }

    /// Вещь на земле (`ItemEntity._draw`): значок и, если она не одна, сколько их.
    fn draw_thing(&self, sketch: &mut canvas::Canvas, item: Item, count: u32, alpha: f64) {
        let to = Rect::new(-7., -7., 14., 14.);
        let whole = Rect::new(0., 0., SIZE as f32, SIZE as f32);
        let icon = self.album.icon(item);
        sketch.region(icon, to, whole, Rgba::WHITE.alpha(alpha));
        if count < 2 {
            return;
        }
        let dark = Rgba::rgb(0., 0., 0.).alpha(0.45 * alpha);
        sketch.rect(Rect::new(-7., -9., 14., 8.), dark);
        let digits = count.min(999).to_string();
        let left = -2. * digits.len() as f32 + 0.5;
        for (i, digit) in digits.bytes().enumerate() {
            let bits = DIGITS[usize::from(digit - b'0')];
            for dot in (0..15).filter(|dot| bits >> (14 - dot) & 1 == 1) {
                let x = (left + (i * 4 + dot % 3) as f32).floor();
                let dot = Rect::new(x, -8. + (dot / 3) as f32, 1., 1.);
                sketch.rect(dot, Rgba::WHITE.alpha(alpha));
            }
        }
    }
}

#[test]
fn own_blocks_look_the_way_their_world_wants() {
    use mur_glitch_core::{art::Pattern, catalog::PackBlock};

    let mut known = None;
    let plain = Gallery::of(&Catalog::new(Biome::Snow), &mut known);
    let other = Gallery::of(&Catalog::new(Biome::Hell), &mut known);
    assert!(
        Rc::ptr_eq(&plain, &other),
        "обычным мирам хватает одних картинок"
    );

    let style = Style {
        pattern: Pattern::Tiles,
        colors: [0x835dc6, 0x4a346e, 0xccabff].map(Rgba::opaque),
    };
    let violet = PackBlock {
        key: "violet".into(),
        name: "Аметистовое стекло".into(),
        solid: true,
        hard: 1.,
        light: 0.,
        bouncy: false,
        slippery: false,
        style,
        spread: None,
    };
    let world = Catalog::with_pack(Biome::Snow, &[violet], &[]);
    let own = Gallery::of(&world, &mut known);
    let shines = |gallery: &Gallery, tile: Tile, item: Item| {
        let slot = usize::from(gallery.tiles.slot(tile.0, 0));
        let is_violet = |dot: &[u8; 4]| {
            let base = [0x83_u8, 0x5d, 0xc6];
            dot.iter()
                .zip(base)
                .all(|(&part, own)| part.abs_diff(own) < 2)
        };
        [
            gallery.tiles.tiles[slot].0.iter().any(is_violet),
            gallery.album.icon(item).pixels.iter().any(is_violet),
        ]
    };
    assert_eq!(shines(&own, Tile::CUSTOM_0, Item::CUSTOM_0), [true; 2]);
    assert_eq!(shines(&own, Tile::CUSTOM_1, Item::CUSTOM_1), [false; 2]);
    assert_eq!(shines(&plain, Tile::CUSTOM_0, Item::CUSTOM_0), [false; 2]);
    // Вышел в обычный мир — свои блоки прежнего туда не пришли.
    let back = Gallery::of(&Catalog::new(Biome::Snow), &mut known);
    assert_eq!(shines(&back, Tile::CUSTOM_0, Item::CUSTOM_0), [false; 2]);
}

#[test]
fn petals_follow_frames_and_freeze_on_pause() {
    use mur_glitch_core::worldgen::PlantKind;

    let dir = std::env::temp_dir().join(format!("mur-petals-{}", std::process::id()));
    let mut app = crate::App::open(&dir).unwrap();
    let mut scene = super::tests::terrace();
    let root = scene.world.hero.position.offset(24., 11.);
    let tree = &mut scene.world.plants[0];
    tree.kind = PlantKind::Sakura;
    tree.root = root;
    tree.fruit = 5;
    app.scene = Some(Box::new(scene));
    app.advance(100);
    let scene = app.scene.as_mut().unwrap();
    assert_eq!(scene.petals[0].time(), 0.1);
    scene.world.plants[0].fruit = 3;
    app.advance(5); // Новый кадр без шага физики.
    let scene = app.scene.as_mut().unwrap();
    let mut expected = canvas::Canvas::default();
    expected.move_to(root);
    scene.petals[0].draw(&mut expected);
    assert!(expected.list.len() >= 18);
    let drawn = |scene: &Scene| {
        scene
            .sketch
            .list
            .windows(expected.list.len())
            .any(|part| part == expected.list)
    };
    assert!(drawn(scene));
    scene.open_pause();
    app.advance(250);
    let scene = app.scene.as_mut().unwrap();
    scene.settle();
    assert!(drawn(scene));
    assert_eq!(scene.petals[0].time(), 0.1 + 0.005);
    scene.arrive();
    assert!(scene.petals.is_empty());
}

#[test]
fn weather_moves_with_frames_and_fades_in_the_house() {
    use super::{indoors::tests::by_the_door, Press};
    use crate::{Action, App};
    use mur_glitch_core::worldgen::house::Kind;

    let dir = std::env::temp_dir().join(format!("mur-weather-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    let scene = by_the_door(Biome::Snow, Kind::Elder);
    app.scene = Some(Box::new(scene));
    app.advance(100);
    app.advance(5); // Кадр без шага физики.
    let scene = app.scene.as_mut().unwrap();
    let fade = scene.weather.fade();
    assert!(
        (fade - 0.105 * 1.5).abs() < 1e-9,
        "видимость после 105 мс {fade}"
    );
    let snow = scene.shot();
    assert!(snow == scene.shot(), "перерисовка сдвинула снег");

    // В том же кадре без слоя погоды видны точки, которые закрывали снежинки.
    let weather = std::mem::take(&mut scene.weather);
    let clear = scene.shot();
    let changed = snow.iter().zip(&clear).filter(|(a, b)| a != b).count();
    assert!(changed > 100);
    scene.weather = weather;
    scene.step(|key| key == Action::Use, Press::default());
    assert!(scene.world.room().is_some());
    scene.step_effects(0.05);
    let dim = scene.weather.fade();
    assert!(dim > 0. && dim < fade);
    scene.step_effects(0.1);
    assert_eq!(scene.weather.fade(), 0.);
}

#[test]
fn weather_uses_the_logical_canvas_and_keeps_thin_needles_visible() {
    let mut pixels = [0xff000000; 16];
    let mut canvas = Canvas::new(&mut pixels, (4, 4));
    // При 100% на ПК снежинка 2×2 занимает одну точку кадра.
    let scale = crate::screen::STAGE.ui_scale / ZOOM as f32;
    canvas.particle(Rect::new(0., 0., 2., 2.), Rgba::WHITE, scale);
    assert_eq!(
        canvas.whole().iter().filter(|&&c| c != 0xff000000).count(),
        1
    );
    assert_eq!(canvas.whole()[0], 0xffffffff);
    // Обе половины точки видны одинаково. Выход за край не задевает соседний ряд.
    canvas.particle(Rect::new(-1., 2., 3., 1.), Rgba::WHITE, scale);
    canvas.particle(Rect::new(6., 3., 3., 1.), Rgba::WHITE, scale);
    assert_eq!(canvas.whole()[4], 0xff7f7f7f);
    assert_eq!(canvas.whole()[7], 0xff7f7f7f);
    assert_eq!(canvas.whole()[8], 0xff000000);
}

#[test]
fn weather_changes_on_arrival_and_follows_the_editor_camera() {
    use mur_glitch_core::weather::Mode;
    let mut scene = super::tests::terrace();
    scene.world.land.weather = Mode::Snow;
    scene.step_effects(1.);
    assert_eq!(scene.weather.fade(), 1.);
    scene.world.land.weather = Mode::Spores;
    scene.arrive();
    scene.step_effects(0.25);
    assert_eq!(scene.weather.fade(), 0.375);

    // В обзоре видна поверхность, хотя сам котик на восемь клеток ниже неё.
    scene.world.clock.pace = mur_glitch_core::world::Pace::Workshop;
    assert!(scene.toggle_editor());
    let underground =
        mur_glitch_core::body::center((100, i32::from(scene.world.land.surface[100]) + 8));
    scene.world.hero.position = underground;
    scene.step_effects(0.25);
    assert_eq!(scene.weather.fade(), 0.75);
    assert!(scene.toggle_editor());
    scene.world.hero.position = underground;
    scene.step_effects(0.25);
    assert_eq!(scene.weather.fade(), 0.375);
}

#[test]
fn squirrel_is_drawn_on_its_fir_and_leaves_with_it() {
    use mur_glitch_core::worldgen::PlantKind;
    let mut scene = super::tests::terrace();
    scene.world.land.biome = Biome::Forest;
    let root = scene.world.hero.position.offset(24., 11.);
    let tree = &mut scene.world.plants[1];
    tree.kind = PlantKind::Spruce;
    tree.root = root;
    tree.fruit = 0;
    tree.alive = true;
    tree.born = -1.;
    let slot = scene.world.bag.selected;
    scene.world.bag.slots[slot] = Stack::new(Item::SEED_SPRUCE, 1);
    scene.step_effects(0.1);
    let mut squirrel = flora::Squirrel::new(1);
    squirrel.step(0.1, Some(scene.world.hero.position - root), true, 0.1);
    let mut expected = canvas::Canvas::default();
    expected.move_to(root);
    squirrel.draw(&mut expected, 0.);
    let drawn = |scene: &Scene| {
        scene
            .sketch
            .list
            .windows(expected.list.len())
            .any(|part| part == expected.list)
    };
    scene.settle();
    assert!(drawn(&scene));
    scene.settle();
    assert!(drawn(&scene));
    scene.world.plants[1].alive = false;
    scene.step_effects(0.1);
    scene.settle();
    assert!(!drawn(&scene));
    // Отмена ластика. Без шишки в лапе белка побежит с ветки к макушке.
    // Если забыть её место, она сразу окажется наверху.
    scene.world.bag.slots[slot] = Stack::EMPTY;
    scene.world.plants[1].alive = true;
    scene.step_effects(0.1);
    scene.settle();
    squirrel.step(
        scene.petals[1].time(),
        Some(scene.world.hero.position - root),
        false,
        0.1,
    );
    expected.clear();
    expected.move_to(root);
    squirrel.draw(&mut expected, 0.);
    assert!(scene
        .sketch
        .list
        .windows(expected.list.len())
        .any(|part| part == expected.list));
    scene.arrive();
    assert!(scene.squirrels.is_empty());
}

impl Scene {
    pub(super) fn uniform(&self, owner: Option<i64>) -> Option<cat::patch::Stitch<'_>> {
        mur_glitch_core::atelier::crew_for(
            owner,
            self.is_shared(),
            true,
            self.world.uid,
            self.own_sewn().uniform(),
            |uid| self.drawing_of(uid)?.uniform(),
        )
    }

    /// Plant и SnowFx обновляются раз за кадр после физики. Перерисовка
    /// при смене размера окна сама по себе не двигает лепестки и снежинки.
    pub fn step_effects(&mut self, dt: f64) {
        self.step_zoom(dt);
        self.step_glitch(dt);
        self.age_recap(dt);
        let bowed = self.step_wave();
        let world = &self.world;
        let camera = self.editor_camera();
        let eye = camera.map_or(world.hero.position, |camera| camera.center());
        // В обзоре котик спрятан над картой. Белка не пугается пролетающей камеры.
        let hero = camera.is_none().then_some(world.hero.position);
        // Пока нет серверных правил WorldPack.weather(), погоду задаёт биом.
        let mode = world.land.weather;
        let wanted = weather::wanted(&world.land.surface, world.room().is_none().then_some(eye));
        self.weather.step(dt, mode, wanted, world.eruption.heat());
        let cone = world.offers_cone();
        let view = self.frame().grow(64.); // OnScreen.MARGIN
        let drawn = Rect::new(-160., -260., 320., 290.); // Plant.DRAWN
        self.petals.truncate(world.plants.len());
        self.petals
            .extend((self.petals.len()..world.plants.len()).map(flora::Petals::new));
        for (number, (petals, plant)) in self.petals.iter_mut().zip(&world.plants).enumerate() {
            let before = petals.time();
            petals.step(
                &self.gallery.flora,
                plant,
                world.land.biome,
                world.clock.seconds,
                eye,
                dt,
            );
            if bowed.contains(&plant.root.x()) && plant.alive {
                let (biome, seconds) = (world.land.biome, world.clock.seconds);
                petals.shed(&self.gallery.flora, plant, biome, seconds);
            }
            // Лепестки продолжают падать за экраном, белка двигается только в _draw.
            if before != petals.time()
                && world.has_squirrel(number)
                && view.intersects(drawn.moved(plant.root))
            {
                let squirrel = self
                    .squirrels
                    .entry(number)
                    .or_insert_with(|| flora::Squirrel::new(number));
                squirrel.step(petals.time(), hero.map(|at| at - plant.root), cone, dt);
            }
        }
        self.step_fauna(hero, dt);
    }

    /// Готовит кадр: уровни воды складываются в гладь, растения, лианы, котик и тень —
    /// в список команд. Зовём раз на кадр, сколько бы шагов ни прошло.
    pub fn settle(&mut self) {
        // Камера отъехала или открылся обзор мастерской: в кадре теперь другой кусок мира.
        self.refit();
        self.view.settle(&mut self.world.cells);
        self.sky.turn(&self.world.clock);
        // В гостях на сервере видна и своя роща, если у мира её нет.
        let own = self.shows_own_grove().then_some(&self.own_grove);
        self.sky.grow(&self.world, own, self.music.glow());
        let lang = self.lang;
        self.sky.sign(&self.world, |label| {
            let (lang, words) = match label {
                Label::Nick(nick) => (Default::default(), nick.into()),
                Label::World(title, 0) => (lang, lang.shown(title)),
                Label::World(title, cats) => {
                    (lang, format!("{} · {cats}", lang.shown(title)).into())
                }
            };
            let dots = text::dots(lang, &words).collect();
            (dots, text::width(&words, 1) - 1)
        });
        let Hour { ambient, phase, .. } = *self.sky.hour();
        let [.., night] = phase;
        let ambient = if self.indoors.is_some() {
            lamplight(ambient)
        } else {
            ambient
        };
        self.light.get_mut().turn(ambient, &self.gallery.backs);
        self.settle_telescope();
        self.settle_station();
        self.settle_finale();
        if self.editor_camera().is_none() && self.settle_room() {
            return;
        }
        let mut sketch = std::mem::take(&mut self.sketch);
        let mut behind = std::mem::take(&mut self.behind);
        let mut panes = std::mem::take(&mut self.panes);
        let mut shine = std::mem::take(&mut self.shine);
        let mut stones = std::mem::take(&mut self.stones);
        sketch.clear();
        behind.clear();
        panes.clear();
        shine.clear();
        let mut seams = std::mem::take(&mut self.seams);
        seams.clear();
        let mut done = |sketch: &canvas::Canvas, material| {
            seams.push((sketch.list.len(), material));
        };
        let (left, top) = self.corner();
        let frame = self.frame();
        let (right, bottom) = (frame.right().ceil() as i32, frame.bottom().ceil() as i32);
        let space = self.space();
        let across = left - CROWN.0..right + CROWN.0;
        let down = top..bottom + CROWN.1;
        let world = &self.world;
        let (biome, time) = (world.land.biome, world.clock.seconds);
        let show_volcano = world.land.volcano.is_some_and(|v| {
            let eye = self
                .editor_camera()
                .map_or(world.hero.position, |camera| camera.center());
            let gap = eye - world.eruption.mouth(v);
            gap.x.abs() < 130. * SIZE as f32 && gap.y.abs() < 90. * SIZE as f32
        });
        self.draw_burrowers(&mut behind);
        self.draw_street(&mut behind, -1, frame);
        self.draw_scenery(&mut behind);
        self.draw_lodge_house(&mut behind, frame);
        self.draw_lodge_windows(&mut panes, frame, 1. - f64::from(ambient.g));
        self.draw_letter_layer(&mut panes, Layer::Panes);
        if show_volcano {
            volcanic::smoke(&mut sketch, world);
        }
        self.draw_street(&mut sketch, 1, frame);
        done(&sketch, Material::Plain);
        if world.clock.is_night() {
            self.draw_lit_windows(&mut sketch, frame);
        }
        done(&sketch, Material::Lit);
        let bow = |x: f64| self.wave.as_ref().map_or(0., |wave| wave.bow(x));
        // Деревья, с которых свисают лианы, и на сколько точек выше обычного те начинаются.
        let mut rises: Vec<(usize, f64)> = Vec::new();
        for (number, plant) in world.plants.iter().enumerate() {
            let root = plant.root;
            let seen = across.contains(&(root.x as i32)) && down.contains(&(root.y as i32));
            if !plant.alive || !seen {
                continue;
            }
            let from = |edge: f64| edge - root.x();
            let (x, y) = cell_of(root.offset(0., 1.));
            let ground = shadow::ground(&space, x, y, 3)
                .map_or((0., 0.), |(start, end)| (from(start), from(end)));
            let petals = self.petals.get(number);
            let look = flora::Plant {
                kind: plant.kind,
                dna: plant.dna,
                number,
                biome,
                stage: plant.stage(time),
                fruit: plant.fruit.into(),
                ground,
                sway: petals.map_or(0., flora::Petals::sway) + bow(root.x()),
                floats: plant.floats(),
                time: petals.map_or(0., flora::Petals::time),
            };
            sketch.move_to(root);
            let flora = &self.gallery.flora;
            let mut lianas = world.land.lianas.iter();
            match lianas.find(|liana| plant.anchor && liana.anchor == Some(number)) {
                Some(Liana { top, .. }) => {
                    let hook = Vec2::new((top.x * SIZE + SIZE / 2).into(), (top.y * SIZE).into());
                    rises.push((number, flora.hold(&mut sketch, &look, hook - root)));
                }
                None => flora.draw(&mut sketch, &look),
            }
            if let Some(squirrel) = self
                .squirrels
                .get(&number)
                .filter(|_| world.has_squirrel(number))
            {
                squirrel.draw(&mut sketch, look.sway);
            }
            if let Some(petals) = petals.filter(|_| plant.is_grown(time)) {
                petals.draw(&mut sketch);
            }
        }
        for grave in &world.graves {
            if frame.grow(SHADE).contains(grave.at.x, grave.at.y) {
                let stone = stones.of(grave, biome);
                graves::draw(&mut sketch, grave, &stone, time);
            }
        }
        done(&sketch, Material::Glowing);
        sketch.move_to(Vec2::default());
        for (number, liana) in world.land.lianas.iter().enumerate() {
            let x = liana.top.x * SIZE + SIZE / 2;
            let hangs = liana.top.y * SIZE..(liana.top.y + liana.len) * SIZE;
            if !across.contains(&x) || hangs.end < top || hangs.start > bottom {
                continue;
            }
            let rise = rises.iter().find(|(tree, _)| liana.anchor == Some(*tree));
            for (from, cells) in world.liana_runs(number) {
                let hook = Vec2::new(x.into(), ((liana.top.y + from) * SIZE).into());
                let rise = rise.filter(|_| from == 0).map_or(0., |(_, rise)| *rise);
                let flora = &self.gallery.flora;
                flora.vine(&mut sketch, hook, (rise, cells), number, time);
            }
        }
        self.draw_rocket(&mut sketch);
        self.draw_street(&mut sketch, 2, frame);
        self.draw_street(&mut sketch, 3, frame);
        let middle = |cell: i32| cell * SIZE + SIZE / 2;
        let around = frame.grow(crew::REACH);
        let is_seen = |&i: &usize| {
            let building = &world.buildings[i];
            let (x, y) = (middle(building.cell.x), middle(building.cell.y));
            // Работники, покупатели и заводной котик отходят от места, а почтовая ракета взлетает.
            if let Work::Place(_) | Work::Mail(_) | Work::Console(_) = building.work {
                return around.contains(x as f32, y as f32);
            }
            let (wide, tall) = match world.sign_at(building.cell) {
                Some(_) => SIGN,
                None => TALL,
            };
            (left - wide..right + wide).contains(&x) && (top - SIZE..bottom + tall).contains(&y)
        };
        let mut built: Vec<usize> = (0..world.buildings.len()).filter(is_seen).collect();
        built.sort_by_key(|&i| machines::layer(world.buildings[i].kind));
        let shiver = self.shiver();
        let place = |i: usize| {
            let cell = world.buildings[i].cell;
            let cell = (cell.x, cell.y);
            let at = Vec2::new(middle(cell.0).into(), middle(cell.1).into());
            let aside = shiver.filter(|&(gnawed, _)| gnawed == cell);
            (cell, at.offset(aside.map_or(0., |(_, aside)| aside), 0.))
        };
        sketch.move_to(Vec2::default());
        self.draw_critters(&mut sketch, frame);
        self.draw_goats(&mut sketch, frame);
        done(&sketch, Material::Plain);
        let street = &self.sights.street;
        street.draw_wishes(&mut sketch, frame, time, world.clock.is_night());
        done(&sketch, Material::Lit);
        let mut screens = None;
        for &i in &built {
            let (cell, at) = place(i);
            sketch.move_to(at);
            if let Some(statue) = world.statue(i) {
                if statue.level > 0 {
                    // Свой свет есть только у фигуры. Плита закрывает край лапок.
                    done(&sketch, Material::Glowing);
                    let left = world.beams.placed()[i].dir == 2;
                    self.draw_statue(&mut sketch, at, statue, left, ambient);
                    done(&sketch, Material::Lit);
                }
                Pen::new(&mut sketch, cell, time).statue(statue.level);
                continue;
            }
            // «Меньше глитча»: искра фитиля горит ровно.
            let steady = self.less_glitch && world.charge_at(i).is_some();
            let time = if steady { 0. } else { time };
            let cloth = match &world.buildings[i].work {
                Work::Pail(pail) => self.uniform(pail.owner),
                Work::Place(place) => self.uniform(place.owner),
                _ => None,
            };
            let mut pen = Pen::new(&mut sketch, cell, time)
                .for_phone(self.phone)
                .with_crew(cloth);
            pen.building_on(world, i, &self.gallery.album, &mut screens);
            pen.robot_eyes(world, i);
            balls::draw_score(&mut sketch, self.lang, &world.buildings[i].work);
            if world.buildings[i].kind == Machine::Scoreboard {
                self.draw_records(&mut sketch);
            }
            fair::draw_words(&mut sketch, self.lang, world, i);
        }
        self.draw_plaques(&mut sketch, frame);
        world.draw_piano_song(&mut sketch, &self.gallery.echo);
        done(&sketch, Material::Glowing);
        // Лапа, зайчик и Гость светятся сами: темнота их не гасит.
        world.draw_echo(&mut sketch, &self.gallery.echo, self.less_glitch);
        done(&sketch, Material::Lit);
        self.draw_overhead(&mut sketch, frame);
        self.draw_mark(&mut sketch, frame);
        done(&sketch, Material::Plain);
        self.draw_stage(&mut sketch, frame);
        done(&sketch, Material::Lit);
        self.draw_aerial(&mut sketch, frame);
        self.draw_lodge(&mut sketch, frame);
        self.draw_pal(&mut sketch, frame);
        self.draw_isles(&mut sketch, frame);
        self.draw_cradle(&mut sketch, frame);
        done(&sketch, Material::Plain);
        self.draw_lodge_fire(&mut sketch, frame);
        self.draw_letter_layer(&mut sketch, Layer::Lights);
        self.draw_letter_layer(&mut sketch, Layer::Front);
        self.draw_cradle_lights(&mut sketch, frame);
        // Поют и в темноте: нотки видно и ночью.
        self.draw_sung(&mut sketch, frame);
        done(&sketch, Material::Lit);
        self.draw_guest(&mut sketch, frame);
        // Житель стоит перед меткой своей станции: иначе она закрыла бы ему мордочку.
        self.draw_props(&mut sketch);
        self.draw_folk(&mut sketch, frame);
        self.draw_resident(&mut sketch, frame);
        self.draw_giant(&mut sketch, frame);
        self.draw_neighbour(&mut sketch, frame);
        self.draw_strange(&mut sketch);
        for drop in &world.drops.list {
            // Под конец срока вещь мигает.
            let fades = drop.is_fading() && (drop.age * 8.) as i64 % 2 == 0;
            sketch.move_to(drop.position);
            let Stack { item, count, .. } = drop.stack;
            let alpha = if fades { 0.4 } else { 0.95 };
            match drop.pin {
                Some(cell) => self.gallery.pins.draw(&mut sketch, cell, alpha),
                None => self.gallery.draw_thing(&mut sketch, item, count, alpha),
            }
            if world.is_kept(drop) {
                draw_lock(&mut sketch);
            }
        }
        for sack in &world.loot {
            sketch.move_to(sack.drop.position);
            self.gallery.draw_sack(&mut sketch, sack.drop.stack.item);
        }
        sketch.move_to(Vec2::default());
        self.draw_wilds(&mut sketch, frame);
        done(&sketch, Material::Plain);
        self.draw_wild_spots(&mut sketch, frame);
        done(&sketch, Material::Lit);
        let plumed = self.plumed();
        if !plumed.is_empty() {
            done(&sketch, Material::Plain);
            for cat in plumed {
                self.draw_plumed(&mut sketch, &cat);
            }
            done(&sketch, Material::Lit);
        }
        self.draw_kitten(&mut sketch, frame, true);
        self.draw_friends(&mut sketch, frame, false);
        done(&sketch, Material::Plain);
        // На крыше почты светло, как на сцене, — и тому, кто забрался к друзьям, тоже.
        self.draw_friends(&mut sketch, frame, true);
        done(&sketch, Material::Lit);
        let pose = self.draw_hero(&mut sketch, &mut done);
        // На сцене письма светло и ночью: котик там главный.
        if world.hero.is_perched() || world.is_letter() {
            self.draw_letter_layer(&mut sketch, Layer::Hand);
            done(&sketch, Material::Lit);
        }
        self.draw_kitten(&mut sketch, frame, false);
        let near = frame.grow(SHADE);
        for shade in &world.phantoms {
            let at = shade.position;
            if near.contains(at.x, at.y) {
                // Дослушавшие песню тают, а лазутчик — когда уходит.
                let haze = if shade.is_spy() {
                    shade.haze()
                } else {
                    world.listeners()
                };
                sketch.move_to(Vec2::default());
                sketch.faded(haze, |sketch| {
                    shades::ground(sketch, &space, shade.kind, at, shade.on_ground);
                });
                sketch.move_to(at);
                let mask = self.masked(shade);
                let shown = Shade {
                    called: world.roll_call > 0.,
                    listens: world.song_at().is_some(),
                    ..shade.shade()
                };
                let own = (self.look, Some(self.own_sewn()));
                let (look, sewn) = mask.map_or(own, |(_, look, sewn)| (look, sewn));
                sketch.faded(haze, |sketch| {
                    let hero = (look, &pose, sewn.map(Sewn::embroidery));
                    shades::draw_with_calm(sketch, &shown, biome, hero, self.less_glitch);
                });
                if mask.is_none() && shade.kind == Shadow::Doppel {
                    // Двойник притворяется одним из котиков посёлка.
                    let lore = &world.land.lore;
                    let name = lore.crew[lore.impostor].full_name_in(self.lang.tongue());
                    let left = -text::width(&name, 1) / 2;
                    text::write_in(&mut sketch, self.lang, (left, -24), &name, NAME);
                }
            }
        }
        self.draw_twin(&mut sketch, frame, &pose);
        self.draw_ninjas(&mut sketch, frame);
        self.draw_cabin_fronts(&mut sketch, frame);
        self.draw_stars(&mut sketch);
        self.draw_flasks(&mut sketch, frame);
        self.draw_balls(&mut sketch, frame);
        let tags = self.draw_tags(&mut sketch, frame);
        done(&sketch, Material::Plain);
        self.draw_dents(&mut sketch, &tags);
        self.draw_birds(&mut sketch, frame);
        self.draw_rainbow_cat(&mut sketch, &mut shine);
        self.draw_squirrel_marks(&mut shine, frame);
        let marked = |shade: &&Phantom| shade.stolen() > 0 || shade.is_spy();
        for shade in world.phantoms.iter().filter(marked) {
            if near.contains(shade.position.x, shade.position.y) {
                sketch.move_to(shade.position);
                let lang = self.lang;
                sketch.faded(shade.haze(), |sketch| fair::draw_signs(sketch, lang, shade));
            }
        }
        for &i in &built {
            if let Work::Console(_) = world.buildings[i].work {
                let (cell, at) = place(i);
                sketch.move_to(at);
                Pen::new(&mut sketch, cell, time).robot_sign(world, i);
            }
        }
        done(&sketch, Material::Lit);
        self.draw_ninja_eyes(&mut sketch, frame);
        self.draw_twin_light(&mut sketch, frame, &pose);
        for &i in &built {
            if world.buildings[i].kind == Machine::CatBed {
                let (cell, at) = place(i);
                sketch.move_to(at);
                Pen::new(&mut sketch, cell, time).cat_bed_front();
            }
        }
        sketch.move_to(Vec2::default());
        let tile = |x: i32, y: i32| world.cells.tile(x, y);
        glow::glows(&mut sketch, &world.lights, tile, night, frame);
        self.sparks.draw(&mut sketch, world, frame);
        self.draw_voices(&mut sketch);
        if show_volcano {
            volcanic::fire(&mut sketch, world, self.less_glitch);
        }
        for &i in &built {
            if let Some(statue) = world.statue(i).filter(|s| s.flash > 0.) {
                let (cell, at) = place(i);
                let left = world.beams.placed()[i].dir == 2;
                sketch.aside(at, |sketch| {
                    Pen::new(sketch, cell, time).statue_sparkles(statue.level, left, statue.flash);
                });
            }
        }
        let solid = |[x, y]: [i32; 2]| space.def(x, y).solid;
        let view =
            [(left, top), (right, bottom)].map(|(x, y)| [x.div_euclid(SIZE), y.div_euclid(SIZE)]);
        let zoom = self.editor_camera().map_or(ZOOM, |camera| camera.zoom());
        machines::rays(&mut sketch, &mut shine, &world.beams, solid, view, zoom);
        if self.color_marks {
            self.beads.draw(&mut sketch, &world.beams, view);
            for &i in &built {
                let building = &world.buildings[i];
                let cell = [building.cell.x, building.cell.y];
                marks::machine(
                    &mut sketch,
                    cell,
                    &world.beams.placed()[i].device,
                    &building.work,
                );
            }
        }
        if self.editor_camera().is_none() {
            self.draw_zones(&mut sketch);
        }
        done(&sketch, Material::Glowing);
        self.atoms.draw(&mut sketch, frame, self.less_glitch);
        // Конверт прыгает над терминалом, а говорят рядом: облачка ложатся поверх него.
        self.draw_letters(&mut sketch, frame);
        self.draw_splash(&mut sketch, frame);
        self.draw_nicks(&mut sketch, frame);
        self.draw_speech(&mut sketch, Some(&mut shine), frame);
        self.draw_neighbour_speech(&mut sketch, frame);
        self.draw_aerial_speech(&mut sketch, frame);
        self.draw_lodge_speech(&mut sketch, frame);
        self.draw_letter_speech(&mut sketch, frame);
        let pal = self.world.pal.as_ref();
        let is_seen = pal.is_some_and(|pal| !self.is_fogged(pal.body()));
        self.draw_pal_speech(if is_seen { &mut shine } else { &mut sketch }, frame);
        self.draw_cradle_speech(&mut sketch, frame);
        self.draw_guest_speech(&mut sketch, frame);
        self.draw_wisp_speech(&mut sketch, frame);
        self.draw_twin_words(&mut sketch, frame);
        self.draw_tale_speech(&mut sketch, frame);
        self.draw_giant_words(&mut sketch, frame);
        self.draw_kitten_words(&mut sketch, frame);
        self.draw_resident_speech(&mut sketch, frame);
        self.draw_talks(&mut sketch, frame);
        self.draw_pins(&mut sketch, frame);
        self.draw_knock(&mut shine);
        self.draw_wave(&mut shine);
        self.world.draw_new_year(&mut shine, self.less_glitch);
        self.draw_aerial_lights(&mut shine, frame);
        self.draw_pal_lights(&mut shine, frame);
        self.draw_guest_lights(&mut shine, frame);
        if !world.hero.indoors {
            world.draw_tale_lights(&mut shine, self.less_glitch);
        }
        self.draw_seven(&mut sketch, &mut shine, frame);
        self.draw_lumin(&mut sketch, &mut shine, frame);
        if self.editor_camera().is_none() {
            self.draw_links(&mut sketch);
            self.draw_preview(&mut sketch);
        }
        done(&sketch, Material::Lit);
        if self.editor_camera().is_none() {
            self.draw_ghosts(&mut sketch, frame);
        }
        done(&sketch, Material::Plain);
        let mut flashes = std::mem::take(&mut self.flashes);
        flashes.clear();
        self.fireworks.draw(&mut flashes);
        if let Some(camera) = self.editor_camera() {
            for layer in [&mut behind, &mut sketch, &mut shine, &mut flashes] {
                editor::project(camera, &mut layer.list);
            }
        }
        self.flashes = flashes;
        (self.sketch, self.seams, self.tags) = (sketch, seams, tags.placed);
        (self.behind, self.panes, self.shine) = (behind, panes, shine);
        self.stones = stones;
    }

    /// Свой котик.
    pub(super) fn own_cat(&self) -> Shown<'_> {
        Shown {
            hero: &self.world.hero,
            gait: &self.gait,
            doze: &self.doze,
            reactions: &self.reactions,
            look: self.look,
            gear: Gear::of(&self.world),
        }
    }

    /// Котик с тенью и тем, на чём едет. Его позу повторяет двойник.
    pub(super) fn draw_hero(
        &self,
        sketch: &mut canvas::Canvas,
        done: impl FnMut(&canvas::Canvas, Material),
    ) -> Pose {
        let own = self.own_cat();
        if self.editor_camera().is_some() {
            return own.gait.pose(own.hero, Default::default());
        }
        self.draw_player(sketch, &own, Some(self.own_sewn().embroidery()), done)
    }

    pub(super) fn draw_player(
        &self,
        sketch: &mut canvas::Canvas,
        cat: &Shown,
        stitch: Option<cat::patch::Embroidery<'_>>,
        mut done: impl FnMut(&canvas::Canvas, Material),
    ) -> Pose {
        let (world, space) = (&self.world, self.space());
        let Shown { hero, doze, .. } = cat;
        let ride = Ride::new(&Stand::of(hero, &space), &world.catalog);
        let mut pose = Pose {
            work: cat.gear.works,
            ..cat.gait.pose(hero, ride.stance)
        };
        if let Some(facing) = world.sits_at_show(hero).filter(|_| !pose.work) {
            (pose.stance, pose.facing) = (Stance::Sit, facing);
        }
        if hero.is_dead() {
            return pose;
        }
        // Котик, который вот-вот вырастет из мышки, стоит на том же полу.
        let feet = hero.position.offset(0., hero.size().y() * 0.5);
        let at = feet.offset(0., -hero::SIZE.y() * 0.5);
        if !cat.is_plumed() && !self.draw_beast(sketch, cat) {
            if !ride.has_own_shadow() || doze.lie > 0. {
                shadow::draw(sketch, &space, feet, hero.on_ground, doze.shadow());
            }
            let (mood, outfit) = (cat.gait.mood(), Outfit::of(world.land.biome));
            let body = (*doze, &self.kit(cat, ride));
            nap::draw_stitched(
                sketch,
                at,
                body,
                cat.look,
                (&pose, &mood, &outfit),
                stitch,
                |canvas, lit| done(canvas, if lit { Material::Lit } else { Material::Plain }),
            );
            draw_dig(sketch, &cat.gear, at, cat::paw(&pose));
        }
        if let Some(answered) = cat.gear.lamp {
            nap::draw_lamp(sketch, at, (*doze, &ride), &pose, answered);
        }
        pose
    }

    /// Кадр целиком, без увеличения подробности.
    #[cfg(test)]
    pub fn draw(&self, canvas: &mut Canvas) {
        self.draw_land(canvas);
        self.draw_front(canvas);
    }

    /// Мир с помехами и погодой. Холст подробнее кадра в [`Scene::grain`] раз.
    pub fn draw_land(&self, canvas: &mut Canvas) {
        #[cfg(test)]
        if self.breaks.1.take() {
            panic!("проверка: рисунок сломался нарочно");
        }
        let grain = canvas.size.0 as f32 / self.shape.size.0 as f32;
        let field = self.field();
        if canvas.size == field {
            self.draw_world(canvas);
            self.swell(canvas);
        } else {
            let mut lens = self.lens.borrow_mut();
            lens.resize((field.0 * field.1) as usize, 0);
            let mut small = Canvas::new(&mut lens, field);
            small.lang = canvas.lang;
            self.draw_world(&mut small);
            self.swell(&mut small);
            canvas.stretch(&lens, field, self.scale() * f64::from(grain));
        }
        // Слой 9 в Godot, поверх мира и тумана. Погода и HUD на слое 10.
        if let Some(frame) = self.glitch_frame() {
            glitch::draw(canvas, frame, ZOOM as f32 / grain);
        }
        // Погода лежит на самом экране. При входе в дом она ещё немного видна.
        // UI.place_full(snow) в Godot. У окна 1280×720 кадр Rust 640×360.
        let scale = grain * self.shape.ui_scale / ZOOM as f32;
        let (w, h) = canvas.size;
        let size = Vec2 {
            x: w as f32 / scale,
            y: h as f32 / scale,
        };
        self.weather.draw(
            size,
            self.world.clock.daylight(),
            self.world.eruption.heat(),
            |rect, color| {
                canvas.particle(rect, color, scale);
            },
        );
    }

    /// Всё, что лежит на самом экране: плашки, окна и кнопки. Размер у них от приближения не зависит.
    pub fn draw_front(&self, canvas: &mut Canvas) {
        let editor = self.editor_camera();
        let mut light = self.light.borrow_mut();
        // Туман остался под ними.
        light.seen.clear();
        if editor.is_some() {
            self.draw_editor(canvas);
        } else if self.strip_top().is_none() && !self.has_finale() {
            self.draw_hud(canvas);
            self.draw_voyage(canvas, &mut light);
        }
        if self.schemes.is_some() || self.has_window() && !self.is_naming() {
            self.draw_window(canvas, &mut light);
        }
        if self.has_window() {
            self.draw_name(canvas);
        } else if editor.is_none() {
            if self.device == Device::Touch {
                self.draw_pad(canvas);
            }
            self.draw_editor_button(canvas);
        }
        self.draw_respite(canvas);
    }

    /// Мир точка в точку, без увеличения.
    fn draw_world(&self, canvas: &mut Canvas) {
        let editor = self.editor_camera();
        let corner = if editor.is_some() {
            (0, 0)
        } else {
            self.corner()
        };
        let mut light = self.light.borrow_mut();
        let outside = editor.is_some() || self.indoors.is_none();
        if let Some(camera) = editor {
            self.draw_editor_ground(canvas, &mut light, camera);
        } else if outside {
            light.seen = self.seen(corner);
            self.draw_ground(canvas, &mut light, corner);
        } else {
            light.seen.clear();
            canvas.veil(light.on(BACKDROP, Material::Plain));
        }
        let mut from = 0;
        for &(to, material) in &self.seams {
            canvas.play(&self.sketch.list[from..to], corner, &mut light, material);
            from = to;
        }
        if outside {
            self.draw_air(canvas, &mut light, corner);
        }
    }

    /// То, что поверх мира: салют, туман, свет сквозь него и названия домов.
    fn draw_air(&self, canvas: &mut Canvas, light: &mut Light, corner: (i32, i32)) {
        for flash in &self.flashes.list {
            if let Draw::Rect(rect, color) = flash {
                canvas.fill(*rect, bytes(*color), corner);
            }
        }
        if self.is_foggy() {
            let explored = &self.world.explored;
            let size = canvas.size;
            self.fog.draw(canvas.whole(), size, corner, explored);
        }
        canvas.play(&self.shine.list, corner, light, Material::Lit);
        if self.editor_camera().is_none() {
            self.draw_titles(canvas);
        }
    }

    /// В мастерской карта своя и видна целиком. В новом мире утро, и тумана в нём нет. А письмо — это сцена: искать на ней нечего.
    pub(super) fn is_foggy(&self) -> bool {
        let is_open = self.world.is_cradle() || self.world.is_letter();
        !self.world.clock.pace.is_workshop() && !is_open
    }

    /// Ряды клеток кадра: от какой до какой точки в них что-то видно сквозь туман.
    fn seen(&self, (left, top): (i32, i32)) -> Vec<Range<usize>> {
        let (wide, tall) = self.field();
        let columns = left / SIZE..=(left + wide - 1) / SIZE;
        let shown = |x: i32, y: i32| !self.is_foggy() || !fog::hides(&self.world.explored, x, y);
        let row = |y: i32| {
            let first = columns.clone().find(|&x| shown(x, y));
            let last = columns.clone().rfind(|&x| shown(x, y));
            let place = |x: i32| (x * SIZE - left).clamp(0, wide) as usize;
            first.map_or(0..0, |first| place(first)..place(last.unwrap_or(first) + 1))
        };
        (top / SIZE..=(top + tall - 1) / SIZE).map(row).collect()
    }

    /// Небо, задняя стена пещер, фоны, тайлы и декор. Между фонами и тайлами лежит то, что
    /// стоит за клетками, но бывает оно редко.
    fn draw_ground(&self, canvas: &mut Canvas, light: &mut Light, corner: (i32, i32)) {
        let behind = &self.behind.list;
        self.draw_sky(canvas, corner);
        if behind.is_empty() {
            self.draw_cells(canvas, light, corner, (true, true));
            return;
        }
        self.draw_cells(canvas, light, corner, (true, false));
        canvas.play(behind, corner, light, Material::Plain);
        canvas.play(&self.panes.list, corner, light, Material::Lit);
        self.draw_cells(canvas, light, corner, (false, true));
    }

    fn draw_sky(&self, canvas: &mut Canvas, (left, top): (i32, i32)) {
        let world = &self.world;
        let columns = left / SIZE..=(left + canvas.size.0 - 1) / SIZE;
        let walls = &world.walls[*columns.start() as usize..=*columns.end() as usize];
        // Небо видно до самого низкого столбца рельефа.
        let sky = (i32::from(walls.iter().copied().max().unwrap_or(0)) + 1) * SIZE - top;
        self.sky
            .draw(canvas.whole(), sky, (left, top), world.clock.seconds);
    }

    /// Клетки кадра: стена с фоном, тайл с декором или всё вместе. Того, что закроет туман,
    /// не рисуем.
    fn draw_cells(
        &self,
        canvas: &mut Canvas,
        light: &mut Light,
        (left, top): (i32, i32),
        (has_back, has_front): (bool, bool),
    ) {
        let world = &self.world;
        let decor = Decor::new(&world.land, world.cells.tiles(), &self.view);
        let (wide, tall) = canvas.size;
        let columns = left / SIZE..=(left + wide - 1) / SIZE;
        for y in top / SIZE..=(top + tall - 1) / SIZE {
            for x in columns.clone() {
                if self.is_foggy() && fog::hides(&world.explored, x, y) {
                    continue;
                }
                let at = (x * SIZE - left, y * SIZE - top);
                self.draw_tile_layers(
                    light,
                    &decor,
                    (x, y),
                    (has_back, has_front),
                    |dots, solid| {
                        canvas.block(dots, solid, at);
                    },
                );
            }
        }
    }

    /// Общий порядок слоёв клетки. В редакторе меняется только вывод готовой картинки.
    fn draw_tile_layers(
        &self,
        light: &mut Light,
        decor: &Decor<'_>,
        (x, y): (i32, i32),
        (has_back, has_front): (bool, bool),
        mut block: impl FnMut(&[u32; 256], bool),
    ) {
        let atlas = &self.gallery.tiles;
        let world = &self.world;
        let (column, row) = (x as usize, y as usize);
        // Клетку, до которой ещё не добежал фронт взрыва, показываем прежней.
        let slot = self.atoms.slot(x, y);
        let slot = slot.unwrap_or_else(|| self.view.slot(atlas, &world.cells, column, row));
        light.light_up(atlas, slot);
        let front = light.tiles.get(slot);
        if has_back && !front.is_some_and(|tile| tile.solid) {
            if y > i32::from(world.walls[column]) {
                let wall = self.sky.wall((x, y), self.view.depth_at(column, row));
                block(&wall, true);
            }
            let back = usize::from(world.backs[row * terrain::WIDTH + column]);
            if let Some(back) = back.checked_sub(1).and_then(|code| light.backs.get(code)) {
                block(&back.dots, back.solid);
            }
        }
        if !has_front {
            return;
        }
        if let Some(front) = front {
            block(&front.dots, front.solid);
        }
        if let Some(picture) = decor.at(column, row) {
            let slot = self.gallery.decor + picture as u16;
            light.light_up(atlas, slot);
            if let Some(tile) = light.tiles.get(slot) {
                block(&tile.dots, false);
            }
        }
    }
}

/// Видеокарта красит точку, если её середина внутри фигуры.
fn edge(place: f32, corner: i32) -> i32 {
    (place - 0.5).ceil() as i32 - corner
}

/// Непрозрачность 0..=255 в долях `blend`.
fn share(alpha: u8) -> i32 {
    (i32::from(alpha) * 256 + 127) / 255
}

/// Кладёт готовую точку 0xAARRGGBB поверх кадра.
pub(super) fn lay(below: &mut u32, dot: u32) {
    match (dot >> 24) as u8 {
        0 => (),
        255 => *below = dot,
        alpha => *below = 0xff000000 | blend(*below, dot, share(alpha)),
    }
}

/// Кладёт цвет с непрозрачностью поверх точки кадра.
fn dab(below: &mut u32, [r, g, b, a]: [u8; 4]) {
    let ink = u32::from_be_bytes([0, r, g, b]);
    *below = 0xff000000 | blend(*below, ink, share(a));
}

/// То же, что `blend`, но доля уже от 0 до 256: такие точки считаются пачками.
fn mix(below: u32, ink: u32, share: u32) -> u32 {
    let pair = |mask| (((below & mask) * (256 - share) + (ink & mask) * share) >> 8) & mask;
    pair(0x00ff_00ff) | pair(0x0000_ff00)
}

/// Та же функция, но на вопрос, который только что задавали, она отвечает по памяти: у фигуры цвет один, а в
/// картинке соседние точки чаще всего одинаковы.
fn remembering<A: Copy + PartialEq, B: Copy>(answer: impl Fn(A) -> B) -> impl Fn(A) -> B {
    let last = std::cell::Cell::new(None);
    move |question| match last.get() {
        Some((asked, known)) if asked == question => known,
        _ => {
            let new = answer(question);
            last.set(Some((question, new)));
            new
        }
    }
}

/// Точка картинки, умноженная на оттенок.
fn tinted(dot: [u8; 4], tint: [u8; 4]) -> [u8; 4] {
    std::array::from_fn(|i| (u16::from(dot[i]) * u16::from(tint[i]) / 255) as u8)
}

pub(super) fn bytes(color: Rgba) -> [u8; 4] {
    [color.r, color.g, color.b, color.a].map(|part| (part * 255.).round() as u8)
}

impl Canvas<'_> {
    /// Картинка клетки поверх кадра. Непрозрачная ложится рядами целиком.
    fn block(&mut self, dots: &[u32; 256], solid: bool, (x, y): (i32, i32)) {
        let across = x.max(0)..(x + SIZE).min(self.size.0);
        for v in y.max(0)..(y + SIZE).min(self.size.1) {
            let row = &dots[((v - y) * SIZE) as usize..][..SIZE as usize];
            let row = &row[(across.start - x) as usize..(across.end - x) as usize];
            let line = &mut self.row(v)[across.start as usize..across.end as usize];
            if solid {
                match (line.as_mut_array::<{ SIZE as usize }>(), row.as_array()) {
                    // Клетка целиком в кадре: известное число точек процессор кладёт сразу.
                    (Some(line), Some(row)) => *line = *row,
                    _ => line.copy_from_slice(row),
                }
                continue;
            }
            for (below, &dot) in line.iter_mut().zip(row) {
                lay(below, dot);
            }
        }
    }

    /// Кусок большой картинки точка в точку: угол куска и его размер. `(x, y)` — его место в кадре.
    fn painted(
        &mut self,
        picture: &Painted,
        (x, y): (i32, i32),
        [left, top, wide, tall]: [i32; 4],
    ) {
        let across = x.max(0)..(x + wide).min(self.size.0);
        if across.is_empty() {
            return;
        }
        for v in y.max(0)..(y + tall).min(self.size.1) {
            let line = &mut self.row(v)[across.start as usize..across.end as usize];
            picture.lay(top + v - y, left + across.start - x, line);
        }
    }

    /// Команды холста в точках мира. `corner` — левый верхний угол кадра.
    pub(super) fn play(
        &mut self,
        list: &[Draw],
        corner: (i32, i32),
        light: &mut Light,
        material: Material,
    ) {
        for draw in list {
            match draw {
                Draw::Rect(rect, color) => {
                    self.fill(*rect, light.on(bytes(*color), material), corner);
                }
                Draw::Picture {
                    image,
                    to,
                    from,
                    tint,
                } => {
                    if let Some(piece) = draw.piece().filter(|_| *tint == Rgba::WHITE) {
                        if let Some(picture) = light.picture(image, material) {
                            let at = (edge(to.x, corner.0), edge(to.y, corner.1));
                            self.painted(picture, at, piece);
                            continue;
                        }
                    }
                    let tint = bytes(*tint);
                    let ink = remembering(|dot| light.on(tinted(dot, tint), material));
                    self.stamp(image, *to, *from, corner, ink);
                }
                Draw::Line {
                    from,
                    to,
                    width,
                    color,
                } if from.x == to.x || from.y == to.y => {
                    // Прямая линия — тот же прямоугольник, он ложится рядами целиком.
                    let (x, y) = (from.x.min(to.x), from.y.min(to.y));
                    let (dx, dy) = ((to.x - from.x).abs(), (to.y - from.y).abs());
                    let rect = if dy == 0. {
                        Rect::new(x, y - width / 2., dx, *width)
                    } else {
                        Rect::new(x - width / 2., y, *width, dy)
                    };
                    self.fill(rect, light.on(bytes(*color), material), corner);
                }
                Draw::Glow(rect, color) => self.halo(*rect, *color, corner, light),
                Draw::Cone(corners, color) => {
                    let color = light.tint(*color, material);
                    self.shape(&Draw::Cone(*corners, color), corner, bytes);
                }
                Draw::Blob(points, color) => {
                    self.blob(points, light.on(bytes(*color), material), corner);
                }
                _ => {
                    let lit = remembering(|color| light.on(bytes(color), material));
                    self.shape(draw, corner, lit);
                }
            }
        }
    }

    /// Ореол: круг одного цвета, к краю он гаснет. Ночь его не темнит. Там, где клетку закроет
    /// туман, не рисуем.
    fn halo(&mut self, rect: Rect, color: Rgba, (left, top): (i32, i32), light: &mut Light) {
        let [r, g, b, _] = bytes(glow::warm(color));
        let ink = u32::from_be_bytes([0, r, g, b]);
        let first = (edge(rect.x, 0), edge(rect.y, 0));
        let size = (
            edge(rect.right(), 0) - first.0,
            edge(rect.bottom(), 0) - first.1,
        );
        let (x, y) = (first.0 - left, first.1 - top);
        if x >= self.size.0 || y >= self.size.1 || x + size.0 <= 0 || y + size.1 <= 0 {
            return;
        }
        let halo = light.halos.of(rect, color.a, first, size);
        for (v, (first, shares)) in (y..self.size.1).zip(halo.rows()) {
            if v < 0 {
                continue;
            }
            let start = x + first as i32;
            let (mut from, mut to) = (start.max(0), (start + shares.len() as i32).min(self.size.0));
            let row_of = (v + top) / SIZE - top / SIZE;
            if let Some(seen) = light.seen.get(row_of as usize) {
                (from, to) = (from.max(seen.start as i32), to.min(seen.end as i32));
            }
            if from >= to {
                continue;
            }
            let line = &mut self.row(v)[from as usize..to as usize];
            for (below, &share) in line.iter_mut().zip(&shares[(from - start) as usize..]) {
                *below = 0xff000000 | mix(*below, ink, share.into());
            }
        }
    }

    /// Штрих поверх мира в координатах кадра, без освещения и тумана.
    pub(super) fn hud_line(&mut self, from: (i32, i32), to: (i32, i32), width: f32, color: Rgba) {
        self.over(&Draw::Line {
            from: Vec2::new(from.0.into(), from.1.into()),
            to: Vec2::new(to.0.into(), to.1.into()),
            width,
            color,
        });
    }

    /// Фигура поверх мира, тоже в координатах кадра.
    pub(super) fn over(&mut self, shape: &Draw) {
        self.shape(shape, (0, 0), bytes);
    }

    /// Рисунок из прямоугольников и линий в окне или в меню: ни света, ни тумана там нет.
    pub(crate) fn sketch(&mut self, list: &[Draw]) {
        for draw in list {
            match draw {
                Draw::Rect(rect, color) => self.fill(*rect, bytes(*color), (0, 0)),
                _ => self.shape(draw, (0, 0), bytes),
            }
        }
    }

    /// Многоугольник рядами: край пересекает ряд, и между парой пересечений — заливка.
    fn blob(&mut self, points: &[Vec2], [r, g, b, a]: [u8; 4], (left, top): (i32, i32)) {
        let ink = u32::from_be_bytes([0, r, g, b]);
        let line = |y: f32| edge(y, top).clamp(0, self.size.1);
        let heights = points.iter().map(|point| point.y);
        let rows = line(heights.clone().fold(f32::INFINITY, f32::min))
            ..line(heights.fold(f32::NEG_INFINITY, f32::max));
        let next = points.iter().cycle().skip(1);
        let sides: Vec<_> = points.iter().zip(next).collect();
        let mut cuts = Vec::new();
        for v in rows {
            let y = (v + top) as f32 + 0.5;
            let crossed = sides.iter().filter(|(a, b)| (a.y > y) != (b.y > y));
            cuts.clear();
            cuts.extend(crossed.map(|(a, b)| a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)));
            cuts.sort_unstable_by(f32::total_cmp);
            for cut in cuts.as_chunks::<2>().0 {
                let [from, to] = cut.map(|x| edge(x, left).clamp(0, self.size.0) as usize);
                for dot in &mut self.row(v)[from..to] {
                    *dot = 0xff000000 | blend(*dot, ink, share(a));
                }
            }
        }
    }

    /// Линия, круг, треугольник: точку красим, если внутри её середина. Они выпуклые и одного цвета, поэтому в ряду хватит найти
    /// края, а между ними красить, не глядя.
    fn shape(&mut self, draw: &Draw, (left, top): (i32, i32), lit: impl Fn(Rgba) -> [u8; 4]) {
        let middle = |place: i32| place as f32 + 0.5;
        let even = match draw {
            Draw::Line { color, .. } | Draw::Circle { color, .. } | Draw::Triangle(_, color) => {
                Some(lit(*color))
            }
            _ => None,
        };
        let area = draw.bounds();
        let (first, last) = (
            edge(area.x, left).max(0),
            edge(area.right(), left).min(self.size.0),
        );
        for v in edge(area.y, top).max(0)..edge(area.bottom(), top).min(self.size.1) {
            let y = middle(v + top);
            let (from, to) = draw.reach(y);
            let line = self.row(v);
            let mut across = edge(from, left).max(first)..edge(to, left).min(last);
            let Some([r, g, b, a]) = even else {
                for u in across {
                    if let Some(ink) = draw.ink(middle(u + left), y) {
                        dab(&mut line[u as usize], lit(ink));
                    }
                }
                continue;
            };
            let is_in = |u: &i32| draw.ink(middle(u + left), y).is_some();
            let Some(start) = across.find(is_in) else {
                continue;
            };
            let end = across.rfind(is_in).unwrap_or(start);
            let dots = &mut line[start as usize..=end as usize];
            let ink = u32::from_be_bytes([0, r, g, b]);
            if a == 255 {
                dots.fill(0xff000000 | ink);
                continue;
            }
            for dot in dots {
                *dot = 0xff000000 | blend(*dot, ink, share(a));
            }
        }
    }

    pub(super) fn fill(&mut self, rect: Rect, [r, g, b, a]: [u8; 4], (left, top): (i32, i32)) {
        let (x, right) = (edge(rect.x, left), edge(rect.right(), left));
        let (y, bottom) = (edge(rect.y, top), edge(rect.bottom(), top));
        let ink = u32::from_be_bytes([0, r, g, b]);
        if a == 255 {
            self.rect(x, y, right - x, bottom - y, ink);
            return;
        }
        let across = x.max(0)..right.min(self.size.0);
        if across.is_empty() {
            return;
        }
        for v in y.max(0)..bottom.min(self.size.1) {
            for dot in &mut self.row(v)[across.start as usize..across.end as usize] {
                *dot = 0xff000000 | blend(*dot, ink, share(a));
            }
        }
    }

    /// Хвоинка в одну точку Godot может занимать полточки кадра.
    /// Учитываем покрытую площадь, чтобы при движении она не мигала.
    fn particle(&mut self, rect: Rect, color: Rgba, scale: f32) {
        let (left, top) = (rect.x * scale, rect.y * scale);
        let (right, bottom) = (rect.right() * scale, rect.bottom() * scale);
        let [r, g, b, _] = bytes(color);
        let ink = u32::from_be_bytes([0, r, g, b]);
        let across = (left.floor() as i32).max(0)..(right.ceil() as i32).min(self.size.0);
        for y in (top.floor() as i32).max(0)..(bottom.ceil() as i32).min(self.size.1) {
            let h = bottom.min(y as f32 + 1.) - top.max(y as f32);
            let row = self.row(y);
            for x in across.clone() {
                let w = right.min(x as f32 + 1.) - left.max(x as f32);
                let a = (color.a * w * h * 256.).round() as i32;
                let dot = &mut row[x as usize];
                *dot = 0xff000000 | blend(*dot, ink, a);
            }
        }
    }

    /// Кусок картинки без сглаживания, цвет умножается на оттенок.
    pub(super) fn picture(
        &mut self,
        image: &Image,
        to: Rect,
        from: Rect,
        tint: [u8; 4],
        corner: (i32, i32),
    ) {
        self.stamp(image, to, from, corner, |dot| tinted(dot, tint));
    }

    /// Кусок картинки одним цветом: силуэт.
    pub(super) fn silhouette(&mut self, image: &Image, to: Rect, from: Rect, color: u32) {
        let [_, r, g, b] = color.to_be_bytes();
        self.stamp(image, to, from, (0, 0), |dot| [r, g, b, dot[3]]);
    }

    /// Кусок картинки, каждую точку которого перекрашивает `ink`.
    fn stamp(
        &mut self,
        image: &Image,
        to: Rect,
        from: Rect,
        (left, top): (i32, i32),
        ink: impl Fn([u8; 4]) -> [u8; 4],
    ) {
        let texel = |place: i32, to: f32, from: f32, scale: f32| {
            (from + (place as f32 + 0.5 - to) * scale) as i32
        };
        let (wide, tall) = (from.w / to.w, from.h / to.h);
        let across = edge(to.x, left).max(0)..edge(to.right(), left).min(self.size.0);
        if across.is_empty() {
            return;
        }
        // Дробный масштаб иногда округляет последнюю точку до самой границы картинки.
        let column = |u: i32| texel(u + left, to.x, from.x, wide).min(image.width - 1);
        let columns: Vec<_> = across.clone().map(column).collect();
        for v in edge(to.y, top).max(0)..edge(to.bottom(), top).min(self.size.1) {
            let row = texel(v + top, to.y, from.y, tall).min(image.height - 1) * image.width;
            let line = &mut self.row(v)[across.start as usize..];
            for (below, &column) in line.iter_mut().zip(&columns) {
                let dot = image.pixels[(row + column) as usize];
                if dot[3] != 0 {
                    dab(below, ink(dot));
                }
            }
        }
    }
}

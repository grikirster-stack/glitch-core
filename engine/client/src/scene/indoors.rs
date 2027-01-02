//! Комната на экране: домик или кабина котолёта поверх мира, хозяин и слова о том, что сделает E.
//! Правила — engine/src/world/indoors.rs, рисунки — engine/src/interior.rs и engine/src/cabin.rs.
use super::{light::Material, Scene};
use crate::screen::Device;
use mur_glitch_core::{
    cabin::{Flash, Interior},
    catalog::Rgba,
    interior::Home,
    math::Vec2,
    room::{Room, Thing},
    world::{Deed, GameWorld},
};

/// Мира за стенами комнаты не видно.
pub(super) const BACKDROP: [u8; 4] = [0x12, 0x0c, 0x16, 0xff];

/// Ночью в домике и в кабине горит лампа: с телефона в темноте не найти ни карты, ни красной кнопки. За окнами при
/// этом ночь. В Godot внутри темно, как на улице.
pub(super) fn lamplight(sky: Rgba) -> Rgba {
    Rgba {
        r: sky.r.max(0.94),
        g: sky.g.max(0.84),
        b: sky.b.max(0.68),
        ..sky
    }
}

/// Комната, в которой котик, вместе с вещами, которые ещё отзываются на лапу.
pub(super) enum Indoors {
    Cabin(Interior, Vec<Flash>),
    Home(Box<Home>),
}

impl Indoors {
    fn new(world: &GameWorld, room: &Room) -> Self {
        match world.visited() {
            Some(house) => Self::Home(Box::new(Home::new(house, world.land.biome, room))),
            None => Self::Cabin(Interior::new(room), Vec::new()),
        }
    }

    fn step(&mut self) {
        match self {
            Self::Cabin(_, flashes) => flashes.retain_mut(Flash::step),
            Self::Home(home) => home.step(),
        }
    }

    fn touch(&mut self, room: &Room, thing: &Thing, works: bool) {
        match self {
            Self::Cabin(_, flashes) => flashes.extend(Flash::new(room, thing)),
            Self::Home(home) => home.touch(thing, works),
        }
    }
}

/// Вещи стоят вплотную, и с клавиатуры E берёт ближнюю, а мышью показывают любую, до которой достаёт лапа. Решает
/// то, чем игрок пользовался последним: повёл мышью — вещь под ней, пошёл — ближняя. Иначе мышь, забытая посреди
/// экрана, не выпускала бы котика из домика.
#[derive(Default)]
pub(super) struct Mouse {
    leads: bool,
    walks: bool,
}

impl Mouse {
    pub(super) fn point(&mut self) {
        self.leads = true;
    }

    pub(super) fn walk(&mut self, walks: bool) {
        self.leads &= !walks || self.walks;
        self.walks = walks;
    }
}

impl Scene {
    /// Куда в комнате показывает мышь, если E сейчас за ней.
    pub(super) fn shown_indoors(&self) -> Option<Vec2> {
        let leads = self.device == Device::Keys && self.mouse.leads;
        (leads && self.indoors.is_some()).then(|| self.aimed())
    }

    /// Котик вошёл, вышел или тронул вещь. За порогом другая карта, и камера встаёт на место сразу.
    pub(super) fn step_room(&mut self) {
        let room = self.world.room();
        if room.is_some() != self.indoors.is_some() {
            self.indoors = room.map(|room| Indoors::new(&self.world, room));
            self.camera = self.aim();
            self.mouse = Mouse::default();
        }
        if self.zoom.is_landing && self.indoors.is_none() {
            self.show_city();
        }
        let (Some(room), Some(indoors)) = (self.world.room(), &mut self.indoors) else {
            return;
        };
        indoors.step();
        if let Some((thing, works)) = self.world.handled {
            self.touched = true;
            indoors.touch(room, &thing, works);
        }
    }

    /// Кадр в комнате: стены, вещи, хозяин и котик. `false` — он на улице.
    pub(super) fn settle_room(&mut self) -> bool {
        let (Some(room), Some(indoors)) = (self.world.room(), &self.indoors) else {
            return false;
        };
        let mut sketch = std::mem::take(&mut self.sketch);
        sketch.clear();
        sketch.move_to(room.corner);
        match indoors {
            Indoors::Cabin(interior, flashes) => {
                let mut dials = self.world.dials();
                let stacks = self.world.voyage.hold_of(self.world.uid).iter();
                let icons = stacks.map(|stack| self.gallery.album.icon(stack.item).clone());
                dials.hold = icons.collect();
                if self.less_glitch {
                    dials.time = 0.;
                }
                interior.draw(&mut sketch, &dials, flashes);
            }
            Indoors::Home(home) => {
                let (clock, errand) = (&self.world.clock, self.world.errand());
                home.draw(&mut sketch, clock, errand, &self.gallery.album);
            }
        }
        sketch.move_to(Vec2::default());
        let frame = self.frame();
        self.draw_folk(&mut sketch, frame);
        self.draw_friends(&mut sketch, frame, false);
        let mut seams = Vec::new();
        self.draw_hero(&mut sketch, |s, layer| seams.push((s.list.len(), layer)));
        let plain = sketch.list.len();
        self.draw_nicks(&mut sketch, frame);
        self.draw_speech(&mut sketch, None, frame);
        self.draw_talks(&mut sketch, frame);
        let lit = sketch.list.len();
        seams.extend([(plain, Material::Plain), (lit, Material::Lit)]);
        self.seams = seams;
        self.sketch = sketch;
        true
    }

    /// Дверь рядом, а внутри — вещь, лесенка или выход: что с ними сделает E.
    pub(super) fn room_words(&self) -> Option<String> {
        const LADDER: &str = "W / S";
        let words = if let Some(at) = self.shown_indoors() {
            self.world.room_words_under(at)?
        } else if self.indoors.is_some() {
            self.world.room_words()?
        } else if self.target()?.deed == Deed::Enter {
            self.world.door_words()
        } else {
            return None;
        };
        Some(if self.by_touch() && words.starts_with(LADDER) {
            words.replace(LADDER, "Джойстик вверх и вниз")
        } else {
            words.replace("[E]", "E")
        })
    }
}

#[cfg(test)]
pub(super) mod tests {
    use super::{
        super::{
            rocket::tests::{launchpad, live, PLAYER},
            Press,
        },
        *,
    };
    use crate::{render::Canvas, scene::paint::Gallery, screen::Device, Action};
    use mur_glitch_core::{
        cat::Look,
        catalog::Item,
        room::{Fixture, Shop},
        terrain::Biome,
        world::Card,
        worldgen::house::Kind,
    };
    use std::rc::Rc;

    /// Котик на улице у двери такого дома.
    pub(in crate::scene) fn by_the_door(biome: Biome, kind: Kind) -> Scene {
        let world = GameWorld::new(31337, biome, PLAYER);
        let mut houses = world.land.houses.iter();
        let lot = houses.find(|lot| lot.house.kind == kind).unwrap();
        let door = f64::from(lot.cell.x * 16) + lot.house.door + 11.;
        let place = (door as i32 / 16, lot.cell.y - 1);
        let mut scene = Scene::new(Rc::new(Gallery::new()), world, Look(0), Some(place));
        scene.world.hero.position.x = door as f32;
        scene.world.clock.time = 0.4;
        live(&mut scene, 0.3);
        scene
    }

    /// Котик в комнате подошёл к вещи.
    pub(in crate::scene) fn approach(scene: &mut Scene, kind: Fixture) {
        let room = scene.world.room().unwrap();
        let thing = room.things.iter().find(|thing| thing.kind == kind);
        scene.world.hero.position = room.corner + room.middle(thing.unwrap());
        live(scene, 0.1);
    }

    /// Заправленный котолёт, котик у дверцы, и ночь ему не грозит.
    fn beside_the_hatch() -> Scene {
        let mut scene = launchpad();
        let rocket = scene.world.voyage.rocket.as_mut().unwrap();
        rocket.fuel = 1.;
        let door = Room::cabin(rocket.cell, false).threshold();
        scene.world.hero.position = door;
        scene.world.clock.time = 0.3;
        live(&mut scene, 0.1);
        scene
    }

    fn plate(scene: &Scene) -> String {
        let (lines, is_button) = scene.plate_words().unwrap();
        assert!(is_button);
        lines.join("\n")
    }

    fn press(scene: &mut Scene, key: Action, seconds: f64) {
        for _ in 0..(seconds * 60.) as usize {
            scene.step(|action| action == key, Press::default());
        }
        live(scene, 0.05);
    }

    fn frame(scene: &mut Scene) -> Vec<u32> {
        scene.settle();
        let (wide, tall) = scene.shape.size;
        let mut pixels = vec![0; (wide * tall) as usize];
        scene.draw(&mut Canvas::new(&mut pixels, (wide, tall)));
        pixels
    }

    #[test]
    fn red_button_carries_the_cat_to_a_fresh_land() {
        let mut scene = beside_the_hatch();
        let street = frame(&mut scene);
        assert_eq!(plate(&scene), "E — сесть в котолёт");
        press(&mut scene, Action::Use, 0.05);
        assert_eq!(plate(&scene), "E — выйти из котолёта");
        // За стенами комнаты вместо мира одна темнота.
        let row = 100 * scene.shape.size.0 as usize;
        let edge = |pixels: &[u32]| pixels[row..row + 60].to_vec();
        let inside = edge(&frame(&mut scene));
        assert!(inside.iter().all(|&dot| dot == inside[0]));
        assert_ne!(edge(&street), inside);

        // Клавиша посреди кабины, где трогать нечего, рюкзака не открывает.
        press(&mut scene, Action::Jump, 0.3);
        press(&mut scene, Action::Use, 0.05);
        assert!(!scene.has_window());
        live(&mut scene, 1.);

        press(&mut scene, Action::Right, 1.2);
        assert_eq!(plate(&scene), "E — красная кнопка: летим в «Снег»!");
        press(&mut scene, Action::Use, 0.05);
        assert_eq!(plate(&scene), "E — стоп! Отсчёт: 10");
        assert_eq!(scene.world.voyage.countdown.map(f64::ceil), Some(10.));
        live(&mut scene, 10.);
        assert!(scene.world.voyage.flight.is_some() && scene.stars_over() < 0.2);
        scene.dawned();
        live(&mut scene, 2.7);
        assert_eq!(scene.stars_over(), 1., "звёзды закрыли и кнопки телефона");
        assert!(!scene.dawned() && scene.indoors.is_some());
        live(&mut scene, 0.4);
        assert_eq!(scene.world.land.biome, Biome::Snow);
        assert!(scene.dawned(), "новый край записывают сразу");
        assert!(scene.indoors.is_none());
        live(&mut scene, 3.);
        assert_eq!(scene.world.voyage.flight, None);
        let landed = scene.notes.notes().iter().any(|note| {
            let words = note.original();
            words.starts_with("Посадка! Это «Снег»")
        });
        assert!(landed);
        assert_eq!(plate(&scene), "E — сесть в котолёт");
        assert_ne!(edge(&frame(&mut scene)), inside);
    }

    /// Ночь за окнами кабины, а внутри горит лампа: светлее, чем на улице в тот же час.
    #[test]
    fn a_lamp_is_lit_inside_at_night() {
        let glow = |scene: &mut Scene| {
            let pixels = frame(scene);
            let (wide, tall) = scene.shape.size;
            // Середина кадра, где стоит котик: без плашек и кнопок.
            let rows = tall / 2 - 30..tall / 2 + 10;
            let dots = rows.flat_map(|y| (wide / 2 - 60..wide / 2 + 60).map(move |x| (x, y)));
            let bright = |dot: u32| (0..3).map(|part| dot >> (8 * part) & 0xff).sum::<u32>();
            dots.map(|(x, y)| u64::from(bright(pixels[(y * wide + x) as usize])))
                .sum::<u64>()
        };
        let mut scene = beside_the_hatch();
        press(&mut scene, Action::Use, 0.05);
        assert!(scene.indoors.is_some());
        let day = glow(&mut scene);
        scene.world.clock.time = 0.9;
        let night = glow(&mut scene);
        assert!(night < day && night * 10 > day * 7, "{night} из {day}");
    }

    /// Вещи в кабине стоят вплотную. Палец трогает ту, на которую показал, хоть другая и ближе, а до кнопки от дверцы
    /// лапа не достанет.
    #[test]
    fn a_finger_opens_the_map_beside_the_gauge() {
        let mut scene = beside_the_hatch();
        // В Godot палец трогает только то, что и так досталось бы E.
        scene.world.bell_only = false;
        scene.fit(scene.shape, Device::Touch);
        press(&mut scene, Action::Use, 0.05);
        let tap = |scene: &mut Scene, kind: Fixture| {
            let room = scene.world.room().unwrap();
            let thing = room.things.iter().find(|thing| thing.kind == kind);
            // Рисунок вещи — на стене, выше лапок.
            let at = (room.corner + room.middle(thing.unwrap())).offset(0., -30.);
            let (left, top) = scene.corner();
            scene.put_finger(0, (at.x as i32 - left, at.y as i32 - top));
            scene.lift_finger(0);
            live(scene, 0.2);
        };
        tap(&mut scene, Fixture::Button);
        let mut notes = scene.notes.notes().iter();
        assert!(notes.any(|note| note.original() == "Подойди ближе"));
        assert_eq!(scene.world.voyage.countdown, None);

        approach(&mut scene, Fixture::Gauge);
        tap(&mut scene, Fixture::Map);
        assert!(scene.lookout.is_some(), "карта открыта");
        scene.close_window();
        tap(&mut scene, Fixture::Button);
        assert!(scene.world.voyage.countdown.is_some());
    }

    /// Точка кадра над этой вещью: её рисунок — на стене, выше лапок.
    fn over(scene: &Scene, kind: Fixture) -> (i32, i32) {
        let room = scene.world.room().unwrap();
        let (_, place) = things(room).find(|(thing, _)| *thing == kind).unwrap();
        let (left, top) = scene.corner();
        let at = place.offset(0., -30.);
        (at.x as i32 - left, at.y as i32 - top)
    }

    fn things(room: &Room) -> impl Iterator<Item = (Fixture, Vec2)> + '_ {
        let place = |thing: &Thing| (thing.kind, room.corner + room.middle(thing));
        room.things.iter().map(place)
    }

    /// Котик у кресла рядом с картой: лапа достаёт до обоих, а кресло ближе.
    fn sit_by_the_map(scene: &mut Scene) {
        let mut near = things(scene.world.room().unwrap());
        let (_, map) = near.find(|(kind, _)| *kind == Fixture::Map).unwrap();
        drop(near);
        scene.world.hero.position = map.offset(-16., 0.);
        // Камера догоняет котика, и вещи под мышью стоят на месте.
        live(scene, 1.);
        assert_eq!(hint(scene), "сесть в кресло");
    }

    /// Прожить столько секунд с мышью в этой точке кадра и с этой клавишей.
    fn hold(scene: &mut Scene, at: (i32, i32), key: Option<Action>, seconds: f64) {
        for _ in 0..(seconds * 60.).ceil() as usize {
            let press = Press {
                at,
                ..Press::default()
            };
            scene.step(|action| Some(action) == key, press);
        }
    }

    /// Плашка на экране без имени клавиши.
    fn hint(scene: &Scene) -> String {
        plate(scene).replace("E — ", "")
    }

    /// Вещи в кабине стоят вплотную. Мышью показали на карту — и плашка, и E говорят о ней, хоть кресло и ближе. А
    /// любая кнопка мыши трогает то, что под ней.
    #[test]
    fn the_mouse_picks_one_of_the_things_that_stand_close() {
        let mut scene = beside_the_hatch();
        scene.world.bell_only = false;
        press(&mut scene, Action::Use, 0.05);
        sit_by_the_map(&mut scene);

        let map = over(&scene, Fixture::Map);
        hold(&mut scene, map, None, 0.05);
        assert_eq!(hint(&scene), "карта Мурры: куда летим (сейчас — «Снег»)");
        hold(&mut scene, map, Some(Action::Use), 0.05);
        assert!(scene.lookout.is_some(), "E открыла карту");
        scene.close_window();
        hold(&mut scene, map, None, 0.05);

        // До дальнего кресла лапа не достаёт: E достанется ближнему, а щелчок позовёт подойти.
        let far = over(&scene, Fixture::Seat);
        hold(&mut scene, far, None, 0.05);
        assert_eq!(hint(&scene), "сесть в кресло");
        assert!(scene.click(far, false));
        let mut notes = scene.notes.notes().iter();
        assert!(notes.any(|note| note.original() == "Подойди ближе"));

        // Щелчок открывает карту и без E, а по пустой стене не делает ничего.
        assert!(!scene.click((far.0, far.1 - 60), false));
        assert!(scene.click(map, false));
        hold(&mut scene, map, None, 0.2);
        assert!(scene.lookout.is_some(), "щелчок открыл карту");
    }

    /// Мышь забыли посреди экрана: котик пошёл — и E снова у ближней вещи, а у двери она выпускает наружу.
    #[test]
    fn a_forgotten_mouse_does_not_keep_the_cat_inside() {
        let mut scene = beside_the_hatch();
        scene.world.bell_only = false;
        let seat = |scene: &Scene| over(scene, Fixture::Seat);
        // Мышью показывали и на улице, а за порогом под ней уже другое место.
        hold(&mut scene, (300, 170), None, 0.05);
        hold(&mut scene, (301, 170), Some(Action::Use), 0.05);
        assert!(scene.indoors.is_some());
        let at = scene.pointer;
        hold(&mut scene, at, None, 0.1);
        assert_eq!(hint(&scene), "выйти из котолёта");

        let first = things(scene.world.room().unwrap()).next().unwrap().1;
        scene.world.hero.position = first.offset(-14., 0.);
        let at = seat(&scene);
        hold(&mut scene, at, None, 0.1);
        assert_eq!(hint(&scene), "сесть в кресло");
        hold(&mut scene, at, Some(Action::Left), 0.1);
        hold(&mut scene, at, None, 0.1);
        assert_eq!(hint(&scene), "выйти из котолёта");
        hold(&mut scene, at, Some(Action::Use), 0.05);
        assert!(scene.indoors.is_none(), "котик вышел");
    }

    /// Палец остался на карте, а котик отошёл к креслу: плашка делает то, что на ней написано.
    #[test]
    fn the_plate_does_what_it_says_wherever_the_finger_was() {
        let mut scene = beside_the_hatch();
        scene.world.bell_only = false;
        scene.fit(scene.shape, Device::Touch);
        press(&mut scene, Action::Use, 0.05);
        approach(&mut scene, Fixture::Map);
        let map = over(&scene, Fixture::Map);
        scene.put_finger(0, map);
        scene.lift_finger(0);
        live(&mut scene, 0.2);
        assert!(scene.lookout.is_some());
        scene.close_window();

        sit_by_the_map(&mut scene);
        let ([left, top, wide, tall], _) = scene.plate().unwrap();
        scene.put_finger(0, (left + wide / 2, top + tall / 2));
        scene.lift_finger(0);
        live(&mut scene, 0.2);
        assert!(scene.lookout.is_none(), "карта закрыта");
        let mut notes = scene.notes.notes().iter();
        assert!(notes.any(|note| note.original().starts_with("Ремни пристёгнуты!")));
    }

    /// Рамка карточки стоит и в кабине — на самой вещи. А к тому, что осталось на улице, ведёт дверь.
    #[test]
    fn inside_a_room_the_frame_stands_on_its_things_or_on_the_door() {
        let mut scene = beside_the_hatch();
        let street = scene.world.hero.position.offset(40., 0.);
        let goal = |scene: &mut Scene, at: Vec2| {
            let card = scene.world.now(false).unwrap();
            scene.now.card = Some(Card {
                at: Some(at),
                ..card
            });
            scene.goal()
        };
        assert_eq!(goal(&mut scene, street), Some(street));
        press(&mut scene, Action::Use, 0.05);
        let room = scene.world.room().unwrap();
        let button = room
            .things
            .iter()
            .find(|thing| thing.kind == Fixture::Button);
        let button = room.corner + room.middle(button.unwrap());
        assert_eq!(goal(&mut scene, button), Some(button));
        let face = button.offset(0., -Fixture::Button.up());
        assert_eq!(scene.framed(), Some(face), "обведена сама кнопка");
        let door = scene.world.room().unwrap().threshold();
        assert_eq!(goal(&mut scene, street), Some(door));
        assert_eq!(scene.framed(), Some(door));
    }

    #[test]
    fn a_guest_buys_the_ware_of_the_day() {
        let mut scene = by_the_door(Biome::Meadow, Kind::Scout);
        let host = "E — в гости: Уголёк-разведчик, у него лавка";
        assert_eq!(plate(&scene), host);
        let street = frame(&mut scene);
        press(&mut scene, Action::Use, 0.05);
        assert_eq!(plate(&scene), "E — выйти из домика");
        assert_ne!(frame(&mut scene), street);

        approach(&mut scene, Fixture::Counter(Shop::Home));
        let ball = "баскетбольный мяч за 3 рыбки";
        assert_eq!(plate(&scene), format!("E — купить: {ball}"));
        scene.world.purse.fish = Some(3);
        scene.touched = false;
        press(&mut scene, Action::Use, 0.05);
        assert!(scene.touched, "покупку пора записать");
        assert_eq!(scene.world.bag.count_of(Item::BASKETBALL), 1);
        let mut said = scene.notes.notes().iter().map(|note| note.original());
        assert!(said.any(|words| words == format!("Куплено: {ball}")));

        // Хозяин ближе прилавка — E говорит с ним.
        let host = scene.world.host().unwrap();
        scene.world.hero.position.x = scene.world.villagers[host].body.at.x;
        live(&mut scene, 0.1);
        assert_eq!(plate(&scene), "Уголёк-разведчик. E - поговорить");
        press(&mut scene, Action::Use, 0.05);
        assert!(scene.world.villagers[host].body.speech.is_some());
    }

    #[test]
    fn a_thumb_climbs_to_the_top_floor() {
        let mut scene = by_the_door(Biome::City, Kind::Town);
        scene.fit(scene.shape, Device::Touch);
        press(&mut scene, Action::Use, 0.05);
        let room = scene.world.room().unwrap();
        let (low, floors) = (scene.world.hero.position.y(), room.spans.len());
        let ladder = room.corner.x() + (f64::from(room.ladder.unwrap()) + 0.5) * 16.;
        scene.world.hero.position.x = ladder as f32;
        live(&mut scene, 0.1);
        assert_eq!(plate(&scene), "Джойстик вверх и вниз — лезть по лесенке");
        press(&mut scene, Action::Up, 1.5 * floors as f64);
        live(&mut scene, 0.5);
        let hero = &scene.world.hero;
        assert!(hero.on_ground && !hero.climbing);
        let risen = (low - hero.position.y()) / ((floors - 1) as f64);
        assert!((risen - 80.).abs() < 0.1, "{risen}");
    }

    #[test]
    fn finger_on_the_plate_opens_the_hatch_and_not_the_store_behind_it() {
        let mut scene = beside_the_hatch();
        scene.fit(scene.shape, Device::Touch);
        // Последний раз палец трогал доску склада.
        let board = scene.world.buildings.iter();
        let board = board.map(|building| building.cell).next().unwrap();
        let at = mur_glitch_core::body::center((board.x, board.y));
        let (left, top) = scene.corner();
        scene.put_finger(0, (at.x as i32 - left, at.y as i32 - top));
        scene.lift_finger(0);
        live(&mut scene, 0.5);
        assert_eq!(scene.takeable(), None);
        let ([x, y, wide, tall], _) = scene.plate().unwrap();
        scene.put_finger(1, (x + wide / 2, y + tall / 2));
        scene.lift_finger(1);
        live(&mut scene, 0.2);
        assert!(scene.indoors.is_some());
        assert_eq!(plate(&scene), "E — выйти из котолёта");
        assert_eq!(scene.takeable(), None);
    }
}

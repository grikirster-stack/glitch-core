//! Схемы из docs/logic.md и ADR-005 на пустом поле: по одной на правило.
//! Полная сверка с игрой на случайных полях — examples/verify_beam.rs.
use mur_glitch_core::{
    beams::{Beams, Device, BLUE, GREEN, RED, WHITE},
    canvas::{Canvas, Rect},
    catalog::Tile,
    machines::rays,
    terrain::{HEIGHT, WIDTH},
};

const RIGHT: u8 = 0;
const DOWN: u8 = 1;
const LEFT: u8 = 2;
const UP: u8 = 3;

const STONE: u8 = Tile::STONE.0;
const DOOR: u8 = Tile::LIGHT_DOOR.0;
const GARLAND: u8 = Tile::GARLAND.0;

struct Field {
    tiles: Vec<u8>,
    solid: [bool; 256],
    beams: Beams,
    time: f64,
}

fn at(x: usize, y: usize) -> usize {
    y * WIDTH + x
}

impl Field {
    fn new() -> Self {
        let mut solid = [false; 256];
        solid[usize::from(STONE)] = true;
        solid[usize::from(DOOR)] = true;
        let (tiles, beams) = (vec![0; WIDTH * HEIGHT], Beams::default());
        Self {
            tiles,
            solid,
            beams,
            time: 0.0,
        }
    }

    fn put(&mut self, x: usize, y: usize, dir: u8, device: Device) -> &mut Self {
        self.beams.place(at(x, y), dir, device);
        self
    }

    fn burner(&mut self, x: usize, y: usize, dir: u8, flame: u8) -> &mut Self {
        self.put(
            x,
            y,
            dir,
            Device::Burner {
                flame,
                stopped: false,
                order: false,
            },
        )
    }

    fn ember(&mut self, x: usize, y: usize, dir: u8) -> &mut Self {
        self.put(
            x,
            y,
            dir,
            Device::Ember {
                color: RED,
                on: true,
            },
        )
    }

    /// Прошло столько тактов логики, как в игре — по одному за кадр.
    fn run(&mut self, ticks: usize) -> &mut Self {
        self.beams.clock(self.time, &self.tiles);
        self.beams.rebuild(&self.tiles, &self.solid);
        for _ in 0..ticks {
            self.time += 0.1;
            self.beams.clock(self.time + 0.01, &self.tiles);
            self.beams.rebuild(&self.tiles, &self.solid);
        }
        self
    }

    fn color(&self, x: usize, y: usize) -> u8 {
        self.beams
            .light()
            .get(&at(x, y))
            .map_or(0, |light| light.any)
    }

    fn strong(&self, x: usize, y: usize) -> u8 {
        self.beams
            .light()
            .get(&at(x, y))
            .map_or(0, |light| light.strong)
    }

    fn device(&mut self, x: usize, y: usize) -> &mut Device {
        &mut self
            .beams
            .at_mut(at(x, y))
            .expect("постройка на месте")
            .device
    }

    fn gate(&mut self, x: usize, y: usize, on: bool) {
        if let Device::Gate { open, .. } = self.device(x, y) {
            *open = on;
        }
    }
}

#[test]
fn prism_splits_white_and_mixer_joins_it_back() {
    let mut field = Field::new();
    field
        .put(100, 50, RIGHT, Device::Collector { on: true })
        .put(110, 50, RIGHT, Device::Prism);
    field.run(0);
    assert_eq!(field.color(105, 50), WHITE);
    // Красный прямо, зелёный налево, синий направо.
    assert_eq!(
        [
            field.color(115, 50),
            field.color(110, 45),
            field.color(110, 55)
        ],
        [RED, GREEN, BLUE]
    );

    let mut field = Field::new();
    field
        .burner(100, 50, RIGHT, RED)
        .burner(110, 40, DOWN, GREEN)
        .burner(110, 60, UP, BLUE);
    field.put(110, 50, RIGHT, Device::mixer()).run(0);
    // Белый выходит полной длины минус плата смесителя.
    assert_eq!(
        [
            field.color(111, 50),
            field.color(140, 50),
            field.color(141, 50)
        ],
        [WHITE, WHITE, 0]
    );
}

#[test]
fn mirror_turns_and_splitter_halves_a_strong_beam() {
    let mut field = Field::new();
    field
        .burner(100, 50, RIGHT, RED)
        .put(104, 50, 0, Device::Mirror { split: false })
        .run(0);
    // 24 клетки: три до зеркала, одна на зеркало, двадцать вверх.
    assert_eq!(
        [
            field.color(104, 30),
            field.color(104, 29),
            field.color(105, 50)
        ],
        [RED, 0, 0]
    );

    *field.device(104, 50) = Device::Mirror { split: true };
    field.run(0);
    assert_eq!([field.color(104, 40), field.color(104, 39)], [RED, 0]);
    assert_eq!([field.color(114, 50), field.color(115, 50)], [RED, 0]);

    // Кольцо зеркал не бесконечно.
    let mut field = Field::new();
    field.burner(90, 50, RIGHT, RED);
    for (x, y, dir) in [(100, 50, 1), (100, 55, 0), (95, 55, 1), (95, 50, 0)] {
        field.put(x, y, dir, Device::Mirror { split: true });
    }
    field.run(0);
    assert!(field.beams.segments().len() < 40);
}

#[test]
fn walls_corners_and_world_edges_stop_the_beam() {
    let mut field = Field::new();
    field.tiles[at(105, 50)] = STONE;
    field.burner(100, 50, RIGHT, RED).burner(3, 80, LEFT, GREEN);
    // Наискосок между двумя стенами не пройти, мимо одной — можно.
    field.burner(200, 60, 4, BLUE).burner(200, 90, 4, BLUE);
    for (x, y) in [(202, 61), (201, 62), (202, 91)] {
        field.tiles[at(x, y)] = STONE;
    }
    field.run(0);
    assert_eq!([field.color(104, 50), field.color(106, 50)], [RED, 0]);
    assert_eq!(field.color(0, 80), GREEN);
    assert_eq!([field.color(201, 61), field.color(202, 62)], [BLUE, 0]);
    assert_eq!(
        [
            field.color(202, 92),
            field.color(224, 114),
            field.color(225, 115)
        ],
        [BLUE, BLUE, 0]
    );
    let cells: Vec<_> = field
        .beams
        .breaks()
        .iter()
        .map(|b| (b.cell, b.wall))
        .collect();
    assert_eq!(
        cells,
        [
            ([105, 50], true),
            ([0, 80], true),
            ([201, 61], true),
            ([224, 114], false)
        ]
    );
}

#[test]
fn thin_beam_drives_logic_but_gives_no_light() {
    let mut field = Field::new();
    field
        .ember(100, 50, RIGHT)
        .put(110, 50, 0, Device::Wall { lit: 0 });
    field
        .ember(100, 60, RIGHT)
        .put(110, 60, RIGHT, Device::accumulator(0.0, 0, false));
    field
        .ember(100, 70, RIGHT)
        .put(110, 70, 0, Device::Eye(Default::default()));
    field.run(0);
    assert_eq!([field.color(105, 50), field.strong(105, 50)], [RED, 0]);
    assert_eq!(*field.device(110, 50), Device::Wall { lit: 0 });
    assert!(field.beams.breaks().is_empty() && field.beams.sources().next().is_none());
    let (Device::Accumulator(store), Device::Eye(lamp)) =
        (*field.device(110, 60), *field.device(110, 70))
    else {
        panic!("постройки не на месте")
    };
    assert_eq!((store.fed.now, lamp.now), (0, RED));

    // Тонкий красный велит горелке стоять, сильный — нет.
    let mut field = Field::new();
    field.burner(100, 50, RIGHT, GREEN).ember(100, 45, DOWN);
    field
        .burner(100, 80, RIGHT, GREEN)
        .burner(100, 75, DOWN, RED);
    field.run(1);
    assert_eq!([field.color(105, 50), field.color(105, 80)], [0, GREEN]);
}

#[test]
fn shutters_make_not_and_and() {
    let mut field = Field::new();
    field
        .ember(100, 50, RIGHT)
        .put(110, 50, 0, Device::shutter(false));
    field
        .ember(110, 40, DOWN)
        .put(110, 45, 0, Device::gate(false))
        .run(0);
    assert_eq!(field.color(112, 50), RED);
    field.gate(110, 45, true);
    field.run(0);
    assert_eq!(field.color(112, 50), 0, "НЕ: свет в боку закрывает проход");

    let mut field = Field::new();
    field.ember(100, 50, RIGHT);
    for x in [104, 108] {
        field
            .put(x, 50, 0, Device::shutter(true))
            .ember(x, 40, DOWN)
            .put(x, 45, 0, Device::gate(false));
    }
    let and = [(false, false), (true, false), (false, true), (true, true)].map(|(a, b)| {
        field.gate(104, 45, a);
        field.gate(108, 45, b);
        field.run(0).color(110, 50)
    });
    assert_eq!(and, [0, 0, 0, RED], "И: проход открыт, когда светят в обе");
}

#[test]
fn latch_remembers_and_door_hears_the_beam() {
    let mut field = Field::new();
    field.tiles[at(120, 50)] = DOOR;
    field
        .ember(100, 50, RIGHT)
        .put(105, 50, 0, Device::gate(false))
        .put(110, 50, 0, Device::latch());
    field.run(3);
    assert!(field.beams.lit_doors().is_empty());
    for lit in [true, false, true] {
        field.gate(105, 50, true);
        field.run(2);
        field.gate(105, 50, false);
        field.run(2);
        assert_eq!(!field.beams.lit_doors().is_empty(), lit);
    }

    // Защёлка, поставленная в горящий луч, сама не щёлкает.
    let mut field = Field::new();
    field
        .ember(100, 50, RIGHT)
        .put(105, 50, 0, Device::latch())
        .run(5);
    assert_eq!(field.color(107, 50), 0);
}

#[test]
fn counters_carry_into_the_next_digit() {
    let value = |field: &mut Field, x| match field.device(x, 50) {
        Device::Counter { value, .. } => *value,
        other => panic!("не счётчик: {other:?}"),
    };
    let mut field = Field::new();
    field
        .ember(100, 50, RIGHT)
        .put(105, 50, 0, Device::gate(false));
    field
        .put(110, 50, 0, Device::counter())
        .put(115, 50, 0, Device::counter())
        .run(2);
    for _ in 0..12 {
        field.gate(105, 50, true);
        field.run(2);
        field.gate(105, 50, false);
        field.run(2);
    }
    assert_eq!([value(&mut field, 115), value(&mut field, 110)], [1, 2]);
}

#[test]
fn delay_keeps_the_pulse_length() {
    let mut field = Field::new();
    // Положение 2 — задержка на три такта.
    field
        .ember(100, 50, RIGHT)
        .put(105, 50, 0, Device::gate(true))
        .put(110, 50, 2, Device::delay());
    field.run(0);
    let mut out = Vec::new();
    for tick in 0..10 {
        if tick == 2 {
            field.gate(105, 50, false);
        }
        out.push(field.run(1).color(112, 50) != 0);
    }
    let lit: Vec<_> = (0..10).filter(|&tick| out[tick]).collect();
    assert_eq!(lit, [2, 3], "два такта света выходят тремя тактами позже");
}

#[test]
fn neuron_turns_together_with_its_weights() {
    let mut field = Field::new();
    // Вход слева (грань 2) весит 1, порог 1, выход вправо.
    field
        .ember(100, 50, RIGHT)
        .put(105, 50, RIGHT, Device::neuron([0, 0, 1, 0], 1))
        .run(2);
    assert_eq!(field.color(107, 50), GREEN);
    field.beams.at_mut(at(105, 50)).unwrap().turn(4);
    field.run(2);
    // Теперь выход вниз, а прежний вход смотрит вверх: слева светить бесполезно.
    assert_eq!([field.color(107, 50), field.color(105, 52)], [0, 0]);
    field.ember(105, 45, DOWN).run(2);
    assert_eq!(field.color(105, 52), GREEN);
}

#[test]
fn accumulator_gives_back_the_stored_colour() {
    let mut field = Field::new();
    field
        .burner(100, 50, RIGHT, BLUE)
        .put(110, 50, RIGHT, Device::accumulator(0.0, 0, false))
        .run(0);
    for _ in 0..100 {
        field.beams.advance(0.1);
        field.run(0);
    }
    assert_eq!(field.color(112, 50), 0, "пока вход жив, накопитель копит");
    field.beams.remove(at(100, 50));
    let mut lit = 0;
    for _ in 0..200 {
        field.run(0);
        lit += usize::from(field.color(112, 50) == BLUE);
        field.beams.advance(0.1);
    }
    assert!((95..=105).contains(&lit), "светил {lit} кадров по 0,1 с");
}

#[test]
fn garland_carries_the_colour_one_lantern_per_tick() {
    let mut field = Field::new();
    for x in 100..104 {
        field.tiles[at(x, 50)] = GARLAND;
    }
    let lit = |field: &Field| {
        let garland = field.beams.garlands().get(&at(100, 50))?;
        Some(garland.lit().collect::<Vec<_>>())
    };
    field.ember(100, 52, UP).run(0);
    assert_eq!(lit(&field), None, "огонёк ещё не вошёл");
    field.run(2);
    assert_eq!(lit(&field), Some(vec![RED, RED, 0, 0]));
    // Навстречу с другого края бежит синий, где встретились — пурпурный.
    field.burner(103, 48, DOWN, BLUE).run(1);
    assert_eq!(lit(&field), Some(vec![RED, RED, RED, BLUE]));
    field.run(1);
    assert_eq!(lit(&field), Some(vec![RED, RED, RED | BLUE, RED | BLUE]));
    // Лучей нет: хвосты убегают к краям, потом нитка снова светит, как фонари.
    field.beams.remove(at(100, 52));
    field.beams.remove(at(103, 48));
    field.run(4);
    assert_eq!(lit(&field), Some(vec![0; 4]));
    field.run(20);
    assert_eq!(lit(&field), None);
}

#[test]
fn a_frame_leaves_out_only_the_rays_it_does_not_show() {
    let mut field = Field::new();
    for (i, x) in (90..146).step_by(7).enumerate() {
        // Восемь горелок, по одной в каждую сторону. Первая светит в стену, третья в соседку.
        field.burner(x, 50, i as u8, RED);
    }
    field.tiles[at(93, 50)] = STONE;
    field.run(0);
    let draw = |view| {
        let mut canvas = Canvas::default();
        let solid = |[x, y]: [i32; 2]| {
            let tile = field.tiles[at(x as usize, y as usize)];
            field.solid[usize::from(tile)]
        };
        let mut crosses = Canvas::default();
        rays(&mut canvas, &mut crosses, &field.beams, solid, view, 2.);
        canvas.list.append(&mut crosses.list);
        canvas.list
    };
    let all = draw([[0, 0], [WIDTH as i32, HEIGHT as i32]]);
    assert_eq!(all.len(), 8 + 7 * 2, "восемь линий, у семи на конце крест");
    for (x, y) in (60..170).flat_map(|x| (20..80).map(move |y| (x, y))) {
        let part = draw([[x, y], [x + 2, y + 1]]);
        let frame = Rect::new(x as f32 * 16., y as f32 * 16., 48., 32.);
        let shown = |rect: Rect| {
            rect.x < frame.right()
                && rect.right() > frame.x
                && rect.y < frame.bottom()
                && rect.bottom() > frame.y
        };
        for line in &all {
            let lost = shown(line.bounds()) && !part.contains(line);
            assert!(!lost, "кадр ({x}, {y}) потерял {line:?}");
        }
        assert!(part.len() <= 9, "в кадре ({x}, {y}) лишнее: {}", part.len());
    }
}

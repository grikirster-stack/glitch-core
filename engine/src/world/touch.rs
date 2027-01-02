//! Клавиша E у построек, дверей и растений: кому она достанется и что из этого выйдет. Правила —
//! `interact_target` и `_do_interact` из scripts/entities/player.gd, `interact` из
//! scripts/machines.

use super::{
    giant, rainbow, terminal, Building, Cabin, Card, FountainReply, GameWorld, Haven, Picked,
    PickedFlower, Stop, Taken, Talk, Told, Work, STEP,
};
use crate::{
    beams::{Device, BLUE, GREEN, RED},
    body::{cell_of, center},
    canvas::Rect,
    catalog::{balance::EMBER_FUEL_MAX, Bucket, Item, Machine as Kind, Place, Tile},
    inventory::Stack,
    machines::Ladder,
    math::Vec2,
    room::Thing,
    sound::Sound,
    state::State,
    worldgen::{Cell, PlantKind},
    yard,
};

const YELLOW: u8 = RED | GREEN;
/// Что пропускает стекло, по кругу.
const FILTERS: [u8; 6] = [RED, GREEN, BLUE, YELLOW, GREEN | BLUE, RED | BLUE];
/// Докуда достаёт E, пиксели до середины клетки. Чинить и подбрасывать вещи можно чуть дальше,
/// а к лежанке надо подойти вплотную.
const REACH: f64 = 40.0;
const REPAIR_REACH: f64 = 44.0;
const BED_REACH: f64 = 26.0;
/// Гондола, житель, могилка и растение стоят не по клеткам: на них показывают в такой рамке от
/// середины гондолы и котика и от подножия могилки и растения (`USE_BOX`).
pub(super) const BOX: Rect = Rect::new(-20.0, -44.0, 40.0, 58.0);
/// Доска улик от своей середины.
const CORK: Rect = Rect::new(-19.0, -26.0, 38.0, 44.0);
/// Показали на самого котика, если палец не дальше стольких точек от его середины.
const FACE: (f64, f64) = (10.0, 11.0);
/// Куда у дерева показать: ствол, крона и ветки по бокам, от его корня.
const BRANCHES: [(f64, f64); 6] = [
    (0.0, -10.0),
    (0.0, -26.0),
    (0.0, -40.0),
    (16.0, -26.0),
    (-16.0, -26.0),
    (16.0, -10.0),
];
/// Столько секунд держат E, чтобы разобрать постройку.
const HOLD: f64 = 0.9;
/// Столько секунд чинит один камень.
const REPAIR_PERIOD: f64 = 0.3;

/// Что сделает E.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Deed {
    /// Открыть дверь или закрыть.
    Door,
    /// Чинить камнем или хламом из лапы, пока E зажата.
    Repair,
    /// Переключить постройку или дать ей то, что в лапе. Если держать пустой лапой — разобрать.
    Use,
    /// Открыть сундук, лечь спать. Такую постройку E не разбирает.
    Open,
    /// Погладить работника и узнать, чем он занят, положить рыбок в копилку, забрать их с почты. Такую
    /// постройку E тоже не разбирает: работник не съедет случайно.
    Visit,
    /// Снять рыбку с крючка у копилки соседа по ярмарке, пока замок на ней погас.
    Heist,
    /// Подсмотреть схему во дворе соседа. Саму постройку это не меняет.
    Scheme,
    /// Занять свободный прокат или взять снаряжение.
    Rent,
    /// Отлить следующую ступень или потереть нос фигуре.
    Statue,
    /// Забрать волокно с грядки, панели с пресса.
    Collect,
    /// Положить вещь из лапы: волокно в пресс, а издалека — и уголь в огонёк, припас в печку.
    Load,
    /// Потрясти дерево или собрать то, что созрело.
    Pick,
    /// Сесть в гондолу или выйти из неё. Это решает [`GameWorld::ride`].
    Ride,
    /// Прочесть надпись на могилке или положить цветок из лапы.
    Grave,
    /// Попить из фонтана или загадать желание с цветком в лапе.
    Fountain,
    /// Поговорить с жителем, отдать то, что он просил.
    Talk,
    /// Угостить дикого червя лакомством из лапы.
    Treat,
    /// Запустить сигнал Радужного ядра, если держать, а пока дуг не хватает — узнать, какую зажигать.
    Launch,
    /// Открыть прибор на станции главы.
    Operate(Stop),
    /// Прочесть терминал, если держать.
    Read,
    /// Войти в домик или в котолёт и выйти из него. Это решает [`GameWorld::visit_room`].
    Enter,
    Leave,
    /// Тронуть вещь в комнате.
    Handle(Thing),
    /// Разобрать, если держать.
    Dismantle,
    /// Позвонить в колокольчик двора.
    Bell,
    /// Постучать лапой по земле там, где она светится: снизу услышат и без колокольчика.
    Knock,
    /// Заговорить с Пушком у Большого дерева.
    Neighbour,
    /// Забрать мячик.
    Ball,
    /// Погладить Большого Мура, а сердитого угостить.
    Giant,
    /// Показать лепесток лапе из озера, выбрать голос, спеть имя.
    Paw,
    /// Поговорить с радистами у антенны.
    Aerial,
    /// Поговорить с хозяевами домика у лагеря.
    Lodge,
    /// Бросить открытку в почтовый ящик.
    Postbox,
    /// Подружиться с котёнком звезды, угостить его, спеть ему имя.
    Pal,
    /// Поговорить с другом со звезды, который в гостях.
    Guest,
    /// Рассмотреть доску улик у антенны.
    Clues,
    /// Поговорить с тем, кто ждёт на поляне нового мира: с одним из семёрки или с котёнком.
    Host,
}

/// Кому достанется E. По ней клиент рисует рамку и подсказку.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Target {
    pub cell: Cell,
    pub deed: Deed,
}

/// Что вышло. Слова, звук и окна — дело клиента.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Reply {
    /// Дверь открылась или закрылась, постройка переключилась.
    Switched(Cell),
    /// Постройка ничего не сделала, но расскажет о себе: сколько воды в бочке, как растёт росток.
    Status(Cell),
    /// В проёме двери стоит герой.
    Blocked(Cell),
    /// Вещь из лапы ушла в постройку: топливо, линза, волокно.
    Loaded(Cell),
    /// Забрали готовое.
    Collected(Stack),
    /// Сорвали лепестки цветка света.
    Plucked(PickedFlower),
    /// Цветок на раздатчике повязали или сняли.
    Tied(bool),
    /// Дарить ли из раздатчика, решает котик с этим номером.
    Untied(i64),
    /// Топка или печка полна.
    Full(Cell),
    /// Такое горелка не жжёт, а котёл не варит.
    Unfit(Cell),
    /// Печка взяла припасы. `true` — прежние, ненужные новой выпечке, снова в рюкзаке.
    Stocked(Cell, bool),
    /// Припасов в рюкзаке не хватает. Каких, скажет [`GameWorld::oven_lacks`].
    Lacking(Cell),
    /// Последний дар из котла снова в рюкзаке.
    Returned(Item),
    /// Такой дар в котле уже есть.
    Repeated(Cell),
    Repaired(Cell),
    Taken(Taken),
    /// Вид нужен даже после сбора: гриб с дерева и из грибницы — один предмет.
    Picked(PlantKind, Picked),
    Rental(super::Rental),
    Statue(usize, super::StatueReply),
    /// Могилка по её номеру в [`GameWorld::graves`]: прочли надпись, положили цветок, цветов
    /// уже не прибавить.
    Epitaph(usize),
    Flowered(usize),
    Overgrown(usize),
    /// Клавиша X взяла могилку в лапы или поставила на новое место.
    Lifted(usize),
    Settled(usize),
    /// Это могилка другого котика, а мир общий: переносит её только он.
    Mourned,
    /// Сюда могилку не поставить: нет земли или клетка занята.
    Groundless,
    /// До этого места с могилкой в лапах не дотянуться.
    Distant,
    /// Котик попил из фонтана, плеснул лапкой или загадал желание.
    Fountain(FountainReply),
    /// Житель ответил.
    Talked(Talk),
    /// Ядру не хватает дуг. Какую зажигать, скажет [`Rainbow::next_arc`](super::Rainbow::next_arc).
    Dim,
    /// Отсчёт до отправки сигнала уже идёт.
    Counting,
    /// Терминал прочитан, вот что он рассказал.
    Read(Cell, Told),
    /// Фитиль заряда загорелся или погас.
    Fused(Cell),
    Snuffed(Cell),
    /// Фитиль зажёг луч чужой ловушки: тушит его её хозяин.
    Trap,
    /// Здесь взрывать нельзя.
    Unsafe(Haven),
    /// Дальше — окно клиента или система, которой в ядре ещё нет.
    Foreign(Cell),
    /// Котик у станции главы: её прибор открывает клиент.
    Station(Stop),
    /// Во дворе зазвонил колокольчик.
    Rang(bool),
    /// Пушок ответил. Слова хранятся в его облачке.
    Neighbour,
    /// Мячик снова в рюкзаке. `false` — места там нет, и он остался лежать.
    Caught(bool),
    /// Котёнок звезды ждёт, когда ему споют его имя: голоса выбирают в окне клиента.
    Sings,
    /// Котик у доски улик: её окно открывает клиент.
    Clues,
    /// Котик у почтового ящика: окно открытки тоже за клиентом.
    Postbox,
}

/// Правая кнопка или палец по вещи, у которой есть дело для E.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Tap {
    /// Это нажатие E, а не работа для лап.
    Use,
    /// То же самое, но E починит постройку в этой клетке. Показать могли и на облачко над ней.
    Mend(Cell),
    /// Показали на облачко над помятой постройкой в этой клетке, а в лапе не камень: сначала его
    /// надо взять.
    Arm(Cell),
    /// Сначала надо подойти.
    Far,
    /// Это дверь домика, и до неё надо дойти.
    FarDoor,
}

/// Клавиша E от нажатия до отпускания.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Key {
    held: bool,
    /// Нажатие уже сработало: до отпускания оно не откроет сундук рядом.
    used: bool,
    /// Горелка или накопитель, которым E досталась на прошлом шаге.
    last: Option<Cell>,
    /// Постройка, которую разбирают, сколько секунд и шёл ли отсчёт на последнем шаге.
    target: Option<Cell>,
    time: f64,
    counts: bool,
    /// Ядро или терминал, у которых держат E, и какая доля дела сделана.
    task: Option<Cell>,
    done: f64,
    /// Сколько ждать следующего камня.
    rest: f64,
}

impl Key {
    /// Сколько уже продержали E над постройкой, которую разбирают, над ядром или терминалом.
    /// Единица — готово.
    pub fn progress(&self) -> f64 {
        if self.counts {
            self.time / HOLD
        } else {
            self.done
        }
    }

    /// Клавишу нажали только что, и это нажатие ещё не сработало.
    pub(super) fn is_fresh(&self, held: bool) -> bool {
        held && !self.held && !self.used
    }

    /// Держат ли её сейчас.
    pub(super) fn is_held(&self) -> bool {
        self.held
    }

    /// Нажатие уже сработало мимо построек.
    pub(super) fn spend(&mut self) {
        self.used = true;
    }

    /// Шаг, на котором до построек дела нет.
    pub(super) fn wait(&mut self, held: bool) {
        (self.held, self.counts, self.last) = (held, false, None);
        self.used &= held;
        self.leave_task();
        self.rest = (self.rest - STEP).max(0.0);
    }

    /// Котик отвлёкся от ядра или терминала: уснул, погиб, сел в гондолу.
    pub(super) fn leave_task(&mut self) {
        (self.task, self.done) = (None, 0.0);
    }
}

impl GameWorld {
    /// Лапка вытянута вперёд: котик чинит, разбирает или копает перед собой. К клетке за спиной луч
    /// тянется назад, а лапка опущена (`Player._works_ahead`).
    pub fn works_ahead(&self) -> bool {
        let is_ahead = |(cell, _)| {
            let ahead = center(cell).x() - self.hero.position.x();
            ahead * f64::from(self.hero.facing) > -4.0
        };
        self.key.progress() > 0.0 || self.paws.digs().is_some_and(is_ahead)
    }

    /// Кому достанется E: гондоле рядом, станции главы, двери домика или котолёта, потом тому, на что
    /// показывает `aim`, а если там ничего нет — ближайшему. В комнате — её двери, вещам и хозяину.
    pub fn target(&self, aim: Cell) -> Option<Target> {
        self.find_target(aim, false)
    }

    /// Кому достанется E от того, кто показал в эту точку.
    pub fn target_shown(&self, at: Vec2) -> Option<Target> {
        self.find_target(self.aim_cell(at), true)
    }

    /// То же, когда на клетку показали щелчком или пальцем (`points`), а не просто навели.
    pub(super) fn find_target(&self, aim: Cell, points: bool) -> Option<Target> {
        if let Some(room) = self.room() {
            return self.room_target(room);
        }
        if let Some(cabin) = self.cabin_at_hand() {
            let (x, y) = cell_of(cabin.floor().offset(0.0, -8.0));
            let (cell, deed) = (Cell { x, y }, Deed::Ride);
            return Some(Target { cell, deed });
        }
        if let Some((stop, at)) = self.stop_beside() {
            let (x, y) = cell_of(at);
            let (cell, deed) = (Cell { x, y }, Deed::Operate(stop));
            return Some(Target { cell, deed });
        }
        let thing = self.find_thing(aim, points);
        // Дерево, цветок света или ядро у самого крыльца: показали на них — им и E, а не в гости. Показали на дверь — войти.
        let is_shown = |thing: &Target| thing.deed == Deed::Pick || thing.cell == aim;
        let shown = thing.filter(|thing| points && !self.bell_only && is_shown(thing));
        let at_porch = shown.is_some() && self.house_near().is_some();
        if at_porch && !self.shows_far_door(center((aim.x, aim.y))) {
            return shown;
        }
        let Some(door) = self.entrance(aim, thing) else {
            return thing;
        };
        let (x, y) = cell_of(door);
        let (cell, deed) = (Cell { x, y }, Deed::Enter);
        Some(Target { cell, deed })
    }

    /// Кому досталась бы E, не будь рядом ни гондолы, ни двери.
    pub(super) fn thing_at_hand(&self, aim: Cell) -> Option<Target> {
        self.find_thing(aim, false)
    }

    fn find_thing(&self, aim: Cell, points: bool) -> Option<Target> {
        // Пока с котёнком звезды не подружились, E рядом с ним — ему, а не лампе и не сундуку. В новом мире так же с тем,
        // кто ещё не подарил свой кубик.
        let pal = self.pal_target();
        let is_stranger = self.pal.as_ref().is_some_and(|pal| !pal.is_friend);
        if pal.is_some() && (is_stranger || self.holds_gift()) {
            return pal;
        }
        let bell = self.bell_at_hand();
        // Снизу стучат и ждут ответа: сундук вплотную к столбику E не отбирает, пока на него не показали.
        let called = bell.filter(|&(away, _)| self.knock_waits() && !self.is_core_nearer(away));
        let called = called.map(|(_, target)| target);
        if called.is_some() && !points {
            return called;
        }
        let away = self.away(aim);
        let aimed = self.building_at(aim).and_then(|i| {
            let idle = || (away < REACH && self.can_dismantle(i)).then_some(Deed::Dismantle);
            self.deed(i, away).or_else(idle)
        });
        let aimed = aimed.or(self.reaches_terminal(aim).then_some(Deed::Read));
        let aimed = aimed.or((self.is_door(aim) && away <= REACH).then_some(Deed::Door));
        if let Some(deed) = aimed {
            return Some(Target { cell: aim, deed });
        }
        if let Some((_, target)) = bell.filter(|(_, t)| t.cell == aim) {
            return Some(target);
        }
        let postbox = self.postbox_at_hand().map(|at| {
            let (x, y) = cell_of(at);
            let (cell, deed) = (Cell { x, y }, Deed::Postbox);
            (self.hero.position.distance_to(at), Target { cell, deed })
        });
        if let Some((_, target)) = postbox.filter(|(_, t)| t.cell == aim) {
            return Some(target);
        }
        // Где светится земля, ждут лапу: место спорит с постройками вокруг, как ещё одна из них. Ответил — и
        // оно уступает всему.
        let spot = self.spot_at_hand();
        let shown = !points || self.shows_spot(center((aim.x, aim.y)));
        let waits = spot.filter(|_| shown && self.knock_waits());
        if let Some((_, target)) = waits.filter(|(_, t)| t.cell == aim) {
            return Some(target);
        }
        // Показали на саму лапу или на поющую голову. Без прицела она уступает удочкам и другим постройкам
        // на берегу, а рыбке рядом — всегда.
        let paw = self.paw_at_hand();
        if paw.is_some() && self.points_at_paw(center((aim.x, aim.y))) {
            return paw;
        }
        let paw = paw.filter(|_| self.critter_near().is_none());
        if let Some(fruit) = self.fruit_shown(aim).filter(|_| points && !self.bell_only) {
            return Some(fruit);
        }
        let npc = self.talker();
        if self.closer_neighbour(npc) {
            let (x, y) = cell_of(self.neighbour.pos);
            return Some(Target {
                cell: Cell { x, y },
                deed: Deed::Neighbour,
            });
        }
        if let Some(npc) = npc {
            let (x, y) = cell_of(self.villagers[npc].body.at);
            let (cell, deed) = (Cell { x, y }, Deed::Talk);
            return Some(Target { cell, deed });
        }
        let giant = self.giant_at_hand().map(|giant| {
            let (x, y) = cell_of(giant.body.position);
            let (cell, deed) = (Cell { x, y }, Deed::Giant);
            (self.wants_giant(giant, aim), Target { cell, deed })
        });
        if let Some((_, target)) = giant.filter(|(is_wanted, _)| *is_wanted) {
            return Some(target);
        }
        if let Some(i) = self.wild_at_hand() {
            let (x, y) = cell_of(self.wilds[i].position);
            let (cell, deed) = (Cell { x, y }, Deed::Treat);
            return Some(Target { cell, deed });
        }
        let working = self.nearest(|i, away| self.deed(i, away));
        // Терминал уступает только той постройке, что ближе него.
        let terminal = self.terminal_at_hand().map(|(away, cell)| {
            let deed = Deed::Read;
            (away, Target { cell, deed })
        });
        let terminal = terminal.filter(|(away, _)| working.is_none_or(|(near, _)| *away <= near));
        let working = terminal.or(working);
        let door = self.nearest_door().filter(|&(away, door)| {
            working.is_none_or(|(other, _)| away < other && !self.is_stuck_open(door))
        });
        let door = door.map(|(away, cell)| {
            (
                away,
                Target {
                    cell,
                    deed: Deed::Door,
                },
            )
        });
        if called.is_some() {
            return called;
        }
        let best = door.or(working);
        // Спокойный Мур уселся у грядки — E сначала достаётся ей.
        if let Some((_, target)) = giant.filter(|_| best.is_none()) {
            return Some(target);
        }
        // Мячик у дерева лежит не случайно: он раньше плодов.
        if let Some(ball) = self.ball_beside().filter(|_| best.is_none()) {
            let (x, y) = cell_of(self.balls.list[ball].position);
            let (cell, deed) = (Cell { x, y }, Deed::Ball);
            return Some(Target { cell, deed });
        }
        // Колокольчик уступает Радужному ядру и любой равноудалённой постройке.
        if let Some((distance, target)) = bell {
            if best.is_none_or(|(away, other)| {
                distance < away && Some(other.cell) != self.rainbow.cell
            }) {
                return Some(target);
            }
        }
        if let Some((distance, target)) = waits {
            if best.is_none_or(|(away, _)| distance < away) {
                return Some(target);
            }
        }
        // Ящик почты стоит рядом с терминалом: E — тому, кто ближе.
        if let Some((distance, target)) = postbox {
            if best.is_none_or(|(away, _)| distance < away) {
                return Some(target);
            }
        }
        // Кто ждёт на поляне нового мира, спорит с постройками вокруг расстоянием.
        let host = pal.filter(|target| target.deed == Deed::Host);
        if let Some((target, (_, at))) = host.zip(self.host_at_hand()) {
            let distance = self.hero.position.distance_to(at);
            if best.is_none_or(|(away, _)| distance < away) {
                return Some(target);
            }
        }
        let working = best.map(|(_, target)| target);
        let ripe = || {
            let (x, y) = self.plants[self.plant_for(aim)?].stands();
            let (cell, deed) = (Cell { x, y }, Deed::Pick);
            Some(Target { cell, deed })
        };
        let grave = || {
            let i = self.grave_near(self.hero.position)?;
            let (x, y) = cell_of(self.graves[i].at.offset(0.0, -8.0));
            let (cell, deed) = (Cell { x, y }, Deed::Grave);
            Some(Target { cell, deed })
        };
        let fountain = || {
            let (x, y) = cell_of(self.fountain_at_hand()?);
            let (cell, deed) = (Cell { x, y }, Deed::Fountain);
            Some(Target { cell, deed })
        };
        let clues = || {
            let (x, y) = cell_of(self.clues_at_hand()?);
            let (cell, deed) = (Cell { x, y }, Deed::Clues);
            Some(Target { cell, deed })
        };
        let aerial = || {
            let (x, y) = cell_of(self.aerial_at_hand()?);
            let (cell, deed) = (Cell { x, y }, Deed::Aerial);
            Some(Target { cell, deed })
        };
        let lodge = || {
            let (x, y) = cell_of(self.lodger_at_hand()?);
            let (cell, deed) = (Cell { x, y }, Deed::Lodge);
            Some(Target { cell, deed })
        };
        let idle = |i, away| (away <= REACH && self.can_dismantle(i)).then_some(Deed::Dismantle);
        let idle = || self.nearest(idle).map(|(_, target)| target);
        // Гость ходит хвостиком, и E достаётся ему, только когда других дел рядом нет.
        let guest = || {
            let (x, y) = cell_of(self.guest_at_hand()?);
            let (cell, deed) = (Cell { x, y }, Deed::Guest);
            Some(Target { cell, deed })
        };
        working
            .or(paw)
            .or(pal)
            .or_else(clues)
            .or_else(aerial)
            .or_else(lodge)
            .or_else(ripe)
            .or_else(grave)
            .or_else(fountain)
            .or_else(idle)
            .or(spot.map(|(_, target)| target))
            .or_else(guest)
    }

    /// Показали на само дерево — плоды с него, а не разговор с жителем рядом. В Godot E доставалась жителю, пока он не
    /// отойдёт. Стоит он перед самым стволом и показали на него — разговор.
    fn fruit_shown(&self, aim: Cell) -> Option<Target> {
        let at = center((aim.x, aim.y));
        let plant = &self.plants[self.plant_for(aim)?];
        let spot = at - plant.root;
        let is_ripe = plant.fruit > 0 && BOX.contains(spot.x, spot.y);
        let villagers = self.villagers.iter().map(|villager| villager.body.at);
        let wilds = self.wilds.iter().map(|wild| wild.position);
        let mut bodies = villagers.chain(wilds).chain([self.neighbour.pos]);
        let is_someone = bodies.any(|body| {
            let away = at - body;
            away.x().abs() <= FACE.0 && away.y().abs() <= FACE.1
        });
        let (x, y) = plant.stands();
        let (cell, deed) = (Cell { x, y }, Deed::Pick);
        (is_ripe && !is_someone).then_some(Target { cell, deed })
    }

    /// Карточка зовёт за плодами, дерево рядом, а E досталась бы жителю или двери дома: точка, показав на которую её отдадут
    /// дереву. Игра показывает на неё сама, когда нажали E. `None` — просить не о чем.
    pub fn asked_fruit(&self, card: &Card) -> Option<Vec2> {
        let goal = card
            .at
            .filter(|_| !self.bell_only && self.room().is_none())?;
        // Ради брёвен дерево рубят, а не трясут.
        let log = Item::LOG;
        if card.icon == log || card.detail.contains(self.catalog.item_name(log)) {
            return None;
        }
        let mut plants = self.plants.iter();
        let plant = plants.find(|plant| {
            let trunk = plant.root.offset(0.0, -10.0);
            trunk.distance_to(goal) < 1.0 && plant.fruit > 0 && plant.is_grown(self.clock.seconds)
        })?;
        let (x, y) = plant.stands();
        let is_ours = |&at: &Vec2| {
            let target = self.target_shown(at);
            target.is_some_and(|target| target.deed == Deed::Pick && target.cell == Cell { x, y })
        };
        let aims = BRANCHES.map(|(right, up)| center(cell_of(plant.root.offset(right, up))));
        aims.into_iter().find(is_ours)
    }

    /// Котёнок звезды или тот, кто ждёт на поляне нового мира.
    fn pal_target(&self) -> Option<Target> {
        let pal = self.pal_at_hand().map(|at| (at, Deed::Pal));
        let host = || Some((self.host_at_hand()?.1, Deed::Host));
        let (at, deed) = pal.or_else(host)?;
        let (x, y) = cell_of(at);
        let cell = Cell { x, y };
        Some(Target { cell, deed })
    }

    fn paw_at_hand(&self) -> Option<Target> {
        let shore = self.echo.shore.filter(|_| self.reaches_paw())?;
        let (cell, deed) = (shore.palm, Deed::Paw);
        Some(Target { cell, deed })
    }

    fn bell_at_hand(&self) -> Option<(f64, Target)> {
        let camp = self.land.camp;
        let pos = self.hero.position;
        // Опоры двора достаточно проверять только рядом с колокольчиком.
        if !yard::near(camp, pos, self.land.has_yard) || !self.yard_stands() {
            return None;
        }
        let center = yard::bell_center(camp);
        let (x, y) = cell_of(center);
        let target = Target {
            cell: Cell { x, y },
            deed: Deed::Bell,
        };
        Some((pos.distance_to(center), target))
    }

    /// Место, где светится земля и до которого достаёт лапа.
    fn spot_at_hand(&self) -> Option<(f64, Target)> {
        if self.is_story() {
            let (cell, deed) = (self.wall_at_hand()?, Deed::Knock);
            return Some((0.0, Target { cell, deed }));
        }
        let cell = self.knock_spot()?;
        let (away, deed) = (self.away(cell), Deed::Knock);
        (away < REACH).then_some((away, Target { cell, deed }))
    }

    /// Куда показать, чтобы постучать: светящаяся земля и котик на ней, а в шахте шестой главы — вся тёплая стенка.
    fn knock_frame(&self) -> Option<(Vec2, Rect)> {
        let wall = self.wall_frame();
        wall.or_else(|| Some((self.knock_floor()?, BOX)))
    }

    /// Показали туда.
    fn shows_spot(&self, at: Vec2) -> bool {
        self.knock_frame().is_some_and(|(place, frame)| {
            let from = at - place;
            frame.contains(from.x, from.y)
        })
    }

    /// Ядро, которому нужна E, ближе к котику, чем колокольчик: оно стоит в арке рядом с ним.
    fn is_core_nearer(&self, bell: f64) -> bool {
        let core = self.rainbow.cell.and_then(|cell| self.building_at(cell));
        core.is_some_and(|i| {
            let away = self.away(self.buildings[i].cell);
            away < bell && self.deed(i, away).is_some()
        })
    }

    /// Ближайшая к герою постройка, у которой нашлось дело, и расстояние до неё.
    fn nearest(&self, deed: impl Fn(usize, f64) -> Option<Deed>) -> Option<(f64, Target)> {
        let found = self
            .buildings
            .iter()
            .enumerate()
            .filter_map(|(i, building)| {
                let cell = building.cell;
                let away = self.away(cell);
                let deed = deed(i, away)?;
                Some((away, Target { cell, deed }))
            });
        // Из равных — ядро, а потом верхняя и левая: так игра обходит клетки.
        found.min_by(|(near, a), (far, b)| {
            let core = self.rainbow.cell;
            let place = |Target { cell, .. }: &Target| (Some(*cell) != core, cell.y, cell.x);
            near.total_cmp(far).then(place(a).cmp(&place(b)))
        })
    }

    pub(super) fn away(&self, Cell { x, y }: Cell) -> f64 {
        center((x, y)).distance_to(self.hero.position)
    }

    /// Дело постройки, если E достанет до неё с такого расстояния.
    fn deed(&self, i: usize, away: f64) -> Option<Deed> {
        let building = &self.buildings[i];
        let held = self.bag.selected_stack().item;
        if away < REPAIR_REACH && building.mends_with(held) {
            return Some(Deed::Repair);
        }
        if away < REACH && building.kind == Kind::Pail && self.can_heist(self.uid, building.cell) {
            return Some(Deed::Heist);
        } else if away < REACH && self.neighbor_scheme(building.cell).is_some() {
            return Some(Deed::Scheme);
        }
        let deed = match (building.kind, &building.work) {
            (Kind::CatBed, _) if away >= BED_REACH => return None,
            (
                Kind::CatBed
                | Kind::Chest
                | Kind::Clockwork
                | Kind::KeeperPost
                | Kind::Neuron
                | Kind::OrderBox
                | Kind::RequestBox
                | Kind::Screen
                | Kind::Storage,
                _,
            ) => Deed::Open,
            (Kind::Statue, _) => Deed::Statue,
            (Kind::SkiRental, _) => {
                return (away < crate::catalog::balance::RENT_REACH).then_some(Deed::Rent)
            }
            (_, Work::Place(_) | Work::Pail(_) | Work::Mail(_)) => Deed::Visit,
            // В главе кампании ядро кормит котолёт, а сигнал ждёт обычной игры.
            (Kind::RainbowCore, _) if self.is_story() => return None,
            (Kind::RainbowCore, _) => return (away < rainbow::REACH).then_some(Deed::Launch),
            (_, Work::SporeBed(bed)) if bed.tray > 0 => Deed::Collect,
            (_, Work::Press(press)) if press.panels > 0 && away < REACH => Deed::Collect,
            (_, Work::Press(press)) if held == Item::SPORE_FIBER && press.room() > 0 => {
                return (away <= REPAIR_REACH).then_some(Deed::Load);
            }
            (_, Work::Ember(_)) if held == Item::COAL && away >= REACH => {
                return (away <= REPAIR_REACH).then_some(Deed::Load);
            }
            (_, Work::Oven(oven)) if away >= REACH && oven.room(held, self.fruits()) > 0 => {
                return (away <= REPAIR_REACH).then_some(Deed::Load);
            }
            (_, Work::Pharos(pharos)) if held == Item::LENS && !pharos.lens => Deed::Use,
            (_, Work::Pharos(pharos)) if pharos.color == YELLOW => Deed::Use,
            (
                Kind::Collector
                | Kind::Mixer
                | Kind::Pharos
                | Kind::Press
                | Kind::Prism
                | Kind::Scoreboard
                | Kind::SporeBed,
                _,
            ) => return None,
            _ => Deed::Use,
        };
        (away < REACH).then_some(deed)
    }

    fn can_dismantle(&self, i: usize) -> bool {
        self.bag.selected_stack().is_empty() && self.check_pickup(i).is_ok()
    }

    fn is_door(&self, Cell { x, y }: Cell) -> bool {
        matches!(Tile(self.cells.tile(x, y)), Tile::DOOR | Tile::DOOR_OPEN)
    }

    /// Открытая дверь, в проёме которой стоит герой: её не закрыть.
    fn is_stuck_open(&self, Cell { x, y }: Cell) -> bool {
        let corner = Vec2::new(f64::from(x * 16), f64::from(y * 16));
        self.cells.tile(x, y) == Tile::DOOR_OPEN.0 && self.hero.touches(corner, 16.0)
    }

    fn nearest_door(&self) -> Option<(f64, Cell)> {
        let (x, y) = cell_of(self.hero.position);
        let around = (y - 4..=y + 4).flat_map(|y| (x - 4..=x + 4).map(move |x| Cell { x, y }));
        let doors = around.filter(|&cell| self.is_door(cell));
        let doors = doors.map(|cell| (self.away(cell), cell));
        let doors = doors.filter(|&(away, _)| away < REACH);
        doors.min_by(|(a, _), (b, _)| a.total_cmp(b))
    }

    /// Есть ли у предмета в лапе своё действие на правую кнопку или тап.
    pub fn can_apply(&self) -> bool {
        let held = self.bag.selected_stack();
        let item = self.catalog.item(held.item);
        let works = item.place != Place::None || item.food > 0.;
        !held.is_empty()
            && (works
                || PlantKind::from_seed(held.item).is_some()
                || super::farm::flower::color_of(held.item) != 0)
    }

    /// Постройка, которую это нажатие чинит: помятая или надкушенная под ним, а над помятой — и
    /// облачко с камнем и молотком. Надкушенную издали крутят, как целую (`Player._worn_under`).
    fn worn_at(&self, at: Vec2, placing: bool) -> Option<Cell> {
        let found = self.building_at(self.aim_cell(at)).or_else(|| {
            // Блок под облачком кирка копает, а клетка призрака ждёт своего блока.
            let (x, y) = cell_of(at);
            let digs = !placing && self.cells.solid(self.cells.tile(x, y));
            let is_free = !digs && self.ghost_at(Cell { x, y }).is_none();
            Ladder::new(self).dented_at(at).filter(|_| is_free)
        });
        let Building {
            cell,
            broken,
            hp,
            max_hp,
            ..
        } = self.buildings[found?];
        (broken || hp < max_hp && self.away(cell) < REPAIR_REACH).then_some(cell)
    }

    /// Что значит правая кнопка или палец в этой точке. `None` — решают лапы. Постройку, которая
    /// крутится, они крутят, но палец с киркой (`placing` — ложь) нажимает и на неё, кроме
    /// зеркала. С камнем в лапе чинят и ту, что крутится.
    pub fn tap(&self, at: Vec2, placing: bool) -> Option<Tap> {
        if let Some(room) = self.room() {
            return self.tap_in_room(room, at);
        }
        if self.hero.ride.is_some() {
            return None;
        }
        let aim = self.aim_cell(at);
        let armed = self.bag.selected_stack().item.mends();
        // Без камня у самой постройки своё дело: сундук открывают. А блок ставят и туда, где
        // облачко.
        let mends = |&cell: &Cell| armed || cell != aim && !(placing && self.can_apply());
        let worn = self.worn_at(at, placing).filter(mends);
        if let Some(cell) = worn {
            // У гондолы и у двери домика E своё: чинить — шаг в сторону.
            let deed = Deed::Repair;
            let is_taken = || {
                let thing = Some(Target { cell, deed });
                self.cabin_at_hand().is_some() || self.entrance(cell, thing).is_some()
            };
            if self.away(cell) >= REPAIR_REACH || !armed && is_taken() {
                return Some(Tap::Far);
            } else if !armed {
                return Some(Tap::Arm(cell));
            }
        }
        let cell = worn.unwrap_or(aim);
        let building = self.building_at(cell);
        let turns = worn.is_none() && building.is_some_and(|i| self.buildings[i].turns());
        let mirror = building.is_some_and(|i| self.buildings[i].kind == Kind::Mirror);
        let held = self.catalog.item(self.bag.selected_stack().item).place;
        let pylon = building.is_some_and(|i| self.buildings[i].kind == Kind::Pylon);
        // Вещь в лапе сама знает, что с ней делать: звёздочку бросают, гондолу вешают, ведром
        // черпают воду и смывают кляксу.
        let water = Tile(self.cells.tile(cell.x, cell.y)) == Tile::WATER;
        let own = match held {
            Place::Throw(_) => placing,
            Place::Gondola => placing && pylon,
            Place::Bucket(Bucket::Water) if self.can_rinse(cell) => placing,
            Place::Bucket(_) | Place::Flask => placing && water,
            _ => false,
        };
        // Датчик и огонёк соседа по ярмарке не крутят, а подсматривают.
        if turns && (placing || mirror) && self.neighbor_scheme(cell).is_none() {
            return None;
        }
        let target = self.find_target(cell, true);
        let enters = target.is_some_and(|target| target.deed == Deed::Enter);
        if enters && self.shows_door(at) {
            return Some(Tap::Use);
        } else if own {
            return None;
        }
        let points = |cabin: &Cabin| {
            let from = at - cabin.middle();
            BOX.contains(from.x, from.y)
        };
        if self.cabin_at_hand().is_some_and(points) {
            return Some(Tap::Use);
        }
        let acts = |deed: &Deed| {
            matches!(
                deed,
                Deed::Door
                    | Deed::Open
                    | Deed::Visit
                    | Deed::Heist
                    | Deed::Scheme
                    | Deed::Rent
                    | Deed::Statue
                    | Deed::Collect
                    | Deed::Load
                    | Deed::Use
                    | Deed::Repair
                    | Deed::Launch
                    | Deed::Read
            )
        };
        if let Some(bell) = target.filter(|t| t.deed == Deed::Bell) {
            if placing && self.can_apply() && cell != bell.cell {
                return None;
            }
        }
        if target.is_some_and(|target| target.deed == Deed::Paw) {
            return self.points_at_paw(at).then_some(Tap::Use);
        }
        // По светящейся земле стучат, пока ждут ответа и в лапе нечего поставить. Потом её можно копать, а
        // стучать — клавишей или плашкой.
        let is_floor_free = self.knock_waits() && !(placing && self.can_apply());
        let free = match target.map(|target| target.deed) {
            Some(Deed::Knock) if is_floor_free => Some(self.knock_frame()?),
            Some(Deed::Operate(stop)) => Some((self.stop_place(stop)?, BOX)),
            Some(Deed::Bell) => Some((yard::bell_center(self.land.camp), BOX)),
            Some(Deed::Neighbour) => Some((self.neighbour.pos, BOX)),
            Some(Deed::Aerial) => Some((self.aerial_at_hand()?, BOX)),
            Some(Deed::Lodge) => Some((self.lodger_at_hand()?, BOX)),
            Some(Deed::Postbox) => Some((self.postbox_at_hand()?, BOX)),
            Some(Deed::Clues) => Some((self.clues_at_hand()?, CORK)),
            Some(Deed::Pal) => Some((self.pal_at_hand()?, BOX)),
            Some(Deed::Host) => Some((self.host_at_hand()?.1, BOX)),
            Some(Deed::Guest) => Some((self.guest_at_hand()?, BOX)),
            Some(Deed::Talk) => Some((self.villagers[self.talker()?].body.at, BOX)),
            Some(Deed::Giant) => Some((self.giant.as_ref()?.body.position, giant::FRAME)),
            Some(Deed::Treat) => Some((self.wilds[self.wild_at_hand()?].position, BOX)),
            Some(Deed::Grave) => Some((self.graves[self.grave_near(self.hero.position)?].at, BOX)),
            Some(Deed::Fountain) => Some((self.fountain_at_hand()?, BOX)),
            _ => None,
        };
        let shown = match free {
            Some((place, frame)) => {
                let spot = at - place;
                frame.contains(spot.x, spot.y)
            }
            None => target.is_some_and(|target| target.cell == cell && acts(&target.deed)),
        };
        if shown {
            let mends = target.is_some_and(|target| target.deed == Deed::Repair);
            return Some(if mends { Tap::Mend(cell) } else { Tap::Use });
        } else if !enters && self.shows_far_door(at) {
            return Some(Tap::FarDoor);
        }
        // Издалека игра молчит только о ядре.
        let deed = self.deed(building.filter(|_| !turns)?, 0.0);
        let deed = deed.filter(|deed| acts(deed) && *deed != Deed::Launch);
        deed.map(|_| Tap::Far)
    }

    /// Палец на грядке с волокном или на прессе с панелями, а E до них не достаёт. Обе постройки крутятся, и лапа с киркой
    /// повернула бы их вместо того, чтобы отдать готовое.
    pub fn is_far_yield(&self, at: Vec2) -> bool {
        let Some(i) = self.building_at(self.aim_cell(at)) else {
            return false;
        };
        let away = self.away(self.buildings[i].cell);
        self.deed(i, 0.0) == Some(Deed::Collect) && self.deed(i, away).is_none()
    }

    /// Шаг с клавишей E: `aim` — клетка под курсором, `held` — клавиша зажата.
    pub fn touch(&mut self, aim: Cell, held: bool) -> Option<Reply> {
        self.singer.pointer = center((aim.x, aim.y));
        self.press_key(aim, held, false)
    }

    /// `points` — нажали не клавишу, а показали на вещь в клетке `aim`.
    pub(super) fn press_key(&mut self, aim: Cell, held: bool, points: bool) -> Option<Reply> {
        let mut key = self.key;
        let reply = self.advance_key(&mut key, aim, held, points);
        self.key = key;
        reply
    }

    fn advance_key(&mut self, key: &mut Key, aim: Cell, held: bool, points: bool) -> Option<Reply> {
        let fresh = held && !key.held;
        let last = key.last.take();
        (key.held, key.counts) = (held, false);
        key.rest = (key.rest - STEP).max(0.0);
        if !held {
            (key.used, key.time, key.done) = (false, 0.0, 0.0);
            return None;
        }
        let target = self.find_target(aim, points);
        let task = target.filter(|target| matches!(target.deed, Deed::Launch | Deed::Read));
        let task = task.map(|target| target.cell);
        if task.is_none() || task != key.task {
            (key.task, key.done) = (task, 0.0);
        }
        let Some(Target { cell, deed }) = target else {
            key.time = 0.0;
            return None;
        };
        if fresh {
            self.note_effort();
            self.reach_for(cell);
        }
        let building = self.building_at(cell);
        match (deed, building) {
            (Deed::Repair, Some(i)) => {
                if key.rest > 0.0 {
                    return None;
                }
                (key.used, key.rest) = (true, REPAIR_PERIOD);
                self.repair_held(i);
                return Some(Reply::Repaired(cell));
            }
            _ if key.used => return None,
            (Deed::Operate(stop), _) => {
                key.used = true;
                // В письме окон у приборов нет: дело делают сразу.
                let is_open = fresh && !self.do_deed(stop);
                return is_open.then_some(Reply::Station(stop));
            }
            (Deed::Bell, _) => {
                key.used = true;
                return if fresh { self.touch_bell() } else { None };
            }
            (Deed::Ball, _) => {
                key.used = true;
                let ball = self.ball_beside().filter(|_| fresh)?;
                return Some(Reply::Caught(self.take_ball(ball)));
            }
            (Deed::Giant, _) => {
                key.used = true;
                if fresh {
                    self.pet_giant();
                }
                return None;
            }
            (Deed::Paw, _) => {
                key.used = true;
                if fresh {
                    self.press_paw();
                }
                return None;
            }
            (Deed::Knock, _) => {
                key.used = true;
                if fresh {
                    self.knock_here();
                }
                return None;
            }
            (Deed::Aerial, _) => {
                key.used = true;
                if fresh {
                    self.ask_aerial();
                }
                return None;
            }
            (Deed::Lodge, _) => {
                key.used = true;
                if fresh {
                    self.ask_lodgers();
                }
                return None;
            }
            (Deed::Clues, _) => {
                key.used = true;
                return fresh.then_some(Reply::Clues);
            }
            (Deed::Postbox, _) => {
                key.used = true;
                return fresh.then_some(Reply::Postbox);
            }
            (Deed::Pal, _) => {
                key.used = true;
                return if fresh { self.ask_pal() } else { None };
            }
            (Deed::Host, _) => {
                key.used = true;
                if fresh {
                    self.ask_host();
                }
                return None;
            }
            (Deed::Guest, _) => {
                key.used = true;
                if fresh {
                    self.ask_guest();
                }
                return None;
            }
            (Deed::Ride | Deed::Enter | Deed::Leave | Deed::Handle(_), _) => {
                key.used = true;
                return None;
            }
            (Deed::Pick, _) => {
                key.used = true;
                let plant = self.plant_for(aim).filter(|_| fresh)?;
                self.hear_pick(plant);
                let kind = self.plants[plant].kind;
                return Some(Reply::Picked(kind, self.pick_plant(plant)));
            }
            (Deed::Neighbour, _) => {
                key.used = true;
                return if fresh {
                    let line = self.press_neighbour()?;
                    // В этот же шаг чары могут сменить облачко. Ответ в ленте принадлежит
                    // тому, кто заговорил с Пушком, и уже не меняется.
                    self.said.push(crate::yard::note(&line));
                    Some(Reply::Neighbour)
                } else {
                    None
                };
            }
            (Deed::Talk, _) => {
                key.used = true;
                let npc = self.talker().filter(|_| fresh)?;
                return self.talk_to(npc);
            }
            (Deed::Treat, _) => {
                key.used = true;
                let worm = self.wild_at_hand().filter(|_| fresh)?;
                self.treat_wild(worm);
                return None;
            }
            (Deed::Launch, _) => {
                if self.song_at().is_some() {
                    key.used = true;
                    return None;
                } else if self.rainbow.hold.is_none() && self.rainbow.next_arc().is_some() {
                    key.used = true;
                    return fresh.then_some(Reply::Dim);
                }
                key.done += STEP / rainbow::LAUNCH;
                if key.done < 1.0 {
                    return None;
                }
                key.done = 0.0;
                return self.launch();
            }
            (Deed::Read, _) => {
                key.done += STEP / terminal::READ;
                if key.done < 1.0 {
                    return None;
                }
                (key.done, key.used) = (0.0, true);
                return self.read_terminal(cell);
            }
            (Deed::Grave, _) => {
                key.used = true;
                let grave = self.grave_near(self.hero.position).filter(|_| fresh)?;
                return Some(self.visit_grave(grave));
            }
            (Deed::Fountain, _) => {
                key.used = true;
                return fresh.then(|| self.touch_fountain());
            }
            (Deed::Open, Some(i)) if self.buildings[i].kind == Kind::CatBed => {
                key.used = true;
                if fresh {
                    self.go_to_bed(cell);
                }
                return None;
            }
            (Deed::Collect, Some(i)) => {
                key.used = true;
                return fresh.then(|| self.collect(i, self.hero.position)).flatten();
            }
            (Deed::Visit, Some(i)) => {
                key.used = true;
                return fresh.then(|| self.visit(i)).flatten();
            }
            (Deed::Heist, Some(i)) => {
                key.used = true;
                if fresh {
                    self.press_heist(i);
                }
                return None;
            }
            (Deed::Scheme, _) => {
                key.used = true;
                return fresh.then_some(Reply::Foreign(cell));
            }
            (Deed::Rent, Some(i)) => {
                key.used = true;
                return fresh.then(|| Reply::Rental(self.rent(i)));
            }
            (Deed::Statue, Some(i)) => {
                key.used = true;
                return fresh.then(|| Reply::Statue(i, self.use_statue(i)));
            }
            (Deed::Open, Some(i)) => {
                key.used = true;
                let chest = self.buildings[i].chest.is_some();
                return (fresh || chest).then_some(Reply::Foreign(cell));
            }
            _ => {}
        }
        let Some(i) = building else {
            key.time = 0.0;
            return fresh.then(|| self.switch_door(cell));
        };
        // На горелку и накопитель можно навести уже зажатую клавишу.
        let kind = self.buildings[i].kind;
        let eager = matches!(kind, Kind::Accumulator | Kind::Burner | Kind::Siren);
        let answers = if eager { last != Some(cell) } else { fresh };
        let mut reply = None;
        if deed == Deed::Load {
            reply = self.load(i);
        } else if deed == Deed::Use {
            key.last = eager.then_some(cell);
            reply = answers.then(|| self.operate(i)).flatten();
        }
        let idle = self.can_dismantle(i);
        if key.target != Some(cell) || !idle {
            (key.target, key.time) = (Some(cell), 0.0);
        }
        if idle {
            key.time += STEP;
        }
        key.counts = true;
        if key.time < HOLD {
            return reply;
        }
        key.time = 0.0;
        self.pick_up(i).ok().map(Reply::Taken)
    }

    fn switch_door(&mut self, cell: Cell) -> Reply {
        if self.is_stuck_open(cell) {
            return Reply::Blocked(cell);
        }
        self.toggle_door(cell);
        Reply::Switched(cell)
    }

    /// В обзоре котика нет в проёме. Его сохранённая позиция на улице
    /// нужна для выхода из редактора и не мешает закрыть дверь.
    pub fn editor_door(&mut self, cell: Cell) -> bool {
        if !self.is_workshop() || !crate::paws::inside((cell.x, cell.y)) || !self.is_door(cell) {
            return false;
        }
        self.toggle_door(cell);
        true
    }

    fn toggle_door(&mut self, cell: Cell) {
        let next = match Tile(self.cells.tile(cell.x, cell.y)) {
            Tile::DOOR => Tile::DOOR_OPEN,
            _ => Tile::DOOR,
        };
        self.set_tile(cell.x, cell.y, next.0);
        self.hear_door(cell, next);
    }

    /// Положить вещь из лапы. Пока E зажата, она кладёт снова, как только появится место.
    fn load(&mut self, i: usize) -> Option<Reply> {
        let reply = match self.buildings[i].work {
            Work::Ember(_) => Some(self.add_coal(i)),
            Work::Oven(_) => self.load_oven(i),
            _ => self.load_press(i),
        };
        let reply = reply.filter(|reply| matches!(reply, Reply::Loaded(_)))?;
        self.hear(Sound::Place, -12.0, 1.0);
        Some(reply)
    }

    /// Дать постройке то, что в лапе, или переключить её.
    fn operate(&mut self, i: usize) -> Option<Reply> {
        let Building { kind, cell, .. } = self.buildings[i];
        let held = self.bag.selected_stack().item;
        match kind {
            Kind::Burner if self.is_cold(i) && !self.bell_only => {
                return Some(self.feed_from_bag(i))
            }
            Kind::Burner => return Some(self.stoke(i, self.bag.selected_stack())),
            Kind::Ember if held == Item::COAL => {
                let reply = self.add_coal(i);
                if matches!(reply, Reply::Loaded(_)) {
                    self.hear_at(cell, Sound::Craft, -12.0, 1.0);
                }
                return Some(reply);
            }
            Kind::Pharos => return Some(self.tend_lighthouse(i, held)),
            Kind::Dispenser if held == Item::FLOWER => return Some(self.tie_flower(i)),
            Kind::Barrel => return Some(self.draw_water(i, self.hero.position)),
            Kind::LightBud => return Some(self.pluck(i, self.hero.position)),
            Kind::FlowerLamp => return Some(self.light_lamp(i)),
            Kind::Dynamite | Kind::AtomBomb => return self.tend_fuse(i),
            Kind::Oven => return Some(self.stock_oven(i)),
            Kind::Cauldron => return Some(self.tend_cauldron(i)),
            Kind::WormBurrow => {
                self.visit_burrow(i);
                return None;
            }
            Kind::WormFeeder => {
                self.fill_feeder(i);
                return None;
            }
            Kind::Pylon => {
                self.work_pylon(cell);
                return None;
            }
            Kind::Goal | Kind::Hoop => {
                self.clear_score(i);
                return None;
            }
            Kind::Launcher | Kind::Plate | Kind::SignalLamp => return None,
            _ => self.switch_device(i).or(Some(Reply::Foreign(cell))),
        }
    }

    /// Player.edit_use переключает устройство пустой лапой. В обзоре
    /// не подходим к клетке и не бросаем уголь из рюкзака в огонёк.
    pub fn editor_switch(&mut self, cell: Cell) -> Option<Reply> {
        if !self.is_workshop() {
            return None;
        }
        let i = self.building_at(cell)?;
        let reply = match &self.buildings[i].work {
            Work::SporeBed(_) | Work::Press(_) => self.collect(i, center((cell.x, cell.y)))?,
            Work::Burner(_) => self.stoke(i, Stack::EMPTY),
            Work::Pharos(pharos) if pharos.color == YELLOW => {
                self.tend_lighthouse(i, Stack::EMPTY.item)
            }
            _ => self.switch_device(i)?,
        };
        self.hear(Sound::Pickup, -12., 1.2);
        Some(reply)
    }

    /// Одинаковое действие у пустой лапы на прогулке и в обзоре.
    fn switch_device(&mut self, i: usize) -> Option<Reply> {
        let Building { kind, cell, .. } = self.buildings[i];
        match kind {
            Kind::Lever => self.flip(i),
            Kind::Button => self.press(i),
            Kind::Blinker | Kind::Delay | Kind::Dispenser | Kind::Sensor => self.rotate(i),
            Kind::Siren => return Some(self.sound_siren(i)),
            Kind::Piano => {
                self.play_note(i);
                self.answer_piano(i);
                self.hero.feats.sang = true;
                return Some(Reply::Switched(cell));
            }
            _ if self.toggle(i) => {}
            _ => return None,
        }
        self.hear_switch(i);
        Some(Reply::Switched(cell))
    }

    /// Переключить то, от чего зависит луч. `false` — у постройки такого нет.
    fn toggle(&mut self, i: usize) -> bool {
        let mut known = true;
        self.beams.tune(i, |device| {
            match device {
                Device::Accumulator(store) => store.switch(),
                Device::Mirror { split } => *split = !*split,
                Device::Shutter { yes, .. } => *yes = !*yes,
                Device::Latch { on, .. } => *on = !*on,
                Device::Ember { color, .. } => {
                    *color = if *color == BLUE { RED } else { *color << 1 }
                }
                Device::Glass { filter, .. } => {
                    let now = FILTERS.iter().position(|known| known == filter);
                    *filter = FILTERS[now.map_or(0, |now| (now + 1) % FILTERS.len())];
                }
                // Счёт с нуля. Луч меняется, только если шёл перенос.
                Device::Counter { value, carry, .. } => {
                    *value = 0;
                    return carry.take().is_some();
                }
                _ => {
                    known = false;
                    return false;
                }
            }
            true
        });
        known
    }

    /// Топка у горелки пуста, а в лапе не топливо.
    fn is_cold(&self, i: usize) -> bool {
        let held = self.bag.selected_stack().item;
        matches!(
            &self.buildings[i].work,
            Work::Burner(burner) if burner.is_out() && !burner.burns(held)
        )
    }

    /// Чем котик растопит пустую горелку сам: углём, а в главе — топливом, которого ждёт следующая дуга.
    pub fn kindling(&self) -> Item {
        self.arc_fuel().unwrap_or(Item::COAL)
    }

    /// В пустую топку котик сам достаёт топливо из рюкзака, что бы ни держал в лапе. Нет его — говорит, что топливо
    /// кончилось: выключать там нечего. В Godot и в пустой топке щёлкает рубильник.
    fn feed_from_bag(&mut self, i: usize) -> Reply {
        let cell = self.buildings[i].cell;
        let item = self.kindling();
        let fuel = Stack::new(item, self.bag.count_of(item));
        let taken = self.fire_up(i, fuel);
        if taken == 0 {
            return Reply::Status(cell);
        }
        self.bag.remove(item, taken);
        self.hear_at(cell, Sound::Craft, -12.0, 1.0);
        Reply::Loaded(cell)
    }

    /// Топливо в пустую топку кладут, чтобы горело: выключенную горелку оно заодно включает. Если же топливо в ней
    /// уже лежит, её выключили нарочно. В Godot и пустая ждёт, пока щёлкнут рубильником.
    fn fire_up(&mut self, i: usize, fuel: Stack) -> u32 {
        if let Work::Burner(burner) = &mut self.buildings[i].work {
            burner.enabled |= burner.is_out() && !fuel.is_empty() && !self.bell_only;
        }
        self.feed(i, fuel)
    }

    /// Топливо в лапе — в топку, пустая лапа — рубильник. Другое топливо из топки возвращается
    /// в рюкзак, а то, что уже горело, пропадает. В главе лапа занята стеной или зеркалом, которые только что понадобились:
    /// и с ними горелку включают, а у ядра, где крутят цвета, — и выключают.
    fn stoke(&mut self, i: usize, held: Stack) -> Reply {
        let (is_story, tunes_arcs) = (self.is_story(), self.tunes_arcs());
        let building = &mut self.buildings[i];
        let cell = building.cell;
        let Work::Burner(burner) = &mut building.work else {
            return Reply::Foreign(cell);
        };
        let any_paw = tunes_arcs || is_story && !burner.enabled;
        if held.is_empty() || any_paw && !burner.burns(held.item) {
            burner.enabled = !burner.enabled;
            self.beams.mark_dirty();
            self.feed(i, Stack::EMPTY);
            self.hear_switch(i);
            return Reply::Switched(cell);
        }
        if !burner.burns(held.item) {
            return Reply::Unfit(cell);
        }
        let swapped = burner.make_room(held.item);
        if swapped.is_some() {
            self.beams.mark_dirty();
        }
        for &stack in swapped.iter().flatten() {
            let left = self.bag.add(&self.catalog, stack);
            self.spill(left, center((cell.x, cell.y)).offset(0.0, -4.0), false);
        }
        let taken = self.fire_up(i, held);
        self.spend(taken);
        if taken > 0 || swapped.is_some() {
            let pitch = if swapped.is_some() { 1.15 } else { 1.0 };
            self.hear_at(cell, Sound::Craft, -12.0, pitch);
            Reply::Loaded(cell)
        } else {
            Reply::Full(cell)
        }
    }

    fn add_coal(&mut self, i: usize) -> Reply {
        let cell = self.buildings[i].cell;
        let taken = self.feed_ember(i, self.bag.selected_stack().count);
        if taken == 0 {
            return Reply::Full(cell);
        }
        self.spend(taken);
        Reply::Loaded(cell)
    }

    /// Подбросить в огонёк уголь. Возвращает, сколько влезло.
    pub(super) fn feed_ember(&mut self, i: usize, count: u32) -> u32 {
        let building = &mut self.buildings[i];
        let lit = !building.broken;
        let Work::Ember(ember) = &mut building.work else {
            return 0;
        };
        let room = (EMBER_FUEL_MAX - ember.coal).max(0);
        let taken = count.min(room as u32);
        if taken > 0 {
            ember.coal += taken as i32;
            self.beams.tune(i, |device| match device {
                Device::Ember { on, .. } => core::mem::replace(on, lit) != lit,
                _ => false,
            });
        }
        taken
    }

    /// Вставить линзу, а без неё погасить или зажечь прожектор.
    fn tend_lighthouse(&mut self, i: usize, held: Item) -> Reply {
        let cell = self.buildings[i].cell;
        let Work::Pharos(pharos) = &mut self.buildings[i].work else {
            return Reply::Foreign(cell);
        };
        let lens = held == Item::LENS && !pharos.lens;
        if lens {
            pharos.lens = true;
            self.spend(1);
        } else {
            pharos.lamp_off = !pharos.lamp_off;
        }
        self.relight(i);
        if lens {
            self.hear_at(cell, Sound::Craft, -8.0, 1.2);
            Reply::Loaded(cell)
        } else {
            Reply::Switched(cell)
        }
    }

    /// Потратить столько из лапы.
    pub(super) fn spend(&mut self, count: u32) {
        let held = self.bag.selected;
        self.bag.slots[held].take(count);
    }
}

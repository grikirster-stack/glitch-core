//! Сосед мира просит рисунок у службы, а служба отвечает через папку, как tools/server/keeper_head.py.

use super::*;

/// Мурград, в котором сосед построил всё своё и отдохнул.
fn rested() -> GameWorld {
    let mut tree = found(MURGRAD).save();
    let mut machines = tree.list("machines").to_vec();
    let mut posts = machines.iter_mut();
    let post = posts.find(|machine| machine.text("kind", "") == "KeeperPost");
    let mut head = Variant::Nil;
    head.set("rest", HOUR);
    post.unwrap().set("head", head);
    tree.set("machines", Variant::Array(machines));
    reopened(&tree)
}

fn reopened(tree: &Variant) -> GameWorld {
    let saved = save::decode(&save::encode(tree)).unwrap();
    let mut world = GameWorld::open(saved, PLAYER).unwrap();
    world.take_purse(Purse::default(), 7);
    world.open_to_guests(Chat::Text);
    world
}

/// Сервер, на котором живёт сосед, папка его службы и котик в гостях.
struct Yard {
    ether: Ether,
    server: Server,
    folder: PathBuf,
    cat: Cat,
    steps: u32,
}

impl Yard {
    fn new(world: GameWorld, common: &Path) -> Self {
        let ether = Ether::new(Air::default());
        let mut hall = hall(&ether, world, NOON);
        assert_eq!(hall.open_heads("murgrad"), ["Пончик"]);
        Self {
            server: Server::new(hall, common, "Мурград"),
            folder: common.join("keepers/murgrad"),
            cat: Cat::new(&ether, 2, 77, "Мура"),
            ether,
            steps: 0,
        }
    }

    /// Прожить до такой строки журнала, но не дольше двадцати секунд.
    fn live_until(&mut self, words: &str) {
        for _ in 0..20 * 60 {
            self.steps += 1;
            let (now, clock) = (
                NOON + i64::from(self.steps / 60),
                f64::from(self.steps) / 60.,
            );
            self.server.step(now, clock);
            self.cat.step(Input::default(), Vec::new());
            self.ether.tick();
            let mut journal = self.server.journal.iter();
            if journal.any(|line| line.contains(words)) {
                return;
            }
        }
        panic!("нет «{words}»: {:?}", self.server.journal);
    }

    fn file(&self, name: &str) -> Variant {
        let text = std::fs::read_to_string(self.folder.join(name)).unwrap();
        Variant::from_json(&text).unwrap()
    }

    /// Служба ответила на просьбу, которая лежит в папке, и это уже её просьба номер `answered`.
    fn answer(&self, name: &str) {
        let ask = self.file("ask.json");
        let block = ask.list("palette")[0].text("key", "").to_owned();
        let seq = ask.int("seq", 0);
        let plan = format!(
            r#"{{"v":1,"seq":{seq},"kind":"build","by":"проба","name":"{name}","rows":["AAA","A.A","A.A"],"legend":{{"A":"{block}"}}}}"#
        );
        std::fs::write(self.folder.join("plan.json"), plan).unwrap();
        let state = format!(r#"{{"answered":{seq}}}"#);
        std::fs::write(self.folder.join("head_state.json"), state).unwrap();
    }
}

#[test]
fn the_keeper_asks_the_service_and_every_guest_sees_the_same_building() {
    let common = folder("heads");
    // Мир начали заново, а служба помнит, что ответила уже пятьдесят семь раз.
    let keeper = common.join("keepers/murgrad");
    std::fs::create_dir_all(&keeper).unwrap();
    std::fs::write(keeper.join("head_state.json"), r#"{"answered":57}"#).unwrap();
    let mut yard = Yard::new(rested(), &common);
    yard.live_until("просит придумать постройку");
    let ask = yard.file("ask.json");
    assert_eq!((ask.int("seq", 0), ask.text("kind", "")), (58, "build"));
    assert_eq!(ask.get("world").unwrap().int("players", 0), 1);
    assert!(!ask.to_json().contains("Мура"), "ников в просьбе нет");

    yard.answer("Ворота");
    yard.live_until("строит «Ворота», блоков 7");
    let invented = |world: &GameWorld| world.keeper().unwrap().invented();
    for _ in 0..60 {
        yard.cat.step(Input::default(), Vec::new());
        yard.ether.tick();
    }
    assert_eq!(invented(yard.server.hall.world()), 1);
    assert_eq!(invented(yard.cat.world()), 1);
    assert_eq!(yard.server.hall.repairs(), 0);
    let log = std::fs::read_to_string(keeper.join("log.jsonl")).unwrap();
    for event in [
        r#""event":"ask""#,
        r#""event":"accepted""#,
        r#""name":"Ворота""#,
    ] {
        assert!(log.contains(event), "{event}: {log}");
    }
    drop(yard);
    std::fs::remove_dir_all(common).unwrap();
}

#[test]
fn a_drawing_that_came_while_the_server_was_down_is_not_lost() {
    let common = folder("heads-down");
    let mut yard = Yard::new(rested(), &common);
    yard.live_until("просит придумать постройку");
    let saved = yard.server.hall.save().finish();
    assert_eq!(yard.file("ask.json").int("seq", 0), 1);
    yard.answer("Арка");
    drop(yard);

    let mut yard = Yard::new(reopened(&saved), &common);
    yard.live_until("строит «Арка»");
    assert_eq!(yard.file("ask.json").int("seq", 0), 1, "просьба та же");
    drop(yard);
    std::fs::remove_dir_all(common).unwrap();
}

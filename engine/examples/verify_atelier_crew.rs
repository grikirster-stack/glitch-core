//! Наряд работникам и флаг хозяйства по tools/atelier_crew_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    atelier::{crew_for, guides::CHEST, Atelier},
    canvas::Canvas,
    cat::{patch::Stitch, Pose, Stance},
    dna::{self, Patch},
    godot::{ConfigFile, Variant},
    ninja::Clan,
    terrain::Biome,
    worker,
};

const STANCES: [Stance; 7] = [
    Stance::Free,
    Stance::Sled,
    Stance::Board,
    Stance::BoardDown,
    Stance::BoardUp,
    Stance::Grab,
    Stance::Split,
];

fn profile(case: &Variant) -> usize {
    let mut cfg = ConfigFile::default();
    for (k, v) in &case.get("initial").unwrap().as_dictionary().unwrap().0 {
        cfg.set("atelier", k.as_str().unwrap(), v.clone());
    }
    let state = Atelier::read(&cfg);
    let steps = case.list("steps");
    assert!(!steps.is_empty());
    for step in steps {
        let op = step.list("op");
        match op[0].as_str().unwrap() {
            "open" => {}
            "set" => {
                state.set_crew(&mut cfg, op[1].as_int().unwrap());
            }
            "next" => {
                let next = state.next_crew(state.crew(&cfg));
                state.set_crew(&mut cfg, next as i64);
            }
            _ => panic!("Неизвестный шаг {op:?}"),
        }
        let selected = state.crew(&cfg);
        assert_eq!(selected as i64, step.int("crew", -1), "{op:?}");
        assert_eq!(state.next_crew(selected) as i64, step.int("next", -1));
        assert_eq!(state.outfits() as i64, step.int("outfits", -1));
        let cells = state.crew_cells(selected).unwrap_or(&[0; 56]);
        assert_eq!(
            cells.as_slice(),
            step.get("cells").unwrap().as_bytes().unwrap(),
            "{op:?}"
        );
        state.write(&mut cfg);
        assert_eq!(cfg.get("atelier", "wardrobe"), step.get("wardrobe"));
        assert_eq!(state.crew(&cfg), selected);
    }
    steps.len()
}

fn main() {
    let mut recording = Recording::open();
    let data = recording.variant();
    let cases = data.list("cases");
    let steps: usize = cases.iter().map(profile).sum();
    assert_eq!(steps, 60);
    let mut canvas = Canvas::default();
    let heart: Patch = CHEST[0].cells().try_into().unwrap();
    let mut commands = 0;
    let mut flags = 0;
    let frames = recording.u16();
    assert_eq!(frames, 224);
    for index in 0..frames {
        let frame = recording.variant();
        let uid = frame.get("uid").unwrap().as_int().unwrap();
        let online = frame.flag("online", false);
        let patterns = frame.flag("patterns", false);
        let cells = dna::patch(frame.get("code").unwrap().as_str().unwrap());
        let fabric = cells.as_ref().map(|cells| Stitch {
            cells,
            light: 0,
            shine: frame.int("shine", -1).try_into().unwrap(),
        });
        // У чужого работника рисунок из списка игроков. У хозяина в этом случае сердечко.
        let local = if online && uid == 42 {
            Some(Stitch {
                cells: &heart,
                light: 0,
                shine: 0,
            })
        } else {
            fabric
        };
        let cloth = crew_for(Some(uid), online, patterns, 0, local, |id| {
            if id == 42 {
                fabric
            } else {
                None
            }
        });
        let visible = cloth.is_some();
        assert_eq!(
            frame.get("visible"),
            Some(&Variant::Bool(visible)),
            "кадр {index}, хозяин {uid}"
        );
        let pose = Pose {
            facing: frame.int("facing", 0) as i32,
            walk: frame.float("walk", 0.),
            breath: frame.float("breath", 0.),
            speed: frame.float("speed", 0.),
            air: frame.flag("air", false),
            work: frame.flag("work", false),
            crouch: frame.flag("crouch", false),
            stance: STANCES[frame.int("stance", -1) as usize],
        };
        let band = frame.int("band", -1);
        let clan = (band >= 0).then(|| Clan::of(Biome::ALL[band as usize]));
        let name = frame.int("name", -1).try_into().unwrap();
        let flash = frame.float("flash", 0.);
        canvas.clear();
        worker::cat_stitched(&mut canvas, &pose, name, clan.as_ref(), cloth, flash);
        commands += recording.check(&canvas, (index, uid, name, pose, band, flash));
        canvas.clear();
        if let Some(stitch) = cloth {
            worker::flag(&mut canvas, stitch);
            flags += 1;
        }
        let n = recording.check(&canvas, ("флаг", index, uid));
        assert_eq!(n > 0, visible);
        commands += n;
    }
    recording.finish();
    println!(
        "Профилей {}, шагов {steps}, работников {frames}, флагов {flags}, команд {commands}",
        cases.len()
    );
}

//! Голос Linux — `spd-say` из speech-dispatcher: он стоит почти в каждой системе с рабочим столом. Нет его — читать некому.

use mur_episode::narrator::{
    voice::{Speaker, Voice},
    Report, Speech,
};
use std::process::{Child, Command, Stdio};

struct Dispatcher {
    program: &'static str,
    /// Программа живёт, пока её слова звучат.
    speaks: Option<Child>,
    is_missing: bool,
}

/// Просьба к программе. Тон и громкость у неё от −100 до 100.
fn words(speech: &Speech) -> [String; 6] {
    [
        "--wait".into(),
        format!("--language={}", speech.lang),
        format!("--pitch={}", i32::from(speech.tone) * 8),
        format!("--volume={}", i32::from(speech.loud) * 2 - 100),
        "--".into(),
        speech.text.clone(),
    ]
}

impl Dispatcher {
    fn command(&self) -> Command {
        let mut command = Command::new(self.program);
        command.stdin(Stdio::null());
        command.stdout(Stdio::null()).stderr(Stdio::null());
        command
    }
}

impl Speaker for Dispatcher {
    fn say(&mut self, speech: &Speech) {
        let child = self.command().args(words(speech)).spawn();
        self.is_missing = child.is_err();
        self.speaks = child.ok();
    }

    /// Слова уже у службы, и если закрыть программу, она их договорит. Поэтому просим замолчать саму службу.
    fn hush(&mut self) {
        if let Some(mut child) = self.speaks.take() {
            let _ = self.command().arg("--cancel").status();
            let _ = child.kill();
            let _ = child.wait();
        }
    }

    fn report(&mut self) -> Report {
        if let Some(child) = &mut self.speaks {
            match child.try_wait() {
                Ok(None) => {}
                // Служба не отвечает — голоса нет.
                Ok(Some(status)) => {
                    self.is_missing = !status.success();
                    self.speaks = None;
                }
                Err(_) => self.speaks = None,
            }
        }
        Report {
            is_busy: self.speaks.is_some(),
            is_missing: self.is_missing,
        }
    }
}

fn dispatcher(program: &'static str) -> Voice {
    Voice::start(move || {
        Some(Dispatcher {
            program,
            speaks: None,
            is_missing: false,
        })
    })
}

pub fn start() -> Voice {
    dispatcher("spd-say")
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_episode::narrator::Order;
    use std::{
        fs,
        os::unix::fs::PermissionsExt,
        path::Path,
        thread,
        time::{Duration, Instant},
    };

    fn say(text: &str) -> Speech {
        Speech {
            text: text.into(),
            lang: "ru",
            tone: -8,
            loud: 45,
        }
    }

    fn wait(voice: &Voice) -> Duration {
        let from = Instant::now();
        while voice.report().is_busy && from.elapsed() < Duration::from_secs(20) {
            thread::sleep(Duration::from_millis(5));
        }
        from.elapsed()
    }

    #[test]
    fn the_program_is_asked_in_its_own_measures() {
        let told = [
            "--wait",
            "--language=ru",
            "--pitch=-64",
            "--volume=-10",
            "--",
            "-мяу",
        ];
        assert_eq!(words(&say("-мяу")), told);
    }

    /// Вместо `spd-say` — сценарий, который пишет, о чём его просили: настоящий голос на сборочной машине не стоит.
    #[test]
    fn the_program_speaks_is_cancelled_and_may_fail() {
        let dir = std::env::temp_dir().join(format!("mur-voice-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let (program, notes) = (dir.join("say"), dir.join("notes"));
        let script = format!(
            "#!/bin/sh\nfor last; do :; done\necho \"$last\" >> '{}'\n\
             case \"$last\" in долго) exec sleep 30;; ошибка) exit 1;; esac\n",
            notes.display()
        );
        fs::write(&program, script).unwrap();
        fs::set_permissions(&program, fs::Permissions::from_mode(0o755)).unwrap();
        let path: &'static Path = Box::leak(program.into_boxed_path());
        let voice = dispatcher(path.to_str().unwrap());
        voice.obey(Order::Say(say("мяу")));
        wait(&voice);
        assert_eq!(voice.report(), Report::default());
        voice.obey(Order::Say(say("долго")));
        thread::sleep(Duration::from_millis(300));
        assert!(voice.report().is_busy);
        voice.obey(Order::Hush);
        assert!(wait(&voice) < Duration::from_secs(10), "на полуслове");
        voice.obey(Order::Say(say("ошибка")));
        wait(&voice);
        assert!(voice.report().is_missing);
        drop(voice);
        let told = fs::read_to_string(&notes).unwrap();
        assert_eq!(told, "мяу\nдолго\n--cancel\nошибка\n");
        fs::remove_dir_all(&dir).unwrap();

        let nobody = dispatcher("/no/such/program");
        nobody.obey(Order::Say(say("мяу")));
        wait(&nobody);
        assert!(nobody.report().is_missing);
    }
}

//! Что Windows запускает сама, когда человек вошёл в систему. Взрослый видит этот список в диспетчере задач, на вкладке
//! «Автозагрузка», и может выключить там и дверь.
use super::{wide, Handle};
use std::{ffi::c_void, io, path::Path};

const LIST: &str = r"Software\Microsoft\Windows\CurrentVersion\Run";
const NAME: &str = "MurGlitchDoor";
/// Длиннее этого строку из списка Windows не запустит.
const LONGEST: usize = 260;

#[link(name = "advapi32")]
extern "system" {
    fn RegSetKeyValueW(
        key: Handle,
        folder: *const u16,
        name: *const u16,
        kind: u32,
        data: *const c_void,
        size: u32,
    ) -> i32;
    fn RegDeleteKeyValueW(key: Handle, folder: *const u16, name: *const u16) -> i32;
}

/// HKEY_CURRENT_USER: список только этого человека, и прав взрослого на него не нужно.
fn own() -> Handle {
    0x8000_0001_u32 as i32 as isize as Handle
}

/// Открывать дверь вместе с компьютером или больше не открывать.
pub fn at_boot(program: &Path, on: bool) -> io::Result<()> {
    write(LIST, program, on)
}

fn write(list: &str, program: &Path, on: bool) -> io::Result<()> {
    const TEXT: u32 = 1;
    const MISSING: i32 = 2;
    let (list, name) = (wide(list), wide(NAME));
    let line = format!("\"{}\" --door", program.display());
    if on && line.encode_utf16().count() > LONGEST {
        return Err(io::Error::other("путь к игре слишком длинный"));
    }
    let line = wide(&line);
    // SAFETY: строки кончаются нулём и живут до возврата, а размер — в байтах вместе с нулём.
    let code = unsafe {
        if on {
            let size = 2 * line.len() as u32;
            RegSetKeyValueW(
                own(),
                list.as_ptr(),
                name.as_ptr(),
                TEXT,
                line.as_ptr().cast(),
                size,
            )
        } else {
            RegDeleteKeyValueW(own(), list.as_ptr(), name.as_ptr())
        }
    };
    match code {
        0 => Ok(()),
        MISSING if !on => Ok(()),
        code => Err(io::Error::from_raw_os_error(code)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::process::Command;

    /// Что записано в списке: спрашиваем саму Windows. `None` — ничего.
    fn known(list: &str) -> Option<String> {
        let list = format!(r"HKCU\{list}");
        let answer = Command::new("reg")
            .args(["query", &list, "/v", NAME])
            .output();
        let answer = answer.unwrap();
        let words = String::from_utf8_lossy(&answer.stdout).into_owned();
        answer.status.success().then(|| words.trim().to_owned())
    }

    /// Список здесь свой: настоящий у того, на чьём компьютере идёт проверка, не тронут.
    #[test]
    fn the_door_is_written_into_the_list_and_out_of_it() {
        let list = format!(r"Software\MurGlitchTest-{}", std::process::id());
        let game = Path::new(r"C:\Игры и мечты\mur-glitch.exe");
        write(&list, game, false).expect("убирать нечего — и это не ошибка");
        write(&list, game, true).unwrap();
        // Кавычки держат путь с пробелами одним куском.
        let line = known(&list).expect("строка в списке");
        assert!(
            line.contains("REG_SZ") && line.ends_with("mur-glitch.exe\" --door"),
            "{line}"
        );
        write(&list, Path::new(r"D:\mur-glitch.exe"), true).unwrap();
        assert!(known(&list)
            .unwrap()
            .ends_with(r#""D:\mur-glitch.exe" --door"#));
        write(&list, game, false).unwrap();
        assert_eq!(known(&list), None);
        let long = "долгий путь".repeat(30);
        assert!(write(&list, Path::new(&long), true).is_err() && known(&list).is_none());
        let folder = format!(r"HKCU\{list}");
        let gone = Command::new("reg").args(["delete", &folder, "/f"]).output();
        assert!(gone.unwrap().status.success());
    }
}

use std::{cell::RefCell, fs, mem::size_of, path::PathBuf, ptr::null_mut};
use tactra::{score, Point};
use windows_sys::Win32::{
    Foundation::*,
    Graphics::Gdi::*,
    System::LibraryLoader::GetModuleHandleW,
    UI::{
        Controls::{Dialogs::*, DRAWITEMSTRUCT},
        Input::{KeyboardAndMouse::*, *},
        WindowsAndMessaging::*,
    },
};

#[derive(Default)]
struct State {
    rules: Vec<(String, Vec<Point>)>,
    recording: Option<String>,
    enabled: bool,
    path: Vec<Point>,
    preview: Vec<Point>,
    blocked: bool,
}
thread_local! { static STATE:RefCell<State> = RefCell::default(); }
fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain([0]).collect()
}
fn file() -> std::io::Result<PathBuf> {
    let dir = PathBuf::from(std::env::var_os("LOCALAPPDATA").ok_or(std::io::ErrorKind::NotFound)?)
        .join("Tactra");
    fs::create_dir_all(&dir)?;
    Ok(dir.join("gestures.txt"))
}
fn valid(exe: &str) -> bool {
    let p = std::path::Path::new(exe);
    p.is_absolute()
        && p.extension().is_some_and(|x| x.eq_ignore_ascii_case("exe"))
        && !exe.contains(['\n', '\r', '\t', '\0'])
}
fn parse(text: &str) -> Option<Vec<(String, Vec<Point>)>> {
    text.lines()
        .map(|line| {
            let mut parts = line.split('\t');
            let app = parts.next()?;
            let path = parts
                .map(|p| {
                    let (x, y) = p.split_once(',')?;
                    Some([x.parse::<f32>().ok()?, y.parse::<f32>().ok()?])
                })
                .collect::<Option<Vec<_>>>()?;
            (valid(app)
                && (2..=4096).contains(&path.len())
                && path.iter().flatten().all(|v| v.is_finite()))
            .then(|| (app.to_owned(), path))
        })
        .collect()
}
fn persist(rules: &[(String, Vec<Point>)]) -> std::io::Result<()> {
    use std::fmt::Write;
    let mut text = String::new();
    for (app, path) in rules {
        text.push_str(app);
        for [x, y] in path {
            write!(text, "\t{x},{y}").unwrap();
        }
        text.push('\n');
    }
    let target = file()?;
    let temp = target.with_extension("tmp");
    fs::write(&temp, text)?;
    fs::rename(temp, target)
}
unsafe fn status(h: HWND, s: &str) {
    SetDlgItemTextW(h, 105, wide(s).as_ptr());
}
unsafe fn refresh(h: HWND) {
    SendDlgItemMessageW(h, 101, LB_RESETCONTENT, 0, 0);
    STATE.with_borrow(|s| {
        for (app, _) in &s.rules {
            let name = app.rsplit('\\').next().unwrap_or(app);
            SendDlgItemMessageW(h, 101, LB_ADDSTRING, 0, wide(name).as_ptr() as isize);
        }
    });
}
unsafe fn register(h: HWND) {
    let on = STATE.with_borrow(|s| s.enabled || s.recording.is_some());
    let device = RAWINPUTDEVICE {
        usUsagePage: 1,
        usUsage: 2,
        dwFlags: if on { RIDEV_INPUTSINK } else { RIDEV_REMOVE },
        hwndTarget: if on { h } else { null_mut() },
    };
    if RegisterRawInputDevices(&device, 1, size_of::<RAWINPUTDEVICE>() as u32) == 0 {
        status(h, "Pointer input unavailable. Check device support.")
    }
}
unsafe fn choose(h: HWND) {
    let mut buf = [0u16; 32768];
    let filter = wide("Applications\0*.exe\0");
    let mut dialog = OPENFILENAMEW {
        lStructSize: size_of::<OPENFILENAMEW>() as u32,
        hwndOwner: h,
        lpstrFile: buf.as_mut_ptr(),
        nMaxFile: buf.len() as u32,
        lpstrFilter: filter.as_ptr(),
        Flags: OFN_FILEMUSTEXIST | OFN_NOCHANGEDIR,
        ..Default::default()
    };
    if GetOpenFileNameW(&mut dialog) != 0 {
        let path =
            String::from_utf16_lossy(&buf[..buf.iter().position(|&v| v == 0).unwrap_or(buf.len())]);
        if !valid(&path) {
            status(h, "Choose a local .exe file.");
            return;
        }
        STATE.with_borrow_mut(|s| {
            s.recording = Some(path);
            s.path.clear();
        });
        register(h);
        status(h, "Recording • Hold Right Ctrl and draw to save.");
    }
}
fn finish(s: &mut State) -> &'static str {
    s.preview = std::mem::take(&mut s.path);
    if !s.preview.iter().any(|p| p[0].hypot(p[1]) >= 45.) {
        return "Draw a larger gesture.";
    }
    let mut best = None;
    let (mut first, mut second) = (1., 1.);
    for (exe, path) in &s.rules {
        let d = score(&s.preview, path);
        if d < first {
            second = first;
            first = d;
            best = Some(exe);
        } else if d < second {
            second = d
        }
    }
    if s.recording.is_some() {
        if first < 0.05 {
            return "Too similar. Draw another gesture.";
        }
        s.rules
            .push((s.recording.take().unwrap(), s.preview.clone()));
        if persist(&s.rules).is_err() {
            s.recording = s.rules.pop().map(|p| p.0);
            return "Save failed. Check local storage.";
        }
        return "Saved. Enable gestures to use it.";
    }
    if s.enabled && first < 0.13 && second - first > 0.018 {
        if let Some(exe) = best {
            return if std::process::Command::new(exe).spawn().is_ok() {
                "Launched"
            } else {
                "Could not open app."
            };
        }
    }
    "No clear match"
}
unsafe fn draw(item: &DRAWITEMSTRUCT) {
    let dc = item.hDC;
    let bg = CreateSolidBrush(0x2B2213);
    FillRect(dc, &item.rcItem, bg);
    DeleteObject(bg);
    STATE.with_borrow(|s| {
        let path = if s.path.is_empty() {
            &s.preview
        } else {
            &s.path
        };
        if path.len() < 2 {
            return;
        }
        let mut lo = [0f32; 2];
        let mut hi = lo;
        for p in path {
            for i in 0..2 {
                lo[i] = lo[i].min(p[i]);
                hi[i] = hi[i].max(p[i]);
            }
        }
        let w = item.rcItem.right as f32;
        let h = item.rcItem.bottom as f32;
        let scale = 0.8 * (w / (hi[0] - lo[0]).max(1.)).min(h / (hi[1] - lo[1]).max(1.));
        let pts: Vec<_> = path
            .iter()
            .map(|p| POINT {
                x: (w / 2. + (p[0] - (hi[0] + lo[0]) / 2.) * scale) as i32,
                y: (h / 2. + (p[1] - (hi[1] + lo[1]) / 2.) * scale) as i32,
            })
            .collect();
        let pen = CreatePen(PS_SOLID, (w / 90.).max(2.) as i32, 0xe9e258);
        let old = SelectObject(dc, pen);
        Polyline(dc, pts.as_ptr(), pts.len() as i32);
        SelectObject(dc, old);
        DeleteObject(pen);
    });
}
unsafe extern "system" fn dialog(h: HWND, msg: u32, w: usize, l: isize) -> isize {
    match msg {
        WM_INITDIALOG => {
            let loaded = file().and_then(|p| {
                if p.try_exists()? {
                    fs::read_to_string(p)
                } else {
                    Ok(String::new())
                }
            });
            if let Some(rules) = loaded.ok().and_then(|text| parse(&text)) {
                STATE.with_borrow_mut(|s| s.rules = rules);
                refresh(h);
            } else {
                STATE.with_borrow_mut(|s| s.blocked = true);
                status(h, "Cannot load gestures. Saving disabled.")
            }
        }
        WM_DRAWITEM if w == 104 => draw(&*(l as *const DRAWITEMSTRUCT)),
        WM_COMMAND => match w & 65535 {
            2 => {
                EndDialog(h, 0);
            }
            101 if w >> 16 == LBN_SELCHANGE as usize => {
                let i = SendDlgItemMessageW(h, 101, LB_GETCURSEL, 0, 0) as usize;
                STATE.with_borrow_mut(|s| {
                    if let Some(rule) = s.rules.get(i) {
                        s.preview.clone_from(&rule.1)
                    }
                });
                InvalidateRect(GetDlgItem(h, 104), null_mut(), 0);
            }
            102 => {
                let i = SendDlgItemMessageW(h, 101, LB_GETCURSEL, 0, 0) as usize;
                if i != usize::MAX
                    && MessageBoxW(
                        h,
                        wide("Remove this gesture?").as_ptr(),
                        wide("Tactra").as_ptr(),
                        MB_YESNO,
                    ) == IDYES
                {
                    let ok = STATE.with_borrow_mut(|s| {
                        if i >= s.rules.len() {
                            return false;
                        }
                        let old = s.rules.remove(i);
                        if persist(&s.rules).is_err() {
                            s.rules.insert(i, old);
                            return false;
                        }
                        true
                    });
                    if ok {
                        refresh(h)
                    } else {
                        status(h, "Remove failed.")
                    }
                }
            }
            103 => {
                STATE.with_borrow_mut(|s| {
                    s.enabled = !s.enabled;
                    s.path.clear()
                });
                register(h);
            }
            106 if !STATE.with_borrow(|s| s.blocked) => choose(h),
            107 => {
                STATE.with_borrow_mut(|s| {
                    s.recording = None;
                    s.path.clear()
                });
                register(h);
                status(h, "Recording cancelled.")
            }
            _ => return 0,
        },
        WM_INPUT => {
            if GetAsyncKeyState(VK_RCONTROL as i32) < 0 {
                let mut input = RAWINPUT::default();
                let mut size = size_of::<RAWINPUT>() as u32;
                if GetRawInputData(
                    l as _,
                    RID_INPUT,
                    &mut input as *mut _ as _,
                    &mut size,
                    size_of::<RAWINPUTHEADER>() as u32,
                ) == size
                    && input.header.dwType == RIM_TYPEMOUSE
                {
                    let m = input.data.mouse;
                    if m.usFlags == 0 && (m.lLastX != 0 || m.lLastY != 0) {
                        STATE.with_borrow_mut(|s| {
                            if s.path.is_empty() {
                                s.path.push([0., 0.]);
                                SetTimer(h, 1, 10, None);
                            }
                            let p = *s.path.last().unwrap();
                            if s.path.len() < 4096 {
                                s.path
                                    .push([p[0] + m.lLastX as f32, p[1] + m.lLastY as f32]);
                            }
                        });
                        if IsIconic(h) == 0 {
                            InvalidateRect(GetDlgItem(h, 104), null_mut(), 0);
                        }
                    }
                }
            }
            return 0;
        }
        WM_TIMER if w == 1 => {
            if GetAsyncKeyState(VK_RCONTROL as i32) >= 0 {
                KillTimer(h, 1);
                if STATE.with_borrow(|s| !s.path.is_empty()) {
                    let teaching = STATE.with_borrow(|s| s.recording.is_some());
                    status(h, STATE.with_borrow_mut(finish));
                    if teaching {
                        refresh(h);
                        register(h);
                    }
                }
            }
        }
        WM_CLOSE => {
            EndDialog(h, 0);
        }
        _ => return 0,
    }
    1
}
pub unsafe fn run() {
    if DialogBoxParamW(
        GetModuleHandleW(null_mut()),
        100 as _,
        null_mut(),
        Some(dialog),
        0,
    ) == -1
    {
        MessageBoxW(
            null_mut(),
            wide("Could not start Tactra. Check the dialog resource.").as_ptr(),
            wide("Tactra").as_ptr(),
            MB_ICONERROR,
        );
    }
}

mod thumb;
use rv_core::{Lane, Queue};
use std::{
    collections::HashMap,
    env,
    ffi::OsStr,
    fs,
    io::{self, BufRead, Write},
    path::{Path, PathBuf},
    sync::{
        Arc, Condvar, Mutex,
        atomic::{AtomicBool, Ordering},
        mpsc,
    },
    thread,
};
// The GUI speaks slash-separated UTF-8 on Windows and native bytes on Unix.
#[cfg(unix)]
fn wire(path: &Path) -> std::borrow::Cow<'_, [u8]> {
    use std::os::unix::ffi::OsStrExt;
    path.as_os_str().as_bytes().into()
}
#[cfg(windows)]
fn wire(path: &Path) -> std::borrow::Cow<'_, [u8]> {
    path.to_string_lossy()
        .replace('\\', "/")
        .into_bytes()
        .into()
}
#[cfg(unix)]
fn path_from_wire(data: &[u8]) -> io::Result<PathBuf> {
    use std::os::unix::ffi::OsStrExt;
    Ok(OsStr::from_bytes(data).into())
}
#[cfg(windows)]
fn path_from_wire(data: &[u8]) -> io::Result<PathBuf> {
    Ok(std::str::from_utf8(data).map_err(io::Error::other)?.into())
}

type Tasks = (Mutex<State>, Condvar);
struct State {
    q: Queue,
    pending: HashMap<u64, (PathBuf, bool)>,
    active: HashMap<u64, Arc<AtomicBool>>,
}
fn send(tag: &str, bytes: &[u8]) -> io::Result<()> {
    let mut out = io::stdout().lock();
    out.write_all(tag.as_bytes())?;
    out.write_all(bytes)?;
    out.write_all(&[0])?;
    out.flush()
}
fn worker(tasks: Arc<Tasks>, root: Option<PathBuf>) {
    loop {
        let (job, path, force, cancelled) = {
            let mut state = tasks.0.lock().unwrap();
            loop {
                if let Some(job) = state.q.take(0) {
                    if let Some((p, f)) = state.pending.remove(&job.id) {
                        let flag = Arc::new(AtomicBool::new(false));
                        state.active.insert(job.id, flag.clone());
                        break (job, p, f, flag);
                    }
                } else {
                    state = tasks.1.wait(state).unwrap()
                }
            }
        };
        let result = root
            .as_deref()
            .and_then(|r| thumb::make(&path, r, force, &cancelled).ok());
        let (status, dst) = match result {
            Some((dst, true)) => ("H", dst),
            Some((dst, false)) => ("W", dst),
            None => ("F", path),
        };
        let current = {
            let mut s = tasks.0.lock().unwrap();
            s.active.remove(&job.id);
            s.q.current(job) && !cancelled.load(Ordering::Relaxed)
        };
        if current && send(&format!("{status}{}\t", job.id), &wire(&dst)).is_err() {
            return;
        }
    }
}
// Read directories independently of thumbnail requests. Each flushed batch is
// one atomic write with respect to the two worker threads.
fn scan(input: PathBuf) -> io::Result<()> {
    let direct = input.is_file();
    let dir = if direct {
        input.parent().unwrap_or(&input)
    } else {
        &input
    };
    let entries = fs::read_dir(dir)?;
    send("B", &wire(dir))?;
    let mut batch = Vec::with_capacity(32768);
    let mut n = 0;
    let mut limit = 64;
    let mut push = |path: &std::path::Path| -> io::Result<()> {
        batch.push(b'P');
        batch.extend_from_slice(&wire(path));
        batch.push(0);
        n += 1;
        if n == limit {
            batch.push(b'L');
            send("", &batch)?;
            batch.clear();
            n = 0;
            limit = 512;
        }
        Ok(())
    };
    if direct {
        push(&input)?;
    }
    for entry in entries.flatten() {
        let path = entry.path();
        if path != input
            && !entry.file_name().as_encoded_bytes().starts_with(b".")
            && path.to_str().is_some()
            && rv_core::supported(&path)
            && entry.file_type().is_ok_and(|t| t.is_file())
        {
            push(&path)?;
        }
    }
    batch.push(b'D');
    send("", &batch)
}

fn backend() -> io::Result<()> {
    let root = thumb::root();
    if let Some(p) = root.clone() {
        thread::spawn(move || {
            loop {
                let _ = thumb::trim(&p, 512 << 20);
                thread::sleep(std::time::Duration::from_secs(300));
            }
        });
    }
    send("X", include_bytes!("../../../desktop/formats.txt"))?;
    let (tx, rx) = mpsc::channel();
    thread::spawn(move || {
        for input in rx {
            if let Err(e) = scan(input) {
                let _ = send("E", e.to_string().as_bytes());
            }
        }
    });
    let tasks = Arc::new((
        Mutex::new(State {
            q: Queue::new(256, 2),
            pending: HashMap::new(),
            active: HashMap::new(),
        }),
        Condvar::new(),
    ));
    for _ in 0..2 {
        let pair = tasks.clone();
        let root = root.clone();
        thread::spawn(move || worker(pair, root));
    }
    for frame in io::stdin().lock().split(0) {
        let frame = frame?;
        let Some((&op, data)) = frame.split_first() else {
            continue;
        };
        if op == b'S' {
            let mut s = tasks.0.lock().unwrap();
            s.q.reset();
            s.pending.clear();
            for active in s.active.values() {
                active.store(true, Ordering::Relaxed);
            }
            tx.send(path_from_wire(data)?).map_err(io::Error::other)?;
        } else {
            // Paths are byte strings, independent of the current sort order.
            let mut fields = data.splitn(2, |&b| b == b' ');
            let Some(id) = fields
                .next()
                .and_then(|s| std::str::from_utf8(s).ok()?.parse::<u64>().ok())
            else {
                continue;
            };
            let mut s = tasks.0.lock().unwrap();
            if op == b'C' {
                s.pending.remove(&id);
                s.q.cancel(id);
                if let Some(flag) = s.active.get(&id) {
                    flag.store(true, Ordering::Relaxed);
                }
                continue;
            }
            let Some(path) = fields.next().map(path_from_wire).transpose()? else {
                continue;
            };
            if s.pending.len() < 256
                && s.q.offer(
                    id,
                    if op == b'T' {
                        Lane::Visible
                    } else {
                        Lane::Selected
                    },
                    1,
                )
            {
                s.pending.insert(id, (path, op == b'R'));
                tasks.1.notify_one();
            } else {
                drop(s);
                send(&format!("F{id}\t"), &wire(&path))?;
            }
        }
    }
    Ok(())
}
fn main() -> io::Result<()> {
    let arg = env::args_os().nth(1);
    if arg.as_deref() == Some(OsStr::new("--backend")) {
        return backend();
    }
    Err(io::Error::other(
        "Start the Kadrilux application instead of the worker.",
    ))
}

#[test]
fn unicode_protocol_roundtrip() {
    let path = Path::new("Фото 旅行/雪.png");
    assert_eq!(path_from_wire(&wire(path)).unwrap(), path);
    assert_eq!(&*wire(path), "Фото 旅行/雪.png".as_bytes());
}

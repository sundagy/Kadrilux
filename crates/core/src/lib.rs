use std::path::Path;
pub fn supported(path: &Path) -> bool {
    use std::{collections::HashSet, sync::OnceLock};
    static EXTENSIONS: OnceLock<HashSet<&'static str>> = OnceLock::new();
    let extensions = EXTENSIONS.get_or_init(|| {
        include_str!("../../../desktop/formats.txt")
            .lines()
            .flat_map(|line| line.split_ascii_whitespace().skip(1))
            .collect()
    });
    path.extension()
        .and_then(|x| x.to_str())
        .is_some_and(|s| extensions.contains(s.to_ascii_lowercase().as_str()))
}
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Stamp {
    pub dev: u64,
    pub inode: u64,
    pub size: u64,
    pub modified_ns: i64,
    pub changed_ns: i64,
}
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Plan {
    Decode,
    VerifyBytes,
    Reuse,
}
/// A visible entry is provisional until the current bytes have been checked.
pub fn plan(old: Option<Stamp>, new: Stamp, visible: bool, force: bool) -> Plan {
    if force || old != Some(new) {
        Plan::Decode
    } else if visible {
        Plan::VerifyBytes
    } else {
        Plan::Reuse
    }
}
#[derive(Debug, PartialEq, Eq, PartialOrd, Ord, Clone, Copy)]
pub enum Lane {
    Selected,
    Visible,
    Prefetch,
}
#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub struct Job {
    pub id: u64,
    pub epoch: u64,
    pub lane: Lane,
    pub cost: usize,
}
pub struct Queue {
    epoch: u64,
    cap: usize,
    budget: usize,
    jobs: Vec<Job>,
}
impl Queue {
    pub fn new(cap: usize, budget: usize) -> Self {
        Self {
            epoch: 0,
            cap,
            budget,
            jobs: vec![],
        }
    }
    pub fn cancel(&mut self, id: u64) {
        self.jobs.retain(|job| job.id != id);
    }
    pub fn reset(&mut self) {
        self.epoch += 1;
        self.jobs.clear()
    }
    pub fn offer(&mut self, id: u64, lane: Lane, cost: usize) -> bool {
        if cost > self.budget || self.cap == 0 {
            return false;
        }
        if let Some(i) = self.jobs.iter().position(|j| j.id == id) {
            if self.jobs[i].lane <= lane {
                return false;
            }
            self.jobs.remove(i);
        }
        let pos = self.jobs.partition_point(|j| j.lane <= lane);
        if pos >= self.cap {
            return false;
        }
        self.jobs.insert(
            pos,
            Job {
                id,
                lane,
                cost,
                epoch: self.epoch,
            },
        );
        self.jobs.truncate(self.cap);
        true
    }
    pub fn take(&mut self, in_use: usize) -> Option<Job> {
        if self.jobs.first()?.cost > self.budget.checked_sub(in_use)? {
            return None;
        }
        Some(self.jobs.remove(0))
    }
    pub fn current(&self, job: Job) -> bool {
        job.epoch == self.epoch
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use Lane::*;
    #[test]
    fn extensions() {
        assert!(supported(Path::new("x.JpEg")));
        for ext in [
            "AVIF", "WEBP", "tif", "NEF", "HEIC", "svg", "dng", "JXL", "gif",
        ] {
            assert!(supported(Path::new(&format!("тест.{ext}"))));
        }
        assert!(!supported(Path::new("x.jpg.txt")))
    }
    #[test]
    fn replacement() {
        let s = Stamp {
            dev: 1,
            inode: 1,
            size: 2,
            modified_ns: 3,
            changed_ns: 4,
        };
        assert_eq!(
            plan(Some(s), Stamp { changed_ns: 5, ..s }, true, false),
            Plan::Decode
        );
        assert_eq!(plan(Some(s), s, true, false), Plan::VerifyBytes);
        assert_eq!(plan(Some(s), s, true, true), Plan::Decode);
        assert_eq!(plan(None, s, false, false), Plan::Decode);
    }
    #[test]
    fn priority() {
        let mut q = Queue::new(2, 100);
        q.offer(4, Prefetch, 4);
        q.offer(2, Visible, 5);
        q.offer(1, Selected, 90);
        assert!(!q.offer(7, Prefetch, 5));
        assert_eq!(q.take(0).unwrap().id, 1);
        assert_eq!(q.take(0).unwrap().id, 2);
        assert!(q.take(0).is_none());
    }
    #[test]
    fn stale() {
        let mut q = Queue::new(2, 100);
        q.offer(9, Selected, 50);
        let old = q.take(0).unwrap();
        q.reset();
        assert!(!q.current(old))
    }
    #[test]
    fn budget() {
        let mut q = Queue::new(3, 100);
        assert!(!q.offer(8, Visible, 101));
        q.offer(3, Visible, 50);
        assert!(q.take(51).is_none());
        assert_eq!(q.take(50).unwrap().id, 3)
    }
    #[test]
    fn promote() {
        let mut q = Queue::new(2, 100);
        q.offer(4, Prefetch, 1);
        q.offer(2, Visible, 3);
        q.offer(4, Selected, 5);
        assert_eq!(q.take(0).unwrap().id, 4);
        assert_eq!(q.take(0).unwrap().id, 2);
        assert_eq!(q.take(0), None)
    }
}

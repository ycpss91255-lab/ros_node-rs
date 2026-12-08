//! Readiness report (doc/node-spec.md, "就緒與健康檢查").
//!
//! The node reports itself: at start it deletes its old ready file (one left
//! by a container restart must not count as ready); once initialisation
//! (parameters, endpoints, core) is done it writes the ready file holding
//! its PID; on a normal exit it deletes it. The check command `node_ready`
//! only reads that local state ([`is_ready`]).
//!
//! The ready file is `<dir>/<name>`: `<dir>` is `$ROS_NODE_READY_DIR`, or
//! [`DEFAULT_DIR`] when unset; `<name>` is the node's full name without the
//! leading `/`, other `/` replaced by `.` (`/t/ros_node` -> `t.ros_node`).
//! This is a runtime convention, not a ROS parameter.
//!
//! ```ignore
//! let mut readiness = node_ros::ready::Readiness::begin(&node)?;
//! // ... declare parameters, create endpoints, set up the core ...
//! readiness.ready()?;
//! executor.spin(SpinOptions::default());
//! readiness.finish()?;
//! ```

use std::ffi::OsString;
use std::fs;
use std::io::{self, ErrorKind};
use std::path::{Path, PathBuf};

use rclrs::Node;

/// Environment variable naming the ready file directory.
pub const DIR_ENV: &str = "ROS_NODE_READY_DIR";
/// Ready file directory when [`DIR_ENV`] is unset or empty.
pub const DEFAULT_DIR: &str = "/tmp/ros_node_ready";

/// The ready file directory: `$ROS_NODE_READY_DIR` or [`DEFAULT_DIR`].
pub fn ready_dir() -> PathBuf {
    dir_from(std::env::var_os(DIR_ENV))
}

fn dir_from(env: Option<OsString>) -> PathBuf {
    match env {
        Some(dir) if !dir.is_empty() => PathBuf::from(dir),
        _ => PathBuf::from(DEFAULT_DIR),
    }
}

/// File name for a node full name: `/t/ros_node` -> `t.ros_node`.
/// `None` for an empty name.
pub fn file_name(node_full_name: &str) -> Option<String> {
    let name = node_full_name.strip_prefix('/').unwrap_or(node_full_name);
    if name.is_empty() {
        return None;
    }
    Some(name.replace('/', "."))
}

/// The ready file of a node in [`ready_dir`].
pub fn ready_file(node_full_name: &str) -> Option<PathBuf> {
    file_name(node_full_name).map(|n| ready_dir().join(n))
}

/// True when the ready file exists, holds a PID and that process is alive.
pub fn is_ready(ready_file: &Path) -> bool {
    match fs::read_to_string(ready_file) {
        Ok(content) => content.trim().parse::<u32>().is_ok_and(pid_alive),
        Err(_) => false,
    }
}

/// The process exists and is not a zombie (Linux /proc).
fn pid_alive(pid: u32) -> bool {
    if pid == 0 {
        return false;
    }
    match fs::read_to_string(format!("/proc/{pid}/stat")) {
        // "<pid> (<comm>) <state> ...": comm may hold spaces or ')'.
        Ok(stat) => stat
            .rfind(')')
            .and_then(|i| stat[i + 1..].trim_start().chars().next())
            .is_some_and(|state| state != 'Z' && state != 'X'),
        Err(_) => false,
    }
}

/// One node's ready file: created by [`Readiness::begin`], written by
/// [`Readiness::ready`], deleted by [`Readiness::finish`] or on drop.
#[derive(Debug)]
pub struct Readiness {
    path: PathBuf,
    written: bool,
}

impl Readiness {
    /// Call right after the node is created: deletes the node's old ready
    /// file, if any.
    pub fn begin(node: &Node) -> io::Result<Self> {
        let fqn = node.fully_qualified_name();
        let path = ready_file(&fqn)
            .ok_or_else(|| io::Error::new(ErrorKind::InvalidInput, format!("node name '{fqn}'")))?;
        Self::at(path)
    }

    /// Like [`begin`](Self::begin), for an explicit ready file path.
    pub fn at(path: PathBuf) -> io::Result<Self> {
        remove(&path)?;
        Ok(Self {
            path,
            written: false,
        })
    }

    /// The ready file path.
    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Call once initialisation is complete: writes this process's PID to
    /// the ready file (creating its directory). The file appears whole: it
    /// is written beside it and renamed into place.
    pub fn ready(&mut self) -> io::Result<()> {
        if let Some(dir) = self.path.parent() {
            fs::create_dir_all(dir)?;
        }
        let pid = std::process::id();
        let mut tmp = self.path.clone().into_os_string();
        tmp.push(format!(".{pid}.tmp"));
        fs::write(&tmp, format!("{pid}\n"))?;
        self.written = true;
        fs::rename(&tmp, &self.path).inspect_err(|_| {
            let _ = fs::remove_file(&tmp);
        })
    }

    /// Deletes the ready file (normal exit). Dropping does the same, but
    /// ignores errors.
    pub fn finish(mut self) -> io::Result<()> {
        self.written = false;
        remove(&self.path)
    }
}

impl Drop for Readiness {
    fn drop(&mut self) {
        if self.written {
            let _ = remove(&self.path);
        }
    }
}

fn remove(path: &Path) -> io::Result<()> {
    match fs::remove_file(path) {
        Err(e) if e.kind() != ErrorKind::NotFound => Err(e),
        _ => Ok(()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn file_name_rule() {
        assert_eq!(file_name("/t/ros_node").as_deref(), Some("t.ros_node"));
        assert_eq!(file_name("/ros_node").as_deref(), Some("ros_node"));
        assert_eq!(file_name("a/b/c").as_deref(), Some("a.b.c"));
        assert_eq!(file_name("/"), None);
        assert_eq!(file_name(""), None);
    }

    #[test]
    fn dir_env_or_default() {
        assert_eq!(dir_from(None), PathBuf::from(DEFAULT_DIR));
        assert_eq!(dir_from(Some("".into())), PathBuf::from(DEFAULT_DIR));
        assert_eq!(dir_from(Some("/r".into())), PathBuf::from("/r"));
    }

    #[test]
    fn own_pid_is_alive_pid_zero_is_not() {
        assert!(pid_alive(std::process::id()));
        assert!(!pid_alive(0));
    }
}

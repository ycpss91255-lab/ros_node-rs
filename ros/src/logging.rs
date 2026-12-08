//! Forwards `log` records to the node's ROS logger, so they reach rosout
//! (doc/node-spec.md, "log"). The core logs through the `log` crate only;
//! install the forwarder once, right after the node is created:
//!
//! ```ignore
//! node_ros::logging::install(&node)?;
//! ```
//!
//! Level mapping: trace/debug -> DEBUG, info -> INFO, warn -> WARN,
//! error -> ERROR. Which records are printed is up to the ROS logger's
//! level (`--log-level`), not to `log`'s filter.

use log::{Level, LevelFilter, Log, Metadata, Record, SetLoggerError};
use rclrs::{LogSeverity, Logger, Node, ToLogParams};

/// The ROS severity a `log` level is forwarded with.
pub fn severity(level: Level) -> LogSeverity {
    match level {
        Level::Trace | Level::Debug => LogSeverity::Debug,
        Level::Info => LogSeverity::Info,
        Level::Warn => LogSeverity::Warn,
        Level::Error => LogSeverity::Error,
    }
}

/// Makes `node`'s ROS logger the process-wide `log` logger. Fails if a
/// `log` logger is already installed.
pub fn install(node: &Node) -> Result<(), SetLoggerError> {
    log::set_boxed_logger(Box::new(RosLog {
        logger: node.logger().clone(),
    }))?;
    // Pass everything on; the ROS logger applies its own level.
    log::set_max_level(LevelFilter::Trace);
    Ok(())
}

struct RosLog {
    logger: Logger,
}

impl Log for RosLog {
    fn enabled(&self, _: &Metadata) -> bool {
        true
    }

    fn log(&self, record: &Record) {
        rclrs::log!(
            self.logger.severity(severity(record.level())),
            "{}",
            record.args()
        );
    }

    fn flush(&self) {}
}

//! Pure-Rust core of the node. Must not depend on rclrs or any ROS crate,
//! so it builds and tests without a ROS environment.

/// The example node's processing: puts a fixed prefix in front of each input.
///
/// The prefix comes from the parameter `processing.prefix`; the ROS layer
/// reads it and hands it over, the core never sees parameters.
#[derive(Debug, Clone)]
pub struct Prefixer {
    prefix: String,
}

impl Prefixer {
    pub fn new(prefix: impl Into<String>) -> Self {
        Self {
            prefix: prefix.into(),
        }
    }

    /// `prefix + input`.
    pub fn process(&self, input: &str) -> String {
        let mut out = String::with_capacity(self.prefix.len() + input.len());
        out.push_str(&self.prefix);
        out.push_str(input);
        out
    }
}

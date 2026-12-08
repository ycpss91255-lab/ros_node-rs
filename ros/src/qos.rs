//! QoS of a port, taken from parameters (doc/node-spec.md, "QoS").
//!
//! Port `<port>` of direction `<input|output>` reads the mandatory
//! parameters `qos.<dir>.<port>.{reliability,durability,history,depth}`;
//! their defaults live in the repo parameter file, never in code. A missing
//! or invalid value is an error that names the parameter.

use std::fmt;
use std::sync::Arc;

use rclrs::{MandatoryParameter, Node, QoSProfile};

/// The QoS profile of one port, plus the parameters it was read from.
///
/// Keeps the parameters declared: rclrs undeclares a parameter when its
/// handle is dropped, so hold the `PortQos` as long as the node uses it.
pub struct PortQos {
    profile: QoSProfile,
    _reliability: MandatoryParameter<Arc<str>>,
    _durability: MandatoryParameter<Arc<str>>,
    _history: MandatoryParameter<Arc<str>>,
    _depth: MandatoryParameter<i64>,
}

impl PortQos {
    /// The profile to create the publisher or subscription with.
    pub fn profile(&self) -> QoSProfile {
        self.profile
    }
}

impl fmt::Debug for PortQos {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_tuple("PortQos").field(&self.profile).finish()
    }
}

/// A QoS parameter is missing, has the wrong type or an invalid value.
#[derive(Debug)]
pub struct QosError {
    param: String,
    reason: String,
}

impl QosError {
    /// Full parameter name, e.g. `qos.output.data.reliability`.
    pub fn param(&self) -> &str {
        &self.param
    }
}

impl fmt::Display for QosError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "QoS parameter '{}': {}", self.param, self.reason)
    }
}

impl std::error::Error for QosError {}

/// QoS of input port `port`, from parameters `qos.input.<port>.*`.
pub fn input(node: &Node, port: &str) -> Result<PortQos, QosError> {
    declare(node, "input", port)
}

/// QoS of output port `port`, from parameters `qos.output.<port>.*`.
pub fn output(node: &Node, port: &str) -> Result<PortQos, QosError> {
    declare(node, "output", port)
}

fn declare(node: &Node, dir: &str, port: &str) -> Result<PortQos, QosError> {
    let base = format!("qos.{dir}.{port}");
    let reliability = string_param(node, &base, "reliability")?;
    let durability = string_param(node, &base, "durability")?;
    let history = string_param(node, &base, "history")?;
    let depth_name = format!("{base}.depth");
    let depth = node
        .declare_parameter::<i64>(depth_name.as_str())
        .mandatory()
        .map_err(|e| QosError {
            param: depth_name.clone(),
            reason: e.to_string(),
        })?;

    let mut profile = QoSProfile::topics_default();
    profile = match &*reliability.0.get() {
        "reliable" => profile.reliable(),
        "best_effort" => profile.best_effort(),
        v => return Err(invalid(reliability.1, v, "reliable | best_effort")),
    };
    profile = match &*durability.0.get() {
        "volatile" => profile.volatile(),
        "transient_local" => profile.transient_local(),
        v => return Err(invalid(durability.1, v, "volatile | transient_local")),
    };
    let depth_value = depth.get();
    let depth_u32 = u32::try_from(depth_value)
        .ok()
        .filter(|d| *d >= 1)
        .ok_or_else(|| QosError {
            param: depth_name.clone(),
            reason: format!("invalid value {depth_value} (expected an integer >= 1)"),
        })?;
    profile = match &*history.0.get() {
        "keep_last" => profile.keep_last(depth_u32),
        "keep_all" => profile.keep_all(),
        v => return Err(invalid(history.1, v, "keep_last | keep_all")),
    };

    Ok(PortQos {
        profile,
        _reliability: reliability.0,
        _durability: durability.0,
        _history: history.0,
        _depth: depth,
    })
}

fn string_param(
    node: &Node,
    base: &str,
    key: &str,
) -> Result<(MandatoryParameter<Arc<str>>, String), QosError> {
    let name = format!("{base}.{key}");
    match node
        .declare_parameter::<Arc<str>>(name.as_str())
        .mandatory()
    {
        Ok(p) => Ok((p, name)),
        Err(e) => Err(QosError {
            param: name,
            reason: e.to_string(),
        }),
    }
}

fn invalid(param: String, value: &str, expected: &str) -> QosError {
    QosError {
        param,
        reason: format!("invalid value '{value}' (expected {expected})"),
    }
}

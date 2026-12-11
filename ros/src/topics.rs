//! Topic names of a node's ports, taken from parameters (doc/node-spec.md,
//! "topic 名稱覆蓋").
//!
//! The name of port `<port>` is the mandatory parameter
//! `topics.<input|output>.<port>`; its default (`~/input/<port>`,
//! `~/output/<port>`) lives in the repo parameter file, never in code. The
//! value is handed to rcl as is, so rcl expands `~`, and a remap rule
//! `-r ~/input/<port>:=...` only matches while the parameter keeps that
//! default: `-p` wins over `-r` without any merge logic here.

use std::fmt;
use std::sync::{Arc, Mutex, Weak};

use rclrs::{DeclarationError, MandatoryParameter, Node, NodeState};

/// The topic name of one port, plus the parameter it was read from.
///
/// Keeps the parameter declared: rclrs undeclares a parameter when its
/// handle is dropped, so hold the `Topic` as long as the node uses it.
pub struct Topic {
    name: Arc<str>,
    _param: MandatoryParameter<Arc<str>>,
    _claim: Arc<()>,
}

impl Topic {
    /// The parameter value, e.g. `~/input/in`, to pass to rcl unchanged.
    pub fn as_str(&self) -> &str {
        &self.name
    }
}

impl fmt::Display for Topic {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.name)
    }
}

impl fmt::Debug for Topic {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_tuple("Topic").field(&self.name).finish()
    }
}

/// The topic parameter could not be declared (e.g. no value in any
/// parameter file nor on the command line).
#[derive(Debug)]
pub struct TopicError {
    param: String,
    kind: ErrorKind,
}

#[derive(Debug)]
enum ErrorKind {
    Declaration(DeclarationError),
    PortClash {
        port: String,
        dir: &'static str,
        other: &'static str,
    },
}

impl TopicError {
    /// Full parameter name, e.g. `topics.input.in`.
    pub fn param(&self) -> &str {
        &self.param
    }
}

impl fmt::Display for TopicError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match &self.kind {
            ErrorKind::Declaration(source) => {
                write!(f, "topic parameter '{}': {source}", self.param)
            }
            ErrorKind::PortClash { port, dir, other } => write!(
                f,
                "topic parameter '{}': port '{port}' is already an {other} port of this node; \
                 a port name must be unique across input and output, so {dir} port '{port}' is rejected",
                self.param
            ),
        }
    }
}

impl std::error::Error for TopicError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match &self.kind {
            ErrorKind::Declaration(source) => Some(source),
            ErrorKind::PortClash { .. } => None,
        }
    }
}

/// Topic of input port `port`, from parameter `topics.input.<port>`.
pub fn input(node: &Node, port: &str) -> Result<Topic, TopicError> {
    declare(node, "input", port)
}

/// Topic of output port `port`, from parameter `topics.output.<port>`.
pub fn output(node: &Node, port: &str) -> Result<Topic, TopicError> {
    declare(node, "output", port)
}

struct Claim {
    node: Weak<NodeState>,
    dir: &'static str,
    port: String,
    held: Weak<()>,
}

static CLAIMS: Mutex<Vec<Claim>> = Mutex::new(Vec::new());

fn declare(node: &Node, dir: &'static str, port: &str) -> Result<Topic, TopicError> {
    let param = format!("topics.{dir}.{port}");
    let mut claims = CLAIMS.lock().unwrap_or_else(|e| e.into_inner());
    claims.retain(|c| c.held.strong_count() > 0 && c.node.strong_count() > 0);
    let me = Arc::downgrade(node);
    if let Some(c) = claims
        .iter()
        .find(|c| c.node.ptr_eq(&me) && c.port == port && c.dir != dir)
    {
        return Err(TopicError {
            param,
            kind: ErrorKind::PortClash {
                port: port.to_owned(),
                dir,
                other: c.dir,
            },
        });
    }
    let p = node
        .declare_parameter::<Arc<str>>(param.as_str())
        .mandatory()
        .map_err(|source| TopicError {
            param: param.clone(),
            kind: ErrorKind::Declaration(source),
        })?;
    let claim = Arc::new(());
    claims.push(Claim {
        node: me,
        dir,
        port: port.to_owned(),
        held: Arc::downgrade(&claim),
    });
    Ok(Topic {
        name: p.get(),
        _param: p,
        _claim: claim,
    })
}

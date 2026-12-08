//! Example node `ros_node`: subscribes `~/input/data`, publishes
//! `~/output/data` (std_msgs/String). Each output is the input after the
//! core's processing (node_core::Prefixer). Topic names and the prefix are
//! mandatory parameters: their values come from config/ros_node.param.yaml
//! (or a later layer), never from code.

use std::process::ExitCode;
use std::sync::Arc;

use node_core::Prefixer;
use node_ros::rclrs::*;
use ros_env::std_msgs::msg::String as StringMsg;

const NODE_NAME: &str = "ros_node";
const PREFIX_PARAM: &str = "processing.prefix";

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("{NODE_NAME}: {e}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let context = Context::default_from_env()?;
    let mut executor = context.create_basic_executor();
    let node = executor.create_node(NODE_NAME)?;

    // Every handle stays alive until spin returns: rclrs undeclares a
    // parameter when its handle is dropped.
    let input = node_ros::topics::input(&node, "data")?;
    let output = node_ros::topics::output(&node, "data")?;
    let prefix = node
        .declare_parameter::<Arc<str>>(PREFIX_PARAM)
        .mandatory()
        .map_err(|e| format!("parameter '{PREFIX_PARAM}': {e}"))?;

    let core = Prefixer::new(&*prefix.get());
    let publisher = node.create_publisher::<StringMsg>(output.as_str())?;
    let _subscription = node.create_subscription(input.as_str(), move |msg: StringMsg| {
        let out = StringMsg {
            data: core.process(&msg.data),
        };
        if let Err(e) = publisher.publish(out) {
            eprintln!("{NODE_NAME}: publish failed: {e}");
        }
    })?;

    executor.spin(SpinOptions::default()).first_error()?;
    Ok(())
}

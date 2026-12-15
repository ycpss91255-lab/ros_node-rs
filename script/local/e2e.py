import os
import re
import signal
import subprocess
import time
from pathlib import Path

import rclpy
import yaml
from std_msgs.msg import String

PKG = os.environ["PKG"]
NODE = "ros_node"
EXAMPLE = Path("/tmp/example")
NODE_FULL_NAME = f"/{NODE}"
READY_DIR = Path(os.getenv("ROS_NODE_READY_DIR") or "/tmp/ros_node_ready")
READY = READY_DIR / NODE_FULL_NAME.removeprefix("/").replace("/", ".")


def exchange():
    rclpy.init()
    node = rclpy.create_node("e2e")
    received = []
    sub = node.create_subscription(String, f"{NODE_FULL_NAME}/output/out", received.append, 10)
    pub = node.create_publisher(String, f"{NODE_FULL_NAME}/input/in", 10)
    deadline = time.monotonic() + 30
    while not (pub.get_subscription_count() and node.count_publishers(sub.topic_name)):
        if time.monotonic() >= deadline:
            rclpy.shutdown()
            return None
        time.sleep(0.1)
    pub.publish(String(**yaml.safe_load((EXAMPLE / "input.yaml").read_text())))
    while not received and time.monotonic() < deadline:
        rclpy.spin_once(node, timeout_sec=0.2)
    rclpy.shutdown()
    return received[0].data if received else None


def run():
    expected = yaml.safe_load((EXAMPLE / "expected.yaml").read_text())
    expected["output"] = os.getenv("E2E_EXPECTED_OUTPUT", expected["output"])
    launch = subprocess.Popen(
        ["timeout", "--foreground", "--kill-after=5", "90", "ros2", "launch", PKG,
         f"{NODE}.launch.xml", f"deploy_param_file:={EXAMPLE}/deploy.param.yaml"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
    )
    ready = None
    ready_file_seen = False
    output = None
    try:
        deadline = time.monotonic() + 30
        while launch.poll() is None and time.monotonic() < deadline:
            ready = subprocess.run(
                [f"/opt/app/install/{PKG}/lib/{PKG}/node_ready", NODE_FULL_NAME],
                timeout=5, stderr=subprocess.DEVNULL,
            ).returncode
            if ready == 0:
                ready_file_seen = READY.is_file()
                output = exchange()
                break
            time.sleep(0.2)
    finally:
        launch.send_signal(signal.SIGINT)
        log, _ = launch.communicate()

    failure = re.search(r"process has died .*exit code (-?\d+)", log)
    node_exit = int(failure[1]) if failure else None
    if re.search(rf"\[{NODE}-\d+\]: process has finished cleanly", log):
        node_exit = 0
    actual = {
        "node_ready": ready,
        "output": output,
        "node_exit": node_exit,
        "launch_exit": launch.returncode,
        "ready_file_removed": ready_file_seen and not READY.exists(),
    }
    for key, value in actual.items():
        print(f"{key}：{value!r}／{expected[key]!r}／完全相同")
    if actual != expected:
        print(log, end="")
        return False
    return True


if __name__ == "__main__":
    raise SystemExit(0 if run() else 1)

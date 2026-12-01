#!/bin/bash
# 自动定位仓库根目录，严格按照从底层到顶层的顺序 Source
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source /opt/ros/humble/setup.bash
source "${SCRIPT_DIR}/aimdk_v1.1.0/install/setup.bash"
source "${SCRIPT_DIR}/deploy/install/setup.bash"

# 激活 Python RL 运行环境
source "${SCRIPT_DIR}/aimrl_sdk/.venv/bin/activate"

echo "Deployed Workspace Activated (${SCRIPT_DIR})."

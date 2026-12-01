#!/bin/bash
# 严格按照从底层到顶层的顺序 Source
source /opt/ros/humble/setup.bash
source ~/Desktop/x2ultraDeploy/aimdk_v1.1.0/install/setup.bash
source ~/Desktop/x2ultraDeploy/deploy/install/setup.bash

# 激活 Python RL 运行环境
source ~/Desktop/x2ultraDeploy/aimrl_sdk/.venv/bin/activate

echo "Deployed Workspace Activated."

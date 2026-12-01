# x2ultraDeploy (AimDK v1.1.0)

基于 [Link-U-OS/rl_deploy](https://github.com/Link-U-OS/rl_deploy.git) 适配智元灵犀 **X2 Ultra（31-DoF）** 的强化学习仿真（Sim2Sim）与真机（Off-board）部署框架。

* **`main` 分支**：已适配官方 **AimDK v1.1.0 (`gfaf4c94`)** 协议层，真机验证通过（适配 `release-lx2501_3_t3d5-soc0-v1.1.5` 等 v1.1.x 系统固件）。
* **`v0.9` 分支**：保留早期 AimDK v0.9 (`lx2501_3-v0.9.0.4`) 版本。

---

## 一、环境要求

* **操作系统**：Ubuntu 22.04 LTS
* **ROS 2**：Humble
* **CMake**：`>= 3.24` 且 `< 4.0`（若系统自带 3.22，可通过 `uv tool install "cmake>=3.24,<4.0"` 安装到 `~/.local/bin`）
* **Python 包管理**：`uv`

---

## 二、目录结构

```text
x2ultraDeploy/
├── aimdk_v1.1.0/        # [协议层] 官方 AimDK v1.1.0 ROS 2 消息 (aimdk_msgs) 与例程
├── aimrl_sdk/           # [Python SDK 层] 基于 pybind11 + AimRT 的轻量封装
├── mujoco_sim/          # [仿真层] AimRT + MuJoCo 仿真器（编译输出到 mujoco_sim_install/）
├── deploy/              # [核心运控层] ros2_control 硬件接口 (legged_system) 与 RL 控制器 (rl_controllers)
├── assets/              # README 配图
└── env.sh               # 一键激活工作空间环境（自动定位仓库路径）
```

---

## 三、首次编译构建

以下命令均在仓库根目录执行（使用相对路径，无需手动修改绝对路径）：

### 1. 编译协议层 `aimdk_v1.1.0`
```bash
cd aimdk_v1.1.0
source /opt/ros/humble/setup.bash
PYTHONNOUSERSITE=1 colcon build
cd ..
```

### 2. 配置 `aimrl_sdk` 虚拟环境
```bash
cd aimrl_sdk
source /opt/ros/humble/setup.bash
source ../aimdk_v1.1.0/install/setup.bash
uv sync
cd ..
```

### 3. 编译 MuJoCo 仿真器
```bash
cd mujoco_sim
source /opt/ros/humble/setup.bash
source ../aimdk_v1.1.0/install/setup.bash
source ../aimrl_sdk/.venv/bin/activate
./build.sh
cd ..
```
> 若拉取依赖时出现 `SSL connect error / unexpected eof while reading`，请切换代理节点或全局模式后重试。

### 4. 编译运控部署工作空间 `deploy`
```bash
cd deploy
source /opt/ros/humble/setup.bash
source ../aimdk_v1.1.0/install/setup.bash
source ../aimrl_sdk/.venv/bin/activate
PYTHONNOUSERSITE=1 colcon build
cd ..
```

### 快速激活环境
后续每次打开新终端，在仓库根目录直接执行即可（`env.sh` 会自动定位当前仓库路径）：
```bash
source env.sh
```

---

## 四、本地 MuJoCo 仿真测试

> 若此前刚跑过真机测试，切回本地仿真前请先执行 `unset FASTRTPS_DEFAULT_PROFILES_FILE && ros2 daemon stop`。

### 终端 1：启动仿真器
```bash
cd mujoco_sim_install/bin
source /opt/ros/humble/setup.bash
./start_x2ultra.sh
```
![MuJoCo 仿真界面](assets/image.png)

通信测试（另开终端可选验证）：
```bash
source env.sh
ros2 topic echo /aima/hal/joint/head/state --once
```
正常输出应包含 v1.1.0 协议字段（`error_code: 0`）：
```yaml
joints:
- name: head_yaw_joint
  position: ...
  velocity: ...
  effort: 0.0
  error_code: 0
- name: head_pitch_joint
  position: ...
  velocity: ...
  effort: 0.0
  error_code: 0
```

### 终端 2：启动 RL 运控节点
```bash
source env.sh
cd deploy
bash install/deploy_assets/scripts/start_rl_control_sim_ros2.sh
```
等待终端打印 `Configured and activated rl_controllers`。

### 终端 3：启动虚拟摇杆
```bash
source env.sh
cd deploy
python3 install/deploy_assets/scripts/joy_interface.py
```
![虚拟摇杆界面](assets/image_1.png)

操作顺序（每次切换间隔 `> 0.5s`）：
1. 点击 **`Start/Stop Control`**（`DEFAULT → LIE`，机器人平滑归位到默认姿态）；
2. 点击 **`Mode Switch`**（`LIE → STAND`，进入站立位控）；
3. 点击 **`Enter Walk Mode`**（`STAND → WALK`，12 维腿控行走）或 **`Enter DreamWaQ Mode`**（`STAND → DREAMWAQ`，31 维全身爬楼模式）。

![站立与行走](assets/image_2.png)
![行走模式](assets/image_3.png)
![DreamWaQ 楼梯模式](assets/x2dwaq_mujoco.png)

---

## 五、Off-board 真机部署流程

> **安全提醒**：首次上机务必**吊装保护**，旁边留人随时准备拍硬件急停。

### 1. 网络配置
* 用网线直连上位机与机器人网口；
* 上位机有线网卡配置静态 IP：**`10.0.1.2`**，子网掩码 **`255.255.255.0`**（与 `deploy/ros_dds_configuration.xml` 白名单一致）。

### 2. 关闭自带运控（终端 1 — SSH 登录机器人）
先用机器人自带运控将姿态调至接近自然站立并拉紧吊绳，再停止内置 `mc`：
```bash
ssh agi@10.0.1.40
aima em stop-app mc
```
可在上位机确认底层命令通道已释放（`Publisher count: 0`）：
```bash
source env.sh
export ROS_LOCALHOST_ONLY=0
export FASTRTPS_DEFAULT_PROFILES_FILE=$PWD/deploy/ros_dds_configuration.xml
ros2 daemon stop
ros2 topic info /aima/hal/joint/leg/command
```

### 3. 启动真机 RL 运控（终端 2 — 上位机）
```bash
source env.sh
cd deploy
USE_FASTRTPS_PROFILE=1 bash install/deploy_assets/scripts/start_rl_control_real_ros2.sh
```
> 默认加载 `x2_baseline`；如需切换配置可追加参数，如 `controllers_config:=x2_dreamwaq`。

### 4. 启动虚拟摇杆（终端 3 — 上位机）
```bash
source env.sh
export ROS_LOCALHOST_ONLY=0
export FASTRTPS_DEFAULT_PROFILES_FILE=$PWD/deploy/ros_dds_configuration.xml
cd deploy
python3 install/deploy_assets/scripts/joy_interface.py
```

### 5. 上机与安全退出顺序
* **悬空验证**：`Start/Stop Control`（`DEFAULT → LIE`）→ `Mode Switch`（`LIE → STAND`）→ `Enter Walk Mode` / `Enter DreamWaQ Mode` 验证正常后，点 `Position Control Mode` 退回 `STAND`。
* **落地行走**：在 `STAND` 状态下缓慢下放踩稳地面，再次点击 `Enter Walk Mode` / `Enter DreamWaQ Mode`，激活 `Deadman Button` 后轻推摇杆控制移动（暂未接入实体手柄）。
* **安全退出**：
  1. 在地面先点 **`Position Control Mode`** 切回 `STAND` 站稳；
  2. 拉紧吊绳离地后再点 **`Start/Stop Control`** 脱力（`DEFAULT`）；
  3. 终端 2/3 `Ctrl+C` 退出，终端 1 执行 `aima em start-app mc` 恢复自带运控。

> 实测网线直连 ROS 2 通信频率稳定在 ~500 Hz（抖动 ~0.1 ms），Baseline 与 DreamWaQ 两个模型均已验证可上实机。

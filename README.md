# x2ultraDeploy

基于 [Link-U-OS/rl_deploy](https://github.com/Link-U-OS/rl_deploy.git) 适配智元灵犀 **X2 Ultra（31-DoF）** 的强化学习仿真（MuJoCo Sim2Sim）与真机（Off-board）部署框架，协议层基于官方 **AimDK v1.1.0 (`gfaf4c94`)**，已实测兼容 X2 `release-lx2501_3_t3d5-soc0-v1.1.5` 系统固件。

---

## 一、功能架构与目录结构

```mermaid
flowchart LR
    JOY["joy_interface.py\n虚拟摇杆 / /cmd_vel"] --> CTRL["rl_controllers\n5 状态 FSM + ONNX 推理 (50Hz)"]
    CTRL <--> HW["legged_system\n31-DoF 混合阻抗读写 (500Hz)"]
    HW <--> PROTO["aimdk_msgs v1.1.0\nROS 2 DDS / Iceoryx"]
    PROTO <--> SIM["mujoco_sim\nAimRT + MuJoCo 仿真"]
    PROTO <--> REAL["X2 Ultra 真机\n网线直连 10.0.1.2 ↔ 10.0.1.40"]
```

```text
x2ultraDeploy/
├── aimdk_v1.1.0/        # [协议层] 官方 AimDK v1.1.0 ROS 2 消息 (aimdk_msgs) 与例程
├── aimrl_sdk/           # [Python SDK 层] 基于 pybind11 + AimRT 的轻量封装
├── mujoco_sim/          # [仿真层] AimRT + MuJoCo 仿真器（编译安装至 mujoco_sim_install/）
├── deploy/              # [核心运控层] ros2_control 硬件接口与 RL 控制器
│   ├── legged_system/   #   31-DoF 硬件抽象层（本机接收时间戳对齐，支持 ROS 2 / Iceoryx）
│   ├── rl_controllers/  #   AcController（12-DoF 腿控）& DreamWaqState（31-DoF 全身）
│   ├── deploy_assets/   #   仿真/真机启动脚本、虚拟摇杆 joy_interface.py、ONNX Runtime
│   ├── robot_descriptions_public/ # X2 Ultra URDF / Mesh
│   └── ros_dds_configuration.xml  # 真机 FastDDS 网卡白名单配置 (10.0.1.2)
├── assets/              # 文档配图
└── env.sh               # 一键环境激活脚本（自动定位仓库根目录）
```

---

## 二、环境要求

* **系统**：Ubuntu 22.04 LTS
* **ROS 2**：Humble
* **CMake**：`>= 3.24` 且 `< 4.0`（Ubuntu 22.04 默认 3.22，可执行 `uv tool install "cmake>=3.24,<4.0"` 安装）
* **Python 包管理**：`uv`

---

## 三、首次编译构建

以下命令均在仓库根目录按顺序执行（全相对路径，无需修改个人路径）：

```bash
# 1. 编译协议层 aimdk_v1.1.0
cd aimdk_v1.1.0
source /opt/ros/humble/setup.bash
PYTHONNOUSERSITE=1 colcon build
cd ..

# 2. 创建 aimrl_sdk 虚拟环境并编译 Python 绑定
cd aimrl_sdk
source /opt/ros/humble/setup.bash
source ../aimdk_v1.1.0/install/setup.bash
uv sync
cd ..

# 3. 编译 MuJoCo 仿真器（安装到 mujoco_sim_install/）
cd mujoco_sim
source /opt/ros/humble/setup.bash
source ../aimdk_v1.1.0/install/setup.bash
source ../aimrl_sdk/.venv/bin/activate
./build.sh
cd ..

# 4. 编译运控部署工作空间 deploy
cd deploy
source /opt/ros/humble/setup.bash
source ../aimdk_v1.1.0/install/setup.bash
source ../aimrl_sdk/.venv/bin/activate
PYTHONNOUSERSITE=1 colcon build
cd ..
```

编译完成后，任意新终端在仓库根目录执行即可激活全套环境：
```bash
source env.sh
```

---

## 四、状态机与虚拟摇杆按键说明

```mermaid
stateDiagram-v2
    [*] --> DEFAULT : 启动运控（脱力/阻尼）
    DEFAULT --> LIE : Start/Stop Control（平滑归位）
    LIE --> STAND : Mode Switch（站立 PD）
    STAND --> LIE : Mode Switch
    STAND --> WALK : Enter Walk Mode（12-DoF 腿控）
    STAND --> DREAMWAQ : Enter DreamWaQ Mode（31-DoF 全身）
    WALK --> STAND : Position Control Mode（安全退回站立）
    DREAMWAQ --> STAND : Position Control Mode
    LIE --> DEFAULT : Start/Stop Control（脱力）
    STAND --> DEFAULT : Start/Stop Control（脱力）
    WALK --> DEFAULT : Start/Stop Control（脱力）
    DREAMWAQ --> DEFAULT : Start/Stop Control（脱力）
```

| 界面按钮 | 对应话题 | 功能说明 |
| :--- | :--- | :--- |
| **`Start/Stop Control`** | `/start_control` | `DEFAULT → LIE`（平滑插值回默认站姿）；任意运行态再次点击直接切回 `DEFAULT` 脱力 |
| **`Mode Switch (Lie ↔ Stand)`** | `/switch_mode` | `LIE` 与 `STAND`（硬 PD 站立）互切 |
| **`Enter Walk Mode`** | `/walk_mode` | `STAND → WALK`（Baseline 12 维腿控 ONNX，上半身 PD 锁定） |
| **`Enter DreamWaQ Mode`** | `/dreamwaq_mode` | `STAND → DREAMWAQ`（DreamWaQ 31 维全身 ONNX） |
| **`Position Control Mode`** | `/position_control` | `WALK / DREAMWAQ → STAND`（安全停策略、切回站立位控） |

> 每次切换模式需间隔 **> 0.5 秒**；按钮为自锁式（Toggle），再次触发同一按钮前需先点一次复位。速度指令直接通过虚拟摇杆或键盘方向键发布 `/cmd_vel`。

---

## 五、本地 MuJoCo 仿真测试

> 若刚做完真机测试，切回本地仿真前先执行 `unset FASTRTPS_DEFAULT_PROFILES_FILE && ros2 daemon stop`。

### 终端 1：启动仿真器
```bash
cd mujoco_sim_install/bin
source /opt/ros/humble/setup.bash
./start_x2ultra.sh
```
![MuJoCo 仿真界面](assets/image.png)

通信检查（可选）：
```bash
source env.sh
ros2 topic echo /aima/hal/joint/head/state --once
```
正常输出应为 v1.1.0 协议字段（`error_code: 0`）。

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

依次点击 **`Start/Stop Control`** → **`Mode Switch`** → **`Enter Walk Mode`** 或 **`Enter DreamWaQ Mode`** 即可测试行走与爬楼：

![站立姿态](assets/image_2.png)
![行走模式](assets/image_3.png)
![DreamWaQ 爬楼模式](assets/x2dwaq_mujoco.png)

---

## 六、Off-board 真机部署流程

> **安全提醒**：全流程务必使用**吊装保护绳**，旁边留人随时准备拍硬件急停。

### 1. 网线直连与静态 IP
* 用网线直连上位机与机器人网口；
* 上位机有线网卡配置静态 IP **`10.0.1.2`**，子网掩码 **`255.255.255.0`**（与 `deploy/ros_dds_configuration.xml` 白名单一致）。

### 2. 关闭机器人自带运控（终端 1 — SSH）
先用自带运控将机器人调至接近自然站立姿态并拉紧吊绳兜住机身，再关闭自带 `mc`：
```bash
ssh agi@10.0.1.40
aima em stop-app mc
```
在上位机确认底层命令通道已释放（`Publisher count: 0`）：
```bash
source env.sh
export ROS_LOCALHOST_ONLY=0
export FASTRTPS_DEFAULT_PROFILES_FILE=$PWD/deploy/ros_dds_configuration.xml
ros2 daemon stop
ros2 topic info /aima/hal/joint/leg/command
```

### 3. 启动真机运控（终端 2 — 上位机）
```bash
source env.sh
cd deploy
USE_FASTRTPS_PROFILE=1 bash install/deploy_assets/scripts/start_rl_control_real_ros2.sh
```
> 默认加载 `x2_baseline`；如需切换配置可追加 `controllers_config:=x2_dreamwaq`。

### 4. 启动虚拟摇杆（终端 3 — 上位机）
```bash
source env.sh
export ROS_LOCALHOST_ONLY=0
export FASTRTPS_DEFAULT_PROFILES_FILE=$PWD/deploy/ros_dds_configuration.xml
cd deploy
python3 install/deploy_assets/scripts/joy_interface.py
```

### 5. 上机与安全退出顺序
* **悬空验证**：`Start/Stop Control`（`DEFAULT → LIE`）→ `Mode Switch`（`LIE → STAND`）→ `Enter Walk Mode` / `Enter DreamWaQ Mode` 确认策略正常输出、无反向抖动后，点 `Position Control Mode` 退回 `STAND`。
* **落地行走**：保持 `STAND` 缓慢下放让双脚踩实地面（吊绳微松随行保护），再次点击 `Enter Walk Mode` / `Enter DreamWaQ Mode`，轻推摇杆或键盘方向键控制移动。
* **安全退出**：
  1. 在地面先点 **`Position Control Mode`** 切回 `STAND` 站稳（不要落地时直接脱力）；
  2. 拉紧吊绳离地后再点 **`Start/Stop Control`** 脱力（`DEFAULT`）；
  3. 终端 2/3 `Ctrl+C` 关闭，终端 1 执行 `aima em start-app mc` 恢复自带运控。

> 实测网线直连 ROS 2 通信频率稳定在 ~500 Hz（抖动 ~0.1 ms），Baseline 与 DreamWaQ 两个模型均已验证可上实机。

---

## 七、常见问题

* **真机切回本地仿真后收不到话题**：拔掉网线后 `10.0.1.2` 网卡失效，运行 `unset FASTRTPS_DEFAULT_PROFILES_FILE && ros2 daemon stop` 后重启 `start_x2ultra.sh`。
* **编译报 `packaging` 版本冲突**：在 `colcon build` 前加 `PYTHONNOUSERSITE=1` 隔离用户目录 Python 包。
* **拉取 `mujoco_sim` 依赖时报 SSL 错误**：切换代理节点或全局模式后重新执行 `./build.sh`。
* **升级固件后 SSH 报 `REMOTE HOST IDENTIFICATION HAS CHANGED`**：执行 `ssh-keygen -R 10.0.1.40` 后重连。

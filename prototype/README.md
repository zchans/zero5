# 《洛克人 Zero 5》Ferric 可玩原型

**主线第一关**　「[废料峡谷](SCRAP_CANYON.md)」，九个房间，含小头目和首领。

新增「海堤接力」和私有素材关卡「修理工厂 · 突入」（15 区域，含首领战）。参见[运行顺序、关卡布局和回放验收](RUNTIME_AND_LAYOUT.md)及[14 处门和通道的路线表](FACTORY_PASSAGES.md)。

**[纵向血条](RUNTIME_AND_LAYOUT.md#纵向血条)**　左侧显示玩家生命，首领战时右侧显示首领生命。修理工厂首领开场为 36 点，底部绿色四点耗尽后继续扣黄色的 32 点。磁轨熔炉右侧另有四个装甲指示点。

## 磁轨熔炉

2026-12-15　标题菜单选择「磁轨熔炉 / FERRIC」进入八屏任务。首次进入时没有存档，默认选中该任务。有记录时默认选中「继续游戏」。训练场、旧示例与任务沿用单槽自动存档，开始另一场景会替换当前检查点。

- 从 WSL 工程根目录双击 `play_ferric_windows.bat`。新版显示 `[1/2]` 和 `[2/2]`，向 `%LOCALAPPDATA%\FerricPlaytest\fast` 增量复制引擎与预构建的 `Ferric-local.pck`，直接启动，跳过编辑器扫描。运行日志在该目录的 `game.log`，存档仍在 `%APPDATA%\FerricPlaytest`。无需清理旧的 runtime 目录。
- **开发时**修改脚本和场景后，在 WSL 项目根目录运行 `./tools/build_playtest.sh local` 更新本地运行包。修改图片、音频或全局脚本类后先运行 `./prototype/run_prototype.sh --headless --import` 刷新导入缓存。BAT 只读取最近一次成功打包的内容。含私人素材的本地包仅供自用。
- **包体检查**在仓库根目录运行 `bash tools/build_playtest.sh check`，验证两种构建的菜单、角色外观和私有资源隔离，不替换已有成品。详见[操作说明](../CLOUD_START.md)。
- **便携包**解压 `build/Ferric_Playtest_Windows.zip` 后运行 `Ferric/Play.bat`。该版附带引擎和预构建的 `Ferric.pck`，不含私人参考素材，玩家显示为占位图。重建命令为 `python3 tools/package_ferric.py`。
- Linux 图形会话从根目录运行 `./prototype/run_prototype.sh`。默认键位为 A/D 移动、空格跳跃、Shift 冲刺、J/I 攻击、W 爬梯、R 重试、Esc 暂停、F2 显示碰撞。暂停的「系统 → 跳跃宽限」可从经典切到增强，启用 3 帧离台宽限和 4 帧落地前缓存。角色的基本速度和满跳高度不变。

### 组合键与输入优先级

逻辑每秒更新 60 次。下表使用默认键位，改键后按对应动作处理。空格和 K 都能跳，Shift 和 L 都能冲刺。

| 操作 | 预期结果 |
| --- | --- |
| 按住 D，再按 A，再松开 A | 向右、向左、恢复向右。左右冲突时最后按下的方向优先。W 和 S 同时按则上下抵消。 |
| A + Shift + 空格 + J + I | 在可自由行动的地面上向左冲刺跳，同时空中挥刀并向左射击。先确定移动和朝向，再处理两把武器。 |
| 冲刺中松开 Shift，同时反向起跳 | 保留冲刺速度，按新方向跳。先跳后冲时，起跳后 3 帧内仍可转为冲刺跳。 |
| 在单向平台上按 S + 跳跃 + 冲刺 | 优先下穿平台，即使脚下有梯子。上下同时按也不会触发下穿。 |
| Q + J 或 I | 可切换时先切换配置，再按新配置攻击。两把武器可独立蓄力，重试会取消这一帧的动作。 |
| 射击冷却快结束时点按 | 最后 3 帧（约 50 毫秒）内保留一次请求。冷却结束时尝试开火，仍受场上弹数上限约束。按住只蓄力。 |

命中停顿期间，跳跃、冲刺、主攻击和副攻击分别保留一次按下，恢复时按角色当前状态执行。短按跳跃仍是短跳。暂停菜单会清除待执行的按键，返回后仍按住的菜单键不会锁住其他动作。在菜单里松开蓄力键会取消该次蓄力。

「跳跃宽限」选增强时，落地前 4 帧内预按的冲刺跳可在落地后接上。经典模式保持原来的起跳时机。若实体键盘无法同时上报某组按键，可换用 K 和 L 或在设置中改键。

输入回归脚本 `tests/input_chords_test.gd` 通过 Godot 键盘事件回放五键同帧的全部 120 种顺序，并检查错帧输入、短按、松键、改键和暂停恢复。

### 行进路线

1. 装卸场和吊桥。攻击蓝色减号开关，等桥升起后分两次跳过熔池。高处有一颗可选水晶。
2. 冷却管廊和控制室。越过短熔沟，沿梯子登上高台，攻击上层开关。下层路线可以返回梯子。第二颗水晶在控制室。
3. 转运区和炉心。等吊台靠近后上车，跳上高处小平台可以取第三颗水晶。落到右岸后接通最后一座磁轨。
4. 检修通道和压铸车间。打破补给箱后进门。废铁巨兽张开背甲时锁定冲锋方向，起跳越过它，趁核心暴露贴近反击。半血后预警从 36 帧缩至 30 帧，远程齐射从一发增到两发。通关后确认返回标题，主攻击重新挑战，继续游戏可查看上次通关结果。

### 工程与验收

- 关卡入口为 `scenes/foundry.tscn`。关卡脚本、场景绘制、巡逻兵、Boss、独立受伤框及存档校验分别在 `scripts/foundry*.gd`。新任务的第六层是玩家受伤框，F2 下以黄色显示。旧示例保留原有角色碰撞逻辑。
- 原创背景与四姿态 Boss 图集在 `assets/foundry/`。磁轨和地形碰撞由关卡代码定义。两首循环音乐可用 `python3 tools/foundry_music.py` 在项目根目录重建，需要 NumPy 和 FFmpeg。
- 从项目根目录运行 `./tools/run_foundation_tests.sh`。其中 `foundry_route_test.gd` 用输入回放通关并恢复结算，`foundry_safety_test.gd` 单独布置测试站位，验证冲刺受伤框、离台起跳、熔池死亡、存档恢复、两个墙边和中央的冲锋躲避。自动化测试不代替桌面画面、声音和手柄验收。

## 历史原型

> **基础系统（2026-10-24）**：[基础系统完整度、试玩与组件说明](BASE_SYSTEMS.md)。标题菜单已改为中文，并增加场景交互训练、检查点续玩；菜单不再使用日版背景或文字贴图。

这是面向 PC 的 Godot 4.7 可玩原型。启动后首先进入初始菜单，可选择三房间 Ferric 示例关卡、手感测试房或设置。Ferric 用于同时验证 240 × 160、固定 60 Hz 条件下的 Zero 手感、经典房间门、检查点、敌人、极性机关与小头目流程；原来的手感实验室仍作为独立回归场景保留。逐帧证据、换算与已知偏差见 [FEEL_REFERENCE.md](FEEL_REFERENCE.md)。它不是完整游戏，也不是可直接移植到 GBA 的工程。

> 当前私人本地测试配置会优先加载《洛克人 Zero 3》的 Zero 原作移动、Buster 与 Z-Saber 身体帧、刀光、弹体和蓄力特效。它们放在被 Git 忽略的 `assets_local/` 中；缺失时角色会自动回退到代码绘制的调试占位图。

## 环境

- Godot：`4.7.stable.official.5b4e0cb0f`
- 目标平台：Windows / Linux x86-64 PC 原型
- 内部分辨率：240 × 160
- 逻辑与物理更新：固定 60 Hz
- 显示：整数缩放、最近邻采样
- 当前本地工作副本的 Linux 编辑器：`../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64`

若使用系统安装的 Godot，应确认 `godot --version` 为 4.7 Stable。不要用 4.7.1 RC、nightly 或较早小版本自动重存场景。

## 运行

### Windows

新版试玩请使用上方的磁轨熔炉启动方式。直接在工程内启动也可以双击 `prototype/run_prototype_windows.bat`，但会使用工程默认的 Godot 存档路径。双击 `run_feel_lab_windows.bat` 可单独运行旧手感实验室。在命令提示符中运行 `run_prototype_windows.bat --editor` 打开 Godot 编辑器。

当前 D 盘工作副本的启动器使用本地附带的官方 Godot 4.7 Windows 版，不需要安装 Godot。`tools/godot-4.7/`、`tools/godot-4.7-windows/` 和 `assets_local/` 均被排除在源码版本控制之外；其他源码副本若缺少它们，需要从下列官方发行包解压到相同路径，或把启动脚本改为系统 Godot 4.7。每次启动前会先检查并导入改动过的素材，首次运行通常需要数秒。Windows 首次运行可能显示 SmartScreen 提示，此时应核对文件来源与哈希后再选择运行。

- 官方下载包：`Godot_v4.7-stable_win64.exe.zip`
- 下载地址：`https://github.com/godotengine/godot/releases/download/4.7-stable/Godot_v4.7-stable_win64.exe.zip`
- ZIP SHA-256：`02a5312236f4e0209c78bcb2f52135b1963e6b8888c873c9cee81459e60bcd71`
- EXE SHA-256：`b2ca888d5115a6cedee564764a2ee494a625f2ec2edbabd010fe33c9a88a6bf8`
- Console EXE SHA-256：`d8055fb8c7e7f5010d7439ec69be051554055dae55a265f8647bd7301c34161c`

### Linux

以下命令均从 `prototype/` 目录执行：

```bash
# 直接运行主场景
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --path .

# 单独运行旧手感实验室
./run_prototype.sh res://scenes/feel_lab.tscn

# 打开编辑器
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --editor --path .

# 无窗口加载项目，用于检查资源和脚本是否能解析
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --quit
```

也可以从仓库的 `rockman_zero5_fangame/` 目录运行：

```bash
tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --path prototype
```

首次启动会生成 `.godot/` 导入缓存，耗时会高于后续启动。`.godot/` 是生成目录，不应提交。

## 操作

核心操作只使用可映射到 GBA D-pad、A、B、L、R、Start、Select 的输入。键盘映射如下：

| 动作 | 键盘 | 手柄建议映射 |
| --- | --- | --- |
| 左右移动 | `A` / `D` 或 `←` / `→` | D-pad 左 / 右 |
| 跳跃、确认 | `Space` 或 `K` | South / A |
| 主武器槽（默认 Z-Saber） | `J` | West / X |
| 副武器槽（默认 Buster） | `I` | North / Y 或 Right Shoulder / R |
| 冲刺 | `Shift` 或 `L` | Left Shoulder / L |
| 暂停 | `Esc` 或 `Enter` | Start |
| 快速切换装备 A / B | `Q` | Back / Select |
| 从当前检查点重试 | `R` | 关卡中无。海堤和工厂的结算画面用 Back / Select 重开 |
| 显示或隐藏帧数据 HUD | `F1` | 无，仅调试构建 |
| 显示或隐藏碰撞箱 | `F2` | 无，仅调试构建 |

左右方向同时按住时采用最后按下方向优先；松开较新的方向后，会恢复仍然按住的另一方向。无法区分先后的同帧输入沿用角色当前朝向，不会把水平输入抵消为停止。

默认装备 A 中，`J` 按下时立即出刀。人在空中时持续按住 `J`，普通空斩的 10 Tick 展开动作结束后会保持原作伸剑姿态；敌人之后进入剑刃的原作 `21 × 10` 判定也会受伤，同一次持剑只命中同一目标一次。该判定与其他 Saber 动作一样使用原作武器坐标，再统一加上 Godot 角色节点到 OAM 原点的 `(2,12)` 校正。松开 `J` 播放 8 Tick 收剑动作；持有达到 40/120 Tick 后松开则改为半蓄力/全蓄力斩。本项目按需求把空中持剑映射为“长按主武器”，RMZ3 原作对应状态实际由空斩期间按住下方向进入。

默认装备 A 中，`I` 按下时立即发射普通 Buster 弹；继续按住并在 40/120 Tick 后松开，会分别发射半蓄力弹和全蓄力弹。交换装备槽后，`J` 与 `I` 仍分别操作主、副武器，Saber/Buster 的攻击输入和对应主、副武器蓄力动画会随槽位一起交换；达到全蓄力时只切换调色板，不重置动画进度。

键位的唯一实现来源是 Godot `InputMap`。画面上的按键提示也从中读取，并跟随最后使用的键盘或手柄，见[按键提示对照表](INPUT_PROMPTS.md)。主、副武器槽的动作 ID 分别是 `main_attack`、`sub_attack`；`saber`、`buster` 只表示装备和伤害类型，不再作为输入动作。旧版 `settings.cfg` 中同名的 Saber/Buster 键位会在读取时迁移到主/副攻击。增加操作时先复用现有动作，不要引入无法映射到 GBA 按键预算的核心机制。`F1`、`F2` 与 `R` 是开发辅助键，不属于正式玩法输入。

### 设置菜单

游戏中（含磁轨熔炉、海堤接力、修理工厂与各训练场）按 Esc / Enter / 手柄 Start 暂停。菜单采用 RMZ3 蓝图网格与金属铆钉外框画风，支持 16-Tick 翻页滑动、动态四角括号光标以及键盘/手柄/鼠标操作。当前菜单五页：

- **装备**：采用 RMZ3 原作 7 槽位左右双列电路连线排布（左列主武器/副武器/A·B 方案，右列头部/胸部/脚部三部位装甲芯片，底部居中继续游戏），顶部显示 Zero 头像、HP/P 罐与 E 水晶；支持二维方向键与鼠标交互，头/胸/脚芯片弹窗可实时切换并持久化生效（默认标准装甲不改变基础手感）。
- **补给**：P 罐（储能罐）与生命值实时计量条及回复预览、保存检查点、打开游戏内「资料档案」阅读器（支持行动手册、世界档案、任务简报与通讯记录分页阅读）。
- **操作**：可读键帽展示、键盘重绑、按键冲突自动交换、恢复默认按键。
- **系统**：窗口/全屏、检查点重试、返回标题、跳跃宽限（经典/增强）、关闭菜单；重试和返回标题需二次确认。
- **声音**：总音量、音乐与音效 20 格像素滑块；左右或点击调整，确认切换静音。

标题菜单额外提供独立的「资料档案」入口与右侧动态简报卡（同步展示当前主/副武器与头/胸/脚三部位装甲）；标题中的设置仅显示操作、系统、声音三页。本地构建按需复用原作武器图标、头/胸/脚芯片图标、动态光标与 Zero 头像区域，便携包自动回退为同画风像素绘制并保持严格隔离。操作与持久化规则见 [BASE_SYSTEMS.md](BASE_SYSTEMS.md)。

## 参数调试入口

所有首轮参数集中在 [`scripts/feel_tuning.gd`](scripts/feel_tuning.gd) 的 `FeelTuning` 类中。修改后运行 `tests/feel_smoke_test.gd`；不要通过动画速度补偿移动或攻击帧数据，碰撞、速度和帧数应由明确参数决定。

首轮需要观测和收敛的参数：

| 类别 | 参数 | 建议初值或单位 |
| --- | --- | --- |
| 水平移动 | 地面速度 | `120 px/s`，即 `2 px/tick` |
| 冲刺 | 冲刺速度 | `210 px/s`，即 `3.5 px/tick` |
| 跳跃 | 起跳速度 | `-300 px/s`，即 `-5 px/tick` |
| 重力 | 下落加速度 | `900 px/s²`，即 `0.25 px/tick²` |
| 墙跳 | 垂直初速度 | `-285 px/s`，即 `-4.75 px/tick` |
| 输入容错 | Coyote time、Jump buffer | 严格基线均为 `0`；辅助模式另建预设 |
| 冲刺 | `210 px/s`、持续 `29 Tick` | 按住全程为 `101.5 px`；普通跳起始四次检查可转冲跳，之后不能自由空冲 |
| 墙面 | 墙滑速度、墙跳水平速度、输入锁定 | 速度用 `px/s`，窗口用 Tick |
| 战斗 | 启动、有效、恢复、Hitstop、无敌 | 全部使用整数 Tick；近战 Hitstop 初值 `4` Tick |

调参规则：

1. 每次只改变一组相关参数，并记录修改前后的值和复现步骤。
2. 以帧数据 HUD 和固定输入回放为准，不依赖“感觉差不多”的秒表测试。
3. 速度可在 Inspector 中用 `px/s` 表示；设计文档同时记录换算后的 `px/tick`。帧窗口只保存整数 Tick。
4. 修改碰撞盒后，重新验证斜角、窄平台、墙角、单向平台和高速冲刺，不只测试平地。
5. PC 原型固定 60.000 Hz；真实 GBA 约 59.7275 Hz，未来移植时需要单独复测，不能假设秒数完全一致。

当前原型刻意使用单一调参脚本，尚未制作 Inspector Resource。进入批量关卡制作前再把稳定参数迁移为版本化的 `PlayerTuning` Resource；避免把速度、帧数或判定常量散落在状态脚本、动画和场景文件中。

## 自动检查

```bash
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 \
  --headless --path . --script res://tests/feel_smoke_test.gd
```

该测试会验证参数契约、跑跳、角色朝向、冲刺距离与碰撞盒、Dash 离台逐 Tick 下落、Dash Jump 历史残影、墙跳、Saber 有效帧、全场 Hitstop、Buster 命中，以及私人武器帧加载、Saber-1 原作序列、Buster `2 / 4 / 4` 显示轨道和攻击期间的地面/空中实时换姿态。退出码非零表示本轮调参破坏了至少一项基线。

设置存储、场景集成和 RMZ3 菜单契约另有三组回归，覆盖 A/B 装备与输入路由、音频总线、键位重绑/持久化、暂停行为、五页循环、16 Tick 转场、二级武器选择以及 Hitstop 期间关闭菜单：

```bash
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/game_settings_test.gd
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/settings_menu_test.gd
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/rmz3_menu_contract_test.gd
```

初始菜单入口与设置跳转可用以下脚本截图验证：

```bash
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --path . --script res://tests/capture_initial_menu.gd
```

无图形环境只验证入口与跳转逻辑时，使用：

```bash
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/initial_menu_test.gd
```

贴墙动作与移动斩有独立回归。贴墙测试还会验证普通墙跳保留朝原墙的 DM005 姿态、Dash 墙跳立即翻面、两种转身只持续 4 Tick，以及墙面 Buster 从离墙侧枪口生成。移动斩测试会验证 DM021/DM022 身体与 DM095 刀光加载、原作四 Tick 跑步相位、16 Tick 单次攻击、站立三连的移动/朝向锁、离地或 Dash 后禁止续段，以及离开 walk 时取消：

```bash
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/wall_motion_test.gd
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/saber_walk_test.gd
```

Saber 判定表与 `FeelPlayer` 物理集成另有两组回归，覆盖逐 Tick 多矩形、无判定帧、`(2,12)` 角色素材原点、左右/贴墙镜像、空斩前两 Tick 延迟、持剑接触，以及同一目标的单次伤害去重：

```bash
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/rmz_saber_hitbox_library_test.gd
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/rmz_saber_hitbox_integration_test.gd
```

空中持剑、两套蓄力动画和三种 Buster 弹另有一组逐 Tick 回归，覆盖敌人延迟进入剑刃、收剑、40/120 Tick 阈值、五种姿态的左右枪口坐标、8 Tick 弹体形成阶段、速度、伤害、碰撞尺寸及原作 Resource 加载：

```bash
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/combat_charge_test.gd
```

Ferric 组件、三房间关卡控制器流程和第一房真实输入穿越另有五组测试：

```bash
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/gameplay_components_test.gd
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/polarity_components_test.gd
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/scrap_behemoth_test.gd
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/ferric_slice_test.gd
../tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 --headless --path . --script res://tests/ferric_traversal_test.gd
```

CC0 占位素材的哈希可单独检查：

```bash
./tests/audit_assets.sh
```

## 验证清单

每次调整玩家参数后至少检查：

- 从静止和奔跑状态起跳时，顶点高度与水平距离稳定。
- 短按与长按跳跃能得到可重复的两档以上高度。
- 冲刺距离不受显示器刷新率影响，60/120/144 Hz 下逻辑结果一致。
- Dash 冲出平台后进入普通下落；Dash Jump 在上升和下落期间保留三段历史动作残影。
- 向左/向右移动时，原作角色帧、Saber 方向和 Buster 弹道保持一致。
- 地面静止斩不会随方向输入平移或中途翻面；移动斩保持跑步步态，只执行一次且不进入站立三连。
- 墙滑、墙跳和空中攻击不会穿墙或卡入墙角。
- 普通墙跳离墙初段仍朝原墙，Dash 墙跳才立即朝移动方向翻面；转身帧不会挂到跳跃顶点。
- Saber 攻击移动、Hitstop 和受击无敌均按整数 Tick 结束。
- 空中长按 Saber 会保持剑刃，目标进入判定后受伤；松开会收剑或按蓄力等级出招。
- Buster 普通、半蓄力、全蓄力弹使用各自的原作弹体、速度、伤害、尺寸和形成阶段。
- Buster 在站立、奔跑、Dash、空中和贴墙时均从对应原作枪口坐标生成，而不是角色碰撞盒中心。
- 240 × 160 内部视口在整数倍率窗口下无滤波、抖动或半像素边缘。
- Headless 加载命令退出码为 0，控制台无脚本解析错误和缺失资源。

## 本地 Zero 动作帧

私人测试副本中的运行时动作帧位于 `assets_local/zero_mmz3/frames/`。目录共有 507 张 PNG：41 张 TSR 待机、跑步、地面 Dash、跳跃/下落、贴墙和受击帧，加上 466 张精确 OAM 镜像。完整参考集位于 `assets_local/zero_mmz3/oam_reference/frames/`，共 35 组 514 张：6 组移动 72 张、5 组 Buster 身体 76 张、9 组 Saber 身体 95 张、8 组 Saber 刀光 81 张、5 组 Buster 弹体 22 张，以及 2 组主/副武器蓄力特效 168 张。来源记录和未加工动作表在项目根目录 `assets_local/capcom_reference/zero_mmz3/`；TSR 原图 SHA-256 为 `8edfff0f44d479923973c454487518ceb966934430efb3d18c370ba0d54888c4`。

若需要复用 ROM 内尚未接入原型的动作，项目根目录 `assets_local/rmz3_rom_extract/` 是更完整的只读研究输出：`frames/` 为 63 组、699 张已按 OAM 合成的 `96 × 96` 透明 PNG，`sheets/` 为 350 张解码图块，`metadata/` 保存 metasprite 与 sequence，`palettes/` 保存标准、受伤阴影和 Dash 残影调色板，`manifest.json` 保存 ROM 指纹、地址、压缩信息和逐文件哈希。这里的动作编号 `0..62` 只包含可操作 Zero；编号 63 是 Omega Zero Boss，刻意不混入这批输出。

从匹配的日版 Rev.00 ROM 重新生成完整输出：

```bash
tools/extract_rmz3_zero_assets.sh \
  '/mnt/d/VisualBoyAdvance1.8CN/1457 - 洛克人ZERO3 Rockman Zero 3(JP)(Capcom)(64Mb).gba' \
  /tmp/rmz3-src \
  assets_local/rmz3_rom_extract
```

脚本要求 ROM SHA-1 为 `ff7a801776dc76e6d8c7ef73a6660ae732934a3f`，同时检查标题、游戏代码、版本和 8 MiB 大小；汉化版或其他修订会直接拒绝。它只读 ROM，不会把 ROM 复制到输出目录。直提取器先在目标同级暂存全部文件，核对清单、文件集合和 PNG 哈希后才替换旧输出；失败时旧清单和旧素材保持同一批次。

重新切帧可在项目根目录执行：

```bash
tools/extract_private_zero_frames.sh
```

完整重建需要 `assets_local/capcom_reference/zero_mmz3/zero_top_2500.png`、ImageMagick 的 `magick` 或 `convert`、本地 Linux Godot，以及完整 RMZ3 `sprites/dynamic/zero` 来源树、同级 `weapon/` 下的 `triple_slash_1/2/3`、`saber_walk`、`saber_dash`、`charge_saber_94`、`saber_98`、`charge_saber_air_101`、`lemon`、`unk_86/87/88/89`，以及 `sprites/static/effects`。各动态动作目录都要包含 `metasprite.json`、`sequence.json` 和 sheet PNG。Zero 根可通过第二个参数或 `RMZ3_ZERO_SOURCE` 指定；要复现当前已校验清单，还应通过第三个参数或 `RMZ3_ROM` 指定日版 Rev.00 ROM。来源树或 Godot 缺失时，脚本会明确提示跳过精确 OAM 参考，只重建 TSR 移动组；ROM 只用于指纹校验，不会被复制。

脚本按原表固定的 `172 × 132` 网格切出 TSR 移动帧，并调用 `tools/render_rmz3_zero_reference.gd` 按原作 OAM 数据重建完整参考集。TSR 与身体 OAM 输出为 `96 × 96` 透明 PNG，原作 actor/OAM 原点位于 `(50,72)`，相对旧 `(48,60)` 绘制锚点校正 `(+2,+12)`；独立刀光及蓄力特效输出为 `160 × 128`，原点位于 `(80,96)`；Buster 弹体输出为 `96 × 64`，原点位于 `(48,32)`。机器清单记录 35 组 514 帧、466 张运行时镜像、每组透明键、原始序列与逐文件 SHA-256。`tools/build_rmz3_saber_resources.gd` 从 8 组 81 张刀光生成 11 个 Saber Resource；`tools/build_rmz3_combat_resources.gd` 从弹体与特效生成 9 个 Buster/蓄力 Resource，catalog 分别位于 `assets_local/zero_mmz3/resources/saber_effects/catalog.json` 和 `assets_local/zero_mmz3/resources/combat_effects/catalog.json`。运行时使用原作弹体、逐 Tick 动画与调色板；Saber 判定由 `rmz_saber_hitbox_library.gd` 按 RMZ3 `saber.c` 的 command 时序提供逐 Tick、多矩形数据，弹体碰撞继续使用对应原作尺寸。场景和其他占位素材来源见 [ASSET_INVENTORY.md](ASSET_INVENTORY.md)。

全量合成器不会直接改写正在使用的清单和帧目录。它先把非托管 TSR 资产复制到目标同级暂存根，清除暂存根中的旧 OAM 镜像，完成 514/466 帧计数和逐文件/集合 SHA-256 校验后再整根发布；任一来源、渲染或校验步骤失败时，原有 `zero_mmz3` 目录保持不变。`extract_private_zero_frames.sh` 发布成功后会另起 Godot `--import`，生成并校验 11 个 Saber 与 9 个 Buster/蓄力 Resource，再次导入后供测试或运行加载；Windows 启动器也会执行相同步骤。

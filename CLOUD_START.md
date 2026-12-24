# 洛克人 Zero 5 私有开发环境

2026-12-16 的本地工程已按原目录归档。源码直接在仓库中，素材、引擎和构建等文件位于 `private_snapshot/`。新工作区先恢复再启动 Godot。所有命令都从仓库根目录运行。

## Codex Cloud 和 Linux x86-64

```bash
bash tools/cloud_smoke.sh
```

脚本使用 Python 3 标准库恢复两处素材和 Linux 版 Godot 4.7 Stable，不需联网下载。接着导入 `prototype/project.godot`，运行三十四项快速测试，包括三条路线、[废料峡谷通关](prototype/SCRAP_CANYON.md)、[按键提示](prototype/INPUT_PROMPTS.md)、[音频释放](prototype/AUDIO_RELEASE.md)、[二维门拼接过场](prototype/FACTORY_PASSAGES.md#二维门拼接过场)、[房间连接](prototype/FACTORY_PASSAGES.md)、[原始连接核对](prototype/FACTORY_CONNECTIONS.md)、[图块与调色板检查](prototype/FACTORY_TILESET_AUDIT.md)、[角色透明边缘检查](prototype/FACTORY_SPRITE_EDGE_AUDIT.md)、[低顶与尖刺容错](prototype/FACTORY_JUMP_AUDIT.md#lv01-低顶尖刺与坑道起跳容错实测)、[上下梯与长下落镜头](prototype/FACTORY_JUMP_AUDIT.md#lv02-上下梯与长下落镜头)、[分区定义与新增测试区](prototype/FACTORY_ZONES.md)、[导出关卡的加载与通关](tools/level/PLAY.md)、[传送带与背景机械动画](prototype/FACTORY_MACHINERY.md)及其[切区与重试回归](prototype/FACTORY_MACHINERY.md#an03-回归与耗时)、[首领战与两阶段回归](prototype/FACTORY_BOSS_WINDOWS.md)、[守卫开火](prototype/FACTORY_GUARD_FIRE.md)和物理顺序的四档帧率回放。详见[运行和关卡标准](prototype/RUNTIME_AND_LAYOUT.md)。需要 Bash、timeout、grep 和能够运行 Godot 的系统库。已指定 `GODOT_BIN` 时会使用该引擎，只恢复素材。

单独恢复和执行完整测试可用以下命令。测试过程会读写游戏存档，建议使用临时数据目录。

```bash
python3 tools/restore_project.py
export XDG_DATA_HOME="$(mktemp -d)"
./prototype/run_prototype.sh --headless --import
bash tools/run_foundation_tests.sh
```

全量测试需要 ripgrep。低通道测试的起点已移出实体台阶，并增加了冲刺在屋顶下到期的中间断言。画面、音效和手柄需要桌面试玩验收。

## QA04 本地包与便携包隔离检查

先执行上面的快速测试，确保素材已恢复且 Godot 已导入项目。Linux 或 WSL 在仓库根目录运行以下命令。需要 Python 3、Bash 和 GNU coreutils。

```bash
bash tools/build_playtest.sh check
```

该命令临时构建两份 PCK，在不同的空工作目录中启动，使用隔离存档。检查结束后自动清理临时文件，保留 `build/` 下已有成品。检查失败时命令以非零状态退出。

| 检查对象 | 通过条件 |
| --- | --- |
| local | 标题菜单能进入修理工厂第 01 区，地图解码成功，角色载入本地素材。 |
| portable | 标题菜单没有工厂文字和入口，能进入磁轨熔炉，角色使用回退外观。包内没有私有目录、私有文件副本或缺少公开来源的导入产物。 |
| 三份反例 | 分别向临时便携包加入假私有目录、无引用的导入贴图、改名的同内容文件。每份都必须因对应原因被拦截。 |

单独执行 `bash tools/build_playtest.sh local` 或 `bash tools/build_playtest.sh portable` 时，同样先检查目标包，通过后才替换对应成品。Windows ZIP 打包命令也沿用便携包检查。上述验证覆盖 Linux 上的 PCK，Windows 可执行文件另需实机验收。

[内容比对](tools/private_asset_hashes.py)只读取工作区两处 `assets_local/` 及其导入元数据指向的缓存，临时记录非空文件的 SHA-256。改名但内容完全相同的副本会被拦截。缺少源文件、经过重编码或裁剪的素材可能无法匹配，仍需人工核对[素材来源](prototype/ASSET_INVENTORY.md)。本地包和临时清单均不可提交。

## Windows x86-64

在 PowerShell 运行 `py -3 tools/restore_project.py`，恢复引擎、素材和构建包。运行 `prototype\run_prototype_windows.bat` 重新导入并启动源码版。运行 `play_ferric_windows.bat` 只会启动快照中的预构建版本。Windows 引擎主程序和便携 PCK 与试玩 ZIP 中的文件完全相同，脚本会从 ZIP 恢复到原路径。

## 完整还原与版本管理

- `python3 tools/restore_project.py --all` 在全新目录还原本次归档的全部 15,774 个补充文件，加上仓库中的 290 个原始工程文件，共 16,064 个文件。包含两个平台的引擎、两处素材、构建、截图及旧导入缓存。日常开发推荐默认恢复，让 Godot 重建本机缓存。
- `python3 tools/restore_project.py --assets-only` 只恢复 `prototype/assets_local/` 和 `assets_local/`，共 9,029 个文件。
- 恢复脚本校验分卷和完整 ZIP 的 SHA-256。已存在的文件保留原样，若要逐字节复现请用干净的克隆目录。恢复出的文件由 Git 忽略，修改后不会自动更新归档。
- `build/` 中较早的迁移 ZIP 和 Git bundle 只保留历史源码快照。继续开发请使用当前私有仓库。原始工程不含 ROM 本体。请勿公开包含私人素材的仓库、归档、截图或构建。
- 当前关卡和操作说明见 [原型 README](prototype/README.md)。菜单入口为 `prototype/scenes/initial_menu.tscn`，关卡入口为 `prototype/scenes/foundry.tscn`。

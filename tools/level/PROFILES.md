# 关卡里的守卫与起始武器

在 Tiled 打开 `levels/demo.tmj`，选中守卫 A。先在属性面板把 `template` 从 `factory_guard` 改为 `armored_guard`，再把 `fire` 设为 `standard`。检查地图并试玩。A 身体变大，射速与原来相同，B 不变。把 A 的 `template` 和 `fire` 分别还原为 `factory_guard` 和 `inherit` 即可恢复默认。

选中一名守卫后使用「切换同模板守卫…」，确认框会列出本地图中受影响的完整编号。确认后一次撤销即可还原。任何相关图层锁定时整组不改。批量操作只切换模板，保留每个对象的覆盖值。

| 属性 | standard | heavy |
| --- | --- | --- |
| frame | 身体 18×30，接触框 20×31，枪口高 21 px | 身体 24×36，接触框 26×37，枪口高 25.2 px |
| fire | 弹速 120 px/s，射后等待 75 帧 | 弹速 90 px/s，射后等待 105 帧 |

两项均默认 `inherit`，工厂模板继承标准值，重装模板继承重装值。脚点不动，沿用工厂守卫的动作资源。瞄准和发弹使用同一个枪口。检查器按真实身体检查站位、巡逻和玩家射线。两次射击至少相隔 32 帧动作加射后等待。`cooldown` 只管首次开火。参数是项目预设。

在起始出生点选 `loadout`，默认 `settings` 沿用设置，`buster` 以爆破枪为主武器，`saber` 以光剑为主武器。另一把是副武器。跨房间保留起始方案，回到其他关卡不影响存档。

改共享模板前运行 `python3 tools/level/profiles.py factory_guard --field fire`。脚本列出 levels 下所有继承该模板射击值的实例，跳过显式覆盖。省略 `--field` 可查全部引用。可以在命令末尾指定其他 tmj 文件。若有地图无法导出，先修复它再核对。
地图只能选登记名。新增体型、行为或动作资源要改代码审核，不能在地图里写路径。缺少守卫素材时按错误页提示恢复本地资源。

## 复测

从仓库根目录完成素材恢复和 Godot 4.7 导入后执行。

```bash
python3 -B -m unittest tools.tests.test_level_profiles
godot --headless --path prototype --script res://tests/level_profiles_test.gd
godot --headless --fixed-fps 60 --path prototype --script res://tests/level_play_test.gd
python3 tools/level/check.py levels/demo.tmj
```

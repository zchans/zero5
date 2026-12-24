# AS01 公共动作与预览

[素材任务书](../../tasks/ASSETS.md) · [灰稿与彩稿对照、步态和攻击预告复盘](as01/README.md) · [彩稿来源与校验值](../../prototype/assets/stages/common/SOURCE.md)

需要 Python 3.10+ 和 Pillow 10+。以下命令从仓库根目录执行。素材检查与预览只读取指定素材目录，不依赖原作文件、游戏引擎或网络。

```sh
python3 tools/assets/check.py
python3 -m unittest tools.tests.test_assets
python3 tools/assets/preview.py --actor walker:attack:1 --actor flier:tell:1 --guides
python3 tools/assets/preview.py --actor heavy:tell2:2 --bright --out build/heavy
python3 tools/assets/draw_common.py build/redrawn
```

默认检查和预览目录为 `prototype/assets/stages/common/`。预览默认写入 `build/as01/preview-1x.png` 与 `preview-4x.png`，尺寸分别为 240 × 160 和 960 × 640。左侧青色框是 15 × 30 的主角占位，最上方保留 16 px。加 `--guides` 显示身体框、脚底点、离地 24 px 的站射线和 21 px 的跑射线。默认深底，`--bright` 切换为亮底。每屏可选一至两名普通敌人，最多一座炮台，小头目和 Boss 单独预览。角色统一朝右。

## 彩稿与动作设计

表中是公共骨架的示例造型，各关可以另画。先观察同类角色在原始分辨率下占多大面积、哪个部件最亮、迈步时重心落在哪里。比如巡逻机兵的参考样本在走动时约宽 28–35 px、高 33–35 px，四格停留时间交替为 9 和 10 个逻辑帧。这里给搬运兵留出背包和甩钩的额外空间。画布含动作留白，不能把画布高度当身高。

| 文件 | 造型 | 动作要点 | 预告总时长（60 Hz） |
| --- | --- | --- | --- |
| walker | 磁钩搬运兵 | 橙色安全帽前探，后拉磁钩，空手反摆 | 22 |
| shield | 翠锋盾卫 | 盾压向身前，收肩再顶出 | 26 |
| flier | 紫电针蜂 | 短翼振动，收翼后伸出长针 | 18 |
| turret | 赤壳铆炮 | 丝杆抬高瞄准，射击时炮管伸缩 | 26 |
| jumper | 弹簧刃兔 | 压低长耳，后腿蹬地后收起 | 22 |
| heavy | 铁脊犀 | 低头角撞，或掀背甲开炮 | 28 / 30 |
| wing | 风刃隼 | 收翼俯冲，或展开扇翼放风刃 | 20 / 26 |
| vents | 三阀焰蛇 | 中口前伸撕咬，或从侧口竖角喷火 | 24 / 29 |
| biped | 双镰螳螂 | 单臂挑起挥斩，或双镰打开后交剪 | 19 / 28 |

[绘制脚本](draw_common.py)用字符点阵画头部、甲壳和机械部件，按各动作的姿势摆放关节与武器。先在 1 倍下看剪影、受力和停顿，再在 4 倍下看像素。攻击方向、两招是否有辨识度和实战手感都需要人工复核。射弹、刀光轨迹、冲刺烟尘和世界位移由演示或玩法层处理。

## 一张横排 PNG 与同名 JSON

文件名用小写英文、数字与短横线。以 [walker.json](../../prototype/assets/stages/common/walker.json) 为例，`version` 为 2，单位为原始像素与 60 Hz 逻辑帧。坐标原点取单帧左上角，向右、向下为正。

- `rig` 可选普通敌人 W、S、F、T、J，小头目 heavy、wing、vents、biped，或后续关卡用的 boss。公共模板的画布和身体框见 [spec.py](spec.py)。
- `frame` 为单格宽高。第 i 格左上角是 (i × 宽, 0)。每个编号在整张图中只分配一次，编号从 0 开始。
- `foot` 为地面锚点。把该像素放在地面上最后一行，格子左上角等于锚点世界位置减去 foot。身体框 `body` 为 [左, 上, 宽, 高]，不含右下边界。站立、炮台与三阀底座的接地中点允许横向偏离 1.5 px。其他地面姿势可随负重脚移动，偏差最多为半个身体宽度加 2 px。J 的 attack 允许收腿离地 0–8 px，横向偏差不超过半个身体宽度。飞行的锚点是地面投影，翅尖须离地。除击破外每格都要与身体框相交。公共彩稿每格四边留至少一圈透明像素。
- `anims` 的每项包含非空帧号列表 `frames`、等长的正整数列表 `ticks` 和布尔值 `loop`。按顺序让第 i 张图显示 ticks[i] 个逻辑帧。旧版 1 的单个整数表示每格同样长。只有待机、移动默认循环。
- 预告共 18–30 个逻辑帧。每格预告与任一待机、其他预告格相比，透明度掩码的差异至少为 8 个像素，且达到较小轮廓面积的 3%。这是拦截重复和微改的下限。原尺寸下仍需核对不同招式的重心和武器朝向。
- 普通敌人依次有 idle、move、tell、attack、hurt、death，共 16 格。小头目改为 tell1、attack1、tell2、attack2，另有 stagger，共 26 格。Boss 按四招加 half 与 stagger 检查 51 格。关卡变体可追加专属动作，例如贴墙挣扎。固定炮台的 move 表示原地索敌。
- 地面身体框至少高 26 px。飞行身体框须覆盖离地 20 到 28 px。两种射击都按弹高 8 px、至少重叠 4 px 检查。

## 关卡素材

可传入一关的目录，下面有 `actors/` 或 `map/` 即可。背景使用 far.png 与 mid.png，均为 480 × 160。`--offset` 控制卷动距离，前后景分别按全速、半速循环。地面使用 tiles.png 左上首块。可重复指定 `--stamp 文件名不含扩展名:x:y:单格宽:单格高:从零起的序号`，按行取格。角色用 `--actor 文件名不含扩展名:动作名:动作内序号` 指定。

例如，等废料峡谷素材落地后，可按下列命令预览。当前 AS01 没有创建首关成品。

```sh
python3 tools/assets/check.py prototype/assets/stages/ferric
python3 tools/assets/preview.py prototype/assets/stages/ferric --actor hook-hauler:move:1 --stamp hazard:64:112:16:16:0 --offset 450 --out build/ferric
```

检查器遇到首个错误就报告路径与原因，并返回非零状态。map 检查背景尺寸、基础图块整除、透明度、合计不超过 90 色及来源。实际分组和接缝需在 AM 任务中复核。角色文件逐张限制 15 种不透明色。每个交付目录的 SOURCE.md 使用四列表格，每份 PNG、JSON 各占一行，第一列为文件名，第二列为自制或 CC0，第三列为制作说明，第四列为入库文件 SHA-256。CC0 的说明还需记录作者、发布页 URL、获取日期、原始下载 SHA-256 和改动。工具核对记录与本地文件，许可原文仍需亲自核实。

重画工具只产生 PNG 和 JSON。修改底稿后先核对像素与元数据，再更新来源记录，重新执行 Godot 导入并提交 .import。不同版本的 PNG 编码可能改变文件哈希，重画测试按解码后的像素比较。

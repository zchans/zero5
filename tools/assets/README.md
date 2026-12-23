# AS01 公共动作与预览

[素材任务书](../../tasks/ASSETS.md) · [灰稿来源与校验值](../../prototype/assets/stages/common/SOURCE.md)

需要 Python 3.10+ 和 Pillow 10+。以下命令从仓库根目录执行。素材检查与预览只读取指定素材目录，不依赖原作文件、游戏引擎或网络。

```sh
python3 tools/assets/check.py
python3 -m unittest tools.tests.test_assets
python3 tools/assets/preview.py --actor walker:attack:1 --actor flier:tell:1 --guides
python3 tools/assets/preview.py --actor heavy:tell2:2 --bright --out build/heavy
python3 tools/assets/draw_common.py build/redrawn
```

默认检查和预览目录为 `prototype/assets/stages/common/`。预览默认写入 `build/as01/preview-1x.png` 与 `preview-4x.png`，尺寸分别为 240 × 160 和 960 × 640。左侧青色框是 15 × 30 的主角占位，最上方保留 16 px。加 `--guides` 显示身体框、脚底点、离地 24 px 的站射线和 21 px 的跑射线。默认深底，`--bright` 切换为亮底。每屏可选一至两名普通敌人，最多一座炮台，小头目和 Boss 单独预览。角色与原图一样朝右。

## 一张横排 PNG 与同名 JSON

文件名用小写英文、数字与短横线。以 [walker.json](../../prototype/assets/stages/common/walker.json) 为例，`version` 为 1，单位为原始像素与 60 Hz 逻辑帧。坐标原点取单帧左上角，向右、向下为正。

- `rig` 可选普通敌人 W、S、F、T、J，小头目 heavy、wing、vents、biped，或后续关卡用的 boss。公共模板的画布和身体框见 [spec.py](spec.py)。
- `frame` 为单格宽高。第 i 格左上角是 (i × 宽, 0)。每个编号在整张图中只分配一次，编号从 0 开始。
- `foot` 为地面锚点。把该像素放在地面上最后一行，格子左上角等于锚点世界位置减去 foot。身体框 `body` 为 [左, 上, 宽, 高]，不含右下边界。地面骨架的最后一行实像素需以 foot 为中心，允许偶数宽度带来的半像素差。飞行机和大型飞行的足点为地面投影，图像最低点分别预留 16、4 px，悬停动画由上部机构完成。击破碎片只检查非空。跳跃、前冲和三口切换的世界位移由后续玩法控制。
- `anims` 的每项包含非空帧号列表 `frames`、每张图持续的正整数 `ticks` 和布尔值 `loop`。只有待机、移动默认循环。预告共 18–30 逻辑帧，公共模板均为 24。检查器比较不透明轮廓，可拦截纯换色和重复预告，招式是否一眼可辨仍需看图判断。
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

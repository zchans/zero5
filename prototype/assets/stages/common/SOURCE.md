# AS01 公共骨架来源

作者为 Zero5 Project（Codex）。2026-12-23 在本项目内用 Python 与 Pillow 逐像素绘制，无外部底图或下载物。可随项目及便携包分发。没有使用图像生成服务。

仓库的 CC0 Mega Bot 两张敌人图各为 22 × 24 px，缺少本任务规定的高度与完整动作。任务书的两个外部机器人候选未核实许可，未取用。九套模型均由几何轮廓、机械关节及动作参数组合而成，所有动作和碰撞元数据均为自制。原始文件即此处首版输出，生成方法见 tools/assets/draw_common.py 与 spec.py。文件列为相对路径，最后一列为入库字节的 SHA-256。

| 文件 | 许可 | 制作记录 | SHA-256 |
| --- | --- | --- | --- |
| walker.png | 自制 | 步行兵、摆臂与冲拳（像素横排图） | 678b6faa0bcc6d2d12944a285d626ba3fea3968f62bf3dbad88b58918938a4dd |
| walker.json | 自制 | 步行兵、摆臂与冲拳（动作与身体框） | a8ccac0c5d77ca4db890ba4670f7292e31861bc1caf6a437e5347c6d7a006fa2 |
| shield.png | 自制 | 持盾兵、抬盾与盾击（像素横排图） | d4bc27131e6f52109aa6c094c94ddcfbe16eca419733be4822cb6505969fbbbb |
| shield.json | 自制 | 持盾兵、抬盾与盾击（动作与身体框） | 33e4e53a0280752233a0e4c0d7755381ef23b2dd650f38585e95794f3c5629a1 |
| flier.png | 自制 | 双旋翼飞行机、收拢与俯冲（像素横排图） | 74d4759281c15bba97402029df9fbdaa7dbd3f38e79392b32a82dcd84d3f4055 |
| flier.json | 自制 | 双旋翼飞行机、收拢与俯冲（动作与身体框） | 02e63f317ad9f3ab5be009e41721446362593bb1c28cd25bc14f07b530e4cc15 |
| jumper.png | 自制 | 跳跃兽、蓄力与扑咬（像素横排图） | 066cba65da8e5db9399065643cd22fc3cf0682609ed957ddfc0b35b127cc3a41 |
| jumper.json | 自制 | 跳跃兽、蓄力与扑咬（动作与身体框） | 5a1e2f3149b258628cbf8c8a426942c7336debbf6a8f03189a19a200c5a0f403 |
| turret.png | 自制 | 固定炮台、瞄准与伸缩炮管（像素横排图） | 9e7c8973b3d3bd9d1d05c3307876c2f8c2d028dcbb8163260117bfb5c5584236 |
| turret.json | 自制 | 固定炮台、瞄准与伸缩炮管（动作与身体框） | cdebc8c00bb5054d560ee7e903ec1b6580ffd268174d167e16caac3479094cef |
| heavy.png | 自制 | 四足重甲、撞角与背甲上掀（像素横排图） | 223fc82f972a595119b53b1d5ea835f68851c388aa417a8f2378d67156a8284c |
| heavy.json | 自制 | 四足重甲、撞角与背甲上掀（动作与身体框） | 61dc74dfaa0ef589823907aa8a9f1715330b0ec29c937dfcf55f3fdc845938c6 |
| wing.png | 自制 | 大型飞行机、掠击与展翼（像素横排图） | d131f2cadac51994807832214223e6557f179539e4c0a1f577c7e05e1e1f9dae |
| wing.json | 自制 | 大型飞行机、掠击与展翼（动作与身体框） | 3445dcbaf0f480fb44d0a53314aa1e4bcae161e4a29d6ae0dd89c630cfcc825c |
| vents.png | 自制 | 三口机体、钻出与升炮（像素横排图） | 4f86f16720f94bfbb6667ebb3c361734a81e40f6c79d867518181697cfb7a152 |
| vents.json | 自制 | 三口机体、钻出与升炮（动作与身体框） | 74ca95d3edee412be94808d1eda43a2f8fbaf56e7d706c75a43f994ffdf1e7ae |
| biped.png | 自制 | 直立双臂、直拳与双臂重击（像素横排图） | 2f85d123e389ec9393b145918ff6347114fbc796728f0eab9bd50c6053fa11a6 |
| biped.json | 自制 | 直立双臂、直拳与双臂重击（动作与身体框） | 0e3bb9cc9de43f3857ed1e663973d6b0de38cb97991599799093cee975f9b155 |

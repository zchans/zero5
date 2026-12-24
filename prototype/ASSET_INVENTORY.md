# 素材清单与发布边界

本文件记录 `prototype/` 当前使用的第三方美术素材及其来源。原型的可发布构建只能包含本清单“可入库、可发布”部分列出的 CC0 素材，以及项目自行创作且另有记录的素材。

> 本清单不是法律意见。CC0 素材许可不包含《洛克人》名称、角色、设定、商标或其他 Capcom 知识产权的授权。

## 可入库、可发布的 CC0 素材

以下四项均由原作者或上传者在 OpenGameArt 发布页标为 [CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/)。CC0 不强制署名，但项目仍保留作者与来源，便于审计和致谢。

| 素材 | 仓库位置 | 原始发布页 | 作者 | 下载物 | SHA-256 |
| --- | --- | --- | --- | --- | --- |
| Mega Bot Assets Pack | `assets/cc0/mega_bot/` | [OpenGameArt](https://opengameart.org/content/mega-bot-assets-pack) | Luis Zuno（ansimuz） | `megabot assets files.zip` | `a4bcc9303e41597fb47b79ae8f57d82ce8e6e249adb9131b89304ae30df3e2da` |
| Hero Swordsman | `assets/cc0/hero_swordsman/` | [OpenGameArt](https://opengameart.org/content/hero-swordsman) | tbbk | `hero_swordsman.zip` | `04f1911471a796e286013b56f727c11ace7fca334ad2f5e5244aa7b8538589ad` |
| Sci-fi Platformer Tileset | `assets/cc0/sci_fi_tiles/sheet.png` | [OpenGameArt](https://opengameart.org/content/sci-fi-platformer-tileset) | Michele “Buch” Bucelli | `sheet.png` | `3200dfb69f872cbb87476729c88efacfc654842b6185af6017b61a449c8b7100` |
| Pixel Art Sword Slash Effect | `assets/cc0/sword_slash/slash.png` | [OpenGameArt](https://opengameart.org/content/pixel-art-sword-slash-effect) | tbbk | `pixel_art_sword_slash_sprites.png` | `7642aa4698828f6cc908b3fd2873c3b3d8555138bae188991c6b775ae0c96915` |

哈希针对下载时取得的原始压缩包或原始 PNG，而不是 Godot 导入缓存。仓库内存在改名或解压后的文件属于正常整理；如重新下载或替换版本，必须重新计算 SHA-256，并在本表记录新文件名、来源、作者、许可与哈希。

`mega_bot/LICENSE.txt` 是下载包自带的许可说明，应随素材保留。该包说明美术为 Luis Zuno 创作并置于公共领域；其中提到的演示音乐不在当前仓库素材范围内，不应仅凭这份美术许可加入项目。

## 自制、可发布的素材

| 素材 | 仓库位置 | 记录 |
| --- | --- | --- |
| 废料峡谷的地图、敌人、小头目、首领和弹体 | `assets/stages/ferric/` | 四个子目录各有 `SOURCE.md`，逐文件列出做法和 SHA-256 |

## 私人本地 Zero 测试帧

当前私人测试副本使用下列动作表。原图与切帧产物都在被 Git 忽略的 `assets_local/` 中，不属于上面的 CC0 素材集。

| 素材 | 来源 | 上传者 | 原图 | SHA-256 |
| --- | --- | --- | --- | --- |
| 《Mega Man Zero 3》Zero | [The Spriters Resource，asset 53066](https://www.spriters-resource.com/game_boy_advance/mmzero3/asset/53066/) | Greiga Master | `2236 × 18876` GIF89a，`13 × 143` 个 `172 × 132` 单元 | `8edfff0f44d479923973c454487518ceb966934430efb3d18c370ba0d54888c4` |

- 未加工原图：项目根目录 `assets_local/capcom_reference/zero_mmz3/zero.gif`
- Godot 使用的切帧：`assets_local/zero_mmz3/frames/`
- 完整 OAM 参考帧：`assets_local/zero_mmz3/oam_reference/frames/`
- 生成脚本：项目根目录 `tools/extract_private_zero_frames.sh`
- 当前运行时目录：507 张 PNG，其中 41 张为 TSR 待机、跑步、地面 Dash、跳跃/下落、贴墙和受击，466 张为 OAM 镜像；OAM 部分含 72 张移动帧、76 张 Buster 身体帧、95 张 Z-Saber 身体帧、81 张独立 Saber 刀光帧、22 张 Buster 弹体帧及 120 张运行时蓄力特效帧
- OAM 合成依据：RMZ3 decompilation commit `2a28700e0a74edd9578737c3b3435ced9d074045` 的 `metasprite.json`、`sequence.json` 与动态 sheet PNG；完整来源树由 `RMZ3_ZERO_SOURCE` 指定，本地最小镜像仍位于 `assets_local/capcom_reference/zero_mmz3/rmz3_dynamic/`
- 全量合成器：项目根目录 `tools/render_rmz3_zero_reference.gd`，输出 35 组共 514 张参考 PNG，即移动 6 组/72 张、Buster 身体 5 组/76 张、Saber 身体 9 组/95 张、Saber 刀光 8 组/81 张、Buster 弹体 5 组/22 张、主/副武器蓄力特效 2 组/168 张；身体画布为 `96 × 96`、原点 `(50,72)`，刀光和蓄力特效画布为 `160 × 128`、原点 `(80,96)`，弹体画布为 `96 × 64`、原点 `(48,32)`
- 运行时镜像：全量合成器将其中 466 张同步到 `assets_local/zero_mmz3/frames/`，不覆盖 TSR 的 `idle/run/dash/jump/hurt` 文件；与保留的 41 张 TSR 文件合计为 507 张
- 机器清单：`assets_local/zero_mmz3/oam_reference/manifest.json`，当前 SHA-256 为 `1330d4d074b2080605f7d548331a56b982b3634401d47e54533b8733ddd89ef9`；清单包含来源、序列、透明键、帧数、画布、锚点和逐文件/集合 SHA-256
- Saber Resource catalog：`assets_local/zero_mmz3/resources/saber_effects/catalog.json`，当前 SHA-256 为 `3a55c8d5999cafb53b049ada61029a2941448d9e444c554a235b264ef786e739`；由 8 组 81 张刀光帧派生 11 个 `.tres`，覆盖 DM088/089/090/094/095/096/098/101 的有效 submotion、逐 Tick 轨道、空斩延迟和循环点
- Buster/蓄力 Resource catalog：`assets_local/zero_mmz3/resources/combat_effects/catalog.json`，当前 SHA-256 为 `6650721a692df401c2f83494d59142224827c4632dbf0afcf0a13fcd2fb1f3ed`；包含 DM133 普通弹、DM134/135 半蓄力形成/飞行、DM136/137 全蓄力形成/飞行，以及 SM000 主/副武器槽两套动画的半蓄力/全蓄力调色板，共 9 个 `.tres`
- ROM 校验：日版 Rev.00，8 MiB，SHA-256 `d4385d42557b111426f44c78d2272cd578d59d472d7e1a108ba6fee6bab3162b`；生成器只读校验，不复制 ROM
- ROM 直出全集：项目根目录 `assets_local/rmz3_rom_extract/`，由 `tools/extract_rmz3_zero_assets.sh` 生成；包含可操作 Zero 的 63 组 motion、699 张 OAM 合成帧、350 张解码 sheet、27 份 GPL 调色板以及 metasprite/sequence JSON 和逐文件哈希
- Godot 全量素材库：`assets_local/zero_mmz3/library/`，把 ROM 直出全集整理为 63 组 motion、137 条 submotion `.tres`、699 张统一 `96 x 96` 身体帧、350 张解码 sheet 和 27 份 GPL 调色板；统一 actor pivot 为 `(50,72)`，原图朝左。`catalog.json` SHA-256 为 `df1c1f70e4b9c106b3e07442dbeeafaa89664b703942359a2f7eeb07940b1793`
- Godot 素材入口：`scripts/rmz_zero_motion_library.gd` 按 motion/submotion 加载；`tools/build_rmz3_zero_library.gd` 重建 Resource；`tests/rmz_zero_library_test.gd` 验证全部 137 条轨道、循环点、纹理引用与基础动作覆盖
- RMZ3 世界素材源库：`assets_local/rmz3_world/`，包含 256 张关卡 tileset、80 份调色板、18 个关卡的 54 份 screen/metatile/attribute 数据、104 份远近景 tilemap，以及 44 组动态和 249 组静态 actor 定义；其中普通敌人、Boss、机关、NPC、投射物和特效均保留 sheet、metasprite 与 sequence。`catalog.json` SHA-256 为 `fab1ff5d02306f05db66a4b2298aa7e59696b1f175dcb8f1399c06751147fa7c`
- 工厂守卫使用 `rmz3_world/actors/static/enemy/pantheon_hunter/` 下的 `sheet.png` 和 `metasprite.json`，地狱蝙蝠首领使用 `rmz3_world/actors/dynamic/hellbat/hellbat/` 下的 19 张图集。只在本地工厂包读取，通过 `scripts/runtime/factory_frames.gd` 在 OAM 拼装前把索引 0 黑色背景转为透明（守卫 `64 × 72` 原点 `(36, 45)` 15 帧；首领 `120 × 104` 原点 `(58, 96)` 46 帧，消除旧画布 299 px 翼尖裁切）。保留原动作时序及可见的深色轮廓，不改共享素材，便携包排除这些数据；明暗背景与像素复核见 [ART02 检查清单](FACTORY_SPRITE_EDGE_AUDIT.md) 与 `tests/factory_sprite_edge_test.gd`。
- 世界素材收集器：项目根目录 `tools/collect_rmz3_world_assets.mjs`；tileset 的调色板索引 0 仅在确认为亮绿色 `#00ff00` 时转换为透明，敌人图像不重新采样。`tests/rmz3_world_library_test.gd` 验证背景、普通敌人和 Boss 的代表性纹理可由 Godot 加载
- 经典杂兵运行时库：`assets_local/rmz3_classic_enemies/`，第一批包含 Pantheon Hunter、Mettaur 与 Batring 的 66 张完整合成帧和 39 条逐 Tick `.tres`；`catalog.json` SHA-256 为 `e6f0e1fcdab62287286f0a451cddbd9decd8aac09c75001f8b453933b57a376a`。`tools/build_rmz3_classic_enemy_library.gd` 从世界素材源库重建，`scripts/rmz_classic_enemy_library.gd` 负责运行时加载，`tests/rmz_classic_enemy_test.gd` 验证全部动作与 Mettaur 防御窗口
- 兼容合成器：项目根目录 `tools/render_rmz3_weapon_frames.gd`，可从完整来源树重建 21 组 236 张 Buster/Saber 身体与刀光帧
- `assets_local/` 缺失时，`player.gd` 自动使用代码绘制的调试占位图

其他研究入口：

- [Capcom《Mega Man Zero/ZX Legacy Collection》官方在线说明书](https://game.capcom.com/manual/MMZZ/)
- [The Spriters Resource：《Mega Man Zero 4》](https://www.spriters-resource.com/game_boy_advance/mmzero4/)

这套区分只服务于构建管理：私人测试版优先加载 `assets_local/`，以后若制作不含原作拆图的构建，删除该目录即可验证回退外观和资源引用是否完整。

## 私人本地 RMZ3 HUD 图集

玩家与 Boss 的纵向血条使用 RMZ3 逆向工程来源树中的原始 HUD 图块。它与 Zero 动作帧一样只存在于被 Git 忽略的 `assets_local/`，不属于可发布的 CC0 素材。

| 项目 | 值 |
| --- | --- |
| 来源文件 | RMZ3 来源树 `graphics/bg/hp_gauge.png` |
| 来源尺寸 | `16 × 760`，每个图块 `8 × 8` |
| 来源 SHA-256 | `0f096f53f0088c99abd880f9c802bb579812a38516fbc1ef8e81ba589a5b3772` |
| Godot 输出 | `assets_local/rmz3_hud/hp_gauge.png` |
| 输出 SHA-256 | `60aac061ace6cb74d19b3c6df341169102822ca46d02a88af9e62e8c97cb920f` |
| 提取脚本 | 项目根目录 `tools/extract_rmz3_hud_assets.sh` |

脚本先核对来源哈希与 `16 × 760` 尺寸，再只把纯黑背景转为透明，不缩放、不重排图块。`scripts/rmz_hud_gauge_layout.gd` 以原始 tile ID 计算玩家左侧血条、Rank/主副武器标记和 Boss 右侧血条；[共用血条控件](scripts/runtime/health_gauges.gd)按当前生命值绘制。玩家每段 4 HP、最多 8 段，首领每层 32 HP。各场景的显示规则与[图形测试](RUNTIME_AND_LAYOUT.md#纵向血条)共用同一份图集。便携包不含图集。

从已校验来源树重新生成：

```bash
tools/extract_rmz3_hud_assets.sh \
  /tmp/rmz3-src/graphics/bg/hp_gauge.png \
  prototype/assets_local/rmz3_hud
```

脚本依赖 ImageMagick 的 `magick` 或 `convert`。来源缺失、哈希不匹配、输入或输出尺寸异常时都会拒绝发布文件。图集和布局的专项回归为 `prototype/tests/rmz3_hud_test.gd`。

## 新素材接收流程

新增素材前必须完成以下检查：

1. 打开原始发布页，确认许可覆盖下载的具体文件和计划用途。
2. 记录页面 URL、作者显示名、许可全文链接、下载文件名和获取日期。
3. 对原始下载物执行 `sha256sum <文件>`，将完整 64 位十六进制值写入本清单。
4. 将修改版放入独立目录，并记录裁切、改色、缩放、重排帧等修改；保留未经修改的来源信息。
5. 无法确认许可、来源失效或混合多种许可时，默认不入库、不发布。
6. 发布前检查实际引用关系，删除未使用的第三方素材，并随发行包提供素材与第三方许可清单。

## 原型与正式成品

这些 CC0 素材用于验证移动、碰撞、镜头和关卡节奏，不应被误称为正式《洛克人》角色素材。若项目继续制作，建议逐步替换为原创角色、敌人、场景、特效、UI、字体、音乐和音效，同时保留本文件的历史来源记录。


## 2026-10-24 基础系统补充

- `assets/fonts/Chinese.ttf`：系统提供的 DroidSansFallbackFull.ttf，版权与 Apache 2.0 许可随附在 `assets/fonts/LICENSE.txt`。
- 中文标题/暂停菜单与资料阅读器由 `ui_style.gd`、`rmz_menu_art.gd`、`armor_chips.gd`、`archive_reader.gd`、`initial_menu.gd`、`settings_menu.gd` 绘制：本地测试包按需加载 `assets_local/rmz3_menu/` 中的武器图标（`weapons/`）、头/胸/脚装甲芯片图标（`metasprites/chip_icon/` 16×16 区域）、四角括号光标切片（`cursors/`）与 `backgrounds/main_viewport_240x160.png` 左上角 `48 × 48` Zero 头像区域（不显示烘焙日文）；便携包完全排除 `assets_local/rmz3_menu/`，自动回退为同配色像素绘制并由 `bash tools/build_playtest.sh check` 验证隔离。
- `assets_local/zero_mmz3/ladder_effects`：本地 RMZ3 `weapon/saber_102` 的 14 张 OAM 合成帧和两个 Resource，由 `prototype/tools/build_ladder_effects.gd` 重建；作为本项目原有私人素材集的延伸。
- `sound_service.gd`：运行时合成的动作反馈音，无外部音频素材。

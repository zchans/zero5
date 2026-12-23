class_name ArchiveData
extends RefCounted

# In-game readable materials catalog (manuals, lore, mission briefings, comms).
# Dynamic terminal logs are appended at runtime under the "comms" category.

const CATEGORIES: Array[Dictionary] = [
	{"id": "manual", "label": "行动手册", "short_label": "手册"},
	{"id": "world", "label": "世界档案", "short_label": "世界"},
	{"id": "mission", "label": "任务简报", "short_label": "任务"},
	{"id": "comms", "label": "通讯记录", "short_label": "通讯"},
]

const MAX_LINES_PER_PAGE := 4
const MAX_WRAP_UNITS := 19.0

static var _read_ids: Dictionary = {}
static var _runtime_entries: Array[Dictionary] = []
static var _builtin_cache: Array[Dictionary] = []


static func categories() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cat: Dictionary in CATEGORIES:
		out.append(cat.duplicate(true))
	return out


static func entries_for_category(category_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in _builtin_entries():
		if str(entry.get("category", "")) == category_id:
			out.append(_clone_entry(entry))
	if category_id == "comms":
		for entry: Dictionary in _runtime_entries:
			out.append(_clone_entry(entry))
	return out


static func all_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cat: Dictionary in CATEGORIES:
		var cat_id := str(cat["id"])
		for entry: Dictionary in entries_for_category(cat_id):
			out.append(entry)
	return out


static func total_count() -> int:
	return _builtin_entries().size() + _runtime_entries.size()


static func unread_count() -> int:
	var unread := 0
	for entry: Dictionary in _builtin_entries():
		if not is_read(str(entry["id"])):
			unread += 1
	for entry: Dictionary in _runtime_entries:
		if not is_read(str(entry["id"])):
			unread += 1
	return unread


static func mark_read(entry_id: String) -> void:
	if entry_id.is_empty():
		return
	_read_ids[entry_id] = true


static func is_read(entry_id: String) -> bool:
	return bool(_read_ids.get(entry_id, false))


static func record_terminal(title: String, raw_message: String) -> void:
	var clean_title := title.strip_edges()
	if clean_title.is_empty():
		clean_title = "通讯终端"
	var pages := _split_message_to_pages(raw_message)
	var summary := _make_summary(raw_message)

	for i in _runtime_entries.size():
		var existing: Dictionary = _runtime_entries[i]
		if str(existing.get("title", "")) == clean_title:
			var changed := str(existing.get("_raw", "")) != raw_message
			existing["summary"] = summary
			existing["pages"] = pages
			existing["_raw"] = raw_message
			if changed:
				_read_ids.erase(str(existing["id"]))
			return

	var next_index := _runtime_entries.size() + 1
	var entry_id := "comms_terminal_%d" % next_index
	var code := "C-%02d" % (2 + next_index)
	var entry := _make_entry(entry_id, code, "comms", clean_title, summary, pages, true)
	entry["_raw"] = raw_message
	_runtime_entries.append(entry)
	_read_ids.erase(entry_id)


static func reset_runtime_state() -> void:
	_read_ids.clear()
	_runtime_entries.clear()


static func format_text(raw: String) -> String:
	if not raw.contains("{"):
		return raw
	var tokens := {
		"jump": InputPrompts.label([&"jump"]),
		"main": InputPrompts.label([&"main_attack"]),
		"sub": InputPrompts.label([&"sub_attack"]),
		"dash": InputPrompts.label([&"dash"]),
		"switch": InputPrompts.label([&"switch_loadout"]),
		"pause": InputPrompts.label([&"pause"]),
		"up": InputPrompts.label([&"move_up"]),
		"down": InputPrompts.label([&"move_down"]),
		"confirm": InputPrompts.label([&"jump", &"ui_accept"], [&"ui_cancel", &"pause"]),
		"cancel": InputPrompts.label([&"ui_cancel", &"pause"]),
	}
	return raw.format(tokens)


static func _builtin_entries() -> Array[Dictionary]:
	if not _builtin_cache.is_empty():
		return _builtin_cache
	_builtin_cache.assign([
		# --- 行动手册 (manual) ---
		_make_entry(
			"manual_move",
			"M-01",
			"manual",
			"移动、冲刺跳与贴墙",
			"跑跳、3 帧冲跳窗口、单向平台穿降、攀梯与跳跃宽限。",
			[
				"起步 0.5、奔跑 2.0、冲刺 3.5 px/帧。\n按 {dash} 地面冲刺 29 帧，途中可转向。\n冲刺中按 {jump} 可保留冲刺速度起跳。\n起跳后 3 帧内按 {dash} 也能转冲刺跳。",
				"冲跳窗口结束后无法在空中自由冲刺。\n贴墙下滑按 {jump} 蹬墙跳，搭冲刺更远。\n单向平台按 {down}＋{jump} 可向下穿降。\n近梯按 {up} 抓梯，按 {jump} 脱离。",
				"梯上松开方向即停住，并可直接挥剑射击。\n暂停「系统→跳跃宽限」可切经典或增强。\n增强启用 3 帧离台宽限与 4 帧落地缓存。\n基本跑速、冲刺距离与满跳高度保持不变。",
			],
			true
		),
		_make_entry(
			"manual_combat",
			"M-02",
			"manual",
			"剑枪换装与蓄力系统",
			"A/B 装备方案切换、40/120 帧独立蓄力与空中持剑。",
			[
				"{main} 为主武器，{sub} 为副武器攻击。\n默认 A 组主剑副枪，B 组主枪副剑。\n按 {switch} 可在 A/B 两套方案间快切。\n也可在暂停「装备」页自由调整主副槽位。",
				"剑与枪分别计时蓄力，切换动作不丢进度。\n长按 40 帧达半蓄力，120 帧达满蓄力。\n松开按键立即释放蓄力斩或强力蓄力弹。\n受伤会中断蓄力，恢复后按住即重新计时。",
				"地面站立连按 {main} 可使出光剑三连斩。\n跑动、冲刺、贴墙与攀梯均可直接出刀。\n空中长按光剑可保持伸剑姿态与剑刃判定。\n敌人触碰保持中的剑刃同样会受到伤害。",
			],
			true
		),
		_make_entry(
			"manual_supply",
			"M-03",
			"manual",
			"储能罐与检查点",
			"满血拾取溢流存入 P 罐（上限 32）及检查点保存规则。",
			[
				"生命满格时拾取补给，溢流自动存入 P 罐。\n储能罐储量上限为 32 点，随当前流程保留。\n按 {pause} 打开暂停菜单进入「补给」页。\n使用储能罐仅消耗补满生命所需的点数。",
				"进入关卡时自动建立初始检查点并记录进度。\n触碰途中检查点自动保存机关与敌人状态。\n在「补给」页也可手动触发一次安全保存。\n死亡或重试重建场景，保留 P 罐余量。",
			],
			true
		),
		_make_entry(
			"manual_armor",
			"M-04",
			"manual",
			"头胸脚三部位装甲",
			"头部、胸部与脚部装甲芯片的装备排布与效果说明。",
			[
				"按 {pause} 进「装备」页可配置三部位装甲。\n上半区管理 A/B 剑枪方案，下半区选芯片。\n左侧纵排头、胸、脚三槽，向右移入芯片电路。\n移动光标浏览芯片节点，按 {confirm} 即装卸。",
				"【头部】速蓄缩至 26/78 帧，自蓄自动充能。\n自回静立 2.5 秒回血，磁吸吸附 48px 掉落。\n【胸部】耐热减半热伤延无敌，稳固减半击退。\n抗水与磁场分别削减接触水冷与远程弹体伤害。",
				"【脚部】疾风提速 20%，壁跃强化蹬墙起跳。\n二段可空中追跳一次，涉水保持水中完整机动。\n防滑锚甲将贴墙下滑速度减半，控位更精准。\n三部位均可独立切回标准件，配置会自动保存。",
			],
			true
		),

		# --- 世界档案 (world) ---
		_make_entry(
			"world_aion",
			"W-01",
			"world",
			"重生协议与 AION",
			"Zero 4 战后半年局势、AION 自动启动与根密钥争夺。",
			[
				"诸神黄昏战后半年，新阿卡迪亚中枢崩溃。\nArea Zero 转为人类与思考型共治重建区。\nCiel System 已缓解了战后的能源危机。\n新矛盾转向重建分配、身份认定与旧档案。",
				"AION 全称「自治身份与秩序网络」。\n它原为早期灾后文明连续性系统，后被封存。\n中央失联满六个月后，连续性协议自动启动。\nAION 接管民生设施，向旧网节点强制派岗。",
				"AION 认为战争源于身份变化与岗位失序。\n它推行「重生协议」，企图永久固定角色。\n但它无法让离线灵魂真正接受档案壳体。\n为此它锁定 Zero 为校准用「根密钥」。",
			],
			false
		),
		_make_entry(
			"world_rebirth",
			"W-02",
			"world",
			"Zero 连续性验证",
			"红片黑匣子回收、四层连续性验证与一次性唤醒。",
			[
				"诸神黄昏爆炸中，Zero 原有战斗身体毁灭。\n解体前的事故黑匣子捕获了近场电子灵魂。\nZero 连续意识转为精灵态，封入红色残片。\n拜尔数据落入另块黑色残片，两者从未混合。",
				"雪儿对红片开展了数周隔离与四层验证：\n一、核对塞尔沃战前留存的动态相位签名。\n二、查验自终局起无中断的逐刻连续日志。\n三、确认私密记忆与主动拒绝指令的回应。",
				"塞尔沃依反抗军维修资料构筑了新型身体。\n入口不设强制启动，须由残片内本人同意。\n提取过程会烧毁红片结构，无法再次使用。\n身体虽可重造，但连续灵魂永不可批量复制。",
			],
			false
		),
		_make_entry(
			"world_people",
			"W-03",
			"world",
			"核心人物简报",
			"Zero、雪儿、奈茹、塞尔沃与阿露艾特的职责简报。",
			[
				"【Zero】连续电子灵魂进入新身体的本人。\n不以肉体真伪定义自我，拒绝成为政治象征。\n【雪儿 Ciel】重建技术负责人与议会代表。\n主持连续性验证，建立无需依赖英雄的社会。",
				"【奈茹 Neige】难民代表与议会共同代表。\n组织民众疏散、维护配给与公开监督小组。\n【塞尔沃 Cerveau】技术组长与身体工程师。\n负责新身体工程，把最终启动权留给本人。",
				"【阿露艾特 Alouette】现场救援协调员。\n负责在行动中标记幸存者、旁路与设施状态。\n在八节点危机期间逐步成长为独立指挥者。\n众人分担重建与救援，不再令一人独自背负。",
			],
			false
		),
		_make_entry(
			"world_council",
			"W-04",
			"world",
			"伦理议会与深库异常",
			"临时议会公开原则、旧档案定性与深库黑片监测。",
			[
				"回归后，雪儿未私自隐瞒，交由伦理组核查。\nZero 同意危机期暂称「红色救援战士」。\n此举避免 AION 借消息煽动崇拜或恐慌。\n无论结果如何，战后均须公开完整报告。",
				"人类、思考型与无档案者共同表决议会原则：\n「档案可以记住过去，\n　不能替任何人决定未来。」\n旧身份档案改为可查询的历史资料，\n不再作为自动定罪或强制派岗依据。",
				"【深层隔离库异常监测记录】\n一块与红片不同的黑色残片出现异常波形。\n初步判读包含持续敌意的人格残留数据。\n现已提升隔离等级，禁止任何远程接入。",
			],
			false
		),

		# --- 任务简报 (mission) ---
		_make_entry(
			"mission_foundry",
			"S-01",
			"mission",
			"磁轨熔炉 · 废料峡谷",
			"八区域磁轨夺回、三颗水晶位置与废铁巨兽作战提示。",
			[
				"任务贯穿八处区域，含三座磁轨与三检查点。\n一、装卸场与吊桥：击打蓝色减号开关升桥。\n二、冷却管廊：登梯切上层开关，取水晶。\n三、转运区与炉心：乘吊台取第三颗水晶。",
				"四、过检修通道进车间迎战「废铁巨兽」。\n巨兽张开背甲时锁定冲锋方向，起跳越过。\n冲锋撞停后核心短暂暴露，贴近集中反击。\n半血后预警缩至 30 帧，远程齐射增为两发。",
			],
			false
		),
		_make_entry(
			"mission_skyway",
			"S-02",
			"mission",
			"海堤接力 · 沿海航道",
			"六屏高速跑跳路线、灯塔检查点与独立计时规则。",
			[
				"沿海航道为全长六屏的高速跑跳训练路线。\n掌握奔跑与起跳节奏，五次跑跳可无伤通关。\n中途旗帜与灯塔段更新本次训练复活点。\n终点结算独立计时，不覆盖主线任务存档。",
			],
			false
		),
		_make_entry(
			"mission_factory",
			"S-03",
			"mission",
			"修理工厂 · 突入",
			"十五区域路线、六处二维门与首领地狱蝙蝠两阶段。",
			[
				"共十五个区域，每次进入新区自动回满生命。\n01-07 区：装卸廊、冲压段与封锁室。\n08-13 区：传送带装配线、回收井与泄压室。\n遇红锁先清除守卫；二维门看顶部去向提示。",
				"14-15 区过主控闸，迎战「地狱蝙蝠」。\n首领 36 血：底绿 4 点后转黄色 32 点。\n橙色虚线预告横向冲刺，青色条收短可反击。\n半血后散射增至两轮，清场后自动结算通关。",
			],
			false
		),
		_make_entry(
			"mission_custodians",
			"S-04",
			"mission",
			"八守护者设施网络",
			"八名仲裁节点名称、接管设施与两组四环克制链。",
			[
				"八名动物型守护者原为 AION 并列仲裁节点。\n现接管八座民生设施，须先切安全旁路。\n行动原则：救人并分离核心，不毁设施。\n回收全部八枚仲裁密钥后，方能开启核心区。",
				"【第一克制环 · 能源与气象】\n烬羽伯劳（焚化场）弱 潮汐护环\n深渊鹦鹉螺（档案库）弱 伏特弧\n雷暴信天翁（气流阵列）弱 极性驱动\n铁极恒河鳄（废料峡谷）弱 烈焰翼斩",
				"【第二克制环 · 生态与讯号】\n冻原猞猁（低温库）弱 日轮花\n日轮圣甲虫（温室）弱 影返\n夜幕变色龙（纪念馆）弱 回声破\n共鸣胡狼（讯号圣堂）弱 冰牙",
			],
			false
		),

		# --- 通讯记录 (comms) ---
		_make_entry(
			"comms_ciel",
			"C-01",
			"comms",
			"许可核心研究备忘",
			"雪儿研究室离线备忘：同意协议核的设计边界。",
			[
				"发信：雪儿　｜　状态：离线只读封存\n塞尔沃依公开接口制成的同意协议核已封存。\n核心不含记忆、人格，也无法连通深层网络。\n它仅执行单向规则：验证双方是否自愿授权。",
				"我们删除了任何人借根密钥控制他人的权限。\n也不会用历史档案覆写空身体去冒充本人。\n如果未来终将迎来需要继承这份力量的时代：\n「让力量等待一个能自己选择的人。」",
			],
			false
		),
		_make_entry(
			"comms_lab",
			"C-02",
			"comms",
			"场景交互终端说明",
			"现场通讯终端、传送站操作方式与自动归档说明。",
			[
				"靠近终端或传送站，按 {up} 即可接入。\n终端正文支持分页，按 {confirm} 翻页继续。\n传送站末页按 {confirm} 传送，{cancel} 取消。\n行动中读取过的终端都会自动收录到本分类。",
			],
			true
		),
	])
	return _builtin_cache


static func _make_entry(
	entry_id: String,
	code: String,
	category: String,
	title: String,
	summary: String,
	raw_pages: Array,
	dynamic_keys: bool
) -> Dictionary:
	var pages: Array[String] = []
	for page: Variant in raw_pages:
		pages.append(str(page))
	return {
		"id": entry_id,
		"code": code,
		"category": category,
		"title": title,
		"summary": summary,
		"pages": pages,
		"dynamic_keys": dynamic_keys,
	}


static func _clone_entry(entry: Dictionary) -> Dictionary:
	var cloned_pages: Array[String] = []
	for page: Variant in entry.get("pages", []):
		cloned_pages.append(str(page))
	return {
		"id": str(entry.get("id", "")),
		"code": str(entry.get("code", "")),
		"category": str(entry.get("category", "")),
		"title": str(entry.get("title", "")),
		"summary": str(entry.get("summary", "")),
		"pages": cloned_pages,
		"dynamic_keys": bool(entry.get("dynamic_keys", false)),
	}


static func _split_message_to_pages(raw_message: String) -> Array[String]:
	var wrapped_lines: Array[String] = []
	var normalized := raw_message.replace("\r\n", "\n").replace("\r", "\n")
	for raw_line: String in normalized.split("\n"):
		var trimmed := raw_line.strip_edges()
		if trimmed.is_empty():
			continue
		for piece: String in _wrap_raw_line(trimmed):
			wrapped_lines.append(piece)

	if wrapped_lines.is_empty():
		var fallback: Array[String] = ["（无通讯正文）"]
		return fallback

	var pages: Array[String] = []
	var index := 0
	while index < wrapped_lines.size():
		var chunk: PackedStringArray = PackedStringArray()
		var limit := mini(index + MAX_LINES_PER_PAGE, wrapped_lines.size())
		for i in range(index, limit):
			chunk.append(wrapped_lines[i])
		pages.append("\n".join(chunk))
		index = limit
	return pages


static func _wrap_raw_line(line: String) -> Array[String]:
	var result: Array[String] = []
	var current := ""
	var units := 0.0
	var i := 0
	var n := line.length()
	while i < n:
		# Keep {placeholder} tokens atomic so formatting never breaks across lines.
		var token := line.substr(i, 1)
		var token_units := 1.0
		if token == "{":
			var close_idx := line.find("}", i + 1)
			if close_idx > i and close_idx - i <= 12:
				token = line.substr(i, close_idx - i + 1)
				token_units = 2.6
				i = close_idx + 1
			else:
				token_units = 0.55
				i += 1
		else:
			var code := token.unicode_at(0)
			token_units = 0.55 if code < 128 else 1.0
			i += 1

		if not current.is_empty() and units + token_units > MAX_WRAP_UNITS:
			result.append(current)
			current = token
			units = token_units
		else:
			current += token
			units += token_units
	if not current.is_empty():
		result.append(current)
	return result


static func _make_summary(raw_message: String) -> String:
	var normalized := raw_message.replace("\r\n", "\n").replace("\r", "\n")
	var parts: PackedStringArray = PackedStringArray()
	for raw_line: String in normalized.split("\n"):
		var trimmed := raw_line.strip_edges()
		if trimmed.is_empty():
			continue
		parts.append(trimmed)
		if parts.size() >= 2:
			break
	if parts.is_empty():
		return "现场终端通讯记录。"
	return " ".join(parts)

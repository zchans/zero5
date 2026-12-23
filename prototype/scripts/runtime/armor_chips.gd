class_name ArmorChips
extends RefCounted

const SLOTS := ["head", "body", "foot"]
const SLOT_LABELS := {
	"head": "头部装甲",
	"body": "胸部装甲",
	"foot": "脚部装甲",
}
const SLOT_SHORT := {
	"head": "头",
	"body": "胸",
	"foot": "脚",
}

const CATALOG := {
	"head": [
		{"id": "none", "slot": "head", "name": "标准头盔", "short": "标准", "frame": 31, "desc": "原厂头部配置，均衡稳定"},
		{"id": "quick_charge", "slot": "head", "name": "速蓄芯片", "short": "速蓄", "frame": 33, "desc": "剑枪蓄力缩短至 26 / 78 帧"},
		{"id": "auto_charge", "slot": "head", "name": "自动蓄力", "short": "自蓄", "frame": 34, "desc": "无需长按攻击键，自动积累武器蓄力"},
		{"id": "auto_recover", "slot": "head", "name": "自动回复", "short": "自回", "frame": 32, "desc": "地面静止站立约 2.5 秒恢复 1 点生命"},
		{"id": "archive_radar", "slot": "head", "name": "磁吸雷达", "short": "磁吸", "frame": 6, "desc": "自动吸附 48 px 内的生命与水晶掉落"},
	],
	"body": [
		{"id": "none", "slot": "body", "name": "标准胸甲", "short": "标准", "frame": 35, "desc": "原厂胸部装甲，标准防护"},
		{"id": "thermal_guard", "slot": "body", "name": "耐热装甲", "short": "耐热", "frame": 37, "desc": "环境/热能伤害减半，受击无敌 +15 帧"},
		{"id": "hydro_guard", "slot": "body", "name": "抗水装甲", "short": "抗水", "frame": 38, "desc": "接触与水冷类伤害减 1 点（最低 1 点）"},
		{"id": "field_guard", "slot": "body", "name": "磁场装甲", "short": "磁场", "frame": 36, "desc": "敌方弹体与远程攻击伤害减 1 点"},
		{"id": "absorber", "slot": "body", "name": "稳固装甲", "short": "稳固", "frame": 40, "desc": "受击击退距离减半，减少后仰失位"},
	],
	"foot": [
		{"id": "none", "slot": "foot", "name": "标准脚甲", "short": "标准", "frame": 41, "desc": "原厂脚部装甲，标准跑跳手感"},
		{"id": "quick_foot", "slot": "foot", "name": "疾风脚甲", "short": "疾风", "frame": 42, "desc": "地面奔跑速度提升 +20%"},
		{"id": "wall_boost", "slot": "foot", "name": "壁跃脚甲", "short": "壁跃", "frame": 43, "desc": "蹬墙起跳初速强化，爬墙跃升更高"},
		{"id": "double_jump", "slot": "foot", "name": "二段脚甲", "short": "二段", "frame": 44, "desc": "滞空期间可追加一次空中二段跳"},
		{"id": "hydro_dash", "slot": "foot", "name": "涉水脚甲", "short": "涉水", "frame": 45, "desc": "水中保持完整重力与地面级冲刺机动"},
		{"id": "spike_grip", "slot": "foot", "name": "防滑锚甲", "short": "锚甲", "frame": 46, "desc": "贴墙下滑速度减半，精准控位更稳"},
	],
}


static func chips_for_slot(slot: String) -> Array[Dictionary]:
	var normalized := _normalize_slot(slot)
	var out: Array[Dictionary] = []
	if not CATALOG.has(normalized):
		return out
	for entry: Dictionary in CATALOG[normalized]:
		out.append(entry.duplicate(true))
	return out


static func chip_ids_for_slot(slot: String) -> Array[String]:
	var normalized := _normalize_slot(slot)
	var out: Array[String] = []
	if not CATALOG.has(normalized):
		return out
	for entry: Dictionary in CATALOG[normalized]:
		out.append(String(entry["id"]))
	return out


static func chip_info(slot: String, chip_id: String) -> Dictionary:
	var normalized_slot := _normalize_slot(slot)
	if not CATALOG.has(normalized_slot):
		return {}
	var normalized_chip := chip_id.strip_edges().to_lower()
	var entries: Array = CATALOG[normalized_slot]
	for entry: Dictionary in entries:
		if String(entry["id"]) == normalized_chip:
			return entry.duplicate(true)
	return (entries[0] as Dictionary).duplicate(true)


static func is_valid_chip(slot: String, chip_id: String) -> bool:
	var normalized_slot := _normalize_slot(slot)
	if not CATALOG.has(normalized_slot):
		return false
	var normalized_chip := chip_id.strip_edges().to_lower()
	for entry: Dictionary in CATALOG[normalized_slot]:
		if String(entry["id"]) == normalized_chip:
			return true
	return false


static func sanitize(slot: String, chip_id: Variant) -> String:
	var normalized_slot := _normalize_slot(slot)
	if not CATALOG.has(normalized_slot):
		return "none"
	if chip_id is String or chip_id is StringName:
		var candidate := String(chip_id).strip_edges().to_lower()
		if is_valid_chip(normalized_slot, candidate):
			return candidate
	return "none"


static func slot_label(slot: String) -> String:
	return String(SLOT_LABELS.get(_normalize_slot(slot), ""))


static func _normalize_slot(slot: String) -> String:
	return slot.strip_edges().to_lower()

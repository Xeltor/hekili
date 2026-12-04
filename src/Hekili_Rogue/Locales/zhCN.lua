-- Locales/zhCN.lua
-- Simplified Chinese (zhCN) translation of Hekili Forever (Hekili_Rogue). Written by tools/locales.py, which keeps the translations and adds
-- new text as it appears: only edit the L[...] lines, other changes here are lost.
--
-- To translate a line, remove the "-- " in front and type the translation between the empty quotes:
--     -- L["Reset"] = ""
-- becomes
--     L["Reset"] = "..."
-- The key in L["..."] is the English text: leave it exactly as it is. Untranslated lines show in English. Keep every
-- format code (%s, %d, %.1f...), colour (|cFFFFD100...|r), texture (|T...|t) and line break (\n) of the English text.

local L = LibStub("AceLocale-3.0"):NewLocale("Hekili_Rogue", "zhCN")
if not L then
    return
end

-- Hekili_Rogue/Rogue.lua
L["Assassination"] = "刺杀"
L["Combat"] = "战斗"
L["Subtlety"] = "敏锐"
-- L["Always Behind"] = ""
L["Allow attacks that require being behind the target when the addon cannot infer your position."] = "当插件无法判断你的位置时，允许推荐必须在目标背后施放的攻击。"
-- L["Continuous Combat"] = ""
L["Keep {spell:5171} on ordinary enemies when you expect to keep fighting between targets. Raid priorities are unchanged."] = "如果预计切换目标后会继续战斗，在对付普通敌人时保持{spell:5171}。团队副本的优先级保持不变。"
-- L["Stun Spacing"] = ""
L["Minimum seconds between our stun attempts on the same target. This conservative spacing is not a full diminishing-returns tracker. Zero disables spacing."] = "对同一目标两次尝试施加昏迷之间的最短间隔（秒）。这项保守的限制只能反映部分昏迷效果递减情况。设为 0 可取消间隔限制。"
-- L["Poison Reminders"] = ""
L["Suggest poisons for uncoated weapons before combat, independently of the Potions toggle. Existing weapon coatings are kept."] = "战斗前建议给没有涂层的武器涂毒，不受“药水”开关影响。武器上已有的涂层会保留。"
-- L["Automatic"] = ""
-- L["Instant Poison"] = ""
-- L["Deadly Poison"] = ""
-- L["No Reminder"] = ""
-- L["Main Hand Poison"] = ""
L["Automatic uses Instant Poison. This preference only applies when the weapon is uncoated."] = "“自动”使用速效毒药。此偏好仅适用于没有涂层的武器。"
-- L["Off Hand Poison"] = ""
L["Automatic prefers Deadly Poison on durable targets and Instant Poison otherwise. This preference only applies when the weapon is uncoated."] = "“自动”对耐打的目标优先使用致命毒药，其他情况下使用速效毒药。此偏好仅适用于没有涂层的武器。"
L["Rotation"] = "循环"
L["Which abilities the priority recommends."] = "优先级推荐哪些技能。"
L["Use {spell:53}"] = "使用{spell:53}"
L["Builds combo points with {spell:53}, keeps {spell:16511} on the target and spends 4 combo points on {spell:2098}, for a dagger in your main hand."] = "用{spell:53}积攒连击点，在目标身上保持{spell:16511}，并以4个连击点施放{spell:2098}，适用于主手持匕首。"
L["Use {spell:8647}"] = "使用{spell:8647}"
L["Keeps {spell:8647} on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."] = "在目标身上保持{spell:8647}，需要刷新时暂缓其他终结技，适用于团队分配给你时。"
L["Start in {spell:1784}"] = "以{spell:1784}开始"
L["Recommends {spell:1784} before the pull."] = "开怪前推荐{spell:1784}。"
L["Use {spell:8676} Opener"] = "以{spell:8676}开场"
L["Opens the fight with {spell:8676} when you start in {spell:1784}. While on, {spell:1856} is not used for damage."] = "以{spell:1784}开始战斗时，以{spell:8676}开场。开启时，不会为伤害使用{spell:1856}。"
L["Use {spell:1856} for Damage"] = "为伤害使用{spell:1856}"
L["Recommends {spell:1856} during the fight for its damage, then {spell:8676} from the {spell:1784} it gives with {spell:14079}; without it, {spell:703} only if its effect is not already on the target. Off: neither."] = "在战斗中为伤害推荐{spell:1856}，然后利用其带来的{spell:1784}：有{spell:14079}时使用{spell:8676}；否则仅在目标身上尚无其效果时使用{spell:703}。关闭：两者都不用。"
L["Prioritise {spell:5171}"] = "优先{spell:5171}"
L["Refreshes {spell:5171} before your damage finishers."] = "在伤害终结技之前刷新{spell:5171}。"
L["Combat (wowsims.com)"] = "战斗（wowsims）"
L["Assassination (wowsims.com)"] = "刺杀（wowsims）"
L["Subtlety (wowsims.com)"] = "敏锐（wowsims）"

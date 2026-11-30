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
L["Keep Slice and Dice on ordinary enemies when you expect to keep fighting between targets. Raid priorities are unchanged."] = "如果预计切换目标后会继续战斗，在对付普通敌人时保持切割。团队副本的优先级保持不变。"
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
L["Use Backstab"] = "使用背刺"
L["Builds combo points with Backstab, keeps Hemorrhage on the target and spends 4 combo points on Eviscerate, for a dagger in your main hand."] = "用背刺积攒连击点，在目标身上保持出血，并以4个连击点施放剔骨，适用于主手持匕首。"
L["Use Expose Armor"] = "使用破甲"
L["Keeps Expose Armor on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."] = "在目标身上保持破甲，需要刷新时暂缓其他终结技，适用于团队分配给你破甲时。"
L["Start in Stealth"] = "以潜行开始"
L["Recommends Stealth before the pull."] = "开怪前推荐潜行。"
L["Use Ambush Opener"] = "以伏击开场"
L["Opens the fight with Ambush from Stealth, and uses Vanish to set up another Ambush. Does nothing with Use Vanish for Damage off."] = "从潜行中以伏击开场，并用消失准备下一次伏击。关闭“为伤害使用消失”时无效。"
L["Use Vanish for Damage"] = "为伤害使用消失"
L["Recommends Vanish during the fight for its damage, then Garrote from the stealth it gives. Off: neither."] = "在战斗中为伤害推荐消失，然后利用其带来的潜行使用绞喉。关闭：两者都不用。"
L["Prioritise Slice and Dice"] = "优先切割"
L["Refreshes Slice and Dice before your damage finishers."] = "在伤害终结技之前刷新切割。"
L["Combat (wowsims.com)"] = "战斗（wowsims）"
L["Assassination (wowsims.com)"] = "刺杀（wowsims）"
L["Subtlety (wowsims.com)"] = "敏锐（wowsims）"

-- No longer used (the English changed or went away): reuse or delete
L["Opens the fight with Ambush from Stealth, and uses Vanish to set up another Ambush."] = "从潜行中以伏击开场，并用消失再次准备伏击。"
L["Recommends Vanish during the fight for its damage."] = "战斗中为其伤害推荐消失。"

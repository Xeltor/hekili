-- Locales/frFR.lua
-- French (frFR) translation of Hekili Forever (Hekili_Rogue). Written by tools/locales.py, which keeps the translations and adds
-- new text as it appears: only edit the L[...] lines, other changes here are lost.
--
-- To translate a line, remove the "-- " in front and type the translation between the empty quotes:
--     -- L["Reset"] = ""
-- becomes
--     L["Reset"] = "..."
-- The key in L["..."] is the English text: leave it exactly as it is. Untranslated lines show in English. Keep every
-- format code (%s, %d, %.1f...), colour (|cFFFFD100...|r), texture (|T...|t) and line break (\n) of the English text.

local L = LibStub("AceLocale-3.0"):NewLocale("Hekili_Rogue", "frFR")
if not L then
    return
end

-- Hekili_Rogue/Rogue.lua
L["Assassination"] = "Assassinat"
L["Combat"] = "Combat"
L["Subtlety"] = "Finesse"
-- L["Always Behind"] = ""
L["Allow attacks that require being behind the target when the addon cannot infer your position."] = "Autorise les attaques qui exigent d'être derrière la cible lorsque l'addon ne peut pas déterminer ta position."
-- L["Continuous Combat"] = ""
L["Keep Slice and Dice on ordinary enemies when you expect to keep fighting between targets. Raid priorities are unchanged."] = "Maintient Débiter contre les ennemis ordinaires si tu comptes poursuivre le combat en changeant de cible. Les priorités en raid restent inchangées."
-- L["Stun Spacing"] = ""
L["Minimum seconds between our stun attempts on the same target. This conservative spacing is not a full diminishing-returns tracker. Zero disables spacing."] = "Intervalle minimal en secondes entre tes tentatives d'étourdissement sur la même cible. Cette précaution ne tient compte que partiellement des rendements décroissants. Une valeur de 0 désactive l'intervalle minimal."
-- L["Poison Reminders"] = ""
L["Suggest poisons for uncoated weapons before combat, independently of the Potions toggle. Existing weapon coatings are kept."] = "Suggère d'appliquer du poison aux armes sans enduit avant le combat, indépendamment de l'option « Potions ». Les enduits déjà appliqués sont conservés."
-- L["Automatic"] = ""
-- L["Instant Poison"] = ""
-- L["Deadly Poison"] = ""
-- L["No Reminder"] = ""
-- L["Main Hand Poison"] = ""
L["Automatic uses Instant Poison. This preference only applies when the weapon is uncoated."] = "« Automatique » utilise Poison instantané. Cette préférence ne s'applique qu'aux armes sans enduit."
-- L["Off Hand Poison"] = ""
L["Automatic prefers Deadly Poison on durable targets and Instant Poison otherwise. This preference only applies when the weapon is uncoated."] = "« Automatique » privilégie Poison mortel sur les cibles résistantes et utilise Poison instantané dans les autres cas. Cette préférence ne s'applique qu'aux armes sans enduit."
L["Rotation"] = "Rotation"
L["Which abilities the priority recommends."] = "Les techniques que la priorité recommande."
L["Use Backstab"] = "Utiliser Attaque sournoise"
L["Builds combo points with Backstab, keeps Hemorrhage on the target and spends 4 combo points on Eviscerate, for a dagger in your main hand."] = "Génère des points de combo avec Attaque sournoise, maintient Hémorragie sur la cible et dépense 4 points de combo en Éviscération, pour une dague en main droite."
L["Use Expose Armor"] = "Utiliser Exposer l'armure"
L["Keeps Expose Armor on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."] = "Maintient Exposer l'armure sur la cible et retient tes autres coups de grâce tant qu'il faut la renouveler, quand ton raid te l'attribue."
L["Start in Stealth"] = "Commencer en Camouflage"
L["Recommends Stealth before the pull."] = "Recommande Camouflage avant le pull."
L["Use Ambush Opener"] = "Ouvrir avec Embuscade"
L["Opens the fight with Ambush from Stealth, and uses Vanish to set up another Ambush. Does nothing with Use Vanish for Damage off."] = "Ouvre le combat par une Embuscade depuis le Camouflage et utilise Disparition pour préparer une autre Embuscade. Sans effet si Utiliser Disparition pour les dégâts est désactivé."
L["Use Vanish for Damage"] = "Utiliser Disparition pour les dégâts"
L["Recommends Vanish during the fight for its damage, then Garrote from the stealth it gives. Off: neither."] = "Recommande Disparition pendant le combat pour ses dégâts, puis Garrot depuis le camouflage qu'elle donne. Désactivé : ni l'un ni l'autre."
L["Prioritise Slice and Dice"] = "Prioriser Débiter"
L["Refreshes Slice and Dice before your damage finishers."] = "Renouvelle Débiter avant tes coups de grâce de dégâts."
L["Combat (wowsims.com)"] = "Combat (wowsims.com)"
L["Assassination (wowsims.com)"] = "Assassinat (wowsims.com)"
L["Subtlety (wowsims.com)"] = "Finesse (wowsims.com)"

-- No longer used (the English changed or went away): reuse or delete
L["Opens the fight with Ambush from Stealth, and uses Vanish to set up another Ambush."] = "Ouvre le combat avec Embuscade depuis le Camouflage et utilise Disparition pour préparer une autre Embuscade."
L["Recommends Vanish during the fight for its damage."] = "Recommande Disparition pendant le combat pour ses dégâts."

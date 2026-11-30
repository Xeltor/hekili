-- Locales/esES.lua
-- Spanish (esES, esMX) translation of Hekili Forever (Hekili_Rogue). Written by tools/locales.py, which keeps the translations and adds
-- new text as it appears: only edit the L[...] lines, other changes here are lost.
--
-- To translate a line, remove the "-- " in front and type the translation between the empty quotes:
--     -- L["Reset"] = ""
-- becomes
--     L["Reset"] = "..."
-- The key in L["..."] is the English text: leave it exactly as it is. Untranslated lines show in English. Keep every
-- format code (%s, %d, %.1f...), colour (|cFFFFD100...|r), texture (|T...|t) and line break (\n) of the English text.

local Locale = LibStub("AceLocale-3.0")
local L = Locale:NewLocale("Hekili_Rogue", "esES") or Locale:NewLocale("Hekili_Rogue", "esMX")
if not L then
    return
end

-- Hekili_Rogue/Rogue.lua
L["Assassination"] = "Asesinato"
L["Combat"] = "Combate"
L["Subtlety"] = "Sutileza"
-- L["Always Behind"] = ""
L["Allow attacks that require being behind the target when the addon cannot infer your position."] = "Permite los ataques que requieren estar detrás del objetivo cuando el accesorio no puede determinar tu posición."
-- L["Continuous Combat"] = ""
L["Keep Slice and Dice on ordinary enemies when you expect to keep fighting between targets. Raid priorities are unchanged."] = "Mantiene Hacer picadillo contra enemigos normales si prevés seguir luchando al cambiar de objetivo. Las prioridades de banda no cambian."
-- L["Stun Spacing"] = ""
L["Minimum seconds between our stun attempts on the same target. This conservative spacing is not a full diminishing-returns tracker. Zero disables spacing."] = "Intervalo mínimo en segundos entre tus intentos de aturdir al mismo objetivo. Esta precaución solo cubre parte de los rendimientos decrecientes. Con 0 se desactiva el intervalo mínimo."
-- L["Poison Reminders"] = ""
L["Suggest poisons for uncoated weapons before combat, independently of the Potions toggle. Existing weapon coatings are kept."] = "Sugiere aplicar venenos a las armas sin recubrimiento antes del combate, independientemente de la opción «Pociones». Se conservan los recubrimientos activos."
-- L["Automatic"] = ""
-- L["Instant Poison"] = ""
-- L["Deadly Poison"] = ""
-- L["No Reminder"] = ""
-- L["Main Hand Poison"] = ""
L["Automatic uses Instant Poison. This preference only applies when the weapon is uncoated."] = "«Automático» usa Veneno instantáneo. Esta preferencia solo se aplica a las armas sin recubrimiento."
-- L["Off Hand Poison"] = ""
L["Automatic prefers Deadly Poison on durable targets and Instant Poison otherwise. This preference only applies when the weapon is uncoated."] = "«Automático» prefiere Veneno mortal contra objetivos resistentes y usa Veneno instantáneo en los demás casos. Esta preferencia solo se aplica a las armas sin recubrimiento."
L["Rotation"] = "Rotación"
L["Which abilities the priority recommends."] = "Qué habilidades recomienda la prioridad."
L["Use Backstab"] = "Usar Puñalada"
L["Builds combo points with Backstab, keeps Hemorrhage on the target and spends 4 combo points on Eviscerate, for a dagger in your main hand."] = "Genera puntos de combo con Puñalada, mantiene Hemorragia en el objetivo y gasta 4 puntos de combo en Eviscerar, para una daga en tu mano principal."
L["Use Expose Armor"] = "Usar Exponer armadura"
L["Keeps Expose Armor on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."] = "Mantiene Exponer armadura en el objetivo y retiene tus otros remates mientras necesite renovarse, para cuando tu banda te lo asigne."
L["Start in Stealth"] = "Empezar en Sigilo"
L["Recommends Stealth before the pull."] = "Recomienda Sigilo antes del pull."
L["Use Ambush Opener"] = "Abrir con Emboscada"
L["Opens the fight with Ambush from Stealth, and uses Vanish to set up another Ambush. Does nothing with Use Vanish for Damage off."] = "Abre el combate con Emboscada desde Sigilo y usa Esfumar para preparar otra Emboscada. No hace nada si Usar Esfumar para daño está desactivado."
L["Use Vanish for Damage"] = "Usar Esfumar para daño"
L["Recommends Vanish during the fight for its damage, then Garrote from the stealth it gives. Off: neither."] = "Recomienda Esfumar durante el combate por su daño, y después Garrote desde el sigilo que concede. Desactivado: ninguno de los dos."
L["Prioritise Slice and Dice"] = "Priorizar Hacer picadillo"
L["Refreshes Slice and Dice before your damage finishers."] = "Renueva Hacer picadillo antes de tus remates de daño."
L["Combat (wowsims.com)"] = "Combate (wowsims.com)"
L["Assassination (wowsims.com)"] = "Asesinato (wowsims.com)"
L["Subtlety (wowsims.com)"] = "Sutileza (wowsims.com)"

-- No longer used (the English changed or went away): reuse or delete
L["Opens the fight with Ambush from Stealth, and uses Vanish to set up another Ambush."] = "Abre el combate con Emboscada desde Sigilo y usa Esfumar para preparar otra Emboscada."
L["Recommends Vanish during the fight for its damage."] = "Recomienda Esfumar durante el combate por su daño."

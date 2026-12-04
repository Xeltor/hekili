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
L["Use {spell:53}"] = "Usar {spell:53}"
L["Builds combo points with {spell:53}, keeps {spell:16511} on the target and spends 4 combo points on {spell:2098}, for a dagger in your main hand."] = "Genera puntos de combo con {spell:53}, mantiene {spell:16511} en el objetivo y gasta 4 puntos de combo en {spell:2098}, para una daga en tu mano principal."
L["Use {spell:8647}"] = "Usar {spell:8647}"
L["Keeps {spell:8647} on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."] = "Mantiene {spell:8647} en el objetivo y retiene tus otros remates mientras necesite renovarse, para cuando tu banda te lo asigne."
L["Start in {spell:1784}"] = "Empezar en {spell:1784}"
L["Recommends {spell:1784} before the pull."] = "Recomienda {spell:1784} antes del pull."
L["Use {spell:8676} Opener"] = "Abrir con {spell:8676}"
L["Opens the fight with {spell:8676} when you start in {spell:1784}. While on, {spell:1856} is not used for damage."] = "Abre el combate con {spell:8676} cuando empiezas en {spell:1784}. Mientras está activado, {spell:1856} no se usa para daño."
L["Use {spell:1856} for Damage"] = "Usar {spell:1856} para daño"
L["Recommends {spell:1856} during the fight for its damage, then {spell:8676} from the {spell:1784} it gives with {spell:14079}; without it, {spell:703} only if its effect is not already on the target. Off: neither."] = "Recomienda {spell:1856} durante el combate por su daño, y después, desde el {spell:1784} que concede, {spell:8676} si tienes {spell:14079}; si no, {spell:703} solo si su efecto no está ya activo en el objetivo. Desactivado: ninguno de los dos."
L["Prioritise {spell:5171}"] = "Priorizar {spell:5171}"
L["Refreshes {spell:5171} before your damage finishers."] = "Renueva {spell:5171} antes de tus remates de daño."
L["Combat (wowsims.com)"] = "Combate (wowsims.com)"
L["Assassination (wowsims.com)"] = "Asesinato (wowsims.com)"
L["Subtlety (wowsims.com)"] = "Sutileza (wowsims.com)"

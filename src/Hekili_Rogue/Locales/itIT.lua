-- Locales/itIT.lua
-- Italian (itIT) translation of Hekili Forever (Hekili_Rogue). Written by tools/locales.py, which keeps the translations and adds
-- new text as it appears: only edit the L[...] lines, other changes here are lost.
--
-- To translate a line, remove the "-- " in front and type the translation between the empty quotes:
--     -- L["Reset"] = ""
-- becomes
--     L["Reset"] = "..."
-- The key in L["..."] is the English text: leave it exactly as it is. Untranslated lines show in English. Keep every
-- format code (%s, %d, %.1f...), colour (|cFFFFD100...|r), texture (|T...|t) and line break (\n) of the English text.

local L = LibStub("AceLocale-3.0"):NewLocale("Hekili_Rogue", "itIT")
if not L then
    return
end

-- Hekili_Rogue/Rogue.lua
L["Assassination"] = "Assassinio"
L["Combat"] = "Combattimento"
L["Subtlety"] = "Scaltrezza"
-- L["Always Behind"] = ""
L["Allow attacks that require being behind the target when the addon cannot infer your position."] = "Consente gli attacchi che richiedono di essere alle spalle del bersaglio quando l'addon non riesce a determinare la tua posizione."
-- L["Continuous Combat"] = ""
L["Keep Slice and Dice on ordinary enemies when you expect to keep fighting between targets. Raid priorities are unchanged."] = "Mantiene attivo Slice and Dice contro i nemici comuni se prevedi di continuare a combattere dopo aver cambiato bersaglio. Le priorità in incursione restano invariate."
-- L["Stun Spacing"] = ""
L["Minimum seconds between our stun attempts on the same target. This conservative spacing is not a full diminishing-returns tracker. Zero disables spacing."] = "Intervallo minimo in secondi tra i tuoi tentativi di stordire lo stesso bersaglio. Questa precauzione tiene conto solo in parte dei rendimenti decrescenti. Imposta 0 per disattivare l'intervallo minimo."
-- L["Poison Reminders"] = ""
L["Suggest poisons for uncoated weapons before combat, independently of the Potions toggle. Existing weapon coatings are kept."] = "Suggerisce di applicare veleni alle armi prive di rivestimento prima del combattimento, indipendentemente dall'opzione «Pozioni». I rivestimenti già applicati vengono mantenuti."
-- L["Automatic"] = ""
-- L["Instant Poison"] = ""
-- L["Deadly Poison"] = ""
-- L["No Reminder"] = ""
-- L["Main Hand Poison"] = ""
L["Automatic uses Instant Poison. This preference only applies when the weapon is uncoated."] = "«Automatica» usa Veleno Istantaneo. Questa preferenza si applica solo alle armi prive di rivestimento."
-- L["Off Hand Poison"] = ""
L["Automatic prefers Deadly Poison on durable targets and Instant Poison otherwise. This preference only applies when the weapon is uncoated."] = "«Automatica» preferisce Veleno Mortale contro i bersagli resistenti e usa Veleno Istantaneo negli altri casi. Questa preferenza si applica solo alle armi prive di rivestimento."
L["Rotation"] = "Rotazione"
L["Which abilities the priority recommends."] = "Quali abilità raccomanda la priorità."
L["Use {spell:53}"] = "Usa {spell:53}"
L["Builds combo points with {spell:53}, keeps {spell:16511} on the target and spends 4 combo points on {spell:2098}, for a dagger in your main hand."] = "Accumula punti combo con {spell:53}, mantiene {spell:16511} sul bersaglio e spende 4 punti combo in {spell:2098}, per un pugnale nella mano primaria."
L["Use {spell:8647}"] = "Usa {spell:8647}"
L["Keeps {spell:8647} on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."] = "Mantiene {spell:8647} sul bersaglio e trattiene le altre mosse finali finché va rinnovata, per quando la tua incursione te la assegna."
L["Start in {spell:1784}"] = "Inizia in {spell:1784}"
L["Recommends {spell:1784} before the pull."] = "Raccomanda {spell:1784} prima del pull."
L["Use {spell:8676} Opener"] = "Apri con {spell:8676}"
L["Opens the fight with {spell:8676} when you start in {spell:1784}. While on, {spell:1856} is not used for damage."] = "Apre il combattimento con {spell:8676} quando inizi in {spell:1784}. Se attivo, {spell:1856} non viene usato per i danni."
L["Use {spell:1856} for Damage"] = "Usa {spell:1856} per i danni"
L["Recommends {spell:1856} during the fight for its damage, then {spell:8676} from the {spell:1784} it gives with {spell:14079}; without it, {spell:703} only if its effect is not already on the target. Off: neither."] = "Raccomanda {spell:1856} durante il combattimento per i suoi danni, poi, dalla {spell:1784} che concede, {spell:8676} con {spell:14079}; senza, {spell:703} solo se il suo effetto non è già attivo sul bersaglio. Disattivato: nessuno dei due."
L["Prioritise {spell:5171}"] = "Dai priorità a {spell:5171}"
L["Refreshes {spell:5171} before your damage finishers."] = "Rinnova {spell:5171} prima delle mosse finali di danno."
L["Combat (wowsims.com)"] = "Combattimento (wowsims.com)"
L["Assassination (wowsims.com)"] = "Assassinio (wowsims.com)"
L["Subtlety (wowsims.com)"] = "Scaltrezza (wowsims.com)"

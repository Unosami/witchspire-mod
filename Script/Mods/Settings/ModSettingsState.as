/**
 * Shared, persistent-for-the-session state for mod features, read by both the
 * settings menu (Script/Mods/Settings) and whatever mod owns the feature. Add
 * one console variable per setting here, plus a control for it in
 * ModSettingsWindow.as - that's the whole integration surface for a new mod.
 * Keys live next door in ModKeybinds.as.
 *
 * Plain mutable global variables aren't supported by this Angelscript fork
 * ("Global variable must be const"), so state lives in a console variable
 * instead - the FConsoleVariable handle itself is const, but the console
 * variable it wraps is mutable via GetBool()/SetBool() and friends. Same
 * pattern the game's own Core/Console/ConsoleVariables.as uses, which also
 * means every setting below can be read or set straight from the console.
 */
namespace ModSettings
{
    const FConsoleVariable AutoRunEnabled("WitchspireMod.AutoRun.Enabled", true);
    const FConsoleVariable BulkCraftingQuantityEnabled("WitchspireMod.Crafting.BulkQuantityEnabled", true);
    const FConsoleVariable ScaleCraftingQuantityEnabled("WitchspireMod.Crafting.ScaleQuantityEnabled", true);
    const FConsoleVariable CraftingMinButtonEnabled("WitchspireMod.Crafting.MinButtonEnabled", true);
    const FConsoleVariable CraftingUiDebugEnabled("WitchspireMod.Crafting.LogQuantityUi", false);

    // Passive Skill Effects (Script/Mods/PassiveSkills). Turning this off strips
    // the gameplay effects off every player within half a second and makes the
    // farming, sprint and witchcraft hooks no-ops, so the game plays vanilla
    // again without a restart.
    const FConsoleVariable PassiveSkillsEnabled("WitchspireMod.PassiveSkills.Enabled", true);
    const FConsoleVariable PassiveSkillsTooltips("WitchspireMod.PassiveSkills.Tooltips", true);
    const FConsoleVariable PassiveSkillsDebug("WitchspireMod.PassiveSkills.LogDetail", false);

    // Read off UPlayerSkillsComponent::MaxLevel by the subsystem once a player
    // exists, so the Bonding curve can be pinned to the real top of the track
    // rather than an assumed 100. Readable from the console to see what this
    // install actually caps skills at.
    const FConsoleVariable PassiveSkillsMaxLevel("WitchspireMod.PassiveSkills.MaxSkillLevel", int(100));

    // Pickup range (Script/Mods/PickupRange). The bonus is in metres on top of
    // vanilla's own reach, which is about 2.5m - the item's interactable capsule
    // plus the player's. Zero, or the switch off, is exactly vanilla again.
    const FConsoleVariable PickupRangeEnabled("WitchspireMod.PickupRange.Enabled", true);
    const FConsoleVariable PickupRangeBonusMeters("WitchspireMod.PickupRange.BonusMeters", int(3));

    const FConsoleVariable HotDepositEnabled("WitchspireMod.HotDeposit.Enabled", true);
    const FConsoleVariable HotDepositRangeMeters("WitchspireMod.HotDeposit.RangeMeters", int(20));
    const FConsoleVariable HotDepositIncludeHotbar("WitchspireMod.HotDeposit.IncludeHotbar", false);
    const FConsoleVariable HotDepositNotify("WitchspireMod.HotDeposit.Notify", true);
    const FConsoleVariable HotDepositDebug("WitchspireMod.HotDeposit.LogDetail", false);

    // What the last hot-deposit press did, so the settings menu can show it.
    // On-screen debug text (Print) is compiled out of this Shipping build, and
    // the game's own notification widgets are all enum- or item-driven with no
    // free-text entry point, so the menu is the only place a mod can report.
    const FConsoleVariable HotDepositLastResult("WitchspireMod.HotDeposit.LastResult", "");

    // Set by ModSettingsMenuSubsystem while the ImGui panel is up. The panel
    // draws outside the game's widget layers, so gameplay hotkeys have no other
    // way to know they should hold off - see ModKeys::GameplayHotkeysAllowed.
    const FConsoleVariable SettingsMenuOpen("WitchspireMod.Settings.MenuOpen", false);

    // Raised for one frame when the settings-menu key is rebound from inside the
    // window, so the press that did the rebinding doesn't also close it.
    const FConsoleVariable SettingsMenuKeyJustRebound("WitchspireMod.Settings.MenuKeyJustRebound", false);
}

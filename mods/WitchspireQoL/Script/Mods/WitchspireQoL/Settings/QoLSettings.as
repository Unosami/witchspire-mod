/**
 * Shared, persistent-for-the-session state for this mod's features, read by
 * both the settings menu (Script/Mods/WitchspireQoL/Settings) and whatever
 * feature owns the setting. Add one console variable per setting here, plus a
 * control for it in QoLSettingsWindow.as - that's the whole integration surface
 * for a new feature. Keys live next door in QoLKeys.as.
 *
 * Everything here is prefixed WitchspireQoL so it cannot collide with another
 * mod's console variables, including Witchspire Passive Skill Effects, which
 * ships separately and keeps its own WitchspireSkills.* set.
 *
 * Plain mutable global variables aren't supported by this Angelscript fork
 * ("Global variable must be const"), so state lives in a console variable
 * instead - the FConsoleVariable handle itself is const, but the console
 * variable it wraps is mutable via GetBool()/SetBool() and friends. Same
 * pattern the game's own Core/Console/ConsoleVariables.as uses, which also
 * means every setting below can be read or set straight from the console.
 */
namespace QoLSettings
{
    const FConsoleVariable AutoRunEnabled("WitchspireQoL.AutoRun.Enabled", true);
    const FConsoleVariable BulkCraftingQuantityEnabled("WitchspireQoL.Crafting.BulkQuantityEnabled", true);
    const FConsoleVariable ScaleCraftingQuantityEnabled("WitchspireQoL.Crafting.ScaleQuantityEnabled", true);
    const FConsoleVariable CraftingMinButtonEnabled("WitchspireQoL.Crafting.MinButtonEnabled", true);
    const FConsoleVariable CraftingUiDebugEnabled("WitchspireQoL.Crafting.LogQuantityUi", false);

    // Pickup range (Script/Mods/WitchspireQoL/PickupRange). The bonus is in
    // metres on top of vanilla's own reach, which is about 2.5m - the item's
    // interactable capsule plus the player's. Zero, or the switch off, is
    // exactly vanilla again.
    const FConsoleVariable PickupRangeEnabled("WitchspireQoL.PickupRange.Enabled", true);
    const FConsoleVariable PickupRangeBonusMeters("WitchspireQoL.PickupRange.BonusMeters", int(3));

    // Whether an item that appears already inside the pickup range is collected
    // there and then, instead of waiting for the player to leave the range and
    // walk back in. See UPickupRangeSubsystem::CollectPass for why that wait
    // exists at all and what this does about it.
    const FConsoleVariable PickupRangeCollectOnSpawn("WitchspireQoL.PickupRange.CollectOnSpawn", true);

    // Shows the running tally from UPickupRangeSubsystem::GetDiagnosticSummary
    // in the settings menu. The gap between "appeared in range" and "collected"
    // is the number to watch when this feature misbehaves.
    const FConsoleVariable PickupRangeDebug("WitchspireQoL.PickupRange.ShowCounters", false);

    const FConsoleVariable HotDepositEnabled("WitchspireQoL.HotDeposit.Enabled", true);
    const FConsoleVariable HotDepositRangeMeters("WitchspireQoL.HotDeposit.RangeMeters", int(20));
    const FConsoleVariable HotDepositIncludeHotbar("WitchspireQoL.HotDeposit.IncludeHotbar", false);
    const FConsoleVariable HotDepositNotify("WitchspireQoL.HotDeposit.Notify", true);
    const FConsoleVariable HotDepositDebug("WitchspireQoL.HotDeposit.LogDetail", false);

    // What the last hot-deposit press did, so the settings menu can show it.
    // On-screen debug text (Print) is compiled out of this Shipping build, and
    // the game's own notification widgets are all enum- or item-driven with no
    // free-text entry point, so the menu is the only place a mod can report.
    const FConsoleVariable HotDepositLastResult("WitchspireQoL.HotDeposit.LastResult", "");

    // Set by UQoLSettingsMenuSubsystem while the ImGui panel is up. The panel
    // draws outside the game's widget layers, so gameplay hotkeys have no other
    // way to know they should hold off - see QoLKeys::GameplayHotkeysAllowed.
    const FConsoleVariable SettingsMenuOpen("WitchspireQoL.Settings.MenuOpen", false);

    // Raised for one frame when the settings-menu key is rebound from inside the
    // window, so the press that did the rebinding doesn't also close it.
    const FConsoleVariable SettingsMenuKeyJustRebound("WitchspireQoL.Settings.MenuKeyJustRebound", false);
}

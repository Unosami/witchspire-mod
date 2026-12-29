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

    // Shows the running tally from UPickupRangeSubsystem's GetDiagnosticCounts,
    // GetDiagnosticGaveUp and GetDiagnosticAborts in the settings menu. The gap
    // between "appeared in range" and "collected" is the number to watch when
    // this feature misbehaves, and the other two lines say where it went.
    const FConsoleVariable PickupRangeDebug("WitchspireQoL.PickupRange.ShowCounters", false);

    // Equipment comparison (Script/Mods/WitchspireQoL/EquipCompare). Adds the
    // "how does this compare with what I'm wearing" rows to an equipment
    // tooltip. Off switch restores the game's own tooltip exactly - the rows are
    // only ever appended, never replacing anything.
    const FConsoleVariable EquipCompareEnabled("WitchspireQoL.EquipCompare.Enabled", true);

    // How the comparison is shown: a second tooltip box beside the real one
    // (the equipped item's whole tooltip, which is the only presentation that
    // says anything useful about armour), or a few rows appended to the hovered
    // item's own tooltip.
    const FConsoleVariable EquipCompareSideBySide("WitchspireQoL.EquipCompare.SideBySide", true);

    // What the last hover came to, branch by branch. "The second box didn't
    // appear" has a dozen causes that look identical on screen - the item isn't
    // equipment, nothing is equipped in that slot, you are hovering the thing
    // you have on, the tooltip hasn't been drawn yet, the box was placed off
    // the edge - so every path through the feature records which one it took.
    const FConsoleVariable EquipCompareLastResult("WitchspireQoL.EquipCompare.LastResult", "");
    const FConsoleVariable EquipCompareDebug("WitchspireQoL.EquipCompare.LogDetail", false);

    // Ctrl+click to take half a stack (Script/Mods/WitchspireQoL/StackSplit).
    const FConsoleVariable StackSplitEnabled("WitchspireQoL.StackSplit.Enabled", true);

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

    // The last key a game screen swallowed, and when. While a screen such as
    // the inventory owns input, key presses never reach APlayerController at
    // all, so WasInputKeyJustPressed answers no to everything - confirmed in
    // game, with a press that produced neither a deposit nor the "held off"
    // line that would have meant the mod itself declined it. The widget the
    // mod hooks for key events writes the press here instead, and QoLKeys
    // consumes it. See QoLKeys::NoteKeyPressedInUi.
    // One slot per hotkey rather than one shared slot for the last key pressed.
    // A shared slot has to be claimed by the right feature before anything else
    // touches it, which made presses go missing intermittently: a feature that
    // skips its own key check for a frame - hot deposit does, for every frame
    // it is still working through chests - left the press sitting there to be
    // cleared by the next lookup or to go stale. A press parked against its own
    // action cannot be clobbered and waits until that feature next looks.
    //
    // Milliseconds, as an int, not seconds as a float. A float console variable
    // does not give back what was put in - setting one to the world time and
    // reading it straight back returns a rounded value, sometimes rounded *up*,
    // which made a press look as though it had been filed slightly in the
    // future. That is precisely how a press filed and claimed in the same frame
    // came back "stale" six milliseconds later. An int round-trips exactly, and
    // milliseconds since the world began stay well inside its range.
    const FConsoleVariable ScreenPressSettingsMenu("WitchspireQoL.Keys.ScreenPress.SettingsMenu", int(0));
    const FConsoleVariable ScreenPressAutoRun("WitchspireQoL.Keys.ScreenPress.AutoRun", int(0));
    const FConsoleVariable ScreenPressHotDeposit("WitchspireQoL.Keys.ScreenPress.HotDeposit", int(0));

    // Set by UQoLSettingsMenuSubsystem while the ImGui panel is up. The panel
    // draws outside the game's widget layers, so gameplay hotkeys have no other
    // way to know they should hold off - see QoLKeys::GameplayHotkeysAllowed.
    const FConsoleVariable SettingsMenuOpen("WitchspireQoL.Settings.MenuOpen", false);

    // Raised for one frame when the settings-menu key is rebound from inside the
    // window, so the press that did the rebinding doesn't also close it.
    const FConsoleVariable SettingsMenuKeyJustRebound("WitchspireQoL.Settings.MenuKeyJustRebound", false);
}

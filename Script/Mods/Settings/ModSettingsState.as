/**
 * Shared, persistent-for-the-session toggle state for mod features, read by
 * both the settings menu (Script/Mods/Settings) and whatever mod owns the
 * feature. Add one console variable per feature here, plus a checkbox for it
 * in ModSettingsWindow.as - that's the whole integration surface for a new
 * mod.
 *
 * Plain mutable global variables aren't supported by this Angelscript fork
 * ("Global variable must be const"), so state lives in a console variable
 * instead - the FConsoleVariable handle itself is const, but the console
 * variable it wraps is mutable via GetBool()/SetBool(). Same pattern the
 * game's own Core/Console/ConsoleVariables.as uses.
 */
namespace ModSettings
{
    const FConsoleVariable AutoRunEnabled("WitchspireMod.AutoRun.Enabled", true);
    const FConsoleVariable BulkCraftingQuantityEnabled("WitchspireMod.Crafting.BulkQuantityEnabled", true);
    const FConsoleVariable ScaleCraftingQuantityEnabled("WitchspireMod.Crafting.ScaleQuantityEnabled", true);
    const FConsoleVariable CraftingMinButtonEnabled("WitchspireMod.Crafting.MinButtonEnabled", true);
    const FConsoleVariable CraftingUiDebugEnabled("WitchspireMod.Crafting.LogQuantityUi", false);
}

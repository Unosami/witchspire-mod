/**
 * Persistent-for-the-session state for Passive Skill Effects, read by both the
 * settings menu (Script/Mods/WitchspirePassiveSkills/Settings) and the mod
 * itself. Add one console variable per setting here, plus a control for it in
 * SkillSettingsWindow.as - that's the whole integration surface. The key that
 * opens the menu lives next door in SkillKeys.as.
 *
 * Everything here is prefixed WitchspireSkills so it cannot collide with another
 * mod's console variables, including Witchspire Quality of Life, which ships
 * separately and keeps its own WitchspireQoL.* set. Both mods can be installed
 * at once; they share no files and no names.
 *
 * Plain mutable global variables aren't supported by this Angelscript fork
 * ("Global variable must be const"), so state lives in a console variable
 * instead - the FConsoleVariable handle itself is const, but the console
 * variable it wraps is mutable via GetBool()/SetBool() and friends. Same
 * pattern the game's own Core/Console/ConsoleVariables.as uses, which also
 * means every setting below can be read or set straight from the console.
 */
namespace SkillSettings
{
    // Turning this off strips the gameplay effects off every player within half
    // a second and makes the farming, sprint and witchcraft hooks no-ops, so the
    // game plays vanilla again without a restart.
    const FConsoleVariable Enabled("WitchspireSkills.Enabled", true);
    const FConsoleVariable Tooltips("WitchspireSkills.Tooltips", true);
    const FConsoleVariable LogDetail("WitchspireSkills.LogDetail", false);

    // Read off UPlayerSkillsComponent::MaxLevel by the subsystem once a player
    // exists, so the Bonding tooltip can name the real top of the track rather
    // than an assumed 100. Readable from the console to see what this install
    // actually caps skills at.
    const FConsoleVariable MaxSkillLevel("WitchspireSkills.MaxSkillLevel", int(100));

    // Set by USkillSettingsMenuSubsystem while the ImGui panel is up, so the key
    // that opens it knows the panel it would be closing is the one in front of
    // the player. The panel draws outside the game's widget layers entirely,
    // which is why it needs saying at all.
    const FConsoleVariable SettingsMenuOpen("WitchspireSkills.Settings.MenuOpen", false);

    // Raised for one frame when the settings-menu key is rebound from inside the
    // window, so the press that did the rebinding doesn't also close it.
    const FConsoleVariable SettingsMenuKeyJustRebound("WitchspireSkills.Settings.MenuKeyJustRebound", false);
}

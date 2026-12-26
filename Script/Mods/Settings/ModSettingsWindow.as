/**
 * The actual ImGui window content for the F1 mod settings menu. Built on the
 * game's own debug-menu ImGui window base class (see Core/ImGuiDebugMenu),
 * but opened independently of the game's developer-only debug menu - see
 * ModSettingsMenuSubsystem.as for the F1 toggle.
 */
UCLASS()
class UModSettingsWindow : UImGuiDebugMenuWindow
{
    UFUNCTION(BlueprintOverride)
    void DrawContents(float DeltaTime)
    {
        ImGui::Text("Mods");
        ImGui::Separator();

        bool bAutoRunEnabled = ModSettings::AutoRunEnabled.GetBool();
        if (ImGui::Checkbox("Auto-Run (press H to start/stop)", bAutoRunEnabled))
            ModSettings::AutoRunEnabled.SetBool(bAutoRunEnabled);
    }
};

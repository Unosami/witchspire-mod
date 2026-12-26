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

        bool bBulkCraftingQuantity = ModSettings::BulkCraftingQuantityEnabled.GetBool();
        if (ImGui::Checkbox("Bulk crafting quantity (hold Shift for +/-10)", bBulkCraftingQuantity))
            ModSettings::BulkCraftingQuantityEnabled.SetBool(bBulkCraftingQuantity);

        bool bScaleCraftingQuantity = ModSettings::ScaleCraftingQuantityEnabled.GetBool();
        if (ImGui::Checkbox("Scale crafting quantity (hold Ctrl to double/halve)", bScaleCraftingQuantity))
            ModSettings::ScaleCraftingQuantityEnabled.SetBool(bScaleCraftingQuantity);

        bool bCraftingMinButton = ModSettings::CraftingMinButtonEnabled.GetBool();
        if (ImGui::Checkbox("Show a Min button beside Max (takes effect next time a station is opened)", bCraftingMinButton))
            ModSettings::CraftingMinButtonEnabled.SetBool(bCraftingMinButton);

        bool bCraftingUiDebug = ModSettings::CraftingUiDebugEnabled.GetBool();
        if (ImGui::Checkbox("Log the crafting quantity UI layout to Hercules.log (diagnostic)", bCraftingUiDebug))
            ModSettings::CraftingUiDebugEnabled.SetBool(bCraftingUiDebug);
    }
};

/**
 * The ImGui window content for this mod's settings menu (F1 by default). Built
 * on the game's own debug-menu ImGui window base class (see Core/ImGuiDebugMenu),
 * but opened independently of the game's developer-only debug menu - see
 * QoLSettingsMenuSubsystem.as for the open/close key.
 */
UCLASS()
class UQoLSettingsWindow : UImGuiDebugMenuWindow
{
    // The keys the rebind prompt will accept, built once on first draw. See
    // QoLKeys::BuildBindableKeys for why rebinding has to be a scan.
    private TArray<FKey> BindableKeys;

    // Which QoLKeys action is waiting for a key, or -1 for none.
    private int CapturingAction = -1;

    UFUNCTION(BlueprintOverride)
    void DrawContents(float DeltaTime)
    {
        if (BindableKeys.IsEmpty())
            QoLKeys::BuildBindableKeys(BindableKeys);

        UpdateKeyCapture();

        ImGui::TextDisabled("Settings last for this session only - the game gives script no way to save them.");
        ImGui::Spacing();

        DrawKeybinds();
        DrawPickupRange();
        DrawEquipCompare();
        DrawStackSplit();
        DrawHotDeposit();
        DrawAutoRun();
        DrawCrafting();
    }

    //=========================================================================
    // Keybinds
    //=========================================================================

    private void DrawKeybinds()
    {
        if (!ImGui::CollapsingHeader("Keybinds", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        ImGui::TextDisabled("Keys use their engine names, so '.' shows as 'Period'.");

        for (int Action = 0; Action < QoLKeys::ActionCount; Action++)
            DrawKeybindRow(Action);

        DrawKeybindConflicts();
        ImGui::Spacing();
    }

    private void DrawKeybindRow(int Action)
    {
        const FString Label = QoLKeys::GetLabel(Action);
        ImGui::Text(Label);
        ImGui::SameLine(260.0f);

        if (CapturingAction == Action)
        {
            ImGui::TextColored(FColor::Yellow, "press a key (Esc cancels)");
            return;
        }

        FString KeyName = QoLKeys::GetKeyName(Action);
        if (KeyName.IsEmpty())
            KeyName = "unbound";

        // ImGui identifies a control by its label, and PushID isn't bound here,
        // so the action id goes in the label's hidden "##" half.
        if (ImGui::Button(f"{KeyName}##bind{Action}"))
            CapturingAction = Action;

        ImGui::SameLine();
        if (ImGui::Button(f"Reset##reset{Action}"))
            QoLKeys::ResetKey(Action);
    }

    private void DrawKeybindConflicts()
    {
        for (int Action = 0; Action < QoLKeys::ActionCount; Action++)
        {
            for (int Other = Action + 1; Other < QoLKeys::ActionCount; Other++)
            {
                if (QoLKeys::GetKeyName(Action) != QoLKeys::GetKeyName(Other))
                    continue;

                const FString First = QoLKeys::GetLabel(Action);
                const FString Second = QoLKeys::GetLabel(Other);
                ImGui::TextColored(FColor::Red, f"'{First}' and '{Second}' share a key - both will fire.");
            }
        }
    }

    private void UpdateKeyCapture()
    {
        if (CapturingAction < 0)
            return;

        APlayerController PC = Game::GetLocalPlayerController();
        if (PC == nullptr)
        {
            CapturingAction = -1;
            return;
        }

        // Escape cancels rather than binds: it's the game's own back action, and
        // handing it to a mod hotkey would be hard to undo from in here.
        if (PC.WasInputKeyJustPressed(EKeys::Escape))
        {
            CapturingAction = -1;
            return;
        }

        const int PressedIndex = QoLKeys::ScanForPressedKey(PC, BindableKeys);
        if (PressedIndex < 0)
            return;

        const FName PressedKeyName = BindableKeys[PressedIndex].GetKeyName();
        QoLKeys::SetKeyName(CapturingAction, PressedKeyName.ToString());

        if (CapturingAction == QoLKeys::ActionSettingsMenu)
            QoLSettings::SettingsMenuKeyJustRebound.SetBool(true);

        CapturingAction = -1;
    }

    //=========================================================================
    // Features
    //=========================================================================

    private void DrawPickupRange()
    {
        if (!ImGui::CollapsingHeader("Pickup range", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bEnabled = QoLSettings::PickupRangeEnabled.GetBool();
        if (ImGui::Checkbox("Collect loose items from further away", bEnabled))
            QoLSettings::PickupRangeEnabled.SetBool(bEnabled);

        int BonusMeters = QoLSettings::PickupRangeBonusMeters.GetInt();
        if (ImGui::SliderInt("Extra range (metres)", BonusMeters, 0, PickupRange::MaxBonusMeters))
            QoLSettings::PickupRangeBonusMeters.SetInt(BonusMeters);

        bool bCollectOnSpawn = QoLSettings::PickupRangeCollectOnSpawn.GetBool();
        if (ImGui::Checkbox("Collect items that appear already in range", bCollectOnSpawn))
            QoLSettings::PickupRangeCollectOnSpawn.SetBool(bCollectOnSpawn);

        ImGui::TextDisabled("    Without this, an item that lands inside the range is only collected");
        ImGui::TextDisabled("    after you leave the range and walk back in. Items you drop from your");
        ImGui::TextDisabled("    inventory are left where they fall either way.");

        // Vanilla's own reach is about 2.5m; the slider is on top of that.
        const float TotalMeters = 2.5f + float(BonusMeters);
        ImGui::TextDisabled(f"Items are picked up from about {TotalMeters:.1f}m away. 0 is vanilla.");
        ImGui::TextDisabled("These settings are yours alone: in co-op everyone uses their own.");
        if (!System::IsServer())
            ImGui::TextDisabled("You are a guest here - the host needs version 2.4 or later for the extra range.");

        bool bShowCounters = QoLSettings::PickupRangeDebug.GetBool();
        if (ImGui::Checkbox("Show pickup counters (diagnostic)", bShowCounters))
            QoLSettings::PickupRangeDebug.SetBool(bShowCounters);

        if (bShowCounters)
        {
            UPickupRangeSubsystem Subsystem = UPickupRangeSubsystem::Get();
            if (Subsystem == nullptr)
            {
                ImGui::TextDisabled("    No world yet.");
            }
            else
            {
                ImGui::TextDisabled(f"    {Subsystem.GetDiagnosticCounts()}");
                ImGui::TextDisabled(f"    {Subsystem.GetDiagnosticAborts()}");
            }
        }

        ImGui::Spacing();
    }

    private void DrawEquipCompare()
    {
        if (!ImGui::CollapsingHeader("Equipment comparison", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bEnabled = QoLSettings::EquipCompareEnabled.GetBool();
        if (ImGui::Checkbox("Compare hovered equipment with what you have on", bEnabled))
            QoLSettings::EquipCompareEnabled.SetBool(bEnabled);

        ImGui::TextDisabled("    Works anywhere an item tooltip appears - bag, chest or hotbar.");
        ImGui::TextDisabled("    Spell gems and sigils are compared with the spells in your weapons.");

        bool bSideBySide = QoLSettings::EquipCompareSideBySide.GetBool();
        if (ImGui::Checkbox("Show it as a second box beside the tooltip", bSideBySide))
            QoLSettings::EquipCompareSideBySide.SetBool(bSideBySide);

        if (bSideBySide)
        {
            ImGui::TextDisabled("    The equipped item's whole tooltip, next to the hovered one. The only");
            ImGui::TextDisabled("    view that says anything useful about robes and hats, whose rarity");
            ImGui::TextDisabled("    effects are the only thing that differs between two of the same kind.");
        }
        else
        {
            ImGui::TextDisabled("    Damage, item level and rarity differences appended to the hovered");
            ImGui::TextDisabled("    item's own tooltip, plus what the equipped one is giving you.");
            ImGui::TextDisabled("    Shorter, but it has little to say about armour.");
        }

        bool bEquipCompareDebug = QoLSettings::EquipCompareDebug.GetBool();
        if (ImGui::Checkbox("Log each hover to Hercules.log (diagnostic)##equipcompare", bEquipCompareDebug))
            QoLSettings::EquipCompareDebug.SetBool(bEquipCompareDebug);

        // Live rather than only on the last hover, because the interesting
        // states - waiting for the tooltip, placed off the edge - only exist
        // while something is actually hovered.
        UEquipCompareSubsystem EquipCompareSubsystem = UEquipCompareSubsystem::Get();
        if (EquipCompareSubsystem != nullptr)
            ImGui::TextDisabled(f"Last hover: {EquipCompareSubsystem.GetDiagnostic()}");

        ImGui::Spacing();
    }

    private void DrawStackSplit()
    {
        if (!ImGui::CollapsingHeader("Split stacks", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bEnabled = QoLSettings::StackSplitEnabled.GetBool();
        if (ImGui::Checkbox("Ctrl+click an item to pick up half the stack", bEnabled))
            QoLSettings::StackSplitEnabled.SetBool(bEnabled);

        ImGui::TextDisabled("    The same half the right-click menu's Split gives you, two clicks");
        ImGui::TextDisabled("    sooner. Works in your bag, chests and workstation panels. Shift and");
        ImGui::TextDisabled("    Ctrl+Shift keep their own meanings.");
        ImGui::Spacing();
    }

    private void DrawHotDeposit()
    {
        if (!ImGui::CollapsingHeader("Hot deposit", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bEnabled = QoLSettings::HotDepositEnabled.GetBool();
        if (ImGui::Checkbox("Store Similar into every chest in range at once", bEnabled))
            QoLSettings::HotDepositEnabled.SetBool(bEnabled);

        int RangeMeters = QoLSettings::HotDepositRangeMeters.GetInt();
        if (ImGui::SliderInt("Range (metres)", RangeMeters, 2, HotDeposit::MaxRangeMeters))
            QoLSettings::HotDepositRangeMeters.SetInt(RangeMeters);

        ImGui::TextDisabled("    Far enough to cover a whole base is the point; only chests you");
        ImGui::TextDisabled("    built are ever touched. Past the slider's end, set");
        ImGui::TextDisabled("    WitchspireQoL.HotDeposit.RangeMeters at the console.");

        bool bIncludeHotbar = QoLSettings::HotDepositIncludeHotbar.GetBool();
        if (ImGui::Checkbox("Store from the hotbar too", bIncludeHotbar))
            QoLSettings::HotDepositIncludeHotbar.SetBool(bIncludeHotbar);

        bool bNotify = QoLSettings::HotDepositNotify.GetBool();
        if (ImGui::Checkbox("Show an on-screen message after a deposit", bNotify))
            QoLSettings::HotDepositNotify.SetBool(bNotify);

        bool bHotDepositDebug = QoLSettings::HotDepositDebug.GetBool();
        if (ImGui::Checkbox("Log what each press moved to Hercules.log (diagnostic)", bHotDepositDebug))
            QoLSettings::HotDepositDebug.SetBool(bHotDepositDebug);

        const FString LastResult = QoLSettings::HotDepositLastResult.GetString();
        if (!LastResult.IsEmpty())
            ImGui::TextDisabled(f"Last press: {LastResult}");

        if (bHotDepositDebug)
        {
            UHotDepositSubsystem HotDepositSubsystem = UHotDepositSubsystem::Get();
            if (HotDepositSubsystem != nullptr)
                ImGui::TextDisabled(f"    {HotDepositSubsystem.GetDiagnosticKeys()}");

            // Live, and the thing to read with your bag open: the hotkeys only
            // hold off for a layered screen, so if nothing is listed here and
            // the key count above is still zero, the press is not reaching
            // script in the first place.
            const FString Blocking = QoLKeys::IsBlockingLayerOpen() ? "yes" : "no";
            const FString Bag = QoLKeys::IsGameMenuOpen() ? "yes" : "no";
            ImGui::TextDisabled(f"    a layered screen is open: {Blocking}, any screen at all: {Bag}");
        }

        ImGui::Spacing();
    }

    private void DrawAutoRun()
    {
        if (!ImGui::CollapsingHeader("Auto-run", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bAutoRunEnabled = QoLSettings::AutoRunEnabled.GetBool();
        if (ImGui::Checkbox("Auto-move forward until cancelled", bAutoRunEnabled))
            QoLSettings::AutoRunEnabled.SetBool(bAutoRunEnabled);

        ImGui::TextDisabled("Cancels on A, S or D. Hold Shift while running to sprint.");
        ImGui::Spacing();
    }

    private void DrawCrafting()
    {
        if (!ImGui::CollapsingHeader("Crafting quantity", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bBulkCraftingQuantity = QoLSettings::BulkCraftingQuantityEnabled.GetBool();
        if (ImGui::Checkbox("Hold Shift for +/-10", bBulkCraftingQuantity))
            QoLSettings::BulkCraftingQuantityEnabled.SetBool(bBulkCraftingQuantity);

        bool bScaleCraftingQuantity = QoLSettings::ScaleCraftingQuantityEnabled.GetBool();
        if (ImGui::Checkbox("Hold Ctrl to double / halve", bScaleCraftingQuantity))
            QoLSettings::ScaleCraftingQuantityEnabled.SetBool(bScaleCraftingQuantity);

        bool bCraftingMinButton = QoLSettings::CraftingMinButtonEnabled.GetBool();
        if (ImGui::Checkbox("Show a Min button beside Max (next station opened)", bCraftingMinButton))
            QoLSettings::CraftingMinButtonEnabled.SetBool(bCraftingMinButton);

        bool bCraftingUiDebug = QoLSettings::CraftingUiDebugEnabled.GetBool();
        if (ImGui::Checkbox("Log the quantity UI layout to Hercules.log (diagnostic)", bCraftingUiDebug))
            QoLSettings::CraftingUiDebugEnabled.SetBool(bCraftingUiDebug);
    }
};

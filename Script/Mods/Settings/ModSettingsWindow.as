/**
 * The ImGui window content for the mod settings menu (F1 by default). Built on
 * the game's own debug-menu ImGui window base class (see Core/ImGuiDebugMenu),
 * but opened independently of the game's developer-only debug menu - see
 * ModSettingsMenuSubsystem.as for the open/close key.
 */
UCLASS()
class UModSettingsWindow : UImGuiDebugMenuWindow
{
    // The keys the rebind prompt will accept, built once on first draw. See
    // ModKeys::BuildBindableKeys for why rebinding has to be a scan.
    private TArray<FKey> BindableKeys;

    // Which ModKeys action is waiting for a key, or -1 for none.
    private int CapturingAction = -1;

    UFUNCTION(BlueprintOverride)
    void DrawContents(float DeltaTime)
    {
        if (BindableKeys.IsEmpty())
            ModKeys::BuildBindableKeys(BindableKeys);

        UpdateKeyCapture();

        ImGui::TextDisabled("Settings last for this session only - the game gives script no way to save them.");
        ImGui::Spacing();

        DrawKeybinds();
        DrawPassiveSkills();
        DrawPickupRange();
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

        for (int Action = 0; Action < ModKeys::ActionCount; Action++)
            DrawKeybindRow(Action);

        DrawKeybindConflicts();
        ImGui::Spacing();
    }

    private void DrawKeybindRow(int Action)
    {
        const FString Label = ModKeys::GetLabel(Action);
        ImGui::Text(Label);
        ImGui::SameLine(260.0f);

        if (CapturingAction == Action)
        {
            ImGui::TextColored(FColor::Yellow, "press a key (Esc cancels)");
            return;
        }

        FString KeyName = ModKeys::GetKeyName(Action);
        if (KeyName.IsEmpty())
            KeyName = "unbound";

        // ImGui identifies a control by its label, and PushID isn't bound here,
        // so the action id goes in the label's hidden "##" half.
        if (ImGui::Button(f"{KeyName}##bind{Action}"))
            CapturingAction = Action;

        ImGui::SameLine();
        if (ImGui::Button(f"Reset##reset{Action}"))
            ModKeys::ResetKey(Action);
    }

    private void DrawKeybindConflicts()
    {
        for (int Action = 0; Action < ModKeys::ActionCount; Action++)
        {
            for (int Other = Action + 1; Other < ModKeys::ActionCount; Other++)
            {
                if (ModKeys::GetKeyName(Action) != ModKeys::GetKeyName(Other))
                    continue;

                const FString First = ModKeys::GetLabel(Action);
                const FString Second = ModKeys::GetLabel(Other);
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

        const int PressedIndex = ModKeys::ScanForPressedKey(PC, BindableKeys);
        if (PressedIndex < 0)
            return;

        const FName PressedKeyName = BindableKeys[PressedIndex].GetKeyName();
        ModKeys::SetKeyName(CapturingAction, PressedKeyName.ToString());

        if (CapturingAction == ModKeys::ActionSettingsMenu)
            ModSettings::SettingsMenuKeyJustRebound.SetBool(true);

        CapturingAction = -1;
    }

    //=========================================================================
    // Features
    //=========================================================================

    private void DrawPassiveSkills()
    {
        if (!ImGui::CollapsingHeader("Passive skill effects", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bEnabled = ModSettings::PassiveSkillsEnabled.GetBool();
        if (ImGui::Checkbox("Give every player skill a passive effect", bEnabled))
            ModSettings::PassiveSkillsEnabled.SetBool(bEnabled);

        bool bTooltips = ModSettings::PassiveSkillsTooltips.GetBool();
        if (ImGui::Checkbox("Explain each skill on hover in the character menus", bTooltips))
            ModSettings::PassiveSkillsTooltips.SetBool(bTooltips);

        bool bDebug = ModSettings::PassiveSkillsDebug.GetBool();
        if (ImGui::Checkbox("Log skill effects to Hercules.log (diagnostic)", bDebug))
            ModSettings::PassiveSkillsDebug.SetBool(bDebug);

        // One-shot diagnostic rather than a setting: the values it prints come
        // from item definitions, not from anything the player can see in game -
        // an incense's own tooltip prints its multiplier as if it were a
        // percentage, so the tiers can't be compared without this.
        if (ImGui::Button("Log bonding incense values to Hercules.log"))
            PassiveSkills::LogBondingItems();

        DrawPassiveSkillSummary();
        ImGui::Spacing();
    }

    // What the local player is getting right now, straight from their skill
    // levels - the same text the in-game tooltips show, so this doubles as a way
    // to check the mod is actually reading the levels it thinks it is.
    private void DrawPassiveSkillSummary()
    {
        APlayerCharacter Player = Game::GetLocalPlayer();
        if (Player == nullptr || Player.PlayerSkillsComp == nullptr)
        {
            ImGui::TextDisabled("No player in this world yet.");
            return;
        }

        if (!ImGui::CollapsingHeader("Current bonuses"))
            return;

        const UPlayerSkillsDataAsset Settings = Player.PlayerSkillsComp.SkillTemplates;
        if (Settings == nullptr)
            return;

        for (const FPlayerSkillTemplate& Template : Settings.SkillTemplates)
        {
            const int Level = PassiveSkills::GetSkillLevel(Player, Template.PlayerSkillTag.GetTagName());
            const FString Name = Template.Name.ToString();
            ImGui::Text(f"{Name} (level {Level})");

            // ImGui::Text is printf-style, so a literal per-cent sign in the
            // description has to be doubled before it gets there.
            FString Description = PassiveSkills::GetSkillEffectDescription(Template.PlayerSkillTag.GetTagName(), Level, Player.AbilityComp);
            Description = Description.Replace("%", "%%");
            Description = Description.Replace("\n", " ");
            ImGui::TextDisabled(f"    {Description}");
        }
    }

    private void DrawPickupRange()
    {
        if (!ImGui::CollapsingHeader("Pickup range", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bEnabled = ModSettings::PickupRangeEnabled.GetBool();
        if (ImGui::Checkbox("Collect loose items from further away", bEnabled))
            ModSettings::PickupRangeEnabled.SetBool(bEnabled);

        int BonusMeters = ModSettings::PickupRangeBonusMeters.GetInt();
        if (ImGui::SliderInt("Extra range (metres)", BonusMeters, 0, PickupRange::MaxBonusMeters))
            ModSettings::PickupRangeBonusMeters.SetInt(BonusMeters);

        // What the number means in the world, since the slider is a bonus
        // rather than a total - see Script/Mods/PickupRange for where 2.5 comes
        // from. Items on the ground resize the moment the slider moves.
        const float TotalMeters = 2.5f + float(BonusMeters);
        ImGui::TextDisabled(f"Items are picked up from about {TotalMeters:.1f}m away. 0 is vanilla.");

        ImGui::Spacing();
    }

    private void DrawHotDeposit()
    {
        if (!ImGui::CollapsingHeader("Hot deposit", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bEnabled = ModSettings::HotDepositEnabled.GetBool();
        if (ImGui::Checkbox("Store Similar into every chest in range at once", bEnabled))
            ModSettings::HotDepositEnabled.SetBool(bEnabled);

        int RangeMeters = ModSettings::HotDepositRangeMeters.GetInt();
        if (ImGui::SliderInt("Range (metres)", RangeMeters, 2, 60))
            ModSettings::HotDepositRangeMeters.SetInt(RangeMeters);

        bool bIncludeHotbar = ModSettings::HotDepositIncludeHotbar.GetBool();
        if (ImGui::Checkbox("Store from the hotbar too", bIncludeHotbar))
            ModSettings::HotDepositIncludeHotbar.SetBool(bIncludeHotbar);

        bool bNotify = ModSettings::HotDepositNotify.GetBool();
        if (ImGui::Checkbox("Show an on-screen message after a deposit", bNotify))
            ModSettings::HotDepositNotify.SetBool(bNotify);

        bool bHotDepositDebug = ModSettings::HotDepositDebug.GetBool();
        if (ImGui::Checkbox("Log what each press moved to Hercules.log (diagnostic)", bHotDepositDebug))
            ModSettings::HotDepositDebug.SetBool(bHotDepositDebug);

        const FString LastResult = ModSettings::HotDepositLastResult.GetString();
        if (!LastResult.IsEmpty())
            ImGui::TextDisabled(f"Last press: {LastResult}");

        ImGui::Spacing();
    }

    private void DrawAutoRun()
    {
        if (!ImGui::CollapsingHeader("Auto-run", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bAutoRunEnabled = ModSettings::AutoRunEnabled.GetBool();
        if (ImGui::Checkbox("Auto-move forward until cancelled", bAutoRunEnabled))
            ModSettings::AutoRunEnabled.SetBool(bAutoRunEnabled);

        ImGui::TextDisabled("Cancels on A, S or D. Hold Shift while running to sprint.");
        ImGui::Spacing();
    }

    private void DrawCrafting()
    {
        if (!ImGui::CollapsingHeader("Crafting quantity", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bBulkCraftingQuantity = ModSettings::BulkCraftingQuantityEnabled.GetBool();
        if (ImGui::Checkbox("Hold Shift for +/-10", bBulkCraftingQuantity))
            ModSettings::BulkCraftingQuantityEnabled.SetBool(bBulkCraftingQuantity);

        bool bScaleCraftingQuantity = ModSettings::ScaleCraftingQuantityEnabled.GetBool();
        if (ImGui::Checkbox("Hold Ctrl to double / halve", bScaleCraftingQuantity))
            ModSettings::ScaleCraftingQuantityEnabled.SetBool(bScaleCraftingQuantity);

        bool bCraftingMinButton = ModSettings::CraftingMinButtonEnabled.GetBool();
        if (ImGui::Checkbox("Show a Min button beside Max (next station opened)", bCraftingMinButton))
            ModSettings::CraftingMinButtonEnabled.SetBool(bCraftingMinButton);

        bool bCraftingUiDebug = ModSettings::CraftingUiDebugEnabled.GetBool();
        if (ImGui::Checkbox("Log the quantity UI layout to Hercules.log (diagnostic)", bCraftingUiDebug))
            ModSettings::CraftingUiDebugEnabled.SetBool(bCraftingUiDebug);
    }
};

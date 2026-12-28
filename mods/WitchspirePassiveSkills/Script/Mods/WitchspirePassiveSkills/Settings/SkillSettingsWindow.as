/**
 * The ImGui window content for this mod's settings menu (F2 by default). Built
 * on the game's own debug-menu ImGui window base class (see Core/ImGuiDebugMenu),
 * but opened independently of the game's developer-only debug menu - see
 * SkillSettingsMenuSubsystem.as for the open/close key.
 */
UCLASS()
class USkillSettingsWindow : UImGuiDebugMenuWindow
{
    // The keys the rebind prompt will accept, built once on first draw. See
    // SkillKeys::BuildBindableKeys for why rebinding has to be a scan.
    private TArray<FKey> BindableKeys;

    // Whether the menu key is waiting to be rebound.
    private bool bCapturingKey = false;

    UFUNCTION(BlueprintOverride)
    void DrawContents(float DeltaTime)
    {
        if (BindableKeys.IsEmpty())
            SkillKeys::BuildBindableKeys(BindableKeys);

        UpdateKeyCapture();

        ImGui::TextDisabled("Settings last for this session only - the game gives script no way to save them.");
        ImGui::Spacing();

        DrawKeybind();
        DrawPassiveSkills();
    }

    //=========================================================================
    // Keybind
    //=========================================================================

    private void DrawKeybind()
    {
        if (!ImGui::CollapsingHeader("Keybind", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        ImGui::TextDisabled("Keys use their engine names, so '.' shows as 'Period'.");

        ImGui::Text("Open this settings menu");
        ImGui::SameLine(260.0f);

        if (bCapturingKey)
        {
            ImGui::TextColored(FColor::Yellow, "press a key (Esc cancels)");
            ImGui::Spacing();
            return;
        }

        FString KeyName = SkillKeys::GetKeyName();
        if (KeyName.IsEmpty())
            KeyName = "unbound";

        // ImGui identifies a control by its label, and PushID isn't bound here,
        // so anything that needs to be unique goes in the label's hidden "##"
        // half.
        if (ImGui::Button(f"{KeyName}##bindmenu"))
            bCapturingKey = true;

        ImGui::SameLine();
        if (ImGui::Button("Reset##resetmenu"))
            SkillKeys::ResetKey();

        ImGui::Spacing();
    }

    private void UpdateKeyCapture()
    {
        if (!bCapturingKey)
            return;

        APlayerController PC = Game::GetLocalPlayerController();
        if (PC == nullptr)
        {
            bCapturingKey = false;
            return;
        }

        // Escape cancels rather than binds: it's the game's own back action, and
        // handing it to a mod hotkey would be hard to undo from in here.
        if (PC.WasInputKeyJustPressed(EKeys::Escape))
        {
            bCapturingKey = false;
            return;
        }

        const int PressedIndex = SkillKeys::ScanForPressedKey(PC, BindableKeys);
        if (PressedIndex < 0)
            return;

        const FName PressedKeyName = BindableKeys[PressedIndex].GetKeyName();
        SkillKeys::SetKeyName(PressedKeyName.ToString());

        // The press that bound the key would otherwise be read by the menu
        // subsystem on the same frame as "close the window".
        SkillSettings::SettingsMenuKeyJustRebound.SetBool(true);

        bCapturingKey = false;
    }

    //=========================================================================
    // Features
    //=========================================================================

    private void DrawPassiveSkills()
    {
        if (!ImGui::CollapsingHeader("Passive skill effects", EImGuiTreeNodeFlags::DefaultOpen))
            return;

        bool bEnabled = SkillSettings::Enabled.GetBool();
        if (ImGui::Checkbox("Give every player skill a passive effect", bEnabled))
            SkillSettings::Enabled.SetBool(bEnabled);

        bool bTooltips = SkillSettings::Tooltips.GetBool();
        if (ImGui::Checkbox("Explain each skill on hover in the character menus", bTooltips))
            SkillSettings::Tooltips.SetBool(bTooltips);

        bool bDebug = SkillSettings::LogDetail.GetBool();
        if (ImGui::Checkbox("Log skill effects to Hercules.log (diagnostic)", bDebug))
            SkillSettings::LogDetail.SetBool(bDebug);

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
            // Not called Name: that shadows UObject's own GetName accessor,
            // which the compiler warns about.
            const FString SkillName = Template.Name.ToString();
            ImGui::Text(f"{SkillName} (level {Level})");

            // ImGui::Text is printf-style, so a literal per-cent sign in the
            // description has to be doubled before it gets there.
            FString Description = PassiveSkills::GetSkillEffectDescription(Template.PlayerSkillTag.GetTagName(), Level, Player.AbilityComp);
            Description = Description.Replace("%", "%%");
            Description = Description.Replace("\n", " ");
            ImGui::TextDisabled(f"    {Description}");
        }
    }
};

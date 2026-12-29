/**
 * Opens and closes the mod settings window (F1 by default; rebindable from
 * inside the window itself). Deliberately independent of the game's own ImGui
 * debug menu (Core/ImGuiDebugMenu), which is gated behind
 * CVar::Cheats::DeveloperMode and nested in a developer-facing menu tree - this
 * is meant to be a normal, always-available player-facing panel.
 */
class UQoLSettingsMenuSubsystem : UScriptWorldSubsystem
{
    private UImGuiDebugMenuWindow Window = nullptr;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        APlayerController PC = Gameplay::GetPlayerController(0);
        if (PC == nullptr || !PC.IsLocalController())
            return;

        // Rebinding this key inside the window presses the new key by
        // definition, and this Tick would read that same press as "close the
        // window I just rebound". The window raises a one-shot flag for it;
        // clearing it unconditionally keeps the swallow to a single frame
        // whichever order the tick and the ImGui draw happen to run in.
        const bool bSkipThisPress = QoLSettings::SettingsMenuKeyJustRebound.GetBool();
        if (bSkipThisPress)
            QoLSettings::SettingsMenuKeyJustRebound.SetBool(false);

        // Not gated on QoLKeys::GameplayHotkeysAllowed: this key has to keep
        // working while the panel it opened is up, which is exactly when that
        // check says no.
        if (!bSkipThisPress && QoLKeys::WasPressed(PC, QoLKeys::ActionSettingsMenu))
            ToggleMenu(PC.LocalPlayer);
    }

    private void ToggleMenu(ULocalPlayer LocalPlayer)
    {
        if (LocalPlayer == nullptr)
            return;

        if (Window == nullptr)
        {
            // Show() is the master "ImGui is actually rendering for this
            // player" switch - SetInputEnabled alone only grabs mouse/
            // keyboard capture, it doesn't make anything draw (see
            // Core/Debug/WeatherDebugMenu.as for the same Show-then-open
            // sequence against the game's own debug windows).
            UImGuiDebugMenuSubsystem::Show(LocalPlayer);

            Window = UImGuiDebugMenuWindow::Create(LocalPlayer, UQoLSettingsWindow, n"WitchspireQoL", nullptr, true);
            if (Window == nullptr)
            {
                UImGuiDebugMenuSubsystem::Hide(LocalPlayer);
                return;
            }

            Window.OnClosed.AddUFunction(this, n"OnWindowClosed");
            ImGuiModule::SetInputEnabled(true);
            QoLSettings::SettingsMenuOpen.SetBool(true);
        }
        else
        {
            CloseMenu(LocalPlayer);
            UImGuiDebugMenuSubsystem::Hide(LocalPlayer);
            ImGuiModule::SetInputEnabled(false);
            QoLSettings::SettingsMenuOpen.SetBool(false);
        }
    }

    private void CloseMenu(ULocalPlayer LocalPlayer)
    {
        if (Window == nullptr)
            return;

        Window.OnClosed.UnbindObject(this);
        UImGuiDebugMenuSubsystem::RemoveWidget(LocalPlayer, Window.Name);
        Window = nullptr;
    }

    // Fires if the player closes the window via its own titlebar X instead
    // of pressing the key again - keep our state and ImGui input routing in
    // sync.
    UFUNCTION()
    private void OnWindowClosed()
    {
        Window = nullptr;

        // Null-checked, unlike the open path, because this one is not driven by
        // a keypress: the window is also closed when the world it belongs to is
        // torn down, by which point there may be no local controller left. An
        // Angelscript null dereference is not catchable, so it would take the
        // rest of this function - including the input hand-back below - with it,
        // leaving ImGui holding the mouse with no window on screen.
        APlayerController PC = Game::GetLocalPlayerController();
        if (PC != nullptr && PC.LocalPlayer != nullptr)
            UImGuiDebugMenuSubsystem::Hide(PC.LocalPlayer);

        ImGuiModule::SetInputEnabled(false);
        QoLSettings::SettingsMenuOpen.SetBool(false);
    }
};

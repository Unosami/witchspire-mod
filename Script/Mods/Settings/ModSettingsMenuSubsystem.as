/**
 * Press F1 to open/close the mod settings window. Deliberately independent
 * of the game's own ImGui debug menu (Core/ImGuiDebugMenu), which is gated
 * behind CVar::Cheats::DeveloperMode and nested in a developer-facing menu
 * tree - this is meant to be a normal, always-available player-facing panel.
 */
class UModSettingsMenuSubsystem : UScriptWorldSubsystem
{
    private UImGuiDebugMenuWindow Window = nullptr;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        APlayerController PC = Gameplay::GetPlayerController(0);
        if (PC == nullptr || !PC.IsLocalController())
            return;

        if (PC.WasInputKeyJustPressed(EKeys::F1))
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

            Window = UImGuiDebugMenuWindow::Create(LocalPlayer, UModSettingsWindow, n"ModSettings", nullptr, true);
            if (Window == nullptr)
            {
                UImGuiDebugMenuSubsystem::Hide(LocalPlayer);
                return;
            }

            Window.OnClosed.AddUFunction(this, n"OnWindowClosed");
            ImGuiModule::SetInputEnabled(true);
        }
        else
        {
            CloseMenu(LocalPlayer);
            UImGuiDebugMenuSubsystem::Hide(LocalPlayer);
            ImGuiModule::SetInputEnabled(false);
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
    // of pressing F1 again - keep our state and ImGui input routing in sync.
    UFUNCTION()
    private void OnWindowClosed()
    {
        Window = nullptr;
        UImGuiDebugMenuSubsystem::Hide(Game::GetLocalPlayerController().LocalPlayer);
        ImGuiModule::SetInputEnabled(false);
    }
};

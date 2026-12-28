/**
 * Rebindable hotkeys shared by this mod's features, plus the rule for when a
 * hotkey pressed out in the world should act at all.
 *
 * A binding is stored as the key's FName - "H", "Period", "F1" - which is both
 * what EKeys:: calls the key and what FKey(FName) resolves, so a binding reads
 * and sets just as well from the console as from the settings menu:
 *     WitchspireQoL.Keys.HotDeposit Period
 *
 * None of it survives a restart, and nothing here can change that: this build
 * binds no file or config write to Angelscript (checked against Binds.Cache and
 * the bound FConsoleVariable API, which is Get/Set only), so a console variable
 * is as persistent as a mod setting gets - one session. Re-bind after launching,
 * or set the variables from the console.
 */
namespace QoLKeys
{
    const FConsoleVariable SettingsMenu("WitchspireQoL.Keys.SettingsMenu", "F1");
    const FConsoleVariable AutoRun("WitchspireQoL.Keys.AutoRun", "H");
    const FConsoleVariable HotDeposit("WitchspireQoL.Keys.HotDeposit", "Period");

    // The settings menu draws a row per binding, so the bindings have to be
    // enumerable; Angelscript has no mutable globals and no script enum would
    // buy anything here, so plain const ints stand in for one. A new binding
    // means a new id, a branch in each lookup below, and a bigger ActionCount.
    const int ActionSettingsMenu = 0;
    const int ActionAutoRun = 1;
    const int ActionHotDeposit = 2;
    const int ActionCount = 3;

    // if/else rather than switch throughout: Angelscript case labels want a
    // literal or an enum value, and the game's own switches only ever use enum
    // values - a const-int label is untested ground not worth standing on.
    FString GetLabel(int Action)
    {
        if (Action == ActionSettingsMenu)
            return "Open this settings menu";
        if (Action == ActionAutoRun)
            return "Auto-run on / off";
        if (Action == ActionHotDeposit)
            return "Hot deposit to nearby chests";
        return "";
    }

    FString GetDefaultKeyName(int Action)
    {
        if (Action == ActionSettingsMenu)
            return "F1";
        if (Action == ActionAutoRun)
            return "H";
        if (Action == ActionHotDeposit)
            return "Period";
        return "";
    }

    FString GetKeyName(int Action)
    {
        if (Action == ActionSettingsMenu)
            return SettingsMenu.GetString();
        if (Action == ActionAutoRun)
            return AutoRun.GetString();
        if (Action == ActionHotDeposit)
            return HotDeposit.GetString();
        return "";
    }

    void SetKeyName(int Action, const FString& KeyName)
    {
        if (Action == ActionSettingsMenu)
            SettingsMenu.SetString(KeyName);
        else if (Action == ActionAutoRun)
            AutoRun.SetString(KeyName);
        else if (Action == ActionHotDeposit)
            HotDeposit.SetString(KeyName);
    }

    void ResetKey(int Action)
    {
        SetKeyName(Action, GetDefaultKeyName(Action));
    }

    // An unknown name produces an FKey no input ever matches, so a typo in the
    // console disables the binding instead of breaking anything.
    FKey GetKey(int Action)
    {
        // Built in two steps rather than FKey(FName(...)): the game's own
        // FString-to-FName conversions are all written out this way.
        const FName KeyName = FName(GetKeyName(Action));
        return FKey(KeyName);
    }

    bool WasPressed(APlayerController PC, int Action)
    {
        return PC != nullptr && PC.WasInputKeyJustPressed(GetKey(Action));
    }

    /**
     * True while a hotkey pressed in the world should act.
     *
     * APlayerController keeps reporting key presses while the UI owns input, so
     * without this the chest rename box would read "." as a deposit and the
     * pause menu would read "H" as auto-run. Only the stacked menu layers are
     * checked: the player inventory and chest panels are part of the HUD widget
     * itself rather than pushed onto a stack, so hotkeys still work with a chest
     * open - which is where you want them.
     *
     * The mod's own ImGui window gets its own flag because it is drawn outside
     * the game's widget layers entirely.
     */
    bool GameplayHotkeysAllowed()
    {
        if (QoLSettings::SettingsMenuOpen.GetBool())
            return false;

        return !IsGameMenuOpen();
    }

    /**
     * True while one of the game's stacked menu layers is up - the pause menu,
     * the character and inventory screens, a modal over either.
     *
     * Split out of GameplayHotkeysAllowed because the pickup-range feature wants
     * the same question answered on its own account: an item that appears while
     * a menu is open is one the player put there, and should be left alone. See
     * PickupRange::CollectIfAlreadyInRange.
     *
     * Reads the local HUD, so on a listen server this answers for the host.
     */
    bool IsGameMenuOpen()
    {
        AHercHUD HUD = Game::GetHUD();
        if (HUD == nullptr || HUD.GameLayout == nullptr)
            return false;

        return HUD.GetActiveWidgetInLayer(EUILayer::GameMenu) != nullptr
            || HUD.GetActiveWidgetInLayer(EUILayer::GameModal) != nullptr
            || HUD.GetActiveWidgetInLayer(EUILayer::Menu) != nullptr
            || HUD.GetActiveWidgetInLayer(EUILayer::MenuModal) != nullptr;
    }

    /**
     * The keys the settings menu's rebind prompt will accept.
     *
     * A prompt has to be a scan rather than a lookup: APlayerController only
     * answers "was this exact key pressed", and script gets no "what was just
     * pressed" query (the game's own rebinding UI reads FKeyEvent::GetKey from a
     * Slate key event, which an ImGui window has no equivalent of). So the list
     * is deliberately curated - every entry below is a real EKeys:: constant.
     *
     * Left out on purpose: Escape, which cancels the prompt; the three main
     * mouse buttons, since the click that starts the prompt would bind itself;
     * and gamepad keys, which these mods don't handle.
     */
    void BuildBindableKeys(TArray<FKey>& OutKeys)
    {
        OutKeys.Empty();

        OutKeys.Add(EKeys::A); OutKeys.Add(EKeys::B); OutKeys.Add(EKeys::C);
        OutKeys.Add(EKeys::D); OutKeys.Add(EKeys::E); OutKeys.Add(EKeys::F);
        OutKeys.Add(EKeys::G); OutKeys.Add(EKeys::H); OutKeys.Add(EKeys::I);
        OutKeys.Add(EKeys::J); OutKeys.Add(EKeys::K); OutKeys.Add(EKeys::L);
        OutKeys.Add(EKeys::M); OutKeys.Add(EKeys::N); OutKeys.Add(EKeys::O);
        OutKeys.Add(EKeys::P); OutKeys.Add(EKeys::Q); OutKeys.Add(EKeys::R);
        OutKeys.Add(EKeys::S); OutKeys.Add(EKeys::T); OutKeys.Add(EKeys::U);
        OutKeys.Add(EKeys::V); OutKeys.Add(EKeys::W); OutKeys.Add(EKeys::X);
        OutKeys.Add(EKeys::Y); OutKeys.Add(EKeys::Z);

        OutKeys.Add(EKeys::Zero); OutKeys.Add(EKeys::One); OutKeys.Add(EKeys::Two);
        OutKeys.Add(EKeys::Three); OutKeys.Add(EKeys::Four); OutKeys.Add(EKeys::Five);
        OutKeys.Add(EKeys::Six); OutKeys.Add(EKeys::Seven); OutKeys.Add(EKeys::Eight);
        OutKeys.Add(EKeys::Nine);

        OutKeys.Add(EKeys::F1); OutKeys.Add(EKeys::F2); OutKeys.Add(EKeys::F3);
        OutKeys.Add(EKeys::F4); OutKeys.Add(EKeys::F5); OutKeys.Add(EKeys::F6);
        OutKeys.Add(EKeys::F7); OutKeys.Add(EKeys::F8); OutKeys.Add(EKeys::F9);
        OutKeys.Add(EKeys::F10); OutKeys.Add(EKeys::F11); OutKeys.Add(EKeys::F12);

        OutKeys.Add(EKeys::NumPadZero); OutKeys.Add(EKeys::NumPadOne);
        OutKeys.Add(EKeys::NumPadTwo); OutKeys.Add(EKeys::NumPadThree);
        OutKeys.Add(EKeys::NumPadFour); OutKeys.Add(EKeys::NumPadFive);
        OutKeys.Add(EKeys::NumPadSix); OutKeys.Add(EKeys::NumPadSeven);
        OutKeys.Add(EKeys::NumPadEight); OutKeys.Add(EKeys::NumPadNine);
        OutKeys.Add(EKeys::Multiply); OutKeys.Add(EKeys::Add);
        OutKeys.Add(EKeys::Subtract); OutKeys.Add(EKeys::Decimal);
        OutKeys.Add(EKeys::Divide);

        OutKeys.Add(EKeys::Semicolon); OutKeys.Add(EKeys::Equals);
        OutKeys.Add(EKeys::Comma); OutKeys.Add(EKeys::Underscore);
        OutKeys.Add(EKeys::Hyphen); OutKeys.Add(EKeys::Period);
        OutKeys.Add(EKeys::Slash); OutKeys.Add(EKeys::Tilde);
        OutKeys.Add(EKeys::LeftBracket); OutKeys.Add(EKeys::Backslash);
        OutKeys.Add(EKeys::RightBracket); OutKeys.Add(EKeys::Apostrophe);

        OutKeys.Add(EKeys::Up); OutKeys.Add(EKeys::Down);
        OutKeys.Add(EKeys::Left); OutKeys.Add(EKeys::Right);
        OutKeys.Add(EKeys::Home); OutKeys.Add(EKeys::End);
        OutKeys.Add(EKeys::PageUp); OutKeys.Add(EKeys::PageDown);
        OutKeys.Add(EKeys::Insert); OutKeys.Add(EKeys::Delete);
        OutKeys.Add(EKeys::BackSpace); OutKeys.Add(EKeys::Tab);
        OutKeys.Add(EKeys::Enter); OutKeys.Add(EKeys::SpaceBar);
        OutKeys.Add(EKeys::CapsLock); OutKeys.Add(EKeys::NumLock);
        OutKeys.Add(EKeys::ScrollLock); OutKeys.Add(EKeys::Pause);

        OutKeys.Add(EKeys::LeftShift); OutKeys.Add(EKeys::RightShift);
        OutKeys.Add(EKeys::LeftControl); OutKeys.Add(EKeys::RightControl);
        OutKeys.Add(EKeys::LeftAlt); OutKeys.Add(EKeys::RightAlt);

        OutKeys.Add(EKeys::ThumbMouseButton); OutKeys.Add(EKeys::ThumbMouseButton2);
        OutKeys.Add(EKeys::MouseScrollUp); OutKeys.Add(EKeys::MouseScrollDown);
    }

    // Index into Keys of whatever was just pressed, or -1. Returning the index
    // rather than the key keeps "nothing pressed" off FKey's validity flag.
    int ScanForPressedKey(APlayerController PC, const TArray<FKey>& Keys)
    {
        if (PC == nullptr)
            return -1;

        for (int Index = 0; Index < Keys.Num(); Index++)
        {
            if (PC.WasInputKeyJustPressed(Keys[Index]))
                return Index;
        }

        return -1;
    }
}

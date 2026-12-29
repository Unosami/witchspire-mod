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

    // How long a press that arrived through a screen stays on offer. Generous,
    // because the feature it belongs to may legitimately not look for a frame
    // or several - hot deposit skips its key check for every frame it is still
    // working through chests - and a press parked against its own action can
    // only ever fire that action, so waiting costs nothing. The window exists
    // at all so that a press nobody claimed, because its feature was switched
    // off, cannot turn up minutes later when it is switched back on.
    const int ScreenPressWindowMs = 1000;

    // The world clock in whole milliseconds, which is the unit a press is filed
    // in - see QoLSettings::ScreenPressHotDeposit for why it is not seconds.
    int GetWorldTimeMs()
    {
        return Math::RoundToInt(Game::GetWorldTimeSeconds() * 1000.0f);
    }

    int GetScreenPressMs(int Action)
    {
        if (Action == ActionSettingsMenu)
            return QoLSettings::ScreenPressSettingsMenu.GetInt();
        if (Action == ActionAutoRun)
            return QoLSettings::ScreenPressAutoRun.GetInt();
        if (Action == ActionHotDeposit)
            return QoLSettings::ScreenPressHotDeposit.GetInt();
        return 0;
    }

    void SetScreenPressMs(int Action, int WorldTimeMs)
    {
        if (Action == ActionSettingsMenu)
            QoLSettings::ScreenPressSettingsMenu.SetInt(WorldTimeMs);
        else if (Action == ActionAutoRun)
            QoLSettings::ScreenPressAutoRun.SetInt(WorldTimeMs);
        else if (Action == ActionHotDeposit)
            QoLSettings::ScreenPressHotDeposit.SetInt(WorldTimeMs);
    }

    /**
     * A press this mod would otherwise never see.
     *
     * While a game screen owns input - the inventory, a chest - key presses do
     * not reach APlayerController, so WasInputKeyJustPressed answers no to
     * everything and every hotkey here goes dead. Proven rather than assumed:
     * a deposit pressed with the bag open produced no deposit *and* none of the
     * "press ignored, a screen is open" line that the mod's own gate logs, so
     * the press was never delivered in the first place.
     *
     * The way back in is the widget tree, which does get the key: this is
     * called from an OnPreviewKeyDown on the game's inventory and HUD widgets.
     * Preview events tunnel from the window root down to whatever has focus, so
     * a widget high up sees the key whichever descendant is focused, and the
     * hook returns Unhandled so nothing downstream loses it.
     *
     * The press is filed against whichever hotkey is bound to that key, there
     * and then, rather than left in a shared slot for a feature to recognise
     * later - see QoLSettings::ScreenPressHotDeposit for why that distinction
     * is the whole difference between this working and working most of the
     * time. Several widgets on the focus path report the same press in the same
     * frame; filing it twice with the same timestamp is a no-op.
     *
     * Repeats are dropped: holding a key would otherwise deposit once a frame.
     */
    void NoteKeyPressedInUi(const FKeyEvent& KeyEvent)
    {
        if (KeyEvent.IsRepeat())
            return;

        const FString KeyName = KeyEvent.Key.GetKeyName().ToString();
        const int NowMs = GetWorldTimeMs();

        for (int Action = 0; Action < ActionCount; Action++)
        {
            if (GetKeyName(Action) != KeyName)
                continue;

            // Already filed this frame by another widget on the focus path.
            // An exact comparison, which only works because the slot holds a
            // whole number of milliseconds; the float it used to hold came back
            // from the console variable slightly changed, so this never matched
            // and every widget on the path logged its own line.
            if (GetScreenPressMs(Action) == NowMs)
                continue;

            SetScreenPressMs(Action, NowMs);

            if (QoLSettings::HotDepositDebug.GetBool())
            {
                const FString Label = GetLabel(Action);
                System::PrintString(f"[WitchspireQoL] '{KeyName}' came in through a screen; filed for: {Label}", false, true);
            }
        }
    }

    /**
     * Claims this action's screen-delivered press, if one is waiting.
     *
     * Always clears, even when the press turns out to be too old or the caller
     * had already seen the key through the player controller. Leaving it set is
     * how one press becomes two.
     */
    bool ConsumeScreenPress(int Action)
    {
        const int PressedAtMs = GetScreenPressMs(Action);
        if (PressedAtMs <= 0)
            return false;

        const int NowMs = GetWorldTimeMs();
        SetScreenPressMs(Action, 0);

        // Compared as a distance rather than an age. The press is normally
        // claimed in the very frame it is filed, where the two readings should
        // be identical - but a clock that has restarted under us, or any
        // rounding either way, must not be able to turn "now" into "in the
        // future" and throw the press away. That is the bug this replaced: a
        // press filed and claimed six milliseconds apart was declared stale
        // because its timestamp had come back from the console variable a
        // fraction larger than the clock that wrote it.
        const bool bFresh = Math::Abs(NowMs - PressedAtMs) <= ScreenPressWindowMs;

        if (!bFresh && QoLSettings::HotDepositDebug.GetBool())
        {
            const FString Label = GetLabel(Action);
            System::PrintString(f"[WitchspireQoL] dropped a stale screen press for: {Label}", false, true);
        }

        return bFresh;
    }

    bool WasPressed(APlayerController PC, int Action)
    {
        const bool bFromController = PC != nullptr && PC.WasInputKeyJustPressed(GetKey(Action));

        // Not short-circuited: the claim has to happen either way, so that a
        // press seen through both routes is still only one press.
        const bool bFromScreen = ConsumeScreenPress(Action);

        return bFromController || bFromScreen;
    }

    /**
     * Whether a gameplay hotkey - hot deposit, auto-run - should act on a press.
     *
     * Deliberately a weaker test than IsGameMenuOpen below. Having your bag
     * open is exactly when you want to hot-deposit, so the inventory alone does
     * not hold the keys off; what does is a screen you might be typing into.
     * Every one of those is a widget pushed onto a layer stack - the chest
     * rename box is a UTextModalWidget on EUILayer::MenuModal, the workstations
     * and the pause menu are on Menu and GameMenu - so the layer check is also
     * the typing check, and there is no editable text anywhere in the inventory
     * or chest panels for a key to fall into.
     *
     * The mod's own ImGui window gets its own flag because it is drawn outside
     * the game's widget layers entirely.
     *
     * Note what this cannot do anything about: whether the press reaches script
     * at all. That is the game's input routing, not this check - which is why
     * UHotDepositSubsystem counts presses it sees separately from presses it
     * holds off, so the two can be told apart from in game.
     */
    bool GameplayHotkeysAllowed()
    {
        if (QoLSettings::SettingsMenuOpen.GetBool())
            return false;

        return !IsBlockingLayerOpen();
    }

    // The game's stacked menu layers: the pause menu, workstations, the map,
    // and any modal over them - including every text box a key could be
    // swallowed by.
    bool IsBlockingLayerOpen()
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
     * True while one of the game's stacked menu layers is up - the pause menu,
     * the character and inventory screens, a modal over either.
     *
     * Split out of GameplayHotkeysAllowed because the pickup-range feature asks
     * a stricter question than the hotkeys do: an item that appears while any
     * screen is open is one the player put there, and should be left alone -
     * and the inventory is the screen that matters most, since dragging a stack
     * out of it is the commonest deliberate drop there is. The hotkeys, which
     * only need to dodge the screens you might be typing into, do not include
     * it. See UPickupRangeSubsystem::ShouldCollectOnAppearing.
     *
     * Reads the local HUD, so on a listen server this answers for the host.
     */
    bool IsGameMenuOpen()
    {
        AHercHUD HUD = Game::GetHUD();
        if (HUD == nullptr)
            return false;

        // The inventory is not on a menu layer at all. It is a BindWidget
        // inside UHUDWidget - AHercHUD::InitGameLayout copies it out as
        // Widget_PlayerInventory - so it lives in the Game layer and the layer
        // stacks never see it. Asking the widget whether it is activated is how
        // the game itself asks: UInventoryToggleAbility toggles on
        // Widget_PlayerInventory.IsActivated(), and UChestInventoryWidget's
        // back action reads the same thing. Opening a chest activates this
        // widget too, since the chest panel is a child of it.
        //
        // This is the check that was missing: without it the pickup-range
        // feature's "leave alone anything that appears while a screen is open"
        // rule never fired for the one screen it is actually about, so an item
        // dragged out of the inventory was hoovered straight back up.
        if (HUD.Widget_PlayerInventory != nullptr && HUD.Widget_PlayerInventory.IsActivated())
            return true;

        return IsBlockingLayerOpen();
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

/**
 * The rebindable key that opens this mod's settings menu, and the key list its
 * rebind prompt scans.
 *
 * A binding is stored as the key's FName - "F2", "K", "Period" - which is both
 * what EKeys:: calls the key and what FKey(FName) resolves, so a binding reads
 * and sets just as well from the console as from the settings menu:
 *     WitchspireSkills.Keys.SettingsMenu K
 *
 * It does not survive a restart, and nothing here can change that: this build
 * binds no file or config write to Angelscript (checked against Binds.Cache and
 * the bound FConsoleVariable API, which is Get/Set only), so a console variable
 * is as persistent as a mod setting gets - one session. Re-bind after launching,
 * or set the variable from the console.
 *
 * Deliberately a copy of the same scaffolding in Witchspire Quality of Life
 * rather than something shared: the two mods install separately, so a file in
 * one cannot be relied on by the other, and names that clashed would stop the
 * game's whole script set from compiling. Hence SkillKeys/SkillSettings here
 * against QoLKeys/QoLSettings there - install both and you get two menus, F2 and
 * F1, each listing only its own mod's settings.
 */
namespace SkillKeys
{
    const FConsoleVariable SettingsMenu("WitchspireSkills.Keys.SettingsMenu", "F2");

    // F2 rather than F1 so that installing this alongside Witchspire Quality of
    // Life does not land both menus on the same key. Nothing in the base game
    // binds either.
    const FString DefaultKeyName = "F2";

    FString GetKeyName()
    {
        return SettingsMenu.GetString();
    }

    void SetKeyName(const FString& KeyName)
    {
        SettingsMenu.SetString(KeyName);
    }

    void ResetKey()
    {
        SetKeyName(DefaultKeyName);
    }

    // An unknown name produces an FKey no input ever matches, so a typo in the
    // console disables the binding instead of breaking anything.
    FKey GetKey()
    {
        // Built in two steps rather than FKey(FName(...)): the game's own
        // FString-to-FName conversions are all written out this way.
        const FName KeyName = FName(GetKeyName());
        return FKey(KeyName);
    }

    bool WasPressed(APlayerController PC)
    {
        return PC != nullptr && PC.WasInputKeyJustPressed(GetKey());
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
     * and gamepad keys, which this mod doesn't handle.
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

/**
 * Crafting quantity quality-of-life for workstation menus:
 *   - Hold Shift: the +/- buttons step the amount by 10 instead of 1.
 *   - Hold Ctrl:  + doubles the amount, - halves it.
 *   - While either is held, a hint appears outside each button ("-10" left of
 *     "-", "+10" right of "+") so the menu shows what a click will do.
 *   - A "Min" button beside "Max" drops the amount back to 1.
 *
 * Unlike the other mods in this repo this one can't live purely in Script/Mods:
 * the quantity buttons are `protected` BindWidget members of the game's own
 * UWorkstationWidget, and nothing outside that class can reach them -
 * UUserWidget exposes neither GetWidgetFromName nor its WidgetTree to
 * Angelscript (checked against Script/Binds.Cache, the engine's dump of every
 * bound API). tools/install.sh therefore patches small marked hunks into
 * UserInterface/Crafting/Workstations/WorkstationWidget.as, each of which only
 * calls into this file.
 *
 * That same limitation is why the hints are text widgets of our own rather than
 * relabelled "+"/"-" buttons: those are WBP_Button_Image_C blueprints, whose
 * labels live inside a compiled blueprint that script can't see into.
 */

/**
 * A panel slot's layout settings. UPanelWidget::ClearChildren destroys the slot
 * objects along with the layout the menu was authored with, so anything that
 * rebuilds a panel has to carry these across by hand.
 */
struct FCraftingQuantitySlotSettings
{
    FMargin Padding;
    FSlateChildSize Size;
    EHorizontalAlignment HorizontalAlignment = EHorizontalAlignment::HAlign_Fill;
    EVerticalAlignment VerticalAlignment = EVerticalAlignment::VAlign_Fill;
    bool bCaptured = false;
}

namespace CraftingQuantity
{
    // How much a +/- click moves the amount while Shift is held.
    const int BulkStep = 10;

    // What a +/- click currently does. Angelscript globals have to be const, so
    // these stand in for an enum; the active mode is recomputed from the
    // modifier keys rather than stored.
    const int ModeNone = 0;
    const int ModeBulk = 1;  // Shift: +/- 10
    const int ModeScale = 2; // Ctrl:  double / halve

    //=========================================================================
    // Behaviour
    //=========================================================================

    /**
     * Which modifier a +/- click is currently being held with.
     *
     * Ctrl wins when both are held: scaling is the more specialised of the two.
     *
     * The modifier state is read once for both questions. This runs from
     * UWorkstationWidget::Tick, so it is a per-frame cost for as long as a
     * station is open, and asking Slate twice for one frame's answer is the kind
     * of thing that is free until it is in a tick.
     *
     * Slate rather than APlayerController::IsInputKeyDown, which is the same
     * check the game uses for shift-click in the inventory
     * (UserInterface/HUD/HercHUD.as): a workstation menu owns input, so the
     * controller sees nothing while one is up.
     */
    int GetActiveMode()
    {
        const bool bWantScale = QoLSettings::ScaleCraftingQuantityEnabled.GetBool();
        const bool bWantBulk = QoLSettings::BulkCraftingQuantityEnabled.GetBool();
        if (!bWantScale && !bWantBulk)
            return ModeNone;

        const FSlateModifierKeysState KeysState = Input::GetModifierKeysState();

        if (bWantScale && (Input::ModifierKeysState_IsControlDown(KeysState)
                           || Input::ModifierKeysState_IsCommandDown(KeysState)))
            return ModeScale;

        if (bWantBulk && Input::ModifierKeysState_IsShiftDown(KeysState))
            return ModeBulk;

        return ModeNone;
    }

    /**
     * The new craft amount for one press of +/-. Called from
     * UWorkstationWidget::ChangeCraftAmount, which clamps the result to
     * [1, max craftable] afterwards - so halving 1, or doubling past what the
     * player can afford, is already handled there.
     *
     * Delta is only ever -1, 0 or +1 from the game's call sites; 0 means "just
     * re-clamp and refresh" (an inventory change, say) and must not move it.
     */
    int ApplyDelta(int Current, int Delta)
    {
        if (Delta == 0)
            return Current;

        const int Mode = GetActiveMode();

        // Explicit truncating division: the compiler rejects a bare integer "/".
        // Same call the game uses to halve a stack on shift-click
        // (UserInterface/Crafting/Inventory/InventoryWidget.as).
        if (Mode == ModeScale)
            return Delta > 0 ? Current * 2 : Math::IntegerDivisionTrunc(Current, 2);

        if (Mode == ModeBulk)
            return Current + Delta * BulkStep;

        return Current + Delta;
    }

    // The two hints are kept the same width as each other so that the
    // "- <amount> +" group stays centred whichever mode is active.
    FString GetDecreaseLabel(int Mode)
    {
        if (Mode == ModeBulk)
            return "-10";

        if (Mode == ModeScale)
            return "/2";

        return "";
    }

    FString GetIncreaseLabel(int Mode)
    {
        if (Mode == ModeBulk)
            return "+10";

        if (Mode == ModeScale)
            return "x2";

        return "";
    }

    //=========================================================================
    // Panel surgery
    //=========================================================================

    // Only a panel that already holds several children is safe to add to:
    // single-child containers like USizeBox would have their existing child
    // replaced, which would tear a hole in the menu.
    bool IsUsableHost(UPanelWidget Panel)
    {
        return Panel != nullptr && Panel.GetChildrenCount() >= 2;
    }

    FCraftingQuantitySlotSettings CaptureSlot(UWidget Child)
    {
        FCraftingQuantitySlotSettings Settings;
        if (Child == nullptr)
            return Settings;

        UHorizontalBoxSlot HorizontalSlot = Cast<UHorizontalBoxSlot>(Child.Slot);
        if (HorizontalSlot != nullptr)
        {
            Settings.Padding = HorizontalSlot.Padding;
            Settings.Size = HorizontalSlot.Size;
            Settings.HorizontalAlignment = HorizontalSlot.HorizontalAlignment;
            Settings.VerticalAlignment = HorizontalSlot.VerticalAlignment;
            Settings.bCaptured = true;
            return Settings;
        }

        UVerticalBoxSlot VerticalSlot = Cast<UVerticalBoxSlot>(Child.Slot);
        if (VerticalSlot != nullptr)
        {
            Settings.Padding = VerticalSlot.Padding;
            Settings.Size = VerticalSlot.Size;
            Settings.HorizontalAlignment = VerticalSlot.HorizontalAlignment;
            Settings.VerticalAlignment = VerticalSlot.VerticalAlignment;
            Settings.bCaptured = true;
        }

        return Settings;
    }

    void ApplySlot(UWidget Child, const FCraftingQuantitySlotSettings& Settings)
    {
        if (Child == nullptr || !Settings.bCaptured)
            return;

        UHorizontalBoxSlot HorizontalSlot = Cast<UHorizontalBoxSlot>(Child.Slot);
        if (HorizontalSlot != nullptr)
        {
            HorizontalSlot.SetPadding(Settings.Padding);
            HorizontalSlot.SetSize(Settings.Size);
            HorizontalSlot.SetHorizontalAlignment(Settings.HorizontalAlignment);
            HorizontalSlot.SetVerticalAlignment(Settings.VerticalAlignment);
            return;
        }

        UVerticalBoxSlot VerticalSlot = Cast<UVerticalBoxSlot>(Child.Slot);
        if (VerticalSlot != nullptr)
        {
            VerticalSlot.SetPadding(Settings.Padding);
            VerticalSlot.SetSize(Settings.Size);
            VerticalSlot.SetHorizontalAlignment(Settings.HorizontalAlignment);
            VerticalSlot.SetVerticalAlignment(Settings.VerticalAlignment);
        }
    }

    /**
     * UPanelWidget exposes no InsertChildAt, so inserting in the middle means
     * rebuilding the child list - and ClearChildren takes the authored layout
     * with it, hence the capture/reapply around it.
     */
    bool InsertChildAt(UPanelWidget Panel, UWidget NewChild, int Index)
    {
        if (Panel == nullptr || NewChild == nullptr)
            return false;

        TArray<UWidget> Existing = Panel.GetAllChildren();
        TArray<FCraftingQuantitySlotSettings> Settings;
        for (int Child = 0; Child < Existing.Num(); Child++)
        {
            Settings.Add(CaptureSlot(Existing[Child]));
        }

        Panel.ClearChildren();

        for (int Child = 0; Child < Existing.Num(); Child++)
        {
            if (Child == Index)
                Panel.AddChild(NewChild);

            Panel.AddChild(Existing[Child]);
            ApplySlot(Existing[Child], Settings[Child]);
        }

        if (Index >= Existing.Num())
            Panel.AddChild(NewChild);

        return true;
    }

    //=========================================================================
    // The modifier hints
    //=========================================================================

    /**
     * Builds one hint and places it just outside its button, styled from that
     * button's own text style so it matches the menu. Mirrors the runtime-widget
     * pattern the game itself uses in
     * UserInterface/Progression/ProgressionUnlockInfoContent.as.
     */
    UCommonTextBlock CreateStepHint(UUserWidget Owner, UCommonTextBlock Existing, UCommonButtonBase AnchorButton, bool bInsertBefore, const FString& SeedLabel)
    {
        if (Owner == nullptr || AnchorButton == nullptr)
            return nullptr;

        UPanelWidget Host = AnchorButton.GetParent();
        if (!IsUsableHost(Host))
            return nullptr;

        // Construct runs again whenever the widget is rebuilt. Keep the hint we
        // already made if it's still sitting in this same row; if the tree was
        // rebuilt underneath us the parents won't match and we build a new one.
        if (Existing != nullptr && Existing.GetParent() == Host)
            return Existing;

        const int AnchorIndex = Host.GetChildIndex(AnchorButton);
        if (AnchorIndex < 0)
            return nullptr;

        UCommonTextBlock HintText = NewObject(Owner, UCommonTextBlock);
        if (HintText == nullptr)
            return nullptr;

        // The same call UHercButtonBase uses to style its own label.
        TSubclassOf<UCommonTextStyle> TextStyle = AnchorButton.GetCurrentTextStyleClass();
        if (TextStyle != nullptr)
            HintText.SetStyle(TextStyle);

        HintText.SetColorAndOpacity(FLinearColor::White);

        // Seeded with the widest label this hint will show, so the space
        // reserved for it below is enough for either mode.
        HintText.SetText(FText::FromString(SeedLabel));

        // Hidden rather than Collapsed: hidden widgets still take up their space
        // in the layout, so the +/- buttons can't shift out from under the
        // cursor as the hint comes and goes.
        HintText.SetVisibility(ESlateVisibility::Hidden);

        InsertChildAt(Host, HintText, bInsertBefore ? AnchorIndex : AnchorIndex + 1);

        UHorizontalBoxSlot HintSlot = Cast<UHorizontalBoxSlot>(HintText.Slot);
        if (HintSlot != nullptr)
        {
            HintSlot.SetVerticalAlignment(EVerticalAlignment::VAlign_Center);
            // Kept tight: the row competes for a fixed width, and every pixel
            // here comes out of the amount field's share.
            HintSlot.SetPadding(FMargin(2, 0, 2, 0));
        }

        return HintText;
    }

    void ApplyHint(UCommonTextBlock Hint, const FString& Label, int Mode)
    {
        if (Hint == nullptr)
            return;

        if (Mode == ModeNone)
        {
            Hint.SetVisibility(ESlateVisibility::Hidden);
            return;
        }

        Hint.SetText(FText::FromString(Label));
        Hint.SetVisibility(ESlateVisibility::Visible);
    }

    /**
     * Called every frame from UWorkstationWidget::Tick - there's no key event to
     * bind to for "modifier held". Takes and returns the last mode so the hints
     * are only rewritten when the modifier actually changes.
     */
    int UpdateStepHint(UCommonTextBlock DecreaseHint, UCommonTextBlock IncreaseHint, int LastMode)
    {
        const int Mode = GetActiveMode();
        if (Mode == LastMode)
            return Mode;

        ApplyHint(DecreaseHint, GetDecreaseLabel(Mode), Mode);
        ApplyHint(IncreaseHint, GetIncreaseLabel(Mode), Mode);
        return Mode;
    }

    //=========================================================================
    // The Min button
    //=========================================================================

    // Reading and writing a button's label is only possible through the game's
    // own button base classes; a plain UCommonButtonBase blueprint keeps its
    // label in blueprint-only widgets we can't reach.
    bool SetButtonLabel(UCommonButtonBase Button, const FText& Label)
    {
        if (Button == nullptr)
            return false;

        UHercButtonBase HercButton = Cast<UHercButtonBase>(Button);
        if (HercButton != nullptr)
        {
            HercButton.DefaultText = Label;
            HercButton.SetText(Label);
            return true;
        }

        UFoundationButtonBase FoundationButton = Cast<UFoundationButtonBase>(Button);
        if (FoundationButton != nullptr)
        {
            FoundationButton.SetText(Label);
            return true;
        }

        return false;
    }

    void AddRowButton(UHorizontalBox Row, UCommonButtonBase Button)
    {
        if (Row == nullptr || Button == nullptr)
            return;

        UHorizontalBoxSlot ButtonSlot = Row.AddChildToHorizontalBox(Button);
        if (ButtonSlot == nullptr)
            return;

        ButtonSlot.SetPadding(FMargin(6, 0, 6, 0));
        ButtonSlot.SetVerticalAlignment(EVerticalAlignment::VAlign_Center);
    }

    /**
     * Clones the "Max" button - same blueprint class, so same styling - and puts
     * the pair side by side in a row of their own, where Max used to sit in the
     * column. Max stays on the left so the game's own "navigate left off the Max
     * button" rule still means what it did.
     *
     * Returns nullptr if the clone's label can't be set, since a second button
     * reading "Max" would be worse than none at all.
     */
    UCommonButtonBase CreateMinButton(UUserWidget Owner, UCommonButtonBase Existing, UCommonButtonBase MaxButton)
    {
        if (!QoLSettings::CraftingMinButtonEnabled.GetBool())
            return nullptr;

        if (Owner == nullptr || MaxButton == nullptr)
            return nullptr;

        // Same re-entry guard as the hints: once the pair share a row, a second
        // Construct must not build another one around them.
        if (Existing != nullptr && Existing.GetParent() == MaxButton.GetParent())
            return Existing;

        UPanelWidget Column = MaxButton.GetParent();
        if (!IsUsableHost(Column))
            return nullptr;

        TSubclassOf<UUserWidget> ButtonClass = MaxButton.GetClass();
        UCommonButtonBase MinButton = Cast<UCommonButtonBase>(WidgetBlueprint::CreateWidget(ButtonClass, Owner.GetOwningPlayer()));
        if (MinButton == nullptr)
            return nullptr;

        if (!SetButtonLabel(MinButton, FText::FromString("Min")))
            return nullptr;

        UHorizontalBox Row = NewObject(Owner, UHorizontalBox);
        if (Row == nullptr)
            return nullptr;

        // Captured before the move: the row inherits the place in the column
        // that the Max button had, centring and all.
        const int MaxIndex = Column.GetChildIndex(MaxButton);
        const FCraftingQuantitySlotSettings ColumnSlot = CaptureSlot(MaxButton);

        Column.RemoveChild(MaxButton);
        InsertChildAt(Column, Row, MaxIndex);
        ApplySlot(Row, ColumnSlot);

        AddRowButton(Row, MaxButton);
        AddRowButton(Row, MinButton);
        return MinButton;
    }

    // How much bigger a share of the quantity row the amount field gets, so
    // three- and four-digit amounts fit. Relative to whatever the menu authored.
    const float AmountFieldWidthMultiplier = 2.f;

    /**
     * Takes a hint out of the row's width budget.
     *
     * Every authored child of the quantity row is a Fill slot sharing a fixed
     * width (weights 1.0/2.0/1.7/2.0/1.0, read off the live menu), so an
     * Auto-sized hint takes its width straight out of the pool the amount field
     * draws from - which is what was clipping the number. Negative padding equal
     * to the hint's own width cancels that: the hint still draws, shifted
     * outwards over the slack beside the gamepad-prompt ScaleBox, but
     * contributes nothing to the layout. It costs nothing whether shown or
     * hidden, so the "- amount +" group never moves.
     */
    void LiftHintOutOfLayout(UCommonTextBlock Hint, float Width, bool bShiftLeft)
    {
        if (Hint == nullptr || Width <= 0.f)
            return;

        // Pin the width so a shorter label ("x2") can't make the cancellation
        // overshoot and drag the row sideways.
        Hint.SetMinDesiredWidth(Width);

        UHorizontalBoxSlot HintSlot = Cast<UHorizontalBoxSlot>(Hint.Slot);
        if (HintSlot == nullptr)
            return;

        if (bShiftLeft)
            HintSlot.SetPadding(FMargin(-Width, 0, 0, 0));
        else
            HintSlot.SetPadding(FMargin(0, 0, -Width, 0));
    }

    void WidenAmountField(UEditableText AmountField)
    {
        if (AmountField == nullptr)
            return;

        UHorizontalBoxSlot FieldSlot = Cast<UHorizontalBoxSlot>(AmountField.Slot);
        if (FieldSlot == nullptr)
            return;

        // Keep the authored rule, just raise the weight. Setting a minimum
        // desired width here would do nothing: a Fill slot gets its weighted
        // share of the row whatever the widget asks for.
        FSlateChildSize FieldSize = FieldSlot.Size;
        FieldSize.Value = FieldSize.Value * AmountFieldWidthMultiplier;
        FieldSlot.SetSize(FieldSize);
    }

    // Pin both buttons to one size. The Max button is the authored one, so its
    // height is the reference and the clone is what gives.
    void MatchButtonSize(UCommonButtonBase MaxButton, UCommonButtonBase MinButton, float MaxWidth, float MinWidth, float Height)
    {
        if (MaxButton == nullptr || MinButton == nullptr)
            return;

        const int PairWidth = Math::RoundToInt(Math::Max(MaxWidth, MinWidth));
        const int PairHeight = Math::RoundToInt(Height);

        // SetMinDimensions is how the game gives its own tab buttons a uniform
        // width (UserInterface/Foundation/Tabs/HercTabListWidget.as); the
        // matching maximum is what stops the clone sitting taller than Max.
        MaxButton.SetMinDimensions(PairWidth, PairHeight);
        MinButton.SetMinDimensions(PairWidth, PairHeight);
        MaxButton.SetMaxDimensions(PairWidth, PairHeight);
        MinButton.SetMaxDimensions(PairWidth, PairHeight);
    }

    /**
     * One-off sizing pass, run from Tick because desired sizes only mean
     * anything once Slate has laid the menu out at least once. Returns true when
     * it has run, so it doesn't repeat every frame.
     */
    bool SizeQuantityWidgets(
        UEditableText AmountField,
        UCommonTextBlock DecreaseHint,
        UCommonTextBlock IncreaseHint,
        UCommonButtonBase MaxButton,
        UCommonButtonBase MinButton,
        bool bAlreadyDone)
    {
        if (bAlreadyDone)
            return true;

        // Written out rather than using ?: - FVector2D components are doubles
        // in UE5 and the conversion rules in a ternary aren't worth betting a
        // failed startup compile on.
        float DecreaseWidth = 0.f;
        if (DecreaseHint != nullptr)
            DecreaseWidth = DecreaseHint.GetDesiredSize().X;

        float IncreaseWidth = 0.f;
        if (IncreaseHint != nullptr)
            IncreaseWidth = IncreaseHint.GetDesiredSize().X;

        // Nothing measurable yet - try again next frame.
        if (DecreaseHint != nullptr && DecreaseWidth <= 0.f)
            return false;

        if (IncreaseHint != nullptr && IncreaseWidth <= 0.f)
            return false;

        float MaxWidth = 0.f;
        float MinWidth = 0.f;
        float MaxHeight = 0.f;
        if (MaxButton != nullptr && MinButton != nullptr)
        {
            MaxWidth = MaxButton.GetDesiredSize().X;
            MinWidth = MinButton.GetDesiredSize().X;
            MaxHeight = MaxButton.GetDesiredSize().Y;
            if (MaxWidth <= 0.f || MinWidth <= 0.f || MaxHeight <= 0.f)
                return false;
        }

        LiftHintOutOfLayout(DecreaseHint, DecreaseWidth, true);
        LiftHintOutOfLayout(IncreaseHint, IncreaseWidth, false);
        WidenAmountField(AmountField);
        MatchButtonSize(MaxButton, MinButton, MaxWidth, MinWidth, MaxHeight);

        if (QoLSettings::CraftingUiDebugEnabled.GetBool())
            LogLine(f"  sizing: hints {DecreaseWidth}/{IncreaseWidth}, max {MaxWidth}x{MaxHeight}, min {MinWidth}");

        return true;
    }

    // The game shows and hides the Max button from several places; rather than
    // patch each of them, the clone just follows it.
    void SyncMinButtonVisibility(UCommonButtonBase MinButton, UCommonButtonBase MaxButton)
    {
        if (MinButton == nullptr || MaxButton == nullptr)
            return;

        const ESlateVisibility Desired = MaxButton.GetVisibility();
        if (MinButton.GetVisibility() != Desired)
            MinButton.SetVisibility(Desired);
    }

    //=========================================================================
    // Diagnostics
    //
    // The quantity controls live in a compiled blueprint, so what these widgets
    // actually are can only be learned at runtime. Logged rather than printed to
    // screen - on-screen debug text is compiled out of Shipping builds. Toggle
    // it off in the F1 mod settings.
    //=========================================================================

    void LogLine(const FString& Message)
    {
        // No world-context argument: Binds.Cache lists one, but __WorldContext
        // parameters are filled in by the engine and don't appear in the
        // signature script sees.
        System::PrintString(f"[WitchspireQoL] {Message}", false, true);
    }

    FString DescribeWidget(UWidget Widget)
    {
        if (Widget == nullptr)
            return "<null>";

        // Pulled into locals rather than interpolated inline: the game's own
        // f-strings only ever interpolate plain values and single member calls.
        const FName WidgetName = Widget.GetName();
        const FName ClassName = Widget.GetClass().GetName();
        return f"{WidgetName} ({ClassName})";
    }

    FString DescribeSlot(UWidget Widget)
    {
        if (Widget == nullptr)
            return "";

        UHorizontalBoxSlot HorizontalSlot = Cast<UHorizontalBoxSlot>(Widget.Slot);
        if (HorizontalSlot != nullptr)
        {
            const int Rule = int(HorizontalSlot.Size.SizeRule);
            const float Value = HorizontalSlot.Size.Value;
            const float PadLeft = HorizontalSlot.Padding.Left;
            const float PadRight = HorizontalSlot.Padding.Right;
            return f"hbox rule={Rule} value={Value} pad={PadLeft}/{PadRight}";
        }

        UVerticalBoxSlot VerticalSlot = Cast<UVerticalBoxSlot>(Widget.Slot);
        if (VerticalSlot != nullptr)
        {
            const int Rule = int(VerticalSlot.Size.SizeRule);
            const int HorizontalAlign = int(VerticalSlot.HorizontalAlignment);
            return f"vbox rule={Rule} halign={HorizontalAlign}";
        }

        return "slot=other";
    }

    void LogPanelChildren(const FString& Label, UPanelWidget Panel)
    {
        if (Panel == nullptr)
        {
            LogLine(f"  {Label}: <null or not a panel>");
            return;
        }

        const int Count = Panel.GetChildrenCount();
        const FString PanelDesc = DescribeWidget(Panel);
        LogLine(f"  {Label}: {PanelDesc} with {Count} children");
        for (int Index = 0; Index < Count; Index++)
        {
            UWidget Child = Panel.GetChildAt(Index);
            const FString ChildDesc = DescribeWidget(Child);
            const FString SlotDesc = DescribeSlot(Child);
            float DesiredWidth = 0.f;
            if (Child != nullptr)
                DesiredWidth = Child.GetDesiredSize().X;
            LogLine(f"    [{Index}] {ChildDesc} width={DesiredWidth} {SlotDesc}");
        }
    }

    void LogQuantityUi(
        UUserWidget Owner,
        UCommonButtonBase IncreaseButton,
        UCommonButtonBase MaxButton,
        UCommonTextBlock DecreaseHint,
        UCommonTextBlock IncreaseHint,
        UCommonButtonBase MinButton)
    {
        if (!QoLSettings::CraftingUiDebugEnabled.GetBool())
            return;

        const FString OwnerDesc = DescribeWidget(Owner);
        LogLine(f"Crafting quantity UI for {OwnerDesc}:");

        if (IncreaseButton != nullptr)
            LogPanelChildren("quantity row", IncreaseButton.GetParent());

        if (MaxButton != nullptr)
            LogPanelChildren("max/min row", MaxButton.GetParent());

        const FString DecreaseState = DecreaseHint != nullptr ? "created" : "MISSING";
        const FString IncreaseState = IncreaseHint != nullptr ? "created" : "MISSING";
        const FString MinState = MinButton != nullptr ? "created" : "MISSING";
        LogLine(f"  hints: -{DecreaseState} +{IncreaseState}, min button: {MinState}");
    }
}

/**
 * Equipment comparison: hovering a piece of equipment shows what you have on in
 * that slot, so you can tell an upgrade from a sidegrade without hovering twice
 * and remembering numbers.
 *
 * Two ways to show it, chosen in the settings menu.
 *
 * **Side by side (the default).** A second tooltip box appears beside the real
 * one, holding the equipped item. It is the game's own item tooltip - a clone of
 * the very widget blueprint the hovered item is being drawn with, handed the
 * equipped stack through the same UItemTooltipWidget::SetUserData the game uses
 * - so it shows everything: rarity bullets, item level, damage, effects. That
 * matters because for most armour *nothing else differs*. Two robes of the same
 * kind share one item definition and therefore one set of gameplay effects; what
 * actually separates them is the rarity roll and the passive effects that come
 * with it, which are per-stack and only legible as the tooltip's own bullet
 * list. Rebuilding that list as a diff would mean reimplementing half the
 * tooltip; showing the tooltip is both shorter and more complete.
 *
 * **Rows in the tooltip (the fallback).** The differences appended to the
 * hovered item's own attribute list. Less to read, and it cannot fail to
 * appear, but on armour it has little to say - which is why it is no longer the
 * default.
 *
 * Where the second box is put, and why it is not inside the first: the tooltip
 * is the content of a UMenuAnchor popup, which Slate mounts directly from the
 * widget - there is no UMG panel above it to add a sibling to, and
 * UUserWidget exposes neither its widget tree nor GetWidgetFromName to script,
 * so there is no way inside it either. The clone therefore goes in the viewport
 * and is positioned against the real tooltip's cached geometry every tick,
 * which is the same thing UGrabbedItemWidget does to follow the mouse
 * (AddToViewport once, then SetPadding from Slate::LocalToViewport each frame).
 * Positioning has to happen on a tick regardless: a widget's cached geometry is
 * zero until it has been painted at least once.
 *
 * Where it is called from: UTooltipAnchor (UserInterface/TooltipAnchor.as),
 * immediately after the anchor has handed the tooltip its user data. The anchor
 * rather than the tooltip widget for two reasons - UItemTooltipWidget::
 * SetUserData opens by clearing the attribute list, so rows added from inside it
 * are wiped, and TooltipWidget.as is a file the Passive Skill Effects mod hooks,
 * which this mod's installer would refuse to share. The anchor is also the only
 * thing that knows whether the tooltip is still up, which the second box needs.
 */
namespace EquipCompare
{
    // Gap between the two boxes, in viewport units.
    const float BoxGap = 12.0f;

    // Where the box is parked for the frame it is being measured on. Far
    // enough left to be off any screen, and off to the side rather than hidden
    // so that it is definitely laid out - see UEquipCompareSubsystem::PositionBox.
    const float OffScreenX = -6000.0f;

    // Drawn above the HUD. The real tooltip is a menu popup and sits above
    // everything regardless, but the two never overlap, so this only has to
    // clear the HUD itself.
    const int CompareZOrder = 500;

    // Called from UTooltipAnchor once a tooltip has been given its user data.
    // The anchor comes along because it is the only thing that can answer "is
    // this tooltip still up" - UMenuAnchor::IsOpen.
    void OnTooltipPopulated(UTooltipAnchor Anchor, UTooltipWidget Tooltip, const UObject UserData)
    {
        UEquipCompareSubsystem Subsystem = UEquipCompareSubsystem::Get();
        if (Subsystem == nullptr)
            return;

        Subsystem.OnTooltipPopulated(Anchor, Tooltip, UserData);
    }

    /**
     * Whatever is currently in the slot this item would equip to, or null if
     * there is nothing worth comparing against.
     *
     * The slot comes from the hovered item's own UItemFragment_Equipment rather
     * than from UEquipmentComponent::FindEquipmentSlotFromItemStack, which
     * answers the different question of where this stack is equipped right now
     * - null for the one case that matters, an item sitting in a bag.
     */
    UItemStack FindEquippedCounterpart(const UItemStack Hovered)
    {
        if (Hovered == nullptr)
            return nullptr;

        const UItemDefinition ItemDefinition = Hovered.GetItemDefinition();
        if (ItemDefinition == nullptr)
            return nullptr;

        const UItemFragment_Equipment EquipmentFrag = ItemDefinition.GetFragment_Equipment();
        if (EquipmentFrag == nullptr || !EquipmentFrag.EquipsToSlot.IsValid())
            return nullptr;

        // Familiars go in an equipment slot too, and their tooltip is about a
        // creature's level and bond rather than anything comparable.
        if (EquipmentFrag.EquipsToSlot == GameplayTags::EquipmentSlot_Familiar)
            return nullptr;

        APlayerCharacter Player = Game::GetLocalPlayer();
        if (Player == nullptr)
            return nullptr;

        UEquipmentComponent EquipmentComp = UEquipmentComponent::Get(Player);
        if (EquipmentComp == nullptr)
            return nullptr;

        UHercEquipmentInstance EquipmentInstance = FindEquipmentInSlot(EquipmentComp, EquipmentFrag.EquipsToSlot);
        if (EquipmentInstance == nullptr)
            return nullptr;

        UItemStack Equipped = EquipmentInstance.GetItemStack();
        if (!IsValid(Equipped) || Equipped.GetItemDefinition() == nullptr)
            return nullptr;

        // Hovering the thing you are already wearing: comparing it with itself
        // would say "same as equipped", which is true and useless.
        if (Equipped == Hovered)
            return nullptr;

        return Equipped;
    }

    /**
     * What is in a slot, following the numbered sub-slots a few slot types are
     * really made of.
     *
     * An item says it equips to EquipmentSlot.Ring, but it is worn in
     * EquipmentSlot.Ring.1 or .2 - UInventoryWidget::TransferToEquipmentInventory
     * is where the game expands the one into the other, and trinkets work the
     * same way. Asking for the declared slot alone comes back empty every time,
     * so rings and trinkets would never be compared at all.
     *
     * Slot 1 wins when both are filled. There is no way to know which of two
     * rings the player means to replace, and the box names what it is showing,
     * so picking the first is at least predictable.
     */
    UHercEquipmentInstance FindEquipmentInSlot(UEquipmentComponent EquipmentComp, const FGameplayTag& Slot)
    {
        UHercEquipmentInstance Direct = EquipmentComp.GetEquipmentAtSlot(Slot);
        if (Direct != nullptr)
            return Direct;

        if (Slot == GameplayTags::EquipmentSlot_Ring)
            return FindFirstFilled(EquipmentComp, GameplayTags::EquipmentSlot_Ring_1, GameplayTags::EquipmentSlot_Ring_2);

        if (Slot == GameplayTags::EquipmentSlot_Trinket)
            return FindFirstFilled(EquipmentComp, GameplayTags::EquipmentSlot_Trinket_1, GameplayTags::EquipmentSlot_Trinket_2);

        return nullptr;
    }

    UHercEquipmentInstance FindFirstFilled(UEquipmentComponent EquipmentComp, const FGameplayTag& First, const FGameplayTag& Second)
    {
        UHercEquipmentInstance Instance = EquipmentComp.GetEquipmentAtSlot(First);
        if (Instance != nullptr)
            return Instance;

        return EquipmentComp.GetEquipmentAtSlot(Second);
    }

    //=========================================================================
    // Rows-in-the-tooltip mode
    //=========================================================================

    /**
     * The fallback presentation: a header naming what is being compared
     * against, one line per figure that differs, and the equipped item's
     * passive effects.
     *
     * The passive effects are listed in full rather than diffed. They are
     * per-rarity-roll free text generated from gameplay effect classes, with no
     * stable identity to line two items' up by, so "what the equipped one gives
     * you" is the most this presentation can honestly say.
     */
    void AddComparisonRows(UItemTooltipWidget Tooltip, const UItemStack Hovered, UItemStack Equipped)
    {
        const int HoveredLevel = GetEquipmentLevel(Hovered);
        const int EquippedLevel = GetEquipmentLevel(Equipped);

        const int HoveredDamage = GetAverageDamage(Hovered, HoveredLevel);
        const int EquippedDamage = GetAverageDamage(Equipped, EquippedLevel);

        const EItemRarity HoveredRarity = Hovered.GetItemRarity();
        const EItemRarity EquippedRarity = Equipped.GetItemRarity();

        const FString EquippedLabel = DescribeItem(Equipped);
        AddRow(Tooltip, f"Equipped: {EquippedLabel}", true);

        bool bAnyDifference = false;

        if (HoveredDamage != EquippedDamage && HoveredDamage > 0 && EquippedDamage > 0)
        {
            const int Delta = HoveredDamage - EquippedDamage;
            const FString Sign = Delta > 0 ? "+" : "";
            AddRow(Tooltip, f"{Sign}{Delta} damage ({EquippedDamage} equipped)", Delta > 0);
            bAnyDifference = true;
        }

        if (HoveredLevel != EquippedLevel && HoveredLevel > 0 && EquippedLevel > 0)
        {
            const int Delta = HoveredLevel - EquippedLevel;
            const FString Sign = Delta > 0 ? "+" : "";
            AddRow(Tooltip, f"{Sign}{Delta} item level (Lv {EquippedLevel} equipped)", Delta > 0);
            bAnyDifference = true;
        }

        if (HoveredRarity != EquippedRarity)
            bAnyDifference = true;

        // What the equipped one is giving you right now, which on armour is the
        // only thing that differs at all.
        const UItemRuntimeFragment_Rarity EquippedRarityFrag = Equipped.GetRuntimeFragment_Rarity();
        if (EquippedRarityFrag != nullptr && !EquippedRarityFrag.RarityEffects.IsEmpty())
        {
            for (const FPassiveEffect& Effect : EquippedRarityFrag.RarityEffects)
            {
                const FString EffectText = Effect.GetLocalizedText().ToString();
                const bool bPositive = Effect.IsPositive();
                AddRow(Tooltip, f"  equipped: {EffectText}", bPositive);
            }

            bAnyDifference = true;
        }

        // Said out loud rather than left as a bare "Equipped: ..." header,
        // which on its own reads as the comparison having failed.
        if (!bAnyDifference)
            AddRow(Tooltip, "Nothing to choose between them", true);

        // The list and its spacer are collapsed by SetUserData unless the item
        // had gameplay effects of its own, so an item whose only attribute rows
        // are these ones would otherwise add them to something invisible.
        Tooltip.ListView_Attributes.SetVisibility(ESlateVisibility::HitTestInvisible);
        if (Tooltip.Spacer_Attributes != nullptr)
            Tooltip.Spacer_Attributes.SetVisibility(ESlateVisibility::HitTestInvisible);

        // SetUserData invalidates at the end of its own work, which is before
        // this ran, so the rows added above need their own.
        Tooltip.InvalidateLayoutAndVolatility();
    }

    // One attribute row. bIsPositive is what the game's own row widget keys its
    // downward arrow off, so a downgrade is marked the way a negative gameplay
    // effect is. Never the large font: that belongs to an item's own headline
    // attribute, and a comparison is a footnote to it.
    void AddRow(UItemTooltipWidget Tooltip, const FString& Text, bool bIsPositive)
    {
        UTooltipAttributeInfo Row = UTooltipAttributeInfo();
        Row.AttributeName = FText::FromString(Text);
        Row.bIsPositive = bIsPositive;
        Row.bUseLargeFont = false;
        Row.Duration = 0.0f;

        Tooltip.ListView_Attributes.AddItem(Row);
    }

    //=========================================================================
    // Shared
    //=========================================================================

    // Name plus rarity, for the one-line header. The name alone turned out to
    // be blank on some items - UItemStack::GetDisplayName falls back to the
    // definition's DisplayName, which armour does not always fill in - so the
    // rarity is always there to carry the line.
    FString DescribeItem(const UItemStack ItemStack)
    {
        const FString RarityName = GetRarityName(ItemStack.GetItemRarity());
        const FString Name = ItemStack.GetDisplayName().ToString();
        if (Name.IsEmpty())
            return RarityName;

        return f"{Name} ({RarityName})";
    }

    // An item's level, or 0 for something that has no level at all - which
    // includes a fair amount of armour, and is why the rows presentation has so
    // little to say about robes.
    int GetEquipmentLevel(const UItemStack ItemStack)
    {
        const UItemRuntimeFragment_Equipment EquipmentRuntimeFrag = ItemStack.GetRuntimeFragment_Equipment();
        if (EquipmentRuntimeFrag == nullptr)
            return 0;

        return EquipmentRuntimeFrag.ItemLevel;
    }

    // Average damage per second at this item's level, the same figure the
    // tooltip prints as "{N} Damage", or 0 for anything that does no damage -
    // a hat, say, which has no action sequence to be damaging with.
    int GetAverageDamage(const UItemStack ItemStack, int ItemLevel)
    {
        if (ItemLevel <= 0)
            return 0;

        const FGameplayTag ActionSequenceType = ItemStack.GetActionSequenceType();
        if (!ActionSequenceType.IsValid())
            return 0;

        return Math::RoundToInt(UActionSettings.DefaultObject.GetAverageDamagePerSecond(ItemLevel, ActionSequenceType));
    }

    // The rarity's name. Written out here rather than looked up because the
    // game has no rarity-to-text binding - it draws rarity as a row of stars
    // (URarityStarsWidget, one star per enum value) and never as a word.
    FString GetRarityName(EItemRarity Rarity)
    {
        if (Rarity == EItemRarity::Legendary)
            return "Legendary";
        if (Rarity == EItemRarity::Epic)
            return "Epic";
        if (Rarity == EItemRarity::Rare)
            return "Rare";
        return "Common";
    }
}

/**
 * Owns the second tooltip box: builds it once, keeps it filled with the right
 * item, and keeps it beside the real tooltip.
 *
 * A subsystem rather than something the hook does inline because the box has to
 * be positioned from a tick. A widget's cached geometry is zero until it has
 * been painted, so the real tooltip's position is simply not knowable at the
 * moment the hook runs, and the tooltip also moves - the anchor re-places it as
 * the cursor crosses from one slot to the next.
 */
class UEquipCompareSubsystem : UScriptWorldSubsystem
{
    // The anchor whose tooltip is currently being tracked. Kept because
    // UMenuAnchor::IsOpen is the only honest answer to "is that tooltip still
    // on screen": UTooltipAnchor::OnUnhovered closes the popup without telling
    // anyone.
    UPROPERTY()
    private UTooltipAnchor WatchedAnchor;

    UPROPERTY()
    private UItemTooltipWidget WatchedTooltip;

    // The clone. Built once from the first tooltip's own blueprint class and
    // then reused - rebuilding it per hover would mean a widget construction
    // every time the cursor crossed a slot.
    UPROPERTY()
    private UItemTooltipWidget CompareWidget;

    // What the clone is currently showing, so SetUserData - which rebuilds
    // every list in the tooltip - only runs when the answer changes rather than
    // every frame.
    UPROPERTY()
    private UItemStack AppliedEquipped;

    // What it *should* be showing, decided by the hook.
    UPROPERTY()
    private UItemStack WantedEquipped;

    private bool bCompareShown = false;

    // Set once the self-healing step below has had to activate the clone, so
    // it is only done once and only if it was needed. See FillBox.
    private bool bActivatedClone = false;

    // What the last hover came to, branch by branch, for the settings menu and
    // the log. Every path through this feature writes one, including the paths
    // that do nothing, because "the box didn't appear" has a dozen causes that
    // look identical from the outside and guessing between them has already
    // cost a round trip.
    private FString Status = "nothing hovered yet";

    // Whether the current hover has reached an answer worth keeping. The
    // waiting states - the tooltip delay has not elapsed, the tooltip has not
    // been painted - are true but fleeting, and the cursor leaving an item puts
    // the feature straight back into one of them. Without this the reading in
    // the settings menu would always be "tooltip is not open", which is the one
    // thing nobody needs to be told.
    private bool bStatusSettled = false;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        if (!ShouldShowBox())
        {
            HideBox();
            return;
        }

        if (!EnsureBox())
        {
            HideBox();
            return;
        }

        // Position before showing, not after: until the real tooltip has been
        // painted there is nothing to measure from, and a box made visible
        // before then would sit in the corner of the screen.
        if (!PositionBox())
        {
            HideBox();
            return;
        }

        FillBox();
    }

    /**
     * Called from UTooltipAnchor once a tooltip has been populated. Decides
     * what, if anything, the second box should hold and leaves the rest to the
     * tick - or, in rows mode, does the whole job here and now.
     */
    void OnTooltipPopulated(UTooltipAnchor Anchor, UTooltipWidget Tooltip, const UObject UserData)
    {
        WatchedAnchor = nullptr;
        WatchedTooltip = nullptr;
        WantedEquipped = nullptr;
        bStatusSettled = false;

        if (!QoLSettings::EquipCompareEnabled.GetBool())
        {
            SetStatus("switched off");
            return;
        }

        UItemTooltipWidget ItemTooltip = Cast<UItemTooltipWidget>(Tooltip);
        if (ItemTooltip == nullptr)
        {
            SetStatus("hovered something whose tooltip is not an item tooltip");
            return;
        }

        if (ItemTooltip.ListView_Attributes == nullptr)
        {
            SetStatus("item tooltip has no attribute list");
            return;
        }

        // A UItemDefinition rather than a UItemStack means the tooltip is
        // standing in for a recipe output or a crafting ingredient, not an item
        // that exists. There is nothing to compare: a recipe has no rarity roll
        // and no item level.
        const UItemStack Hovered = Cast<UItemStack>(UserData);
        if (Hovered == nullptr)
        {
            SetStatus("hovered a recipe or ingredient, not an item that exists");
            return;
        }

        const FString HoveredName = EquipCompare::DescribeItem(Hovered);

        UItemStack Equipped = FindCounterpartAndExplain(ItemTooltip, Hovered, HoveredName);
        if (Equipped == nullptr)
            return;

        const FString EquippedName = EquipCompare::DescribeItem(Equipped);

        if (!QoLSettings::EquipCompareSideBySide.GetBool())
        {
            EquipCompare::AddComparisonRows(ItemTooltip, Hovered, Equipped);
            SetStatus(f"{HoveredName} vs {EquippedName}: rows added to the tooltip");
            return;
        }

        WatchedAnchor = Anchor;
        WatchedTooltip = ItemTooltip;
        WantedEquipped = Equipped;
        SetTransientStatus(f"{HoveredName} vs {EquippedName}: box wanted, waiting for the tooltip to be drawn");
    }

    /**
     * EquipCompare::FindEquippedCounterpart, with a reason recorded for each
     * way it can come back empty.
     *
     * Deliberately a second copy of the walk rather than a flag on the shared
     * one: the shared version is the thing the rows presentation calls and has
     * no business knowing about diagnostics, and the branches here are the
     * whole point of the diagnostic.
     */
    private UItemStack FindCounterpartAndExplain(UItemTooltipWidget Tooltip, const UItemStack Hovered, const FString& HoveredName)
    {
        const UItemDefinition ItemDefinition = Hovered.GetItemDefinition();
        if (ItemDefinition == nullptr)
        {
            SetStatus(f"{HoveredName}: no item definition");
            return nullptr;
        }

        const UItemFragment_Equipment EquipmentFrag = ItemDefinition.GetFragment_Equipment();
        if (EquipmentFrag == nullptr)
        {
            SetStatus(f"{HoveredName}: not equipment (no UItemFragment_Equipment)");
            return nullptr;
        }

        if (!EquipmentFrag.EquipsToSlot.IsValid())
        {
            SetStatus(f"{HoveredName}: equipment with no slot tag");
            return nullptr;
        }

        const FName SlotName = EquipmentFrag.EquipsToSlot.GetTagName();

        if (EquipmentFrag.EquipsToSlot == GameplayTags::EquipmentSlot_Familiar)
        {
            SetStatus(f"{HoveredName}: familiar, deliberately not compared");
            return nullptr;
        }

        APlayerCharacter Player = Game::GetLocalPlayer();
        if (Player == nullptr)
        {
            SetStatus(f"{HoveredName}: no local player");
            return nullptr;
        }

        UEquipmentComponent EquipmentComp = UEquipmentComponent::Get(Player);
        if (EquipmentComp == nullptr)
        {
            SetStatus(f"{HoveredName}: player has no equipment component");
            return nullptr;
        }

        UHercEquipmentInstance EquipmentInstance = EquipCompare::FindEquipmentInSlot(EquipmentComp, EquipmentFrag.EquipsToSlot);
        if (EquipmentInstance == nullptr)
        {
            SetStatus(f"{HoveredName}: nothing equipped in slot {SlotName}");
            return nullptr;
        }

        UItemStack Equipped = EquipmentInstance.GetItemStack();
        if (!IsValid(Equipped) || Equipped.GetItemDefinition() == nullptr)
        {
            SetStatus(f"{HoveredName}: slot {SlotName} holds an item with no definition");
            return nullptr;
        }

        if (Equipped == Hovered)
        {
            // Worth saying on the tooltip rather than only in the diagnostic.
            // Nothing else marks an equipped item as equipped once you are
            // looking at its tooltip, and "no comparison appeared" otherwise
            // reads as the feature having failed.
            EquipCompare::AddRow(Tooltip, "You have this equipped", true);
            Tooltip.ListView_Attributes.SetVisibility(ESlateVisibility::HitTestInvisible);
            if (Tooltip.Spacer_Attributes != nullptr)
                Tooltip.Spacer_Attributes.SetVisibility(ESlateVisibility::HitTestInvisible);
            Tooltip.InvalidateLayoutAndVolatility();

            SetStatus(f"{HoveredName}: this is the item you have on, nothing to compare");
            return nullptr;
        }

        return Equipped;
    }

    // Whether there is a tooltip on screen with something to compare against.
    // The anchor is asked rather than the widget because a closed popup leaves
    // its widget alive and perfectly valid, just unmounted.
    private bool ShouldShowBox()
    {
        if (!QoLSettings::EquipCompareEnabled.GetBool() || !QoLSettings::EquipCompareSideBySide.GetBool())
            return false;

        if (!IsValid(WatchedTooltip) || !IsValid(WantedEquipped))
            return false;

        if (!IsValid(WatchedAnchor))
            return false;

        if (!WatchedAnchor.IsOpen())
        {
            // Normal between the hover and the tooltip delay elapsing, and
            // again once the cursor leaves. Only worth saying while a box is
            // actually wanted, which is why it sits after the checks above.
            SetTransientStatus("tooltip is not open (yet)");
            return false;
        }

        return true;
    }

    /**
     * Builds the clone on first use.
     *
     * The class comes from the live tooltip rather than being named, because
     * the tooltip is a widget blueprint and script cannot name one: UCLASS
     * UItemTooltipWidget is abstract and the concrete class only exists as an
     * asset. GetClass() on the widget the anchor just handed us is that asset.
     *
     * InputConfig is forced to Game before the widget goes anywhere near the
     * viewport. UHercActivatableWidget carries an input mode and back-action
     * handlers, and CommonUI consults them for any activatable it knows about -
     * a tooltip has no business moving the player in or out of menu input, and
     * Game is the value that means "leave it alone".
     */
    private bool EnsureBox()
    {
        if (IsValid(CompareWidget))
            return true;

        if (!IsValid(WatchedTooltip))
            return false;

        APlayerController PC = WatchedTooltip.GetOwningPlayer();
        if (PC == nullptr)
        {
            SetStatus("clone: tooltip has no owning player");
            return false;
        }

        UUserWidget Created = WidgetBlueprint::CreateWidget(WatchedTooltip.GetClass(), PC);
        if (Created == nullptr)
        {
            SetStatus("clone: CreateWidget returned nothing");
            return false;
        }

        CompareWidget = Cast<UItemTooltipWidget>(Created);
        if (CompareWidget == nullptr)
        {
            SetStatus("clone: built, but it is not a UItemTooltipWidget");
            return false;
        }

        CompareWidget.InputConfig = EHercWidgetInputMode::Game;
        CompareWidget.ExtraBackHandlers.Empty();
        CompareWidget.AddToViewport(EquipCompare::CompareZOrder);
        CompareWidget.SetVisibility(ESlateVisibility::Collapsed);

        AppliedEquipped = nullptr;
        bCompareShown = false;
        bActivatedClone = false;
        return true;
    }

    /**
     * Puts the box beside the real tooltip, flipping to its left when there is
     * no room on the right. False means "not yet" - the real tooltip has not
     * been painted, so there is nothing to measure from.
     *
     * AddToViewport plus SetPadding is the game's own way of placing a
     * viewport widget by hand - UGrabbedItemWidget does exactly this to follow
     * the cursor - and Slate::LocalToViewport is how it gets from a widget's
     * own geometry to the coordinates SetPadding wants. The two large negative
     * margins are that widget's trick too: they keep the box from being
     * stretched by the fullscreen slot it is sitting in.
     */
    private bool PositionBox()
    {
        const FGeometry TooltipGeometry = WatchedTooltip.GetCachedGeometry();
        const FVector2D TooltipSize = TooltipGeometry.GetLocalSize();

        if (TooltipSize.X <= 0.0f)
        {
            SetTransientStatus("the tooltip has not been drawn yet, so there is nothing to measure from");
            return false;
        }

        const FVector2D BoxSize = MeasureBox();
        const bool bSizeKnown = BoxSize.X > 0.0f;

        // Measured off screen for one frame. Placing the box to the *left* of
        // the tooltip needs its width, and a widget has no width until it has
        // been laid out at least once - so the first frame parks it far off the
        // left edge, where it lays out and is measured without ever being seen,
        // and the frame after that puts it where it belongs. Hiding it instead
        // would not do: a hidden widget is still arranged, but relying on that
        // to produce a size is one more thing that can quietly be false.
        if (!bSizeKnown)
        {
            CompareWidget.SetPadding(FMargin(EquipCompare::OffScreenX, 0, -4000, -4000));
            SetTransientStatus("measuring the box off screen");
            return true;
        }

        // The left is the preferred side: the inventory opens against the right
        // edge of the screen, so the room is on the left, and a box put to the
        // right of a tooltip that is already near the edge has nowhere to go.
        FVector2D LeftPixel;
        FVector2D LeftViewport;
        Slate::LocalToViewport(TooltipGeometry, FVector2D(0, 0), LeftPixel, LeftViewport);

        FVector2D Target = LeftViewport;
        Target.X -= BoxSize.X + EquipCompare::BoxGap;
        bool bOnLeft = true;

        if (Target.X < 0.0f)
        {
            // Not enough room on the left after all - a tooltip against the
            // left edge of the screen, which happens at a workstation.
            FVector2D RightPixel;
            FVector2D RightViewport;
            Slate::LocalToViewport(TooltipGeometry, FVector2D(TooltipSize.X, 0), RightPixel, RightViewport);

            Target = RightViewport;
            Target.X += EquipCompare::BoxGap;
            bOnLeft = false;
        }

        // Nudged back on screen rather than left hanging off the bottom, which
        // a tall box beside a tooltip low in the inventory would otherwise do.
        const float32 ViewportScale = WidgetLayout::GetViewportScale();
        const FVector2D ViewportPixels = WidgetLayout::GetViewportSize();
        const float InverseScale = ViewportScale > 0.0f ? 1.0f / ViewportScale : 1.0f;
        const float ViewportHeight = float(ViewportPixels.Y) * InverseScale;

        if (BoxSize.Y > 0.0f && float(Target.Y) + float(BoxSize.Y) > ViewportHeight)
            Target.Y = ViewportHeight - BoxSize.Y;

        if (Target.Y < 0.0f)
            Target.Y = 0.0f;

        // The two large negative insets are UGrabbedItemWidget's trick for a
        // viewport widget: AddToViewport anchors to all four screen edges, so
        // these four numbers are insets, and leaving the right and bottom well
        // past the edge stops the slot squeezing the box.
        CompareWidget.SetPadding(FMargin(float(Target.X), float(Target.Y), -4000, -4000));

        const int PosX = Math::RoundToInt(Target.X);
        const int PosY = Math::RoundToInt(Target.Y);
        const int BoxW = Math::RoundToInt(BoxSize.X);
        const int BoxH = Math::RoundToInt(BoxSize.Y);
        const FString Side = bOnLeft ? "left" : "right";
        SetStatus(f"box {BoxW}x{BoxH} at {PosX},{PosY}, on the {Side} of the tooltip, visibility {DescribeVisibility()}");
        return true;
    }

    /**
     * How big the box actually is.
     *
     * Not the widget's own geometry or desired size, both of which lie here.
     * AddToViewport anchors a widget to all four screen edges, so its geometry
     * is the size of the viewport whatever is drawn in it; and its desired size
     * comes back 0 for the whole time it is in that slot, which is what made
     * the first attempt at an edge check useless (it read "0x0" in game while
     * the box was plainly on screen). The bordered frame inside it is sized to
     * its contents, so that is the thing to measure - the same Border the
     * tooltip restyles per rarity.
     */
    private FVector2D MeasureBox() const
    {
        if (!IsValid(CompareWidget) || CompareWidget.Border == nullptr)
            return FVector2D(0, 0);

        const FVector2D FromGeometry = CompareWidget.Border.GetCachedGeometry().GetLocalSize();
        if (FromGeometry.X > 0.0f)
            return FromGeometry;

        return CompareWidget.Border.GetDesiredSize();
    }

    // Fills the clone, titles it so the two boxes can be told apart, and shows
    // it. Only re-filled when the item has changed: SetUserData rebuilds every
    // list in the tooltip, which is not a per-frame job.
    private void FillBox()
    {
        if (AppliedEquipped != WantedEquipped)
        {
            CompareWidget.SetUserData(WantedEquipped);

            // The game's own title, prefixed. Without this the two boxes are
            // identical in form and the player has to work out which is which
            // from the contents.
            if (CompareWidget.Text_Title != nullptr)
            {
                const FString EquippedName = EquipCompare::DescribeItem(WantedEquipped);
                CompareWidget.Text_Title.SetText(FText::FromString(f"Equipped: {EquippedName}"));
            }

            AppliedEquipped = WantedEquipped;
        }

        // HitTestInvisible, not Visible: the box sits next to the item the
        // cursor is on, and a hoverable box there would fight the hover that
        // opened it. Set every tick rather than once, because CommonUI can
        // collapse an activatable widget behind our back.
        CompareWidget.SetVisibility(ESlateVisibility::HitTestInvisible);
        bCompareShown = true;

        // Self-healing, and the reason this isn't activated up front. A
        // UCommonActivatableWidget whose blueprint ties visibility to
        // activation will refuse to stay shown, and activation is the only
        // thing that fixes it - but activating one that doesn't need it
        // registers an input config and back handlers for no reason. So: ask
        // for visible, read back what stuck, and only activate if something
        // overrode us.
        if (!bActivatedClone && CompareWidget.GetVisibility() != ESlateVisibility::HitTestInvisible)
        {
            CompareWidget.ActivateWidget();
            CompareWidget.SetVisibility(ESlateVisibility::HitTestInvisible);
            bActivatedClone = true;
            LogLine("the clone would not stay visible, so it has been activated - this is expected to be a one-off");
        }
    }

    private void HideBox()
    {
        if (!bCompareShown)
            return;

        if (IsValid(CompareWidget))
            CompareWidget.SetVisibility(ESlateVisibility::Collapsed);

        bCompareShown = false;
    }

    private FString DescribeVisibility() const
    {
        if (!IsValid(CompareWidget))
            return "no box";

        const ESlateVisibility Visibility = CompareWidget.GetVisibility();
        if (Visibility == ESlateVisibility::Collapsed)
            return "collapsed";
        if (Visibility == ESlateVisibility::Hidden)
            return "hidden";
        if (Visibility == ESlateVisibility::Visible)
            return "visible";
        if (Visibility == ESlateVisibility::HitTestInvisible)
            return "shown";
        return "shown (self)";
    }

    // Recorded rather than logged every tick: the positioning status changes
    // every frame the tooltip moves, and a line per frame would bury the ones
    // that matter. The settings menu reads the current value live; the log gets
    // it only when it changes.
    private void SetStatus(const FString& NewStatus)
    {
        bStatusSettled = true;
        WriteStatus(NewStatus);
    }

    // A state that is true right now but will stop being true on its own.
    // Written only while this hover has not reached a real answer yet, so it
    // can report "still waiting" without erasing "here is where the box went".
    private void SetTransientStatus(const FString& NewStatus)
    {
        if (bStatusSettled)
            return;

        WriteStatus(NewStatus);
    }

    private void WriteStatus(const FString& NewStatus)
    {
        if (Status == NewStatus)
            return;

        Status = NewStatus;
        QoLSettings::EquipCompareLastResult.SetString(NewStatus);

        if (QoLSettings::EquipCompareDebug.GetBool())
            LogLine(NewStatus);
    }

    FString GetDiagnostic() const
    {
        return Status;
    }

    // Log-only: on-screen debug text is compiled out of this Shipping build.
    private void LogLine(const FString& Message)
    {
        System::PrintString(f"[WitchspireQoL] Equipment comparison: {Message}", false, true);
    }
}

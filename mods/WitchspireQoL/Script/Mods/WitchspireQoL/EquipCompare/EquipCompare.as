/**
 * Equipment comparison: hovering a piece of equipment shows what you have on in
 * that slot, so you can tell an upgrade from a sidegrade without hovering twice
 * and remembering numbers.
 *
 * There can be more than one answer - two rings, two trinkets, the spells in
 * each weapon you carry - in which case each gets a box of its own. What counts
 * as a counterpart is decided in CollectCounterparts.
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
 * so there is no way inside it either. The clones therefore go in the viewport
 * and are positioned against the real tooltip's cached geometry every tick,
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

    // Two is the most any equipment slot needs. The third is for spell gems and
    // sigils, which are compared across every weapon carried.
    const int MaxBoxes = 3;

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
     * Everything worn in a slot, following the numbered sub-slots that rings and
     * trinkets are really worn in: an item says it equips to EquipmentSlot.Ring
     * but sits in .Ring.1 or .Ring.2 (UInventoryWidget::
     * TransferToEquipmentInventory is where the game expands the one into the
     * other). Both are returned, since either could be the one to replace.
     */
    void CollectWorn(UEquipmentComponent EquipmentComp, const FGameplayTag& Slot, TArray<UItemStack>& OutStacks)
    {
        if (Slot == GameplayTags::EquipmentSlot_Ring)
        {
            AddWorn(EquipmentComp, GameplayTags::EquipmentSlot_Ring_1, OutStacks);
            AddWorn(EquipmentComp, GameplayTags::EquipmentSlot_Ring_2, OutStacks);
        }
        else if (Slot == GameplayTags::EquipmentSlot_Trinket)
        {
            AddWorn(EquipmentComp, GameplayTags::EquipmentSlot_Trinket_1, OutStacks);
            AddWorn(EquipmentComp, GameplayTags::EquipmentSlot_Trinket_2, OutStacks);
        }
        else
        {
            AddWorn(EquipmentComp, Slot, OutStacks);
        }
    }

    void AddWorn(UEquipmentComponent EquipmentComp, const FGameplayTag& Slot, TArray<UItemStack>& OutStacks)
    {
        UHercEquipmentInstance Instance = EquipmentComp.GetEquipmentAtSlot(Slot);
        if (Instance != nullptr)
            AddReadable(Instance.GetItemStack(), OutStacks);
    }

    void AddReadable(UItemStack Stack, TArray<UItemStack>& OutStacks)
    {
        if (IsValid(Stack) && Stack.GetItemDefinition() != nullptr)
            OutStacks.AddUnique(Stack);
    }

    // What is in the player's hand, then the rest of the hotbar in order.
    void CollectHandItems(APlayerCharacter Player, UEquipmentComponent EquipmentComp, TArray<UItemStack>& OutStacks)
    {
        AddWorn(EquipmentComp, GameplayTags::EquipmentSlot_Hand, OutStacks);

        if (Player.HotbarComp == nullptr || Player.InventoryComp == nullptr)
            return;

        for (int Slot = 0; Slot < Player.HotbarComp.GetSlotCount(); Slot++)
            AddReadable(Player.InventoryComp.GetItemStackAtSlot(Slot), OutStacks);
    }

    /**
     * Whether two things that both go in the hand are the same sort of thing.
     *
     * The hand slot takes anything that can be held - weapons, tools, food,
     * seeds - so sharing it means nothing by itself, which is how seeds came to
     * be compared with wands. Weapons compare with weapons, and anything else
     * only with its own category, provided it does something when swung: that
     * keeps tools and leaves out food, scrolls and seeds.
     */
    bool AreHandItemsComparable(const UItemStack A, const UItemStack B)
    {
        const bool bWeaponA = IsAnyWeapon(A);
        const bool bWeaponB = IsAnyWeapon(B);
        if (bWeaponA || bWeaponB)
            return bWeaponA && bWeaponB;

        const FGameplayTag Action = A.GetActionSequenceType();
        const FGameplayTag Category = A.GetItemDefinition().DisplayCategory;
        return Action.IsValid() && Action == B.GetActionSequenceType()
            && Category.IsValid() && Category == B.GetItemDefinition().DisplayCategory;
    }

    // Both tests are needed. Only weapons that take spell gems have the weapon
    // fragment - most named wands and spellblades don't. The categories are the
    // ones the game's own UItemStack IsWeapon looks for, which can't be called
    // here because it won't take a const item.
    bool IsAnyWeapon(const UItemStack Stack)
    {
        if (Stack.GetRuntimeFragment_Weapon() != nullptr)
            return true;

        const FGameplayTagContainer Categories = Stack.GetItemDefinition().Categories;
        return Categories.HasTagExact(GameplayTags::EntityCategories_Item_Weapon_Wand)
            || Categories.HasTagExact(GameplayTags::EntityCategories_Item_Weapon_Spellblade)
            || Categories.HasTagExact(GameplayTags::EntityCategories_Item_Weapon_Staff);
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

        ShowRows(Tooltip);
    }

    // The same for a spell in a weapon, which has a level, a rarity and sigils
    // but nothing that adds up to a better-or-worse figure.
    void AddSpellRows(UItemTooltipWidget Tooltip, const FCompareTarget& Target)
    {
        const FString RarityName = GetRarityName(Target.Spell.Rarity);
        AddRow(Tooltip, f"{Target.Title} ({RarityName}, Lv {Target.Spell.Level})", true);

        for (const FSigilInstance& Sigil : Target.Spell.Sigils)
        {
            const UItemDefinition SigilItem = Sigil.SigilItemTag.IsValid() ? ItemUtils::GetItemDefinitionFromSigil(Sigil) : nullptr;
            if (SigilItem == nullptr)
                continue;

            const FString SigilName = SigilItem.DisplayName.ToString();
            AddRow(Tooltip, f"  sigil: {SigilName}", true);
        }

        ShowRows(Tooltip);
    }

    // The list and its spacer are collapsed by SetUserData unless the item had
    // gameplay effects of its own, and it invalidates before these rows exist.
    void ShowRows(UItemTooltipWidget Tooltip)
    {
        Tooltip.ListView_Attributes.SetVisibility(ESlateVisibility::HitTestInvisible);
        if (Tooltip.Spacer_Attributes != nullptr)
            Tooltip.Spacer_Attributes.SetVisibility(ESlateVisibility::HitTestInvisible);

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
 * One thing to compare the hovered item with: either an item the player has on,
 * or a spell set into a weapon. A spell in a weapon is not an item stack - the
 * gem is used up when it goes in - so it is carried as the spell itself.
 */
USTRUCT()
struct FCompareTarget
{
    UPROPERTY()
    UItemStack Stack = nullptr;

    UPROPERTY()
    bool bIsSpell = false;

    UPROPERTY()
    FSpellInstance Spell;

    UPROPERTY()
    FString Title;
};

// One extra tooltip on screen. Built once from the first tooltip's own
// blueprint class and reused, rather than constructed afresh on every hover.
USTRUCT()
struct FCompareBox
{
    UPROPERTY()
    UItemTooltipWidget Widget = nullptr;

    UPROPERTY()
    bool bFilled = false;

    UPROPERTY()
    bool bShown = false;

    // Set once FillBox has had to activate the widget to keep it visible.
    UPROPERTY()
    bool bActivated = false;
};

/**
 * Owns the extra tooltip boxes: builds them, keeps them filled with the right
 * items, and keeps them beside the real tooltip.
 *
 * A subsystem rather than something the hook does inline because the boxes have
 * to be positioned from a tick. A widget's cached geometry is zero until it has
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

    // What the current hover is being compared with, and the boxes showing it,
    // index for index. There can be more boxes than targets.
    UPROPERTY()
    private TArray<FCompareTarget> Targets;

    UPROPERTY()
    private TArray<FCompareBox> Boxes;

    // What the last hover came to, branch by branch, for the settings menu and
    // the log. Every path through this feature writes one, including the paths
    // that do nothing, because "the box didn't appear" has a dozen causes that
    // look identical from the outside.
    private FString Status = "nothing hovered yet";

    // Whether the current hover has reached an answer worth keeping. The
    // waiting states are true but fleeting, and the cursor leaving an item puts
    // the feature straight back into one of them.
    private bool bStatusSettled = false;

    // How many boxes the last "showing" status said were on screen.
    private int ReportedPlaced = 0;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        // Every path out of here that shows nothing has to hide what was up.
        if (!ShouldShowBoxes() || !EnsureBoxes())
        {
            HideBoxesFrom(0);
            return;
        }

        // Position before showing, not after: until the real tooltip has been
        // painted there is nothing to measure from, and a box made visible
        // before then would sit in the corner of the screen.
        if (!PositionBoxes())
        {
            HideBoxesFrom(0);
            return;
        }

        for (int Index = 0; Index < Targets.Num(); Index++)
            FillBox(Index);

        HideBoxesFrom(Targets.Num());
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
        Targets.Empty();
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

        CollectCounterparts(ItemTooltip, Hovered, HoveredName);
        if (Targets.IsEmpty())
            return;

        const int Count = Targets.Num();

        if (!QoLSettings::EquipCompareSideBySide.GetBool())
        {
            for (const FCompareTarget& Target : Targets)
            {
                if (Target.bIsSpell)
                    EquipCompare::AddSpellRows(ItemTooltip, Target);
                else
                    EquipCompare::AddComparisonRows(ItemTooltip, Hovered, Target.Stack);
            }

            SetStatus(f"{HoveredName}: compared with {Count} item(s), as rows in the tooltip");
            return;
        }

        for (int Index = 0; Index < Boxes.Num(); Index++)
            Boxes[Index].bFilled = false;

        WatchedAnchor = Anchor;
        WatchedTooltip = ItemTooltip;
        SetTransientStatus(f"{HoveredName}: {Count} box(es) wanted, waiting for the tooltip to be drawn");
    }

    /**
     * Fills Targets with whatever the hovered item should be compared with,
     * recording a reason for each way there can be nothing.
     *
     * The slot comes from the hovered item's own UItemFragment_Equipment rather
     * than from UEquipmentComponent::FindEquipmentSlotFromItemStack, which
     * answers the different question of where this stack is equipped right now
     * - null for the one case that matters, an item sitting in a bag.
     */
    private void CollectCounterparts(UItemTooltipWidget Tooltip, const UItemStack Hovered, const FString& HoveredName)
    {
        const UItemDefinition ItemDefinition = Hovered.GetItemDefinition();
        if (ItemDefinition == nullptr)
        {
            SetStatus(f"{HoveredName}: no item definition");
            return;
        }

        APlayerCharacter Player = Game::GetLocalPlayer();
        UEquipmentComponent EquipmentComp = Player != nullptr ? UEquipmentComponent::Get(Player) : nullptr;
        if (EquipmentComp == nullptr)
        {
            SetStatus(f"{HoveredName}: no local player, or one with no equipment component");
            return;
        }

        const UItemFragment_Spell SpellFrag = ItemDefinition.GetFragment(UItemFragment_Spell);
        if (SpellFrag != nullptr || ItemDefinition.GetFragment(UItemFragment_Sigil) != nullptr)
        {
            CollectSpells(Player, EquipmentComp, SpellFrag);
            if (Targets.IsEmpty())
            {
                const FString Wanted = SpellFrag != nullptr ? "a spell in that slot" : "a spell with sigil slots";
                SetStatus(f"{HoveredName}: no weapon in your hand or hotbar has {Wanted}");
            }
            return;
        }

        const UItemFragment_Equipment EquipmentFrag = ItemDefinition.GetFragment_Equipment();
        if (EquipmentFrag == nullptr || !EquipmentFrag.EquipsToSlot.IsValid())
        {
            SetStatus(f"{HoveredName}: not equipment");
            return;
        }

        const FName SlotName = EquipmentFrag.EquipsToSlot.GetTagName();

        if (EquipmentFrag.EquipsToSlot == GameplayTags::EquipmentSlot_Familiar)
        {
            SetStatus(f"{HoveredName}: familiar, deliberately not compared");
            return;
        }

        TArray<UItemStack> Worn;
        EquipCompare::CollectWorn(EquipmentComp, EquipmentFrag.EquipsToSlot, Worn);

        for (UItemStack Stack : Worn)
        {
            if (Stack != Hovered)
                continue;

            // Nothing else marks an equipped item as equipped once you are
            // looking at its tooltip, and "no comparison appeared" otherwise
            // reads as the feature having failed.
            EquipCompare::AddRow(Tooltip, "You have this equipped", true);
            EquipCompare::ShowRows(Tooltip);
            SetStatus(f"{HoveredName}: this is the item you have on, nothing to compare");
            return;
        }

        if (EquipmentFrag.IsHandEquipment())
        {
            // The first match only, starting with what is actually in hand. A
            // weapon hovered while holding a pickaxe still gets a comparison,
            // from the hotbar.
            TArray<UItemStack> HandItems;
            EquipCompare::CollectHandItems(Player, EquipmentComp, HandItems);

            for (UItemStack Stack : HandItems)
            {
                if (Stack == Hovered || !EquipCompare::AreHandItemsComparable(Hovered, Stack))
                    continue;

                AddStackTarget(Stack, Worn.Contains(Stack) ? "Equipped" : "On your hotbar");
                return;
            }

            SetStatus(f"{HoveredName}: nothing of the same kind in your hand or hotbar");
            return;
        }

        for (UItemStack Stack : Worn)
            AddStackTarget(Stack, "Equipped");

        if (Targets.IsEmpty())
            SetStatus(f"{HoveredName}: nothing equipped in slot {SlotName}");
    }

    private void AddStackTarget(UItemStack Stack, const FString& Prefix)
    {
        const FString ItemName = EquipCompare::DescribeItem(Stack);

        FCompareTarget Target;
        Target.Stack = Stack;
        Target.Title = f"{Prefix}: {ItemName}";
        Targets.Add(Target);
    }

    /**
     * The spells set into the weapons the player is carrying, the one in hand
     * first.
     *
     * A gem only fits the slot its spell is made for, so it is compared with
     * the spell in that slot of each weapon. A sigil - no spell of its own, so
     * HoveredSpell is null - goes into a spell, so it is shown every spell that
     * has room for sigils, each listing the ones it holds.
     */
    private void CollectSpells(APlayerCharacter Player, UEquipmentComponent EquipmentComp, const UItemFragment_Spell HoveredSpell)
    {
        TArray<UItemStack> HandItems;
        EquipCompare::CollectHandItems(Player, EquipmentComp, HandItems);

        for (UItemStack Weapon : HandItems)
        {
            const UItemRuntimeFragment_Weapon WeaponFrag = Weapon.GetRuntimeFragment_Weapon();
            if (WeaponFrag == nullptr)
                continue;

            if (HoveredSpell == nullptr)
            {
                AddSpellTarget(Weapon, WeaponFrag.GetSpellPrimary(), true);
                AddSpellTarget(Weapon, WeaponFrag.GetSpellInvoked(), true);
            }
            else if (HoveredSpell.SpellDefinition.SpellInputType == ESpellInputType::Invoked)
            {
                AddSpellTarget(Weapon, WeaponFrag.GetSpellInvoked(), false);
            }
            else
            {
                AddSpellTarget(Weapon, WeaponFrag.GetSpellPrimary(), false);
            }
        }
    }

    private void AddSpellTarget(UItemStack Weapon, const FSpellInstance& Spell, bool bNeedsSigilSlots)
    {
        if (Targets.Num() >= EquipCompare::MaxBoxes || !Spell.SpellItemTag.IsValid() || !Spell.IsValid())
            return;

        // A spell has as many sigil slots as its rarity is above Common.
        if (bNeedsSigilSlots && int(Spell.Rarity) == 0 && Spell.Sigils.IsEmpty())
            return;

        const UItemDefinition SpellItem = ItemUtils::GetItemDefinitionFromSpell(Spell);
        if (SpellItem == nullptr)
            return;

        const FString SpellName = SpellItem.DisplayName.ToString();
        const FString WeaponName = Weapon.GetDisplayName().ToString();

        FCompareTarget Target;
        Target.bIsSpell = true;
        Target.Spell = Spell;
        Target.Title = WeaponName.IsEmpty() ? f"Imbued: {SpellName}" : f"{WeaponName}: {SpellName}";
        Targets.Add(Target);
    }

    // Whether there is a tooltip on screen with something to compare against.
    // The anchor is asked rather than the widget because a closed popup leaves
    // its widget alive and perfectly valid, just unmounted.
    private bool ShouldShowBoxes()
    {
        if (!QoLSettings::EquipCompareEnabled.GetBool() || !QoLSettings::EquipCompareSideBySide.GetBool())
            return false;

        if (!IsValid(WatchedTooltip) || Targets.IsEmpty())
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

        // Stored, sold or upgraded away while the tooltip was up.
        for (const FCompareTarget& Target : Targets)
        {
            if (!Target.bIsSpell && !IsValid(Target.Stack))
                return false;
        }

        return true;
    }

    /**
     * Builds the boxes on first use, as many as are wanted.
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
    private bool EnsureBoxes()
    {
        while (Boxes.Num() < Targets.Num())
            Boxes.Add(FCompareBox());

        for (int Index = 0; Index < Targets.Num(); Index++)
        {
            if (!IsValid(Boxes[Index].Widget) && !BuildBox(Index))
                return false;
        }

        return true;
    }

    private bool BuildBox(int Index)
    {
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

        UItemTooltipWidget Widget = Cast<UItemTooltipWidget>(Created);
        if (Widget == nullptr)
        {
            SetStatus("clone: built, but it is not a UItemTooltipWidget");
            return false;
        }

        Widget.InputConfig = EHercWidgetInputMode::Game;
        Widget.ExtraBackHandlers.Empty();
        Widget.AddToViewport(EquipCompare::CompareZOrder);
        Widget.SetVisibility(ESlateVisibility::Collapsed);

        FCompareBox Box;
        Box.Widget = Widget;
        Boxes[Index] = Box;
        return true;
    }

    /**
     * Lines the boxes up beside the real tooltip: leftwards from it while there
     * is room, then rightwards, then underneath the last box placed - gem
     * tooltips do not wrap their text, and two of them side by side can be
     * wider than the screen. False means "not yet" - the real tooltip has not
     * been painted, so there is nothing to measure from.
     *
     * The left is the preferred side because the inventory opens against the
     * right edge of the screen.
     *
     * AddToViewport plus SetPadding is the game's own way of placing a
     * viewport widget by hand - UGrabbedItemWidget does exactly this to follow
     * the cursor - and Slate::LocalToViewport is how it gets from a widget's
     * own geometry to the coordinates SetPadding wants.
     */
    private bool PositionBoxes()
    {
        const FGeometry TooltipGeometry = WatchedTooltip.GetCachedGeometry();
        const FVector2D TooltipSize = TooltipGeometry.GetLocalSize();

        if (TooltipSize.X <= 0.0f)
        {
            SetTransientStatus("the tooltip has not been drawn yet, so there is nothing to measure from");
            return false;
        }

        FVector2D UnusedPixel;
        FVector2D LeftEdge;
        FVector2D RightEdge;
        Slate::LocalToViewport(TooltipGeometry, FVector2D(0, 0), UnusedPixel, LeftEdge);
        Slate::LocalToViewport(TooltipGeometry, FVector2D(TooltipSize.X, 0), UnusedPixel, RightEdge);

        const float32 ViewportScale = WidgetLayout::GetViewportScale();
        const FVector2D ViewportPixels = WidgetLayout::GetViewportSize();
        const float InverseScale = ViewportScale > 0.0f ? 1.0f / ViewportScale : 1.0f;
        const float ViewportWidth = float(ViewportPixels.X) * InverseScale;
        const float ViewportHeight = float(ViewportPixels.Y) * InverseScale;

        // The nearest free x on each side, moving outwards as boxes are placed.
        float FreeLeft = float(LeftEdge.X);
        float FreeRight = float(RightEdge.X);

        // The column the last box went into: the edge its boxes line up
        // against, which side of the tooltip that is, and where each box is.
        float ColumnEdge = 0.0f;
        bool bColumnOnLeft = true;
        float ColumnBottom = 0.0f;
        TArray<int> Column;
        TArray<FVector2D> Spots;
        Spots.SetNum(Targets.Num());

        int Placed = 0;
        bool bMeasuring = false;

        for (int Index = 0; Index < Targets.Num(); Index++)
        {
            const FVector2D BoxSize = MeasureBox(Boxes[Index].Widget);
            const float Width = float(BoxSize.X);
            const float Height = float(BoxSize.Y);

            // A widget has no width until it has been laid out once, so its
            // first frame is spent far off the left edge being measured.
            if (Width <= 0.0f)
            {
                PlaceBox(Index, EquipCompare::OffScreenX, 0.0f);
                bMeasuring = true;
                continue;
            }

            const float LeftX = FreeLeft - EquipCompare::BoxGap - Width;
            const float RightX = FreeRight + EquipCompare::BoxGap;
            const bool bFitsLeft = LeftX >= 0.0f;

            // The first box always goes somewhere, even if part of it hangs off.
            if (bFitsLeft || Index == 0 || RightX + Width <= ViewportWidth)
            {
                bColumnOnLeft = bFitsLeft;
                ColumnEdge = bFitsLeft ? FreeLeft - EquipCompare::BoxGap : RightX;

                // Nudged up rather than left hanging off the bottom, which a
                // tall box beside a tooltip low in the inventory would do.
                const float Y = Math::Max(Math::Min(float(LeftEdge.Y), ViewportHeight - Height), 0.0f);
                Spots[Index] = FVector2D(bFitsLeft ? LeftX : RightX, Y);

                if (bFitsLeft)
                    FreeLeft = LeftX;
                else
                    FreeRight = RightX + Width;

                Column.Empty();
                ColumnBottom = Y + Height;
            }
            else
            {
                const float X = bColumnOnLeft ? ColumnEdge - Width : ColumnEdge;
                const float Y = ColumnBottom + EquipCompare::BoxGap;
                const float Overflow = Math::Max(Y + Height - ViewportHeight, 0.0f);
                const bool bFitsAcross = X >= 0.0f && X + Width <= ViewportWidth;

                if (Column.IsEmpty() || !bFitsAcross || Spots[Column[0]].Y < Overflow)
                {
                    PlaceBox(Index, EquipCompare::OffScreenX, 0.0f);
                    continue;
                }

                // Too low for one more, so the whole column moves up.
                for (int Above : Column)
                {
                    Spots[Above].Y -= Overflow;
                    PlaceBox(Above, float(Spots[Above].X), float(Spots[Above].Y));
                }

                Spots[Index] = FVector2D(X, Y - Overflow);
                ColumnBottom = Y - Overflow + Height;

                // Anything placed beside this column has to clear its widest box.
                if (bColumnOnLeft)
                    FreeLeft = Math::Min(FreeLeft, X);
                else
                    FreeRight = Math::Max(FreeRight, X + Width);
            }

            Column.Add(Index);
            PlaceBox(Index, float(Spots[Index].X), float(Spots[Index].Y));
            Placed += 1;
        }

        if (bMeasuring)
        {
            SetTransientStatus("measuring the boxes off screen");
        }
        else if (!bStatusSettled || Placed != ReportedPlaced)
        {
            // Only when it changes: this runs every frame. It can change after
            // the first frame, because a box is measured before it is filled.
            ReportedPlaced = Placed;
            const int Wanted = Targets.Num();
            const FString FirstTitle = Targets[0].Title;
            SetStatus(f"showing {Placed} of {Wanted} box(es), first is '{FirstTitle}'");
        }

        return true;
    }

    // AddToViewport anchors a widget to all four screen edges, so these numbers
    // are insets; the right and bottom ones are left well past the edge to stop
    // the slot squeezing the box.
    private void PlaceBox(int Index, float X, float Y)
    {
        Boxes[Index].Widget.SetPadding(FMargin(X, Y, -4000, -4000));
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
    private FVector2D MeasureBox(UItemTooltipWidget Widget) const
    {
        if (Widget.Border == nullptr)
            return FVector2D(0, 0);

        const FVector2D FromGeometry = Widget.Border.GetCachedGeometry().GetLocalSize();
        if (FromGeometry.X > 0.0f)
            return FromGeometry;

        return Widget.Border.GetDesiredSize();
    }

    // Fills a box, titles it so it can be told from the real tooltip, and shows
    // it. Only once per hover: SetUserData rebuilds every list in the tooltip.
    private void FillBox(int Index)
    {
        UItemTooltipWidget Widget = Boxes[Index].Widget;

        if (!Boxes[Index].bFilled)
        {
            // Marked first, so that an error inside the game's own tooltip code
            // is hit once per hover rather than once per frame.
            Boxes[Index].bFilled = true;

            if (Targets[Index].bIsSpell)
                FillWithSpell(Widget, Targets[Index].Spell);
            else
                Widget.SetUserData(Targets[Index].Stack);

            if (Widget.Text_Title != nullptr)
                Widget.Text_Title.SetText(FText::FromString(Targets[Index].Title));
        }

        // HitTestInvisible, not Visible: the box sits next to the item the
        // cursor is on, and a hoverable box there would fight the hover that
        // opened it. Set every tick rather than once, because CommonUI can
        // collapse an activatable widget behind our back.
        Widget.SetVisibility(ESlateVisibility::HitTestInvisible);
        Boxes[Index].bShown = true;

        // Self-healing, and the reason this isn't activated up front. A
        // UCommonActivatableWidget whose blueprint ties visibility to
        // activation will refuse to stay shown, and activation is the only
        // thing that fixes it - but activating one that doesn't need it
        // registers an input config and back handlers for no reason. So: ask
        // for visible, read back what stuck, and only activate if something
        // overrode us.
        if (!Boxes[Index].bActivated && Widget.GetVisibility() != ESlateVisibility::HitTestInvisible)
        {
            Widget.ActivateWidget();
            Widget.SetVisibility(ESlateVisibility::HitTestInvisible);
            Boxes[Index].bActivated = true;
            LogLine("a box would not stay visible, so it has been activated - this is expected to be a one-off");
        }
    }

    /**
     * Shows a spell that is set into a weapon as if it were still a gem.
     *
     * The game's tooltip can only be given a gem that exists as an item, or a
     * kind of gem - which it draws at level one and default rarity. So it is
     * given the kind, and the parts that depend on this particular spell are
     * then written over the top, the way UItemTooltipWidget::SetUserData and
     * its private AddSpellInput fill them for a real one.
     */
    private void FillWithSpell(UItemTooltipWidget Widget, const FSpellInstance& Spell)
    {
        const UItemDefinition SpellItem = ItemUtils::GetItemDefinitionFromSpell(Spell);
        if (SpellItem == nullptr)
            return;

        Widget.SetUserData(SpellItem);
        Widget.Text_Description.SetText(Spell.GetSpellDefinition().GetLocalizedDescription(Spell.Level));
        Widget.Widget_ItemLevel.SetLevel(Spell.Level);
        Widget.SetRarity(Spell.Rarity);

        Widget.SpellInputList.ClearListItems();
        const bool bHasSigilSlots = int(Spell.Rarity) > 0 || !Spell.Sigils.IsEmpty();
        if (bHasSigilSlots)
        {
            const FTooltipColorConfig Color = Widget.ColorOverridesByRarity.Contains(Spell.Rarity)
                ? Widget.ColorOverridesByRarity[Spell.Rarity]
                : Widget.DefaultColorConfig;

            UTooltipSpellInfo SpellInfo = UTooltipSpellInfo();
            SpellInfo.SpellInstance = Spell;
            SpellInfo.BorderStyle = Color.BorderStyle_Ability;
            SpellInfo.TextColor = Color.Color_BulletPoints;
            SpellInfo.bHideSigilTags = false;
            SpellInfo.bHideHeader = true;
            SpellInfo.bHideDescription = true;
            SpellInfo.Rarity = Spell.Rarity;
            Widget.SpellInputList.AddItem(SpellInfo);
        }

        const ESlateVisibility SigilVisibility = bHasSigilSlots ? ESlateVisibility::HitTestInvisible : ESlateVisibility::Collapsed;
        Widget.SpellInputList.SetVisibility(SigilVisibility);
        Widget.Spacer_SpellInputList.SetVisibility(SigilVisibility);
        Widget.InvalidateLayoutAndVolatility();
    }

    private void HideBoxesFrom(int First)
    {
        for (int Index = First; Index < Boxes.Num(); Index++)
        {
            if (!Boxes[Index].bShown)
                continue;

            if (IsValid(Boxes[Index].Widget))
                Boxes[Index].Widget.SetVisibility(ESlateVisibility::Collapsed);

            Boxes[Index].bShown = false;
        }
    }

    // The settings menu reads the current value live; the log gets it only when
    // it changes.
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

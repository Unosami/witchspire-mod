/**
 * Passive Skill Effects: the shared maths, lookups and UI text behind the mod.
 *
 * In the base game a player skill is only a gate - it unlocks Luminaries and
 * does nothing on its own. This mod gives every skill a passive effect that
 * grows with its level. Most of them are gameplay effects on an attribute the
 * game already has (see PassiveSkillGameplayEffects.as, applied by
 * PassiveSkillsSubsystem.as); the rest need code at the point of use, because
 * there is no attribute to hang them off:
 *
 *   - Farming's extra harvests, which need several independent rolls rather
 *     than the game's single double-drop roll.
 *   - Endurance's sprint speed, because sprint speed is the script constant
 *     MovementSettings::Sprint::HorizontalSpeed, not an attribute.
 *   - Witchcraft's crafting speed, because UWorkerAttributeSet has a speed
 *     attribute for crafting, cooking and alchemy but none for witchcraft.
 *   - Logging and Mining when a sickle or pickaxe is swung at something that
 *     isn't a resource node. The attributes behind those two skills are keyed
 *     by what is being hit, not by what it is being hit with, so a sickle used
 *     as a weapon gets nothing from them without a hand in the damage
 *     calculation.
 *
 * It also writes the explanatory text for three places in the UI: the skill
 * lists in both character menus, the attribute lists next to them, and an
 * item's tooltip. Those are hover tooltips set with UWidget::SetToolTipText -
 * the game's own UTooltipAnchor framework needs a BindWidget anchor inside the
 * widget blueprint, which a script-only mod can't add.
 *
 * Those hooks are applied to the game's own sources by
 * tools/patch_game_scripts.py; everything in this file is callable from either
 * side of a connection and is safe to call with a null or non-player actor.
 *
 * Levels are read straight off UPlayerSkillsComponent::ProgressionData, which
 * is replicated, so the same numbers are available on the server (where the
 * effects are applied) and on a client (where the tooltips are drawn).
 */
namespace PassiveSkills
{
    // Tag names exactly as PlayerSkillTags.ini registers them. Matched by name
    // rather than by a GameplayTags:: constant because these tags are declared
    // in content config, not in the game's script tag namespace.
    //
    // PlayerSkill.Broom was renamed to PlayerSkill.Flying - the .ini still
    // carries the redirect - so the broom skill answers to the new name.
    const FName TagWands = n"PlayerSkill.Wands";
    const FName TagSpellblades = n"PlayerSkill.Spellblades";
    const FName TagLogging = n"PlayerSkill.Logging";
    const FName TagMining = n"PlayerSkill.Mining";
    const FName TagFarming = n"PlayerSkill.Farming";
    const FName TagBuilding = n"PlayerSkill.Building";
    const FName TagCrafting = n"PlayerSkill.Crafting";
    const FName TagEndurance = n"PlayerSkill.Endurance";
    const FName TagVitality = n"PlayerSkill.Vitality";
    const FName TagFlying = n"PlayerSkill.Flying";
    const FName TagBonding = n"PlayerSkill.Bonding";
    const FName TagCooking = n"PlayerSkill.Cooking";
    const FName TagAlchemy = n"PlayerSkill.Alchemy";
    const FName TagWitchcraft = n"PlayerSkill.Witchcraft";

    // "No skill" for the attribute lookup below. n"None" is NAME_None, so
    // IsNone() answers it.
    const FName TagNone = n"None";

    // Every "+1% per level" skill. One number so the whole set can be retuned
    // from one place.
    const float PercentPerLevel = 0.01f;

    // Farming: a new harvest roll every this many levels, each starting at
    // FarmingPercentPerLevel and climbing by the same amount every level after.
    const int FarmingLevelsPerTier = 10;
    const int FarmingPercentPerLevel = 5;

    //=========================================================================
    // Reading skill levels
    //=========================================================================

    // The player's level in one skill, or 0 if this isn't a player, the skills
    // component hasn't loaded its data yet, or the skill isn't in the game.
    int GetSkillLevel(AActor Actor, const FName& SkillTagName)
    {
        APlayerCharacter Player = Cast<APlayerCharacter>(Actor);
        if (Player == nullptr)
            return 0;

        UPlayerSkillsComponent SkillsComp = Player.PlayerSkillsComp;
        if (SkillsComp == nullptr)
            return 0;

        for (const FPlayerSkillProgress& Progress : SkillsComp.ProgressionData)
        {
            if (Progress.PlayerSkillTag.GetTagName() == SkillTagName)
                return Progress.Level;
        }

        return 0;
    }

    // The magnitude for an AddBase modifier on an attribute whose neutral value
    // is 0 or 1: the bonus itself, as a fraction.
    float GetAdditiveBonus(int Level)
    {
        return PercentPerLevel * float(Math::Max(Level, 0));
    }

    // The magnitude for a MultiplyAdditive modifier. The engine sums these with
    // a bias of 1, so a magnitude of 1.07 contributes +7%.
    float GetMultiplierBonus(int Level)
    {
        return 1.0f + GetAdditiveBonus(Level);
    }

    // What a skill's bonus reads as in a tooltip. Level and percent happen to be
    // the same number at 1% per level, but only because of that constant.
    int GetBonusPercent(int Level)
    {
        return Math::FloorToInt(GetAdditiveBonus(Level) * 100.0f + 0.5f);
    }

    /**
     * How much of an attribute's *current* value this mod's percentage is
     * responsible for, for the attributes it scales rather than adds to (max
     * health, broom speed, broom boost power).
     *
     * `Current / (1 + Pct) * Pct` - i.e. back out the multiplier, then take the
     * difference. Exact whenever this mod's effect is the only multiplicative
     * modifier on the attribute, which is the normal case; if the player also
     * has a Luminary multiplying the same attribute, the real share is slightly
     * smaller and this reads a little high. The engine exposes no way to ask an
     * aggregator for one modifier's contribution, so there is no exact answer
     * available to script.
     */
    float GetScaledFlatContribution(UHercAbilityComponent AbilityComp, const FGameplayAttribute& Attribute, int Level)
    {
        if (AbilityComp == nullptr)
            return 0.0f;

        const float Pct = GetAdditiveBonus(Level);
        if (Pct <= 0.0f)
            return 0.0f;

        const float Current = AbilityComp.GetAttributeCurrentValue(Attribute, 0);
        return Current * Pct / (1.0f + Pct);
    }

    // The ability component of whoever owns a skills component, for the tooltip
    // code - the skill list entries are handed the component, not the player.
    UHercAbilityComponent GetAbilityCompFromSkillsComp(UPlayerSkillsComponent SkillsComp)
    {
        if (SkillsComp == nullptr)
            return nullptr;

        APlayerCharacter Player = Cast<APlayerCharacter>(SkillsComp.Owner);
        if (Player == nullptr)
            return nullptr;

        return Player.AbilityComp;
    }

    //=========================================================================
    // Endurance - sprint speed
    //=========================================================================

    /**
     * How much faster this actor sprints, as a multiplier on the game's sprint
     * speed. Called from UHercGroundMovementMode::GenerateMove, which runs
     * inside the movement simulation on both ends of a connection - it stays
     * deterministic because skill levels are replicated, so client and server
     * scale by the same number and the move doesn't get corrected.
     *
     * Returns exactly 1 for anything that isn't a player with the skill, so the
     * hook is a no-op for NPCs and for a disabled mod.
     */
    float GetSprintSpeedScale(AActor Actor)
    {
        if (!ModSettings::PassiveSkillsEnabled.GetBool())
            return 1.0f;

        return GetMultiplierBonus(GetSkillLevel(Actor, TagEndurance));
    }

    //=========================================================================
    // Witchcraft - crafting speed at the Witchcraft Circle
    //=========================================================================

    /**
     * The extra share of the craft time the Witchcraft skill removes, to be
     * added to UCraftingComponent's CrafterSpeed. Zero for every station but
     * the Witchcraft Circle.
     *
     * Crafting, Cooking and Alchemy each get their speed from a UWorkerAttributeSet
     * attribute the station names in its own WorkSpeedAttribute, so those three
     * skills need no hook at all. Witchcraft has no such attribute, so the
     * station is identified by its class instead: the Witchcraft Circle is
     * BP_SummoningCircle, under /Game/Gameplay/Crafting/Refiner/.
     */
    float GetWitchcraftSpeedBonus(UCraftingComponent Station, AActor CrafterOwner)
    {
        if (!ModSettings::PassiveSkillsEnabled.GetBool())
            return 0.0f;

        if (!IsWitchcraftStation(Station))
            return 0.0f;

        return GetAdditiveBonus(GetSkillLevel(CrafterOwner, TagWitchcraft));
    }

    bool IsWitchcraftStation(UCraftingComponent Station)
    {
        if (Station == nullptr || Station.Owner == nullptr)
            return false;

        UClass StationClass = Station.Owner.GetClass();
        const FName ClassFName = StationClass.GetName();
        const FString ClassName = ClassFName.GetPlainNameString();
        const bool bIsWitchcraft = ClassName.Contains("SummoningCircle");

        // Logged rather than asserted: the class name is the only handle on
        // "which station is this", so if the Witchcraft Circle ever stops
        // matching, the log is where that shows up. Turn it on from the mod
        // settings menu, then open each station once.
        if (ModSettings::PassiveSkillsDebug.GetBool())
        {
            const FString Verdict = bIsWitchcraft ? "witchcraft" : "not witchcraft";
            LogLine(f"crafting station {ClassName}: {Verdict}");
        }

        return bIsWitchcraft;
    }

    //=========================================================================
    // Logging / Mining - tools swung at something that isn't a resource node
    //=========================================================================

    bool HasCategory(UItemStack ItemStack, const FName& CategoryTagName)
    {
        if (ItemStack == nullptr || ItemStack.ItemDefinition == nullptr)
            return false;

        return HasCategoryTagName(ItemStack.ItemDefinition.Categories, CategoryTagName);
    }

    // Tool categories aren't in the game's generated GameplayTags:: namespace -
    // no shipped script uses them - so they are looked up by name. The lookup is
    // allowed to fail quietly: false just means "not that kind of tool".
    bool HasCategoryTagName(const FGameplayTagContainer& Categories, const FName& CategoryTagName)
    {
        const FGameplayTag CategoryTag = FGameplayTag::RequestGameplayTag(CategoryTagName, false);
        if (!CategoryTag.IsValid())
            return false;

        return Categories.HasTagExact(CategoryTag);
    }

    bool IsSickle(UItemStack ItemStack)
    {
        return HasCategory(ItemStack, n"EntityCategories.Item.Tool.Sickle");
    }

    bool IsPickaxe(UItemStack ItemStack)
    {
        return HasCategory(ItemStack, n"EntityCategories.Item.Tool.Pickaxe");
    }

    /**
     * The extra damage share a gathering tool gets from its skill when it is
     * used as a weapon, to be folded into UGameplayEffectDamageCalculation's
     * DamageDealtModifier the same way the wand and spellblade bonuses are.
     *
     * Skipped entirely for resource hits: the Logging and Mining attributes are
     * `DamageDealt_Resource_Logging` and `_Mining`, which UModifierAttributeSet
     * already applies for any effect tagged under Effect.Type.Resource. Adding
     * this on top of that would pay the bonus twice for chopping a tree. What
     * is left is the case the attributes miss - a sickle swung at something
     * alive, where the effect type is elemental instead.
     */
    float GetToolCombatDamageBonus(UItemStack ItemStack, AActor Instigator, const FGameplayTag& EffectTypeTag)
    {
        if (!ModSettings::PassiveSkillsEnabled.GetBool())
            return 0.0f;

        if (ItemStack == nullptr)
            return 0.0f;

        if (EffectTypeTag.MatchesTag(GameplayTags::Effect_Type_Resource))
            return 0.0f;

        if (IsSickle(ItemStack))
            return GetAdditiveBonus(GetSkillLevel(Instigator, TagLogging));

        if (IsPickaxe(ItemStack))
            return GetAdditiveBonus(GetSkillLevel(Instigator, TagMining));

        return 0.0f;
    }

    //=========================================================================
    // Farming - extra harvests from a plant
    //=========================================================================

    /**
     * The chance, in whole percent, that farming roll number `Tier` succeeds at
     * this skill level. Tier 1 is the chance of a second plant, tier 2 of a
     * third, and so on.
     *
     * A tier opens at level 10 x Tier and starts at 5%, then gains 5 points per
     * level until it is certain. So at farming 20 the second plant is 55% and
     * the third 5%; at 25 they are 80% and 30%.
     */
    int GetFarmingTierPercent(int Level, int Tier)
    {
        const int LevelsIntoTier = Level - (FarmingLevelsPerTier * Tier) + 1;
        return Math::Clamp(FarmingPercentPerLevel * LevelsIntoTier, 0, 100);
    }

    // How many tiers are open at all at this level, i.e. how many rolls to make.
    int GetFarmingTierCount(int Level)
    {
        return Math::Max(Math::FloorToInt(float(Level) / float(FarmingLevelsPerTier)), 0);
    }

    /**
     * How many *extra* copies of a plant's loot this harvest produced. Each open
     * tier rolls separately, so a high-level farmer can come away with several.
     *
     * Only plants count: Interactable is checked for APlant, which is what a
     * sown crop is. Everything else that uses the same harvest interaction -
     * foraged satchels and the like - is left alone, as is the game's own
     * double-drop roll, which still happens on top of this.
     */
    int RollExtraHarvests(AActor Interactor, AActor Interactable)
    {
        if (!ModSettings::PassiveSkillsEnabled.GetBool())
            return 0;

        if (Cast<APlant>(Interactable) == nullptr)
            return 0;

        const int Level = GetSkillLevel(Interactor, TagFarming);
        const int TierCount = GetFarmingTierCount(Level);

        int Extra = 0;
        for (int Tier = 1; Tier <= TierCount; Tier++)
        {
            const float Chance = float(GetFarmingTierPercent(Level, Tier)) / 100.0f;
            if (Math::RandChance(Chance))
                Extra++;
        }

        if (ModSettings::PassiveSkillsDebug.GetBool())
            LogLine(f"farming level {Level}: {TierCount} roll(s), {Extra} extra harvest(s)");

        return Extra;
    }

    /**
     * The game's own double-drop sparkle, so an extra harvest looks like one.
     * Copied from UInteraction_Harvestable::TryDoubleDrop rather than shared
     * with it - that function is private to the class the hook sits in.
     */
    void PlayExtraHarvestCue(AActor Interactable, ULootComponent LootComponent)
    {
        if (Interactable == nullptr || LootComponent == nullptr)
            return;

        FVector Location;
        FVector Impulse;
        LootComponent.ScatterDescription.GetLocationAndImpulse(Location, Impulse);

        auto Params = FGameplayCueParameters();
        Params.Location = Interactable.GetActorLocation() + Location;
        GameplayCue::ExecuteGameplayCueOnActor(Interactable, GameplayTags::GameplayCue_General_DoubleDrop, Params);
    }

    //=========================================================================
    // Skill list tooltips
    //=========================================================================

    /**
     * Installs the "what does this skill do" tooltip on one of the two skill
     * list entries in the character menus.
     *
     * A Slate tooltip only resolves for widgets that are actually in the path
     * under the cursor, and a widget whose visibility is SelfHitTestInvisible -
     * the UMG default for the text blocks these entries are built from - is not
     * in that path even when the cursor is over it. Unlike the attribute rows
     * next door, these entries contain no button to hang the tooltip off: the
     * attribute rows have a UButton behind them, which is why those worked
     * straight away in both menus and these did not.
     *
     * So rather than guess which piece of the entry the cursor lands on, the
     * whole entry is walked - up from the skill name to the entry's root panel,
     * then back down over every descendant - giving each widget the tooltip and
     * lifting the hit-test-invisible ones. The containers matter as much as the
     * leaves: in the gaps between the name, the level and the bar, the cursor is
     * over a box, not over text.
     */
    void ApplySkillTooltip(UUserWidget Widget, UPlayerSkillsComponent SkillsComp, const FPlayerSkillTemplate& Template, int Level,
                           UWidget HoverTargetA = nullptr, UWidget HoverTargetB = nullptr, UWidget HoverTargetC = nullptr)
    {
        if (Widget == nullptr)
            return;

        const bool bWanted = ModSettings::PassiveSkillsTooltips.GetBool();
        const FText Tooltip = bWanted ? GetSkillTooltipText(SkillsComp, Template, Level) : FText();

        // The user widget itself, then everything in its tree. The three named
        // widgets are only seeds for finding that tree - any one of them is
        // enough, and they are passed in because script cannot reach a user
        // widget's root from the outside (UUserWidget exposes neither
        // WidgetTree nor RootWidget).
        SetTooltipOn(Widget, Tooltip, bWanted);

        // One seed is enough - they all live in the same tree - so take the
        // first that is actually bound rather than walking it three times.
        UWidget Seed = HoverTargetA;
        if (Seed == nullptr)
            Seed = HoverTargetB;
        if (Seed == nullptr)
            Seed = HoverTargetC;

        SetTooltipOnEntryTree(Seed, Tooltip, bWanted);

        if (ModSettings::PassiveSkillsDebug.GetBool())
        {
            const FName WidgetClassName = Widget.GetClass().GetName();
            const FString SkillName = Template.Name.ToString();
            LogLine(f"tooltip set on {WidgetClassName} for {SkillName} (level {Level})");
        }
    }

    // Walks from a widget somewhere inside an entry out to the entry's root
    // panel, then over the whole subtree.
    void SetTooltipOnEntryTree(UWidget Seed, const FText& Tooltip, bool bMakeHoverable)
    {
        if (Seed == nullptr)
            return;

        // GetParent() stays inside one widget tree - the tree's root returns
        // null rather than crossing into the widget that owns it - so this
        // cannot escape the entry and tooltip the whole list.
        UWidget Root = Seed;
        for (int Steps = 0; Steps < 16; Steps++)
        {
            UPanelWidget Parent = Root.GetParent();
            if (Parent == nullptr)
                break;

            Root = Parent;
        }

        SetTooltipOnSubtree(Root, Tooltip, bMakeHoverable, 0);
    }

    void SetTooltipOnSubtree(UWidget Target, const FText& Tooltip, bool bMakeHoverable, int Depth)
    {
        if (Target == nullptr || Depth > 12)
            return;

        SetTooltipOn(Target, Tooltip, bMakeHoverable);

        UPanelWidget Panel = Cast<UPanelWidget>(Target);
        if (Panel == nullptr)
            return;

        for (UWidget Child : Panel.GetAllChildren())
            SetTooltipOnSubtree(Child, Tooltip, bMakeHoverable, Depth + 1);
    }

    void SetTooltipOn(UWidget Target, const FText& Tooltip, bool bMakeHoverable)
    {
        if (Target == nullptr)
            return;

        Target.SetToolTipText(Tooltip);

        // Collapsed and Hidden widgets are deliberately not shown, so leave
        // their visibility alone - only lift the hit-test-invisible ones.
        if (!bMakeHoverable)
            return;

        const ESlateVisibility Current = Target.GetVisibility();
        if (Current == ESlateVisibility::SelfHitTestInvisible || Current == ESlateVisibility::HitTestInvisible)
            Target.SetVisibility(ESlateVisibility::Visible);
    }

    FText GetSkillTooltipText(UPlayerSkillsComponent SkillsComp, const FPlayerSkillTemplate& Template, int Level)
    {
        const FName TagName = Template.PlayerSkillTag.GetTagName();
        const FString Effect = GetSkillEffectDescription(TagName, Level, GetAbilityCompFromSkillsComp(SkillsComp));
        if (Effect.IsEmpty())
            return FText();

        const FString SkillName = Template.Name.ToString();
        return FText::FromString(f"{SkillName} - level {Level}\n\n{Effect}");
    }

    /**
     * The percentage restated in the attribute's own units, as a parenthetical
     * to sit straight after it - "+12% maximum health (+9 total)".
     *
     * Only for the skills this mod scales an existing quantity with, where the
     * raw number says something the percentage doesn't. Empty for the rest: a
     * flat figure for a chance, or for a damage multiplier with no weapon in
     * hand to apply it to, would just be the same number twice.
     */
    FString GetFlatSuffix(UHercAbilityComponent AbilityComp, const FGameplayAttribute& Attribute, int Level)
    {
        if (AbilityComp == nullptr || Level <= 0)
            return "";

        const int Flat = Math::RoundToInt(GetScaledFlatContribution(AbilityComp, Attribute, Level));
        if (Flat <= 0)
            return "";

        return f" (+{Flat} total)";
    }

    // Broom speeds are held in centimetres per second, so this one reads in
    // metres rather than as a raw attribute value.
    FString GetBroomSpeedSuffix(UHercAbilityComponent AbilityComp, int Level)
    {
        if (AbilityComp == nullptr || Level <= 0)
            return "";

        const float SpeedGain = GetScaledFlatContribution(AbilityComp, UBroomAttributeSet::GetMaxSpeedAttribute(), Level) / 100.0f;
        if (SpeedGain <= 0.05f)
            return "";

        return f" (+{SpeedGain:.1f} m/s total)";
    }

    // One line of plain English per skill, with the bonus the player has right
    // now worked out. Kept here rather than in the widgets so both character
    // menus say exactly the same thing.
    FString GetSkillEffectDescription(const FName& TagName, int Level, UHercAbilityComponent AbilityComp = nullptr)
    {
        const int Percent = GetBonusPercent(Level);

        if (TagName == TagWands)
            return f"+{Percent}% wand damage.\n+1% per level.";

        if (TagName == TagSpellblades)
            return f"+{Percent}% spellblade damage.\n+1% per level.";

        if (TagName == TagLogging)
            return f"+{Percent}% damage to trees and other logging resources, and the same bonus to a sickle used as a weapon.\n+1% per level.";

        if (TagName == TagMining)
            return f"+{Percent}% damage to ore and other mining resources, and the same bonus to a pickaxe used as a weapon.\n+1% per level.";

        if (TagName == TagFarming)
            return GetFarmingDescription(Level);

        if (TagName == TagBuilding)
            return f"{Percent}% chance to place a building piece without paying for it.\n+1% per level.";

        if (TagName == TagCrafting)
            return f"+{Percent}% crafting speed.\n+1% per level.";

        if (TagName == TagEndurance)
            return f"+{Percent}% sprint speed.\n+1% per level.";

        if (TagName == TagVitality)
        {
            const FString Health = GetFlatSuffix(AbilityComp, UHealthAttributeSet::GetMaxHealthAttribute(), Level);
            return f"+{Percent}% maximum health{Health}.\n+1% per level.";
        }

        if (TagName == TagFlying)
        {
            const FString Speed = GetBroomSpeedSuffix(AbilityComp, Level);
            const FString Power = GetFlatSuffix(AbilityComp, UBroomAttributeSet::GetMaxPowerAttribute(), Level);
            return f"+{Percent}% broom speed{Speed} and +{Percent}% boost power{Power}, so you fly faster and boost for longer.\n+1% per level.";
        }

        if (TagName == TagBonding)
            return f"+{Percent}% chance of a successful bonding.\n+1% per level.";

        if (TagName == TagCooking)
            return f"+{Percent}% cooking speed.\n+1% per level.";

        if (TagName == TagAlchemy)
            return f"+{Percent}% alchemy speed.\n+1% per level.";

        if (TagName == TagWitchcraft)
            return f"+{Percent}% crafting speed at the Witchcraft Circle.\n+1% per level.";

        return "";
    }

    // Farming reads as a list because it is one: every ten levels adds another
    // roll, and each roll's odds climb separately.
    FString GetFarmingDescription(int Level)
    {
        const int TierCount = GetFarmingTierCount(Level);
        if (TierCount <= 0)
        {
            const int LevelsToGo = FarmingLevelsPerTier - Level;
            return f"Harvesting a plant can yield extra produce.\nFirst unlocked at farming level {FarmingLevelsPerTier} - {LevelsToGo} to go.";
        }

        FString Lines = "Harvesting a plant can yield extra produce:";
        for (int Tier = 1; Tier <= TierCount; Tier++)
        {
            const int Percent = GetFarmingTierPercent(Level, Tier);
            const int Nth = Tier + 1;
            Lines += f"\n  {Percent}% chance of harvest #{Nth}";
        }

        return Lines + f"\n\nA new chance every {FarmingLevelsPerTier} levels, +{FarmingPercentPerLevel}% per level.";
    }

    //=========================================================================
    // Attribute list tooltips
    //=========================================================================

    /**
     * Installs a "where is this coming from" tooltip on an attribute row in
     * either character menu, naming the skill feeding that attribute and what
     * it is currently worth.
     *
     * The game's own tooltip for these rows is switched off in shipped code -
     * UCharacterPanelStatWidget::Update has its UpdateTooltip() call commented
     * out over a crash - and it only ever listed modifiers whose source object
     * is an item, which a skill's effect is not. So this is a plain Slate
     * tooltip instead, and leaves the game's anchor alone.
     *
     * Attributes no skill feeds get no tooltip at all, rather than an empty box.
     */
    void ApplyAttributeTooltip(UUserWidget Widget, UHercAbilityComponent AbilityComp, const FGameplayAttribute& Attribute, UWidget HoverTargetA = nullptr, UWidget HoverTargetB = nullptr)
    {
        if (Widget == nullptr)
            return;

        FText Tooltip = FText();
        if (ModSettings::PassiveSkillsTooltips.GetBool() && ModSettings::PassiveSkillsEnabled.GetBool())
        {
            const FString Note = GetAttributeSkillNote(AbilityComp, Attribute);
            if (!Note.IsEmpty())
                Tooltip = FText::FromString(Note);
        }

        // The rows already have a hit-testable UButton behind them, so nothing
        // here needs its visibility lifted - that is why the skill entries and
        // these take different paths.
        SetTooltipOn(Widget, Tooltip, false);
        SetTooltipOn(HoverTargetA, Tooltip, false);
        SetTooltipOn(HoverTargetB, Tooltip, false);
    }

    // Which skill, if any, feeds an attribute. TagNone (NAME_None) for the rest.
    FName GetSkillTagForAttribute(const FGameplayAttribute& Attribute)
    {
        if (Attribute == UHealthAttributeSet::GetMaxHealthAttribute())
            return TagVitality;
        if (Attribute == UPlayerModifierAttributeSet::GetWandDamageAttribute())
            return TagWands;
        if (Attribute == UPlayerModifierAttributeSet::GetSpellbladeDamageAttribute())
            return TagSpellblades;
        if (Attribute == UModifierAttributeSet::GetDamageDealt_Resource_LoggingAttribute())
            return TagLogging;
        if (Attribute == UModifierAttributeSet::GetDamageDealt_Resource_MiningAttribute())
            return TagMining;
        if (Attribute == UPlayerModifierAttributeSet::GetDoubleDropChance_BuildingAttribute())
            return TagBuilding;
        if (Attribute == UWorkerAttributeSet::GetCraftingSpeedAttribute())
            return TagCrafting;
        if (Attribute == UWorkerAttributeSet::GetCookingSpeedAttribute())
            return TagCooking;
        if (Attribute == UWorkerAttributeSet::GetAlchemySpeedAttribute())
            return TagAlchemy;
        if (Attribute == UPlayerBondingAttributeSet::GetBonding_ElementAttribute())
            return TagBonding;
        if (Attribute == UBroomAttributeSet::GetMaxSpeedAttribute())
            return TagFlying;
        if (Attribute == UBroomAttributeSet::GetBoostSpeedAttribute())
            return TagFlying;
        if (Attribute == UBroomAttributeSet::GetMaxPowerAttribute())
            return TagFlying;

        return TagNone;
    }

    FString GetAttributeSkillNote(UHercAbilityComponent AbilityComp, const FGameplayAttribute& Attribute)
    {
        if (AbilityComp == nullptr)
            return "";

        const FName SkillTagName = GetSkillTagForAttribute(Attribute);
        if (SkillTagName.IsNone())
            return "";

        const int Level = GetSkillLevel(AbilityComp.Owner, SkillTagName);
        if (Level <= 0)
            return "";

        const int Percent = GetBonusPercent(Level);
        const FString SkillName = GetSkillDisplayName(SkillTagName);

        // Attributes this mod scales rather than adds to can restate the
        // percentage in the attribute's own units, the same way the skill
        // tooltips do.
        FString Flat = "";
        if (SkillTagName == TagVitality || SkillTagName == TagFlying)
            Flat = GetFlatSuffix(AbilityComp, Attribute, Level);

        return f"{SkillName} skill (level {Level}): +{Percent}%{Flat}.";
    }

    // Skill names for text this mod writes outside the skill list, where the
    // FPlayerSkillTemplate with the localised name isn't to hand.
    FString GetSkillDisplayName(const FName& TagName)
    {
        if (TagName == TagWands)
            return "Wands";
        if (TagName == TagSpellblades)
            return "Spellblades";
        if (TagName == TagLogging)
            return "Logging";
        if (TagName == TagMining)
            return "Mining";
        if (TagName == TagFarming)
            return "Farming";
        if (TagName == TagBuilding)
            return "Building";
        if (TagName == TagCrafting)
            return "Crafting";
        if (TagName == TagEndurance)
            return "Endurance";
        if (TagName == TagVitality)
            return "Vitality";
        if (TagName == TagFlying)
            return "Broom";
        if (TagName == TagBonding)
            return "Bonding";
        if (TagName == TagCooking)
            return "Cooking";
        if (TagName == TagAlchemy)
            return "Alchemy";
        if (TagName == TagWitchcraft)
            return "Witchcraft";

        return "";
    }

    //=========================================================================
    // Item tooltips
    //=========================================================================

    /**
     * Adds a line to an item's tooltip when a skill is bolstering what the item
     * does: wand and spellblade damage, a gathering tool's damage, a broom's
     * speed.
     *
     * Written as a row in the tooltip's own attribute list (the same
     * UTooltipAttributeInfo rows the item's gameplay effects use) so it is
     * styled like the rest of the tooltip rather than bolted on underneath.
     *
     * The bonus itself is not applied here - it is already on the player, from
     * the gameplay effects and the damage-calculation hook. This only says so.
     */
    void AddItemSkillRows(const UItemDefinition ItemDefinition, UCommonListView AttributeList, UWidget AttributeSpacer)
    {
        if (ItemDefinition == nullptr || AttributeList == nullptr)
            return;

        if (!ModSettings::PassiveSkillsEnabled.GetBool() || !ModSettings::PassiveSkillsTooltips.GetBool())
            return;

        APlayerCharacter Player = Game::GetLocalPlayer();
        if (Player == nullptr)
            return;

        const FName SkillTagName = GetSkillTagForItem(ItemDefinition);
        if (SkillTagName.IsNone())
            return;

        const int Level = GetSkillLevel(Player, SkillTagName);
        if (Level <= 0)
            return;

        const int Percent = GetBonusPercent(Level);
        const FString SkillName = GetSkillDisplayName(SkillTagName);
        const FString What = GetItemSkillSubject(SkillTagName);

        UTooltipAttributeInfo SlotInfo = UTooltipAttributeInfo();
        SlotInfo.AttributeName = FText::FromString(f"+{Percent}% {What} from {SkillName} {Level}");
        SlotInfo.bIsPositive = true;
        SlotInfo.bUseLargeFont = false;
        AttributeList.AddItem(SlotInfo);

        AttributeList.SetVisibility(ESlateVisibility::HitTestInvisible);
        if (AttributeSpacer != nullptr)
            AttributeSpacer.SetVisibility(ESlateVisibility::HitTestInvisible);
    }

    // Which skill bolsters an item, by what the item is. Brooms are matched on
    // their equipment slot rather than a category, the way the equipment menu
    // names its slots.
    FName GetSkillTagForItem(const UItemDefinition ItemDefinition)
    {
        if (ItemDefinition == nullptr)
            return TagNone;

        const FGameplayTagContainer& Categories = ItemDefinition.Categories;

        if (Categories.HasTagExact(GameplayTags::EntityCategories_Item_Weapon_Wand))
            return TagWands;
        if (Categories.HasTagExact(GameplayTags::EntityCategories_Item_Weapon_Spellblade))
            return TagSpellblades;

        if (HasCategoryTagName(Categories, n"EntityCategories.Item.Tool.Sickle"))
            return TagLogging;
        if (HasCategoryTagName(Categories, n"EntityCategories.Item.Tool.Pickaxe"))
            return TagMining;

        const UItemFragment_Equipment EquipmentFrag = ItemDefinition.GetFragment_Equipment();
        if (EquipmentFrag != nullptr)
        {
            const FGameplayTag BroomSlot = FGameplayTag::RequestGameplayTag(n"EquipmentSlot.Broom", false);
            if (BroomSlot.IsValid() && EquipmentFrag.EquipsToSlot == BroomSlot)
                return TagFlying;
        }

        return TagNone;
    }

    FString GetItemSkillSubject(const FName& SkillTagName)
    {
        if (SkillTagName == TagWands || SkillTagName == TagSpellblades)
            return "damage";
        if (SkillTagName == TagLogging || SkillTagName == TagMining)
            return "gathering and combat damage";
        if (SkillTagName == TagFlying)
            return "speed and boost power";

        return "effect";
    }

    //=========================================================================

    // Log-only: on-screen debug text is compiled out of this Shipping build.
    void LogLine(const FString& Message)
    {
        System::PrintString(f"[WitchspireMod] PassiveSkills: {Message}", false, true);
    }
}

/**
 * Keeps each player's passive skill effects in step with their skill levels.
 *
 * World subsystems are instantiated automatically by the engine for every
 * world, so this file only needs to exist under the Angelscript root - there is
 * nothing to register. See PassiveSkillEffects.as for what each skill does and
 * PassiveSkillGameplayEffects.as for the effects applied here.
 *
 * Server only. Attributes are server-authoritative in the Gameplay Ability
 * System and replicate down, so applying effects on a client would do nothing
 * except fight the next replication; in a single-player game the local player
 * is the server, so this is the same thing as "always". The skill *levels* this
 * reads are replicated, which is what lets the tooltips, and the farming,
 * sprint and witchcraft hooks, run on either side.
 *
 * Effects are re-applied only when a skill level actually changes, found by
 * comparing a per-player total of the levels this mod cares about. Levels only
 * ever go up, so a changed total means a level-up - and a player whose skills
 * component hasn't loaded yet reads as all zeroes and is picked up for free as
 * soon as it has.
 */
class UPassiveSkillEffectsSubsystem : UScriptWorldSubsystem
{
    // Checking every frame would be wasted work: a skill level changes a few
    // times an hour at most.
    const float RefreshInterval = 0.5f;
    private float TimeSinceRefresh = 0;

    // Players this subsystem has seen, and the level total last applied to each.
    // -1 means "nothing applied yet", which is also what a player is reset to
    // when the mod is switched off.
    private TArray<APlayerCharacter> TrackedPlayers;
    private TArray<int> AppliedLevelTotals;

    private bool bWasEnabled = true;

    // Debug-log bookkeeping: the skill cap is logged once per world, and the
    // bonding attributes whenever they move, so switching an incense on shows up
    // immediately. Tracked for the local player only - one set of numbers, and
    // it is the player whose incense is being tested.
    private bool bLoggedMaxLevel = false;
    private float LastLingerMultiplier = -1;
    private float LastLingerPoints = -1;
    private float LastBondMultiplier = -1;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        if (!System::IsServer())
            return;

        TimeSinceRefresh += DeltaTime;
        if (TimeSinceRefresh < RefreshInterval)
            return;

        TimeSinceRefresh = 0;
        UpdateTrackedPlayers();

        const bool bEnabled = SkillSettings::Enabled.GetBool();
        if (bEnabled != bWasEnabled)
        {
            bWasEnabled = bEnabled;
            // Switching off has to strip the effects; switching on only has to
            // mark everyone stale, which the refresh below then acts on.
            ForgetEverything(!bEnabled);
        }

        if (!bEnabled)
            return;

        for (int Index = 0; Index < TrackedPlayers.Num(); Index++)
            RefreshPlayer(Index);
    }

    /**
     * Adds players who have appeared and drops ones who are gone, keeping
     * AppliedLevelTotals index-for-index alongside.
     *
     * Two parallel arrays rather than a map keyed by the player: a map with
     * object handles for keys isn't something the game's own scripts do
     * anywhere, and the player count here is in the single digits.
     */
    private void UpdateTrackedPlayers()
    {
        for (int Index = TrackedPlayers.Num() - 1; Index >= 0; Index--)
        {
            if (IsValid(TrackedPlayers[Index]))
                continue;

            TrackedPlayers.RemoveAt(Index);
            AppliedLevelTotals.RemoveAt(Index);
        }

        TArray<APlayerCharacter> CurrentPlayers;
        GetAllActorsOfClass(APlayerCharacter, CurrentPlayers);

        for (APlayerCharacter Player : CurrentPlayers)
        {
            if (!IsValid(Player) || TrackedPlayers.Contains(Player))
                continue;

            TrackedPlayers.Add(Player);
            AppliedLevelTotals.Add(-1);
        }
    }

    private void RefreshPlayer(int Index)
    {
        APlayerCharacter Player = TrackedPlayers[Index];
        if (!IsValid(Player))
            return;

        UHercAbilityComponent AbilityComp = Player.AbilityComp;
        if (AbilityComp == nullptr || !AbilityComp.HasInitializedAttributes())
            return;

        PublishMaxSkillLevel(Player);
        LogBondingAttributes(AbilityComp);

        const int LevelTotal = GetTrackedLevelTotal(Player);
        if (LevelTotal == AppliedLevelTotals[Index])
            return;

        ApplyEffects(Player, AbilityComp);
        AppliedLevelTotals[Index] = LevelTotal;
    }

    /**
     * Copies the game's own skill cap into a console variable, so the Bonding
     * curve can be pinned to the real top of the track instead of an assumed
     * 100 - UPlayerSkillsComponent::MaxLevel is an EditDefaultsOnly property
     * the player blueprint is free to change.
     *
     * Written every refresh rather than once: it costs a comparison, and there
     * is no single moment that is reliably after the component has loaded.
     */
    private void PublishMaxSkillLevel(APlayerCharacter Player)
    {
        UPlayerSkillsComponent SkillsComp = Player.PlayerSkillsComp;
        if (SkillsComp == nullptr || SkillsComp.MaxLevel < 2)
            return;

        if (SkillSettings::MaxSkillLevel.GetInt() != SkillsComp.MaxLevel)
            SkillSettings::MaxSkillLevel.SetInt(SkillsComp.MaxLevel);

        // Logged on the first read rather than only when it differs from the
        // console variable's default: "no line in the log" is not an answer
        // anyone should have to interpret.
        if (bLoggedMaxLevel || !SkillSettings::LogDetail.GetBool())
            return;

        bLoggedMaxLevel = true;
        const int MaxLevel = SkillsComp.MaxLevel;
        PassiveSkills::LogLine(f"skill cap read from the game: level {MaxLevel}");
    }

    /**
     * Logs the three attributes the bonding funnel runs on, whenever any of them
     * moves. Enough to see what an incense actually does: it should raise
     * Lingering_Element (the multiplier), leaving the points this mod adds -
     * Lingering_SuccessiveFailBonus - untouched, after which the roll is
     * (familiarBase + points) x multiplier.
     */
    private void LogBondingAttributes(UHercAbilityComponent AbilityComp)
    {
        if (!SkillSettings::LogDetail.GetBool())
            return;

        if (AbilityComp.Owner != Game::GetLocalPlayer())
            return;

        const float LingerMultiplier = AbilityComp.GetAttributeCurrentValue(UPlayerBondingAttributeSet::GetLingering_ElementAttribute(), 1);
        const float LingerPoints = AbilityComp.GetAttributeCurrentValue(UPlayerBondingAttributeSet::GetLingering_SuccessiveFailBonusAttribute(), 0);
        const float BondMultiplier = AbilityComp.GetAttributeCurrentValue(UPlayerBondingAttributeSet::GetBonding_ElementAttribute(), 1);

        if (Math::IsNearlyEqual(LingerMultiplier, LastLingerMultiplier, 0.0001f)
            && Math::IsNearlyEqual(LingerPoints, LastLingerPoints, 0.0001f)
            && Math::IsNearlyEqual(BondMultiplier, LastBondMultiplier, 0.0001f))
            return;

        LastLingerMultiplier = LingerMultiplier;
        LastLingerPoints = LingerPoints;
        LastBondMultiplier = BondMultiplier;

        PassiveSkills::LogLine(f"bonding attributes: Lingering_Element x{LingerMultiplier:.3f}, Lingering_SuccessiveFailBonus +{LingerPoints:.3f}, Bonding_Element x{BondMultiplier:.3f}");
    }

    // The sum of every skill level the player has, not only the ones this mod
    // turns into a gameplay effect. Only used to notice change, never as a
    // bonus, so the wider sum costs nothing and catches a level-up in a skill
    // that later grows an effect.
    private int GetTrackedLevelTotal(APlayerCharacter Player) const
    {
        UPlayerSkillsComponent SkillsComp = Player.PlayerSkillsComp;
        if (SkillsComp == nullptr)
            return 0;

        int Total = 0;
        for (const FPlayerSkillProgress& Progress : SkillsComp.ProgressionData)
            Total += Progress.Level;

        return Total;
    }

    private void ApplyEffects(APlayerCharacter Player, UHercAbilityComponent AbilityComp)
    {
        ApplyEffect(AbilityComp, UPassiveSkillGE_WandDamage,
                    PassiveSkills::GetAdditiveBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagWands)));

        ApplyEffect(AbilityComp, UPassiveSkillGE_SpellbladeDamage,
                    PassiveSkills::GetAdditiveBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagSpellblades)));

        ApplyEffect(AbilityComp, UPassiveSkillGE_StaffDamage,
                    PassiveSkills::GetAdditiveBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagStaffs)));

        ApplyEffect(AbilityComp, UPassiveSkillGE_LoggingDamage,
                    PassiveSkills::GetAdditiveBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagLogging)));

        ApplyEffect(AbilityComp, UPassiveSkillGE_MiningDamage,
                    PassiveSkills::GetAdditiveBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagMining)));

        ApplyEffect(AbilityComp, UPassiveSkillGE_BuildingDiscount,
                    PassiveSkills::GetAdditiveBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagBuilding)));

        ApplyEffect(AbilityComp, UPassiveSkillGE_CraftingSpeed,
                    PassiveSkills::GetAdditiveBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagCrafting)));

        ApplyEffect(AbilityComp, UPassiveSkillGE_CookingSpeed,
                    PassiveSkills::GetAdditiveBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagCooking)));

        ApplyEffect(AbilityComp, UPassiveSkillGE_AlchemySpeed,
                    PassiveSkills::GetAdditiveBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagAlchemy)));

        // Bonding runs at half the rate of the rest - see BondingPercentPerLevel.
        ApplyEffect(AbilityComp, UPassiveSkillGE_BondingChance,
                    PassiveSkills::GetBondingBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagBonding)));

        ApplyEffect(AbilityComp, UPassiveSkillGE_MaxHealth,
                    PassiveSkills::GetMultiplierBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagVitality)));

        ApplyEffect(AbilityComp, UPassiveSkillGE_Broom,
                    PassiveSkills::GetMultiplierBonus(PassiveSkills::GetSkillLevel(Player, PassiveSkills::TagFlying)));

        if (SkillSettings::LogDetail.GetBool())
        {
            const FName PlayerName = Player.GetName();
            PassiveSkills::LogLine(f"refreshed effects on {PlayerName}");
        }
    }

    /**
     * Replaces one of this mod's effects with a fresh copy carrying the current
     * magnitude.
     *
     * Removing by source effect first rather than tracking the handle: it makes
     * the whole thing idempotent, so a refresh can never stack two copies of the
     * same bonus however many times it runs. The removal is a no-op the first
     * time round.
     */
    private void ApplyEffect(UHercAbilityComponent AbilityComp, TSubclassOf<UGameplayEffect> EffectClass, float Magnitude)
    {
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(EffectClass, AbilityComp);

        FGameplayEffectContextHandle Context = AbilityComp.MakeEffectContext();
        FGameplayEffectSpecHandle Spec = AbilityComp.MakeOutgoingSpec(EffectClass, 0, Context);
        if (!Spec.IsValid())
            return;

        Spec.Spec.SetByCallerMagnitude(GameplayTags::Effects_Set_Magnitude, Magnitude);
        AbilityComp.ApplyGameplayEffectSpecToSelf(Spec);
    }

    // Marks every tracked player stale so the next refresh re-applies, and
    // optionally strips what is already on them first.
    private void ForgetEverything(bool bRemoveFromPlayers)
    {
        for (int Index = 0; Index < TrackedPlayers.Num(); Index++)
        {
            AppliedLevelTotals[Index] = -1;

            if (!bRemoveFromPlayers)
                continue;

            APlayerCharacter Player = TrackedPlayers[Index];
            if (!IsValid(Player) || Player.AbilityComp == nullptr)
                continue;

            RemoveEffects(Player.AbilityComp);
        }
    }

    private void RemoveEffects(UHercAbilityComponent AbilityComp)
    {
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_WandDamage, AbilityComp);
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_SpellbladeDamage, AbilityComp);
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_StaffDamage, AbilityComp);
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_LoggingDamage, AbilityComp);
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_MiningDamage, AbilityComp);
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_BuildingDiscount, AbilityComp);
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_CraftingSpeed, AbilityComp);
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_CookingSpeed, AbilityComp);
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_AlchemySpeed, AbilityComp);
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_BondingChance, AbilityComp);
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_MaxHealth, AbilityComp);
        AbilityComp.RemoveActiveGameplayEffectBySourceEffect(UPassiveSkillGE_Broom, AbilityComp);
    }
}

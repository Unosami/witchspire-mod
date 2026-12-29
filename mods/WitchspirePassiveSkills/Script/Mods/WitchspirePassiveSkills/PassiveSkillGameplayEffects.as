/**
 * The gameplay effects the Passive Skill Effects mod puts on a player, one per
 * stat it touches. Nothing here decides *how much*: every modifier's magnitude
 * is SetByCaller, filled in per player by PassiveSkillsSubsystem.as from the
 * player's current skill level.
 *
 * These are the mod's own effects rather than the game's existing GE_ assets on
 * purpose. The game has an asset for nearly every attribute below, but the
 * magnitude each one expects is a per-asset convention that can't be read from
 * outside the editor - a Luminary passing 0.25 to GE_Work_CraftingSpeed means
 * "+25%", while UStatusEffectEntry_MovementSpeed passes 120 for "+20%". Owning
 * the effect means the unit is whatever this file says it is.
 *
 * Two modifier ops are used, and the difference matters:
 *   - AddBase, for attributes that *are* a modifier - WandDamage and friends sit
 *     at 1.0 when neutral, CraftingSpeed and the double-drop chances at 0.0 - so
 *     a magnitude of 0.07 is "+7%" and adds up with the game's own Luminaries
 *     exactly the way two Luminaries add up with each other.
 *   - MultiplyAdditive, for attributes that hold a real quantity (max health,
 *     broom speed), where a percentage has to be taken of whatever the value has
 *     grown to. The engine sums these with a bias of 1, so the magnitude is
 *     1 + the fraction; the game's own localisation does the same arithmetic in
 *     UStatusEffectEntry_ElementalModifier (`1 + Percent * 0.01f`).
 *
 * The shape of each class - a private FGameplayModifierInfo filled in by
 * `default` lines and appended to Modifiers - is the game's own, from
 * UActionAttributeCostCalculationEffect in Gameplay/Attributes/ActionAttributeSet.as.
 */

// Every effect below reads its magnitude from the one SetByCaller tag,
// Effects.Set.Magnitude. It is the game's own tag, used the same way by
// FPassiveEffect (item and familiar rarity passives) in
// Gameplay/ItemRarity/ItemRaritySettings.as.

UCLASS()
class UPassiveSkillGE_WandDamage : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo Modifier;
    default Modifier.Attribute = UPlayerModifierAttributeSet::GetWandDamageAttribute();
    default Modifier.ModifierOp = EGameplayModOp::AddBase;
    default Modifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default Modifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(Modifier);
};

UCLASS()
class UPassiveSkillGE_SpellbladeDamage : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo Modifier;
    default Modifier.Attribute = UPlayerModifierAttributeSet::GetSpellbladeDamageAttribute();
    default Modifier.ModifierOp = EGameplayModOp::AddBase;
    default Modifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default Modifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(Modifier);
};

// Staffs arrived with the December 2026 game update, alongside a StaffDamage
// attribute that behaves exactly like the wand and spellblade ones - neutral at
// 1.0, so the skill's fraction goes on with AddBase and stacks with the "Staff
// Specialist" Luminary rather than replacing it.
UCLASS()
class UPassiveSkillGE_StaffDamage : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo Modifier;
    default Modifier.Attribute = UPlayerModifierAttributeSet::GetStaffDamageAttribute();
    default Modifier.ModifierOp = EGameplayModOp::AddBase;
    default Modifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default Modifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(Modifier);
};

// Logging and mining damage are keyed by the resource being hit rather than by
// the tool in hand - that is how the game's own "+x% Logging Damage" Luminaries
// work, and sickles and pickaxes are the only things that damage those nodes.
UCLASS()
class UPassiveSkillGE_LoggingDamage : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo Modifier;
    default Modifier.Attribute = UModifierAttributeSet::GetDamageDealt_Resource_LoggingAttribute();
    default Modifier.ModifierOp = EGameplayModOp::AddBase;
    default Modifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default Modifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(Modifier);
};

UCLASS()
class UPassiveSkillGE_MiningDamage : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo Modifier;
    default Modifier.Attribute = UModifierAttributeSet::GetDamageDealt_Resource_MiningAttribute();
    default Modifier.ModifierOp = EGameplayModOp::AddBase;
    default Modifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default Modifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(Modifier);
};

/**
 * The building discount. DoubleDropChance_Building is already "chance to place a
 * building piece without paying for it" rather than a chance at a second copy -
 * see UBuildingComponent::AttemptDoubleDrop, which skips PayBuildingCost on a
 * successful roll, and the game's own "Vyr's Generosity" unlock, which reads
 * "Grants a 25% chance to place Building pieces at no cost".
 */
UCLASS()
class UPassiveSkillGE_BuildingDiscount : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo Modifier;
    default Modifier.Attribute = UPlayerModifierAttributeSet::GetDoubleDropChance_BuildingAttribute();
    default Modifier.ModifierOp = EGameplayModOp::AddBase;
    default Modifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default Modifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(Modifier);
};

// The three work-speed attributes are a fraction of the recipe's time removed:
// UCraftingComponent::CalculateCraftingDuration multiplies RefineTime by
// (1 - ExtraSpeed) and clamps the total to 0.95, so these can never make a craft
// instant no matter how high the skill goes.
UCLASS()
class UPassiveSkillGE_CraftingSpeed : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo Modifier;
    default Modifier.Attribute = UWorkerAttributeSet::GetCraftingSpeedAttribute();
    default Modifier.ModifierOp = EGameplayModOp::AddBase;
    default Modifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default Modifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(Modifier);
};

UCLASS()
class UPassiveSkillGE_CookingSpeed : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo Modifier;
    default Modifier.Attribute = UWorkerAttributeSet::GetCookingSpeedAttribute();
    default Modifier.ModifierOp = EGameplayModOp::AddBase;
    default Modifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default Modifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(Modifier);
};

UCLASS()
class UPassiveSkillGE_AlchemySpeed : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo Modifier;
    default Modifier.Attribute = UWorkerAttributeSet::GetAlchemySpeedAttribute();
    default Modifier.ModifierOp = EGameplayModOp::AddBase;
    default Modifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default Modifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(Modifier);
};

/**
 * Bonding chance. Bonding_Element is the all-elements multiplier at the root of
 * UPlayerBondingAttributeSet's lookup: GetBondingModifier multiplies the
 * element-specific attribute by this one, so raising it raises the odds for
 * every spirit rather than one element's.
 */
UCLASS()
class UPassiveSkillGE_BondingChance : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo Modifier;
    default Modifier.Attribute = UPlayerBondingAttributeSet::GetBonding_ElementAttribute();
    default Modifier.ModifierOp = EGameplayModOp::AddBase;
    default Modifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default Modifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(Modifier);
};

/**
 * Max health, as a share of whatever max health has already grown to - hence
 * MultiplyAdditive rather than AddBase, which would be a share of the raw base
 * value and would ignore every Luminary and level-up that got the player here.
 *
 * Re-applying this when the skill levels is safe: UHealthAttributeSet's
 * PostAttributeChange keeps the player's health *percentage* steady as max
 * health moves, so the brief removal before a re-apply costs nothing.
 */
UCLASS()
class UPassiveSkillGE_MaxHealth : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo Modifier;
    default Modifier.Attribute = UHealthAttributeSet::GetMaxHealthAttribute();
    default Modifier.ModifierOp = EGameplayModOp::MultiplyAdditive;
    default Modifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default Modifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(Modifier);
};

/**
 * The broom, in one effect with three modifiers because all three move at the
 * same rate: cruise speed, boost speed, and the boost reservoir.
 *
 * MaxSpeed and BoostSpeed are the two speeds UHercBroomMode actually flies at
 * (`BroomState.bIsBoosting ? BoostSpeed : MaxSpeed`). MaxPower is the broom's
 * stamina bar - boosting drains Power at BoostPowerConsumeRate and stops dead
 * when it hits zero - so a bigger pool is a longer boost, which is what "broom
 * sprint stamina" means on a broom.
 */
UCLASS()
class UPassiveSkillGE_Broom : UGameplayEffect
{
    default DurationPolicy = EGameplayEffectDurationType::Infinite;

    private FGameplayModifierInfo MaxSpeedModifier;
    default MaxSpeedModifier.Attribute = UBroomAttributeSet::GetMaxSpeedAttribute();
    default MaxSpeedModifier.ModifierOp = EGameplayModOp::MultiplyAdditive;
    default MaxSpeedModifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default MaxSpeedModifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(MaxSpeedModifier);

    private FGameplayModifierInfo BoostSpeedModifier;
    default BoostSpeedModifier.Attribute = UBroomAttributeSet::GetBoostSpeedAttribute();
    default BoostSpeedModifier.ModifierOp = EGameplayModOp::MultiplyAdditive;
    default BoostSpeedModifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default BoostSpeedModifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(BoostSpeedModifier);

    private FGameplayModifierInfo MaxPowerModifier;
    default MaxPowerModifier.Attribute = UBroomAttributeSet::GetMaxPowerAttribute();
    default MaxPowerModifier.ModifierOp = EGameplayModOp::MultiplyAdditive;
    default MaxPowerModifier.ModifierMagnitude.MagnitudeCalculationType = EGameplayEffectMagnitudeCalculation::SetByCaller;
    default MaxPowerModifier.ModifierMagnitude.SetByCallerMagnitude.DataTag = GameplayTags::Effects_Set_Magnitude;
    default Modifiers.Add(MaxPowerModifier);
};

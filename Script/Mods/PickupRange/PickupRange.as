/**
 * Pickup range: how far away loose items are hoovered up from.
 *
 * Felling a tree scatters a dozen separate logs, and vanilla makes you walk
 * over each one. This widens the window that does the hoovering, so a single
 * pass through the pile collects the lot.
 *
 * How the vanilla pickup works, and therefore what this widens: a loose item is
 * an AItemPickup carrying a UInteractableComponent (a capsule on the
 * "Interactable" collision profile) whose interaction is
 * UInteraction_AddToInventory with InteractionType = OnOverlap. The player's own
 * UInteractableComponent is the volume UInteractorComponent watches, so the item
 * is collected the moment the two capsules touch - vanilla's 100cm item capsule
 * plus the player's 150cm one, i.e. about 2.5 metres. Growing the *item's*
 * capsule is what this mod does, and it is deliberately the item's rather than
 * the player's: the player's capsule is also what the interact key picks its
 * target from, so widening that would let E reach distant chests and NPCs.
 * Nothing else keys off an item pickup's capsule, and UInteraction's own
 * IsInRange check is measured from the same two capsules' bounds, so it widens
 * in step and no further.
 *
 * Applied from two places, which between them cover every pickup:
 *   - A one-line hook in AItemPickup::BeginPlay (tools/patch_game_scripts.py)
 *     sizes each item as it appears. Pickups are spawned from C++
 *     (UItemStack::SpawnPickup), so there is no script-side spawn to listen to,
 *     and a hook beats polling for them - an open world holds thousands of
 *     actors and only a handful are ever loose items.
 *   - UPickupRangeSubsystem below, which re-sizes everything already lying
 *     around when the slider moves.
 */
namespace PickupRange
{
    // Centimetres per metre, since the setting reads in metres and the capsule
    // is in Unreal units.
    const float CmPerMeter = 100.0f;

    // The slider's ceiling. A loose item at the far end is collected from about
    // 17 metres (this plus the two vanilla capsules), which is already further
    // than most scatter patterns reach.
    const int MaxBonusMeters = 15;

    // How much wider than vanilla the capsules should currently be, in
    // centimetres. Zero when the feature is switched off, which is what makes
    // the off switch restore vanilla rather than merely stop updating.
    float GetBonusCm()
    {
        if (!ModSettings::PickupRangeEnabled.GetBool())
            return 0.0f;

        const int Meters = Math::Clamp(ModSettings::PickupRangeBonusMeters.GetInt(), 0, MaxBonusMeters);
        return float(Meters) * CmPerMeter;
    }

    /**
     * Sizes a pickup that has just come into the world.
     *
     * Called from AItemPickup::BeginPlay, i.e. before anything here has touched
     * this actor, so whatever the capsule reads now is the size its own class
     * ships with - vanilla is 100/100, but a Blueprint subclass is free to set
     * its own and this keeps that difference intact.
     *
     * Both halves of the capsule grow by the same amount, so the shape stays as
     * round as the game made it. That does mean the reach grows upwards and
     * downwards too, which is wanted: logs roll downhill.
     */
    void ApplyToNewPickup(AItemPickup Pickup)
    {
        if (Pickup == nullptr || Pickup.InteractableComponent == nullptr)
            return;

        Resize(Pickup.InteractableComponent, GetBonusCm());
    }

    // Adds Delta to both halves of a capsule, leaving it alone when there is
    // nothing to change - SetCapsuleSize re-runs the overlap test, which is
    // exactly what collects items that the wider capsule now reaches, and
    // exactly what shouldn't happen on a no-op.
    void Resize(UInteractableComponent Capsule, float Delta)
    {
        if (Capsule == nullptr || Math::IsNearlyZero(Delta))
            return;

        const float Radius = Math::Max(Capsule.GetUnscaledCapsuleRadius() + Delta, 1.0f);
        const float HalfHeight = Math::Max(Capsule.GetUnscaledCapsuleHalfHeight() + Delta, 1.0f);
        Capsule.SetCapsuleSize(Radius, HalfHeight, true);
    }
}

/**
 * Keeps the items already on the ground in step with the slider.
 *
 * It does nothing at all while the setting is untouched: one integer compare
 * per tick, and a sweep over the loose items only when the number has actually
 * moved. The sweep works in deltas - every pickup in the world is carrying the
 * previous bonus, so the change is the difference between the two - which keeps
 * per-class vanilla sizes intact without this having to remember any of them.
 *
 * World subsystems are instantiated automatically by the engine for every
 * world, so this file only needs to exist under the Angelscript root for the
 * mod to be installed.
 *
 * Deliberately not server-gated. The overlap that collects an item is handled
 * on the server (UInteractorComponent::OnBeginOverlap), so in a single-player
 * game or on a listen server the host is who matters; running it on a client
 * too is harmless, since nothing else reads an item pickup's capsule, and it
 * keeps the two ends describing the same world.
 */
class UPickupRangeSubsystem : UScriptWorldSubsystem
{
    // -1 means "nothing applied yet": the first tick adopts whatever the
    // setting says without sweeping, because every pickup in the world was
    // already sized to it by the BeginPlay hook.
    private float AppliedBonusCm = -1.0f;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        const float BonusCm = PickupRange::GetBonusCm();
        if (Math::IsNearlyEqual(BonusCm, AppliedBonusCm, 0.01f))
            return;

        const bool bFirstTick = AppliedBonusCm < 0.0f;
        const float Delta = BonusCm - AppliedBonusCm;
        AppliedBonusCm = BonusCm;

        if (bFirstTick)
            return;

        ResizeLooseItems(Delta);
    }

    private void ResizeLooseItems(float Delta)
    {
        TArray<AItemPickup> Pickups;
        GetAllActorsOfClass(AItemPickup, Pickups);

        int Resized = 0;
        for (AItemPickup Pickup : Pickups)
        {
            if (!IsValid(Pickup) || Pickup.InteractableComponent == nullptr)
                continue;

            PickupRange::Resize(Pickup.InteractableComponent, Delta);
            Resized++;
        }

        // Log-only: on-screen debug text is compiled out of this Shipping build.
        const int Meters = Math::RoundToInt(AppliedBonusCm / PickupRange::CmPerMeter);
        System::PrintString(f"[WitchspireMod] PickupRange: +{Meters}m, re-sized {Resized} loose item(s)", false, true);
    }
}

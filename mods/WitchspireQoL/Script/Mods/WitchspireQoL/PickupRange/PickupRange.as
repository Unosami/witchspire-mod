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
 * Applied from three places, which between them cover every pickup:
 *   - A one-line hook in AItemPickup::BeginPlay (tools/hooks.json) sizes each
 *     item as it appears. Pickups are spawned from C++
 *     (UItemStack::SpawnPickup), so there is no script-side spawn to listen to,
 *     and a hook beats polling for them - an open world holds thousands of
 *     actors and only a handful are ever loose items.
 *   - A second hook at the end of AItemPickup::InitializeInteractionsFromItem-
 *     Definition, which collects an item that appeared with a player already in
 *     range - something the overlap that normally collects items cannot do. See
 *     CollectIfAlreadyInRange for why.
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
        if (!QoLSettings::PickupRangeEnabled.GetBool())
            return 0.0f;

        const int Meters = Math::Clamp(QoLSettings::PickupRangeBonusMeters.GetInt(), 0, MaxBonusMeters);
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
     *
     * One ordering wrinkle: a pickup restored from a world save runs ActorLoaded
     * -> Init() before BeginPlay, so CollectIfAlreadyInRange runs for it while
     * the capsule is still vanilla-sized and only reaches vanilla's own 2.5m.
     * Items further out stay put until walked into, on world load only, which is
     * not worth carrying a per-actor "have I been sized yet" flag for.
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

    /**
     * Collects an item that appeared with a player already inside its range.
     *
     * Called from the end of AItemPickup::InitializeInteractionsFromItem-
     * Definition, i.e. the first moment the pickup has an interaction to run,
     * and the moment after which nothing re-asks the question:
     *
     * Collection is edge-triggered. UInteractorComponent::OnBeginOverlap is what
     * runs the interaction, and an overlap only begins once. An actor's overlaps
     * are computed while it spawns, which is before BeginPlay, which is before
     * Init() gives the pickup its UInteraction_AddToInventory - so for an item
     * that appears with a player already in range, the one overlap event it will
     * ever get arrives while UInteractableComponent::Interact has nothing to
     * call and returns false. Nothing retries, and the capsules stay overlapped,
     * so the only way to get another begin-overlap is to leave the range
     * entirely and walk back in. That is vanilla's behaviour too - drop an item
     * and it stays at your feet - but vanilla's range is about 2.5m, where this
     * mod's is wide enough that half a felled tree lands inside it.
     *
     * So this runs the interaction the lost event would have run, which is the
     * two lines OnBeginOverlap runs on the server and nothing more: the overlap
     * bookkeeping those events do has already happened, correctly, and the
     * interactor's own AvailableInteractables list is deliberately left alone.
     * PerformInteraction re-checks everything that matters - that the player can
     * carry the item, that the interaction type matches, that the two capsules
     * really are within range - so an item that cannot be collected is simply
     * left lying there, exactly as before.
     *
     * Left alone while a menu layer is up, which is the one case where an item
     * appearing at the player's feet is deliberate: everything the game drops on
     * your behalf - the Drop action, dragging a stack out of the window, emptying
     * a familiar slot - happens from a screen in EUILayer::Menu or GameMenu, and
     * loot from chopping, mining, harvesting and building refunds does not. On a
     * listen server that reads the host's menus, so a remote client's own drop
     * can be picked straight back up; the setting switches this off for anyone
     * that minds.
     */
    void CollectIfAlreadyInRange(AItemPickup Pickup)
    {
        if (Pickup == nullptr || Pickup.InteractableComponent == nullptr)
            return;

        // The caller is inside Init()'s own server branch, so this is belt and
        // braces - but PerformInteraction is a Server UFUNCTION, and calling it
        // from a client would send an RPC rather than collect anything.
        if (!System::IsServer())
            return;

        if (!QoLSettings::PickupRangeCollectOnSpawn.GetBool())
            return;

        // Nothing to make up for when the mod is adding no range: vanilla's
        // behaviour inside vanilla's own window is left exactly as it is.
        if (Math::IsNearlyZero(GetBonusCm()))
            return;

        if (QoLKeys::IsGameMenuOpen())
            return;

        UInteractableComponent Capsule = Pickup.InteractableComponent;

        // Asked of the item's own capsule, so "in range" means the same thing
        // here as it does to the overlap that would normally have collected it.
        TArray<AActor> Overlapping;
        Capsule.GetOverlappingActors(Overlapping, APlayerCharacter);

        for (AActor Player : Overlapping)
        {
            UInteractorComponent Interactor = UInteractorComponent::Get(Player);
            if (Interactor == nullptr)
                continue;

            const FInteractionContext Context(Interactor, Capsule, EInteractionType::OnOverlap);
            Interactor.PerformInteraction(Capsule, Context);

            // Collected: the pickup destroyed itself from inside that call, so
            // there is nothing left to offer anyone else.
            if (!IsValid(Pickup))
                return;
        }
    }
}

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
 * Two one-line hooks in AItemPickup (tools/hooks.json) feed UPickupRangeSubsystem
 * below, which owns everything else:
 *   - AItemPickup::BeginPlay registers the pickup. Pickups are spawned from C++
 *     (UItemStack::SpawnPickup), so there is no script-side spawn to listen to,
 *     and a hook beats sweeping the world on a timer - an open world holds
 *     thousands of actors and only a handful are ever loose items.
 *   - AItemPickup::ActorLoaded marks a pickup as restored from the world save
 *     rather than newly dropped, so reloading a world doesn't hoover up
 *     everything the player deliberately left lying around. ActorLoaded runs
 *     before BeginPlay, so the mark is always in place by the time it matters.
 *
 * The subsystem then does the two things that have to happen off the spawn call
 * stack: see UPickupRangeSubsystem::CollectPass for collecting an item that
 * appeared with a player already in range, and PruneAndResizePass for re-sizing
 * everything already on the ground when the slider moves.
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

    // How long a freshly dropped item keeps being offered to the players
    // standing in its range, measured from the frame its interaction became
    // usable rather than from the frame it appeared - see
    // UPickupRangeSubsystem::CollectPass. One tick is very nearly always enough
    // once the interaction exists; the window is what covers an inventory that
    // was briefly full and an item still settling under physics. An item still
    // uncollected at the end of it is left to vanilla, i.e. to the next time a
    // player walks into it.
    const float CollectWindowSeconds = 2.0f;

    // How long an item is given to acquire its UInteraction_AddToInventory at
    // all. A pickup whose item definition is still streaming in gets its
    // interaction from UItemSubsystem::OnAssetsLoaded an unbounded number of
    // frames later, so the wait cannot be the collect window itself without the
    // window being spent before there was ever anything to run - which is what
    // the 0.5s single window used to do to a burst of loot. Ten seconds is long
    // enough for any load and short enough that a pickup that is never going to
    // be collectable stops being asked about.
    const float InteractionWaitSeconds = 10.0f;

    // What one collect attempt came to, so the counters behind the diagnostic
    // checkbox can report per-item outcomes rather than per-tick ones. Plain
    // constants rather than an enum because this Angelscript fork only accepts
    // const globals and these never leave the file.
    const int OutcomeCollected = 0;
    const int OutcomeNoInteraction = 1;
    const int OutcomeNoPlayerInRange = 2;
    const int OutcomeRefused = 3;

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

    // Called from AItemPickup::BeginPlay for every loose item in the world.
    void OnPickupBeginPlay(AItemPickup Pickup)
    {
        UPickupRangeSubsystem Subsystem = UPickupRangeSubsystem::Get();
        if (Subsystem == nullptr)
            return;

        Subsystem.Register(Pickup);
    }

    // Called from AItemPickup::ActorLoaded, which runs for pickups the world
    // save is restoring and not for ones that have just been dropped.
    void OnPickupLoadedFromSave(AItemPickup Pickup)
    {
        UPickupRangeSubsystem Subsystem = UPickupRangeSubsystem::Get();
        if (Subsystem == nullptr)
            return;

        Subsystem.MarkRestoredFromSave(Pickup);
    }
}

// One tracked loose item: the capsule size its own class shipped with, so the
// capsule can be set to an absolute size rather than nudged by a delta, and the
// deadline for the collect attempts described in CollectPass.
USTRUCT()
struct FTrackedPickup
{
    UPROPERTY()
    AItemPickup Pickup = nullptr;

    UPROPERTY()
    float VanillaRadius = 0.0f;

    UPROPERTY()
    float VanillaHalfHeight = 0.0f;

    // Whether this item is one the mod should offer to the players already
    // standing in its range. False is "never try", which is what a deliberate
    // drop, a save-restored item and a switched-off feature all get, and it is
    // decided once at Register and never revisited - so an item passed over
    // when it landed stays passed over.
    UPROPERTY()
    bool bWantsCollect = false;

    // When to stop waiting for the pickup to acquire an interaction at all.
    // Negative once the wait is over, one way or the other.
    UPROPERTY()
    float InteractionReadyByWorldTime = -1.0f;

    // When to stop offering an item whose interaction *is* ready. Negative
    // until the interaction turns up, which is what keeps a slow-loading item
    // from spending its whole window before there was anything to run.
    UPROPERTY()
    float CollectUntilWorldTime = -1.0f;

    // Why the most recent attempt came to nothing, banked so that an item which
    // runs out of window is counted once, for the reason it actually failed on,
    // rather than once per tick.
    UPROPERTY()
    int LastOutcome = PickupRange::OutcomeNoInteraction;
};

/**
 * Owns every loose item in the world that this feature has touched.
 *
 * World subsystems are instantiated automatically by the engine for every
 * world, so this file only needs to exist under the Angelscript root for the
 * mod to be "installed" - beyond the two hooks that call into it, no
 * registration or edits to other files are required.
 */
class UPickupRangeSubsystem : UScriptWorldSubsystem
{
    // Every live pickup, including ones that are currently vanilla-sized: the
    // off switch has to be able to find them again to restore vanilla, and the
    // slider has to be able to find them again to re-size them.
    UPROPERTY()
    private TArray<FTrackedPickup> Tracked;

    // Pickups that AItemPickup::ActorLoaded has seen but BeginPlay has not yet,
    // which is a window of exactly one call. Drained by Register.
    UPROPERTY()
    private TArray<AItemPickup> RestoredFromSave;

    // The bonus every tracked capsule is currently sized for. Registration uses
    // this rather than the live console variable so that PruneAndResizePass stays
    // the only thing that ever changes a capsule's size: a pickup that spawns in
    // the same frame as a slider move would otherwise take the new size at
    // BeginPlay and then be re-sized a second time on the next tick.
    private float AppliedBonusCm = 0.0f;
    private bool bAppliedBonusKnown = false;

    // Counters behind the diagnostic checkbox in the settings menu. On-screen
    // debug text is compiled out of this Shipping build and there is no log file
    // to read, so the menu is the only place a mod can report. See
    // GetDiagnosticCounts.
    private int DebugAppeared = 0;
    private int DebugCollected = 0;
    private int DebugGaveUpNoPlayerInRange = 0;
    private int DebugGaveUpNoInteraction = 0;
    private int DebugGaveUpRefused = 0;
    private int DebugAbortedPasses = 0;

    // Where the next collect pass starts in Tracked. Advanced past each item
    // *before* that item is attempted, so a pass that never returns resumes at
    // the item after the one that killed it - see CollectPass.
    private int CollectCursor = 0;

    // Raised for the duration of a collect pass. Finding it still raised at the
    // start of the next one means the previous pass did not return, which in
    // this build means a script error inside the game's own code unwound it.
    private bool bCollectPassInFlight = false;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        // Collection is a server-side act - PerformInteraction is a Server
        // UFUNCTION, and calling it from a client would send an RPC rather than
        // collect anything - but re-sizing capsules is cosmetic-ish collision
        // work that both sides want, so only CollectPass is gated.
        PruneAndResizePass();

        if (System::IsServer())
            CollectPass();
    }

    /**
     * Takes ownership of a pickup that has just come into the world, and sizes
     * it.
     *
     * Called from AItemPickup::BeginPlay, i.e. before anything here has touched
     * this actor, so whatever the capsule reads now is the size its own class
     * ships with - vanilla is 100/100, but a Blueprint subclass is free to set
     * its own and recording it per-actor keeps that difference intact.
     *
     * Both halves of the capsule grow by the same amount, so the shape stays as
     * round as the game made it. That does mean the reach grows upwards and
     * downwards too, which is wanted: logs roll downhill.
     */
    void Register(AItemPickup Pickup)
    {
        if (Pickup == nullptr || Pickup.InteractableComponent == nullptr)
            return;

        // Two scans collapsed into one for the common case. A newly dropped
        // pickup is not in this list at all, and a loot burst registers a dozen
        // of them in a single frame.
        const bool bRestoredFromSave = RestoredFromSave.Contains(Pickup);
        if (bRestoredFromSave)
            RestoredFromSave.Remove(Pickup);

        if (FindTracked(Pickup) >= 0)
            return;

        EnsureAppliedBonusKnown();

        FTrackedPickup Entry;
        Entry.Pickup = Pickup;
        Entry.VanillaRadius = Pickup.InteractableComponent.GetUnscaledCapsuleRadius();
        Entry.VanillaHalfHeight = Pickup.InteractableComponent.GetUnscaledCapsuleHalfHeight();
        Entry.bWantsCollect = false;
        Entry.InteractionReadyByWorldTime = -1.0f;
        Entry.CollectUntilWorldTime = -1.0f;

        if (ShouldCollectOnAppearing(bRestoredFromSave))
        {
            // Only the wait for an interaction starts here. The collect window
            // itself starts when that interaction turns up, which for an item
            // whose definition is still streaming in can be many frames later.
            Entry.bWantsCollect = true;
            Entry.InteractionReadyByWorldTime = Game::GetWorldTimeSeconds() + PickupRange::InteractionWaitSeconds;
            DebugAppeared += 1;
        }

        Tracked.Add(Entry);
        ApplySize(Entry);
    }

    // Remembers that this pickup is the world save putting something back,
    // rather than something that has just been dropped. ActorLoaded runs before
    // BeginPlay, so Register always sees the mark.
    void MarkRestoredFromSave(AItemPickup Pickup)
    {
        if (Pickup == nullptr)
            return;

        RestoredFromSave.AddUnique(Pickup);
    }

    /**
     * Whether an item appearing right now should be offered to the players
     * already standing in its range, rather than waiting to be walked into.
     *
     * Reloading a world is not loot appearing: everything the player
     * deliberately left on the ground comes back through ActorLoaded, and
     * hoovering the lot up on load would be a nasty surprise.
     *
     * Neither is a deliberate drop, which is told apart from loot by "was a HUD
     * menu layer open when it appeared" - every drop the game makes on the
     * player's behalf (the Drop action, dragging a stack out of the window,
     * emptying a familiar slot) comes from a screen in EUILayer::Menu or
     * GameMenu, and loot from chopping, mining, harvesting and building refunds
     * does not. On a listen server that reads the host's menus, so a remote
     * client's own drop can be picked straight back up; the setting switches the
     * whole behaviour off for anyone that minds.
     *
     * And there is nothing to make up for when the mod is adding no range:
     * vanilla's behaviour inside vanilla's own window is left exactly as it is.
     */
    private bool ShouldCollectOnAppearing(bool bRestoredFromSave) const
    {
        if (bRestoredFromSave)
            return false;

        if (!QoLSettings::PickupRangeCollectOnSpawn.GetBool())
            return false;

        if (Math::IsNearlyZero(AppliedBonusCm))
            return false;

        if (QoLKeys::IsGameMenuOpen())
            return false;

        return true;
    }

    /**
     * Collects items that appeared with a player already inside their range.
     *
     * This is the half of the feature that cannot be done from the spawn call
     * stack, for two reasons.
     *
     * The first is why it has to happen at all. Collection is edge-triggered:
     * UInteractorComponent::OnBeginOverlap is the only thing that runs an
     * OnOverlap interaction, and an overlap only begins once. An actor's
     * overlaps are computed while it spawns, which is before BeginPlay, which is
     * before Init() gives the pickup its UInteraction_AddToInventory - so for an
     * item that appears with a player already in range, the one overlap event it
     * will ever get arrives while UInteractableComponent::Interact has nothing to
     * call and returns false. Nothing retries, and the capsules stay overlapped,
     * so the only way to get another begin-overlap is to leave the range
     * entirely and walk back in. That is vanilla's behaviour too - drop an item
     * and it stays at your feet - but vanilla's range is about 2.5m, where this
     * mod's is wide enough that half a felled tree lands inside it.
     *
     * The second is why it waits for a tick. Loot arrives in a burst:
     * ULootComponent::DropLoot spawns every rolled stack in one loop, so each
     * pickup's BeginPlay runs inside that loop, nested inside SpawnActor. Picking
     * an item up destroys it (UInteraction_AddToInventory broadcasts, AItemPickup
     * ::OnAddedToInventory calls DestroyActor), and doing that from inside the
     * actor's own BeginPlay means destroying a half-spawned actor part way
     * through someone else's loop. Deferring to the next tick takes the whole
     * thing out of that call stack: by then every pickup in the burst exists,
     * each has had Init() run, and each can be offered on its own terms.
     *
     * Two things about a burst in particular, both learned from kills that drop
     * five things and leave two of them lying there. The collect window does not
     * start until the pickup actually has an interaction to run, because a
     * pickup still waiting on UItemSubsystem::OnAssetsLoaded has nothing to
     * offer and would otherwise spend the whole window waiting; and the pass
     * resumes where the last one left off rather than restarting at the front,
     * because an Angelscript error raised inside the game's own code unwinds
     * every frame up to Tick, and a pass that always restarts at index 0 would
     * keep rediscovering the same bad item and never reach the ones behind it.
     *
     * What each attempt runs is the two lines UInteractorComponent::OnBeginOverlap
     * runs on the server, and nothing more: the overlap bookkeeping those events
     * do has already happened, correctly, and the interactor's own
     * AvailableInteractables list is deliberately left alone (OnBeginOverlap
     * appends to it, and the duplicate would only be removed once on
     * end-overlap). PerformInteraction re-checks everything that matters - that
     * the player can carry the item, that the interaction type matches, that the
     * two capsules really are within range - so an item that cannot be collected
     * is simply left lying there, exactly as before.
     */
    private void CollectPass()
    {
        // A pass that is still "in flight" when the next one starts did not
        // return: an Angelscript error inside the game's own code - the
        // inventory-changed listeners reachable from AddItemStack throw a null
        // pointer access in this build - unwinds every frame between the error
        // and Tick. Nothing script-side can catch that, so the only defences
        // are to notice it and to make sure it costs one item rather than all
        // of them.
        if (bCollectPassInFlight)
            DebugAbortedPasses += 1;

        bCollectPassInFlight = true;

        const float Now = Game::GetWorldTimeSeconds();
        const int Count = Tracked.Num();

        if (Count <= 0)
        {
            CollectCursor = 0;
            bCollectPassInFlight = false;
            return;
        }

        // Pruning can have shortened the array since the last pass.
        if (CollectCursor < 0 || CollectCursor >= Count)
            CollectCursor = 0;

        const int Start = CollectCursor;

        for (int Step = 0; Step < Count; Step++)
        {
            // Hand-rolled wrap rather than a modulo: Step is below Count, so
            // one subtraction always suffices, and this fork is fussy about
            // integer arithmetic.
            int Index = Start + Step;
            if (Index >= Count)
                Index -= Count;

            // Advanced before the attempt rather than after it. If the attempt
            // below never returns, the next tick starts at the item after this
            // one, so one unlucky item cannot starve the rest of a burst -
            // which is exactly the shape of "a kill drops five things and two
            // of them are left on the ground".
            CollectCursor = Index + 1;
            if (CollectCursor >= Count)
                CollectCursor = 0;

            CollectOne(Index, Now);
        }

        bCollectPassInFlight = false;
    }

    // One entry's turn in the pass above: the window bookkeeping, then the
    // attempt. Split out of the loop so the loop reads as what it is about -
    // the order items are attempted in, and surviving one that goes wrong.
    private void CollectOne(int Index, float Now)
    {
        if (!Tracked[Index].bWantsCollect)
            return;

        // Gone for some other reason - the pickup timeout, most likely, or
        // collected by vanilla. Nothing to collect and nothing to count.
        if (!IsValid(Tracked[Index].Pickup))
        {
            Tracked[Index].bWantsCollect = false;
            return;
        }

        UInteractableComponent Capsule = Tracked[Index].Pickup.InteractableComponent;
        const bool bInteractionReady = (Capsule != nullptr && Capsule.GetInteraction() != nullptr);

        if (!bInteractionReady)
        {
            // Still mid-Init, or still waiting on UItemSubsystem to finish
            // loading the item definition. There is nothing to run yet, and -
            // the fix for loot bursts - no window is being spent either.
            if (Now > Tracked[Index].InteractionReadyByWorldTime)
            {
                Tracked[Index].bWantsCollect = false;
                RecordGaveUp(PickupRange::OutcomeNoInteraction);
            }
            return;
        }

        // First tick on which there is something to run: the window starts now.
        if (Tracked[Index].CollectUntilWorldTime < 0.0f)
            Tracked[Index].CollectUntilWorldTime = Now + PickupRange::CollectWindowSeconds;

        if (Now > Tracked[Index].CollectUntilWorldTime)
        {
            Tracked[Index].bWantsCollect = false;
            RecordGaveUp(Tracked[Index].LastOutcome);
            return;
        }

        const int Outcome = TryCollect(Tracked[Index].Pickup);
        Tracked[Index].LastOutcome = Outcome;

        if (Outcome == PickupRange::OutcomeCollected)
        {
            Tracked[Index].bWantsCollect = false;
            DebugCollected += 1;
        }
    }

    // One attempt at one pickup. Anything but OutcomeCollected is a normal
    // outcome rather than a failure: an interaction that is not ready yet, or a
    // player who has not finished arriving, gets another go next tick.
    private int TryCollect(AItemPickup Pickup)
    {
        if (!IsValid(Pickup))
            return PickupRange::OutcomeCollected;

        UInteractableComponent Capsule = Pickup.InteractableComponent;
        if (Capsule == nullptr)
            return PickupRange::OutcomeNoInteraction;

        UInteraction Interaction = Capsule.GetInteraction();
        if (Interaction == nullptr)
            return PickupRange::OutcomeNoInteraction;

        // Asked of the item's own capsule, so "in range" means the same thing
        // here as it does to the overlap that would normally have collected it.
        TArray<AActor> Overlapping;
        Capsule.GetOverlappingActors(Overlapping, APlayerCharacter);

        if (Overlapping.IsEmpty())
            return PickupRange::OutcomeNoPlayerInRange;

        for (AActor Player : Overlapping)
        {
            UInteractorComponent Interactor = UInteractorComponent::Get(Player);
            if (Interactor == nullptr)
                continue;

            // Asked here rather than left to the interaction, which checks the
            // same thing but announces the answer: CanAddItemStack defaults to
            // broadcasting OnAttemptedToAddItemToFullInventory, so letting the
            // game decide would fire the "inventory full" warning once per item
            // per tick for the whole window. See CanPlayerTakePickup.
            if (!CanPlayerTakePickup(Player, Interaction))
                continue;

            const FInteractionContext Context(Interactor, Capsule, EInteractionType::OnOverlap);
            Interactor.PerformInteraction(Capsule, Context);

            // Collected: the pickup destroyed itself from inside that call, so
            // there is nothing left to offer anyone else.
            if (!IsValid(Pickup))
                return PickupRange::OutcomeCollected;
        }

        // In range, interaction ready, and still not collected - a full
        // inventory, most likely. Worth another go while the window lasts,
        // since the player may well make room.
        return PickupRange::OutcomeRefused;
    }

    /**
     * Whether this player could actually take what the pickup is offering.
     *
     * The interaction asks this itself - UInteraction_AddToInventory::
     * OnInteractServer gates on CanAddItemStack / CanAddItemsByTag - but the
     * bound signature is CanAddItemStack(ItemStack, bBroadcastResult = true),
     * and the broadcast it defaults to is what drives the game's "inventory
     * full" warning. The collect attempts repeat every tick for the length of
     * the window, so going through the interaction with a full inventory means
     * one warning per item per tick. Asking the same question with the
     * broadcast off, first, keeps a full inventory quiet and still ends in
     * exactly the outcome the interaction would have reached.
     *
     * Anything that is not an add-to-inventory interaction - the
     * UInteraction_ConsumeEffects that consume-on-pickup items carry - is let
     * through to be judged by the interaction itself, which is the only thing
     * that knows what it needs.
     */
    private bool CanPlayerTakePickup(AActor Player, UInteraction Interaction) const
    {
        UInteraction_AddToInventory AddInteraction = Cast<UInteraction_AddToInventory>(Interaction);
        if (AddInteraction == nullptr)
            return true;

        UInventoryComponent Inventory = UInventoryComponent::Get(Player);
        if (Inventory == nullptr)
            return false;

        if (AddInteraction.ItemStack != nullptr)
            return Inventory.CanAddItemStack(AddInteraction.ItemStack, false);

        if (!AddInteraction.ItemTag.IsValid() || AddInteraction.Quantity <= 0)
            return false;

        const UItemDefinition ItemDefinition = UItemSubsystem::GetItemDefinition(AddInteraction.ItemTag);
        if (ItemDefinition == nullptr)
            return false;

        return Inventory.CanAddItemsByDefinition(ItemDefinition, AddInteraction.Quantity, false);
    }

    private void RecordGaveUp(int Outcome)
    {
        if (Outcome == PickupRange::OutcomeNoPlayerInRange)
            DebugGaveUpNoPlayerInRange += 1;
        else if (Outcome == PickupRange::OutcomeRefused)
            DebugGaveUpRefused += 1;
        else
            DebugGaveUpNoInteraction += 1;
    }

    // Drops pickups that have been collected or timed out, and re-sizes the rest
    // when the slider has moved. Both passes walk the same array, so they share
    // one loop.
    private void PruneAndResizePass()
    {
        EnsureAppliedBonusKnown();

        const float BonusCm = PickupRange::GetBonusCm();
        const bool bBonusChanged = !Math::IsNearlyEqual(BonusCm, AppliedBonusCm);
        AppliedBonusCm = BonusCm;

        for (int Index = Tracked.Num() - 1; Index >= 0; Index--)
        {
            if (!IsValid(Tracked[Index].Pickup) || Tracked[Index].Pickup.InteractableComponent == nullptr)
            {
                Tracked.RemoveAt(Index);
                continue;
            }

            if (bBonusChanged)
                ApplySize(Tracked[Index]);
        }

        // Pickups whose BeginPlay never arrived after all - a streamed-out level,
        // say. Harmless to keep, but there is no reason to.
        for (int Index = RestoredFromSave.Num() - 1; Index >= 0; Index--)
        {
            if (!IsValid(RestoredFromSave[Index]))
                RestoredFromSave.RemoveAt(Index);
        }
    }

    // Sets a capsule to its own class's size plus the current bonus. Absolute
    // rather than relative on purpose: a delta applied twice, or missed once,
    // would leave that item permanently the wrong size with nothing to notice it.
    private void ApplySize(const FTrackedPickup& Entry)
    {
        if (!IsValid(Entry.Pickup) || Entry.Pickup.InteractableComponent == nullptr)
            return;

        const float Radius = Math::Max(Entry.VanillaRadius + AppliedBonusCm, 1.0f);
        const float HalfHeight = Math::Max(Entry.VanillaHalfHeight + AppliedBonusCm, 1.0f);

        UInteractableComponent Capsule = Entry.Pickup.InteractableComponent;
        if (Math::IsNearlyEqual(Capsule.GetUnscaledCapsuleRadius(), Radius)
            && Math::IsNearlyEqual(Capsule.GetUnscaledCapsuleHalfHeight(), HalfHeight))
        {
            return;
        }

        // bUpdateOverlaps: the widened capsule has to re-run the overlap test,
        // both so the player's interactor learns about items it now reaches and
        // so a narrowed one stops claiming items it no longer does.
        Capsule.SetCapsuleSize(Radius, HalfHeight, true);
    }

    private int FindTracked(AItemPickup Pickup) const
    {
        for (int Index = 0; Index < Tracked.Num(); Index++)
        {
            if (Tracked[Index].Pickup == Pickup)
                return Index;
        }

        return -1;
    }

    private void EnsureAppliedBonusKnown()
    {
        if (bAppliedBonusKnown)
            return;

        AppliedBonusCm = PickupRange::GetBonusCm();
        bAppliedBonusKnown = true;
    }

    // Read by the settings menu's diagnostic lines, split in two so neither
    // overflows the panel. "appeared" counts items that landed with the
    // collect-on-appearing rules satisfied, so the gap between it and
    // "collected" is exactly the bug this feature keeps running into, and the
    // second line says which way the stragglers went.
    FString GetDiagnosticCounts() const
    {
        return f"on the ground {Tracked.Num()}, appeared in range {DebugAppeared}, collected {DebugCollected}";
    }

    FString GetDiagnosticGaveUp() const
    {
        return f"gave up: {DebugGaveUpNoPlayerInRange} no player, {DebugGaveUpNoInteraction} no interaction, {DebugGaveUpRefused} refused";
    }

    // Non-zero here means a collect pass was unwound by a script error raised
    // inside the game's own code rather than anything this feature did - see
    // CollectPass. Worth its own line because it is the one explanation that
    // looks identical to "the mod didn't try" from the outside.
    FString GetDiagnosticAborts() const
    {
        return f"collect passes cut short by a game-side script error: {DebugAbortedPasses}";
    }
}

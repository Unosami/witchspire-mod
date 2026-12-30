/**
 * Pickup range: how far away loose items are hoovered up from.
 *
 * Felling a tree scatters a dozen separate logs, and vanilla makes you walk
 * over each one. This collects them from further off, so a single pass through
 * the pile gets the lot.
 *
 * How it works: ten times a second, each machine looks at the loose items near
 * *its own* player and asks for the ones in reach, through the very call the
 * game makes when a player walks into an item
 * (UInteractorComponent::PerformInteraction). That is a UFUNCTION(Server), so
 * from a guest it travels to the host, and on the host it simply runs.
 *
 * Each machine asking only for itself is the point. This used to be done by the
 * host alone, by widening every item's collision capsule, which meant that in
 * co-op the host's settings applied to everyone, a guest's off switch did
 * nothing, and "the player dropped this on purpose" was judged by whether the
 * *host* had a menu open. It also gave every item on the ground an overlap
 * volume several metres wide, all of them overlapping each other, which the
 * physics paid for whether or not anyone was near. Nothing is resized any more:
 * vanilla's own pickup is untouched, and switching this off leaves exactly it.
 *
 * Three one-line hooks (tools/hooks.json):
 *   - AItemPickup::BeginPlay registers the pickup. Pickups are spawned from C++
 *     (UItemStack::SpawnPickup), so there is no script-side spawn to listen to,
 *     and a hook beats sweeping the world for actors.
 *   - AItemPickup::ActorLoaded marks a pickup as restored from the world save.
 *   - UInteraction::IsInRange, which the host uses to validate every request,
 *     accepts the longer reach for loose items. Without it - a host who doesn't
 *     have this version - requests from beyond vanilla's reach are declined and
 *     nothing else goes wrong.
 */
namespace PickupRange
{
    // Centimetres per metre, since the setting reads in metres.
    const float CmPerMeter = 100.0f;

    // The slider's ceiling, on top of vanilla's reach.
    const int MaxBonusMeters = 15;

    // Vanilla's own reach: the item's 100cm capsule plus the player's 150cm one.
    const float VanillaReachCm = 250.0f;

    // Extra the host allows over the slider's ceiling when validating, because
    // the host's idea of where a guest is standing is a little out of date.
    const float LagAllowanceCm = 300.0f;

    // How far beyond reach a held-back item has to be before it counts as
    // walked away from, so that standing on the line doesn't flicker.
    const float ReleaseMarginCm = 50.0f;

    const float SweepSeconds = 0.1f;

    // Everything below is counted in sweeps rather than seconds. A lag spike
    // makes the clock jump by seconds in one frame, which used to use up an
    // item's whole collection window without a single attempt being made; a
    // sweep only counts if it actually ran.

    // How long after appearing an item is judged "dropped by me" or "loot". The
    // host sees both halves of a drop at once. A guest is told about the item
    // and about its own inventory separately, so waits a little, and longer
    // with a screen open, which is when deliberate drops happen.
    const int DecideSweepsHost = 1;
    const int DecideSweepsGuest = 3;
    const int DecideSweepsGuestInMenu = 10;

    // How long something leaving the inventory can explain an item appearing.
    const int DepartureSweeps = 15;

    // A guest is told about everything already on the ground when it joins, so
    // items appearing this soon after the player did are not fresh loot.
    const int SettleSweeps = 50;

    // Between attempts at one item. A guest's request takes a round trip, and
    // asking again before the answer arrives only adds to a lag spike.
    const int RetrySweepsHost = 3;
    const int RetrySweepsGuest = 5;
    const int RetrySweepsMax = 20;

    // What has been decided about an item.
    const int StateUndecided = 0;
    // Leave it alone until the player walks out of reach.
    const int StateHeldBack = 1;
    const int StateFree = 2;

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
        if (Subsystem != nullptr)
            Subsystem.Register(Pickup);
    }

    // Called from AItemPickup::ActorLoaded, which runs for pickups the world
    // save is restoring and not for ones that have just been dropped.
    void OnPickupLoadedFromSave(AItemPickup Pickup)
    {
        UPickupRangeSubsystem Subsystem = UPickupRangeSubsystem::Get();
        if (Subsystem != nullptr)
            Subsystem.MarkRestoredFromSave(Pickup);
    }

    /**
     * Called from UInteraction::IsInRange once the vanilla test has run.
     *
     * Allows the slider's maximum rather than this machine's own setting: the
     * one asking may be a guest with a different slider, and each machine only
     * ever asks for what its own setting allows. Loose items only, so nothing
     * else in the world can be interacted with from any further away.
     */
    bool IsInExtendedReach(const UInteractableComponent Interactable, float DistanceSquared)
    {
        const float Allowed = VanillaReachCm + float(MaxBonusMeters) * CmPerMeter + LagAllowanceCm;
        if (DistanceSquared > Allowed * Allowed)
            return false;

        return Cast<AItemPickup>(Interactable.Owner) != nullptr;
    }
}

USTRUCT()
struct FTrackedPickup
{
    UPROPERTY()
    AItemPickup Pickup = nullptr;

    UPROPERTY()
    bool bRestoredFromSave = false;

    UPROPERTY()
    int State = PickupRange::StateUndecided;

    UPROPERTY()
    int AppearedAtSweep = 0;

    UPROPERTY()
    int NextAttemptSweep = 0;

    UPROPERTY()
    int Attempts = 0;
};

// Something that has just left the player's possession.
USTRUCT()
struct FItemDeparture
{
    UPROPERTY()
    FGameplayTag ItemTag;

    UPROPERTY()
    int Amount = 0;

    UPROPERTY()
    int AtSweep = 0;
};

/**
 * Owns every loose item this machine knows about, and collects for the local
 * player only. World subsystems are instantiated automatically by the engine.
 */
class UPickupRangeSubsystem : UScriptWorldSubsystem
{
    UPROPERTY()
    private TArray<FTrackedPickup> Tracked;

    // Pickups ActorLoaded has seen but BeginPlay has not yet. Drained by
    // Register, normally one call later.
    UPROPERTY()
    private TArray<AItemPickup> RestoredFromSave;

    // The player these readings are about. A different one - a respawn, a new
    // world - starts them over, or everything lost in dying would look dropped.
    UPROPERTY()
    private APlayerCharacter WatchedPlayer;

    // What that player was holding as of the last sweep, and what has gone
    // since. See NoteDepartures.
    private TMap<FGameplayTag, int> HeldAmounts;
    private TArray<FItemDeparture> Departures;

    private int Sweep = 0;
    private int PlayerSeenAtSweep = 0;
    private float SinceSweep = 0.0f;

    // Raised for the length of a pass. Finding it still raised means the last
    // one never returned: a script error inside the game's own code unwinds
    // everything up to Tick.
    private bool bPassInFlight = false;

    // Behind the diagnostic checkbox in the settings menu.
    private int DebugAsked = 0;
    private int DebugOwnDrops = 0;
    private int DebugAbortedPasses = 0;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        SinceSweep += DeltaTime;

        // A pass that was cut short goes again next frame rather than waiting,
        // so one bad item can't slow down the rest of a pile.
        if (SinceSweep < PickupRange::SweepSeconds && !bPassInFlight)
            return;

        if (bPassInFlight)
            DebugAbortedPasses += 1;

        SinceSweep = 0.0f;
        Sweep += 1;

        bPassInFlight = true;
        RunSweep();
        bPassInFlight = false;
    }

    void Register(AItemPickup Pickup)
    {
        if (Pickup == nullptr)
            return;

        FTrackedPickup Entry;
        Entry.Pickup = Pickup;
        Entry.AppearedAtSweep = Sweep;
        Entry.bRestoredFromSave = RestoredFromSave.Contains(Pickup);
        if (Entry.bRestoredFromSave)
            RestoredFromSave.Remove(Pickup);

        Tracked.Add(Entry);
    }

    void MarkRestoredFromSave(AItemPickup Pickup)
    {
        if (Pickup != nullptr)
            RestoredFromSave.AddUnique(Pickup);
    }

    private void RunSweep()
    {
        Prune();

        const float BonusCm = PickupRange::GetBonusCm();
        APlayerCharacter Player = Game::GetLocalPlayer();

        // Off, or set to 0: vanilla, with nothing running on top of it.
        if (BonusCm <= 0.0f || Player == nullptr || !Player.IsAlive())
        {
            WatchedPlayer = nullptr;
            return;
        }

        if (WatchedPlayer != Player)
        {
            WatchedPlayer = Player;
            PlayerSeenAtSweep = Sweep;
            Departures.Empty();
            HeldAmounts.Empty();
            ReadHeldAmounts(Player, HeldAmounts);
        }
        else
        {
            NoteDepartures(Player);
        }

        UInteractorComponent Interactor = UInteractorComponent::Get(Player);
        if (Interactor == nullptr)
            return;

        const float Reach = PickupRange::VanillaReachCm + BonusCm;
        const float ReachSquared = Reach * Reach;
        const float ReleaseReach = Reach + PickupRange::ReleaseMarginCm;
        const float ReleaseSquared = ReleaseReach * ReleaseReach;
        const FVector PlayerLocation = Player.ActorLocation;

        for (int Index = 0; Index < Tracked.Num(); Index++)
        {
            AItemPickup Pickup = Tracked[Index].Pickup;

            // Collecting one item can destroy others' actors under us.
            if (!IsValid(Pickup))
                continue;

            if (Tracked[Index].State == PickupRange::StateUndecided)
                Decide(Index);

            if (Tracked[Index].State == PickupRange::StateUndecided)
                continue;

            const float DistanceSquared = PlayerLocation.DistSquared(Pickup.ActorLocation);

            if (Tracked[Index].State == PickupRange::StateHeldBack)
            {
                if (DistanceSquared > ReleaseSquared)
                    Tracked[Index].State = PickupRange::StateFree;
                continue;
            }

            if (DistanceSquared > ReachSquared || Sweep < Tracked[Index].NextAttemptSweep)
                continue;

            Attempt(Index, Player, Interactor);
        }
    }

    // Whether an item that has appeared is fair game, or one to leave where it
    // is until the player has walked away from it and come back.
    private void Decide(int Index)
    {
        if (Tracked[Index].bRestoredFromSave
            || Tracked[Index].AppearedAtSweep <= PlayerSeenAtSweep + PickupRange::SettleSweeps
            || !QoLSettings::PickupRangeCollectOnSpawn.GetBool())
        {
            Tracked[Index].State = PickupRange::StateHeldBack;
            return;
        }

        int WaitSweeps = PickupRange::DecideSweepsHost;
        if (!System::IsServer())
            WaitSweeps = QoLKeys::IsGameMenuOpen() ? PickupRange::DecideSweepsGuestInMenu : PickupRange::DecideSweepsGuest;

        if (Sweep - Tracked[Index].AppearedAtSweep < WaitSweeps)
            return;

        // A guest can be told about an item before being told what it is.
        const FGameplayTag ItemTag = GetPickupTag(Tracked[Index].Pickup);
        if (!ItemTag.IsValid())
            return;

        if (ClaimDeparture(ItemTag, GetPickupAmount(Tracked[Index].Pickup)))
        {
            DebugOwnDrops += 1;
            Tracked[Index].State = PickupRange::StateHeldBack;
            return;
        }

        Tracked[Index].State = PickupRange::StateFree;
    }

    /**
     * Asks for one item.
     *
     * Everything about the next try is written down before the call: on the
     * host the call runs the game's inventory code there and then, and an error
     * in there never comes back here.
     *
     * An item that isn't collected is simply asked for again, less and less
     * often, for as long as the player stays in reach - which is what makes a
     * dropped request, a lag spike or a bag that was briefly full harmless.
     */
    private void Attempt(int Index, APlayerCharacter Player, UInteractorComponent Interactor)
    {
        const bool bHost = System::IsServer();
        const int BaseDelay = bHost ? PickupRange::RetrySweepsHost : PickupRange::RetrySweepsGuest;
        const int Delay = Math::Min(BaseDelay * (Tracked[Index].Attempts + 1), PickupRange::RetrySweepsMax);
        Tracked[Index].NextAttemptSweep = Sweep + Delay;

        AItemPickup Pickup = Tracked[Index].Pickup;
        UInteractableComponent Interactable = Pickup.InteractableComponent;
        if (Interactable == nullptr)
            return;

        // An item whose definition is still loading has nothing to run yet.
        // Only asked on the host, which is the only place it is set up.
        if (bHost && Interactable.GetInteraction() == nullptr)
            return;

        if (!CanCarry(Player, Pickup))
            return;

        Tracked[Index].Attempts += 1;
        DebugAsked += 1;

        const FInteractionContext Context(Interactor, Interactable, EInteractionType::OnOverlap);
        Interactor.PerformInteraction(Interactable, Context);
    }

    /**
     * Whether the player has room. The host checks this again itself, but does
     * so out loud - its check raises the "inventory full" warning - and a
     * request repeated every second would repeat the warning with it.
     */
    private bool CanCarry(APlayerCharacter Player, AItemPickup Pickup) const
    {
        UInventoryComponent Inventory = Player.InventoryComp;
        if (Inventory == nullptr)
            return false;

        const UItemDefinition ItemDefinition = GetPickupDefinition(Pickup);
        if (ItemDefinition == nullptr)
            return false;

        // Used up on contact rather than carried, so room doesn't come into it.
        const UItemFragment_GameplayEffects EffectsFrag = ItemDefinition.GetFragment(UItemFragment_GameplayEffects);
        if (EffectsFrag != nullptr && EffectsFrag.bConsumeOnPickup)
            return true;

        if (Pickup.ItemStack != nullptr)
            return Inventory.CanAddItemStack(Pickup.ItemStack, false);

        return Inventory.CanAddItemsByDefinition(ItemDefinition, Math::Max(Pickup.Quantity, 1), false);
    }

    /**
     * Compares what the player is holding with a moment ago, and remembers
     * whatever there is less of.
     *
     * This is how a deliberate drop is recognised: the item appears just as the
     * same amount leaves the player's hands. It needs no help from the host,
     * and unlike "is a menu open right now" it still holds when lag means the
     * item turns up a second after the menu was closed - and doesn't mistake a
     * kill's loot for a drop because the bag happened to be open.
     */
    private void NoteDepartures(APlayerCharacter Player)
    {
        for (int Index = Departures.Num() - 1; Index >= 0; Index--)
        {
            if (Sweep - Departures[Index].AtSweep > PickupRange::DepartureSweeps)
                Departures.RemoveAt(Index);
        }

        TMap<FGameplayTag, int> Now;
        ReadHeldAmounts(Player, Now);

        for (auto Held : HeldAmounts)
        {
            int Remaining = 0;
            Now.Find(Held.Key, Remaining);
            if (Remaining >= Held.Value)
                continue;

            FItemDeparture Departure;
            Departure.ItemTag = Held.Key;
            Departure.Amount = Held.Value - Remaining;
            Departure.AtSweep = Sweep;
            Departures.Add(Departure);
        }

        HeldAmounts = Now;
    }

    // Inventory, worn equipment and whatever is on the cursor, together, so
    // that moving something between them doesn't look like losing it.
    private void ReadHeldAmounts(APlayerCharacter Player, TMap<FGameplayTag, int>& OutAmounts) const
    {
        if (Player.InventoryComp != nullptr)
        {
            for (UItemStack Stack : Player.InventoryComp.GetAllItemStacks())
                AddHeldAmount(Stack, OutAmounts);

            AddHeldAmount(Player.InventoryComp.GetGrabbedItemStack(), OutAmounts);
        }

        if (Player.EquipmentComp != nullptr)
        {
            for (UHercEquipmentInstance Equipment : Player.EquipmentComp.GetAllEquippedItems())
            {
                if (Equipment != nullptr)
                    AddHeldAmount(Equipment.GetItemStack(), OutAmounts);
            }
        }
    }

    private void AddHeldAmount(UItemStack Stack, TMap<FGameplayTag, int>& OutAmounts) const
    {
        if (!IsValid(Stack) || Stack.GetItemDefinition() == nullptr)
            return;

        const FGameplayTag ItemTag = Stack.GetItemTag();
        int Amount = 0;
        OutAmounts.Find(ItemTag, Amount);
        OutAmounts.Add(ItemTag, Amount + Stack.GetStackSize());
    }

    // Matched on amount as well as kind, so that planting one seed doesn't
    // disown the three that a harvest drops a moment later.
    private bool ClaimDeparture(const FGameplayTag& ItemTag, int Amount)
    {
        for (int Index = 0; Index < Departures.Num(); Index++)
        {
            if (Departures[Index].ItemTag != ItemTag || Departures[Index].Amount < Amount)
                continue;

            Departures[Index].Amount -= Amount;
            if (Departures[Index].Amount <= 0)
                Departures.RemoveAt(Index);
            return true;
        }

        return false;
    }

    private FGameplayTag GetPickupTag(AItemPickup Pickup) const
    {
        if (Pickup.ItemStack != nullptr && Pickup.ItemStack.GetItemDefinition() != nullptr)
            return Pickup.ItemStack.GetItemTag();

        return Pickup.ItemTag;
    }

    private int GetPickupAmount(AItemPickup Pickup) const
    {
        if (Pickup.ItemStack != nullptr)
            return Pickup.ItemStack.GetStackSize();

        return Pickup.Quantity;
    }

    private const UItemDefinition GetPickupDefinition(AItemPickup Pickup) const
    {
        if (Pickup.ItemStack != nullptr)
            return Pickup.ItemStack.GetItemDefinition();

        if (!Pickup.ItemTag.IsValid())
            return nullptr;

        return UItemSubsystem::GetItemDefinition(Pickup.ItemTag);
    }

    private void Prune()
    {
        for (int Index = Tracked.Num() - 1; Index >= 0; Index--)
        {
            if (!IsValid(Tracked[Index].Pickup))
                Tracked.RemoveAt(Index);
        }

        for (int Index = RestoredFromSave.Num() - 1; Index >= 0; Index--)
        {
            if (!IsValid(RestoredFromSave[Index]))
                RestoredFromSave.RemoveAt(Index);
        }
    }

    FString GetDiagnosticCounts() const
    {
        int HeldBack = 0;
        for (int Index = 0; Index < Tracked.Num(); Index++)
        {
            if (Tracked[Index].State == PickupRange::StateHeldBack)
                HeldBack += 1;
        }

        const int Loose = Tracked.Num();
        return f"loose items {Loose}, left alone for now {HeldBack}, requests made {DebugAsked}, own drops recognised {DebugOwnDrops}";
    }

    FString GetDiagnosticAborts() const
    {
        return f"passes cut short by a game-side script error: {DebugAbortedPasses}";
    }
}

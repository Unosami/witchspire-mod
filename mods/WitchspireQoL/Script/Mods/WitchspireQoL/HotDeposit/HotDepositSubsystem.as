/**
 * Hot deposit: one keypress (default ".") runs the chest UI's "Store Similar"
 * against every nearby chest at once, without opening any of them.
 *
 * "Store Similar" is deliberately the rule rather than "store everything": a
 * chest only takes item types it is already holding, so a base whose chests are
 * each sorted by hand stays sorted. The rule is the game's own -
 * UChestInventoryWidget::StoreSimilar in
 * UserInterface/Crafting/Chest/ChestInventoryWidget.as asks each chest what it
 * holds and moves matching items into it - though the asking is done here
 * rather than through the game's own mixin, for the reason in
 * ReadChestItemTypes.
 *
 * World subsystems are instantiated automatically by the engine for every world,
 * so this file only needs to exist under the Angelscript root for the mod to be
 * "installed" - no registration and no edits to the game's own scripts.
 *
 * Five things worth knowing about the result:
 *   - The hotbar is left alone unless the settings menu says otherwise. The
 *     chest UI's own "Store All" skips it too whenever there is anything else to
 *     store, and a key pressed out in the world has more reason to: nothing is
 *     on screen to show what just left your quickslots.
 *   - As a guest in someone else's game, the host does the moving. The press
 *     waits for it before saying what happened - see StepAwaitHost.
 *   - In multiplayer a chest the client has never opened may not have its
 *     contents replicated yet, in which case it reads as empty and is skipped.
 *     Nothing is lost; the chest just doesn't take anything that press.
 *   - A chest holding an item the game can't resolve to a definition is skipped
 *     whole and counted, rather than risking a null dereference inside the
 *     game's own transfer code - see ReadChestItemTypes.
 *   - A press is not instant. It offers one chest per tick, so a base with a
 *     dozen chests takes a dozen frames and reports once at the end. That is
 *     deliberate: a tick boundary is the only thing in this language that
 *     contains a script error raised inside the game's own code, and without it
 *     one bad chest takes every chest after it down with it. See
 *     StepPendingDeposit.
 */
namespace HotDeposit
{
    // The range slider's ceiling, in metres. Generous on purpose: the press
    // costs one GetAllActorsOfClass sweep whatever the number is, and a mature
    // base is bigger than the 60 m this used to stop at. Setting the console
    // variable directly isn't clamped at all, for anyone with a reason to.
    const int MaxRangeMeters = 200;

    // How long a guest waits for the host to act on a deposit: until everything
    // asked for has moved, or nothing more has for a second, or five seconds
    // with no answer at all. The tick count is there for lag spikes, where one
    // frame can swallow the whole five seconds before any answer is read.
    const float HostSettleSeconds = 0.15f;
    const float HostQuietSeconds = 1.0f;
    const float HostTimeoutSeconds = 5.0f;
    const int HostMinTicks = 30;

    // A stack too big for one chest needs asking about again once the host has
    // said how much is left.
    const int MaxPasses = 3;
}

// One of the player's stacks that has been offered to a chest, and how big it
// was at the time. See UHotDepositSubsystem::StepAwaitHost.
USTRUCT()
struct FDepositRequest
{
    UPROPERTY()
    UItemStack Stack = nullptr;

    UPROPERTY()
    int SizeBefore = 0;
};

class UHotDepositSubsystem : UScriptWorldSubsystem
{
    // Only used by a guest in someone else's game: what this pass has asked the
    // host to move, and how the wait for it to happen is going.
    UPROPERTY()
    private TArray<FDepositRequest> Requests;
    private bool bAwaitingHost = false;
    private int PendingPass = 0;
    private int AwaitTicks = 0;
    private int AwaitChanged = 0;
    private float AwaitStartedAt = 0.0f;
    private float AwaitChangedAt = 0.0f;

    // The chests this press still has to offer the inventory to, and where in
    // that list it has got to. A press works through them one chest per tick
    // rather than all at once - see StepPendingDeposit.
    UPROPERTY()
    private TArray<AChestActor> PendingChests;
    private int PendingChestIndex = 0;
    private bool bDepositInFlight = false;

    // Raised while one chest's transfers are running. Finding it still raised
    // on the next tick means that chest's step did not return, which in this
    // build means an Angelscript error inside the game's own transfer code
    // unwound it.
    private bool bChestStepInFlight = false;
    private int PendingChestsFailed = 0;

    // See GetDiagnosticKeys.
    private int DebugPressesSeen = 0;
    private int DebugPressesHeldOff = 0;

    // How much the deposit moved is counted a frame after the transfers, not
    // during them - see FinishPendingDeposit for why.
    private bool bDepositPending = false;
    private int PendingItemsBefore = 0;
    private int PendingItemsStored = 0;
    private int PendingStacksStored = 0;
    private int PendingChestsInRange = 0;

    // Why a press stored nothing, which is the question the message has to
    // answer: how many of the player's stacks were offered at all, how many of
    // those a chest wanted but had no room for, and how many chests were passed
    // over as unreadable.
    private int PendingStacksOffered = 0;
    private int PendingStacksMatched = 0;
    private int PendingChestsSkipped = 0;

    // Of the matches, how many found the chest full, and how many were actually
    // handed over. Only the first is a reason to say there was no room.
    private int PendingStacksNoRoom = 0;
    private int PendingStacksSent = 0;

    // The item types sitting in the hotbar while the hotbar is being skipped,
    // and which of them a chest in range would have taken. "Nothing matched" and
    // "it all matched, but it is in your quickslots" look identical from the
    // outside, and the second is the likelier one when a press surprises
    // someone, so the message gets to tell them apart.
    private TArray<FGameplayTag> PendingHotbarTags;
    private TArray<FGameplayTag> PendingHotbarMatches;

    // The player's inventory slot range this press is offering, worked out once
    // at the press and kept because the press now spans several ticks.
    private int PendingFirstSlot = 0;
    private int PendingLastSlot = 0;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        // A press in progress gets the tick to itself: one chest per tick until
        // the list is done, then the count a tick later. A press that is still
        // working can't start another one, so a held-down key can't interleave
        // two.
        if (bDepositInFlight)
        {
            if (bAwaitingHost)
                StepAwaitHost();
            else
                StepPendingDeposit();

            // The press that arrives during these frames is not lost. It is
            // parked against this feature's own slot and claimed the moment the
            // current press finishes - see QoLKeys::ConsumeScreenPress.
            return;
        }

        // Before handling a new press, so a held-down key can't lose a count.
        if (bDepositPending)
            FinishPendingDeposit();

        if (!QoLSettings::HotDepositEnabled.GetBool())
            return;

        APlayerController PC = Game::GetLocalPlayerController();
        if (PC == nullptr)
            return;

        // The key is read before the gate rather than after it, so the two can
        // be told apart. "I pressed it and nothing happened" has exactly two
        // causes - the press never reached script, or it reached script and was
        // held off - and they are indistinguishable from the outside. Counting
        // them separately means one press answers it.
        if (!QoLKeys::WasPressed(PC, QoLKeys::ActionHotDeposit))
            return;

        DebugPressesSeen++;

        if (!QoLKeys::GameplayHotkeysAllowed())
        {
            DebugPressesHeldOff++;
            LogLine("Hot deposit: press ignored, a screen that takes typing is open");
            return;
        }

        StartDeposit();
    }

    // Read by the settings menu. The counters are the whole diagnostic: a
    // press that never arrives leaves both at zero, which means the game is
    // not routing the key to script at all while that screen is up - nothing
    // this mod decides.
    FString GetDiagnosticKeys() const
    {
        return f"deposit key seen {DebugPressesSeen} time(s), held off {DebugPressesHeldOff} time(s)";
    }

    private void StartDeposit()
    {
        // Every way out of this function says so. A press that reaches here and
        // then vanishes without a word is indistinguishable from one that never
        // arrived, and telling those two apart is what the last three rounds of
        // this bug came down to.
        APlayerCharacter Player = Game::GetLocalPlayer();
        if (Player == nullptr)
        {
            LogLine("Hot deposit: pressed, but there is no local player right now");
            return;
        }

        UInventoryComponent PlayerInventory = Player.InventoryComp;
        if (PlayerInventory == nullptr)
        {
            LogLine("Hot deposit: pressed, but the player has no inventory component");
            return;
        }

        // The hotbar component is null-checked the same way the inventory one
        // is: both are BindWidget-style components that exist for a live player
        // and not necessarily for one mid-spawn, and a null dereference here
        // would unwind Tick rather than log a reason.
        int FirstSlot = 0;
        if (!QoLSettings::HotDepositIncludeHotbar.GetBool())
        {
            if (Player.HotbarComp == nullptr)
            {
                LogLine("Hot deposit: pressed, but the player has no hotbar component to skip past");
                return;
            }

            FirstSlot = Player.HotbarComp.GetSlotCount();
        }

        const int LastSlot = PlayerInventory.GetCapacity() - 1;
        if (FirstSlot > LastSlot)
        {
            LogLine(f"Hot deposit: pressed, but there are no non-hotbar slots to offer (slots {FirstSlot} to {LastSlot})");
            return;
        }

        TArray<AChestActor> Chests;
        FindChestsInRange(Player, Chests);

        // Read before anything moves, so this one is of settled state.
        PendingItemsBefore = CountAllItems(PlayerInventory);
        PendingChestsInRange = Chests.Num();

        PendingItemsStored = 0;
        PendingStacksStored = 0;
        PendingStacksOffered = 0;
        PendingStacksMatched = 0;
        PendingChestsSkipped = 0;
        PendingStacksNoRoom = 0;
        PendingStacksSent = 0;
        PendingHotbarMatches.Empty();

        Requests.Empty();
        bAwaitingHost = false;
        PendingPass = 0;

        // Only when there is a hotbar being held back; including it leaves
        // nothing for this to explain.
        PendingHotbarTags.Empty();
        if (FirstSlot > 0)
            ReadItemTypesInSlots(PlayerInventory, 0, FirstSlot - 1, PendingHotbarTags);

        // The chest list is handed to StepPendingDeposit rather than walked
        // here. One press used to run every chest's transfers inside this one
        // call and only then set bDepositPending, so an Angelscript error part
        // way down the list - which the game's own transfer code can raise,
        // from a chest holding an item whose definition won't resolve - took the
        // remaining chests *and* the reporting with it. The press looked like
        // it had done nothing while the chests ahead of the bad one had in fact
        // been filled, which is exactly "it only deposited some of it". Working
        // through the list across ticks costs one frame per chest, which is
        // imperceptible, and costs at most one chest when something does go
        // wrong.
        PendingChests = Chests;
        PendingChestIndex = 0;
        PendingChestsFailed = 0;
        bChestStepInFlight = false;
        bDepositInFlight = true;
        PendingFirstSlot = FirstSlot;
        PendingLastSlot = LastSlot;
    }

    /**
     * One chest's worth of a press that is in progress, or the hand-off to the
     * count once the list is done.
     *
     * The index is advanced before the transfers rather than after them, for
     * the same reason the pickup collector advances its cursor early: a script
     * error raised inside the game's own code unwinds every frame up to Tick,
     * so a step that never returns must not leave the press pointing at the
     * chest that killed it, or the press would stall there forever.
     */
    private void StepPendingDeposit()
    {
        if (bChestStepInFlight)
        {
            // The previous tick's chest never finished. It is already stepped
            // over; all that is left is to say so.
            PendingChestsFailed++;
            bChestStepInFlight = false;
        }

        APlayerCharacter Player = Game::GetLocalPlayer();
        UInventoryComponent PlayerInventory = (Player != nullptr ? Player.InventoryComp : nullptr);

        // The player died, changed level, or otherwise stopped being someone to
        // deposit from. Report what moved and stop.
        if (PlayerInventory == nullptr)
        {
            EndDeposit();
            return;
        }

        if (PendingChestIndex >= PendingChests.Num())
        {
            if (Requests.IsEmpty())
            {
                EndDeposit();
                return;
            }

            bAwaitingHost = true;
            AwaitTicks = 0;
            AwaitChanged = 0;
            AwaitStartedAt = Game::GetWorldTimeSeconds();
            AwaitChangedAt = AwaitStartedAt;
            return;
        }

        AChestActor Chest = PendingChests[PendingChestIndex];
        PendingChestIndex++;

        if (!IsValid(Chest))
            return;

        bChestStepInFlight = true;
        StoreSimilarInto(PlayerInventory, Chest.GetInventory(), PendingFirstSlot, PendingLastSlot);
        bChestStepInFlight = false;
    }

    private void EndDeposit()
    {
        PendingChests.Empty();
        PendingChestIndex = 0;
        Requests.Empty();
        bAwaitingHost = false;
        bDepositInFlight = false;
        bDepositPending = true;
    }

    /**
     * A guest's half of a deposit: waiting for the host to do it.
     *
     * In someone else's game a transfer is a request. The stack here doesn't
     * change until the host has acted and said so, so reading it back straight
     * after asking - which is right when you are the host - always found that
     * nothing had moved, and the press announced that the chests had no room
     * while the items were on their way into them.
     */
    private void StepAwaitHost()
    {
        AwaitTicks++;

        APlayerCharacter Player = Game::GetLocalPlayer();
        UInventoryComponent PlayerInventory = (Player != nullptr ? Player.InventoryComp : nullptr);
        if (PlayerInventory == nullptr)
        {
            EndDeposit();
            return;
        }

        const TArray<UItemStack> Current = PlayerInventory.GetAllItemStacks();
        const float Now = Game::GetWorldTimeSeconds();

        int Changed = 0;
        for (const FDepositRequest& Request : Requests)
        {
            if (GetAmountMoved(Request, Current) > 0)
                Changed++;
        }

        if (Changed != AwaitChanged)
        {
            AwaitChanged = Changed;
            AwaitChangedAt = Now;
        }

        const float Quiet = Now - AwaitChangedAt;
        const bool bAllMoved = Changed >= Requests.Num() && Quiet >= HotDeposit::HostSettleSeconds;
        const bool bWentQuiet = Changed > 0 && Quiet >= HotDeposit::HostQuietSeconds && AwaitTicks >= HotDeposit::HostMinTicks;
        const bool bTimedOut = Now - AwaitStartedAt >= HotDeposit::HostTimeoutSeconds && AwaitTicks >= HotDeposit::HostMinTicks;
        if (!bAllMoved && !bWentQuiet && !bTimedOut)
            return;

        bool bLeftovers = false;
        for (const FDepositRequest& Request : Requests)
        {
            const int Moved = GetAmountMoved(Request, Current);
            PendingItemsStored += Moved;

            if (Moved >= Request.SizeBefore)
                PendingStacksStored++;
            else
                bLeftovers = true;
        }

        Requests.Empty();
        bAwaitingHost = false;
        PendingPass++;

        // Only worth another round if this one got somewhere.
        if (bLeftovers && Changed > 0 && PendingPass < HotDeposit::MaxPasses)
        {
            PendingChestIndex = 0;
            return;
        }

        EndDeposit();
    }

    // A stack that is no longer in the inventory went whole.
    private int GetAmountMoved(const FDepositRequest& Request, const TArray<UItemStack>& Current) const
    {
        if (!IsValid(Request.Stack) || !Current.Contains(Request.Stack))
            return Request.SizeBefore;

        return Math::Max(Request.SizeBefore - Request.Stack.GetStackSize(), 0);
    }

    private bool IsAlreadyRequested(UItemStack Stack) const
    {
        for (const FDepositRequest& Request : Requests)
        {
            if (Request.Stack == Stack)
                return true;
        }

        return false;
    }

    /**
     * Counts what the press moved, one tick after it moved.
     *
     * Reading the inventory back in the same tick as the transfers reports no
     * change at all: a slot-ranged read and the unfiltered GetAllItemStacks()
     * both came back equal to their baseline, measured on the player's side and
     * on the receiving chest's, while items had visibly moved into the chest
     * (confirmed in game twice). The stack list script sees evidently doesn't
     * settle until the following frame, so the count waits for it.
     */
    private void FinishPendingDeposit()
    {
        bDepositPending = false;
        bChestStepInFlight = false;

        APlayerCharacter Player = Game::GetLocalPlayer();
        if (Player == nullptr || Player.InventoryComp == nullptr)
            return;

        const int ItemsAfter = CountAllItems(Player.InventoryComp);
        const int ItemsStored = PendingItemsStored;
        const int StacksStored = PendingStacksStored;

        // Named apart from the counters so the branches below read as the
        // questions a player would ask in order: was there anything to store
        // into, did any of it want what I'm carrying, did it fit.
        const int ChestsInRange = PendingChestsInRange;
        const int ChestsSkipped = PendingChestsSkipped;
        const bool bUnanswered = (ItemsStored <= 0 && PendingStacksSent > 0);
        const bool bBlocked = (ItemsStored <= 0 && !bUnanswered && PendingStacksNoRoom > 0);

        const int HotbarMatches = PendingHotbarMatches.Num();

        FString Summary;
        if (ChestsInRange == 0)
            Summary = "no chests in range";
        else if (ItemsStored > 0)
            Summary = f"stored {ItemsStored} item(s) in {StacksStored} stack(s) across {ChestsInRange} chest(s) in range";
        else if (bUnanswered)
            Summary = f"offered {PendingStacksSent} stack(s) to the {ChestsInRange} chest(s) in range, but none have moved";
        else if (bBlocked)
            Summary = f"the {ChestsInRange} chest(s) in range want what you are carrying but have no room for it";
        else if (HotbarMatches > 0)
            Summary = f"nothing in your inventory matches the {ChestsInRange} chest(s) in range, but {HotbarMatches} item type(s) in your hotbar would - tick 'Store from the hotbar too'";
        else
            Summary = f"nothing you are carrying matches the {ChestsInRange} chest(s) in range";

        if (ChestsSkipped > 0)
            Summary += f" ({ChestsSkipped} chest(s) skipped - unreadable contents)";

        // Told apart from a skip, because the cause is different and so is the
        // fix: a skip is this mod declining to touch a chest, a failure is the
        // game's own transfer code having raised a script error part way
        // through one. See StepPendingDeposit.
        const int ChestsFailed = PendingChestsFailed;
        if (ChestsFailed > 0)
            Summary += f" ({ChestsFailed} chest(s) cut short by a game-side script error)";

        LogLine(f"Hot deposit: {Summary} (inventory {PendingItemsBefore} -> {ItemsAfter})");
        QoLSettings::HotDepositLastResult.SetString(Summary);

        // Logged without the diagnostic setting on, because this is the state
        // someone reports as "it didn't work" and the numbers are the whole
        // answer: a hotbar-only match and an empty chest both look identical
        // from the outside.
        if (ItemsStored <= 0 && ChestsInRange > 0)
        {
            const FString HotbarNote = QoLSettings::HotDepositIncludeHotbar.GetBool() ? "included" : "skipped";
            LogLine(f"  offered {PendingStacksOffered} stack(s) from the inventory (hotbar {HotbarNote}), {PendingStacksMatched} chest-stack match(es), {PendingStacksNoRoom} with no room, {PendingStacksSent} sent, {HotbarMatches} hotbar type(s) a chest would take");
        }

        if (!QoLSettings::HotDepositNotify.GetBool())
            return;

        // A press that stored nothing is the common case for a second press in a
        // row, and the banner queues rather than replaces - announcing those
        // would stack up three seconds of "nothing happened" in front of the
        // player. The two exceptions are the presses that were blocked rather
        // than idle, which you only get by actually carrying something a chest
        // in range holds: a player who gets one of those pressed the key for a
        // reason and is owed the reason it did nothing.
        if (ItemsStored > 0)
            ShowBanner(ItemsStored, StacksStored);
        else if (bUnanswered)
            ShowMessageIfPossible(System::IsServer() ? "Nearby chests would not take it" : "The host has not confirmed the deposit");
        else if (bBlocked)
            ShowMessageIfPossible("Nearby chests have no room for it");
        else if (HotbarMatches > 0)
            ShowMessageIfPossible("That belongs in a nearby chest, but it is in your hotbar");
    }

    /**
     * Every chest within range that can actually be deposited into, nearest
     * first - so two chests holding the same item fill in an order the player
     * can predict. TArray::Sort takes no comparison function in this fork, hence
     * inserting into position as we go.
     *
     * AChestActor covers the player-built chests. AWorldChestActor, the loot
     * chests scattered around the world, is a separate class and not a subclass:
     * the chest UI collapses its "Store" buttons for exactly those, since they
     * take no additions at all.
     */
    private void FindChestsInRange(APlayerCharacter Player, TArray<AChestActor>& OutChests)
    {
        // Floor only. The slider stops at HotDeposit::MaxRangeMeters, but a
        // number typed at the console is taken as meant - there is nothing here
        // that a bigger radius can break, only more chests to walk.
        const int RangeMeters = Math::Max(QoLSettings::HotDepositRangeMeters.GetInt(), 0);
        const float Range = float(RangeMeters) * 100.0f;
        const float RangeSquared = Math::Square(Range);
        const FVector PlayerLocation = Player.ActorLocation;

        TArray<AChestActor> AllChests;
        GetAllActorsOfClass(AChestActor, AllChests);

        TArray<float> DistancesSquared;

        for (AChestActor Chest : AllChests)
        {
            if (!IsValid(Chest) || Chest.IsPreviewBuilding())
                continue;

            UInventoryComponent ChestInventory = Chest.GetInventory();
            if (ChestInventory == nullptr || !ChestInventory.IsInteractionEnabled())
                continue;

            const float DistanceSquared = PlayerLocation.DistSquared(Chest.ActorLocation);
            if (DistanceSquared > RangeSquared)
                continue;

            int Index = 0;
            while (Index < DistancesSquared.Num() && DistancesSquared[Index] <= DistanceSquared)
                Index++;

            DistancesSquared.Insert(DistanceSquared, Index);
            OutChests.Insert(Chest, Index);
        }
    }

    /**
     * Stores into one chest, adding what moved to PendingItemsStored and the
     * stacks it emptied out of the player's inventory to PendingStacksStored.
     * Accumulated into members rather than returned through out-parameters,
     * which would need a primitive by-reference argument - something no script
     * in the game's own tree does.
     *
     * Counted from each stack as it is transferred rather than by diffing the
     * inventory afterwards. A stack's StackSize updates synchronously - the
     * game's own MergeIntoExistingStacks reads it straight back after calling
     * Transfer - whereas every attempt to measure this by reading the inventory
     * list back has reported no change at all, in the same tick and a frame
     * later, on both the player's side and the chest's.
     */
    private void StoreSimilarInto(UInventoryComponent PlayerInventory, UInventoryComponent ChestInventory, int FirstSlot, int LastSlot)
    {
        if (ChestInventory == nullptr)
            return;

        TArray<FGameplayTag> ChestItemTypes;
        if (!ReadChestItemTypes(ChestInventory, ChestItemTypes))
        {
            PendingChestsSkipped++;
            LogLine(f"  {DescribeInventoryOwner(ChestInventory)}: skipped, holds an item with no definition");
            return;
        }

        int Matched = 0;
        int Stored = 0;
        int Sent = 0;
        const bool bHost = System::IsServer();

        // Snapshotting the slots matters: each transfer rewrites the inventory
        // this list came from.
        TArray<UItemStack> Stacks = PlayerInventory.GetAllItemStacksFromSlotsSorted(FirstSlot, LastSlot);
        int Offered = 0;
        for (UItemStack Stack : Stacks)
        {
            if (Stack == nullptr || Stack.IsEmpty())
                continue;

            // Same guard as the chest side, for the same reason: the transfer
            // this would lead to reads the definition out of both ends.
            if (Stack.GetItemDefinition() == nullptr)
                continue;

            Offered++;

            if (!ChestItemTypes.Contains(Stack.GetItemTag()))
                continue;

            Matched++;

            // Already promised to a nearer chest, and the host hasn't answered
            // yet. Asking again would only move it on from there to here.
            if (!bHost && IsAlreadyRequested(Stack))
                continue;

            const int SizeBefore = Stack.GetStackSize();
            const int RoomFor = ChestInventory.GetAvailableItemCapacity(Stack.GetItemDefinition());

            // Asked before the transfer rather than left to it. The transfer
            // ends in CanAddItemStack(Stack), whose bound signature is
            // CanAddItemStack(ItemStack, bBroadcastResult = true) - so a chest
            // with no room announces the fact, and one press against a full base
            // fires the game's "inventory full" warning once per matching stack
            // per chest. Nothing else is skipped by this: a chest with room for
            // part of a stack still gets offered it, and takes the part.
            if (RoomFor <= 0)
            {
                PendingStacksNoRoom++;
                if (QoLSettings::HotDepositDebug.GetBool())
                {
                    const FName FullItemName = Stack.GetItemTag().GetTagName();
                    LogLine(f"    {FullItemName}: chest has no room, not offered");
                }
                continue;
            }

            // The game's own "put this stack in that inventory" path (the
            // SmartTransferItemStack mixin in Gameplay/Inventory): it tops up
            // matching stacks first and only then claims a free slot, so a full
            // chest still absorbs whatever fits into what it already holds.
            Sent++;
            PendingStacksSent++;

            if (!bHost)
            {
                // Written down before asking, and counted once the host has
                // done it - see StepAwaitHost.
                FDepositRequest Request;
                Request.Stack = Stack;
                Request.SizeBefore = SizeBefore;
                Requests.Add(Request);

                ChestInventory.SmartTransferItemStack(Stack);
                continue;
            }

            ChestInventory.SmartTransferItemStack(Stack);

            // Either the whole stack was relocated into the chest - in which
            // case everything it held went, merged or not - or part of it was
            // merged away and the shortfall is what moved.
            const bool bRelocated = (Stack.GetOwningInventory() == ChestInventory);
            int MovedFromStack = SizeBefore - Stack.GetStackSize();
            if (bRelocated)
                MovedFromStack = SizeBefore;

            // A slot only comes free if the stack left outright. Topping up a
            // stack the chest already had moves items without freeing anything,
            // which is exactly why the message counts stacks and not items.
            const bool bSlotFreed = bRelocated || Stack.GetStackSize() <= 0;

            Stored += MovedFromStack;
            PendingItemsStored += MovedFromStack;
            if (bSlotFreed)
                PendingStacksStored++;

            if (QoLSettings::HotDepositDebug.GetBool())
            {
                const FName ItemName = Stack.GetItemTag().GetTagName();
                const int SizeAfter = Stack.GetStackSize();
                LogLine(f"    {ItemName}: had {SizeBefore}, chest had room for {RoomFor}, left with {SizeAfter}, counted {MovedFromStack} moved");
            }
        }

        // The widest of the three, since every chest is offered the same stacks.
        PendingStacksOffered = Math::Max(PendingStacksOffered, Offered);
        PendingStacksMatched += Matched;

        // Per type rather than per chest, so two chests holding logs don't
        // report the same held-back logs twice.
        for (const FGameplayTag& HotbarTag : PendingHotbarTags)
        {
            if (ChestItemTypes.Contains(HotbarTag) && !PendingHotbarMatches.Contains(HotbarTag))
                PendingHotbarMatches.Add(HotbarTag);
        }

        // Answers "why didn't that chest take anything" - almost always either
        // the chest holds no types the player has, the player's copies are in
        // the hotbar and the hotbar is being skipped, or the chest is full.
        // Logged without the diagnostic setting on whenever a chest wanted
        // something and took none of it, because that is the state someone
        // reports as "it only deposited some of it" and a press's own summary
        // cannot say which chest fell short.
        if (QoLSettings::HotDepositDebug.GetBool() || (Matched > 0 && Stored <= 0 && bHost))
        {
            const int TypeCount = ChestItemTypes.Num();
            const int StackCount = Stacks.Num();
            const int FreeSlots = ChestInventory.GetEmptySlotCount();
            LogLine(f"  {DescribeInventoryOwner(ChestInventory)}: holds {TypeCount} type(s), {FreeSlots} free slot(s), player offered {StackCount} stack(s), {Matched} matched, {Sent} sent, {Stored} stored so far");
        }
    }

    /**
     * The item types a chest holds, or false if it can't be read safely.
     *
     * Deliberately not the game's own UInventoryComponent::GetAllItemTypes
     * mixin, which this used to call. That mixin reads
     * `ItemStack.ItemDefinition.ItemTag` with no null check, and a chest holding
     * an item whose definition the game cannot resolve - a stack still
     * replicating, or one left by a since-removed item - makes it dereference
     * null. An Angelscript null dereference is not survivable in the way a
     * script error inside one widget is: it unwinds the whole call, so one bad
     * chest took down the entire keypress from inside Tick. That is what made
     * hot deposit "just fail" sometimes, and what swallowed the notification on
     * presses that had already stored into the chests ahead of the bad one,
     * since the bookkeeping that counts and reports is at the end (confirmed
     * from Hercules.log: eleven aborted presses in one session, each stack
     * ending at GetAllItemTypes line 205).
     *
     * A chest that fails here is skipped whole rather than per-stack: the
     * transfer it would lead to goes through MergeIntoExistingStacks, which
     * walks that same list of stacks and reads the same field, so a chest with
     * one unreadable item is not safe to deposit into either.
     */
    private bool ReadChestItemTypes(UInventoryComponent ChestInventory, TArray<FGameplayTag>& OutTypes)
    {
        OutTypes.Empty();

        for (UItemStack Stack : ChestInventory.GetAllItemStacks())
        {
            if (Stack == nullptr || Stack.GetItemDefinition() == nullptr)
                return false;

            const FGameplayTag Tag = Stack.GetItemTag();
            if (!OutTypes.Contains(Tag))
                OutTypes.Add(Tag);
        }

        return true;
    }

    // The item types held in one slot range, for the hotbar read-out. Unreadable
    // stacks are passed over rather than failing the whole range: nothing is
    // transferred off the back of this, it only decides what the message says.
    private void ReadItemTypesInSlots(UInventoryComponent Inventory, int FirstSlot, int LastSlot, TArray<FGameplayTag>& OutTypes)
    {
        for (UItemStack Stack : Inventory.GetAllItemStacksFromSlotsSorted(FirstSlot, LastSlot))
        {
            if (Stack == nullptr || Stack.IsEmpty() || Stack.GetItemDefinition() == nullptr)
                continue;

            const FGameplayTag Tag = Stack.GetItemTag();
            if (!OutTypes.Contains(Tag))
                OutTypes.Add(Tag);
        }
    }

    // What to call a chest in the log. Its actor name rather than the name the
    // player gave it: the point is to be able to find the one chest that is
    // behaving oddly, and two chests can carry the same label.
    private FName DescribeInventoryOwner(UInventoryComponent Inventory)
    {
        AActor Owner = Inventory.GetOwner();
        if (Owner == nullptr)
            return n"<no owner>";

        return Owner.GetName();
    }

    // Every item in an inventory, slot ranges and all. GetAllItemStacks() is the
    // unfiltered list, unlike GetAllItemStacksFromSlotsSorted.
    private int CountAllItems(UInventoryComponent Inventory)
    {
        if (Inventory == nullptr)
            return 0;

        int Total = 0;
        for (UItemStack Stack : Inventory.GetAllItemStacks())
        {
            if (Stack != nullptr)
                Total += Stack.GetStackSize();
        }
        return Total;
    }

    /**
     * The game's own on-screen message banner, the same four steps
     * ANewAreaUITrigger::ShowText uses: ask the manager, fill a plain-text
     * payload, and show it locally.
     *
     * KeyItem rather than Location as the message type - both only fill a text
     * block in the same switcher, but Location is the "entered a new area" title
     * the player already sees regularly, and borrowing it would read as a false
     * area change. Swapping the type is a one-word change if the other styling
     * turns out to look better.
     *
     * LocalShowOnScreenMessage, not BroadcastAddOnScreenMessage: tidying your
     * own inventory isn't news to the rest of the server, and broadcasting is a
     * UFUNCTION(Server) round trip.
     */
    private void ShowBanner(int ItemsStored, int StacksStored)
    {
        AOnScreenMessageManager ScreenMessageManager = AGameManager::Get(AOnScreenMessageManager);
        if (ScreenMessageManager == nullptr)
        {
            LogLine("Hot deposit: no OnScreenMessageManager in this world, banner skipped");
            return;
        }

        // Stacks, because that is how many inventory slots just came free.
        FString Message = f"Deposited {StacksStored} stacks to nearby chests";
        if (StacksStored == 1)
            Message = "Deposited 1 stack to nearby chests";

        // A press can move items without freeing a slot, by topping up stacks a
        // chest already had. "0 stacks" would read as nothing having happened,
        // so those fall back to reporting the items.
        if (StacksStored <= 0)
        {
            Message = f"Topped up nearby chests with {ItemsStored} items";
            if (ItemsStored == 1)
                Message = "Topped up nearby chests with 1 item";
        }

        ShowMessage(ScreenMessageManager, Message);
    }

    // For the press that did nothing but had a reason worth hearing. Silent if
    // there is no manager, unlike ShowBanner: nothing was stored, so there is
    // nothing a missing banner would be hiding.
    private void ShowMessageIfPossible(const FString& Message)
    {
        AOnScreenMessageManager ScreenMessageManager = AGameManager::Get(AOnScreenMessageManager);
        if (ScreenMessageManager == nullptr)
            return;

        ShowMessage(ScreenMessageManager, Message);
    }

    private void ShowMessage(AOnScreenMessageManager ScreenMessageManager, const FString& Message)
    {
        FOnScreenMessageRequest Request;
        Request.MessageType = EScreenMessageType::KeyItem;

        FOnScreenMessageRequestPayload_PlainText Payload;
        Payload.Text = FText::FromString(Message);
        Request.Payload.InitializeAs(Payload);

        ScreenMessageManager.LocalShowOnScreenMessage(Request);

        // Logged so a missing banner can be told apart from a banner that was
        // never asked for.
        LogLine(f"Hot deposit: banner requested - {Message}");
    }

    // Log-only: on-screen debug text is compiled out of this Shipping build. No
    // world-context argument - Binds.Cache lists one, but __WorldContext
    // parameters are filled in by the engine and don't appear in the signature
    // script sees.
    private void LogLine(const FString& Message)
    {
        System::PrintString(f"[WitchspireQoL] {Message}", false, true);
    }
}

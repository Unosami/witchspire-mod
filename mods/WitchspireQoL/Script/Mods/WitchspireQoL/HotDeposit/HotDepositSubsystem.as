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
 * Three things worth knowing about the result:
 *   - The hotbar is left alone unless the settings menu says otherwise. The
 *     chest UI's own "Store All" skips it too whenever there is anything else to
 *     store, and a key pressed out in the world has more reason to: nothing is
 *     on screen to show what just left your quickslots.
 *   - In multiplayer a chest the client has never opened may not have its
 *     contents replicated yet, in which case it reads as empty and is skipped.
 *     Nothing is lost; the chest just doesn't take anything that press.
 *   - A chest holding an item the game can't resolve to a definition is skipped
 *     whole and counted, rather than risking a null dereference inside the
 *     game's own transfer code - see ReadChestItemTypes.
 */
namespace HotDeposit
{
    // The range slider's ceiling, in metres. Generous on purpose: the press
    // costs one GetAllActorsOfClass sweep whatever the number is, and a mature
    // base is bigger than the 60 m this used to stop at. Setting the console
    // variable directly isn't clamped at all, for anyone with a reason to.
    const int MaxRangeMeters = 200;
}

class UHotDepositSubsystem : UScriptWorldSubsystem
{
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

    // The item types sitting in the hotbar while the hotbar is being skipped,
    // and which of them a chest in range would have taken. "Nothing matched" and
    // "it all matched, but it is in your quickslots" look identical from the
    // outside, and the second is the likelier one when a press surprises
    // someone, so the message gets to tell them apart.
    private TArray<FGameplayTag> PendingHotbarTags;
    private TArray<FGameplayTag> PendingHotbarMatches;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        // Before handling a new press, so a held-down key can't lose a count.
        if (bDepositPending)
            FinishPendingDeposit();

        if (!QoLSettings::HotDepositEnabled.GetBool())
            return;

        APlayerController PC = Game::GetLocalPlayerController();
        if (PC == nullptr || !QoLKeys::GameplayHotkeysAllowed())
            return;

        if (!QoLKeys::WasPressed(PC, QoLKeys::ActionHotDeposit))
            return;

        StartDeposit();
    }

    private void StartDeposit()
    {
        APlayerCharacter Player = Game::GetLocalPlayer();
        if (Player == nullptr)
            return;

        UInventoryComponent PlayerInventory = Player.InventoryComp;
        if (PlayerInventory == nullptr)
            return;

        const int FirstSlot = QoLSettings::HotDepositIncludeHotbar.GetBool() ? 0 : Player.HotbarComp.GetSlotCount();
        const int LastSlot = PlayerInventory.GetCapacity() - 1;
        if (FirstSlot > LastSlot)
            return;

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
        PendingHotbarMatches.Empty();

        // Only when there is a hotbar being held back; including it leaves
        // nothing for this to explain.
        PendingHotbarTags.Empty();
        if (FirstSlot > 0)
            ReadItemTypesInSlots(PlayerInventory, 0, FirstSlot - 1, PendingHotbarTags);

        for (AChestActor Chest : Chests)
            StoreSimilarInto(PlayerInventory, Chest.GetInventory(), FirstSlot, LastSlot);

        bDepositPending = true;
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
        const bool bBlocked = (ItemsStored <= 0 && PendingStacksMatched > 0);

        const int HotbarMatches = PendingHotbarMatches.Num();

        FString Summary;
        if (ChestsInRange == 0)
            Summary = "no chests in range";
        else if (ItemsStored > 0)
            Summary = f"stored {ItemsStored} item(s) in {StacksStored} stack(s) across {ChestsInRange} chest(s) in range";
        else if (bBlocked)
            Summary = f"the {ChestsInRange} chest(s) in range want what you are carrying but have no room for it";
        else if (HotbarMatches > 0)
            Summary = f"nothing in your inventory matches the {ChestsInRange} chest(s) in range, but {HotbarMatches} item type(s) in your hotbar would - tick 'Store from the hotbar too'";
        else
            Summary = f"nothing you are carrying matches the {ChestsInRange} chest(s) in range";

        if (ChestsSkipped > 0)
            Summary += f" ({ChestsSkipped} chest(s) skipped - unreadable contents)";

        LogLine(f"Hot deposit: {Summary} (inventory {PendingItemsBefore} -> {ItemsAfter})");
        QoLSettings::HotDepositLastResult.SetString(Summary);

        // Logged without the diagnostic setting on, because this is the state
        // someone reports as "it didn't work" and the numbers are the whole
        // answer: a hotbar-only match and an empty chest both look identical
        // from the outside.
        if (ItemsStored <= 0 && ChestsInRange > 0)
        {
            const FString HotbarNote = QoLSettings::HotDepositIncludeHotbar.GetBool() ? "included" : "skipped";
            LogLine(f"  offered {PendingStacksOffered} stack(s) from the inventory (hotbar {HotbarNote}), {PendingStacksMatched} chest-stack match(es), {HotbarMatches} hotbar type(s) a chest would take");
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

            const int SizeBefore = Stack.GetStackSize();
            const int RoomFor = ChestInventory.GetAvailableItemCapacity(Stack.GetItemDefinition());

            // The game's own "put this stack in that inventory" path (the
            // SmartTransferItemStack mixin in Gameplay/Inventory): it tops up
            // matching stacks first and only then claims a free slot, so a full
            // chest still absorbs whatever fits into what it already holds.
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

        if (QoLSettings::HotDepositDebug.GetBool())
        {
            // Answers "why didn't that chest take anything" - almost always
            // either the chest holds no types the player has, or the player's
            // copies are in the hotbar and the hotbar is being skipped.
            const int TypeCount = ChestItemTypes.Num();
            const int StackCount = Stacks.Num();
            const int FreeSlots = ChestInventory.GetEmptySlotCount();
            LogLine(f"  {DescribeInventoryOwner(ChestInventory)}: holds {TypeCount} type(s), {FreeSlots} free slot(s), player offered {StackCount} stack(s), {Matched} matched, {Stored} stored");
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

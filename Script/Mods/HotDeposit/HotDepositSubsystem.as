/**
 * Hot deposit: one keypress (default ".") runs the chest UI's "Store Similar"
 * against every nearby chest at once, without opening any of them.
 *
 * "Store Similar" is deliberately the rule rather than "store everything": a
 * chest only takes item types it is already holding, so a base whose chests are
 * each sorted by hand stays sorted. That rule, and the code that reads it off a
 * chest, are the game's own - UChestInventoryWidget::StoreSimilar in
 * UserInterface/Crafting/Chest/ChestInventoryWidget.as does the same
 * GetAllItemTypes() lookup per chest.
 *
 * World subsystems are instantiated automatically by the engine for every world,
 * so this file only needs to exist under the Angelscript root for the mod to be
 * "installed" - no registration and no edits to the game's own scripts.
 *
 * Two things worth knowing about the result:
 *   - The hotbar is left alone unless the settings menu says otherwise. The
 *     chest UI's own "Store All" skips it too whenever there is anything else to
 *     store, and a key pressed out in the world has more reason to: nothing is
 *     on screen to show what just left your quickslots.
 *   - In multiplayer a chest the client has never opened may not have its
 *     contents replicated yet, in which case it reads as empty and is skipped.
 *     Nothing is lost; the chest just doesn't take anything that press.
 */
class UHotDepositSubsystem : UScriptWorldSubsystem
{
    // How much the deposit moved is counted a frame after the transfers, not
    // during them - see FinishPendingDeposit for why.
    private bool bDepositPending = false;
    private int PendingItemsBefore = 0;
    private int PendingItemsStored = 0;
    private int PendingChestsInRange = 0;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        // Before handling a new press, so a held-down key can't lose a count.
        if (bDepositPending)
            FinishPendingDeposit();

        if (!ModSettings::HotDepositEnabled.GetBool())
            return;

        APlayerController PC = Game::GetLocalPlayerController();
        if (PC == nullptr || !ModKeys::GameplayHotkeysAllowed())
            return;

        if (!ModKeys::WasPressed(PC, ModKeys::ActionHotDeposit))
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

        const int FirstSlot = ModSettings::HotDepositIncludeHotbar.GetBool() ? 0 : Player.HotbarComp.GetSlotCount();
        const int LastSlot = PlayerInventory.GetCapacity() - 1;
        if (FirstSlot > LastSlot)
            return;

        TArray<AChestActor> Chests;
        FindChestsInRange(Player, Chests);

        // Read before anything moves, so this one is of settled state.
        PendingItemsBefore = CountAllItems(PlayerInventory);
        PendingChestsInRange = Chests.Num();

        PendingItemsStored = 0;
        for (AChestActor Chest : Chests)
            PendingItemsStored += StoreSimilarInto(PlayerInventory, Chest.GetInventory(), FirstSlot, LastSlot);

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

        // Both numbers go in the log unconditionally: this count has been wrong
        // three times now, and the raw figures are what settle it. ItemsStored
        // is tallied from the transfers themselves; the inventory totals either
        // side are only here to be compared against it.
        FString Summary;
        if (PendingChestsInRange == 0)
            Summary = "no chests in range";
        else if (ItemsStored <= 0)
            Summary = f"nothing matched in the {PendingChestsInRange} chest(s) in range";
        else
            Summary = f"stored {ItemsStored} item(s) across {PendingChestsInRange} chest(s) in range";

        LogLine(f"Hot deposit: {Summary} (transfers moved {PendingItemsStored}, inventory {PendingItemsBefore} -> {ItemsAfter})");
        ModSettings::HotDepositLastResult.SetString(Summary);

        // Only on a press that actually stored something. A press that stored
        // nothing is the common case for a second press in a row, and the banner
        // queues rather than replaces - announcing those would stack up three
        // seconds of "nothing happened" in front of the player.
        if (ItemsStored > 0 && ModSettings::HotDepositNotify.GetBool())
            ShowBanner(ItemsStored);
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
        const float Range = float(ModSettings::HotDepositRangeMeters.GetInt()) * 100.0f;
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
     * Returns how many items this chest actually took.
     *
     * Counted from each stack as it is transferred rather than by diffing the
     * inventory afterwards. A stack's StackSize updates synchronously - the
     * game's own MergeIntoExistingStacks reads it straight back after calling
     * Transfer - whereas every attempt to measure this by reading the inventory
     * list back has reported no change at all, in the same tick and a frame
     * later, on both the player's side and the chest's.
     */
    private int StoreSimilarInto(UInventoryComponent PlayerInventory, UInventoryComponent ChestInventory, int FirstSlot, int LastSlot)
    {
        if (ChestInventory == nullptr)
            return 0;

        TArray<FGameplayTag> ChestItemTypes = ChestInventory.GetAllItemTypes();

        int Matched = 0;
        int Stored = 0;

        // Snapshotting the slots matters: each transfer rewrites the inventory
        // this list came from.
        TArray<UItemStack> Stacks = PlayerInventory.GetAllItemStacksFromSlotsSorted(FirstSlot, LastSlot);
        for (UItemStack Stack : Stacks)
        {
            if (Stack == nullptr || Stack.IsEmpty())
                continue;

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
            int MovedFromStack = SizeBefore - Stack.GetStackSize();
            if (Stack.GetOwningInventory() == ChestInventory)
                MovedFromStack = SizeBefore;

            Stored += MovedFromStack;

            if (ModSettings::HotDepositDebug.GetBool())
            {
                const FName ItemName = Stack.GetItemTag().GetTagName();
                const int SizeAfter = Stack.GetStackSize();
                LogLine(f"    {ItemName}: had {SizeBefore}, chest had room for {RoomFor}, left with {SizeAfter}, counted {MovedFromStack} moved");
            }
        }

        if (ModSettings::HotDepositDebug.GetBool())
        {
            // Answers "why didn't that chest take anything" - almost always
            // either the chest holds no types the player has, or the player's
            // copies are in the hotbar and the hotbar is being skipped.
            AActor ChestOwner = ChestInventory.GetOwner();
            FName ChestName = n"<no owner>";
            if (ChestOwner != nullptr)
                ChestName = ChestOwner.GetName();

            const int TypeCount = ChestItemTypes.Num();
            const int StackCount = Stacks.Num();
            const int FreeSlots = ChestInventory.GetEmptySlotCount();
            LogLine(f"  {ChestName}: holds {TypeCount} type(s), {FreeSlots} free slot(s), player offered {StackCount} stack(s), {Matched} matched, {Stored} stored");
        }

        return Stored;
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
    private void ShowBanner(int ItemsStored)
    {
        AOnScreenMessageManager ScreenMessageManager = AGameManager::Get(AOnScreenMessageManager);
        if (ScreenMessageManager == nullptr)
        {
            LogLine("Hot deposit: no OnScreenMessageManager in this world, banner skipped");
            return;
        }

        FString Message = f"Deposited {ItemsStored} items to nearby chests";
        if (ItemsStored == 1)
            Message = "Deposited 1 item to nearby chests";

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
        System::PrintString(f"[WitchspireMod] {Message}", false, true);
    }
}

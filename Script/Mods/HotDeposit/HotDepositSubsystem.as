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
    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        if (!ModSettings::HotDepositEnabled.GetBool())
            return;

        APlayerController PC = Game::GetLocalPlayerController();
        if (PC == nullptr || !ModKeys::GameplayHotkeysAllowed())
            return;

        if (!ModKeys::WasPressed(PC, ModKeys::ActionHotDeposit))
            return;

        DepositToNearbyChests();
    }

    private void DepositToNearbyChests()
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

        int ItemsStored = 0;
        int ChestsFilled = 0;

        for (AChestActor Chest : Chests)
        {
            UInventoryComponent ChestInventory = Chest.GetInventory();

            // Measured on the receiving chest, not on the player.
            //
            // The first version of this counted what the player lost across
            // slots hotbar..capacity-1 and read zero for deposits that really
            // happened - confirmed in game, cause never pinned down. A chest's
            // gain needs no slot arithmetic at all (GetAllItemStacks() is the
            // whole inventory, unfiltered), so it can't go wrong the same way,
            // and it is the number the message is about anyway. The diagnostic
            // below logs both readings if that ever needs settling.
            const int ChestCountBefore = CountAllItems(ChestInventory);
            const int PlayerCountBefore = CountAllItems(PlayerInventory);

            StoreSimilarInto(PlayerInventory, ChestInventory, FirstSlot, LastSlot);

            const int Gained = CountAllItems(ChestInventory) - ChestCountBefore;

            if (ModSettings::HotDepositDebug.GetBool())
            {
                // Both readings, so a wrong number says which call is lying.
                const int PlayerLost = PlayerCountBefore - CountAllItems(PlayerInventory);
                const int PlayerLostInRange = CountItemsInSlots(PlayerInventory, FirstSlot, LastSlot);
                const FName ChestName = Chest.GetName();
                LogLine(f"{ChestName}: chest gained {Gained}, player total lost {PlayerLost}, player still holds {PlayerLostInRange} in slots {FirstSlot}..{LastSlot}");
            }

            if (Gained > 0)
            {
                ItemsStored += Gained;
                ChestsFilled++;
            }
        }

        Report(ItemsStored, ChestsFilled, Chests.Num());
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

    private void StoreSimilarInto(UInventoryComponent PlayerInventory, UInventoryComponent ChestInventory, int FirstSlot, int LastSlot)
    {
        if (ChestInventory == nullptr)
            return;

        TArray<FGameplayTag> ChestItemTypes = ChestInventory.GetAllItemTypes();
        if (ChestItemTypes.IsEmpty())
            return;

        // Snapshotting the slots matters: each transfer rewrites the inventory
        // this list came from.
        TArray<UItemStack> Stacks = PlayerInventory.GetAllItemStacksFromSlotsSorted(FirstSlot, LastSlot);
        for (UItemStack Stack : Stacks)
        {
            if (Stack == nullptr || Stack.IsEmpty())
                continue;

            if (!ChestItemTypes.Contains(Stack.GetItemTag()))
                continue;

            // The game's own "put this stack in that inventory" path (the
            // SmartTransferItemStack mixin in Gameplay/Inventory): it tops up
            // matching stacks first and only then claims a free slot, so a full
            // chest still absorbs whatever fits into what it already holds.
            ChestInventory.SmartTransferItemStack(Stack);
        }
    }

    // Only for the diagnostic above: the slot-ranged read that got the count
    // wrong in the first place, kept so the log can show both side by side.
    private int CountItemsInSlots(UInventoryComponent Inventory, int FirstSlot, int LastSlot)
    {
        if (Inventory == nullptr)
            return 0;

        int Total = 0;
        for (UItemStack Stack : Inventory.GetAllItemStacksFromSlotsSorted(FirstSlot, LastSlot))
        {
            if (Stack != nullptr)
                Total += Stack.GetStackSize();
        }
        return Total;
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

    // Log-only: on-screen debug text is compiled out of this Shipping build. No
    // world-context argument - Binds.Cache lists one, but __WorldContext
    // parameters are filled in by the engine and don't appear in the signature
    // script sees.
    private void LogLine(const FString& Message)
    {
        System::PrintString(f"[WitchspireMod] {Message}", false, true);
    }

    private void Report(int ItemsStored, int ChestsFilled, int ChestsInRange)
    {
        FString Summary;
        if (ChestsInRange == 0)
            Summary = "no chests in range";
        else if (ItemsStored == 0)
            Summary = f"nothing matched in the {ChestsInRange} chest(s) in range";
        else
            Summary = f"stored {ItemsStored} item(s) across {ChestsFilled} of {ChestsInRange} chest(s)";

        ModSettings::HotDepositLastResult.SetString(Summary);

        LogLine(f"Hot deposit: {Summary}");

        // Only on a press that actually stored something. A press that stored
        // nothing is the common case for a second press in a row, and the
        // banner queues rather than replaces - announcing those would stack up
        // three seconds of "nothing happened" in front of the player.
        if (ItemsStored > 0 && ModSettings::HotDepositNotify.GetBool())
            ShowBanner(ItemsStored);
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
            return;

        FString Message = f"Deposited {ItemsStored} items to nearby chests";
        if (ItemsStored == 1)
            Message = "Deposited 1 item to nearby chests";

        FOnScreenMessageRequest Request;
        Request.MessageType = EScreenMessageType::KeyItem;

        FOnScreenMessageRequestPayload_PlainText Payload;
        Payload.Text = FText::FromString(Message);
        Request.Payload.InitializeAs(Payload);

        ScreenMessageManager.LocalShowOnScreenMessage(Request);
    }
}

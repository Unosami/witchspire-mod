/**
 * Press H (rebindable) to toggle auto-move-forward; press it again, or A/S/D,
 * to cancel. Holding Shift while auto-running sprints, same as holding Shift
 * while actually holding W. Can be disabled entirely from the mod settings menu
 * (see Script/Mods/Settings).
 *
 * World subsystems are instantiated automatically by the engine for every
 * world, so this file only needs to exist under the Angelscript root for the
 * mod to be "installed" - no registration or edits to other files required.
 */
class UAutoRunSubsystem : UScriptWorldSubsystem
{
    // Keyed by local player index, since Gameplay::GetNumPlayerControllers()
    // can report more than one in local multiplayer.
    private TArray<bool> bAutoRunByPlayerIndex;

    UFUNCTION(BlueprintOverride)
    void Tick(float DeltaTime)
    {
        // Read once rather than per iteration: it is the loop's bound, so in the
        // loop header it is a call per player per frame for a number that cannot
        // change inside the body.
        const int ControllerCount = Gameplay::GetNumPlayerControllers();

        for (int Idx = 0; Idx < ControllerCount; Idx++)
        {
            APlayerController PC = Gameplay::GetPlayerController(Idx);
            if (PC == nullptr || !PC.IsLocalController())
                continue;

            while (bAutoRunByPlayerIndex.Num() <= Idx)
                bAutoRunByPlayerIndex.Add(false);

            if (!QoLSettings::AutoRunEnabled.GetBool())
            {
                if (bAutoRunByPlayerIndex[Idx])
                    SetAutoRun(Idx, false);
                continue;
            }

            // Gated so the toggle key isn't read out of a menu or a text box.
            // Only the toggle is gated, not the movement below: auto-run that is
            // already on keeps going while a menu is open, as it always has.
            if (QoLKeys::GameplayHotkeysAllowed() && QoLKeys::WasPressed(PC, QoLKeys::ActionAutoRun))
                SetAutoRun(Idx, !bAutoRunByPlayerIndex[Idx]);

            if (!bAutoRunByPlayerIndex[Idx])
                continue;

            // Any manual strafe/backward input hands control straight back to
            // the player. W is deliberately not checked: a real W press during
            // auto-run is a no-op anyway, same direction either way.
            if (PC.IsInputKeyDown(EKeys::A) || PC.IsInputKeyDown(EKeys::S) || PC.IsInputKeyDown(EKeys::D))
            {
                SetAutoRun(Idx, false);
                continue;
            }

            APlayerCharacter Player = Cast<APlayerCharacter>(Gameplay::GetPlayerPawn(Idx));
            if (Player == nullptr || Player.MoveInputAction == nullptr)
                continue;

            UEnhancedInputLocalPlayerSubsystem EnhancedInputSubsystem = UEnhancedInputLocalPlayerSubsystem::Get(PC);
            if (EnhancedInputSubsystem == nullptr)
                continue;

            // Feeds a plain "forward" axis value (X=forward, Y=right, matching
            // the raw stick/WASD convention) through the real Move action, so
            // its own modifiers (camera-relative transform, etc.) and anything
            // gated on real input (e.g. Sprint) behave exactly as if W were
            // physically held.
            EnhancedInputSubsystem.InjectInputVectorForAction(Player.MoveInputAction, FVector(1.0, 0.0, 0.0), TArray<UInputModifier>(), TArray<UInputTrigger>());
        }
    }

    private void SetAutoRun(int Idx, bool bEnable)
    {
        bAutoRunByPlayerIndex[Idx] = bEnable;

        // Log-only: Print() draws nothing here, since on-screen debug text is
        // compiled out of this Shipping build.
        FString State = "off";
        if (bEnable)
            State = "on";
        System::PrintString(f"[WitchspireQoL] Auto-run {State}", false, true);
    }
}

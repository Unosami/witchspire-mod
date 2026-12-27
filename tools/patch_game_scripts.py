#!/usr/bin/env python3
"""Applies this repo's hooks to Witchspire's own Angelscript sources.

Most of a mod can live as new files under Script/Mods, but a few features have
to hook code inside a game class - Angelscript has no way to override or
monkey-patch an existing class, and the members involved are `protected`. The
game recompiles Hercules/Script from source on every launch, so editing those
sources in place is a supported-by-accident but reliable mod mechanism.

Each hook is a marked, self-describing hunk that delegates straight into a file
under Script/Mods, so the footprint in game code stays small and obvious. The
pristine original is kept alongside as <name>.witchspire-mod.bak; --revert puts
it back. Re-running is safe: an already-patched file is left alone.

Verifying a game update hasn't moved the anchors is the point of the exact
string matching below - a changed anchor fails loudly instead of silently
skipping a hook.
"""

import argparse
import pathlib
import sys

MARKER = "WITCHSPIRE-MOD"
BACKUP_DIR_NAME = "WitchspireModBackups"

# path relative to Hercules/Script -> list of (anchor, replacement) pairs.
# Every anchor must appear exactly once in the pristine file.
# path relative to Hercules/Script -> list of (anchor, replacement) pairs.
# Every anchor must appear exactly once in the pristine file.
PATCHES = {
    # ---- Passive skill effects (Script/Mods/PassiveSkills) -----------------
    # Most of that mod is gameplay effects on attributes the game already has,
    # applied from a world subsystem with no hooks at all. These five cover the
    # parts with no attribute behind them.
    "Gameplay/Interaction/Interactions/Interaction_Harvestable.as": [
        # Farming: extra harvests from a plant, one roll per tier the skill has
        # opened, on top of the game's own single double-drop roll. GrantLoot is
        # private to this class, which is why the loop lives here rather than in
        # the mod.
        (
            "        const float DoubleDropChance = Player.AbilityComp.GetAttributeCurrentValue(DoubleDropChanceAttribute, 0);\n",
            "        // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "        // Farming skill: extra produce from a plant. Rolls separately from,\n"
            "        // and stacks with, the double-drop roll below. Plants only - see\n"
            "        // Mods/PassiveSkills/PassiveSkillEffects.as.\n"
            "        const int ModExtraHarvests = PassiveSkills::RollExtraHarvests(Player, Context.Interactable.Owner);\n"
            "        for (int ModHarvest = 0; ModHarvest < ModExtraHarvests; ModHarvest++)\n"
            "        {\n"
            "            GrantLoot(Player, LootComponent);\n"
            "        }\n"
            "        if (ModExtraHarvests > 0)\n"
            "        {\n"
            "            PassiveSkills::PlayExtraHarvestCue(Context.Interactable.Owner, LootComponent);\n"
            "        }\n"
            "        // WITCHSPIRE-MOD END\n"
            "\n"
            "        const float DoubleDropChance = Player.AbilityComp.GetAttributeCurrentValue(DoubleDropChanceAttribute, 0);\n",
        ),
    ],
    "Core/Crafting/CraftingComponent.as": [
        # Witchcraft: crafting speed at the Witchcraft Circle. Crafting, cooking
        # and alchemy each have a UWorkerAttributeSet attribute the station names
        # itself, so they need no hook; witchcraft has no such attribute. Hooked
        # here rather than in CalculateCraftingDuration because this is the one
        # place that knows *who* is crafting.
        (
            "            CraftingRequest.CrafterSpeed = (WorkSpeedAttribute.IsValid() ? AbilityComp.GetAttributeCurrentValue(WorkSpeedAttribute, 0) : 0);\n",
            "            CraftingRequest.CrafterSpeed = (WorkSpeedAttribute.IsValid() ? AbilityComp.GetAttributeCurrentValue(WorkSpeedAttribute, 0) : 0);\n"
            "            // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "            CraftingRequest.CrafterSpeed += PassiveSkills::GetWitchcraftSpeedBonus(this, CrafterInventory.Owner);\n"
            "            // WITCHSPIRE-MOD END\n",
        ),
    ],
    "Core/Movement/MovementModes/HercGroundMovementMode.as": [
        # Endurance: sprint speed. Sprint speed is a script constant rather than
        # an attribute, so there is nothing for a gameplay effect to modify. Both
        # ends of a connection scale by the same number - skill levels are
        # replicated - so the move still predicts cleanly.
        (
            "            const FVector TargetVelocity = MoveInput * MovementSettings::Sprint::HorizontalSpeed;\n",
            "            // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "            const float ModSprintSpeed = MovementSettings::Sprint::HorizontalSpeed * PassiveSkills::GetSprintSpeedScale(MoverComponent.Owner);\n"
            "            const FVector TargetVelocity = MoveInput * ModSprintSpeed;\n"
            "            // WITCHSPIRE-MOD END\n",
        ),
    ],
    # The lingering roll, rebuilt so the Bonding skill's points land outside the
    # incense multiplier instead of inside it. Vanilla multiplies the whole
    # bracket, and with a ~1% familiar base against an incense worth x10 or more
    # that made the skill the dominant term whenever one was burning. See
    # PassiveSkills::GetLingerChance.
    #
    # The game's own debug print a few lines below still shows the vanilla
    # product; the mod logs the real figure next to it.
    "Core/Character/NPCBase.as": [
        (
            "        const bool bLingerResult = Math::RandChance(LingeringChance + SuccessiveFailBonus, LingeringChanceModifier) || CVar::Familiars::AlwaysLinger.GetBool();\n",
            "        // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "        const float ModLingerChance = PassiveSkills::GetLingerChance(MaxLingeringChancePlayer, this, LingeringChance, SuccessiveFailBonus, LingeringChanceModifier);\n"
            "        const bool bLingerResult = Math::RandChance(ModLingerChance) || CVar::Familiars::AlwaysLinger.GetBool();\n"
            "        // WITCHSPIRE-MOD END\n",
        ),
    ],
    # Logs what a bonding attempt actually rolled. The Bonding skill scales the
    # familiar's own chance rather than adding to it, and the familiar's base is
    # often already 1.0, so "is this doing anything" is not answerable by feel -
    # see PassiveSkills::LogBondingRoll. Hoisting the roll into a local changes
    # nothing: || already short-circuits in the same order.
    "Gameplay/Bonding/BondingSpirit.as": [
        (
            "            if (Math::RandChance(BondingChance, BondingModifier) || CVar::Familiars::AlwaysBond.GetBool())\n",
            "            // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "            const bool bModBondRoll = Math::RandChance(BondingChance, BondingModifier) || CVar::Familiars::AlwaysBond.GetBool();\n"
            "            PassiveSkills::LogBondingRoll(Interactor, BondingChance, BondingModifier, bModBondRoll);\n"
            "            if (bModBondRoll)\n"
            "            // WITCHSPIRE-MOD END\n",
        ),
    ],
    "Gameplay/Attributes/GameplayEffectCalculation/GameplayEffectDamageCalculation.as": [
        # Logging / Mining when a gathering tool is used as a weapon. The two
        # attributes behind those skills are keyed by what is being hit
        # (Effect.Type.Resource.*), so they already cover chopping and mining
        # and do nothing for a sickle swung at something alive. Sits beside the
        # wand and spellblade bonuses because it is the same kind of bonus,
        # folded into the same modifier.
        (
            "            else if (ItemStack.IsSpellblade())\n"
            "            {\n"
            "                const float SpellbladeModifier = PlayerInstigator.AbilityComp.GetAttributeCurrentValue(UPlayerModifierAttributeSet::GetSpellbladeDamageAttribute(), 1);\n"
            "                DamageDealtModifier += SpellbladeModifier - 1;\n"
            "            }\n"
            "        }\n",
            "            else if (ItemStack.IsSpellblade())\n"
            "            {\n"
            "                const float SpellbladeModifier = PlayerInstigator.AbilityComp.GetAttributeCurrentValue(UPlayerModifierAttributeSet::GetSpellbladeDamageAttribute(), 1);\n"
            "                DamageDealtModifier += SpellbladeModifier - 1;\n"
            "            }\n"
            "            // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "            else\n"
            "            {\n"
            "                DamageDealtModifier += PassiveSkills::GetToolCombatDamageBonus(ItemStack, PlayerInstigator, EffectTypeTag);\n"
            "            }\n"
            "            // WITCHSPIRE-MOD END\n"
            "        }\n",
        ),
    ],
    # Let the hit test reach the skill list at all. The entries carry their own
    # tooltips (below), but a HitTestInvisible container anywhere above them
    # stops Slate descending into the rows, which is what kept the inventory's
    # character panel silent while its attribute rows worked.
    "UserInterface/CharacterEquipment/CharacterEquipmentWidget.as": [
        (
            "            TileView_PlayerSkill.AddItem(SlotInfo);\n"
            "        }\n",
            "            TileView_PlayerSkill.AddItem(SlotInfo);\n"
            "        }\n"
            "\n"
            "        // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "        PassiveSkills::MakeSkillListHoverable(TileView_PlayerSkill, this);\n"
            "        // WITCHSPIRE-MOD END\n",
        ),
    ],
    # "which skill is feeding this number" on the attribute rows, in both
    # character menus. The game's own tooltip for these rows is switched off in
    # shipped code - UpdateTooltip() is commented out over a crash - and only
    # ever listed item sources anyway, so this is a separate, plain tooltip and
    # leaves the game's anchor untouched. It goes on BackgroundButton because
    # that is the widget the cursor actually lands on.
    "UserInterface/CharacterPanel/CharacterPanelWidget.as": [
        # Both hunks for this file live under one key - a second dict entry for
        # the same path would silently replace this one.
        (
            "            TileView_PlayerSkill.AddItem(SlotInfo);\n"
            "        }\n",
            "            TileView_PlayerSkill.AddItem(SlotInfo);\n"
            "        }\n"
            "\n"
            "        // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "        PassiveSkills::MakeSkillListHoverable(TileView_PlayerSkill, this);\n"
            "        // WITCHSPIRE-MOD END\n",
        ),
        (
            "        Value.SetColorAndOpacity(Color);\n",
            "        Value.SetColorAndOpacity(Color);\n"
            "\n"
            "        // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "        PassiveSkills::ApplyAttributeTooltip(this, AbilityComp, Attribute, BackgroundButton, Value);\n"
            "        // WITCHSPIRE-MOD END\n",
        ),
    ],
    "UserInterface/CharacterEquipment/CharacterEquipmentStatWidget.as": [
        (
            "        ValueChange.SetColorAndOpacity(Color);\n",
            "        ValueChange.SetColorAndOpacity(Color);\n"
            "\n"
            "        // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "        PassiveSkills::ApplyAttributeTooltip(this, AbilityComp, Attribute, BackgroundButton, Value);\n"
            "        // WITCHSPIRE-MOD END\n",
        ),
    ],
    # An item's tooltip, when a skill is bolstering what the item does.
    "UserInterface/Inventory/TooltipWidget.as": [
        # Both hunks under one key - a second dict entry for the same path would
        # silently replace this one.
        #
        # A weapon skill's bonus folds into the damage line itself, beside the
        # number it modifies.
        (
            "            Text_AttributeMain.SetText(FText::Format(Localization::UserInterface::Tooltip_DamageText, AverageDamage));\n",
            "            Text_AttributeMain.SetText(FText::Format(Localization::UserInterface::Tooltip_DamageText, AverageDamage));\n"
            "            // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "            PassiveSkills::AppendWeaponSkillDamage(Text_AttributeMain, ItemDefinition, AverageDamage);\n"
            "            // WITCHSPIRE-MOD END\n",
        ),
        # Skills with no damage line to fold into - brooms - still get a row of
        # their own. Placed after the item's own effect rows and before the early
        # return, so a recipe preview (which has no item stack) gets it too and
        # the divider logic further down counts the row.
        (
            "        if (ItemStack == nullptr)\n"
            "            return;\n",
            "        // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "        PassiveSkills::AddItemSkillRows(ItemDefinition, ListView_Attributes, Spacer_Attributes);\n"
            "        // WITCHSPIRE-MOD END\n"
            "\n"
            "        if (ItemStack == nullptr)\n"
            "            return;\n",
        ),
    ],
    # The same tooltip in both skill lists - the character panel and the
    # character equipment screen each have their own near-identical widget.
    # Update() is the right place for both: Init() calls it, and so does every
    # later skill change, so the tooltip never shows a stale level.
    "UserInterface/CharacterPanel/CharacterPanelPlayerSkillWidget.as": [
        (
            "        Text_Level.SetText(FText::FromString(f\"{SkillProgress.Level}\"));\n"
            "    }\n",
            "        Text_Level.SetText(FText::FromString(f\"{SkillProgress.Level}\"));\n"
            "\n"
            "        // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "        PassiveSkills::ApplySkillTooltip(this, SkillComp, SkillTemplate, SkillProgress.Level, Text_SkillName, Text_Level, ProgressBar_LevelProgress);\n"
            "        // WITCHSPIRE-MOD END\n"
            "    }\n",
        ),
    ],
    "UserInterface/CharacterEquipment/CharacterEquipmentSkillWidget.as": [
        (
            "        Text_Level.SetText(FText::FromString(f\"{SkillProgress.Level}\"));\n"
            "    }\n",
            "        Text_Level.SetText(FText::FromString(f\"{SkillProgress.Level}\"));\n"
            "\n"
            "        // WITCHSPIRE-MOD BEGIN (passive skill effects)\n"
            "        PassiveSkills::ApplySkillTooltip(this, SkillComp, SkillTemplate, SkillProgress.Level, Text_SkillName, Text_Level, ProgressBar_LevelProgress);\n"
            "        // WITCHSPIRE-MOD END\n"
            "    }\n",
        ),
    ],
    # ---- Pickup range (Script/Mods/PickupRange) ----------------------------
    # Sizes each loose item's interactable capsule as it appears. Pickups are
    # spawned from C++ (UItemStack::SpawnPickup), so there is no script-side
    # spawn event to bind to, and a hook here beats sweeping the world on a
    # timer for them. Already-spawned items are handled by the subsystem.
    "Gameplay/Items/ItemPickup.as": [
        (
            "    UFUNCTION(BlueprintOverride)\n"
            "    void BeginPlay()\n"
            "    {\n",
            "    UFUNCTION(BlueprintOverride)\n"
            "    void BeginPlay()\n"
            "    {\n"
            "        // WITCHSPIRE-MOD BEGIN (pickup range)\n"
            "        PickupRange::ApplyToNewPickup(this);\n"
            "        // WITCHSPIRE-MOD END\n"
            "\n",
        ),
    ],
    # ---- Crafting quantity (Script/Mods/CraftingQuantity) ------------------
    "UserInterface/Crafting/Workstations/WorkstationWidget.as": [
        # 1. The widgets this mod adds to the quantity row.
        (
            "    private UWidget PrePopulateFocusedWidget;\n",
            "    private UWidget PrePopulateFocusedWidget;\n"
            "\n"
            "    // WITCHSPIRE-MOD BEGIN (crafting quantity)\n"
            "    // Widgets this mod adds to the quantity row, plus the modifier mode the\n"
            "    // hint is currently showing. See Mods/CraftingQuantity/CraftingQuantity.as.\n"
            "    private UCommonTextBlock ModStepHintDecrease;\n"
            "    private UCommonTextBlock ModStepHintIncrease;\n"
            "    private UCommonButtonBase ModMinButton;\n"
            "    private int ModStepHintMode = -1;\n"
            "    private bool bModQuantityWidgetsSized = false;\n"
            "    // WITCHSPIRE-MOD END\n",
        ),
        # 2. Build them once the quantity buttons are bound.
        (
            '            Button_SingleDecrease.OnButtonBaseClicked.AddUFunction(this, n"OnSingleDecrease");\n'
            "        }\n",
            '            Button_SingleDecrease.OnButtonBaseClicked.AddUFunction(this, n"OnSingleDecrease");\n'
            "        }\n"
            "\n"
            "        // WITCHSPIRE-MOD BEGIN (crafting quantity)\n"
            '        ModStepHintDecrease = CraftingQuantity::CreateStepHint(this, ModStepHintDecrease, Button_SingleDecrease, true, "-10");\n'
            '        ModStepHintIncrease = CraftingQuantity::CreateStepHint(this, ModStepHintIncrease, Button_SingleIncrease, false, "+10");\n'
            "        ModMinButton = CraftingQuantity::CreateMinButton(this, ModMinButton, Button_SetMax);\n"
            "        if (ModMinButton != nullptr)\n"
            "        {\n"
            '            ModMinButton.OnButtonBaseClicked.AddUFunction(this, n"ModOnSetMinCraft");\n'
            "        }\n"
            "        CraftingQuantity::LogQuantityUi(this, Button_SingleIncrease, Button_SetMax, ModStepHintDecrease, ModStepHintIncrease, ModMinButton);\n"
            "        // WITCHSPIRE-MOD END\n"
            "\n",
        ),
        # 3. Keep the hint in sync with the modifier keys - there is no key event
        #    to bind to - and keep the Min button as visible as the Max button.
        (
            "    void Tick(FGeometry MyGeometry, float InDeltaTime)\n"
            "    {\n"
            "        float Progress = CraftingComponent.GetCurrentCraftingRequestProgress();\n",
            "    void Tick(FGeometry MyGeometry, float InDeltaTime)\n"
            "    {\n"
            "        // WITCHSPIRE-MOD BEGIN (crafting quantity)\n"
            "        ModStepHintMode = CraftingQuantity::UpdateStepHint(ModStepHintDecrease, ModStepHintIncrease, ModStepHintMode);\n"
            "        CraftingQuantity::SyncMinButtonVisibility(ModMinButton, Button_SetMax);\n"
            "        bModQuantityWidgetsSized = CraftingQuantity::SizeQuantityWidgets(EditableText_CraftAmount, ModStepHintDecrease, ModStepHintIncrease, Button_SetMax, ModMinButton, bModQuantityWidgetsSized);\n"
            "        // WITCHSPIRE-MOD END\n"
            "\n"
            "        float Progress = CraftingComponent.GetCurrentCraftingRequestProgress();\n",
        ),
        # 4. The actual step change. Covers both the +/- buttons and the
        #    increase/decrease input actions, which share this function.
        (
            "            SelectedCraftAmount += Delta;\n",
            "            // WITCHSPIRE-MOD: Shift steps by 10, Ctrl doubles/halves\n"
            "            SelectedCraftAmount = CraftingQuantity::ApplyDelta(SelectedCraftAmount, Delta);\n",
        ),
        # 5. What the added Min button does.
        (
            "    UFUNCTION()\n"
            "    private void OnSetMaxCraft(UCommonButtonBase Button)\n"
            "    {\n"
            "        ChangeCraftAmount(0, true);\n"
            "    }\n",
            "    UFUNCTION()\n"
            "    private void OnSetMaxCraft(UCommonButtonBase Button)\n"
            "    {\n"
            "        ChangeCraftAmount(0, true);\n"
            "    }\n"
            "\n"
            "    // WITCHSPIRE-MOD BEGIN (crafting quantity)\n"
            "    UFUNCTION()\n"
            "    private void ModOnSetMinCraft(UCommonButtonBase Button)\n"
            "    {\n"
            "        // Writes the field the way SetSelectedCraftAmout does, then lets\n"
            "        // ChangeCraftAmount(0) re-clamp it and refresh the recipe costs.\n"
            '        EditableText_CraftAmount.Text = FText::FromString("1");\n'
            "        ChangeCraftAmount(0);\n"
            "    }\n"
            "    // WITCHSPIRE-MOD END\n",
        ),
    ],
}


def read(path):
    """Returns (text, newline) with newlines normalised to \\n for matching."""
    raw = path.read_bytes().decode("utf-8")
    newline = "\r\n" if "\r\n" in raw else "\n"
    return raw.replace("\r\n", "\n"), newline


def write(path, text, newline):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text.replace("\n", newline).encode("utf-8"))


def backup_path(script_root, rel_path):
    return script_root.parent / BACKUP_DIR_NAME / rel_path


def patch_file(script_root, rel_path, hunks):
    target = script_root / rel_path
    if not target.is_file():
        return False, f"missing game file: {rel_path}"

    original, newline = read(target)
    backup = backup_path(script_root, rel_path)
    if MARKER in original:
        # Already carries hooks, possibly from an older version of this script.
        # Roll back to the pristine copy and re-apply, so install.sh is both
        # idempotent and self-updating.
        if not backup.exists():
            return False, (
                f"{rel_path} already carries hooks but its backup under "
                f"{BACKUP_DIR_NAME}/ is gone, so they can't be refreshed. Verify "
                "the game files through Steam to restore it."
            )
        original, newline = read(backup)

    text = original

    for anchor, _ in hunks:
        count = text.count(anchor)
        if count != 1:
            return False, (
                f"{rel_path}: expected exactly one match for an anchor, found {count}. "
                "The game was probably updated; the hook needs re-checking against "
                "the new source before it can be applied."
            )

    for anchor, replacement in hunks:
        text = text.replace(anchor, replacement, 1)

    if not backup.exists():
        write(backup, original, newline)
    write(target, text, newline)
    # Hook count included so a hunk going missing - two dict entries for one
    # path silently collapse into the later one - shows up in the output.
    return True, f"patched: {rel_path} ({len(hunks)} hook{'s' if len(hunks) != 1 else ''})"


def revert_file(script_root, rel_path):
    target = script_root / rel_path
    backup = backup_path(script_root, rel_path)
    if not backup.exists():
        if target.is_file() and MARKER in read(target)[0]:
            return False, (
                f"{rel_path} is patched but its backup under {BACKUP_DIR_NAME}/ is "
                "gone. Verify the game files through Steam to restore it."
            )
        return True, f"not patched: {rel_path}"

    text, newline = read(backup)
    write(target, text, newline)
    backup.unlink()
    # Leave no empty scaffolding behind in the game install.
    for parent in backup.parents:
        if parent == script_root.parent or not parent.is_dir() or any(parent.iterdir()):
            break
        parent.rmdir()
    return True, f"reverted: {rel_path}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("script_root", type=pathlib.Path,
                       help="the game's Hercules/Script directory")
    parser.add_argument("--revert", action="store_true",
                       help="restore the pristine game files from their backups")
    args = parser.parse_args()

    ok = True
    for rel_path, hunks in PATCHES.items():
        if args.revert:
            succeeded, message = revert_file(args.script_root, rel_path)
        else:
            succeeded, message = patch_file(args.script_root, rel_path, hunks)
        print(f"  {message}", file=sys.stdout if succeeded else sys.stderr)
        ok = ok and succeeded

    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())

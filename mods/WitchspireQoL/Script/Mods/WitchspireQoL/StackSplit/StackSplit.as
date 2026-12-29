/**
 * Ctrl+click an item to pick up half the stack, the same half the right-click
 * menu's Split gives you - without the two extra clicks.
 *
 * This leans entirely on the game's own code. UInventoryWidget already has
 * GrabItemStackHalf(), which is what the Split option calls: it rounds down,
 * never splits a stack of one (it picks the whole thing up instead), and goes
 * through UInventoryComponent::GrabItemStackAmount so the halves end up on the
 * cursor exactly as a manual split would. All this adds is a second way to
 * reach it.
 *
 * Ctrl on its own was the one modifier still free on a left click. The chain in
 * UInventoryWidget::ProcessItemClicked already spends Shift on "move this stack
 * to the other container" and Ctrl+Shift on "move every stack", so Ctrl alone
 * slots in beside them without taking anything away. Right-click's own menu is
 * untouched, and so is plain click.
 *
 * It works in any inventory panel, because ProcessItemClicked is on the base
 * UInventoryWidget that the player's bag, the chest panel and the workstation
 * panels all derive from - which is what you want: half a stack into a chest is
 * the commonest reason to split at all.
 */
namespace StackSplit
{
    /**
     * Whether this click should take half the stack instead of all of it.
     *
     * Called from the one branch of ProcessItemClicked that handles "clicked a
     * slot with nothing on the cursor", so a click that is placing, swapping or
     * combining a held stack is never affected.
     *
     * bShiftClick is passed through rather than read here because the game
     * reads it once at the top of the click and hands it down; Shift already
     * means something on this click, and Ctrl+Shift means something else again,
     * so both have to be absent for this to be the plain Ctrl+click it claims
     * to be.
     */
    bool ShouldGrabHalf(AHercHUD HUD, bool bShiftClick)
    {
        if (HUD == nullptr || bShiftClick)
            return false;

        if (!QoLSettings::StackSplitEnabled.GetBool())
            return false;

        return HUD.IsControlDown();
    }
}

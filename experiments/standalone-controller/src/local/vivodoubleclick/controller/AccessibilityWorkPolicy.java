package local.vivodoubleclick.controller;

final class AccessibilityWorkPolicy {
    static boolean needsWindowEvents(boolean pairing, boolean approving) { return pairing || approving; }
    static int eventMask(boolean pairing, boolean approving) {
        // AccessibilityEvent constants, kept framework independent for regression tests.
        return 0x20 | (needsWindowEvents(pairing, approving) ? 0x800 : 0) | (approving ? 0x400000 : 0);
    }
    private AccessibilityWorkPolicy() { }
}

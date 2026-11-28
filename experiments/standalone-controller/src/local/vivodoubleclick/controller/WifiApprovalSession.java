package local.vivodoubleclick.controller;

import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;

/** Explicit, bounded authorization to click Allow once; idle services never inspect windows. */
final class WifiApprovalSession {
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static long deadline;
    private static long generation;
    private static boolean armed;
    private static boolean pairing;
    private static boolean allowed;
    private static boolean unchecked;
    private static boolean dialogSeen;
    private static final Runnable EXPIRE = () -> {
        synchronized (WifiApprovalSession.class) {
            if (!active()) end(generation);
        }
    };
    static synchronized long beginOperation(long duration) throws InterruptedException {
        if (pairing && active()) throw new InterruptedException("Pairing owns wireless approval");
        return begin(duration, false);
    }
    static synchronized long beginPairing(long duration) { return begin(duration, true); }
    private static long begin(long duration, boolean forPairing) {
        deadline = SystemClock.elapsedRealtime() + duration;
        pairing = forPairing;
        armed = true; allowed = false; unchecked = false; dialogSeen = false;
        MAIN.removeCallbacks(EXPIRE);
        MAIN.postDelayed(EXPIRE, duration);
        AutoPairService.refreshConnected();
        return ++generation;
    }
    static synchronized boolean active() { return armed && SystemClock.elapsedRealtime() < deadline; }
    static synchronized long activeToken() { return active() ? generation : 0; }
    static synchronized boolean allowed() { return allowed; }
    static synchronized boolean unchecked() { return unchecked; }
    static synchronized void markDialogSeen(long token) { if (token == generation) dialogSeen = true; }
    static synchronized boolean dialogSeen(long token) { return token == generation && dialogSeen; }
    static synchronized boolean perform(long token, WifiApprovalPolicy.Action action, java.util.function.BooleanSupplier click) {
        if (token == 0 || token != activeToken() || allowed || action == WifiApprovalPolicy.Action.NONE
                || (action == WifiApprovalPolicy.Action.UNCHECK_ALWAYS && unchecked) || !click.getAsBoolean()) return false;
        if (action == WifiApprovalPolicy.Action.ALLOW_ONCE) allowed = true;
        else unchecked = true;
        return true;
    }
    static synchronized boolean end(long token) {
        if (token == 0 || token != generation) return false;
        armed = false;
        MAIN.removeCallbacks(EXPIRE);
        AutoPairService.refreshConnected();
        return true;
    }
    private WifiApprovalSession() { }
}

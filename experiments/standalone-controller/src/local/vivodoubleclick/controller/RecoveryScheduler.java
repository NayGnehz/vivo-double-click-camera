package local.vivodoubleclick.controller;

import android.app.job.JobInfo;
import android.app.job.JobScheduler;
import android.content.ComponentName;
import android.content.Context;
import android.content.SharedPreferences;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.os.SystemClock;
import android.os.PersistableBundle;
import android.os.UserManager;
import android.provider.Settings;

final class RecoveryScheduler {
    private static final int JOB_ID = 0x564443;
    static SharedPreferences prefs(Context context) { return context.getSharedPreferences("controller", Context.MODE_PRIVATE); }
    static int boot(Context context) {
        try { return Settings.Global.getInt(context.getContentResolver(), Settings.Global.BOOT_COUNT, -1); }
        catch (SecurityException denied) { return -1; }
    }
    static boolean enabled(Context context) { return prefs(context).getBoolean("auto_restore", true); }
    static boolean assistantEnabled(Context context) {
        try {
            if (Settings.Secure.getInt(context.getContentResolver(), Settings.Secure.ACCESSIBILITY_ENABLED, 0) != 1) return false;
            String enabled = Settings.Secure.getString(context.getContentResolver(), Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES);
            if (enabled == null) return false;
            ComponentName own = new ComponentName(context, AutoPairService.class);
            for (String entry : enabled.split(":"))
                if (own.equals(ComponentName.unflattenFromString(entry))) return true;
            return false;
        } catch (SecurityException denied) { return PairingSession.isServiceConnected(); }
    }
    static void prerequisitesChanged(Context context) {
        prefs(context).edit().putLong("restore_prerequisite_update", SystemClock.elapsedRealtime()).apply();
    }
    static String status(Context context) {
        SharedPreferences p = prefs(context);
        int boot = boot(context);
        return RecoveryPolicy.restoreStatus(p.getBoolean("paired", false), enabled(context), assistantEnabled(context),
                PairingSession.isServiceConnected(), !AutomaticRecovery.locked(context), AutomaticRecovery.wifi(context),
                DebuggingSettings.canWrite(context) || DebuggingSettings.wireless(context) == 1, boot,
                p.getInt("restore_completed_boot", -2), p.getInt("restore_suppressed_boot", -2),
                attempts(p, boot), p.getString("restore_message", "等待重试。"));
    }
    private static int attempts(SharedPreferences p, int boot) {
        return p.getInt("restore_attempt_boot", -2) == boot ? p.getInt("restore_attempts", 0) : 0;
    }
    static String latestAttempt(Context context) {
        SharedPreferences p = prefs(context);
        int boot = boot(context);
        if (boot < 0 || attempts(p, boot) == 0) return "";
        return p.getString("restore_message", "");
    }
    static boolean needed(Context context) {
        SharedPreferences p = prefs(context);
        UserManager users = context.getSystemService(UserManager.class);
        return assistantEnabled(context) && RecoveryPolicy.needed(enabled(context), p.getBoolean("paired", false), users != null && users.isUserUnlocked(),
                boot(context), p.getInt("restore_completed_boot", -2), p.getInt("restore_suppressed_boot", -2));
    }
    static synchronized void schedule(Context context) {
        JobScheduler scheduler = context.getSystemService(JobScheduler.class);
        if (scheduler == null || !needed(context) || AutomaticRecovery.GATE.busy()) return;
        SharedPreferences p = prefs(context);
        if (!RecoveryPolicy.mayAttempt(attempts(p, boot(context)))) return;
        JobInfo pending = scheduler.getPendingJob(JOB_ID);
        // A Wi-Fi request already covers later networks. Replacing the same job ID
        // would stop an executing authorization/startup attempt.
        if (RecoveryPolicy.keepPendingJob(pending != null,
                pending == null ? -2 : pending.getExtras().getInt("boot", -2), boot(context))) return;
        PersistableBundle extras = new PersistableBundle();
        extras.putInt("boot", boot(context));
        long generation = p.getLong("restore_job_generation", 0) + 1;
        p.edit().putLong("restore_job_generation", generation).apply();
        extras.putLong("generation", generation);
        NetworkRequest network = new NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build();
        JobInfo job = new JobInfo.Builder(JOB_ID, new ComponentName(context, RecoveryJobService.class))
                .setRequiredNetwork(network).setPersisted(true).setExtras(extras)
                .setBackoffCriteria(30_000L, JobInfo.BACKOFF_POLICY_EXPONENTIAL).build();
        scheduler.schedule(job);
    }
    static synchronized void onNetworkAvailable(Context context, Network network) {
        SharedPreferences p = prefs(context);
        int boot = boot(context);
        long handle = network.getNetworkHandle();
        boolean isThisBoot = p.getInt("restore_network_boot", -2) == boot;
        if (!isThisBoot || p.getLong("restore_network_handle", -1) != handle) {
            SharedPreferences.Editor update = p.edit().putInt("restore_network_boot", boot).putLong("restore_network_handle", handle);
            if (isThisBoot) update.putInt("restore_attempt_boot", boot).putInt("restore_attempts", 0);
            update.apply();
            prerequisitesChanged(context);
        }
        schedule(context);
    }
    static synchronized boolean beginAttempt(Context context) {
        if (!needed(context)) return false;
        SharedPreferences p = prefs(context);
        int boot = boot(context);
        int count = attempts(p, boot);
        if (!RecoveryPolicy.mayAttempt(count)) return false;
        p.edit().putInt("restore_attempt_boot", boot).putInt("restore_attempts", count + 1)
                .putString("restore_message", "正在自动恢复监听器…")
                .putLong("restore_update", SystemClock.elapsedRealtime()).apply();
        return true;
    }
    static boolean mayRetry(Context context) {
        SharedPreferences p = prefs(context);
        return needed(context) && RecoveryPolicy.mayAttempt(attempts(p, boot(context)));
    }
    static void success(Context context) {
        prefs(context).edit().remove("restore_wait_unlock").remove("controller_stopped_boot").putInt("restore_completed_boot", boot(context))
                .putLong("restore_verified_elapsed", SystemClock.elapsedRealtime())
                .putString("restore_message", "正在运行；无线调试已关闭，USB 调试保留。")
                .putBoolean("restore_ok", true).putLong("restore_update", SystemClock.elapsedRealtime()).apply();
    }
    static void progress(Context context, String phase) {
        prefs(context).edit().putString("restore_phase", phase)
                .putString("restore_message", RecoveryPolicy.phaseMessage(phase))
                .putLong("restore_update", SystemClock.elapsedRealtime()).apply();
    }
    static void failed(Context context, Exception failure) {
        SharedPreferences p = prefs(context);
        String phase = p.getString("restore_phase", "connect");
        boolean retry = RecoveryPolicy.mayAttempt(attempts(p, boot(context)));
        p.edit().putBoolean("restore_ok", false)
                .putString("restore_message", ControllerRuntime.failureMessage(failure, phase)
                        + (retry ? " 等待重试。" : " 本次联网的自动尝试已用完，可手动启动。"))
                .putLong("restore_update", SystemClock.elapsedRealtime()).apply();
    }
    static void waitForUnlock(Context context) { prefs(context).edit().putBoolean("restore_wait_unlock", true).apply(); }
    static void onUserPresent(Context context) {
        if (prefs(context).getBoolean("restore_wait_unlock", false))
            prefs(context).edit().putBoolean("restore_wait_unlock", false).putInt("restore_attempts", 0).apply();
        // Also cover first unlock when earlier boot/network callbacks arrived locked.
        // Never cancel a job already finishing an authorized startup.
        schedule(context);
    }
    static boolean recentlyVerified(Context context) {
        SharedPreferences p = prefs(context);
        return RecoveryPolicy.recentSuccess(boot(context), p.getInt("restore_completed_boot", -2), SystemClock.elapsedRealtime(), p.getLong("restore_verified_elapsed", 0));
    }
    static ControlStatePolicy.Saved savedState(Context context) {
        SharedPreferences p = prefs(context);
        return ControlStatePolicy.saved(boot(context), p.getInt("restore_completed_boot", -2),
                p.getInt("controller_stopped_boot", -2), SystemClock.elapsedRealtime(), p.getLong("restore_verified_elapsed", 0));
    }
    static void stopped(Context context) {
        prefs(context).edit().putInt("controller_stopped_boot", boot(context))
                .putInt("restore_suppressed_boot", boot(context)).putBoolean("restore_ok", false)
                .remove("restore_completed_boot").putLong("restore_verified_elapsed", 0).apply();
    }
    static void beginManualAction(Context context, String action) {
        AutomaticRecovery.GATE.beginForeground();
        if ("stop".equals(action)) prefs(context).edit().putInt("restore_suppressed_boot", boot(context)).apply();
        if ("start".equals(action)) prefs(context).edit().remove("restore_suppressed_boot").apply();
        cancelJob(context);
    }
    static void resetPairingRetries(SharedPreferences.Editor update) {
        update.putInt("restore_attempts", 0).remove("restore_phase").remove("restore_message");
    }
    private static void cancelJob(Context context) {
        JobScheduler scheduler = context.getSystemService(JobScheduler.class);
        if (scheduler != null) scheduler.cancel(JOB_ID);
    }
    static void setEnabled(Context context, boolean enabled) {
        prefs(context).edit().putBoolean("auto_restore", enabled).apply();
        if (enabled) {
            prefs(context).edit().remove("restore_suppressed_boot").putInt("restore_attempts", 0).apply();
            schedule(context);
        } else {
            AutomaticRecovery.GATE.cancel();
            cancelJob(context);
        }
        AutoPairService.refreshConnected();
    }
    private RecoveryScheduler() { }
}

package local.vivodoubleclick.controller;

import android.content.Context;
import android.provider.Settings;
import java.io.IOException;
import java.util.concurrent.locks.ReentrantLock;
import org.json.JSONObject;

final class ControllerRuntime {
    private static final ReentrantLock OPERATION = new ReentrantLock();
    static JSONObject execute(Context context, String action, int port, ControllerFlow.Cancellation cancellation,
                              ControllerFlow.Progress progress) throws Exception {
        OPERATION.lockInterruptibly();
        try { return ControllerFlow.run(action, new Gateway(context.getApplicationContext(), port, cancellation, progress), cancellation, progress); }
        finally { OPERATION.unlock(); }
    }
    static String failureMessage(Exception failure, String phase) {
        if (failure instanceof ConnectionProblem) return failure.getMessage();
        if (AdbConnectionRetry.pairingRequired(failure)) return "本机调试授权未通过。请在设置中重新配对。";
        return RecoveryPolicy.phaseFailure(phase);
    }
    private static final class ConnectionProblem extends IOException {
        ConnectionProblem(String message) { super(message); }
        ConnectionProblem(String message, Throwable cause) { super(message, cause); }
    }
    static void closeInterface(Context context) throws Exception {
        OPERATION.lockInterruptibly();
        try { DebuggingSettings.closeWireless(context); }
        finally { OPERATION.unlock(); }
    }
    static IdentityStore.Identity pair(Context context, int port, String code,
                                       ControllerFlow.Cancellation cancellation) throws Exception {
        OPERATION.lockInterruptibly();
        try {
            cancellation.check();
            IdentityStore.Identity identity = IdentityStore.generate();
            try (LocalAdbManager manager = new LocalAdbManager(context, identity)) {
                cancellation.check();
                if (!manager.pairLocal(port, code)) throw new IOException("Pairing was not accepted");
            }
            cancellation.check();
            return identity;
        } finally { OPERATION.unlock(); }
    }
    private static final class Gateway implements ControllerFlow.Gateway<JSONObject> {
        final Context context;
        final int port;
        final ControllerFlow.Cancellation cancellation;
        final ControllerFlow.Progress progress;
        LocalAdbManager manager;
        AdbShell shell;
        long approval;
        boolean openedWireless;
        boolean cleaned;
        Gateway(Context context, int port, ControllerFlow.Cancellation cancellation, ControllerFlow.Progress progress) {
            this.context = context; this.port = port; this.cancellation = cancellation; this.progress = progress;
        }
        public void connect() throws Exception {
            // Arm the already-bound helper before loading/verifying the saved RSA
            // identity. A boot/network dialog may already be visible at this point.
            approval = WifiApprovalSession.beginOperation(90_000L);
            if (!AutomaticRecovery.wifi(context)) throw new ConnectionProblem("手机尚未连接 Wi-Fi。");
            progress.update("identity");
            manager = new LocalAdbManager(context, IdentityStore.load(context));
            progress.update("wireless");
            if (DebuggingSettings.canWrite(context)) {
                openedWireless = DebuggingSettings.wireless(context) != 1;
                if (openedWireless && !Settings.Global.putInt(context.getContentResolver(), "adb_wifi_enabled", 1))
                    throw new IOException("Wireless debugging write rejected");
            } else if (DebuggingSettings.wireless(context) != 1) {
                throw new ConnectionProblem("请先在系统设置中手动开启无线调试，并允许本次网络调试。");
            }
            // A network-confirmation dialog can precede mDNS publication. Retry discovery
            // only within this short operation, never as an idle background polling loop.
            if (!openedWireless) progress.update("connect");
            boolean connected;
            try {
                connected = AdbConnectionRetry.connect(() -> manager.connectLocal(port),
                        cancellation, () -> Thread.sleep(1_000L));
            } catch (AdbConnectionRetry.DiscoveryTimeout timeout) {
                String hint = RecoveryPolicy.discoveryFailure(DebuggingSettings.wireless(context) == 1,
                        WifiApprovalSession.dialogSeen(approval), WifiApprovalSession.allowed(), PairingSession.isServiceConnected());
                throw new ConnectionProblem(hint, timeout);
            }
            if (!connected) throw new IOException("No local wireless debugging connection");
            shell = new AdbShell(manager);
            DeviceController.Result identity = shell.run("id -u", 6);
            if (identity.exitCode != 0 || !"2000".equals(identity.output.trim())) throw new IOException("ADB is not shell UID 2000");
            if (!DebuggingSettings.canWrite(context)) {
                progress.update("grant");
                DeviceController.Result grant = shell.run("pm grant local.vivodoubleclick.controller android.permission.WRITE_SECURE_SETTINGS", 8);
                if (grant.exitCode != 0 || !DebuggingSettings.canWrite(context)) throw new IOException("Wireless debugging control permission unavailable");
            }
        }
        public void ensureUsb() throws Exception { DebuggingSettings.ensureUsb(context, shell); }
        public JSONObject perform(String action) throws Exception {
            cancellation.check();
            DeviceController controller = new DeviceController(context, shell);
            return "start".equals(action) ? controller.start() : "stop".equals(action) ? controller.stop() : controller.status();
        }
        public boolean successful(JSONObject result) { return result.optBoolean("ok"); }
        public boolean running(JSONObject result) { return "RUNNING".equals(result.optString("state")); }
        public void closeWireless() throws Exception {
            DebuggingSettings.closeWireless(context);
            if (DebuggingSettings.usb(context) != 1 || DebuggingSettings.wireless(context) != 0)
                throw new IOException("Debugging settings not confirmed after startup");
            cleaned = true;
        }
        public void close() {
            boolean ownsApproval = WifiApprovalSession.end(approval);
            if (ownsApproval && openedWireless && !cleaned && DebuggingSettings.canWrite(context)) {
                try { DebuggingSettings.closeWireless(context); } catch (Exception ignored) { }
            }
            if (manager != null) try { manager.close(); } catch (IOException ignored) { }
        }
    }
    private ControllerRuntime() { }
}

package local.vivodoubleclick.controller;

/** Decisions shared by boot, network and UI triggers. No timers or network scans. */
final class RecoveryPolicy {
    static final int MAX_ATTEMPTS = 3;
    private RecoveryPolicy() { }
    static boolean needed(boolean enabled, boolean paired, boolean unlocked, int boot,
                          int completedBoot, int suppressedBoot) {
        return enabled && paired && unlocked && boot >= 0 && completedBoot != boot && suppressedBoot != boot;
    }
    static boolean keepPendingJob(boolean exists, int pendingBoot, int boot) {
        return exists && boot >= 0 && pendingBoot == boot;
    }
    static boolean sameJob(int boot, long generation, int stoppedBoot, long stoppedGeneration) {
        return boot == stoppedBoot && generation == stoppedGeneration;
    }
    static String phaseFailure(String phase) {
        if ("wireless".equals(phase)) return "系统未确认开启无线调试。请打开无线调试设置并检查网络授权。";
        if ("identity".equals(phase)) return "无法读取已保存的调试身份。请重新配对。";
        if ("grant".equals(phase)) return "系统未授予控制无线调试的权限。请在系统设置中手动开启无线调试。";
        if ("usb".equals(phase)) return "保留 USB 调试未确认。";
        if ("start".equals(phase)) return "监听器未确认启动。";
        if ("stop".equals(phase)) return "监听器未确认停止。";
        if ("status".equals(phase)) return "未取得监听器的实时状态。";
        if ("cleanup".equals(phase)) return "关闭无线调试未确认。";
        return "本机调试连接未成功。";
    }
    static String phaseMessage(String phase) {
        if ("identity".equals(phase)) return "正在读取已配对的调试身份。";
        if ("wireless".equals(phase)) return "正在开启无线调试。如有系统弹窗，请允许本次网络调试。";
        if ("grant".equals(phase)) return "正在检查无线调试控制权限。";
        if ("usb".equals(phase)) return "正在保留 USB 调试。";
        if ("start".equals(phase)) return "正在启动并确认双击相机。";
        if ("stop".equals(phase)) return "正在停止监听器并确认结果。";
        if ("status".equals(phase)) return "正在检查监听器的实时状态。";
        if ("cleanup".equals(phase)) return "正在关闭无线调试并确认设置。";
        return "正在查找无线调试端口并连接本机。";
    }

    static String discoveryFailure(boolean wirelessEnabled, boolean dialogSeen, boolean allowClicked, boolean helperBound) {
        if (!wirelessEnabled && allowClicked)
            return "助手已点“允许”，但系统未确认开启无线调试。请检查无线调试设置。";
        if (!wirelessEnabled && dialogSeen)
            return "已看到网络授权弹窗，但未完成确认。请手动允许本次网络调试。";
        if (!wirelessEnabled && !helperBound)
            return "无线调试未开启，恢复助手未连接。请手动开启无线调试或检查无障碍设置。";
        if (!wirelessEnabled)
            return "系统未开启无线调试，助手也未看到授权弹窗。请解锁并检查无线调试设置。";
        return "无线调试已开启，但未找到本机连接端口。可在故障排查中填写系统显示的连接端口。";
    }

    static String restoreStatus(boolean paired, boolean enabled, boolean configured, boolean bound,
                                boolean unlocked, boolean wifi, boolean canEnableWireless, int boot,
                                int completedBoot, int suppressedBoot, int attempts, String latest) {
        if (!paired) return "等待配对。在设置中完成首次配对。";
        if (!enabled) return "已在应用设置中关闭。";
        if (!configured) return "系统无障碍设置中的恢复助手已关闭。请点下方按钮开启。";
        if (!bound) return "恢复助手已开启，但系统尚未连接。若持续如此，请在系统无障碍设置中重新开启助手。";
        if (boot < 0) return "无法读取本次开机标识，可手动启动。";
        if (suppressedBoot == boot) return "本次开机已暂停自动恢复，可手动启动。";
        if (completedBoot == boot) return "本次开机已确认启动。";
        if (!unlocked) return "等待解锁手机。";
        if (!wifi) return "等待连接 Wi-Fi。";
        if (!canEnableWireless) return "缺少无线调试控制权限。请手动开启无线调试，再点“启动”。";
        if (attempts == 0) return "Wi-Fi 已连接，等待自动启动。";
        return "第 " + attempts + "/" + MAX_ATTEMPTS + " 次：" + latest;
    }
    static boolean mayAttempt(int attempts) { return attempts < MAX_ATTEMPTS; }
    static boolean recentSuccess(int boot, int completedBoot, long now, long verifiedAt) {
        return boot >= 0 && boot == completedBoot && verifiedAt > 0 && now >= verifiedAt && now - verifiedAt <= 5_000L;
    }
}

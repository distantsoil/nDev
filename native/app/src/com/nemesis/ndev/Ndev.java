package com.nemesis.ndev;

import android.content.Context;
import android.net.wifi.WifiInfo;
import android.net.wifi.WifiManager;
import android.os.SystemClock;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * nDev's settings and root commands.
 *
 * Settings live in /data/nemesis/ndev/settings as key=0|1 lines, readable by this app and
 * polled by the ndevd service. The app writes them with `nemesis root -c`; without NEMESIS
 * (an emulator) it uses a copy in its own folder so the screen still works as a preview.
 */
final class Ndev {
    static final String NEMESIS = "/system/xbin/nemesis";
    static final String DIR = "/data/nemesis/ndev";
    static final String SETTINGS = DIR + "/settings";
    static final String STREAM_STATE = DIR + "/stream.state";
    static final String STREAM_DIR = DIR + "/stream.dir";
    static final String APP_DIR = "/data/nemesis/apps/ndev";
    static final String BUNDLE = APP_DIR + "/scripts/bundle.sh";
    static final String STATUS = APP_DIR + "/bin/ndev-status.sh";
    static final String TOOLS = APP_DIR + "/bin/ndev-tools.sh";

    static final String WIFI = "wifi";
    static final String ADB_USB = "adb_usb";
    static final String ADB_TCP = "adb_tcp";
    static final String OPEN_ON_BOOT = "open_on_boot";
    static final String LOGCAT = "logcat_big";
    static final String RECORD = "record_logs";
    static final String STAY_AWAKE = "stay_awake";
    static final String MUTE_SHOT = "mute_shot";
    static final String[] KEYS = {WIFI, ADB_USB, ADB_TCP, OPEN_ON_BOOT, LOGCAT, RECORD, STAY_AWAKE,
            MUTE_SHOT};

    /** NEMESIS's root daemon refuses an argument over 768 bytes (SU_MAX_ARG). */
    static final int ROOT_MAX = 700;

    static final class Result {
        int rc = 1;
        String out = "";
        boolean timedOut;
    }

    private Ndev() {}

    /** Without NEMESIS (a phone or emulator) the screen works on local state. */
    static boolean preview() {
        return !new File(NEMESIS).isFile();
    }

    static Map<String, String> defaults() {
        Map<String, String> m = new LinkedHashMap<String, String>();
        for (String k : KEYS) m.put(k, "0");
        m.put(MUTE_SHOT, "1");
        return m;
    }

    static File settingsFile(Context c) {
        return preview() ? new File(c.getFilesDir(), "settings") : new File(SETTINGS);
    }

    static Map<String, String> read(Context c) {
        Map<String, String> m = defaults();
        String text = readText(settingsFile(c));
        for (String l : text.split("\n")) {
            int eq = l.indexOf('=');
            if (eq <= 0) continue;
            String k = l.substring(0, eq).trim();
            String v = l.substring(eq + 1).trim();
            if (m.containsKey(k)) m.put(k, "1".equals(v) ? "1" : "0");
        }
        return m;
    }

    static boolean on(Map<String, String> m, String key) {
        return m != null && "1".equals(m.get(key));
    }

    /** Current Wi-Fi IPv4 address, or "" when Wi-Fi is off, disconnected or has no address. */
    static String wifiIp(Context c) {
        WifiManager wm = (WifiManager) c.getSystemService(Context.WIFI_SERVICE);
        if (wm == null || !wm.isWifiEnabled()) return "";
        WifiInfo info = wm.getConnectionInfo();
        if (info == null) return "";
        int ip = info.getIpAddress();
        if (ip == 0) return "";
        return (ip & 0xff) + "." + ((ip >> 8) & 0xff) + "." + ((ip >> 16) & 0xff) + "."
                + ((ip >> 24) & 0xff);
    }

    /** armWifi is true only for the confirmed Wi-Fi switch itself; no other save can arm it. */
    static boolean write(Context c, Map<String, String> m, boolean armWifi) {
        StringBuilder sb = new StringBuilder();
        for (String k : KEYS) sb.append(k).append('=').append(on(m, k) ? "1" : "0").append('\n');
        if (preview()) {
            try {
                File f = settingsFile(c);
                File p = f.getParentFile();
                if (p != null) p.mkdirs();
                FileOutputStream out = new FileOutputStream(f);
                out.write(sb.toString().getBytes("UTF-8"));
                out.close();
                return true;
            } catch (Exception e) {
                return false;
            }
        }
        return exec(saveCommand(m, armWifi), 20000).rc == 0;
    }

    static String saveCommand(Map<String, String> m, boolean armWifi) {
        StringBuilder cmd = new StringBuilder("mkdir -p " + DIR + " && cd " + DIR
                + " && chmod 755 . && rm -f settings.tmp");
        // The boot stamp proves the choice was made before the boot that acts on it.
        if (armWifi) cmd.append(" && cat /proc/sys/kernel/random/boot_id > wifi.armed");
        cmd.append(" && { ");
        for (String k : KEYS) {
            if (k.equals(WIFI) && on(m, k)) {
                // A stale screen must not arm Wi-Fi: on is only written while the stamp exists.
                cmd.append("[ -s wifi.armed ] && echo wifi=1 || echo wifi=0; ");
                continue;
            }
            cmd.append("echo ").append(k).append('=').append(on(m, k) ? "1" : "0").append("; ");
        }
        cmd.append("} > settings.tmp && chmod 644 settings.tmp && mv settings.tmp settings");
        // A check in progress owns wifi.run and its pause marker; switching off only disarms.
        if (!on(m, WIFI)) cmd.append(" && rm -f wifi.armed && { [ -e wifi.run ] || rm -f wifi.pending; }");
        // Flush now: a power cut must not bring back a choice the driver just switched off.
        cmd.append(" && { sync; :; }");
        if (cmd.length() > ROOT_MAX) return null;
        return cmd.toString();
    }

    /** The worker's last state and folder, from the root service's small state files. */
    static String streamState(Context c) {
        if (preview()) return "off";
        String s = readText(new File(STREAM_STATE));
        for (String l : s.split("\n")) {
            if (l.startsWith("state=")) return l.substring(6).trim();
        }
        return "off";
    }

    static String streamDir(Context c) {
        if (preview()) return "";
        return readText(new File(STREAM_DIR)).trim();
    }

    static Result exec(String cmd, long ms) {
        Result r = new Result();
        if (cmd == null) return r;
        if (preview()) {
            r.rc = 1;
            r.out = "";
            return r;
        }
        Process p = null;
        boolean finished = false;
        try {
            p = new ProcessBuilder(NEMESIS, "root", "-c", cmd).redirectErrorStream(true).start();
            final Process proc = p;
            final String[] out = new String[1];
            Thread reader = new Thread(new Runnable() {
                public void run() {
                    try {
                        out[0] = drain(proc.getInputStream());
                    } catch (Exception e) {
                        // rc tells the caller
                    }
                }
            });
            reader.start();
            long deadline = SystemClock.elapsedRealtime() + ms;
            while (SystemClock.elapsedRealtime() < deadline) {
                try {
                    r.rc = p.exitValue();
                    finished = true;
                    break;
                } catch (IllegalThreadStateException e) {
                    Thread.sleep(50);
                }
            }
            if (!finished && r.rc == 1) {
                r.timedOut = true;
                p.destroy();
            }
            reader.join(1000);
            r.out = out[0] == null ? "" : out[0];
        } catch (Exception e) {
            r.rc = 1;
            r.out = "";
        } finally {
            if (p != null && !finished) p.destroy();
        }
        return r;
    }

    private static Result previewFail() {
        Result r = new Result();
        r.rc = 1;
        r.out = "Preview: NEMESIS is not installed.";
        return r;
    }

    static Result bundle(Context c) {
        if (preview()) return previewFail();
        return exec("sh " + BUNDLE, 60000);
    }

    static Result status(Context c) {
        if (preview()) {
            Result r = new Result();
            r.rc = 0;
            r.out = "#NEMESIS\nVersion|0.2.0 (preview)\nBoot|--\nHealth|Safe mode off\n"
                    + "#LivePatch\nWrapper|Not installed\nOutputs|0 mounted, 0 farmed\nSafe mode|Off\n"
                    + "#System\nConnections|Wi-Fi off, ADB over USB off, ADB over Wi-Fi off\n"
                    + "Storage|unknown\nPackages|0 installed\nUSB drive|Not connected\nLog recording|off\n";
            return r;
        }
        return exec("sh " + STATUS, 20000);
    }

    static Result copyStatus(Context c) {
        if (preview()) {
            Result r = new Result();
            r.rc = 1;
            r.out = "No USB drive connected.";
            return r;
        }
        return exec("sh " + STATUS + " --usb", 20000);
    }

    static Result selftest(Context c) {
        if (preview()) return previewFail();
        return exec(NEMESIS + " livepatch selftest", 20000);
    }

    static Result tool(Context c, String kind) {
        if (preview()) return previewFail();
        return exec("sh " + TOOLS + " " + kind, 30000);
    }

    static Result screenshot(Context c) {
        if (preview()) return previewFail();
        return exec("sh " + TOOLS + " screenshot", 20000);
    }

    static Result reboot(Context c) {
        if (preview()) return previewFail();
        return exec(NEMESIS + " reboot nDev", 20000);
    }

    static String readText(File f) {
        try {
            FileInputStream in = new FileInputStream(f);
            try {
                return drain(in);
            } finally {
                in.close();
            }
        } catch (Exception e) {
            return "";
        }
    }

    static String drain(InputStream in) throws java.io.IOException {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        byte[] buf = new byte[4096];
        int n;
        while ((n = in.read(buf)) > 0) b.write(buf, 0, n);
        return b.toString("UTF-8");
    }
}

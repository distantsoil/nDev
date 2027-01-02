// Copyright 2026 distantsoil
// SPDX-License-Identifier: AGPL-3.0-only
import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.FileReader;
import java.io.IOException;
import java.lang.reflect.Method;
import java.util.List;

/** One opt-in attempt, run by ndevd under app_process, outside the app UI process. */
public final class WifiBoot {
    static final String ORIGIN = "nDev by distantsoil";
    static final int OFF = 1, STARTING = 2, ON = 3;
    static final int AP_STOPPING = 10, AP_OFF = 11, AP_STARTING = 12, AP_ON = 13;
    static final int PROJECTION = 2;
    // Seconds. Samples are one second apart; a longer gap means the unit slept or stalled.
    static final int STALL = 5, BEFORE = 20, AFTER = 35;
    private final File settings, run, halt, pending, owned, stations, uptime;
    private final Object wifi;
    private final Class<?> api;
    private final Method enable;
    private final boolean savedOn;
    private final long limit;
    private long last, phase;
    private int previousAp = -1, stable, confirmed;
    private boolean reserved, acted, stopping, requested, observedStart;

    WifiBoot(File dir, File stations, File uptime, long limit, Class<?> api, Object wifi)
            throws ReflectiveOperationException, IOException {
        settings = new File(dir, "settings");
        run = new File(dir, "wifi.run");
        halt = new File(dir, "wifi.stop");
        pending = new File(dir, "wifi.pending");
        owned = new File(dir, "wifi_ap_owned");
        this.stations = stations;
        this.uptime = uptime;
        this.limit = limit;
        this.api = api;
        this.wifi = wifi;
        // Resolve the client operation before giving up a working projection AP.
        enable = api.getMethod("setWifiEnabledForPersist", boolean.class, boolean.class);
        if (enable.getReturnType() != boolean.class) throw new NoSuchMethodException();
        savedOn = (Boolean) api.getMethod("getPersistedWifiEnabled").invoke(wifi);
        last = phase = now();
    }

    /** Seconds since boot, including time asleep. */
    private long now() throws IOException {
        try (BufferedReader reader = new BufferedReader(new FileReader(uptime))) {
            String line = reader.readLine();
            return (long) Double.parseDouble(line.substring(0, line.indexOf(' ')));
        }
    }

    private boolean armed() throws IOException {
        if (!run.isFile() || halt.exists()) return false;
        try (BufferedReader reader = new BufferedReader(new FileReader(settings))) {
            for (String line; (line = reader.readLine()) != null; ) {
                if (line.startsWith("wifi=")) return line.equals("wifi=1");
            }
        }
        return false;
    }

    private int state(String method) throws ReflectiveOperationException {
        return (Integer) api.getMethod(method).invoke(wifi);
    }

    private boolean idleProjection() throws ReflectiveOperationException, IOException {
        int mode = state("getWifiApMode");
        if (mode != PROJECTION) {
            System.out.println("protected AP mode=" + mode);
            return false;
        }
        Object clients = api.getMethod("getClientScanResultsList").invoke(wifi);
        if (!(clients instanceof List)) return false;
        int count = ((List<?>) clients).size();
        System.out.println("projection clients=" + count);
        if (count != 0) return false;
        // The framework list only includes leased clients. Guard associations before DHCP too.
        // hostapd rewrites this list on every join and leave, one address per line, and leaves
        // a blank line when the last station has gone. It can still name a phone that was
        // connected when the unit last lost power; that reads as in use and is left alone.
        if (!stations.isFile()) {
            System.out.println("station list missing");
            return false;
        }
        try (BufferedReader reader = new BufferedReader(new FileReader(stations))) {
            for (String line; (line = reader.readLine()) != null; ) {
                if (!line.trim().isEmpty()) {
                    System.out.println("station list not empty");
                    return false;
                }
            }
        }
        return true;
    }

    private boolean reserve() throws IOException {
        if (!pending.createNewFile()) return false;
        reserved = true;
        try (FileOutputStream file = new FileOutputStream(pending)) {
            file.write(1);
            file.getFD().sync();
        }
        return true;
    }

    // null means observe again in one second. Never repeat a radio command.
    String step() throws IOException, ReflectiveOperationException {
        boolean ended = true;
        try {
            String result = poll();
            ended = result != null;
            return result;
        } finally {
            // Nothing was sent, so a cancelled or failed check must not pause later boots.
            if (ended && reserved && !acted) pending.delete();
        }
    }

    private String poll() throws IOException, ReflectiveOperationException {
        long now = now(), gap = now - last;
        last = now;
        if (!acted) {
            // Until a radio command is sent, switching the option off or stopping the service cancels.
            if (!armed()) return "cancelled";
            if (pending.exists()) return "paused after unconfirmed start";
            if (gap > STALL) return "stalled before any change";
            if (now >= limit) return "boot window passed";
        } else if (gap > STALL) {
            phase += gap; // Time asleep is not time observed.
        }
        int client = state("getWifiEnabledState");
        int ap = state("getWifiApEnabledState");
        System.out.println("client=" + client + " ap=" + ap);
        if (client < 0 || client > ON || ap < AP_STOPPING || ap > AP_ON) return "unknown radio state";
        if (now - phase > (requested || observedStart ? AFTER : BEFORE)) return "timed out";
        if (client == ON) {
            if (ap != AP_OFF) return "conflicting radio state";
            if (!acted) return "already enabled";
            if (++confirmed < 3) return null;
            if (!pending.delete()) return "client radio enabled; could not clear pause";
            return "client radio enabled";
        }
        if (confirmed > 0 || client == 0) return "client stopped";
        if (client == STARTING) {
            if (!acted) return "client already starting";
            observedStart = true;
        }
        if (requested || observedStart) {
            if (ap != AP_OFF || (observedStart && client == OFF)) return "radio changed during startup";
            return null;
        }
        if (stopping && (ap == AP_STARTING || (ap == AP_ON && previousAp != AP_ON))) return "hotspot restarting";
        if (ap != previousAp) {
            stable = 0;
            previousAp = ap;
        }
        if (ap == AP_STARTING || ap == AP_STOPPING) return null;
        // Once the stop is sent the hotspot is going away. Stopping halfway would leave no radio at all.
        if (stopping && ap == AP_ON) return null;
        if (ap == AP_ON && !idleProjection()) return "hotspot in use or idle state unverified";
        if (++stable < (stopping ? 3 : 7)) return null;

        Method stop = null;
        if (ap == AP_ON) {
            Class<?> config = api.getMethod("getWifiApConfiguration").getReturnType();
            stop = api.getMethod("setWifiApEnabled", config, boolean.class);
            if (stop.getReturnType() != void.class) return "unsupported hotspot API";
            // The stop saves the hotspot as off. Go on only if the service holds the value to put
            // back: it may have changed, or been misread, since the service read it.
            boolean saved = (Boolean) api.getMethod("getPersistedWifiApEnabled").invoke(wifi);
            if (saved != owned.isFile()) return "saved hotspot setting changed";
        }
        // Flush the interlock before the final state check, not between that check and the command.
        if (!acted && !reserve()) return "pause marker already present";
        if (state("getWifiEnabledState") != OFF || state("getWifiApEnabledState") != ap
                || (ap == AP_ON && !idleProjection())) return "radio changed before request";
        if (!acted && (!armed() || !pending.isFile())) return "cancelled";
        phase = now;
        acted = true;
        if (stop != null) {
            System.out.println("request projection AP off");
            stop.invoke(wifi, null, false);
            stopping = true;
        } else {
            System.out.println("request client on");
            requested = true;
            if (!Boolean.TRUE.equals(enable.invoke(wifi, true, savedOn))) return "client request rejected";
        }
        return null;
    }

    public static void main(String[] args) {
        try {
            Object binder = Class.forName("android.os.ServiceManager").getMethod("getService", String.class)
                    .invoke(null, "wifi");
            Object wifi = Class.forName("android.net.wifi.IWifiManager$Stub")
                    .getMethod("asInterface", Class.forName("android.os.IBinder")).invoke(null, binder);
            if (wifi == null) {
                System.out.println("no Wi-Fi service");
                return;
            }
            WifiBoot boot = new WifiBoot(new File(args[0]), new File("/data/misc/wifi/all_sta.list"),
                    new File("/proc/uptime"), Long.parseLong(args[1]),
                    Class.forName("android.net.wifi.IWifiManager"), wifi);
            String result;
            while ((result = boot.step()) == null) Thread.sleep(1000);
            System.out.println(result);
        } catch (ReflectiveOperationException | IOException | InterruptedException | RuntimeException e) {
            Throwable cause = e.getCause();
            System.out.println("stopped: " + e.getClass().getSimpleName()
                    + (cause == null ? "" : " " + cause.getClass().getSimpleName()));
        }
    }
}

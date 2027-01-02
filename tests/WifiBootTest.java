// Copyright 2026 distantsoil
// SPDX-License-Identifier: AGPL-3.0-only
import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.util.Collections;
import java.util.List;

/** Drive the production Binder adapter and decision loop with one observation per second. */
public final class WifiBootTest {
    private final File dir, stations, pending, settings, run, halt, owned, uptime;
    private WifiBoot boot;
    private int client, ap, mode, reads, clientReads, cancelRead, failRead;
    private long clock, limit = 1000;
    private List<String> clients;
    private boolean accept, savedOn, savedAp, lateJoin;
    private String calls;

    public int getWifiEnabledState() {
        if (++reads == cancelRead) write(settings, "wifi=0\n");
        if (reads == failRead) throw new IllegalStateException("binder died");
        return client;
    }
    public int getWifiApEnabledState() { return ap; }
    public int getWifiApMode() { return mode; }
    public List<String> getClientScanResultsList() {
        if (++clientReads == 8 && mode == 2 && lateJoin) return Collections.singletonList("joining");
        return clients;
    }
    public Object getWifiApConfiguration() { throw new AssertionError("must not read credentials"); }
    public boolean getPersistedWifiApEnabled() { return savedAp; }
    public void setWifiApEnabled(Object config, boolean on) {
        check(config == null && !on && mode == 2 && ap == 13 && pending.length() == 1);
        check(savedAp == owned.exists()); // Never stop a hotspot whose saved value cannot be put back.
        calls += "stop ";
    }
    public boolean getPersistedWifiEnabled() { return savedOn; }
    public boolean setWifiEnabledForPersist(boolean on, boolean persist) {
        check(on && ap == 11 && client == 1 && pending.length() == 1 && persist == savedOn);
        calls += "start ";
        return accept;
    }
    private static void check(boolean condition) {
        if (!condition) throw new AssertionError();
    }
    private static void write(File file, String text) {
        try {
            Files.write(file.toPath(), text.getBytes("UTF-8"));
        } catch (IOException e) {
            throw new AssertionError(e);
        }
    }
    private WifiBootTest(File dir) {
        this.dir = dir;
        stations = new File(dir, "stations");
        pending = new File(dir, "wifi.pending");
        settings = new File(dir, "settings");
        run = new File(dir, "wifi.run");
        halt = new File(dir, "wifi.stop");
        owned = new File(dir, "wifi_ap_owned");
        uptime = new File(dir, "uptime");
    }
    private void sleep(long seconds) {
        clock += seconds;
        write(uptime, clock + ".42 7.00\n");
    }
    private void reset(int c, int a) throws Exception {
        Files.deleteIfExists(pending.toPath());
        Files.deleteIfExists(halt.toPath());
        write(settings, "wifi=1\n");
        write(stations, "");
        write(run, "");
        write(owned, "");
        client = c; ap = a; mode = 2; accept = true; savedAp = true; calls = "";
        clients = Collections.emptyList();
        reads = clientReads = cancelRead = failRead = 0; lateJoin = false;
        clock = 100; sleep(0);
        boot = new WifiBoot(dir, stations, uptime, limit, getClass(), this);
    }
    private void tick(int count) throws Exception {
        for (int i = 0; i < count; i++) {
            sleep(1);
            check(boot.step() == null);
        }
    }
    private void finish(String expected, boolean paused, String reason) throws Exception {
        for (int i = 0; i < 90; i++) {
            sleep(1);
            String result = boot.step();
            if (result != null) {
                if (!reason.equals(result)) throw new AssertionError(result + " instead of " + reason);
                check(expected.equals(calls) && pending.exists() == paused);
                return;
            }
        }
        throw new AssertionError("did not terminate");
    }
    private void fails(String expected, boolean paused) throws Exception {
        for (int i = 0; i < 90; i++) {
            sleep(1);
            try {
                if (boot.step() != null) break;
            } catch (ReflectiveOperationException | IOException e) {
                check(expected.equals(calls) && pending.exists() == paused);
                return;
            }
        }
        throw new AssertionError("expected a failure");
    }
    private void scenarios() throws Exception {
        final String on = "client radio enabled", unknown = "unknown radio state", late = "timed out";
        final String busy = "hotspot in use or idle state unverified";
        // 260507 trace: AP starting, up, untethering for ~2 s, off, client starting, enabled.
        reset(1, 12); tick(2); ap = 13; tick(7); check(calls.equals("stop "));
        ap = 10; tick(2); ap = 11; tick(2); check(calls.equals("stop "));
        tick(1); client = 2; tick(3); client = 3; finish("stop start ", false, on);
        reset(1, 11); tick(7); client = 3; finish("start ", false, on);
        savedOn = true;
        reset(1, 11); tick(7); client = 3; tick(1); client = 4; finish("start ", true, unknown);
        savedOn = false;
        reset(1, 13); tick(9); ap = 11; client = 2; tick(2); client = 3; finish("stop ", false, on);
        reset(1, 13); tick(8); ap = 11; tick(3); client = 3; finish("stop start ", false, on);
        reset(1, 13); tick(7); ap = 10; tick(1); ap = 13; finish("stop ", true, "hotspot restarting");
        reset(1, 13); finish("stop ", true, late);
        reset(-1, 11); finish("", false, unknown);
        reset(0, 11); finish("", false, "client stopped");
        reset(2, 11); finish("", false, "client already starting");
        reset(3, 11); finish("", false, "already enabled");
        reset(4, 11); finish("", false, unknown);
        reset(1, -1); finish("", false, unknown);
        reset(1, 10); finish("", false, late);
        reset(1, 12); finish("", false, late);
        reset(1, 14); finish("", false, unknown);
        for (int m : new int[] {0, 1, 3}) { reset(1, 13); mode = m; finish("", false, busy); }
        reset(1, 13); clients = null; finish("", false, busy);
        reset(1, 13); clients = Collections.singletonList("phone"); finish("", false, busy);
        reset(1, 13); Files.delete(stations.toPath()); finish("", false, busy);
        reset(1, 13); write(stations, "x"); finish("", false, busy);
        reset(1, 13); write(stations, "\n02:11:22:33:44:55\n"); finish("", false, busy);
        // hostapd leaves a blank line, not an empty file, when the last station has gone.
        reset(1, 13); write(stations, "\n"); tick(7); check(calls.equals("stop "));
        reset(1, 13); tick(4); write(stations, "02:11:22:33:44:55\n"); finish("", false, busy);
        // The saved hotspot value: stop only when the service holds what to put back.
        reset(1, 13); Files.delete(owned.toPath()); finish("", false, "saved hotspot setting changed");
        reset(1, 13); savedAp = false; finish("", false, "saved hotspot setting changed");
        reset(1, 13); savedAp = false; Files.delete(owned.toPath()); tick(7); check(calls.equals("stop "));
        reset(1, 11); Files.delete(owned.toPath()); tick(7); check(calls.equals("start "));
        reset(1, 13); lateJoin = true; finish("", false, "radio changed before request");
        reset(1, 13); tick(6); mode = 1; finish("", false, busy);
        reset(1, 13); tick(7); ap = 10; finish("stop ", true, late);
        reset(1, 13); tick(7); ap = 11; tick(1); ap = 12; finish("stop ", true, "hotspot restarting");
        reset(1, 13); tick(7); ap = 11; client = 4; finish("stop ", true, unknown);
        reset(1, 11); tick(5); write(settings, "wifi=0\n"); finish("", false, "cancelled");
        reset(1, 11); tick(5); Files.delete(run.toPath()); finish("", false, "cancelled");
        reset(1, 11); tick(5); write(halt, ""); finish("", false, "cancelled");
        reset(1, 13); tick(5); write(halt, ""); finish("", false, "cancelled");
        reset(1, 11); accept = false; finish("start ", true, "client request rejected");
        reset(1, 11); tick(7); client = 2; finish("start ", true, late);
        reset(1, 11); tick(7); client = 4; finish("start ", true, unknown);
        client = 1; boot = new WifiBoot(dir, stations, uptime, limit, getClass(), this);
        finish("start ", true, "paused after unconfirmed start");
        reset(1, 11); tick(7); ap = 13; finish("start ", true, "radio changed during startup");
        reset(1, 11); tick(7); finish("start ", true, late);
        reset(1, 11); tick(7); Files.delete(pending.toPath()); client = 3;
        finish("start ", false, on + "; could not clear pause");

        // Firmware without the vendor Wi-Fi calls: stop before anything is observed or changed.
        reset(1, 13);
        try {
            new WifiBoot(dir, stations, uptime, limit, Object.class, new Object());
            throw new AssertionError("ran without the firmware calls");
        } catch (NoSuchMethodException e) {
            check(calls.isEmpty() && !pending.exists());
        }

        // Nothing sent: a cancel or a failure in the last check must not pause later boots.
        reset(1, 11); cancelRead = 8; finish("", false, "cancelled");
        reset(1, 11); failRead = 8; fails("", false);
        reset(1, 13); failRead = 8; fails("", false);
        reset(1, 11); tick(3); Files.delete(uptime.toPath());
        try {
            boot.step();
            throw new AssertionError("ran without a clock");
        } catch (IOException e) {
            check(calls.isEmpty() && !pending.exists());
        }

        // Hotspot stop already sent: finish the handoff. Stopping halfway leaves no radio at all.
        // Switching the option off writes wifi=0 and leaves the live check's markers alone;
        // stopping the service leaves a stop request, and uninstalling removes wifi.run.
        reset(1, 13); tick(7); Files.delete(run.toPath()); ap = 11; tick(3);
        client = 3; finish("stop start ", false, on);
        reset(1, 13); tick(7); write(halt, ""); ap = 11; tick(3);
        client = 3; finish("stop start ", false, on);
        reset(1, 13); tick(7); write(settings, "wifi=0\n"); ap = 11; tick(3);
        client = 3; finish("stop start ", false, on);
        reset(1, 13); tick(7); Files.delete(stations.toPath()); clients = null; mode = 0; tick(2);
        ap = 10; tick(1); ap = 11; tick(3); client = 3; finish("stop start ", false, on);
        // A failure after the stop stays paused: the radio was changed and not confirmed.
        reset(1, 13); tick(7); failRead = reads + 1; fails("stop ", true);
        reset(1, 13); tick(7); write(settings, "wifi=0\n"); ap = 11; tick(3); client = 4;
        finish("stop start ", true, unknown);

        // Sleep or a stall: stale observations never trigger a first change, and time asleep
        // does not count against a handoff that is already under way.
        reset(1, 11); tick(6); sleep(60); finish("", false, "stalled before any change");
        reset(1, 13); tick(6); sleep(6); finish("", false, "stalled before any change");
        reset(1, 13); tick(7); sleep(600); ap = 11; tick(3); client = 3; finish("stop start ", false, on);
        reset(1, 11); tick(7); sleep(600); client = 2; tick(2); client = 3; finish("start ", false, on);

        // Boot window: no first change late after boot, but a started handoff may complete.
        limit = 105; reset(1, 11); finish("", false, "boot window passed");
        limit = 108; reset(1, 13); tick(7); ap = 11; tick(3); client = 3; finish("stop start ", false, on);
        limit = 1000;
    }
    public static void main(String[] args) throws Exception {
        new WifiBootTest(new File(args[0])).scenarios();
    }
}

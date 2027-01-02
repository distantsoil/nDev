// Copyright 2026 distantsoil
// SPDX-License-Identifier: AGPL-3.0-only
package com.nemesis.ndev;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.PorterDuff;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Chronometer;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.io.File;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * nDev's screens: Welcome, Dashboard, Capture, bundle progress and All settings.
 * Opened by NEMESIS's Launch button or shortcut drawer. The settings are kept in
 * /data/nemesis/ndev/settings and applied by the root ndevd service.
 */
public class MainActivity extends Activity {
    /** 1280x480 dp (10.25 inch) is wide; 853x480 dp (8 inch) is not. */
    private static final int WIDE_DP = 1000;
    private static final int POLL_MS = 5000;
    private static final int APPLY_MS = 1200; // ndevd reads the settings about once a second

    private static final int MATCH = ViewGroup.LayoutParams.MATCH_PARENT;
    private static final int WRAP = ViewGroup.LayoutParams.WRAP_CONTENT;

    // Screens; those after DASHBOARD show Back.
    private static final int WELCOME = 0;
    private static final int DASHBOARD = 1;
    private static final int CAPTURE = 2;
    private static final int PROGRESS = 3;
    private static final int SETTINGS = 4;
    private static final int[] TITLES = {R.string.welcome_title, R.string.dashboard_title,
            R.string.capture_title, R.string.bundle_title, R.string.settings_title};

    private static final int[] GROUPS = {R.string.group_appearance, R.string.group_after,
            R.string.group_logs, R.string.group_diagnostics, R.string.group_power};
    private static final int AFTER = 1;
    private static final int LOGS = 2;
    private static final int DIAGNOSTICS = 3;

    // What a tap does; GO_GROUP + n opens settings group n.
    private static final int GO_BACK = 1;
    private static final int GO_CLOSE = 2;
    private static final int GO_HIDE_NOTE = 3;
    private static final int GO_CONTINUE = 4;
    private static final int GO_DASHBOARD = 5;
    private static final int GO_CAPTURE = 6;
    private static final int GO_SETTINGS = 7;
    private static final int GO_BUNDLE = 8;
    private static final int GO_LOGS = 9;
    private static final int GO_STATUS = 10;
    private static final int GO_ABOUT = 11;
    private static final int GO_SERVICES = 12;
    private static final int GO_STORAGE = 13;
    private static final int GO_NETWORK = 14;
    private static final int GO_SELFTEST = 15;
    private static final int GO_REBOOT = 16;
    private static final int GO_STOP = 17;
    private static final int GO_GROUP = 100;

    // Live states that are not a setting key.
    private static final String ADB = "adb";
    private static final String USB = "usb";
    private static final String SERVICE = "service";
    private static final String WARNING = "warning";
    private static final String STOP = "stop";
    private static final String BUNDLE_STATE = "bundle";

    // One root action runs at a time. Static and UI thread only, so a reopened screen sees it.
    private static final int IDLE = 0;
    private static final int BUNDLE = 1;
    private static final int SELFTEST = 2;
    private static final int REBOOT = 3;
    private static final int[] STARTED = {0, R.string.bundle_started, R.string.selftest_started,
            R.string.rebooting};
    private static final int[] DONE = {0, R.string.bundle_saved, R.string.selftest_ok, R.string.rebooting};
    private static final int[] FAILED = {0, R.string.bundle_failed, R.string.selftest_failed,
            R.string.reboot_failed};
    private static int job;
    private static long jobStart;
    private static String bundleText;
    private static boolean bundleBad;
    private static String lateText;
    private static boolean lateBad;
    /** The resumed screen, or null; cleared on pause. */
    private static MainActivity top;

    private static final int OFF = 0;
    private static final int ON = 1;
    private static final int WARN = 2;

    /** What a tile or row shows right now. */
    private static final class Status {
        final String state;
        final String detail;
        final int level;

        Status(String state, String detail, int level) {
            this.state = state;
            this.detail = detail;
            this.level = level;
        }
    }

    /** Views that follow one setting or live state; unused fields stay null. */
    private static final class Bound {
        String id;
        String title;
        LinearLayout root;
        TextView state;
        TextView detail;
        TextView button;
        CheckView check;
        TextView[] options;
        String[] values;
    }

    private final List<Bound> bounds = new ArrayList<Bound>();
    private Map<String, String> settings;
    private Map<String, String> state;
    private boolean stateFailed;
    private AppStyle style;
    private boolean wide;
    private FrameLayout content;
    private TextView titleView;
    private View noteBar;
    private TextView noteText;
    private Dialog dialog;
    private int screen;
    private int group;
    private int progressFrom = CAPTURE;
    private boolean busy;
    private boolean polling;
    private int changes; // a state read from before the last change is stale

    private final Handler h = new Handler(Looper.getMainLooper());
    private final Runnable poll = new Runnable() {
        public void run() {
            pollState();
        }
    };
    private final Runnable hideNote = new Runnable() {
        public void run() {
            if (job == IDLE) noteBar.setVisibility(View.GONE);
        }
    };

    // ---- lifecycle ----

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        setContentView(R.layout.activity_main);
        content = (FrameLayout) findViewById(R.id.content);
        titleView = (TextView) findViewById(R.id.title);
        noteBar = findViewById(R.id.note_bar);
        noteText = (TextView) findViewById(R.id.note_text);
        onTap(findViewById(R.id.btn_back), GO_BACK);
        onTap(findViewById(R.id.btn_close), GO_CLOSE);
        onTap(findViewById(R.id.note_close), GO_HIDE_NOTE);
        settings = Ndev.read(this);
        screen = Ndev.on(settings, Ndev.WELCOME_SEEN) ? DASHBOARD : WELCOME;
        if (b != null) {
            screen = b.getInt("screen", screen);
            group = b.getInt("group", 0);
            progressFrom = b.getInt("from", CAPTURE);
            if (screen == PROGRESS && job != BUNDLE && bundleText == null) screen = progressFrom;
        }
        render();
        if (Ndev.preview()) showNote(getString(R.string.preview), true);
    }

    @Override
    protected void onSaveInstanceState(Bundle out) {
        super.onSaveInstanceState(out);
        out.putInt("screen", screen);
        out.putInt("group", group);
        out.putInt("from", progressFrom);
    }

    @Override
    public void onConfigurationChanged(Configuration c) {
        super.onConfigurationChanged(c);
        render();
    }

    @Override
    protected void onResume() {
        super.onResume();
        top = this;
        // A save in flight holds the newer choice; the file would bring back the old one.
        if (!busy) settings = Ndev.read(this);
        // The bundle can finish while another screen is in front.
        if (screen == PROGRESS || style.cc != Ndev.on(settings, Ndev.CCNC_STYLE)) render();
        else refresh();
        if (lateText != null) {
            if (screen != PROGRESS) showNote(lateText, lateBad); // that screen shows the result itself
            lateText = null;
        }
        pollSoon(0);
    }

    @Override
    protected void onPause() {
        super.onPause();
        if (top == this) top = null;
        h.removeCallbacks(poll);
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        if (dialog != null) dialog.dismiss();
    }

    @Override
    public void onBackPressed() {
        if (screen == PROGRESS) show(progressFrom);
        else if (screen > DASHBOARD) show(DASHBOARD);
        else super.onBackPressed();
    }

    // ---- live state ----

    private void pollSoon(long ms) {
        h.removeCallbacks(poll);
        h.postDelayed(poll, ms);
    }

    private void pollState() {
        if (polling) return; // the read in flight schedules the next one
        polling = true;
        final int at = changes;
        final Context app = getApplicationContext();
        new Thread(new Runnable() {
            public void run() {
                final Map<String, String> s = Ndev.state(app);
                h.post(new Runnable() {
                    public void run() {
                        polling = false;
                        if (at == changes) {
                            state = s;
                            stateFailed = s == null;
                        }
                        if (top != MainActivity.this) return;
                        refresh();
                        pollSoon(at == changes ? POLL_MS : APPLY_MS);
                    }
                });
            }
        }).start();
    }

    private String live(String key) {
        String v = state == null ? null : state.get(key);
        return v == null ? "" : v;
    }

    /** The current text for a setting or live state; null hides the row. */
    private Status status(String id) {
        boolean on = Ndev.on(settings, id);
        switch (id) {
            case Ndev.WIFI:
                return wifiStatus(on);
            case Ndev.ADB_USB:
                return adbStatus(id, "AdbUsb", getString(R.string.adb_usb_sum));
            case Ndev.ADB_TCP:
                String ip = Ndev.wifiIp(this);
                return adbStatus(id, "AdbTcp", "on".equals(live("AdbTcp")) && ip.length() > 0
                        ? getString(R.string.adb_tcp_ip, ip) : getString(R.string.adb_tcp_sum));
            case ADB:
                Status usb = status(Ndev.ADB_USB);
                Status tcp = status(Ndev.ADB_TCP);
                boolean showTcp = !on(Ndev.ADB_USB) && (on(Ndev.ADB_TCP) || usb.level == OFF);
                Status main = showTcp ? tcp : usb;
                // Saved but not applied: say so, not "applies now".
                if (on(showTcp ? Ndev.ADB_TCP : Ndev.ADB_USB) && main.level == OFF) return main;
                return new Status(main.state, getString(R.string.adb_both, word(usb), word(tcp)), main.level);
            case Ndev.OPEN_ON_BOOT:
                return new Status(getString(on ? R.string.state_armed : R.string.state_off_next),
                        getString(R.string.open_sum), on ? ON : OFF);
            case Ndev.RECORD:
                return recordStatus(on);
            case STOP:
                return on(Ndev.RECORD) && recording()
                        ? new Status("", getString(R.string.record_stop_sum), OFF) : null;
            case Ndev.MUTE_SHOT:
                return new Status(onOff(on), muteDetail(), on ? ON : OFF);
            case Ndev.STAY_AWAKE:
                return awakeStatus(on);
            case USB:
                return usbStatus();
            case BUNDLE_STATE:
                if (job == BUNDLE) {
                    return new Status(getString(R.string.state_saving), getString(R.string.bundle_started), ON);
                }
                return new Status("", bundleText != null ? bundleText : getString(R.string.bundle_sum), OFF);
            case SERVICE:
                String service = live("Service");
                if (service.length() == 0) return new Status(getString(unknown()), "", OFF);
                boolean running = "running".equals(service);
                return new Status(getString(running ? R.string.service_running : R.string.service_stopped),
                        "", running ? ON : WARN);
            case WARNING:
                if (Ndev.preview()) return null;
                if (stateFailed) return new Status("", getString(R.string.state_failed), WARN);
                return "stopped".equals(live("Service"))
                        ? new Status("", getString(R.string.service_stopped_sum), WARN) : null;
            default:
                return new Status("", "", OFF);
        }
    }

    private boolean on(String key) {
        return Ndev.on(settings, key);
    }

    private String onOff(boolean on) {
        return getString(on ? R.string.state_on : R.string.state_off);
    }

    private String word(Status s) {
        return getString(s.level == ON ? R.string.adb_word_on : R.string.adb_word_off);
    }

    private int unknown() {
        return state == null && !stateFailed ? R.string.state_checking : R.string.state_unknown;
    }

    private Status wifiStatus(boolean on) {
        String now = live("Wifi");
        // A check goes on after the switch is turned off, so it is shown either way.
        if ("checking".equals(now)) {
            return new Status(getString(R.string.wifi_checking), getString(R.string.wifi_checking_sum), ON);
        }
        String reason = live("WifiReason"); // a full sentence, or empty
        if (on && "paused".equals(now)) {
            return new Status(getString(R.string.state_paused),
                    (reason.length() > 0 ? reason : getString(R.string.wifi_paused)) + " "
                            + getString(R.string.wifi_retry), WARN);
        }
        String ip = Ndev.wifiIp(this);
        String detail = ip.length() == 0 ? getString(R.string.wifi_sum) : getString(R.string.wifi_ip, ip);
        if (on && reason.length() > 0) detail += " " + reason;
        return new Status(getString(on ? R.string.state_armed : R.string.state_off_next), detail, on ? ON : OFF);
    }

    /** ADB applies at once and after a restart, so it never says "next boot". */
    private Status adbStatus(String key, String liveKey, String summary) {
        String now = live(liveKey);
        if (on(key) && "off".equals(now)) {
            return new Status(getString(R.string.state_waiting), getString(R.string.service_waiting), OFF);
        }
        if (on(key)) return new Status(getString(R.string.adb_on), summary, ON);
        if (!"on".equals(now)) return new Status(getString(R.string.state_off), summary, OFF);
        if ("1".equals(live(liveKey + "Owned"))) {
            return new Status(getString(R.string.state_stopping), summary, OFF);
        }
        return new Status(getString(R.string.adb_active), getString(R.string.adb_outside), ON);
    }

    /** Live is what the service has done; without a live state the saved choice is shown. */
    private Status awakeStatus(boolean on) {
        String now = live("StayAwake");
        if (on && "off".equals(now)) {
            return new Status(getString(R.string.state_waiting), getString(R.string.service_waiting), OFF);
        }
        String summary = getString(R.string.stay_awake_sum);
        if (!on && "on".equals(now)) return new Status(getString(R.string.state_stopping), summary, OFF);
        return new Status(onOff(on), summary, on ? ON : OFF);
    }

    private Status usbStatus() {
        String now = live("Usb");
        if ("connected".equals(now)) {
            String free = live("UsbFree");
            return new Status(getString(R.string.usb_connected), free.length() > 0
                    ? getString(R.string.usb_free, free) : getString(R.string.usb_sum), ON);
        }
        if (usbBlocked()) {
            return new Status(getString(R.string.usb_unavailable), getString(R.string.usb_blocked), WARN);
        }
        return new Status(getString(now.length() == 0 ? unknown() : R.string.usb_none),
                getString(R.string.usb_sum), OFF);
    }

    private boolean usbBlocked() {
        return on(Ndev.ADB_USB) || "on".equals(live("AdbUsb"));
    }

    private boolean recording() {
        String now = live("Recording");
        return "recording".equals(now) || "partial".equals(now);
    }

    private Status recordStatus(boolean on) {
        String now = live("Recording");
        if (!on) {
            return new Status(getString(recording() ? R.string.record_stopping : R.string.state_off),
                    getString(R.string.record_sum), OFF);
        }
        switch (now) {
            case "recording":
                StringBuilder d = new StringBuilder();
                String dir = live("RecordDir");
                d.append(dir.length() == 0 ? getString(R.string.record_sum)
                        : getString(R.string.record_recording, new File(dir).getName()));
                if (live("RecordSize").length() > 0) d.append(" · ").append(live("RecordSize"));
                if (live("UsbFree").length() > 0) {
                    d.append(" · ").append(getString(R.string.usb_free, live("UsbFree")));
                }
                return new Status(getString(R.string.record_active), d.toString(), ON);
            case "partial":
                return new Status(getString(R.string.record_partial), getString(R.string.record_partial_sum), WARN);
            case "low_space":
                return new Status(getString(R.string.record_stopped), getString(R.string.record_low), WARN);
            case "capped":
                return new Status(getString(R.string.record_capped), getString(R.string.record_capped_sum), WARN);
            case "waiting":
                return new Status(getString(R.string.record_waiting), getString(usbBlocked()
                        ? R.string.usb_blocked : R.string.record_waiting_sum), usbBlocked() ? WARN : ON);
            default:
                // Just switched on, or the live state could not be read.
                return new Status(getString(stateFailed ? R.string.state_on : R.string.record_starting),
                        getString(R.string.record_sum), ON);
        }
    }

    private String muteDetail() {
        String sum = getString(R.string.mute_shot_sum);
        String last = live("LastShot");
        return last.length() == 0 ? sum : sum + "\n" + getString(R.string.mute_shot_last, last);
    }

    private int color(int level) {
        return level == ON ? style.acc : level == WARN ? style.warn : style.sub;
    }

    /** Updates the built screen in place, so scrolling and focus are kept. */
    private void refresh() {
        for (Bound b : bounds) {
            if (b.button != null && !STOP.equals(b.id)) b.button.setAlpha(job == IDLE ? 1f : 0.5f);
            if (b.id == null) continue;
            if (b.options != null) {
                for (int i = 0; i < b.options.length; i++) {
                    b.options[i].setSelected(b.values[i].equals(settings.get(b.id)));
                }
                continue;
            }
            Status s = status(b.id);
            b.root.setVisibility(s == null ? View.GONE : View.VISIBLE);
            if (s == null) continue;
            if (b.state != null) {
                setText(b.state, s.state);
                b.state.setTextColor(color(s.level));
            }
            if (b.detail != null) setText(b.detail, s.detail);
            if (b.check != null) b.check.setOn(on(b.id));
            if (b.title != null) {
                b.root.setContentDescription(b.title + (s.state.length() > 0 ? ". " + s.state : "")
                        + (b.detail != null && s.detail.length() > 0 ? ". " + s.detail : ""));
            }
        }
    }

    private static void setText(TextView v, String text) {
        if (!TextUtils.equals(v.getText(), text)) v.setText(text);
    }

    // ---- screens ----

    private void show(int next) {
        screen = next;
        render();
    }

    private void render() {
        style = new AppStyle(this, on(Ndev.CCNC_STYLE));
        wide = getResources().getConfiguration().screenWidthDp >= WIDE_DP;
        bounds.clear();
        content.removeAllViews();

        findViewById(R.id.root).setBackgroundColor(style.bg);
        View header = findViewById(R.id.header);
        if (style.cc) header.setBackgroundColor(style.header);
        else header.setBackgroundResource(R.drawable.header_bg);
        TextView brand = (TextView) findViewById(R.id.brand);
        brand.setTypeface(style.bold);
        brand.setTextColor(style.cc ? style.acc : style.sub);
        titleView.setTypeface(style.bold);
        titleView.setText(TITLES[screen]);
        View back = findViewById(R.id.btn_back);
        back.setVisibility(screen > DASHBOARD ? View.VISIBLE : View.GONE);
        back.setBackground(style.card(false));
        findViewById(R.id.btn_close).setBackground(style.card(false));
        noteBar.setBackgroundColor(style.press);
        noteText.setTypeface(style.regular);
        TextView noteClose = (TextView) findViewById(R.id.note_close);
        noteClose.setTextColor(style.sub);
        noteClose.setBackground(style.card(false));

        View page;
        if (screen == WELCOME) page = welcome();
        else if (screen == CAPTURE) page = capture();
        else if (screen == PROGRESS) page = progress();
        else if (screen == SETTINGS) page = settings();
        else page = dashboard();
        content.addView(page, new FrameLayout.LayoutParams(MATCH, MATCH));
        refresh();
    }

    private View welcome() {
        LinearLayout page = box(LinearLayout.VERTICAL, 0);
        LinearLayout body = box(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL, 0);
        LinearLayout cards = box(LinearLayout.VERTICAL, 12);
        String purpose = getString(R.string.welcome_purpose);
        if (wide) {
            LinearLayout hero = box(LinearLayout.VERTICAL, 24);
            hero.setGravity(Gravity.CENTER);
            ImageView icon = new ImageView(this);
            icon.setImageResource(R.drawable.ic_launcher);
            hero.addView(icon, lp(dp(96), dp(96), 0));
            TextView name = style.text(getString(R.string.app_name), 30, style.ink, true);
            name.setPadding(0, dp(8), 0, 0);
            hero.addView(name, lp(WRAP, WRAP, 0));
            hero.addView(style.text(getString(R.string.welcome_version, version()), 16, style.sub, false),
                    lp(WRAP, WRAP, 0));
            TextView what = style.text(purpose, 17, style.sub, false);
            what.setGravity(Gravity.CENTER);
            what.setPadding(0, dp(12), 0, 0);
            hero.addView(what);
            body.addView(hero, lp(dp(340), MATCH, 0));
        } else {
            TextView what = style.text(purpose, 17, style.sub, false);
            what.setPadding(dp(6), 0, dp(6), dp(6));
            cards.addView(what);
        }
        welcomeCard(cards, R.string.welcome_boot_title, R.string.welcome_boot_body);
        welcomeCard(cards, R.string.welcome_adb_title, R.string.welcome_adb_body);
        welcomeCard(cards, R.string.welcome_logs_title, R.string.welcome_logs_body);
        body.addView(scroll(cards), wide ? lp(0, MATCH, 1) : lp(MATCH, 0, 1));
        page.addView(body, lp(MATCH, 0, 1));

        LinearLayout buttons = box(LinearLayout.HORIZONTAL, 12);
        buttons.setGravity(Gravity.END);
        addButton(buttons, R.string.main_about, false, GO_ABOUT);
        addButton(buttons, R.string.welcome_continue, true, GO_CONTINUE);
        page.addView(buttons, lp(MATCH, WRAP, 0));
        return page;
    }

    private void welcomeCard(LinearLayout list, int titleRes, int bodyRes) {
        LinearLayout card = box(LinearLayout.VERTICAL, 14);
        card.setBackground(style.card(true));
        card.addView(style.text(getString(titleRes), 19, style.ink, true));
        TextView body = style.text(getString(bodyRes), 16, style.sub, false);
        body.setPadding(0, dp(4), 0, 0);
        card.addView(body);
        list.addView(card, gap());
    }

    private View dashboard() {
        LinearLayout page = box(LinearLayout.VERTICAL, 8);
        warning(page);

        LinearLayout states = box(LinearLayout.VERTICAL, 0);
        cells(states, tile(R.string.wifi_title, Ndev.WIFI, AFTER), tile(R.string.adb_tile_title, ADB, AFTER));
        cells(states, tile(R.string.record_title, Ndev.RECORD, LOGS), tile(R.string.usb_title, USB, DIAGNOSTICS));

        View bundle = action(R.string.bundle_title, 0, BUNDLE_STATE, GO_CAPTURE);
        View logs = action(R.string.main_logs, R.string.main_logs_sum, null, GO_LOGS);
        View status = action(R.string.system_status, R.string.status_sum, null, GO_STATUS);
        View about = action(R.string.main_about, R.string.main_about_sum, null, GO_ABOUT);
        LinearLayout actions = box(LinearLayout.VERTICAL, 0);
        // The way to everything else, so it leads the actions and spans the full width.
        cells(actions, more());
        if (wide) {
            cells(actions, bundle, logs);
            cells(actions, status, about);
            LinearLayout body = box(LinearLayout.HORIZONTAL, 0);
            body.addView(states, lp(0, MATCH, 1));
            body.addView(actions, lp(0, MATCH, 1));
            page.addView(body, lp(MATCH, WRAP, 1));
        } else {
            cells(actions, bundle, logs, status, about);
            page.addView(states, lp(MATCH, WRAP, 1));
            page.addView(actions, lp(MATCH, WRAP, 1));
        }
        return scroll(page);
    }

    private View capture() {
        LinearLayout list = box(LinearLayout.VERTICAL, 12);
        warning(list);
        if (!wide) {
            LinearLayout states = box(LinearLayout.VERTICAL, 0);
            cells(states, tile(R.string.usb_title, USB, DIAGNOSTICS), tile(R.string.record_title, Ndev.RECORD, LOGS));
            list.addView(states, lp(MATCH, WRAP, 0));
        }
        bundleRow(list);
        link(list, R.string.copy_logs_title, R.string.copy_logs_sum, GO_LOGS);
        link(list, R.string.prepare_title, R.string.prepare_sum, GO_GROUP + AFTER);
        return withRail(list);
    }

    /** The real bundle run: elapsed time while it works, then its result. */
    private View progress() {
        LinearLayout page = box(LinearLayout.VERTICAL, 24);
        page.setGravity(Gravity.CENTER);
        boolean running = job == BUNDLE;
        if (running) {
            ProgressBar spin = new ProgressBar(this);
            spin.getIndeterminateDrawable().mutate().setColorFilter(style.acc, PorterDuff.Mode.SRC_IN);
            page.addView(spin, lp(dp(56), dp(56), 0));
        }
        TextView head = style.text(getString(running ? R.string.bundle_started
                : bundleBad ? R.string.progress_failed : R.string.progress_saved), 26,
                running ? style.ink : bundleBad ? style.warn : style.acc, true);
        head.setPadding(0, dp(12), 0, dp(8));
        page.addView(head, lp(WRAP, WRAP, 0));
        if (running) {
            Chronometer time = new Chronometer(this);
            time.setFormat(getString(R.string.progress_elapsed));
            time.setBase(jobStart);
            time.setTextSize(20);
            time.setTextColor(style.acc);
            time.setTypeface(style.bold);
            time.start();
            page.addView(time, lp(WRAP, WRAP, 0));
        } else {
            page.addView(centered(bundleText, 19, style.ink));
        }
        if (running || !bundleBad) {
            page.addView(centered(getString(running ? R.string.progress_keep : R.string.progress_review),
                    17, style.sub));
        }
        if (!running) {
            LinearLayout buttons = box(LinearLayout.HORIZONTAL, 0);
            buttons.setPadding(0, dp(16), 0, 0);
            buttons.setGravity(Gravity.CENTER);
            if (bundleBad) addButton(buttons, R.string.try_again, false, GO_BUNDLE);
            else addButton(buttons, R.string.main_logs, false, GO_LOGS);
            addButton(buttons, R.string.dashboard_title, true, GO_DASHBOARD);
            page.addView(buttons, lp(WRAP, WRAP, 0));
        }
        return withRail(page);
    }

    private TextView centered(String text, int sp, int color) {
        TextView v = style.text(text, sp, color, false);
        v.setGravity(Gravity.CENTER);
        v.setPadding(0, dp(8), 0, 0);
        return v;
    }

    private View settings() {
        LinearLayout list = box(LinearLayout.VERTICAL, 12);
        warning(list);
        if (group == 0) {
            choice(list, R.string.layout_title, R.string.layout_sum, Ndev.CCNC_STYLE, new String[]{"0", "1"},
                    R.string.layout_standard, R.string.layout_ccnc);
            link(list, R.string.main_about, R.string.main_about_sum, GO_ABOUT);
        } else if (group == AFTER) {
            toggle(list, R.string.wifi_title, Ndev.WIFI,
                    R.string.confirm_wifi_on_title, R.string.confirm_wifi_on_detail);
            toggle(list, R.string.adb_usb_title, Ndev.ADB_USB,
                    R.string.confirm_adb_usb_on_title, R.string.confirm_adb_usb_on_detail);
            toggle(list, R.string.adb_tcp_title, Ndev.ADB_TCP,
                    R.string.confirm_adb_tcp_on_title, R.string.confirm_adb_tcp_on_detail);
            toggle(list, R.string.open_title, Ndev.OPEN_ON_BOOT,
                    R.string.confirm_open_on_title, R.string.confirm_open_on_detail);
        } else if (group == LOGS) {
            toggle(list, R.string.record_title, Ndev.RECORD,
                    R.string.confirm_record_on_title, R.string.confirm_record_on_detail);
            button(row(list, R.string.record_stop_title, 0, STOP, GO_STOP), R.string.record_stop_button);
            choice(list, R.string.cap_mb_title, R.string.cap_mb_sum, Ndev.RECORD_CAP_MB, Ndev.CAPS_MB,
                    R.string.cap_none, R.string.cap_256mb, R.string.cap_1gb, R.string.cap_2gb);
            choice(list, R.string.cap_min_title, R.string.cap_min_sum, Ndev.RECORD_CAP_MIN, Ndev.CAPS_MIN,
                    R.string.cap_none, R.string.cap_15min, R.string.cap_60min);
            toggle(list, R.string.mute_shot_title, Ndev.MUTE_SHOT,
                    R.string.confirm_mute_shot_on_title, R.string.confirm_mute_shot_on_detail);
            link(list, R.string.main_logs, R.string.main_logs_sum, GO_LOGS);
        } else if (group == DIAGNOSTICS) {
            bundleRow(list);
            link(list, R.string.system_status, R.string.status_sum, GO_STATUS);
            link(list, R.string.services_title, R.string.services_sum, GO_SERVICES);
            link(list, R.string.storage_title, R.string.storage_sum, GO_STORAGE);
            link(list, R.string.network_title, R.string.network_sum, GO_NETWORK);
            button(row(list, R.string.selftest_title, R.string.selftest_sum, null, GO_SELFTEST), R.string.run);
        } else {
            toggle(list, R.string.stay_awake_title, Ndev.STAY_AWAKE,
                    R.string.confirm_stay_awake_on_title, R.string.confirm_stay_awake_on_detail);
            button(row(list, R.string.reboot_title, R.string.reboot_sum, null, GO_REBOOT), R.string.reboot_button);
        }

        LinearLayout tabs = box(wide ? LinearLayout.VERTICAL : LinearLayout.HORIZONTAL, wide ? 12 : 0);
        for (int i = 0; i < GROUPS.length; i++) {
            tabs.addView(groupTab(i), wide ? lp(MATCH, dp(56), 0) : lp(0, MATCH, 1));
        }
        LinearLayout page = box(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL, 0);
        page.addView(tabs, wide ? lp(dp(230), MATCH, 0) : lp(MATCH, dp(52), 0));
        page.addView(withRail(list), wide ? lp(0, MATCH, 1) : lp(MATCH, 0, 1));
        return page;
    }

    /** A settings group; the chosen one has a slim accent edge (left when wide, below when narrow). */
    private View groupTab(int i) {
        boolean chosen = i == group;
        LinearLayout tab = box(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL, 0);
        TextView label = style.text(getString(GROUPS[i]), 18, chosen ? style.ink : style.sub, chosen);
        label.setSingleLine(true);
        label.setGravity(wide ? Gravity.CENTER_VERTICAL : Gravity.CENTER);
        View edge = new View(this);
        edge.setBackgroundColor(chosen ? style.acc : 0);
        if (wide) {
            label.setPadding(dp(14), 0, dp(8), 0);
            tab.addView(edge, lp(dp(4), MATCH, 0));
            tab.addView(label, lp(0, MATCH, 1));
        } else {
            tab.addView(label, lp(MATCH, 0, 1));
            tab.addView(edge, lp(MATCH, dp(3), 0));
        }
        tab.setBackground(style.card(chosen));
        tab.setSelected(chosen);
        onTap(tab, GO_GROUP + i);
        return tab;
    }

    // ---- building blocks ----

    /** Wide screens show the live states beside the page; narrow ones rely on the rows themselves. */
    private View withRail(LinearLayout main) {
        if (!wide) return scroll(main);
        LinearLayout rail = box(LinearLayout.VERTICAL, 16);
        TextView title = style.text(getString(R.string.live_title), 16, style.sub, true);
        title.setPadding(0, 0, 0, dp(6));
        rail.addView(title);
        railRow(rail, R.string.usb_title, USB);
        railRow(rail, R.string.record_title, Ndev.RECORD);
        railRow(rail, R.string.wifi_title, Ndev.WIFI);
        railRow(rail, R.string.adb_usb_title, Ndev.ADB_USB);
        railRow(rail, R.string.adb_tcp_title, Ndev.ADB_TCP);
        railRow(rail, R.string.stay_awake_title, Ndev.STAY_AWAKE);
        railRow(rail, R.string.service_title, SERVICE);
        LinearLayout page = box(LinearLayout.HORIZONTAL, 0);
        page.addView(scroll(main), lp(0, MATCH, 1));
        page.addView(scroll(rail), lp(dp(350), MATCH, 0));
        return page;
    }

    private void railRow(LinearLayout rail, int titleRes, String id) {
        Bound b = new Bound();
        b.id = id;
        b.root = box(LinearLayout.HORIZONTAL, 0);
        b.root.setGravity(Gravity.CENTER_VERTICAL);
        b.root.setMinimumHeight(dp(44));
        b.root.addView(style.text(getString(titleRes), 15, style.sub, false));
        b.state = style.text("", 16, style.sub, true);
        b.state.setGravity(Gravity.END);
        b.state.setPadding(dp(10), 0, 0, 0);
        b.root.addView(b.state, lp(0, WRAP, 1));
        rail.addView(b.root, lp(MATCH, WRAP, 0));
        bounds.add(b);
    }

    /** Shown only while the service is stopped or its state cannot be read. */
    private void warning(LinearLayout list) {
        Bound b = new Bound();
        b.id = WARNING;
        b.root = box(LinearLayout.VERTICAL, 12);
        b.root.setBackground(style.card(true));
        b.detail = style.text("", 17, style.warn, false);
        b.root.addView(b.detail);
        list.addView(b.root, gap());
        bounds.add(b);
    }

    /** A dashboard state tile: label, large state, one line of detail. Opens its settings group. */
    private View tile(int titleRes, String id, int toGroup) {
        Bound b = new Bound();
        b.id = id;
        b.title = getString(titleRes);
        b.root = card(GO_GROUP + toGroup, wide ? 120 : 92);
        b.root.addView(style.text(b.title, 16, style.sub, false));
        b.state = style.text("", wide ? 25 : 22, style.sub, true);
        ellipsize(b.state, wide ? 2 : 1);
        b.root.addView(b.state);
        b.detail = style.text("", 15, style.sub, false);
        ellipsize(b.detail, wide ? 3 : 1);
        b.root.addView(b.detail);
        bounds.add(b);
        return b.root;
    }

    private View action(int titleRes, int sumRes, String id, int tap) {
        LinearLayout v = card(tap, 84);
        v.addView(style.text(getString(titleRes), wide ? 19 : 17, style.ink, true));
        TextView sum = style.text(sumRes == 0 ? "" : getString(sumRes), 15, style.sub, false);
        ellipsize(sum, 2);
        v.addView(sum);
        if (id != null) {
            Bound b = new Bound();
            b.id = id;
            b.title = getString(titleRes);
            b.root = v;
            b.detail = sum;
            bounds.add(b);
        }
        return v;
    }

    private View more() {
        LinearLayout v = card(GO_SETTINGS, wide ? 104 : 84);
        v.setOrientation(LinearLayout.HORIZONTAL);
        View edge = new View(this);
        edge.setBackgroundColor(style.acc);
        v.addView(edge, lp(dp(4), dp(wide ? 64 : 44), 0));
        LinearLayout texts = box(LinearLayout.VERTICAL, 0);
        texts.setPadding(dp(14), 0, 0, 0);
        texts.addView(style.text(getString(R.string.more_title), 23, style.acc, true));
        TextView sum = style.text(getString(R.string.more_sum), 15, style.sub, false);
        ellipsize(sum, wide ? 3 : 2);
        texts.addView(sum);
        v.addView(texts, lp(0, WRAP, 1));
        v.addView(chevron());
        return v;
    }

    private LinearLayout card(int tap, int minDp) {
        LinearLayout v = box(LinearLayout.VERTICAL, 0);
        v.setPadding(dp(14), dp(8), dp(14), dp(8));
        v.setGravity(Gravity.CENTER_VERTICAL);
        v.setMinimumHeight(dp(minDp));
        v.setBackground(style.card(true));
        onTap(v, tap);
        return v;
    }

    /** Adds one row of equal cells that shares the parent's height with its other rows. */
    private void cells(LinearLayout parent, View... views) {
        LinearLayout row = box(LinearLayout.HORIZONTAL, 0);
        row.setBaselineAligned(false);
        for (View v : views) {
            LinearLayout.LayoutParams p = lp(0, MATCH, 1);
            p.setMargins(dp(4), dp(4), dp(4), dp(4));
            row.addView(v, p);
        }
        parent.addView(row, lp(MATCH, WRAP, 1)); // its own height plus a share of what is left
    }

    /** A settings row. With an id its state and summary are live; tap 0 leaves it untappable. */
    private Bound row(LinearLayout list, int titleRes, int sumRes, String id, int tap) {
        Bound b = new Bound();
        b.id = id;
        b.root = box(LinearLayout.HORIZONTAL, 0);
        b.root.setPadding(dp(16), dp(8), dp(12), dp(8));
        b.root.setGravity(Gravity.CENTER_VERTICAL);
        b.root.setMinimumHeight(dp(72));
        b.root.setBackground(style.card(true));
        if (tap != 0) onTap(b.root, tap);
        LinearLayout texts = box(LinearLayout.VERTICAL, 0);
        texts.addView(style.text(getString(titleRes), 20, style.ink, false));
        b.detail = style.text(sumRes == 0 ? "" : getString(sumRes), 16, style.sub, false);
        texts.addView(b.detail);
        b.root.addView(texts, lp(0, WRAP, 1));
        if (id != null) {
            b.title = getString(titleRes);
            b.state = style.text("", 16, style.sub, true);
            b.state.setGravity(Gravity.END);
            b.state.setMaxWidth(dp(210));
            b.state.setPadding(dp(10), 0, dp(6), 0);
            b.root.addView(b.state);
            bounds.add(b);
        }
        list.addView(b.root, gap());
        return b;
    }

    private void link(LinearLayout list, int titleRes, int sumRes, int tap) {
        row(list, titleRes, sumRes, null, tap).root.addView(chevron());
    }

    private void bundleRow(LinearLayout list) {
        button(row(list, R.string.bundle_title, 0, BUNDLE_STATE, GO_BUNDLE), R.string.save);
    }

    /** The whole row is the target; the button only shows what a tap does. */
    private void button(Bound b, int textRes) {
        b.button = style.button(getString(textRes), false);
        b.root.addView(b.button, lp(WRAP, dp(48), 0));
        if (b.id == null) bounds.add(b); // row() already added the live ones
    }

    private void toggle(LinearLayout list, int titleRes, final String key, final int askTitle,
            final int askDetail) {
        Bound b = row(list, titleRes, 0, key, 0);
        b.check = new CheckView(this, style);
        b.check.describe(b.root);
        b.root.addView(b.check);
        b.root.setFocusable(true);
        b.root.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                if (on(key)) {
                    save(key, "0");
                    return;
                }
                ask(getString(askTitle), getString(askDetail), R.string.turn_on, new Runnable() {
                    public void run() {
                        save(key, "1");
                    }
                });
            }
        });
    }

    private void choice(LinearLayout list, int titleRes, int sumRes, final String key, String[] values,
            int... labels) {
        LinearLayout row = row(list, titleRes, sumRes, null, 0).root;
        Bound b = new Bound();
        b.id = key;
        b.values = values;
        b.options = new TextView[values.length];
        for (int i = 0; i < values.length; i++) {
            final String value = values[i];
            TextView v = style.button(getString(labels[i]), false);
            v.setContentDescription(getString(titleRes) + ", " + getString(labels[i]));
            v.setFocusable(true);
            v.setOnClickListener(new View.OnClickListener() {
                public void onClick(View x) {
                    if (!value.equals(settings.get(key))) save(key, value);
                }
            });
            LinearLayout.LayoutParams p = lp(WRAP, dp(48), 0);
            p.leftMargin = dp(6);
            row.addView(v, p);
            b.options[i] = v;
        }
        bounds.add(b);
    }

    private TextView chevron() {
        TextView v = style.text("\u203a", 30, style.sub, false);
        v.setGravity(Gravity.CENTER);
        v.setMinWidth(dp(32));
        v.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        return v;
    }

    private void addButton(LinearLayout row, int textRes, boolean primary, int tap) {
        TextView v = style.button(getString(textRes), primary);
        v.setMinWidth(dp(150));
        onTap(v, tap);
        LinearLayout.LayoutParams p = lp(WRAP, dp(52), 0);
        p.leftMargin = dp(10);
        row.addView(v, p);
    }

    private LinearLayout box(int orientation, int padDp) {
        LinearLayout v = new LinearLayout(this);
        v.setOrientation(orientation);
        v.setPadding(dp(padDp), dp(padDp), dp(padDp), dp(padDp));
        return v;
    }

    private ScrollView scroll(View v) {
        ScrollView s = new ScrollView(this);
        s.setFillViewport(true);
        s.setScrollbarFadingEnabled(false); // shows that there is more below
        s.addView(v, new FrameLayout.LayoutParams(MATCH, WRAP));
        return s;
    }

    private static void ellipsize(TextView v, int lines) {
        v.setMaxLines(lines);
        v.setEllipsize(TextUtils.TruncateAt.END);
    }

    private static LinearLayout.LayoutParams lp(int w, int height, float weight) {
        return new LinearLayout.LayoutParams(w, height, weight);
    }

    private LinearLayout.LayoutParams gap() {
        LinearLayout.LayoutParams p = lp(MATCH, WRAP, 0);
        p.bottomMargin = dp(6);
        return p;
    }

    private int dp(int v) {
        return style.dp(v);
    }

    private String version() {
        try {
            return getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
        } catch (Exception e) {
            return "";
        }
    }

    // ---- taps ----

    private void onTap(View v, final int what) {
        v.setFocusable(true);
        v.setOnClickListener(new View.OnClickListener() {
            public void onClick(View x) {
                tap(what);
            }
        });
    }

    private void tap(int what) {
        if (what >= GO_GROUP) {
            group = what - GO_GROUP;
            show(SETTINGS);
            return;
        }
        switch (what) {
            case GO_BACK:
                onBackPressed();
                break;
            case GO_CLOSE:
                finish();
                break;
            case GO_HIDE_NOTE:
                noteBar.setVisibility(View.GONE);
                break;
            case GO_CONTINUE:
                save(Ndev.WELCOME_SEEN, "1");
                show(DASHBOARD);
                break;
            case GO_DASHBOARD:
                show(DASHBOARD);
                break;
            case GO_CAPTURE:
                show(CAPTURE);
                break;
            case GO_SETTINGS:
                show(SETTINGS);
                break;
            case GO_BUNDLE:
                if (screen != PROGRESS) progressFrom = screen;
                if (job == BUNDLE || start(BUNDLE)) show(PROGRESS);
                break;
            case GO_LOGS:
                startActivity(new Intent(this, LogViewerActivity.class));
                break;
            case GO_STATUS:
                startActivity(new Intent(this, StatusActivity.class));
                break;
            case GO_ABOUT:
                startActivity(new Intent(this, AboutActivity.class));
                break;
            case GO_SERVICES:
                openInfo(InfoActivity.KIND_SERVICES, R.string.services_title);
                break;
            case GO_STORAGE:
                openInfo(InfoActivity.KIND_STORAGE, R.string.storage_title);
                break;
            case GO_NETWORK:
                openInfo(InfoActivity.KIND_NETWORK, R.string.network_title);
                break;
            case GO_SELFTEST:
                askJob(SELFTEST, R.string.confirm_selftest_title, R.string.confirm_selftest_detail, R.string.run);
                break;
            case GO_REBOOT:
                askJob(REBOOT, R.string.confirm_reboot_title, R.string.confirm_reboot_detail,
                        R.string.reboot_button);
                break;
            case GO_STOP:
                save(Ndev.RECORD, "0");
                break;
            default:
                break;
        }
    }

    private void openInfo(String kind, int titleRes) {
        Intent i = new Intent(this, InfoActivity.class);
        i.putExtra(InfoActivity.EXTRA_KIND, kind);
        i.putExtra(InfoActivity.EXTRA_TITLE, getString(titleRes));
        startActivity(i);
    }

    /** A dialog in the chosen style; with no action it only has OK. */
    private void ask(String title, String message, int okRes, final Runnable ok) {
        if (isFinishing() || (dialog != null && dialog.isShowing())) return;
        final Dialog d = new Dialog(this, android.R.style.Theme_DeviceDefault_Dialog_NoActionBar);
        LinearLayout page = box(LinearLayout.VERTICAL, 20);
        page.addView(style.text(title, 22, style.ink, true));
        TextView text = style.text(message, 18, style.sub, false);
        text.setPadding(0, dp(10), 0, dp(16));
        page.addView(scroll(text), lp(MATCH, 0, 1));
        LinearLayout buttons = box(LinearLayout.HORIZONTAL, 0);
        buttons.setGravity(Gravity.END);
        if (ok != null) dialogButton(d, buttons, R.string.cancel, false, null);
        dialogButton(d, buttons, okRes, true, ok);
        page.addView(buttons, lp(MATCH, WRAP, 0));
        d.setContentView(page);
        d.getWindow().setBackgroundDrawable(style.card(true));
        int room = getResources().getConfiguration().screenWidthDp - 32;
        d.getWindow().setLayout(dp(Math.min(640, room)), WRAP);
        dialog = d;
        d.show();
    }

    private void dialogButton(final Dialog d, LinearLayout row, int textRes, boolean primary, final Runnable action) {
        TextView v = style.button(getString(textRes), primary);
        v.setMinWidth(dp(140));
        v.setFocusable(true);
        v.setOnClickListener(new View.OnClickListener() {
            public void onClick(View x) {
                d.dismiss();
                if (action != null) action.run();
            }
        });
        LinearLayout.LayoutParams p = lp(WRAP, dp(56), 0);
        p.leftMargin = dp(10);
        row.addView(v, p);
    }

    // ---- setting changes ----

    private void save(final String key, String value) {
        if (busy) {
            showNote(getString(R.string.still_saving), true);
            return;
        }
        settings.put(key, value);
        busy = true;
        changes++;
        changed();
        final Map<String, String> saved = new LinkedHashMap<String, String>(settings);
        final boolean armWifi = Ndev.WIFI.equals(key) && "1".equals(value);
        new Thread(new Runnable() {
            public void run() {
                final boolean ok = Ndev.write(MainActivity.this, saved, armWifi);
                runOnUiThread(new Runnable() {
                    public void run() {
                        busy = false;
                        changes++;
                        // The file is the truth: a save can land after its time limit, or be refused.
                        settings = Ndev.read(MainActivity.this);
                        changed();
                        if (!ok) showNote(getString(R.string.save_failed), true);
                        else if (Ndev.preview()) showNote(getString(R.string.preview), true);
                        else if (!Ndev.WELCOME_SEEN.equals(key)) showNote(getString(R.string.applied), false);
                        if (top == MainActivity.this) pollSoon(APPLY_MS);
                    }
                });
            }
        }).start();
    }

    private void changed() {
        if (style.cc != on(Ndev.CCNC_STYLE)) render();
        else refresh();
    }

    // ---- root actions ----

    private void askJob(final int kind, int titleRes, int detailRes, int okRes) {
        ask(getString(titleRes), getString(detailRes), okRes, new Runnable() {
            public void run() {
                start(kind);
            }
        });
    }

    private boolean start(final int kind) {
        if (job != IDLE) {
            showNote(getString(R.string.job_running), true);
            return false;
        }
        job = kind;
        jobStart = SystemClock.elapsedRealtime();
        if (kind != BUNDLE) showNote(getString(STARTED[kind]), false); // the bundle has its own screen
        refresh();
        final Context app = getApplicationContext();
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = kind == BUNDLE ? Ndev.bundle(app)
                        : kind == SELFTEST ? Ndev.selftest(app) : Ndev.reboot(app);
                h.post(new Runnable() {
                    public void run() {
                        finishJob(app, kind, r);
                    }
                });
            }
        }).start();
        return true;
    }

    private static void finishJob(Context c, int kind, Ndev.Result r) {
        job = IDLE;
        String saved = firstLine(r.out, "saved=");
        boolean ok = r.rc == 0 && (saved != null || kind != BUNDLE);
        String text = ok ? c.getString(DONE[kind], saved == null ? "" : new File(saved).getName())
                : failure(c, r, FAILED[kind]);
        if (kind == BUNDLE) {
            bundleText = text;
            bundleBad = !ok;
        }
        if (top != null) {
            top.jobDone(kind, text, !ok, r);
            return;
        }
        // Another screen is in front: say it now and again when nDev returns.
        lateText = text;
        lateBad = !ok;
        Toast.makeText(c, text, Toast.LENGTH_LONG).show();
    }

    private void jobDone(int kind, String text, boolean bad, Ndev.Result r) {
        if (kind == BUNDLE && screen == PROGRESS) {
            render();
            return;
        }
        showNote(text, bad);
        refresh();
        if (kind == SELFTEST && !r.timedOut && !Ndev.preview()) {
            String out = r.out.trim();
            ask(getString(R.string.selftest_title), (out.length() > 0 ? out : text) + "\n\n"
                    + getString(R.string.exit_code, r.rc), R.string.ok, null);
        }
    }

    /** Why a root action failed: preview, no answer in time, its own message, or the exit code. */
    private static String failure(Context c, Ndev.Result r, int fallbackRes) {
        if (Ndev.preview()) return c.getString(R.string.preview);
        if (r.timedOut) return c.getString(R.string.timed_out);
        String why = firstLine(r.out, null);
        if (why == null) return c.getString(fallbackRes) + " " + c.getString(R.string.exit_code, r.rc);
        if (why.equals(c.getString(R.string.no_usb)) && Ndev.on(Ndev.read(c), Ndev.ADB_USB)) {
            return why + " " + c.getString(R.string.usb_blocked);
        }
        return why;
    }

    // ---- small helpers ----

    /** Warnings stay until dismissed; plain notes go away once nothing is running. */
    private void showNote(String text, boolean bad) {
        noteText.setText(text);
        noteText.setTextColor(bad ? style.warn : style.ink);
        noteBar.setVisibility(View.VISIBLE);
        h.removeCallbacks(hideNote);
        if (!bad) h.postDelayed(hideNote, 4000);
    }

    private static String firstLine(String text, String prefix) {
        if (text == null) return null;
        for (String l : text.split("\n")) {
            String t = l.trim();
            if (prefix == null) {
                if (t.length() > 0) return t;
            } else if (t.startsWith(prefix)) {
                return t.substring(prefix.length());
            }
        }
        return null;
    }
}

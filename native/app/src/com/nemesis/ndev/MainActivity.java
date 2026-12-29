package com.nemesis.ndev;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.io.File;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * nDev's menu, opened by NEMESIS's Launch button or shortcut drawer.
 * The settings are kept in /data/nemesis/ndev/settings and applied by the root ndevd service.
 */
public class MainActivity extends Activity {
    private Map<String, String> settings;
    private LinearLayout rows;
    private TextView[] tabViews;
    private TextView recordSummary;
    private TextView wifiSummary;
    private View noteBar;
    private TextView noteText;
    private boolean busy;
    private int tab;

    private final Handler h = new Handler(Looper.getMainLooper());
    private final Runnable poll = new Runnable() {
        public void run() {
            updateRecordSummary();
            updateWifiSummary();
            h.postDelayed(this, 2000);
        }
    };

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        setContentView(R.layout.activity_main);
        rows = (LinearLayout) findViewById(R.id.rows);
        noteBar = findViewById(R.id.note_bar);
        noteText = (TextView) findViewById(R.id.note_text);
        findViewById(R.id.btn_close).setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                finish();
            }
        });
        findViewById(R.id.note_close).setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                noteBar.setVisibility(View.GONE);
            }
        });
        final int[] tabIds = {R.id.tab_boot, R.id.tab_logs, R.id.tab_diagnostics, R.id.tab_power};
        tabViews = new TextView[tabIds.length];
        for (int i = 0; i < tabIds.length; i++) {
            tabViews[i] = (TextView) findViewById(tabIds[i]);
            final int index = i;
            tabViews[i].setOnClickListener(new View.OnClickListener() {
                public void onClick(View v) {
                    selectTab(index);
                }
            });
        }
        if (b != null) tab = b.getInt("tab", 0);
        if (Ndev.preview()) showNote(getString(R.string.preview), true);
    }

    @Override
    protected void onSaveInstanceState(Bundle out) {
        super.onSaveInstanceState(out);
        out.putInt("tab", tab);
    }

    @Override
    protected void onResume() {
        super.onResume();
        // A save in flight holds the newer choice; the file would bring back the old one.
        if (!busy || settings == null) settings = Ndev.read(this);
        buildRows();
        updateRecordSummary();
        updateWifiSummary();
        h.removeCallbacks(poll);
        h.postDelayed(poll, 1500);
    }

    @Override
    protected void onPause() {
        super.onPause();
        h.removeCallbacks(poll);
    }

    // ---- tabs and rows ----

    private void selectTab(int index) {
        if (tab == index) return;
        tab = index;
        buildRows();
        updateRecordSummary();
        updateWifiSummary();
    }

    private void updateTabs() {
        if (tabViews == null) return;
        for (int i = 0; i < tabViews.length; i++) {
            boolean on = i == tab;
            tabViews[i].setTextColor(on ? 0xff85deed : 0xff8d9a9f);
            tabViews[i].setBackgroundColor(on ? 0xff253034 : 0x00000000);
        }
    }

    private void buildRows() {
        rows.removeAllViews();
        recordSummary = null;
        wifiSummary = null;
        updateTabs();
        if (tab == 0) buildBoot();
        else if (tab == 1) buildLogs();
        else if (tab == 2) buildDiagnostics();
        else buildPower();
    }

    private void buildBoot() {
        addSection(R.string.section_after);
        wifiSummary = addToggle(R.string.wifi_title, getString(R.string.wifi_ip, Ndev.wifiIp(this)),
                Ndev.WIFI, R.string.confirm_wifi_on_title, R.string.confirm_wifi_on_detail)[1];
        addToggle(R.string.adb_usb_title, getString(R.string.adb_usb_sum), Ndev.ADB_USB,
                R.string.confirm_adb_usb_on_title, R.string.confirm_adb_usb_on_detail);
        addToggle(R.string.adb_tcp_title, getString(R.string.adb_tcp_sum), Ndev.ADB_TCP,
                R.string.confirm_adb_tcp_on_title, R.string.confirm_adb_tcp_on_detail);
        addToggle(R.string.open_title, getString(R.string.open_sum), Ndev.OPEN_ON_BOOT,
                R.string.confirm_open_on_title, R.string.confirm_open_on_detail);
    }

    private void buildLogs() {
        addSection(R.string.section_logs);
        addHelper(R.string.logs_helper);
        recordSummary = addToggle(R.string.record_title, getString(R.string.record_sum), Ndev.RECORD,
                R.string.confirm_record_on_title, R.string.confirm_record_on_detail)[1];
        addToggle(R.string.mute_shot_title, getString(R.string.mute_shot_sum), Ndev.MUTE_SHOT,
                R.string.confirm_mute_shot_on_title, R.string.confirm_mute_shot_on_detail);
        addAction(R.string.screenshot_title, getString(R.string.screenshot_sum), R.string.save,
                new Runnable() {
                    public void run() {
                        takeScreenshot();
                    }
                });
    }

    private void buildDiagnostics() {
        addSection(R.string.tab_diagnostics);
        addAction(R.string.bundle_title, getString(R.string.bundle_sum), R.string.save, new Runnable() {
            public void run() {
                saveBundle();
            }
        });
        addLink(R.string.system_status, getString(R.string.status_sum), new Runnable() {
            public void run() {
                startActivity(new Intent(MainActivity.this, StatusActivity.class));
            }
        });
        addLink(R.string.services_title, getString(R.string.services_sum), new Runnable() {
            public void run() {
                openInfo(InfoActivity.KIND_SERVICES, R.string.services_title);
            }
        });
        addLink(R.string.storage_title, getString(R.string.storage_sum), new Runnable() {
            public void run() {
                openInfo(InfoActivity.KIND_STORAGE, R.string.storage_title);
            }
        });
        addLink(R.string.network_title, getString(R.string.network_sum), new Runnable() {
            public void run() {
                openInfo(InfoActivity.KIND_NETWORK, R.string.network_title);
            }
        });
        addAction(R.string.selftest_title, getString(R.string.selftest_sum), R.string.run, new Runnable() {
            public void run() {
                askSelftest();
            }
        });
    }

    private void buildPower() {
        addSection(R.string.tab_power);
        addToggle(R.string.stay_awake_title, getString(R.string.stay_awake_sum), Ndev.STAY_AWAKE,
                R.string.confirm_stay_awake_on_title, R.string.confirm_stay_awake_on_detail);
        addAction(R.string.reboot_title, getString(R.string.reboot_sum), R.string.reboot_button,
                new Runnable() {
                    public void run() {
                        askReboot();
                    }
                });
    }

    private void openInfo(String kind, int titleRes) {
        Intent i = new Intent(this, InfoActivity.class);
        i.putExtra(InfoActivity.EXTRA_KIND, kind);
        i.putExtra(InfoActivity.EXTRA_TITLE, getString(titleRes));
        startActivity(i);
    }

    private void addSection(int res) {
        TextView v = new TextView(this);
        v.setText(res);
        v.setTextSize(20);
        v.setTextColor(0xff8aa1a7);
        v.setGravity(Gravity.BOTTOM);
        v.setPadding(dp(22), dp(12), dp(22), dp(10));
        v.setLayoutParams(new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(52)));
        rows.addView(v);
        addDivider();
    }

    private void addHelper(int res) {
        TextView v = new TextView(this);
        v.setText(res);
        v.setTextSize(18);
        v.setTextColor(0xffb6c1c8);
        v.setLineSpacing(0, 1.15f);
        v.setPadding(dp(22), dp(12), dp(22), dp(12));
        v.setBackgroundColor(0xff1a1d1e);
        rows.addView(v, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT));
        addDivider();
    }

    private void addDivider() {
        View v = new View(this);
        v.setBackgroundColor(0xff253034);
        v.setLayoutParams(new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 1));
        rows.addView(v);
    }

    private LinearLayout rowView() {
        LinearLayout r = new LinearLayout(this);
        r.setOrientation(LinearLayout.HORIZONTAL);
        r.setGravity(Gravity.CENTER_VERTICAL);
        r.setMinimumHeight(dp(84));
        r.setPadding(dp(22), dp(12), dp(22), dp(12));
        r.setBackgroundResource(R.drawable.row_bg);
        r.setClickable(true);
        r.setLayoutParams(new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT));
        return r;
    }

    private TextView[] textBox(LinearLayout row, int titleRes, String summary) {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setLayoutParams(new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        TextView t = new TextView(this);
        t.setText(titleRes);
        t.setTextSize(24);
        t.setTextColor(0xffffffff);
        TextView s = new TextView(this);
        s.setText(summary);
        s.setTextSize(19);
        s.setTextColor(0xff8d9a9f);
        s.setLineSpacing(0, 1.15f);
        s.setPadding(0, dp(3), 0, 0);
        box.addView(t);
        box.addView(s);
        row.addView(box);
        return new TextView[]{t, s};
    }

    private TextView[] addToggle(int titleRes, String summary, final String key, final int confirmTitle,
            final int confirmDetail) {
        final LinearLayout row = rowView();
        TextView[] texts = textBox(row, titleRes, summary);
        final CheckView check = new CheckView(this);
        check.setOn(Ndev.on(settings, key));
        LinearLayout.LayoutParams cp = new LinearLayout.LayoutParams(dp(48), dp(48));
        cp.leftMargin = dp(8);
        row.addView(check, cp);
        row.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                requestToggle(key, !Ndev.on(settings, key), check, confirmTitle, confirmDetail);
            }
        });
        rows.addView(row);
        addDivider();
        return texts;
    }

    private void addAction(int titleRes, String summary, int buttonRes, final Runnable action) {
        LinearLayout row = rowView();
        textBox(row, titleRes, summary);
        final TextView btn = button(buttonRes);
        LinearLayout.LayoutParams bp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(46));
        bp.leftMargin = dp(10);
        row.addView(btn, bp);
        View.OnClickListener click = new View.OnClickListener() {
            public void onClick(View v) {
                action.run();
            }
        };
        btn.setOnClickListener(click);
        row.setOnClickListener(click);
        rows.addView(row);
        addDivider();
    }

    private void addLink(int titleRes, String summary, final Runnable action) {
        LinearLayout row = rowView();
        textBox(row, titleRes, summary);
        TextView chev = new TextView(this);
        chev.setText("\u203a");
        chev.setTextSize(30);
        chev.setTextColor(0xff5f6c71);
        chev.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams cp = new LinearLayout.LayoutParams(dp(30), dp(48));
        cp.leftMargin = dp(4);
        row.addView(chev, cp);
        row.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                action.run();
            }
        });
        rows.addView(row);
        addDivider();
    }

    private TextView button(int textRes) {
        TextView b = new TextView(this);
        b.setText(textRes);
        b.setTextSize(19);
        b.setTextColor(0xffb6c1c8);
        b.setBackgroundResource(R.drawable.btn_bg);
        b.setGravity(Gravity.CENTER);
        b.setPadding(dp(18), 0, dp(18), 0);
        b.setMinWidth(dp(96));
        b.setClickable(true);
        return b;
    }

    // ---- setting changes ----

    private void requestToggle(final String key, final boolean want, final CheckView check,
            int confirmTitle, int confirmDetail) {
        if (busy) return;
        if (want && confirmTitle != 0) {
            new AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog)
                    .setTitle("nDev")
                    .setMessage(getString(confirmTitle) + "\n\n" + getString(confirmDetail))
                    .setPositiveButton(R.string.turn_on, new DialogInterface.OnClickListener() {
                        public void onClick(DialogInterface d, int w) {
                            applySetting(key, true, check);
                        }
                    })
                    .setNegativeButton(R.string.cancel, null)
                    .show();
            return;
        }
        applySetting(key, want, check);
    }

    private void applySetting(final String key, final boolean want, final CheckView check) {
        if (busy) return; // Two confirmation dialogs can be open at once.
        settings.put(key, want ? "1" : "0");
        check.setOn(want);
        busy = true;
        final Map<String, String> saved = new LinkedHashMap<String, String>(settings);
        final boolean armWifi = want && Ndev.WIFI.equals(key);
        new Thread(new Runnable() {
            public void run() {
                final boolean ok = Ndev.write(MainActivity.this, saved, armWifi);
                runOnUiThread(new Runnable() {
                    public void run() {
                        busy = false;
                        // The file is the truth: a save can land after its time limit, or be refused.
                        settings = Ndev.read(MainActivity.this);
                        if (!ok) {
                            buildRows();
                            updateRecordSummary();
                            updateWifiSummary();
                            showNote(getString(R.string.save_failed), true);
                        } else {
                            if (!settings.equals(saved)) buildRows(); // e.g. Wi-Fi refused: no stamp.
                            showNote(getString(Ndev.preview() ? R.string.preview : R.string.applied), Ndev.preview());
                            updateRecordSummary();
                            updateWifiSummary();
                        }
                    }
                });
            }
        }).start();
    }

    private void updateWifiSummary() {
        if (wifiSummary == null) return;
        String ip = Ndev.wifiIp(this);
        boolean armed = Ndev.on(settings, Ndev.WIFI) && !Ndev.preview();
        if (armed && new File(Ndev.DIR, "wifi.run").exists()) {
            wifiSummary.setText(R.string.wifi_checking);
        } else if (armed && new File(Ndev.DIR, "wifi.pending").exists()) {
            wifiSummary.setText(ip.length() == 0 ? getString(R.string.wifi_paused)
                    : getString(R.string.wifi_paused_ip, ip));
        } else {
            wifiSummary.setText(ip.length() == 0 ? getString(R.string.wifi_sum)
                    : getString(R.string.wifi_ip, ip));
        }
    }

    private void updateRecordSummary() {
        if (recordSummary == null || settings == null) return;
        if (Ndev.on(settings, Ndev.RECORD)) {
            String state = Ndev.streamState(this);
            String dir = Ndev.streamDir(this);
            if ("recording".equals(state)) {
                String name = dir.length() > 0 ? new File(dir).getName() : "the USB drive";
                recordSummary.setText(getString(R.string.record_recording, name));
                recordSummary.setTextColor(0xff8d9a9f);
            } else if ("low_space".equals(state)) {
                recordSummary.setText(R.string.record_low);
                recordSummary.setTextColor(0xffe9a23b);
            } else {
                recordSummary.setText(R.string.record_waiting);
                recordSummary.setTextColor(0xff8d9a9f);
            }
        } else {
            recordSummary.setText(R.string.record_sum);
            recordSummary.setTextColor(0xff8d9a9f);
        }
    }

    // ---- actions ----

    private void takeScreenshot() {
        showNote(getString(R.string.screenshot_delay), false);
        moveTaskToBack(true);
        h.postDelayed(new Runnable() {
            public void run() {
                captureScreenshot();
            }
        }, 5000);
    }

    private void captureScreenshot() {
        showNote(getString(R.string.screenshot_saving), false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.screenshot(MainActivity.this);
                runOnUiThread(new Runnable() {
                    public void run() {
                        String saved = firstLine(r.out, "saved=");
                        if (r.rc == 0 && saved != null) {
                            showNote(getString(R.string.screenshot_saved, new File(saved).getName()), false);
                        } else {
                            String why = firstLine(r.out, null);
                            showNote(why != null && why.length() > 0 ? why : getString(R.string.screenshot_failed), true);
                        }
                    }
                });
            }
        }).start();
    }

    private void saveBundle() {
        showNote(getString(R.string.bundle_started), false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.bundle(MainActivity.this);
                runOnUiThread(new Runnable() {
                    public void run() {
                        String saved = firstLine(r.out, "saved=");
                        if (r.rc == 0 && saved != null) {
                            showNote(getString(R.string.bundle_saved, new File(saved).getName()), false);
                        } else {
                            String why = firstLine(r.out, null);
                            showNote(why != null && why.length() > 0 ? why : getString(R.string.bundle_failed), true);
                        }
                    }
                });
            }
        }).start();
    }

    private void askSelftest() {
        new AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog)
                .setTitle("nDev")
                .setMessage(getString(R.string.confirm_selftest_title) + "\n\n" + getString(R.string.confirm_selftest_detail))
                .setPositiveButton(R.string.run, new DialogInterface.OnClickListener() {
                    public void onClick(DialogInterface d, int w) {
                        runSelftest();
                    }
                })
                .setNegativeButton(R.string.cancel, null)
                .show();
    }

    private void runSelftest() {
        showNote(getString(R.string.selftest_title) + "\u2026", false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.selftest(MainActivity.this);
                runOnUiThread(new Runnable() {
                    public void run() {
                        if (r.rc == 0) {
                            showNote(getString(R.string.selftest_ok), false);
                        } else {
                            String why = firstLine(r.out, null);
                            showNote(why != null && why.length() > 0 ? why : getString(R.string.selftest_failed), true);
                        }
                        String out = r.out == null ? "" : r.out.trim();
                        if (out.length() == 0) {
                            out = getString(r.rc == 0 ? R.string.selftest_ok : R.string.selftest_failed);
                        }
                        new AlertDialog.Builder(MainActivity.this, android.R.style.Theme_DeviceDefault_Dialog)
                                .setTitle(R.string.selftest_title)
                                .setMessage(out + "\n\nExit code " + r.rc)
                                .setPositiveButton(R.string.ok, null)
                                .show();
                    }
                });
            }
        }).start();
    }

    private void askReboot() {
        new AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog)
                .setTitle("nDev")
                .setMessage(getString(R.string.confirm_reboot_title) + "\n\n" + getString(R.string.confirm_reboot_detail))
                .setPositiveButton(R.string.reboot_button, new DialogInterface.OnClickListener() {
                    public void onClick(DialogInterface d, int w) {
                        runReboot();
                    }
                })
                .setNegativeButton(R.string.cancel, null)
                .show();
    }

    private void runReboot() {
        showNote(getString(R.string.rebooting), false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.reboot(MainActivity.this);
                runOnUiThread(new Runnable() {
                    public void run() {
                        if (r.rc != 0) {
                            String why = firstLine(r.out, null);
                            showNote(why != null && why.length() > 0 ? why : getString(R.string.reboot_failed), true);
                        }
                    }
                });
            }
        }).start();
    }

    // ---- small helpers ----

    private void showNote(String text, boolean bad) {
        noteText.setText(text);
        noteText.setTextColor(bad ? 0xffe9a23b : 0xffb6c1c8);
        noteBar.setVisibility(View.VISIBLE);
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

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }
}

// Copyright 2026 distantsoil
// SPDX-License-Identifier: AGPL-3.0-only
package com.nemesis.ndev;

import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;

/** Read-only Services, Storage or Network details from ndev-tools.sh. */
public class InfoActivity extends SupportActivity {
    static final String EXTRA_KIND = "kind";
    static final String EXTRA_TITLE = "title";
    static final String KIND_SERVICES = "services";
    static final String KIND_STORAGE = "storage";
    static final String KIND_NETWORK = "network";

    private LinearLayout rows;
    private boolean busy;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        String title = getIntent().getStringExtra(EXTRA_TITLE);
        if (title == null || title.length() == 0) title = getString(R.string.app_name);
        setUp(R.layout.activity_status, title);
        rows = (LinearLayout) findViewById(R.id.rows);
    }

    @Override
    protected void onResume() {
        super.onResume();
        load();
    }

    @Override
    void load() {
        if (busy) return;
        final String kind = getIntent().getStringExtra(EXTRA_KIND);
        if (!KIND_SERVICES.equals(kind) && !KIND_STORAGE.equals(kind) && !KIND_NETWORK.equals(kind)) {
            showNote(getString(R.string.info_failed), true, false);
            return;
        }
        busy = true;
        enable(refresh, false);
        rows.removeAllViews();
        showNote(getString(R.string.info_loading), false, false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.tool(InfoActivity.this, kind);
                runOnUiThread(new Runnable() {
                    public void run() {
                        busy = false;
                        enable(refresh, true);
                        if (r.rc != 0 || r.out.trim().length() == 0) {
                            showNote(failure(r, R.string.info_failed), true, true);
                        } else {
                            hideNote();
                            showInfo(kind, r.out);
                        }
                    }
                });
            }
        }).start();
    }

    private void showInfo(String kind, String text) {
        final boolean storage = KIND_STORAGE.equals(kind);
        long maxTotal = 0;
        if (storage) {
            for (String line : text.split("\n")) {
                String t = line.trim();
                if (t.length() == 0 || t.startsWith("#")) continue;
                String[] p = t.split("\\|", -1);
                if (p.length < 4 || "Summary".equals(p[0].trim())) continue;
                long data = parseBytes(p[2]);
                long own = parseBytes(p[3]);
                if (data < 0 || own < 0 || data > Long.MAX_VALUE - own) continue;
                long total = data + own;
                if (total > maxTotal) maxTotal = total;
            }
        }
        boolean legend = false;
        LinearLayout section = null;
        for (String line : text.split("\n")) {
            String t = line.trim();
            if (t.length() == 0) continue;
            if (t.startsWith("#")) {
                section = addSection(rows, t.substring(1));
                continue;
            }
            int bar = t.indexOf('|');
            if (bar <= 0) continue;
            if (section == null) section = addSection(rows, null);
            if (!storage) {
                addRow(section, t.substring(0, bar), t.substring(bar + 1));
                continue;
            }
            String[] p = t.split("\\|", -1);
            if (t.startsWith("Summary|")) {
                if (p.length >= 6) {
                    addStorageSummary(section, p[1], parseBytes(p[2]), parseBytes(p[3]),
                            parseBytes(p[4]), parseBytes(p[5]));
                }
                continue;
            }
            if (!legend) {
                addLegend(section);
                legend = true;
            }
            if (p.length >= 4) {
                long data = parseBytes(p[2]);
                long own = parseBytes(p[3]);
                if (data >= 0 && own >= 0 && data <= Long.MAX_VALUE - own) {
                    addStorageRow(section, p[0], p[1], data, own, maxTotal);
                    continue;
                }
            }
            addRow(section, p[0], p[1]);
        }
    }

    private static long parseBytes(String s) {
        try {
            return Long.parseLong(s.trim());
        } catch (NumberFormatException e) {
            return -1;
        }
    }

    private void addLegend(LinearLayout target) {
        LinearLayout row = linear(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(22), dp(4), dp(22), dp(10));
        addLegendItem(row, accent, R.string.storage_data_label, 0);
        addLegendItem(row, amber, R.string.storage_nemesis_label, dp(18));
        addLegendItem(row, color(R.color.support_free), R.string.storage_free_label, dp(18));
        target.addView(row, fullWidth());
    }

    private void addStorageSummary(LinearLayout target, String value, long usedData, long totalData,
            long usedOwn, long totalOwn) {
        if (usedData < 0 || totalData < 0 || usedOwn < 0 || totalOwn < 0) return;
        if (totalData > Long.MAX_VALUE - totalOwn) return;
        long total = totalData + totalOwn;
        if (total <= 0) return;
        long dataW = Math.min(usedData, total);
        long ownW = Math.min(usedOwn, total - dataW);
        long freeW = total - dataW - ownW;

        LinearLayout box = linear(LinearLayout.VERTICAL);
        box.setPadding(dp(22), dp(8), dp(22), dp(12));
        String label = value.trim();
        if (label.length() > 0) box.addView(text(label, 21, ink, ccnc));
        LinearLayout bar = addBar(box, 16, total);
        addBarSegment(bar, accent, dataW);
        addBarSegment(bar, amber, ownW);
        addBarSegment(bar, color(R.color.support_free), freeW);
        addDivider(target);
        target.addView(box, fullWidth());
    }

    private void addLegendItem(LinearLayout row, int color, int labelRes, int leftMargin) {
        View swatch = new View(this);
        swatch.setBackgroundColor(color);
        LinearLayout.LayoutParams sp = new LinearLayout.LayoutParams(dp(14), dp(14));
        sp.leftMargin = leftMargin;
        row.addView(swatch, sp);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.leftMargin = dp(6);
        row.addView(text(getString(labelRes), 17, sub, false), lp);
    }

    private void addStorageRow(LinearLayout target, String label, String value, long data, long own,
            long maxTotal) {
        LinearLayout box = linear(LinearLayout.VERTICAL);
        box.setPadding(dp(22), dp(8), dp(22), dp(8));
        box.addView(pair(label, value), fullWidth());
        LinearLayout bar = addBar(box, 8, maxTotal);
        addBarSegment(bar, accent, data);
        addBarSegment(bar, amber, own);
        addDivider(target);
        target.addView(box, fullWidth());
    }

    private LinearLayout addBar(LinearLayout box, int heightDp, long total) {
        LinearLayout bar = linear(LinearLayout.HORIZONTAL);
        bar.setBackgroundColor(line);
        bar.setWeightSum((float) total);
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(heightDp));
        p.topMargin = dp(6);
        box.addView(bar, p);
        return bar;
    }

    private void addBarSegment(LinearLayout bar, int color, long bytes) {
        if (bytes <= 0) return;
        View seg = new View(this);
        seg.setBackgroundColor(color);
        bar.addView(seg, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, (float) bytes));
    }
}

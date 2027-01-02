// Copyright 2026 distantsoil
// SPDX-License-Identifier: AGPL-3.0-only
package com.nemesis.ndev;

import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;

import java.io.File;
import java.util.ArrayList;
import java.util.List;

/** Read-only system status, with a button that saves the same lines to a USB drive. */
public class StatusActivity extends SupportActivity {
    private LinearLayout rows;
    private View copyButton;
    private boolean busy;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        setUp(R.layout.activity_status, getString(R.string.status_title));
        rows = (LinearLayout) findViewById(R.id.rows);
        copyButton = findViewById(R.id.btn_copy);
        copyButton.setVisibility(View.VISIBLE);
        copyButton.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                copyStatus();
            }
        });
    }

    @Override
    protected void onResume() {
        super.onResume();
        load();
    }

    private void setBusy(boolean on) {
        busy = on;
        enable(refresh, !on);
        enable(copyButton, !on);
    }

    @Override
    void load() {
        if (busy) return;
        setBusy(true);
        rows.removeAllViews();
        showNote(getString(R.string.status_loading), false, false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.status(StatusActivity.this);
                runOnUiThread(new Runnable() {
                    public void run() {
                        setBusy(false);
                        if (r.rc != 0 || r.out.trim().length() == 0) {
                            showNote(getString(r.timedOut ? R.string.support_timed_out
                                    : R.string.status_failed), true, true);
                        } else {
                            hideNote();
                            showStatus(r.out);
                        }
                    }
                });
            }
        }).start();
    }

    private static class StatusSection {
        String title;
        final List<StatusRow> rows = new ArrayList<StatusRow>();

        int heightDp() {
            return (title == null ? 0 : 52) + rows.size() * 54;
        }
    }

    private static class StatusRow {
        final String label;
        final String value;

        StatusRow(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    private void showStatus(String text) {
        List<StatusSection> sections = new ArrayList<StatusSection>();
        StatusSection current = null;
        for (String line : text.split("\n")) {
            String t = line.trim();
            if (t.length() == 0) continue;
            if (t.startsWith("#")) {
                current = new StatusSection();
                current.title = t.substring(1);
                sections.add(current);
                continue;
            }
            int bar = t.indexOf('|');
            if (bar <= 0) continue;
            if (current == null) {
                current = new StatusSection();
                sections.add(current);
            }
            current.rows.add(new StatusRow(t.substring(0, bar), t.substring(bar + 1)));
        }

        if (wide) {
            LinearLayout cols = linear(LinearLayout.HORIZONTAL);
            LinearLayout left = linear(LinearLayout.VERTICAL);
            LinearLayout right = linear(LinearLayout.VERTICAL);
            cols.addView(left, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
            cols.addView(right, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
            rows.addView(cols, fullWidth());
            int split = balancedSplit(sections);
            for (int i = 0; i < sections.size(); i++) {
                addSectionView(sections.get(i), i < split ? left : right);
            }
        } else {
            for (StatusSection s : sections) {
                addSectionView(s, rows);
            }
        }
    }

    private static int balancedSplit(List<StatusSection> sections) {
        int n = sections.size();
        if (n < 2) return n;
        int total = 0;
        for (StatusSection s : sections) total += s.heightDp();
        int best = 1;
        int bestDiff = Integer.MAX_VALUE;
        int leftHeight = 0;
        for (int k = 1; k < n; k++) {
            leftHeight += sections.get(k - 1).heightDp();
            int diff = Math.abs(total - 2 * leftHeight);
            if (diff < bestDiff) {
                bestDiff = diff;
                best = k;
            }
        }
        return best;
    }

    private void addSectionView(StatusSection section, LinearLayout target) {
        LinearLayout box = addSection(target, section.title);
        for (StatusRow r : section.rows) addRow(box, r.label, r.value);
    }

    private void copyStatus() {
        if (busy) return;
        setBusy(true);
        showNote(getString(R.string.support_status_saving), false, false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.copyStatus(StatusActivity.this);
                runOnUiThread(new Runnable() {
                    public void run() {
                        setBusy(false);
                        String saved = firstLine(r.out, "saved=");
                        if (r.rc == 0 && saved != null) {
                            showNote(getString(R.string.status_saved, new File(saved).getName()), false, false);
                        } else {
                            showNote(failure(r, R.string.status_save_failed), true, false);
                        }
                    }
                });
            }
        }).start();
    }
}

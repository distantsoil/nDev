// Copyright 2026 distantsoil
// SPDX-License-Identifier: AGPL-3.0-only
package com.nemesis.ndev;

import android.graphics.Typeface;
import android.os.Bundle;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import java.util.ArrayList;
import java.util.List;

/** Read-only view of the newest lines of each log, with a button that copies every log to USB. */
public class LogViewerActivity extends SupportActivity {
    private static final int LINES = 200;
    private static final long READ_MS = 30000;
    private static final long COPY_MS = 300000;

    private LinearLayout sources;
    private final List<LinearLayout> items = new ArrayList<LinearLayout>();
    private ScrollView scroll;
    private TextView log;
    private TextView copyButton;
    private String selected;
    /** Counts requests, so a slow answer cannot replace a newer one. */
    private int request;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        setUp(R.layout.activity_logs, getString(R.string.logview_title, LINES));
        sources = (LinearLayout) findViewById(R.id.log_sources);
        scroll = (ScrollView) findViewById(R.id.log_scroll);
        log = (TextView) findViewById(R.id.log_text);
        log.setTypeface(Typeface.MONOSPACE);
        copyButton = (TextView) findViewById(R.id.log_copy);
        copyButton.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                copyLogs();
            }
        });
        ((TextView) findViewById(R.id.log_privacy)).setTextColor(amber);
        if (ccnc) {
            scroll.setBackgroundColor(color(R.color.support_header));
            findViewById(R.id.log_bar).setBackgroundColor(card);
            // Its label is dark, so the touched and focused states must stay light.
            copyButton.setBackground(pressable(accent, color(R.color.support_accent_pressed)));
            copyButton.setTextColor(color(R.color.support_on_accent));
            copyButton.setTypeface(font(true));
        }
        if (!wide) {
            ((LinearLayout) findViewById(R.id.log_body)).setOrientation(LinearLayout.VERTICAL);
            sources.setOrientation(LinearLayout.HORIZONTAL);
            findViewById(R.id.log_sources_scroll).setLayoutParams(fullWidth());
            scroll.setLayoutParams(new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));
        }
        load();
    }

    /** Reads the list of logs, then the selected one. */
    @Override
    void load() {
        final int mine = ++request;
        enable(refresh, false);
        showMessage(getString(R.string.logview_loading), false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.exec("sh " + Ndev.TOOLS + " logs-list", READ_MS);
                runOnUiThread(new Runnable() {
                    public void run() {
                        enable(refresh, true);
                        if (mine != request) return;
                        showSources(r.rc == 0 ? r.out : "");
                        if (items.isEmpty()) {
                            showMessage(failure(r, R.string.logview_failed), true);
                        } else {
                            read(selected);
                        }
                    }
                });
            }
        }).start();
    }

    private void showSources(String text) {
        sources.removeAllViews();
        items.clear();
        boolean found = false;
        for (String l : text.split("\n")) {
            String[] p = l.trim().split("\\|", 3);
            // The id goes into a root command, and a detail can hold a folder name from the USB drive.
            if (p.length < 2 || !p[0].matches("[a-z]+")) continue;
            addSource(p[0], p[1], p.length > 2 ? p[2] : "");
            if (p[0].equals(selected)) found = true;
        }
        if (!found) selected = items.isEmpty() ? null : (String) items.get(0).getTag();
    }

    /** Name and detail, with a slim accent edge that marks the selected log. */
    private void addSource(final String id, String title, String detail) {
        LinearLayout item = linear(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        item.setTag(id);
        item.setFocusable(true);
        item.setMinimumHeight(dp(wide ? 64 : 56));
        item.setContentDescription(detail.length() == 0 ? title : title + ", " + detail);
        item.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                read(id);
            }
        });

        LinearLayout texts = linear(LinearLayout.VERTICAL);
        texts.setPadding(dp(wide ? 16 : 10), dp(6), dp(8), dp(6));
        texts.setGravity(Gravity.CENTER_VERTICAL);
        TextView t = text(title, wide ? 20 : 17, ink, false);
        t.setSingleLine(true);
        t.setEllipsize(TextUtils.TruncateAt.END);
        texts.addView(t, fullWidth());
        TextView d = text(detail, wide ? 16 : 14, sub, false);
        d.setMaxLines(wide ? 2 : 1);
        d.setEllipsize(TextUtils.TruncateAt.END);
        texts.addView(d, fullWidth());

        View edge = new View(this);
        if (wide) {
            item.setGravity(Gravity.CENTER_VERTICAL);
            item.addView(edge, new LinearLayout.LayoutParams(dp(3), ViewGroup.LayoutParams.MATCH_PARENT));
            item.addView(texts, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
            sources.addView(item, fullWidth());
        } else {
            item.addView(texts, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));
            item.addView(edge, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(3)));
            sources.addView(item, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        }
        items.add(item);
    }

    private void markSelected() {
        for (LinearLayout item : items) {
            boolean on = item.getTag().equals(selected);
            item.setSelected(on);
            item.setBackground(pressable(on ? card : 0));
            item.getChildAt(wide ? 0 : 1).setBackgroundColor(on ? accent : 0);
        }
    }

    private void read(final String id) {
        final int mine = ++request;
        selected = id;
        markSelected();
        showMessage(getString(R.string.logview_loading), false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.exec("sh " + Ndev.TOOLS + " logs-read " + id + " " + LINES, READ_MS);
                runOnUiThread(new Runnable() {
                    public void run() {
                        if (mine != request) return;
                        if (r.rc != 0) {
                            showMessage(failure(r, R.string.logview_failed), true);
                        } else if (r.out.trim().length() == 0) {
                            showMessage(getString(R.string.logview_empty), false);
                        } else {
                            showLog(r.out);
                        }
                    }
                });
            }
        }).start();
    }

    private void showMessage(String text, boolean bad) {
        log.setText(text);
        log.setTextColor(bad ? amber : sub);
        scroll.scrollTo(0, 0);
    }

    private void showLog(String text) {
        log.setText(text.replace("\r", ""));
        log.setTextColor(ink);
        // The newest lines are last; the height is known after the next layout.
        scroll.post(new Runnable() {
            public void run() {
                scroll.scrollTo(0, log.getHeight());
            }
        });
    }

    private void copyLogs() {
        enable(copyButton, false);
        copyButton.setText(R.string.logview_copying);
        showNote(getString(R.string.logview_copy_started), false, false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.exec("sh " + Ndev.TOOLS + " logs-copy", COPY_MS);
                runOnUiThread(new Runnable() {
                    public void run() {
                        if (isDestroyed()) return;
                        enable(copyButton, true);
                        copyButton.setText(R.string.logview_copy);
                        String saved = firstLine(r.out, "saved=");
                        if (r.rc == 0 && saved != null) {
                            showNote(getString(R.string.logview_saved, saved), false, false);
                        } else if (r.timedOut) {
                            showNote(getString(R.string.logview_copy_timed_out), true, false);
                        } else {
                            showNote(failure(r, R.string.logview_copy_failed), true, false);
                        }
                    }
                });
            }
        }).start();
    }
}

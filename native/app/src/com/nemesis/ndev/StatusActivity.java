package com.nemesis.ndev;

import android.app.Activity;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.io.File;
import java.util.ArrayList;
import java.util.List;

/** Read-only system status, with a button that saves the same lines to a USB drive. */
public class StatusActivity extends Activity {
    private static final int WIDE_DP = 1000;

    private LinearLayout rows;
    private View noteBar;
    private TextView noteText;
    private TextView copyButton;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        setContentView(R.layout.activity_status);
        rows = (LinearLayout) findViewById(R.id.rows);
        noteBar = findViewById(R.id.note_bar);
        noteText = (TextView) findViewById(R.id.note_text);
        copyButton = (TextView) findViewById(R.id.btn_copy);
        findViewById(R.id.btn_back).setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                finish();
            }
        });
        findViewById(R.id.note_close).setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                noteBar.setVisibility(View.GONE);
            }
        });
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

    private void load() {
        showNote(getString(R.string.status_loading), false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.status(StatusActivity.this);
                runOnUiThread(new Runnable() {
                    public void run() {
                        if (r.rc != 0 || r.out.trim().length() == 0) {
                            showNote(getString(R.string.status_failed), true);
                        } else {
                            noteBar.setVisibility(View.GONE);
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

        rows.removeAllViews();
        if (getResources().getConfiguration().screenWidthDp >= WIDE_DP) {
            LinearLayout cols = new LinearLayout(this);
            cols.setOrientation(LinearLayout.HORIZONTAL);
            LinearLayout left = new LinearLayout(this);
            left.setOrientation(LinearLayout.VERTICAL);
            LinearLayout right = new LinearLayout(this);
            right.setOrientation(LinearLayout.VERTICAL);
            cols.addView(left, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
            cols.addView(right, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
            rows.addView(cols, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT));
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
        if (section.title != null) addSection(target, section.title);
        for (StatusRow r : section.rows) addRow(target, r.label, r.value);
    }

    private void addSection(LinearLayout target, String title) {
        TextView v = new TextView(this);
        v.setText(title);
        v.setTextSize(20);
        v.setTextColor(0xff8aa1a7);
        v.setGravity(Gravity.BOTTOM);
        v.setPadding(dp(22), dp(12), dp(22), dp(10));
        v.setLayoutParams(new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(52)));
        target.addView(v);
        addDivider(target);
    }

    private void addRow(LinearLayout target, String label, String value) {
        LinearLayout r = new LinearLayout(this);
        r.setOrientation(LinearLayout.HORIZONTAL);
        r.setGravity(Gravity.CENTER_VERTICAL);
        r.setMinimumHeight(dp(54));
        r.setPadding(dp(22), dp(8), dp(22), dp(8));
        TextView l = new TextView(this);
        l.setText(label);
        l.setTextSize(20);
        l.setTextColor(0xff8d9a9f);
        l.setLayoutParams(new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 2f));
        TextView v = new TextView(this);
        v.setText(value);
        v.setTextSize(21);
        v.setTextColor(0xffffffff);
        v.setLayoutParams(new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 3f));
        r.addView(l);
        r.addView(v);
        target.addView(r);
        addDivider(target);
    }

    private void addDivider(LinearLayout target) {
        View v = new View(this);
        v.setBackgroundColor(0xff253033);
        v.setLayoutParams(new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 1));
        target.addView(v);
    }

    private void copyStatus() {
        copyButton.setEnabled(false);
        showNote(getString(R.string.status_loading), false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.copyStatus(StatusActivity.this);
                runOnUiThread(new Runnable() {
                    public void run() {
                        copyButton.setEnabled(true);
                        String saved = firstLine(r.out, "saved=");
                        if (r.rc == 0 && saved != null) {
                            showNote(getString(R.string.status_saved, new File(saved).getName()), false);
                        } else {
                            String why = firstLine(r.out, null);
                            showNote(why != null && why.length() > 0 ? why : getString(R.string.status_save_failed), true);
                        }
                    }
                });
            }
        }).start();
    }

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

package com.nemesis.ndev;

import android.app.Activity;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/** Read-only Services, Storage or Network details from ndev-tools.sh. */
public class InfoActivity extends Activity {
    static final String EXTRA_KIND = "kind";
    static final String EXTRA_TITLE = "title";
    static final String KIND_SERVICES = "services";
    static final String KIND_STORAGE = "storage";
    static final String KIND_NETWORK = "network";

    private LinearLayout rows;
    private View noteBar;
    private TextView noteText;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        String title = getIntent().getStringExtra(EXTRA_TITLE);
        if (title == null || title.length() == 0) title = getString(R.string.app_name);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff12181a);

        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setBackgroundResource(R.drawable.header_bg);
        header.setLayoutParams(new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(64)));

        TextView app = new TextView(this);
        app.setText(R.string.app_name);
        app.setTextSize(27);
        app.setTextColor(0xff62797f);
        app.setSingleLine(true);
        app.setGravity(Gravity.CENTER_VERTICAL);
        app.setPadding(dp(22), 0, dp(16), 0);
        header.addView(app, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.MATCH_PARENT));

        TextView back = new TextView(this);
        back.setText("\u2039");
        back.setTextSize(40);
        back.setTextColor(0xffffffff);
        back.setContentDescription(getString(R.string.back));
        back.setGravity(Gravity.CENTER);
        back.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                finish();
            }
        });
        header.addView(back, new LinearLayout.LayoutParams(dp(44), ViewGroup.LayoutParams.MATCH_PARENT));

        TextView titleView = new TextView(this);
        titleView.setText(title);
        titleView.setTextSize(26);
        titleView.setTextColor(0xffffffff);
        titleView.setSingleLine(true);
        titleView.setGravity(Gravity.CENTER_VERTICAL);
        header.addView(titleView, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1f));

        root.addView(header);

        LinearLayout note = new LinearLayout(this);
        note.setOrientation(LinearLayout.HORIZONTAL);
        note.setGravity(Gravity.CENTER_VERTICAL);
        note.setBackgroundColor(0xff1a1d1e);
        note.setVisibility(View.GONE);
        note.setMinimumHeight(dp(48));
        noteBar = note;

        noteText = new TextView(this);
        noteText.setTextSize(19);
        noteText.setTextColor(0xffb6c1c8);
        noteText.setPadding(dp(22), dp(10), 0, dp(10));
        note.addView(noteText, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView close = new TextView(this);
        close.setText("\u2715");
        close.setTextSize(20);
        close.setTextColor(0xff8d9a9f);
        close.setContentDescription(getString(R.string.close));
        close.setGravity(Gravity.CENTER);
        close.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                noteBar.setVisibility(View.GONE);
            }
        });
        note.addView(close, new LinearLayout.LayoutParams(dp(48), dp(48)));
        root.addView(note);

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setVerticalScrollBarEnabled(false);
        root.addView(scroll, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        rows = new LinearLayout(this);
        rows.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(rows, new ScrollView.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT));

        setContentView(root);
        load();
    }

    private void load() {
        final String kind = getIntent().getStringExtra(EXTRA_KIND);
        if (!KIND_SERVICES.equals(kind) && !KIND_STORAGE.equals(kind) && !KIND_NETWORK.equals(kind)) {
            showNote(getString(R.string.info_failed), true);
            return;
        }
        showNote(getString(R.string.info_loading), false);
        new Thread(new Runnable() {
            public void run() {
                final Ndev.Result r = Ndev.tool(InfoActivity.this, kind);
                runOnUiThread(new Runnable() {
                    public void run() {
                        if (r.rc != 0 || r.out.trim().length() == 0) {
                            String why = firstLine(r.out, null);
                            showNote(why != null && why.length() > 0 ? why : getString(R.string.info_failed), true);
                        } else {
                            noteBar.setVisibility(View.GONE);
                            showInfo(kind, r.out);
                        }
                    }
                });
            }
        }).start();
    }

    private void showInfo(String kind, String text) {
        rows.removeAllViews();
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
        for (String line : text.split("\n")) {
            String t = line.trim();
            if (t.length() == 0) continue;
            if (t.startsWith("#")) {
                addSection(t.substring(1));
                continue;
            }
            int bar = t.indexOf('|');
            if (bar <= 0) continue;
            if (!storage) {
                addRow(t.substring(0, bar), t.substring(bar + 1));
                continue;
            }
            if (t.startsWith("Summary|")) {
                String[] p = t.split("\\|", -1);
                if (p.length >= 6) {
                    addStorageSummary(p[1], parseBytes(p[2]), parseBytes(p[3]),
                            parseBytes(p[4]), parseBytes(p[5]));
                }
                continue;
            }
            if (!legend) {
                addLegend();
                legend = true;
            }
            String[] p = t.split("\\|", -1);
            if (p.length >= 4) {
                long data = parseBytes(p[2]);
                long own = parseBytes(p[3]);
                if (data >= 0 && own >= 0 && data <= Long.MAX_VALUE - own) {
                    addStorageRow(p[0], p[1], data, own, maxTotal);
                    continue;
                }
            }
            addRow(p[0], p[1]);
        }
    }

    private void addSection(String title) {
        TextView v = new TextView(this);
        v.setText(title);
        v.setTextSize(20);
        v.setTextColor(0xff8aa1a7);
        v.setGravity(Gravity.BOTTOM);
        v.setPadding(dp(22), dp(12), dp(22), dp(10));
        v.setLayoutParams(new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(52)));
        rows.addView(v);
        addDivider();
    }

    private void addRow(String label, String value) {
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
        rows.addView(r);
        addDivider();
    }

    private static long parseBytes(String s) {
        try {
            return Long.parseLong(s.trim());
        } catch (NumberFormatException e) {
            return -1;
        }
    }

    private void addLegend() {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(22), dp(4), dp(22), dp(10));
        addLegendItem(row, 0xff85deed, R.string.storage_data_label, 0);
        addLegendItem(row, 0xffe9a23b, R.string.storage_nemesis_label, dp(18));
        addLegendItem(row, 0xff3a464a, R.string.storage_free_label, dp(18));
        rows.addView(row);
    }

    private void addStorageSummary(String value, long usedData, long totalData,
            long usedOwn, long totalOwn) {
        if (usedData < 0 || totalData < 0 || usedOwn < 0 || totalOwn < 0) return;
        if (totalData > Long.MAX_VALUE - totalOwn) return;
        long total = totalData + totalOwn;
        if (total <= 0) return;
        long dataW = Math.min(usedData, total);
        long ownW = Math.min(usedOwn, total - dataW);
        long freeW = total - dataW - ownW;

        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(dp(22), dp(8), dp(22), dp(12));
        String label = value == null ? "" : value.trim();
        if (label.length() > 0) {
            TextView v = new TextView(this);
            v.setText(label);
            v.setTextSize(21);
            v.setTextColor(0xffffffff);
            box.addView(v);
        }
        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setBackgroundColor(0xff253033);
        LinearLayout.LayoutParams bp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(16));
        bp.topMargin = dp(6);
        box.addView(bar, bp);
        bar.setWeightSum((float) total);
        if (dataW > 0) addBarSegment(bar, 0xff85deed, dataW);
        if (ownW > 0) addBarSegment(bar, 0xffe9a23b, ownW);
        if (freeW > 0) addBarSegment(bar, 0xff3a464a, freeW);
        rows.addView(box);
        addDivider();
    }

    private void addLegendItem(LinearLayout row, int color, int labelRes, int leftMargin) {
        View swatch = new View(this);
        swatch.setBackgroundColor(color);
        LinearLayout.LayoutParams sp = new LinearLayout.LayoutParams(dp(14), dp(14));
        sp.leftMargin = leftMargin;
        row.addView(swatch, sp);
        TextView label = new TextView(this);
        label.setText(labelRes);
        label.setTextSize(17);
        label.setTextColor(0xff8d9a9f);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.leftMargin = dp(6);
        row.addView(label, lp);
    }

    private void addStorageRow(String label, String value, long data, long own, long maxTotal) {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(dp(22), dp(8), dp(22), dp(8));

        LinearLayout r = new LinearLayout(this);
        r.setOrientation(LinearLayout.HORIZONTAL);
        r.setGravity(Gravity.CENTER_VERTICAL);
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
        box.addView(r);

        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setBackgroundColor(0xff253033);
        LinearLayout.LayoutParams bp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(8));
        bp.topMargin = dp(6);
        box.addView(bar, bp);
        if (maxTotal > 0) {
            bar.setWeightSum((float) maxTotal);
            if (data > 0) addBarSegment(bar, 0xff85deed, data);
            if (own > 0) addBarSegment(bar, 0xffe9a23b, own);
        }

        rows.addView(box);
        addDivider();
    }

    private void addBarSegment(LinearLayout bar, int color, long bytes) {
        View seg = new View(this);
        seg.setBackgroundColor(color);
        bar.addView(seg, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, (float) bytes));
    }

    private void addDivider() {
        View v = new View(this);
        v.setBackgroundColor(0xff253033);
        v.setLayoutParams(new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 1));
        rows.addView(v);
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

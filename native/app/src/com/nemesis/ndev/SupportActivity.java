// Copyright 2026 distantsoil
// SPDX-License-Identifier: AGPL-3.0-only
package com.nemesis.ndev;

import android.app.Activity;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Style, header, message bar and rows shared by the Logs, About, Status and Info screens. */
abstract class SupportActivity extends Activity {
    private static final int WIDE_DP = 1000;

    boolean ccnc;
    boolean wide;
    int card;
    int line;
    int ink;
    int sub;
    int accent;
    int amber;
    View refresh;

    private View noteBar;
    private TextView noteText;
    private View noteRetry;

    /** Refresh and Retry. */
    void load() {}

    void setUp(int layout, CharSequence title) {
        ccnc = Ndev.on(Ndev.read(this), "ccnc_style");
        wide = getResources().getConfiguration().screenWidthDp >= WIDE_DP;
        card = color(ccnc ? R.color.support_card : R.color.card);
        line = color(ccnc ? R.color.support_line : R.color.line);
        ink = color(R.color.ink);
        sub = color(ccnc ? R.color.support_sub : R.color.sub);
        accent = color(ccnc ? R.color.support_accent : R.color.acc);
        amber = color(ccnc ? R.color.support_amber : R.color.amber);

        setContentView(layout);
        View root = findViewById(R.id.root);
        refresh = findViewById(R.id.btn_refresh);
        noteBar = findViewById(R.id.note_bar);
        ((TextView) findViewById(R.id.header_title)).setText(title);
        View back = findViewById(R.id.btn_back);
        back.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                finish();
            }
        });
        View.OnClickListener reload = new View.OnClickListener() {
            public void onClick(View v) {
                load();
            }
        };
        refresh.setOnClickListener(reload);
        if (ccnc) {
            applyFont(root);
            root.setBackgroundColor(color(R.color.support_bg));
            findViewById(R.id.header).setBackgroundColor(color(R.color.support_header));
            ((TextView) findViewById(R.id.brand)).setTextColor(accent);
            back.setBackground(pressable(0));
            styleButton(refresh);
            styleButton(findViewById(R.id.btn_copy));
        }
        if (noteBar == null) return;

        noteText = (TextView) findViewById(R.id.note_text);
        noteRetry = findViewById(R.id.note_retry);
        noteRetry.setOnClickListener(reload);
        View close = findViewById(R.id.note_close);
        close.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                hideNote();
            }
        });
        if (ccnc) {
            noteBar.setBackgroundColor(card);
            styleButton(noteRetry);
            close.setBackground(pressable(0));
        }
    }

    // ---- style ----

    int color(int res) {
        return getResources().getColor(res);
    }

    int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    Typeface font(boolean bold) {
        return AppStyle.font(this, ccnc, bold);
    }

    private void applyFont(View v) {
        if (v instanceof TextView) {
            Typeface t = ((TextView) v).getTypeface();
            ((TextView) v).setTypeface(font(t != null && t.isBold()));
        } else if (v instanceof ViewGroup) {
            ViewGroup g = (ViewGroup) v;
            for (int i = 0; i < g.getChildCount(); i++) applyFont(g.getChildAt(i));
        }
    }

    /** A flat, squared surface. */
    GradientDrawable box(int color) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(color);
        d.setCornerRadius(dp(5));
        return d;
    }

    /** A surface that lightens while it is touched or focused. */
    Drawable pressable(int color) {
        return pressable(color, color(ccnc ? R.color.support_pressed : R.color.btn1));
    }

    Drawable pressable(int color, int hot) {
        StateListDrawable d = new StateListDrawable();
        d.addState(new int[]{android.R.attr.state_pressed}, box(hot));
        d.addState(new int[]{android.R.attr.state_focused}, box(hot));
        d.addState(new int[0], box(color));
        return d;
    }

    private void styleButton(View v) {
        v.setBackground(pressable(color(R.color.support_button)));
    }

    static void enable(View v, boolean on) {
        v.setEnabled(on);
        v.setAlpha(on ? 1f : 0.45f);
    }

    // ---- rows ----

    TextView text(CharSequence s, int sp, int color, boolean bold) {
        TextView v = new TextView(this);
        v.setText(s);
        v.setTextSize(sp);
        v.setTextColor(color);
        v.setTypeface(font(bold));
        return v;
    }

    LinearLayout linear(int orientation) {
        LinearLayout l = new LinearLayout(this);
        l.setOrientation(orientation);
        return l;
    }

    static LinearLayout.LayoutParams fullWidth() {
        return new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT);
    }

    /** Starts a section and returns the view its rows go in: a flat card in ccNC style. */
    LinearLayout addSection(LinearLayout target, String title) {
        LinearLayout section = target;
        if (ccnc) {
            section = linear(LinearLayout.VERTICAL);
            section.setBackground(box(card));
            LinearLayout.LayoutParams p = fullWidth();
            p.setMargins(dp(6), dp(6), dp(6), dp(6));
            target.addView(section, p);
        }
        if (title != null) {
            addDivider(section);
            TextView v = text(title, 20, ccnc ? sub : color(R.color.sh), ccnc);
            v.setGravity(Gravity.BOTTOM);
            v.setMinHeight(dp(52));
            v.setPadding(dp(22), dp(12), dp(22), dp(10));
            section.addView(v, fullWidth());
        }
        return section;
    }

    void addRow(LinearLayout target, String label, String value) {
        LinearLayout r = pair(label, value);
        r.setMinimumHeight(dp(54));
        r.setPadding(dp(22), dp(8), dp(22), dp(8));
        addDivider(target);
        target.addView(r, fullWidth());
    }

    LinearLayout pair(String label, String value) {
        LinearLayout r = linear(LinearLayout.HORIZONTAL);
        r.setGravity(Gravity.CENTER_VERTICAL);
        TextView l = text(label, 20, sub, false);
        l.setPadding(0, 0, dp(12), 0);
        r.addView(l, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 2f));
        r.addView(text(value, 21, ink, false),
                new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 3f));
        return r;
    }

    /** A hairline above the next row; the first row of a card needs none. */
    void addDivider(LinearLayout target) {
        if (target.getChildCount() == 0) return;
        View v = new View(this);
        v.setBackgroundColor(line);
        target.addView(v, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 1));
    }

    // ---- messages ----

    void showNote(String text, boolean bad, boolean retry) {
        noteText.setText(text);
        noteText.setTextColor(bad ? amber : ink);
        noteRetry.setVisibility(retry ? View.VISIBLE : View.GONE);
        noteBar.setVisibility(View.VISIBLE);
    }

    void hideNote() {
        noteBar.setVisibility(View.GONE);
    }

    /** The command's own message, or the best explanation when it gave none. */
    String failure(Ndev.Result r, int fallback) {
        if (r.timedOut) return getString(R.string.support_timed_out);
        String why = firstLine(r.out, null);
        if (why != null) return why;
        return getString(Ndev.preview() ? R.string.preview_status : fallback);
    }

    static String firstLine(String text, String prefix) {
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

// Copyright 2026 distantsoil
// SPDX-License-Identifier: AGPL-3.0-only
package com.nemesis.ndev;

import android.content.Context;
import android.content.res.ColorStateList;
import android.content.res.Resources;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.view.Gravity;
import android.widget.TextView;

/** Colors, fonts and surfaces for the two layout styles: flat ccNC (Roboto) and Standard. */
final class AppStyle {
    // Android 4.4 never frees a font loaded from assets, so each is loaded once for all screens.
    private static Typeface robotoRegular;
    private static Typeface robotoBold;
    private static final Typeface SANS = Typeface.create("sans-serif", Typeface.NORMAL);
    private static final Typeface SANS_BOLD = Typeface.create("sans-serif", Typeface.BOLD);

    final boolean cc;
    final int bg, header, card, press, line, ink, sub, acc, onAcc, warn;
    final Typeface regular, bold;
    private final Context context;
    private final float density;

    AppStyle(Context c, boolean cc) {
        this.cc = cc;
        context = c;
        Resources r = c.getResources();
        density = r.getDisplayMetrics().density;
        bg = r.getColor(cc ? R.color.cc_bg : R.color.bg);
        header = r.getColor(cc ? R.color.cc_header : R.color.bg2);
        card = r.getColor(cc ? R.color.cc_card : R.color.card);
        press = r.getColor(cc ? R.color.cc_press : R.color.press);
        line = r.getColor(cc ? R.color.cc_line : R.color.pbd);
        ink = r.getColor(R.color.ink);
        sub = r.getColor(cc ? R.color.cc_sub : R.color.sub);
        acc = r.getColor(cc ? R.color.cc_acc : R.color.acc);
        onAcc = r.getColor(R.color.on_acc);
        warn = r.getColor(cc ? R.color.cc_warn : R.color.amber);
        regular = font(c, cc, false);
        bold = font(c, cc, true);
    }

    static Typeface font(Context c, boolean cc, boolean bold) {
        if (!cc) return bold ? SANS_BOLD : SANS;
        if (robotoRegular == null) robotoRegular = roboto(c, "Regular", SANS);
        if (robotoBold == null) robotoBold = roboto(c, "Bold", SANS_BOLD);
        return bold ? robotoBold : robotoRegular;
    }

    private static Typeface roboto(Context c, String name, Typeface fallback) {
        try {
            return Typeface.createFromAsset(c.getAssets(), "fonts/Roboto-" + name + ".ttf");
        } catch (RuntimeException e) {
            return fallback;
        }
    }

    int dp(float v) {
        return Math.round(v * density);
    }

    TextView text(CharSequence s, float sp, int color, boolean strong) {
        TextView v = new TextView(context);
        v.setText(s);
        v.setTextSize(sp);
        v.setTextColor(color);
        v.setTypeface(strong ? bold : regular);
        return v;
    }

    /** A button look. primary is always filled; otherwise it fills while selected. */
    TextView button(CharSequence s, boolean primary) {
        TextView v = text(s, 17, primary ? onAcc : ink, primary);
        if (!primary) {
            v.setTextColor(new ColorStateList(new int[][]{{android.R.attr.state_selected}, {}},
                    new int[]{onAcc, ink}));
        }
        v.setGravity(Gravity.CENTER);
        v.setSingleLine(true);
        v.setPadding(dp(14), 0, dp(14), 0);
        v.setMinWidth(dp(72));
        v.setMinHeight(dp(48));
        int radius = cc ? 5 : 8;
        StateListDrawable d = new StateListDrawable();
        // Filled: the text is dark, so every state keeps a light fill. 0 ends a state list early,
        // which makes these match a primary button whether or not it is selected.
        int filled = primary ? 0 : android.R.attr.state_selected;
        int accPress = lighter(acc);
        d.addState(new int[]{android.R.attr.state_pressed, filled}, box(accPress, accPress, 0, 0, radius));
        d.addState(new int[]{android.R.attr.state_focused, filled}, box(acc, acc, ink, 2, radius));
        d.addState(new int[]{filled}, box(acc, acc, 0, 0, radius));
        if (!primary) {
            d.addState(new int[]{android.R.attr.state_pressed}, box(line, line, 0, 0, radius));
            d.addState(new int[]{android.R.attr.state_focused}, box(press, press, acc, 2, radius));
            Resources r = context.getResources();
            d.addState(new int[0], cc ? box(press, press, 0, 0, radius)
                    : box(r.getColor(R.color.btn1), r.getColor(R.color.btn2), line, 1, radius));
        }
        v.setBackground(d);
        return v;
    }

    /** A card; fill false leaves it clear until it is pressed or focused. */
    Drawable card(boolean fill) {
        int radius = cc ? 5 : 12;
        StateListDrawable d = new StateListDrawable();
        d.addState(new int[]{android.R.attr.state_pressed}, box(press, press, 0, 0, radius));
        d.addState(new int[]{android.R.attr.state_focused}, box(press, press, acc, 2, radius));
        d.addState(new int[0], fill ? box(card, card, line, cc ? 0 : 1, radius) : box(0, 0, 0, 0, radius));
        return d;
    }

    /** Halfway to white. */
    private static int lighter(int color) {
        return Color.rgb((Color.red(color) + 255) / 2, (Color.green(color) + 255) / 2,
                (Color.blue(color) + 255) / 2);
    }

    private Drawable box(int top, int bottom, int stroke, int strokeDp, int radiusDp) {
        GradientDrawable d = new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
                new int[]{top, bottom});
        d.setCornerRadius(dp(radiusDp));
        if (strokeDp > 0) d.setStroke(dp(strokeDp), stroke);
        return d;
    }
}

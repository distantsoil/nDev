// Copyright 2026 distantsoil
// SPDX-License-Identifier: AGPL-3.0-only
package com.nemesis.ndev;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.view.View;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.CheckBox;

/** On/off mark: a squared switch in the ccNC style, a ticked box in Standard. No bitmaps needed. */
final class CheckView extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF rect = new RectF();
    private final Path tick = new Path();
    private final AppStyle style;
    private boolean on;

    CheckView(Context c, AppStyle style) {
        super(c);
        this.style = style;
    }

    void setOn(boolean value) {
        if (on == value) return;
        on = value;
        invalidate();
    }

    /** The whole row is the touch and focus target, so the row reports the checked state. */
    void describe(View row) {
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        row.setAccessibilityDelegate(new AccessibilityDelegate() {
            @Override
            public void onInitializeAccessibilityNodeInfo(View host, AccessibilityNodeInfo info) {
                super.onInitializeAccessibilityNodeInfo(host, info);
                info.setClassName(CheckBox.class.getName());
                info.setCheckable(true);
                info.setChecked(on);
            }

            @Override
            public void onInitializeAccessibilityEvent(View host, AccessibilityEvent event) {
                super.onInitializeAccessibilityEvent(host, event);
                event.setClassName(CheckBox.class.getName());
                event.setChecked(on);
            }
        });
    }

    @Override
    protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
        setMeasuredDimension(resolveSize(style.dp(56), widthMeasureSpec),
                resolveSize(style.dp(48), heightMeasureSpec));
    }

    @Override
    protected void onDraw(Canvas canvas) {
        if (style.cc) drawSwitch(canvas);
        else drawBox(canvas);
    }

    private void drawSwitch(Canvas canvas) {
        float w = style.dp(50), h = style.dp(28), gap = style.dp(4);
        float l = (getWidth() - w) / 2f, t = (getHeight() - h) / 2f;
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(on ? style.acc : style.line);
        rect.set(l, t, l + w, t + h);
        canvas.drawRoundRect(rect, style.dp(5), style.dp(5), paint);
        float knob = h - 2 * gap;
        float x = on ? l + w - gap - knob : l + gap;
        paint.setColor(on ? style.onAcc : style.sub);
        rect.set(x, t + gap, x + knob, t + gap + knob);
        canvas.drawRoundRect(rect, style.dp(3), style.dp(3), paint);
    }

    private void drawBox(Canvas canvas) {
        float box = style.dp(30);
        float l = (getWidth() - box) / 2f, t = (getHeight() - box) / 2f;
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(style.dp(2));
        paint.setColor(on ? style.acc : style.sub);
        rect.set(l, t, l + box, t + box);
        canvas.drawRoundRect(rect, style.dp(5), style.dp(5), paint);
        if (!on) return;
        tick.reset();
        tick.moveTo(l + style.dp(7), t + style.dp(15));
        tick.lineTo(l + style.dp(13), t + style.dp(21));
        tick.lineTo(l + style.dp(23), t + style.dp(9));
        paint.setStrokeWidth(style.dp(2.6f));
        paint.setStrokeCap(Paint.Cap.ROUND);
        paint.setStrokeJoin(Paint.Join.ROUND);
        canvas.drawPath(tick, paint);
    }
}

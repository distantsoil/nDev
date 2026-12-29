package com.nemesis.ndev;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.util.AttributeSet;
import android.view.View;

/** The new-UI square checkbox with a tick, drawn so no bitmap assets are needed. */
final class CheckView extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private boolean on;

    CheckView(Context c) {
        super(c);
    }

    CheckView(Context c, AttributeSet a) {
        super(c, a);
    }

    void setOn(boolean value) {
        if (on == value) return;
        on = value;
        invalidate();
    }

    @Override
    protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
        int d = dp(48);
        setMeasuredDimension(resolveSize(d, widthMeasureSpec), resolveSize(d, heightMeasureSpec));
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        float w = getWidth(), h = getHeight();
        float box = dp(30);
        float l = (w - box) / 2f, t = (h - box) / 2f;
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(dp(2));
        paint.setColor(on ? 0xff85deed : 0xff617177);
        canvas.drawRoundRect(new RectF(l, t, l + box, t + box), dp(5), dp(5), paint);
        if (on) {
            Path p = new Path();
            p.moveTo(l + dp(7), t + dp(15));
            p.lineTo(l + dp(13), t + dp(21));
            p.lineTo(l + dp(23), t + dp(9));
            paint.setStrokeWidth(2.6f * getResources().getDisplayMetrics().density);
            paint.setStrokeCap(Paint.Cap.ROUND);
            paint.setStrokeJoin(Paint.Join.ROUND);
            paint.setColor(0xff85deed);
            canvas.drawPath(p, paint);
        }
    }
}

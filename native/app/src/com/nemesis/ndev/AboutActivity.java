// Copyright 2026 distantsoil
// SPDX-License-Identifier: AGPL-3.0-only
package com.nemesis.ndev;

import android.content.pm.PackageManager;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/** What nDev is, what it needs, and sponsor links as QR codes. Nothing here uses the network. */
public class AboutActivity extends SupportActivity {
    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        setUp(R.layout.activity_about, getString(R.string.aboutpage_title));
        refresh.setVisibility(View.GONE);

        LinearLayout info = (LinearLayout) findViewById(R.id.about_info);
        LinearLayout sponsor = (LinearLayout) findViewById(R.id.about_sponsor);
        info.setBackground(box(card));
        sponsor.setBackground(box(card));
        if (!wide) {
            ((LinearLayout) findViewById(R.id.about_body)).setOrientation(LinearLayout.VERTICAL);
            info.setLayoutParams(fullWidth());
            LinearLayout.LayoutParams p = fullWidth();
            p.topMargin = dp(12);
            sponsor.setLayoutParams(p);
        }

        TextView version = (TextView) findViewById(R.id.about_version);
        version.setText(getString(R.string.aboutpage_version, versionName()));
        version.setTextColor(sub);
        ((TextView) findViewById(R.id.about_scan)).setTextColor(sub);

        addDetail(info, R.string.aboutpage_package_label, R.string.aboutpage_package);
        addDetail(info, R.string.aboutpage_author_label, R.string.aboutpage_author);
        addDetail(info, R.string.aboutpage_license_label, R.string.aboutpage_license);
        addDetail(info, R.string.aboutpage_source_label, R.string.aboutpage_source);
        addDetail(info, R.string.aboutpage_requires_label, R.string.aboutpage_requires);

        LinearLayout cards = (LinearLayout) findViewById(R.id.about_cards);
        addCard(cards, R.drawable.qr_github_sponsors, R.string.aboutpage_github, R.string.aboutpage_github_url);
        addCard(cards, R.drawable.qr_kofi, R.string.aboutpage_kofi, R.string.aboutpage_kofi_url);
        addCard(cards, R.drawable.qr_stripe, R.string.aboutpage_stripe, R.string.aboutpage_stripe_url);
    }

    private String versionName() {
        try {
            return getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
        } catch (PackageManager.NameNotFoundException e) {
            return "?";
        }
    }

    private void addDetail(LinearLayout target, int labelRes, int valueRes) {
        LinearLayout r = linear(LinearLayout.HORIZONTAL);
        r.setPadding(0, dp(5), 0, dp(5));
        r.addView(text(getString(labelRes), 17, sub, false),
                new LinearLayout.LayoutParams(dp(96), ViewGroup.LayoutParams.WRAP_CONTENT));
        r.addView(text(getString(valueRes), 17, ink, false),
                new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        target.addView(r, fullWidth());
    }

    /** The QR images include their own white quiet zone. */
    private void addCard(LinearLayout target, int image, int nameRes, int urlRes) {
        String name = getString(nameRes);
        LinearLayout c = linear(LinearLayout.VERTICAL);
        c.setGravity(Gravity.CENTER_HORIZONTAL);
        c.addView(text(name, 19, ink, true), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        ImageView qr = new ImageView(this);
        qr.setImageResource(image);
        qr.setContentDescription(getString(R.string.aboutpage_qr, name));
        LinearLayout.LayoutParams q = new LinearLayout.LayoutParams(dp(176), dp(176));
        q.setMargins(0, dp(6), 0, dp(6));
        c.addView(qr, q);

        TextView url = text(getString(urlRes), 15, sub, false);
        url.setGravity(Gravity.CENTER_HORIZONTAL);
        c.addView(url, fullWidth());
        target.addView(c, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
    }
}

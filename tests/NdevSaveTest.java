// Copyright 2026 distantsoil
// SPDX-License-Identifier: AGPL-3.0-only
package com.nemesis.ndev;

import java.util.Map;

/** Prints the root save commands the app sends, one per line, for tests/test_wifi_boot.sh. */
public final class NdevSaveTest {
    public static void main(String[] args) {
        Map<String, String> m = Ndev.defaults();
        m.put(Ndev.WIFI, "1");
        m.put(Ndev.RECORD_CAP_MB, "2048"); // the longest values, for the command size check
        m.put(Ndev.RECORD_CAP_MIN, "60");
        System.out.println(Ndev.saveCommand(m, false)); // another switch saved while Wi-Fi shows on
        System.out.println(Ndev.saveCommand(m, true));  // the confirmed Wi-Fi switch
        m.put(Ndev.WIFI, "0");
        System.out.println(Ndev.saveCommand(m, false)); // Wi-Fi switched off
    }
}

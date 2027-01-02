# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
PYTHON ?= python3

.PHONY: all app package test clean

all: package

app:
	bash native/app/build.sh

package: app
	$(PYTHON) tools/make_package.py . -o dist/ndev.zip

test:
	$(PYTHON) tests/test_package.py
	bash tests/test_auto_open.sh
	sh tests/test_service_fixes.sh
	sh tests/test_wifi_boot.sh
	sh tests/test_ndev_tools.sh
	sh tests/test_hotkey.sh

clean:
	rm -rf native/app/out app/nDev.apk bin/wifi-boot.jar dist/ndev.zip

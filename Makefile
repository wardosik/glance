export PATH := $(HOME)/.blood/bin:$(HOME)/.cargo/bin:$(PATH)
export MACOSX_DEPLOYMENT_TARGET := 15.0
export RUSTUP_TOOLCHAIN ?= stable
APP := build/Glance.app
BIN := $(APP)/Contents/MacOS/Glance
RES := $(APP)/Contents/Resources

.PHONY: all check test test-overlay test-site clean zip run
all: $(APP)/Contents/_CodeSignature/CodeResources

.deps/ready: scripts/deps.sh scripts/native.sh scripts/models.py scripts/models.sha256
	bash scripts/deps.sh
	touch $@

build/libglancemt.a: .deps/ready scripts/archive.sh mac/Translate.cc
	bash scripts/archive.sh

$(BIN): build/libglancemt.a package.blood $(wildcard src/*.blood mac/*.h mac/*.m)
	@mkdir -p $(@D)
	blood build --release -o $@

build/Glance.icns: site/glance.svg scripts/icon.swift
	mkdir -p build
	swift scripts/icon.swift
	iconutil -c icns build/Glance.iconset

$(APP)/Contents/_CodeSignature/CodeResources: $(BIN) mac/Info.plist build/Glance.icns scripts/licenses.sh THIRD_PARTY.md assets/Silero-LICENSE.txt assets/languages.json LICENSE Makefile
	mkdir -p $(RES)
	rm -f $(RES)/*.tzf
	rm -rf $(RES)/opus
	cp mac/Info.plist $(APP)/Contents/
	cp build/Glance.icns assets/languages.json .deps/models/silero_vad.onnx .deps/models/tinylid.bin $(RES)/
	bash scripts/licenses.sh
	codesign --force --sign - --timestamp=none $(APP)
	codesign --verify --deep --strict $(APP)

check: build/libglancemt.a
	blood check
	blood lint
	plutil -lint mac/Info.plist
	clang -Wall -Werror -fobjc-arc -I.deps/tinyasr/include -fsyntax-only mac/*.m

test: check all
	blood test
	bash tests/smoke.sh

test-overlay: all
	clang -Wall -Werror -fobjc-arc -DGLANCE_TEST -Imac tests/overlay.m mac/LocalModel.m mac/Languages.m -lz -framework ApplicationServices -framework AppKit -framework Carbon -framework QuartzCore -framework CoreGraphics -o build/overlay-test
	build/overlay-test

test-site:
	uv run --no-project --with playwright python tests/site.py

run: all
	open $(APP)

zip: test
	ditto -c -k --keepParent --noextattr --noqtn $(APP) build/Glance.zip
	cd build && shasum -a 256 Glance.zip > Glance.zip.sha256

clean:
	rm -rf build

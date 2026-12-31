export PATH := $(HOME)/.blood/bin:$(HOME)/.cargo/bin:$(PATH)
export MACOSX_DEPLOYMENT_TARGET := 15.0
export RUSTUP_TOOLCHAIN ?= stable
APP := build/Glance.app
BIN := $(APP)/Contents/MacOS/Glance
RES := $(APP)/Contents/Resources

.PHONY: all check test test-overlay test-site clean zip run
all: $(APP)/Contents/_CodeSignature/CodeResources

.deps/ready: scripts/first-draft.patch scripts/deps.sh scripts/native.sh
	bash scripts/deps.sh
	touch $@

build/libglancemt.a: .deps/ready scripts/archive.sh mac/Translate.cc
	bash scripts/archive.sh

$(BIN): build/libglancemt.a package.blood $(wildcard src/*.blood mac/*.h mac/*.m)
	@mkdir -p $(@D)
	blood build --release -o $@
	strip -x $@

build/Glance.icns: site/glance.svg scripts/icon.swift
	mkdir -p build
	swift scripts/icon.swift
	iconutil -c icns build/Glance.iconset

$(APP)/Contents/_CodeSignature/CodeResources: $(BIN) mac/Info.plist build/Glance.icns scripts/licenses.sh THIRD_PARTY.md assets/Silero-LICENSE.txt assets/languages.json LICENSE Makefile
	mkdir -p $(RES)
	rm -f $(RES)/*.tzf $(RES)/tinylid.bin $(RES)/silero_vad.onnx
	rm -rf $(RES)/opus
	cp mac/Info.plist $(APP)/Contents/
	cp build/Glance.icns assets/languages.json $(RES)/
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
	clang -Wall -Werror -fobjc-arc -DGLANCE_TEST -framework AVFoundation -Imac tests/overlay.m mac/Insertion.m mac/History.m mac/Workspace.m -lsqlite3 -framework Security mac/Dictionary.m mac/LocalModel.m mac/Languages.m -lz -framework ApplicationServices -framework AppKit -framework Carbon -framework QuartzCore -framework CoreGraphics -o build/overlay-test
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

.PHONY: test-workspace
test-workspace:
	mkdir -p build
	clang -Wall -Werror -fobjc-arc -Imac tests/workspace.m mac/LocalModel.m -lsqlite3 -framework Security -framework AppKit -framework QuartzCore -o build/workspace-test
	build/workspace-test

.PHONY: test-insert
test-insert:
	mkdir -p build/editor-profile
	clang -Wall -Werror -fobjc-arc -Imac tests/insert.m mac/Insertion.m -framework AppKit -framework ApplicationServices -o build/insert-test
	swift tests/native-editor.swift
	"$(ELECTRON)" tests/editor.cjs

# Opt-in only. Opens the default mic and the system process tap briefly.
.PHONY: test-voice
test-voice:
	mkdir -p build
	clang -Wall -Werror -fobjc-arc -Imac tests/voice.m -framework AVFoundation -framework AVFAudio -framework CoreAudio -framework AppKit -o build/voice-test
	build/voice-test $(VOICE_ARGS)

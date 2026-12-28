APP_NAME    = Deskterm
VERSION     = 2.2.0
BUILD       = 5
BUILD_DIR   = .build/release
APP_DIR     = build/$(APP_NAME).app

# `swift test` needs to be told where swift-testing lives when only the
# Command Line Tools are installed (no Xcode). Harmless with Xcode too.
CLT_DEV     = /Library/Developer/CommandLineTools/Library/Developer
TEST_FLAGS  = -Xswiftc -F -Xswiftc $(CLT_DEV)/Frameworks \
              -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing \
              -Xlinker -F -Xlinker $(CLT_DEV)/Frameworks \
              -Xlinker -rpath -Xlinker $(CLT_DEV)/Frameworks \
              -Xlinker -rpath -Xlinker $(CLT_DEV)/usr/lib

.PHONY: all build test icon app install run selftest zip clean

all: app

## Compile the app (release).
build:
	swift build -c release

## Run the unit tests (grid, idle timer, rain model).
test:
	swift test $(TEST_FLAGS)

## Build the .icns from the iconset (uses macOS's iconutil).
icon: build/AppIcon.icns

build/AppIcon.icns: design/AppIcon.iconset
	@mkdir -p build
	iconutil -c icns design/AppIcon.iconset -o build/AppIcon.icns

## Regenerate the iconset from scripts/make_icon.swift.
design/AppIcon.iconset: scripts/make_icon.swift
	swift scripts/make_icon.swift design/AppIcon.iconset
	@touch design/AppIcon.iconset

## Assemble a signed (ad-hoc) .app bundle.
app: build icon
	@rm -rf "$(APP_DIR)"
	@mkdir -p "$(APP_DIR)/Contents/MacOS" "$(APP_DIR)/Contents/Resources"
	@cp "$(BUILD_DIR)/$(APP_NAME)" "$(APP_DIR)/Contents/MacOS/$(APP_NAME)"
	@cp build/AppIcon.icns "$(APP_DIR)/Contents/Resources/AppIcon.icns"
	@if [ -d "$(BUILD_DIR)/SwiftTerm_SwiftTerm.bundle" ]; then \
		cp -R "$(BUILD_DIR)/SwiftTerm_SwiftTerm.bundle" "$(APP_DIR)/Contents/Resources/"; \
	fi
	@cp THIRD-PARTY-NOTICES.md "$(APP_DIR)/Contents/Resources/"
	@sed -e "s/@VERSION@/$(VERSION)/g" -e "s/@BUILD@/$(BUILD)/g" scripts/Info.plist > "$(APP_DIR)/Contents/Info.plist"
	@printf 'APPL????' > "$(APP_DIR)/Contents/PkgInfo"
	@codesign --force --deep --sign - "$(APP_DIR)"
	@echo "✅  Built $(APP_DIR)"

## Copy the app into /Applications (falls back to ~/Applications).
install: app
	@if rm -rf "/Applications/$(APP_NAME).app" 2>/dev/null && cp -R "$(APP_DIR)" /Applications/ 2>/dev/null; then \
		echo "✅  Installed to /Applications/$(APP_NAME).app"; \
	else \
		mkdir -p ~/Applications && rm -rf ~/Applications/"$(APP_NAME).app" && cp -R "$(APP_DIR)" ~/Applications/; \
		echo "✅  Installed to ~/Applications/$(APP_NAME).app"; \
	fi

## Build and launch straight from ./build.
run: app
	open "$(APP_DIR)"

## Scripted run that types into the shell, shows the idle animation and
## writes PNG snapshots + a report into build/selftest. No screen-recording
## permission needed: the app draws itself.
selftest: build
	@rm -rf build/selftest && mkdir -p build/selftest
	DESKTERM_SELFTEST="$(CURDIR)/build/selftest" "$(BUILD_DIR)/$(APP_NAME)"
	@cat build/selftest/report.json

## Zip the app for a GitHub release.
zip: app
	cd build && ditto -c -k --keepParent "$(APP_NAME).app" "$(APP_NAME)-$(VERSION)-macOS.zip"
	@# The same file under a name without the version: what the website's
	@# download link and install script ask the latest release for.
	@cp "build/$(APP_NAME)-$(VERSION)-macOS.zip" "build/$(APP_NAME).zip"
	@echo "✅  build/$(APP_NAME)-$(VERSION)-macOS.zip (and build/$(APP_NAME).zip)"

clean:
	rm -rf .build build

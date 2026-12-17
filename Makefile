APP := build/RexWeb.app
PREFIX ?= $(HOME)/.local
APPDIR ?= $(HOME)/Applications
ARCH := $(shell uname -m)
# A stable identity, such as "Apple Development: …", keeps macOS permissions like Accessibility across rebuilds; - signs ad hoc.
SIGN ?= -

.PHONY: build test install uninstall clean FORCE
build: $(APP)

# Holds the signing identity, and changes only when it does, so a new SIGN rebuilds the app.
build/.sign: FORCE
	@mkdir -p build
	@echo '$(SIGN)' | cmp -s - $@ || echo '$(SIGN)' > $@

$(APP): $(wildcard Sources/*.swift) Info.plist bin/rexweb-pane bin/rexweb AGENTS.md build/.sign
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	swiftc -O -swift-version 5 -target $(ARCH)-apple-macos14 Sources/*.swift -o $(APP)/Contents/MacOS/RexWeb
	cp Info.plist $(APP)/Contents/Info.plist
	cp bin/rexweb-pane bin/rexweb AGENTS.md $(APP)/Contents/Resources/
	codesign --force --sign "$(SIGN)" $(APP)
	touch $(APP)

test:
	mkdir -p build
	swiftc -swift-version 5 -target $(ARCH)-apple-macos14 Sources/LinkRoute.swift Sources/Stacking.swift Sources/PaneLayout.swift Sources/StripGeometry.swift Sources/TabOpen.swift Sources/RexEvent.swift Sources/PaneMatch.swift Sources/TabActions.swift Sources/CookieImport.swift Sources/CookieMatch.swift Sources/LocalFile.swift Tests/*.swift -o build/tests
	build/tests

install: build
	-pkill -x RexWeb
	mkdir -p $(APPDIR) $(PREFIX)/bin
	rm -rf $(APPDIR)/RexWeb.app && cp -R $(APP) $(APPDIR)/
	ln -sf $(APPDIR)/RexWeb.app/Contents/Resources/rexweb $(PREFIX)/bin/rexweb
	@echo "installed $(APPDIR)/RexWeb.app and $(PREFIX)/bin/rexweb"

uninstall:
	-pkill -x RexWeb
	-/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u $(APPDIR)/RexWeb.app 2>/dev/null
	rm -rf $(APPDIR)/RexWeb.app $(PREFIX)/bin/rexweb

clean:
	rm -rf build

APP    = TELite.app
BINARY = .build/debug/TELite

.PHONY: all build bundle run clean

all: bundle

build:
	swift build

bundle: build
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS
	mkdir -p $(APP)/Contents/Resources
	cp $(BINARY) $(APP)/Contents/MacOS/TELite
	cp Info.plist $(APP)/Contents/Info.plist
	# Copy OSX_Fill.js and other resources from the SPM resource bundle
	cp -r .build/debug/TELite_TELite.bundle/Resources/. $(APP)/Contents/Resources/
	# Ad-hoc sign (no sandbox, no App Store — just lets it run locally)
	codesign --force --sign - --entitlements TELite.entitlements $(APP)
	@echo "✓ Built $(APP) — run with: open $(APP)"

run: bundle
	open $(APP)

clean:
	rm -rf .build $(APP)

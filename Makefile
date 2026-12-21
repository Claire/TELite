APP    = TELite.app
BINARY = .build/debug/TELite

.PHONY: all build bundle run clean icon

all: bundle

icon:
	swift make_icon.swift Sources/TELite/Resources/AppIcon.png

build:
	swift build

bundle: build
	# Compare the UNSIGNED build binary against a stored reference of the last
	# unsigned binary that was bundled (not against the signed app binary, which
	# always differs after codesign modifies it in-place).
	@if cmp -s $(BINARY) .build/last_bundled_binary 2>/dev/null; then \
	  echo "✓ Binary unchanged — skipping bundle rebuild (Accessibility permission preserved)"; \
	else \
	  echo "Binary changed — rebuilding bundle..."; \
	  rm -rf $(APP); \
	  mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources; \
	  cp $(BINARY) $(APP)/Contents/MacOS/TELite; \
	  cp $(BINARY) .build/last_bundled_binary; \
	  cp Info.plist $(APP)/Contents/Info.plist; \
	  cp -r .build/debug/TELite_TELite.bundle/Resources/. $(APP)/Contents/Resources/; \
	  mkdir -p /tmp/telite_iconset.iconset; \
	  sips -z 16   16   $(APP)/Contents/Resources/AppIcon.png --out /tmp/telite_iconset.iconset/icon_16x16.png      2>/dev/null; \
	  sips -z 32   32   $(APP)/Contents/Resources/AppIcon.png --out /tmp/telite_iconset.iconset/icon_16x16@2x.png   2>/dev/null; \
	  sips -z 128  128  $(APP)/Contents/Resources/AppIcon.png --out /tmp/telite_iconset.iconset/icon_128x128.png    2>/dev/null; \
	  sips -z 256  256  $(APP)/Contents/Resources/AppIcon.png --out /tmp/telite_iconset.iconset/icon_128x128@2x.png 2>/dev/null; \
	  sips -z 512  512  $(APP)/Contents/Resources/AppIcon.png --out /tmp/telite_iconset.iconset/icon_512x512.png    2>/dev/null; \
	  sips -z 1024 1024 $(APP)/Contents/Resources/AppIcon.png --out /tmp/telite_iconset.iconset/icon_512x512@2x.png 2>/dev/null; \
	  iconutil -c icns /tmp/telite_iconset.iconset -o $(APP)/Contents/Resources/AppIcon.icns 2>/dev/null || true; \
	  codesign --force --sign - --entitlements TELite.entitlements $(APP); \
	  echo "✓ Built $(APP) — grant Accessibility in System Settings if prompted"; \
	fi

run: bundle
	open $(APP)

clean:
	rm -rf .build $(APP)

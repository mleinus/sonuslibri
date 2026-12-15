# Builds the Swift package and wraps it in a double-clickable Mac app.
# The finished app goes in Build/.
APP_NAME := SonusLibri
APP      := Build/$(APP_NAME).app
BIN      := .build/release/SonusLibri
ARCH     := $(shell uname -m)

.PHONY: all app release web test check-version check-core check-engine check-libs check-size test-linux lock-linux compare-linux screenshot clean image run-linux try-image

all: app

app:
	swift build -c release
	rm -rf "$(APP)" "$(APP_NAME).app"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources" "$(APP)/Contents/Frameworks"
	cp "$(BIN)" "$(APP)/Contents/MacOS/SonusLibri"
	# whisper.cpp for Settings → AI Models, for this Mac's processor only (it comes for both).
	ditto --arch $(ARCH) .build/release/whisper.framework "$(APP)/Contents/Frameworks/whisper.framework"
	cp Resources/Info.plist "$(APP)/Contents/Info.plist"
	cp Resources/AppIcon.icns "$(APP)/Contents/Resources/AppIcon.icns"
	# The license, and the notices of the software by others inside, go with every copy.
	cp LICENSE THIRD-PARTY-NOTICES.md "$(APP)/Contents/Resources/"
	# The user guide, for Help (its pictures stay out: the help panel has no room for them).
	mkdir -p "$(APP)/Contents/Resources/Guide"
	cp docs/guide/*.md "$(APP)/Contents/Resources/Guide/"
	printf 'APPL????' > "$(APP)/Contents/PkgInfo"
	codesign --force --sign - "$(APP)/Contents/Frameworks/whisper.framework"
	codesign --force --sign - "$(APP)"

# The app to hand out: Build/SonusLibri.zip. The release build's debug map names the folder
# it was built in (this computer's paths), so it is taken out before the app is signed again.
release: app
	strip -S "$(APP)/Contents/MacOS/SonusLibri"
	codesign --force --sign - "$(APP)"
	@if LC_ALL=C grep -q -a "$(CURDIR)" "$(APP)/Contents/MacOS/SonusLibri"; then echo "The app still names $(CURDIR)"; exit 1; fi
	rm -f Build/$(APP_NAME).zip
	cd Build && ditto -c -k --norsrc --noextattr --noqtn --keepParent $(APP_NAME).app $(APP_NAME).zip
	@echo "Build/$(APP_NAME).zip"

test: check-version check-core check-engine app check-libs check-size
	SONUSLIBRI_FIXTURES="$(CURDIR)/Tests/Fixtures" "$(APP)/Contents/MacOS/SonusLibri" --self-test

# One version for the Mac app and the Linux server: Info.plist says what AppVersion.swift says.
check-version:
	@tools/check-version.sh

# The Mac app links what it always linked: nothing another system needs (FFmpeg, a web
# server) finds its way in. tools/mac-libs.txt is the kept list; change it on purpose only.
check-libs:
	@otool -L "$(BIN)" | tail -n +2 | awk '{print $$1}' | sort | diff -u tools/mac-libs.txt - \
		|| { echo "The Mac app's linked libraries changed (tools/mac-libs.txt)"; exit 1; }
	@echo "Mac app: libraries unchanged"

# The Mac app does not grow with work done for other systems: its program file stays within
# 3% of the size kept in tools/mac-size.txt (bytes). Raise the kept size on purpose only.
check-size:
	@kept=$$(cat tools/mac-size.txt); now=$$(stat -f %z "$(BIN)"); \
	if [ $$now -gt $$((kept * 103 / 100)) ]; then echo "The Mac app grew: $$now bytes, kept size $$kept (tools/mac-size.txt)"; exit 1; fi; \
	echo "Mac app: $$now bytes (kept size $$kept)"

# Core must build on Linux and Windows: Foundation and Swift's own modules only.
check-core:
	@bad=$$(grep -rhoE '^import [A-Za-z_]+' Sources/AudiobookCore | sort -u | grep -vE '^import (Foundation|FoundationNetworking|Synchronization)$$'); \
	if [ -n "$$bad" ]; then echo "AudiobookCore imports platform modules:"; echo "$$bad"; exit 1; fi; \
	echo "AudiobookCore: Foundation only"

# The engine is portable too: Core, the portable plugins and Swift's own modules only.
ENGINE_IMPORTS := Foundation|FoundationNetworking|Synchronization|Observation|AudiobookCore|CDPlugins|CataloguePlugins|FinnishPlugins|ServerPlugins
check-engine:
	@bad=$$(grep -rhoE '^import [A-Za-z_]+' Sources/AudiobookEngine Sources/PlatformTools | sort -u | grep -vE '^import ($(ENGINE_IMPORTS))$$'); \
	if [ -n "$$bad" ]; then echo "The engine or PlatformTools imports platform modules:"; echo "$$bad"; exit 1; fi; \
	echo "AudiobookEngine, PlatformTools: portable"

# Core and the portable plugins, built and tested in Linux (Swift's official image), with
# Apple's `container` tool (github.com/apple/container): `container system start` first.
LINUX_IMAGE ?= docker.io/library/swift:6.2
test-linux: check-core check-engine
	cp linux/Package.resolved Package.resolved
	container run --rm --memory 6g --cpus 6 -v "$(CURDIR)":/src:ro -w /src $(LINUX_IMAGE) \
		swift test --force-resolved-versions --scratch-path /tmp/build

# The web interface (web/) built and packed into Sources/SonusLibriServer/WebFiles.swift, which
# is kept in the repository so that building the program needs no Node. Run after changing web/.
web:
	cd web && npm ci && npm run check && npm test && npm run build

# The Linux program as the image people run (Dockerfile), built with Apple's `container`.
IMAGE = sonuslibri:dev
image:
	container build --memory 8g --cpus 6 -t $(IMAGE) -f Dockerfile .

# The image started on throwaway folders at http://localhost:8080 (Ctrl-C ends it).
run-linux:
	@folder=$$(mktemp -d) && mkdir -p $$folder/config $$folder/library $$folder/audiobooks $$folder/music $$folder/models $$folder/input \
		&& echo "Folders in $$folder; open http://localhost:8080" \
		&& container run --rm --memory 4g -p 8080:8080 -e PUID=$$(id -u) -e PGID=$$(id -g) \
			-v $$folder/config:/config -v $$folder/library:/library -v $$folder/audiobooks:/audiobooks \
			-v $$folder/music:/music -v $$folder/models:/models -v $$folder/input:/input $(IMAGE)

# The image tried as a person would use it: a folder added and made into an audiobook
# through the API (tools/try-image.sh).
try-image:
	tools/try-image.sh $(IMAGE)

# The server's packages (Hummingbird and what it needs) are used only off the Mac, so their
# versions are kept in linux/Package.resolved; this looks for newer ones and keeps those.
lock-linux:
	container run --rm --memory 6g -v "$(CURDIR)":/src -w /src $(LINUX_IMAGE) \
		swift package update --scratch-path /tmp/build
	mv Package.resolved linux/Package.resolved

# The same book made by the Mac app and by sonuslibri in a Linux container, compared tag by
# tag and chapter by chapter (tools/compare-mac-linux.sh). Needs ffmpeg on the Mac.
compare-linux: app
	tools/compare-mac-linux.sh

screenshot: app
	"$(APP)/Contents/MacOS/SonusLibri" --screenshot shots/now.png

clean:
	rm -rf .build Build

.PHONY: build app dmg run test clean

build:
	./scripts/build-app.sh

app: build

dmg: build
	./scripts/build-dmg.sh

run: app
	open "dist/KE-HP.app"

test:
	@mkdir -p /tmp/kehp-swift-modcache /tmp/kehp-clang-modcache /tmp/kehp-swiftpm-cache
	@if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then \
		DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer" \
		CLANG_MODULE_CACHE_PATH="/tmp/kehp-clang-modcache" \
		SWIFTPM_MODULECACHE_OVERRIDE="/tmp/kehp-swift-modcache" \
		/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test \
			--disable-sandbox \
			--cache-path "/tmp/kehp-swiftpm-cache" \
			--sdk "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk" \
			-Xswiftc -module-cache-path -Xswiftc "/tmp/kehp-swift-modcache" \
			-Xcc "-fmodules-cache-path=/tmp/kehp-clang-modcache"; \
	else \
		swift test; \
	fi

clean:
	rm -rf .build dist

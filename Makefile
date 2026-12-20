ODIN := dist/odin-sdk/odin
ifeq ($(shell uname -s),Darwin)
ifneq ($(shell command -v odin),)
ODIN := odin
endif
BREW_PREFIX := $(shell brew --prefix 2>/dev/null)
ODIN_LINK_FLAGS := -extra-linker-flags:"-L$(BREW_PREFIX)/lib"
endif

.PHONY: build run test vet smoke package package-arm64 bench capture compare

build: odin-build
	mkdir -p dist/native
	install -m755 "$(ODIN_OUT)" dist/native/rec-tablet

run: build
	./dist/native/rec-tablet $(ARGS)

test: odin-test odin-integration
	python3 rewrite/test_tracker.py
	./odin/packaging/test-pi-launcher

vet: odin-sdk
	$(ODIN) check odin/cmd/rec_tablet -vet
	$(ODIN) check odin/tests/integration -vet
	bash -n scripts/iphone-qa
	bash -n scripts/odin-bootstrap
	bash -n scripts/odin-arm64
	bash -n odin/packaging/package
	bash -n odin/packaging/pi-runtime
	bash -n rec-tablet-pi

smoke: build
	mkdir -p dist/native/smoke
	SDL_VIDEODRIVER=offscreen ./dist/native/rec-tablet --database dist/native/smoke/lessons.sqlite3 --smoke-test --screenshot dist/native/smoke/login.png

package: odin-package
package-arm64: odin-pi-package
bench: odin-bench

capture: odin-integration
	SDL_VIDEODRIVER=offscreen dist/odin/integration --capture

compare: capture smoke
	@set -e; for img in rewrite/reference/*.png; do \
		name=$$(basename "$$img" .png); output="dist/replay/$$name.ppm"; \
		if [ "$$name" = login ]; then output=dist/native/smoke/login.png; fi; \
		printf "%s " "$$name"; \
		magick compare -metric MAE "$$img" "$$output" null: 2>&1 || test $$? -eq 1; \
		echo; \
	done

.PHONY: odin-sdk odin-probe odin-smoke odin-pi-probe odin-test rewrite-status

odin-sdk:
ifeq ($(shell uname -s),Darwin)
	@test -n "$(BREW_PREFIX)" || { echo "Install Homebrew (https://brew.sh) and add brew to PATH." >&2; exit 1; }
	@for lib in SDL2 freetype harfbuzz; do \
		test -f "$(BREW_PREFIX)/lib/lib$$lib.dylib" || { \
			echo "Missing lib$$lib.dylib. Run brew install sdl2-compat freetype harfbuzz" >&2; exit 1; \
		}; \
	done
endif
	./scripts/odin-bootstrap

ODIN_OUT ?= dist/odin/rec-tablet
.PHONY: odin-build odin-arm64 odin-armhf odin-integration odin-bench

odin-build: odin-sdk
	mkdir -p "$(dir $(ODIN_OUT))"
	$(ODIN) build odin/cmd/rec_tablet -o:speed $(ODIN_LINK_FLAGS) -out:"$(ODIN_OUT)"

odin-arm64 odin-armhf: odin-%: odin-sdk
	./scripts/odin-arm64 odin/cmd/rec_tablet dist/odin/rec-tablet-$* $*

.PHONY: odin-package odin-pi-package

odin-package: odin-build
	./odin/packaging/package amd64 "$(ODIN_OUT)"

odin-pi-package: odin-arm64
	./odin/packaging/package arm64 dist/odin/rec-tablet-arm64

.PHONY: pi-bundle pi-bundle-armhf
pi-bundle: odin-arm64
	./odin/packaging/pi-runtime
	install -m755 dist/odin/rec-tablet-arm64 pi/rec-tablet

pi-bundle-armhf: odin-armhf
	./odin/packaging/pi-runtime armhf
	install -m755 dist/odin/rec-tablet-armhf pi/armhf/rec-tablet

odin-integration: odin-sdk
	mkdir -p dist/odin
	$(ODIN) build odin/tests/integration -o:speed $(ODIN_LINK_FLAGS) -out:dist/odin/integration
	SDL_VIDEODRIVER=offscreen dist/odin/integration

odin-bench: odin-integration
	SDL_VIDEODRIVER=offscreen dist/odin/integration --benchmark

odin-probe: odin-sdk
	mkdir -p dist/odin
	$(ODIN) build odin/probe -o:speed $(ODIN_LINK_FLAGS) -out:dist/odin/probe

odin-smoke: odin-probe
	SDL_VIDEODRIVER=offscreen LIBGL_ALWAYS_SOFTWARE=1 dist/odin/probe

odin-pi-probe: odin-sdk
	mkdir -p dist/odin
	./scripts/odin-arm64 odin/probe dist/odin/probe-arm64

.PHONY: odin-preview odin-preview-smoke odin-pi-preview

odin-preview: odin-sdk
	mkdir -p dist/odin
	$(ODIN) build odin/preview -o:speed $(ODIN_LINK_FLAGS) -out:dist/odin/preview

odin-preview-smoke: odin-preview
	SDL_VIDEODRIVER=offscreen LIBGL_ALWAYS_SOFTWARE=1 dist/odin/preview --smoke-test

odin-pi-preview: odin-sdk
	./scripts/odin-arm64 odin/preview dist/odin/preview-arm64

.PHONY: odin-tools odin-pi-tools

odin-tools: odin-sdk
	mkdir -p dist/odin
	$(ODIN) build odin/cmd/adapt_rosters -o:speed $(ODIN_LINK_FLAGS) -out:dist/odin/adapt-rosters
	$(ODIN) build odin/cmd/extract_curriculum -o:speed $(ODIN_LINK_FLAGS) -out:dist/odin/extract-curriculum

odin-pi-tools: odin-sdk
	./scripts/odin-arm64 odin/cmd/adapt_rosters dist/odin/adapt-rosters-arm64
	./scripts/odin-arm64 odin/cmd/extract_curriculum dist/odin/extract-curriculum-arm64

odin-test: odin-sdk
	mkdir -p dist/odin/tmp
	@set -e; export TMPDIR="$(CURDIR)/dist/odin/tmp" SDL_VIDEODRIVER=offscreen LIBGL_ALWAYS_SOFTWARE=1; \
	for pkg in $(sort $(dir $(shell find odin -name '*_test.odin'))); do \
		echo "Testing $$pkg"; \
		$(ODIN) test "$$pkg" $(ODIN_LINK_FLAGS) -out:dist/odin/suite; \
	done

rewrite-status:
	./scripts/rewrite-tracker init
	./scripts/rewrite-tracker list


.PHONY: qa-setup qa-start qa-restart qa-watch qa-stop qa-status qa-verify
qa-setup:
	./scripts/iphone-qa setup

qa-start:
	./scripts/iphone-qa start

qa-restart:
	./scripts/iphone-qa restart

qa-watch:
	./scripts/iphone-qa watch

qa-stop:
	./scripts/iphone-qa stop

qa-status:
	./scripts/iphone-qa status

qa-verify:
	./scripts/iphone-qa verify

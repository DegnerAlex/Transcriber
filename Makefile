# Copyright 2026 Alex Degner (alex@ergofox.me)
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# Transcriber build commands. All Rust builds run inside the transcriber
# container: the toolchain (CUDA, nvcc) lives in the image, not on the host.
# Artifacts land in src-tauri/target and are host-visible through the /srv
# mount.

TAURI_DIR := transcriber/src-tauri
BUNDLE_DIR := $(TAURI_DIR)/target/release/bundle

# All builds share target/ (including the runtime bundle directory), so they
# are serialized with flock: parallel invocations wait instead of racing.
LOCK := /tmp/transcriber-build.lock

# Shorthand: every Rust-side command runs inside the transcriber container,
# serialized by the build lock. The GPU overlay is attached so the same file
# serves both dev sessions and one-off build runs: NVIDIA by default, switch
# to GPU_OVERLAY=docker-compose.amd.yaml on AMD/Intel, or GPU_OVERLAY= for
# CPU-only machines.
GPU_OVERLAY ?= docker-compose.nvidia.yaml
COMPOSE = docker compose -f docker-compose.yaml $(if $(GPU_OVERLAY),-f $(GPU_OVERLAY))

RUN = flock $(LOCK) $(COMPOSE) run --rm transcriber

# App version from tauri.conf.json — the GitHub release tag and the artifact
# names are derived from it.
VERSION = $(shell grep -oP '(?<="version": ")[^"]+' $(TAURI_DIR)/tauri.conf.json | head -1)

# Every bundle type `cargo tauri build` produces for Linux (pacman outputs
# the AUR-ready data archive, PKGBUILD and .SRCINFO).
LINUX_BUNDLES := deb rpm pacman appimage

# The build artifacts, per bundle type. Deferred (`=`) on purpose: the globs
# must resolve AFTER the build runs, when the artifacts exist.
APPIMAGE_FILE = $(shell find $(BUNDLE_DIR)/appimage -maxdepth 1 -name 'Transcriber*.AppImage' 2>/dev/null | head -1)
DEB = $(wildcard $(BUNDLE_DIR)/deb/*.deb)
RPM = $(wildcard $(BUNDLE_DIR)/rpm/*.rpm)
PACMAN = $(wildcard $(BUNDLE_DIR)/pacman/*.tar.gz) \
         $(wildcard $(BUNDLE_DIR)/pacman/PKGBUILD) \
         $(wildcard $(BUNDLE_DIR)/pacman/.SRCINFO)
ALL_ARTIFACTS = $(APPIMAGE_FILE) $(DEB) $(RPM) $(PACMAN)

# The dist/ folder holds the release copies (clean names, one upload source).
DIST = dist
DIST_APPIMAGE = $(DIST)/Transcriber-$(VERSION)-linux-x86_64.AppImage

# Repack the AppImage so the whisper models ship inside it: extract the
# squashfs, add the models next to the binary, rebuild with appimagetool.
# (The deb/rpm/pacman bundles get the models through tauri's bundle.resources
# at /usr/lib/Transcriber/models.) Runs inside the container: /srv is the
# ./transcriber mount.
define REPACK
$(RUN) sh -c "\
  cd /srv/src-tauri/target/release/bundle/appimage && \
  rm -rf squashfs-root && \
  ./Transcriber_$(VERSION)_amd64.AppImage --appimage-extract >/dev/null && \
  mkdir -p squashfs-root/usr/bin/models && \
  cp -a /srv/src-tauri/models/*.bin squashfs-root/usr/bin/models/ && \
  rm -f *.AppImage && \
  test -x appimagetool.AppImage || wget -qO appimagetool.AppImage https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-x86_64.AppImage && \
  chmod +x appimagetool.AppImage && \
  ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 ./appimagetool.AppImage squashfs-root Transcriber_$(VERSION)_amd64-full.AppImage"
endef

# Clear failure when the artifacts have not been built yet (a bare `cp ""`
# error would say nothing useful).
define require_artifacts
	test -n "$(APPIMAGE_FILE)" || { \
		echo ">> no build artifacts found — run 'make build' (or 'make build-appimage') first" >&2; \
		exit 1; \
	}
endef

.PHONY: help build build-appimage dev collect release upload clean clean-docker

help:
	@echo "make build          - all supported Linux packages (deb + rpm + pacman + full AppImage)"
	@echo "make build-appimage - desktop AppImage only (models + CUDA runtime bundle)"
	@echo "make dev            - dev environment (cargo tauri dev, Vite via beforeDevCommand)"
	@echo "make release        - publish all packages as a GitHub release (gh)"
	@echo "make upload         - re-upload the artifacts to the existing release"
	@echo "make clean          - remove all builds + docker resources of the project"
	@echo "make clean-docker   - remove transcriber containers, images and volumes"

# Every supported Linux package in one release build: the binary is compiled
# once, then bundled as deb, rpm, pacman (AUR) and AppImage. The deb/rpm/
# pacman bundles include the whisper models through tauri's bundle.resources
# (/usr/lib/Transcriber/models); the AppImage is repacked with them next to
# the binary afterwards.
build:
	$(RUN) sh -c "cd /srv/src-tauri && cargo tauri build --bundles $(LINUX_BUNDLES)"
	$(REPACK)
	@echo ">> artifacts:"; ls -lh $(ALL_ARTIFACTS)

# Desktop AppImage only: same pipeline, single bundle target.
build-appimage:
	$(RUN) sh -c "cd /srv/src-tauri && cargo tauri build --bundles appimage"
	$(REPACK)
	@echo ">> artifact: $(APPIMAGE_FILE)"

# Dev environment: install JS deps once (node_modules lives in the root-owned
# /srv mount), then start cargo tauri dev — Vite comes up via beforeDevCommand.
dev:
	$(COMPOSE) run --rm transcriber pnpm install --frozen-lockfile
	$(COMPOSE) up

# Copy the build artifacts to dist/ with clean names. Internal target used
# by release and upload, so the two never drift apart.
collect: | $(DIST)
	$(require_artifacts)
	cp "$(APPIMAGE_FILE)" "$(DIST_APPIMAGE)"
	cp $(DEB) $(RPM) $(PACMAN) "$(DIST)/"

# Publish the artifacts as a GitHub release (tag v$(VERSION) is created at
# the current HEAD). Idempotent: when the release already exists, the
# artifacts are re-uploaded instead (same as `make upload`). Requires the
# gh CLI logged in (`gh auth login`).
release: collect
	@if gh release view "v$(VERSION)" >/dev/null 2>&1; then \
		echo ">> release v$(VERSION) already exists — re-uploading artifacts"; \
		gh release upload "v$(VERSION)" $$(find $(DIST) -type f | sort) --clobber; \
	else \
		gh release create "v$(VERSION)" $$(find $(DIST) -type f | sort) \
			--title "Transcriber $(VERSION)" --generate-notes; \
	fi
	@echo ">> release v$(VERSION) published."

# Force-replace the artifacts on the existing release.
upload: collect
	gh release upload "v$(VERSION)" $$(find $(DIST) -type f | sort) --clobber
	@echo ">> artifacts uploaded to release v$(VERSION)."

# Docker cleanup for this project: containers (dev + one-off run sessions),
# networks, project images and volumes (models and caches are re-downloaded
# on the next build).
clean-docker:
	@echo ">> removing containers, networks and volumes"
	$(COMPOSE) down --remove-orphans --volumes 2>/dev/null || true
	docker rm -f $$(docker ps -aq --filter "name=transcriber") 2>/dev/null || true
	@echo ">> removing project images"
	docker rmi -f $$(docker images -q "transcriber-*") 2>/dev/null || true

# Full wipe: all builds (debug and release) and the dist/ copies, plus every
# docker resource of this project (inherits clean-docker). Files created by
# a root-owned container may need sudo to remove; without a running docker
# daemon the docker steps are skipped gracefully.
clean: clean-docker
	rm -rf $(TAURI_DIR)/target $(DIST)

# The dist/ folder for the release artifacts (created on demand).
$(DIST):
	mkdir -p $(DIST)

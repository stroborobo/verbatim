# The single place for this project's commands; run from any shell.
# Swift comes from the system's Xcode (Apple's SDK is needed), so no command here goes
# through Nix; the flake only provides the dev shell.

PREFIX ?= $(HOME)/.local
SWIFT_SOURCES := $(shell find Sources Package.swift -type f)

# The command line tool's product is named VerbatimCLI: a product named `verbatim` collides with the
# library product `Verbatim` on a case-insensitive file system. `make install` installs it as `verbatim`.
build/verbatim: $(SWIFT_SOURCES)
	swift build --configuration release --product VerbatimCLI
	install -d build
	install -m 755 "$$(swift build --configuration release --show-bin-path)/VerbatimCLI" build/verbatim

# FluidAudio's own command line tool, built from the package's pinned checkout (.build/checkouts/FluidAudio,
# which `swift package resolve` fetches; Package.resolved pins it), for the parity test.
build/fluidaudiocli: Package.resolved
	swift package resolve
	swift build --package-path .build/checkouts/FluidAudio --scratch-path build/fluidaudio \
		--configuration release --product fluidaudiocli
	install -d build
	install -m 755 build/fluidaudio/release/fluidaudiocli build/fluidaudiocli

.PHONY: build test install clean

build: build/verbatim

# Every test of the project. Tests that need a model fail when it is missing; they never download.
test: build/fluidaudiocli
	swift build --product VerbatimCLI
	swift test

install: build/verbatim
	install -d $(DESTDIR)$(PREFIX)/bin
	install -m 755 build/verbatim $(DESTDIR)$(PREFIX)/bin/verbatim

# Removes every build product and generated output, probes included; fetched sources stay, so a
# rebuild needs no network. `-r` only for real directories, never for links.
clean:
	rm -rf .build/debug .build/release .build/arm64-apple-macosx .build/x86_64-apple-macosx build probe/out
	rm -rf probe/engines/.build/debug probe/engines/.build/release probe/engines/.build/arm64-apple-macosx
	rm -rf probe/assets/.build/debug probe/assets/.build/release probe/assets/.build/arm64-apple-macosx
	rm -rf probe/measure/.build/debug probe/measure/.build/release probe/measure/.build/arm64-apple-macosx

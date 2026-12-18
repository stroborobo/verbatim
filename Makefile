# The single place for this project's commands; run from any shell.
# Commands that need the project's tools run through $(NIX): directly in
# its dev shell or a nix build, through `nix develop -c` anywhere else.
# A nix build sets NIX_BUILD_TOP without IN_NIX_SHELL; `nix develop` sets
# both, also another flake's, so only DEVSHELL marks this one's shell.
NIX := $(if $(or $(filter verbatim,$(DEVSHELL)),$(if $(IN_NIX_SHELL),,$(NIX_BUILD_TOP))),,nix develop -c)

.PHONY: test clean

# Every test of the project. Loud until the first test exists.
test:
	@echo "make test: no tests yet; add them to this target" >&2; exit 1

# Removes every build product and generated output, probes included;
# fetched sources stay, so a rebuild needs no network. `-r` only for
# real directories, never for links (`rm -rf link/` deletes the target).
clean:
	rm -rf probe/engines/.build probe/assets/.build probe/out

# Suggestions; take what the project needs, delete the rest.
#
# Build with the project's own toolchain, into a real file target, so
# make rebuilds only when a source changed:
# build/<name>: $(SOURCES)
# 	$(NIX) <toolchain> build ...
#
# Install what was built, for a project put to use by a command.
# PREFIX lets a packager (Nix: PREFIX=$out) install elsewhere:
# PREFIX ?= $(HOME)/.local
# install: build/<name>
# 	install -d $(DESTDIR)$(PREFIX)/bin
# 	install -m 755 build/<name> $(DESTDIR)$(PREFIX)/bin/
#
# A macOS app instead: replace a running copy, then open it.
# install: build/<Name>.app
# 	osascript -e 'quit app id "<bundle id>"' 2>/dev/null || true
# 	rm -rf /Applications/<Name>.app && ditto build/<Name>.app /Applications/<Name>.app

# Tools: luau, luau-lsp (and optionally tern, perl, python3, gh).
#   nix shell nixpkgs#luau nixpkgs#luau-lsp

# The stencil-hq/tern commit whose plugin API the code is checked against: Tern 1.0.4.
sdk := "9f6b5a5ca593f1e214bc37f44764447228b7e2fd"

default: check test

# Type definitions for the `tern` module: from the installed Tern, else from Tern's repository.
types:
    mkdir -p types
    if command -v tern >/dev/null 2>&1; then tern plugin types types; \
    else gh api "repos/stencil-hq/tern/contents/app/tern-plugins/types/tern.d.luau?ref={{sdk}}" --jq .content | base64 -d > types/tern.d.luau; fi

# Strict type check of the plugin (needs `just types` once).
check:
    luau-lsp analyze --platform=standard --definitions=@tern=types/tern.d.luau window.luau lib

# Unit tests (stubbed `tern`) and the serve.pl tests.
test:
    luau tests/run.luau
    bash tests/serve.sh

# Break the code on purpose, one behaviour at a time: every mutation must turn the tests red.
neuter:
    python3 scripts/neuter.py
    python3 scripts/neuter_serve.py

# The GitHub release body for VERSION: its CHANGELOG.md section plus install steps.
release-notes version:
    scripts/release-notes.sh {{version}}

# The release archive for VERSION from HEAD: dist/remote-open-VERSION.tar.gz and its .sha256.
package version:
    scripts/package.sh {{version}}

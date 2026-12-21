#!/bin/bash
# Build the ollama Go binary inside ubuntu:22.04 (glibc 2.35 — matches Mars
# real-card machines; the host toolchain glibc may be newer and produce
# binaries that do not run on the target).
#
# Requires: docker; Go toolchain tarball (GO_TARBALL, default
# ../downloads/go1.26.11.linux-amd64.tar.gz relative to this repo).
# Output: dist/ollama (version stamped via ldflags).
#
# Usage: bash mars/build-go.sh
set -eu
REPO=$(cd "$(dirname "$0")/.." && pwd)
GO_TARBALL=${GO_TARBALL:-"$REPO/../downloads/go1.26.11.linux-amd64.tar.gz"}
GO_NAME=$(basename "$GO_TARBALL")
VERSION=${VERSION:-0.40.23}
test -f "$GO_TARBALL" || { echo "Go tarball not found: $GO_TARBALL (set GO_TARBALL)"; exit 1; }
mkdir -p "$REPO/dist"
docker run --rm -v "$REPO":/work -v "$(dirname "$GO_TARBALL")":/dl:ro ubuntu:22.04 bash -c "
  set -eux
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq gcc g++ libc6-dev ca-certificates > /dev/null
  tar -C /usr/local -xzf /dl/$GO_NAME
  export PATH=/usr/local/go/bin:\$PATH
  export CGO_ENABLED=1
  cd /work
  go mod download
  go build -trimpath -buildmode=pie \\
    -ldflags \"-X github.com/ollama/ollama/version.Version=$VERSION\" \\
    -o /work/dist/ollama .
"
ls -la "$REPO/dist/ollama"
#!/usr/bin/env bash
# Build the patched jless into bin/jless.
# Requires: git, cargo (rustup.rs), and on Linux the xcb dev libraries
# (debian/ubuntu: libxcb-render0-dev libxcb-shape0-dev libxcb-xfixes0-dev).
set -euo pipefail
cd "$(dirname "$0")"

commit=$(cat patches/UPSTREAM_COMMIT)
if [ ! -d build/.git ]; then
    rm -rf build
    git clone https://github.com/PaulJuliusMartinez/jless build
fi
git -C build fetch -q origin
git -C build checkout -q "$commit"
git -C build checkout -q -- .
for patch in "$PWD"/patches/0*.patch; do
    git -C build apply "$patch"
done

cargo build --release --manifest-path build/Cargo.toml

mkdir -p bin
cp build/target/release/jless bin/jless
echo "built bin/jless ($(bin/jless --version))"

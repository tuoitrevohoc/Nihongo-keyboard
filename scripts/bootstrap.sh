#!/bin/sh
# One-time setup, and again after changing the Mozc revision below:
# fetch Mozc's open dictionary, build the database, generate the Xcode project.
# Requires Git, Python 3, Xcode and XcodeGen (brew install xcodegen).
set -eu
MOZC_REVISION=26a0f5ee9fafebf8524598194390d5510a51000c
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
if [ ! -d vendor/mozc/.git ]; then
    # Only the dictionary: a sparse, blob-less clone instead of all of Mozc.
    git clone --filter=blob:none --no-checkout https://github.com/google/mozc.git vendor/mozc
    git -C vendor/mozc sparse-checkout set --no-cone src/data/dictionary_oss src/data/test/quality_regression_test
fi
git -C vendor/mozc fetch --depth 1 origin "$MOZC_REVISION"
git -C vendor/mozc checkout -q "$MOZC_REVISION"
python3 -I scripts/build-db.py Generated/Nihongo.sqlite
xcodegen generate
echo "Open Nihongo.xcodeproj and run the Nihongo scheme."

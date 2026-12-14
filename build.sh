#!/bin/sh
# There is only one end-user application, with its own linked engine.
set -eu
cd "$(dirname "$0")"
exec ./build-workbench.sh "$@"

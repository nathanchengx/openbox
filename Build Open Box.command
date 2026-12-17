#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./scripts/build.sh
open -R 'dist/Open Box Driver.app'
open 'dist/Open Box Driver.app'

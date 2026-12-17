#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./scripts/build.sh
open -R 'dist/Obox Driver.app'
open 'dist/Obox Driver.app'

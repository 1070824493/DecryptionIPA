#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export IPADESK_TOOLS_DIR="$PWD/.tools/bin"
swift run --product IPADesk

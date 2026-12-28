#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
find . -type f \( -name '*.tsx' -o -name '*.ts' -o -name '*.css' -o -name '*.js' -o -name '*.mdx' -o -name '*.md' \) -print0 \
  | xargs -0 grep -InE 'logoSindicato|logo-sindicato|SINDICATO|png|logo' || true

#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

npx @redocly/cli@2.86.0 build-docs openapi/v2.yaml -o public/docs/api/v2/index.html
npx @redocly/cli@2.86.0 build-docs openapi/v3.yaml -o public/docs/api/v3/index.html

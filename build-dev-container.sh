#!/usr/bin/env bash
set -euo pipefail

# Builds the development image with the project checkout as build context,
# resolved from this script's own location.
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

podman build --file "$PROJECT_DIR/Dockerfile.dev" --tag blog-dev:latest "$PROJECT_DIR"

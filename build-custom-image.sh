#!/bin/bash
# Build custom Frappe image with ERPNext and airplane_mode

set -e

echo "Building custom Frappe image with airplane_mode..."

# Encode apps.json to base64
export APPS_JSON_BASE64=$(base64 -w 0 production-apps.json)

echo "Apps JSON (base64): ${APPS_JSON_BASE64:0:50}..."

# Build the image using buildah (Podman's build tool)
buildah build \
  --build-arg=APPS_JSON_BASE64=$APPS_JSON_BASE64 \
  --build-arg=FRAPPE_BRANCH=version-15 \
  --build-arg=PYTHON_VERSION=3.11.6 \
  --build-arg=NODE_VERSION=18.18.2 \
  --tag=localhost/frappe-airplane:latest \
  --tag=localhost/frappe-airplane:v1.0.0 \
  --file=images/custom/Containerfile \
  --format=docker \
  .

echo ""
echo "✓ Build complete!"
echo ""
echo "Image tags:"
echo "  - localhost/frappe-airplane:latest"
echo "  - localhost/frappe-airplane:v1.0.0"
echo ""
echo "Next steps:"
echo "1. Update compose.yaml to use this image"
echo "2. Set up .env file with your configuration"
echo "3. Run: podman-compose -f compose.yaml up -d"

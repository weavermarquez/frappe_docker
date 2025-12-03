#!/bin/bash
# Build custom Frappe production image with ERPNext and airplane_mode
# For use with Podman on Fedora/RHEL

set -e

echo "========================================"
echo "Building Production Frappe Image"
echo "========================================"
echo ""

# Check if production-apps.json exists
if [ ! -f "production-apps.json" ]; then
    echo "Error: production-apps.json not found!"
    exit 1
fi

echo "Apps to be included:"
cat production-apps.json | jq -r '.[] | "  - \(.url) (\(.branch))"'
echo ""

# Encode apps.json to base64
export APPS_JSON_BASE64=$(base64 -w 0 production-apps.json)

echo "Building image with buildah..."
echo ""

# Build the image using podman build
podman build \
  --build-arg=APPS_JSON_BASE64=$APPS_JSON_BASE64 \
  --build-arg=FRAPPE_BRANCH=version-15 \
  --build-arg=FRAPPE_PATH=https://github.com/frappe/frappe \
  --build-arg=PYTHON_VERSION=3.11.6 \
  --build-arg=NODE_VERSION=18.18.2 \
  --tag=localhost/frappe-airplane:latest \
  --tag=localhost/frappe-airplane:v1.0.0 \
  --file=images/custom/Containerfile \
  --format=docker \
  .

echo ""
echo "========================================"
echo "✓ Build Complete!"
echo "========================================"
echo ""
echo "Image tags:"
echo "  - localhost/frappe-airplane:latest"
echo "  - localhost/frappe-airplane:v1.0.0"
echo ""
echo "Image size:"
podman images localhost/frappe-airplane:latest --format "{{.Size}}"
echo ""
echo "Next steps:"
echo "  1. Update compose.yaml to use: localhost/frappe-airplane:latest"
echo "  2. Configure your .env file (copy from example.env)"
echo "  3. Start services: podman-compose up -d"
echo ""

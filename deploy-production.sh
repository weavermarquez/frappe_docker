#!/bin/bash
# Deploy Frappe Production with airplane_mode app
# This script helps deploy the custom-built Frappe image to production

set -e

echo "=========================================="
echo "Frappe Production Deployment"
echo "=========================================="
echo ""

# Check if custom image exists (try both local and remote)
IMAGE_NAME="${CUSTOM_IMAGE:-ghcr.io/weavermarquez/frappe_docker-airplane}:${CUSTOM_TAG:-prod-server}"

# Source env first to get CUSTOM_IMAGE and CUSTOM_TAG
if [ -f ".env.production" ]; then
    set -a
    source .env.production
    set +a
    IMAGE_NAME="${CUSTOM_IMAGE}:${CUSTOM_TAG}"
fi

if ! podman image exists "$IMAGE_NAME"; then
    echo "⚠️  Warning: Image $IMAGE_NAME not found locally."
    echo "Attempting to pull from registry..."
    if ! podman pull "$IMAGE_NAME"; then
        echo "❌ Error: Failed to pull image!"
        exit 1
    fi
fi

echo "✓ Custom image found: $IMAGE_NAME"
echo ""

# Check for .env file
if [ ! -f ".env.production" ]; then
    echo "❌ Error: .env.production not found!"
    echo "Please copy and configure .env.production with your settings."
    exit 1
fi

echo "=========================================="
echo "Configuration Check"
echo "=========================================="
echo ""

# Source the .env file to check configuration
set -a
source .env.production
set +a

echo "Custom Image: ${CUSTOM_IMAGE}:${CUSTOM_TAG}"
echo "Database Password: $(echo $DB_PASSWORD | sed 's/./*/g')"
echo "Let's Encrypt Email: ${LETSENCRYPT_EMAIL}"
echo "Sites: ${SITES}"
echo "HTTP Port: ${HTTP_PUBLISH_PORT:-8080}"
echo ""

read -p "Does this configuration look correct? (y/N) " -n 1 -r
echo ""
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Deployment cancelled. Please update .env.production and try again."
    exit 1
fi

echo ""
echo "=========================================="
echo "Starting Services"
echo "=========================================="
echo ""

# Copy .env.production to .env
cp .env.production .env

# Start services using compose.yaml and compose.override.yaml
podman-compose -f compose.yaml -f compose.override.yaml up -d

echo ""
echo "=========================================="
echo "Waiting for services to be ready..."
echo "=========================================="
echo ""

sleep 10

# Check service status
echo "Service Status:"
podman-compose -f compose.yaml -f compose.override.yaml ps

echo ""
echo "=========================================="
echo "✓ Deployment Complete!"
echo "=========================================="
echo ""
echo "Next steps:"
echo "  1. Create a new site:"
echo "     podman-compose -f compose.yaml -f compose.override.yaml exec backend \\"
echo "       bench new-site <your-site-name> --admin-password <password>"
echo ""
echo "  2. Install apps to the site:"
echo "     podman-compose -f compose.yaml -f compose.override.yaml exec backend \\"
echo "       bench --site <your-site-name> install-app erpnext"
echo "     podman-compose -f compose.yaml -f compose.override.yaml exec backend \\"
echo "       bench --site <your-site-name> install-app airplane_mode"
echo ""
echo "  3. Access your site at: http://localhost:${HTTP_PUBLISH_PORT:-8080}"
echo ""
echo "Logs: podman-compose -f compose.yaml -f compose.override.yaml logs -f"
echo ""

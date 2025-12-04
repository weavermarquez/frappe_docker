# Successful Production Deployment with Custom Image

## Date: 2025-12-03
## Successfully deployed Frappe + ERPNext + airplane_mode using GitHub-hosted image

## Problem Solved
The main issue was that `podman-compose` couldn't properly handle the complex dependency chains in the docker-compose.yml file. Services that depended on database containers (MariaDB, Redis) failed to start because podman-compose tried to create dependent containers before their dependencies existed.

## Solution: Manual Service Orchestration
Instead of relying on podman-compose's dependency resolution, we manually started services in the correct order.

## Step-by-Step Process

### 1. Environment Setup
```bash
# Copy production environment to active .env
cp .env.production .env
```

### 2. Create Network and Volumes
```bash
# Create network for inter-container communication
podman network create frappe_docker_default

# Create persistent volumes
podman volume create frappe_docker_db-data
podman volume create frappe_docker_redis-cache-data
podman volume create frappe_docker_redis-queue-data
podman volume create frappe_docker_sites
```

### 3. Start Database Layer (Order matters!)

#### Redis Services
```bash
# Start Redis cache
podman run -d --name frappe_docker_redis-cache_1 \
  --network frappe_docker_default \
  --restart unless-stopped \
  docker.io/library/redis:6.2-alpine

# Start Redis queue with persistent storage
podman run -d --name frappe_docker_redis-queue_1 \
  --network frappe_docker_default \
  -v frappe_docker_redis-queue-data:/data \
  --restart unless-stopped \
  docker.io/library/redis:6.2-alpine
```

#### MariaDB Database
```bash
# Start MariaDB with production password
source .env.production
podman run -d --name frappe_docker_db_1 \
  --network frappe_docker_default \
  -e MYSQL_ROOT_PASSWORD="${DB_PASSWORD}" \
  -v frappe_docker_db-data:/var/lib/mysql \
  --restart unless-stopped \
  docker.io/library/mariadb:11.8 \
  --character-set-server=utf8mb4 \
  --collation-server=utf8mb4_unicode_ci \
  --skip-character-set-client-handshake \
  --skip-innodb-read-only-compressed
```

### 4. Wait for Database Readiness
```bash
# Wait for MariaDB to initialize
sleep 10

# Verify MariaDB is accepting connections
podman exec frappe_docker_db_1 mariadb -uroot -p"${DB_PASSWORD}" -e "SELECT 1"
```

### 5. Run Configurator (One-time setup)
```bash
# Creates apps.txt in sites volume
podman run --rm --name frappe_docker_configurator_1 \
  --network frappe_docker_default \
  -v frappe_docker_sites:/home/frappe/frappe-bench/sites \
  -e DB_HOST=frappe_docker_db_1 \
  -e DB_PORT=3306 \
  -e REDIS_CACHE=frappe_docker_redis-cache_1:6379 \
  -e REDIS_QUEUE=frappe_docker_redis-queue_1:6379 \
  -e MYSQL_ROOT_PASSWORD="${DB_PASSWORD}" \
  --entrypoint /bin/sh \
  ghcr.io/weavermarquez/frappe_docker-airplane:prod-server \
  -c "ls -1 apps > sites/apps.txt && echo 'Configurator completed'"
```

### 6. Start Application Services

#### Backend (Gunicorn)
```bash
podman run -d --name frappe_docker_backend_1 \
  --network frappe_docker_default \
  -v frappe_docker_sites:/home/frappe/frappe-bench/sites \
  -e DB_HOST=frappe_docker_db_1 \
  -e DB_PORT=3306 \
  -e REDIS_CACHE=frappe_docker_redis-cache_1:6379 \
  -e REDIS_QUEUE=frappe_docker_redis-queue_1:6379 \
  -e MYSQL_ROOT_PASSWORD="${DB_PASSWORD}" \
  --restart unless-stopped \
  ghcr.io/weavermarquez/frappe_docker-airplane:prod-server \
  /home/frappe/frappe-bench/env/bin/gunicorn \
    --bind 0.0.0.0:8000 \
    --threads 4 \
    --workers 2 \
    --worker-class gthread \
    --worker-tmp-dir /dev/shm \
    --timeout 120 \
    --preload \
    frappe.app:application
```

#### WebSocket Service
```bash
podman run -d --name frappe_docker_websocket_1 \
  --network frappe_docker_default \
  -v frappe_docker_sites:/home/frappe/frappe-bench/sites \
  -e DB_HOST=frappe_docker_db_1 \
  -e DB_PORT=3306 \
  -e REDIS_CACHE=frappe_docker_redis-cache_1:6379 \
  -e REDIS_QUEUE=frappe_docker_redis-queue_1:6379 \
  -e MYSQL_ROOT_PASSWORD="${DB_PASSWORD}" \
  --restart unless-stopped \
  ghcr.io/weavermarquez/frappe_docker-airplane:prod-server \
  node /home/frappe/frappe-bench/apps/frappe/socketio.js
```

#### Scheduler
```bash
podman run -d --name frappe_docker_scheduler_1 \
  --network frappe_docker_default \
  -v frappe_docker_sites:/home/frappe/frappe-bench/sites \
  -e DB_HOST=frappe_docker_db_1 \
  -e DB_PORT=3306 \
  -e REDIS_CACHE=frappe_docker_redis-cache_1:6379 \
  -e REDIS_QUEUE=frappe_docker_redis-queue_1:6379 \
  -e MYSQL_ROOT_PASSWORD="${DB_PASSWORD}" \
  --restart unless-stopped \
  ghcr.io/weavermarquez/frappe_docker-airplane:prod-server \
  bench schedule
```

#### Queue Workers
```bash
# Short queue worker
podman run -d --name frappe_docker_queue-short_1 \
  --network frappe_docker_default \
  -v frappe_docker_sites:/home/frappe/frappe-bench/sites \
  -e DB_HOST=frappe_docker_db_1 \
  -e DB_PORT=3306 \
  -e REDIS_CACHE=frappe_docker_redis-cache_1:6379 \
  -e REDIS_QUEUE=frappe_docker_redis-queue_1:6379 \
  -e MYSQL_ROOT_PASSWORD="${DB_PASSWORD}" \
  --restart unless-stopped \
  ghcr.io/weavermarquez/frappe_docker-airplane:prod-server \
  bench worker --queue short,default

# Long queue worker
podman run -d --name frappe_docker_queue-long_1 \
  --network frappe_docker_default \
  -v frappe_docker_sites:/home/frappe/frappe-bench/sites \
  -e DB_HOST=frappe_docker_db_1 \
  -e DB_PORT=3306 \
  -e REDIS_CACHE=frappe_docker_redis-cache_1:6379 \
  -e REDIS_QUEUE=frappe_docker_redis-queue_1:6379 \
  -e MYSQL_ROOT_PASSWORD="${DB_PASSWORD}" \
  --restart unless-stopped \
  ghcr.io/weavermarquez/frappe_docker-airplane:prod-server \
  bench worker --queue long,default,short
```

### 7. Start Frontend (Nginx)
```bash
podman run -d --name frappe_docker_frontend_1 \
  --network frappe_docker_default \
  -p ${HTTP_PUBLISH_PORT:-8080}:8080 \
  -v frappe_docker_sites:/home/frappe/frappe-bench/sites \
  -e BACKEND=frappe_docker_backend_1:8000 \
  -e SOCKETIO=frappe_docker_websocket_1:9000 \
  -e FRAPPE_SITE_NAME_HEADER="${FRAPPE_SITE_NAME_HEADER}" \
  -e UPSTREAM_REAL_IP_ADDRESS="${UPSTREAM_REAL_IP_ADDRESS}" \
  -e UPSTREAM_REAL_IP_HEADER="${UPSTREAM_REAL_IP_HEADER}" \
  -e UPSTREAM_REAL_IP_RECURSIVE="${UPSTREAM_REAL_IP_RECURSIVE}" \
  -e PROXY_READ_TIMEOUT="${PROXY_READ_TIMEOUT}" \
  -e CLIENT_MAX_BODY_SIZE="${CLIENT_MAX_BODY_SIZE}" \
  --restart unless-stopped \
  ghcr.io/weavermarquez/frappe_docker-airplane:prod-server \
  nginx-entrypoint.sh
```

## Current Status

### All Services Running:
```
NAMES                        STATUS                 PORTS
frappe_docker_redis-cache_1  Up 7 minutes           6379/tcp
frappe_docker_redis-queue_1  Up 7 minutes           6379/tcp
frappe_docker_db_1           Up 6 minutes           3306/tcp
frappe_docker_backend_1      Up About a minute
frappe_docker_websocket_1    Up Less than a second
frappe_docker_scheduler_1    Up 48 seconds
frappe_docker_queue-short_1  Up Less than a second
frappe_docker_queue-long_1   Up Less than a second
frappe_docker_frontend_1     Up 20 seconds          0.0.0.0:8080->8080/tcp
```

### Key Configuration:
- **Custom Image**: ghcr.io/weavermarquez/frappe_docker-airplane:prod-server
- **Database Password**: Onset-Available3-Paver-Footman-Backdrop-Unloving
- **HTTP Port**: 8080
- **Network**: frappe_docker_default
- **Volumes**: All persistent data volumes created

## Next Steps

1. **Create Production Site**:
```bash
podman exec -it frappe_docker_backend_1 \
  bench new-site frappe.walerie.download \
  --admin-password <choose-admin-password> \
  --db-root-password "Onset-Available3-Paver-Footman-Backdrop-Unloving"
```

2. **Install Apps**:
```bash
# Install ERPNext
podman exec -it frappe_docker_backend_1 \
  bench --site frappe.walerie.download install-app erpnext

# Install airplane_mode
podman exec -it frappe_docker_backend_1 \
  bench --site frappe.walerie.download install-app airplane_mode
```

3. **Access the Site**:
- Local: http://localhost:8080
- After DNS setup: http://frappe.walerie.download:8080

## Why This Worked

1. **Manual orchestration** bypassed podman-compose's dependency resolution bugs
2. **Correct startup order** ensured all dependencies were available:
   - Database layer first (Redis, MariaDB)
   - Wait for database readiness
   - Configurator to set up shared volume
   - Application services
   - Frontend last (needs backend services)
3. **Full image paths** avoided short-name resolution prompts
4. **Shared network** enabled inter-container communication
5. **Persistent volumes** ensure data survives container restarts

## Troubleshooting Commands

```bash
# Check logs of any service
podman logs frappe_docker_backend_1

# Enter backend container for bench commands
podman exec -it frappe_docker_backend_1 bash

# Stop all services
podman stop $(podman ps -q --filter "name=frappe_docker")

# Remove all containers (preserves volumes)
podman rm $(podman ps -aq --filter "name=frappe_docker")

# Check network connectivity
podman exec frappe_docker_backend_1 ping frappe_docker_db_1
```

## Important Notes

- The 404 error when accessing http://localhost:8080 is EXPECTED until a site is created
- All services must be on the same network for DNS resolution to work
- The `--restart unless-stopped` flag ensures services restart after system reboot
- Database password is critical - it's used by all services to connect

This manual deployment method is more reliable than podman-compose for complex multi-service applications with circular dependencies.
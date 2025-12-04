# Critical Fixes During Deployment

## Date: 2025-12-03
## Issues encountered and resolved after initial service deployment

## Issue 1: Site Creation Failed - Database Connection Error

### Error:
```
pymysql.err.OperationalError: (2003, "Can't connect to MySQL server on 'db' ([Errno -2] Name or service not known)")
```

### Root Cause:
The `common_site_config.json` file was using incorrect hostnames for database and Redis services. It had generic names like 'db', 'redis-cache', 'redis-queue' instead of the actual container names.

### Original (Incorrect) Configuration:
```json
{
 "db_host": "db",
 "db_port": 3306,
 "redis_cache": "redis://redis-cache:6379",
 "redis_queue": "redis://redis-queue:6379",
 "redis_socketio": "redis://redis-queue:6379",
 "socketio_port": 9000
}
```

### Fix Applied:
Updated `/home/frappe/frappe-bench/sites/common_site_config.json` inside the backend container to use actual container names:

```bash
podman exec frappe_docker_backend_1 sh -c 'cat > sites/common_site_config.json << EOF
{
 "db_host": "frappe_docker_db_1",
 "db_port": 3306,
 "redis_cache": "redis://frappe_docker_redis-cache_1:6379",
 "redis_queue": "redis://frappe_docker_redis-queue_1:6379",
 "redis_socketio": "redis://frappe_docker_redis-queue_1:6379",
 "socketio_port": 9000
}
EOF'
```

### Why This Happened:
- The configurator step that creates `common_site_config.json` assumes service names from docker-compose
- When manually creating containers, we used different naming convention (`frappe_docker_<service>_1`)
- Frappe uses these hostnames for internal container-to-container communication

## Issue 2: Partially Created Site

### Symptom:
- Site directory existed at `sites/frappe.walerie.download/`
- But database was never created
- Error: "Site frappe.walerie.download already exists"

### Investigation:
```bash
# Check if database exists
podman exec frappe_docker_db_1 mariadb -uroot -p"${DB_PASSWORD}" -e "SHOW DATABASES LIKE '%walerie%';"
# Result: Empty (no database created)

# Check site directory
podman exec frappe_docker_backend_1 ls -la sites/frappe.walerie.download/
# Result: Directory structure exists but incomplete
```

### Fix:
Removed the partially created site directory and recreated:
```bash
# Remove incomplete site
podman exec frappe_docker_backend_1 rm -rf sites/frappe.walerie.download

# Recreate with verbose output to see progress
podman exec -it frappe_docker_backend_1 \
  bench new-site frappe.walerie.download \
  --admin-password "AdminPass2025!" \
  --db-root-password "Onset-Available3-Paver-Footman-Backdrop-Unloving" \
  --verbose
```

## Issue 3: Container Name Resolution on Podman Network

### Important Discovery:
When manually creating containers on a Podman network, container names become the hostnames for inter-container communication. This is different from docker-compose which creates service aliases.

### Our Naming Convention:
- Database: `frappe_docker_db_1`
- Redis Cache: `frappe_docker_redis-cache_1`
- Redis Queue: `frappe_docker_redis-queue_1`
- Backend: `frappe_docker_backend_1`
- Frontend: `frappe_docker_frontend_1`
- WebSocket: `frappe_docker_websocket_1`
- Scheduler: `frappe_docker_scheduler_1`
- Queue Workers: `frappe_docker_queue-short_1`, `frappe_docker_queue-long_1`

### Network Verification:
```bash
# Test connectivity between containers
podman exec frappe_docker_backend_1 ping frappe_docker_db_1
# Success: Containers can resolve each other by name
```

## Issue 4: Redis Image Pull - Short Name Resolution

### Error:
```
Error: short-name resolution enforced but cannot prompt without a TTY
```

### Fix:
Used fully qualified image names:
```bash
# Instead of: redis:6.2-alpine
docker.io/library/redis:6.2-alpine

# Instead of: mariadb:11.8
docker.io/library/mariadb:11.8
```

## Key Differences from Standard Docker Compose Deployment

1. **Manual Container Orchestration**: Due to podman-compose dependency issues, we manually started each service
2. **Container Naming**: Used explicit names matching `frappe_docker_<service>_1` pattern
3. **Network DNS**: Container names become hostnames on the Podman network
4. **Configuration Override**: Had to manually update `common_site_config.json` after deployment
5. **Service Start Order**: Critical to start database layer first, wait for readiness, then application layer

## Successful Site Creation Output

After fixes, site creation succeeded with:
- Database created: `_53fdd08ac846ef39`
- User created: `_53fdd08ac846ef39`
- Frappe framework installed
- 100% DocTypes updated
- Warning about MariaDB 11.8 compatibility (can be ignored)
- Note: "Scheduler is disabled" - This is normal, scheduler runs as separate container

## Current Status After Fixes

✅ All services running correctly
✅ Database connections working
✅ Site created successfully at frappe.walerie.download
✅ Admin password set: AdminPass2025!
✅ Frontend accessible on port 8080

## Next Steps Ready
- Install ERPNext: `bench --site frappe.walerie.download install-app erpnext`
- Install airplane_mode: `bench --site frappe.walerie.download install-app airplane_mode`
- Access site at http://localhost:8080 or http://frappe.walerie.download:8080

## Lessons Learned

1. **Always verify network DNS resolution** when manually creating containers
2. **Check common_site_config.json** matches actual container names
3. **Use fully qualified image names** to avoid Podman's short-name prompts
4. **Site creation failures** may leave partial directories - clean up before retry
5. **Database password** must match across all service environment variables

## Commands for Future Troubleshooting

```bash
# Check all container names and status
podman ps --format "table {{.Names}}\t{{.Status}}"

# Verify database connection from backend
podman exec frappe_docker_backend_1 ping frappe_docker_db_1

# Check site configuration
podman exec frappe_docker_backend_1 cat sites/common_site_config.json

# Test database access
podman exec frappe_docker_db_1 mariadb -uroot -p"${DB_PASSWORD}" -e "SHOW DATABASES;"

# Check Redis connectivity
podman exec frappe_docker_backend_1 redis-cli -h frappe_docker_redis-cache_1 ping
```

## Why Manual Deployment Worked Better

1. **Full control** over service startup order
2. **Clear error messages** when things fail
3. **No dependency resolution bugs** from podman-compose
4. **Explicit container naming** prevents confusion
5. **Direct environment variable passing** ensures consistency
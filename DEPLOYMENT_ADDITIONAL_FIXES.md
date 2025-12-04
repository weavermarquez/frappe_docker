# Additional Deployment Issues and Solutions

## Date: 2025-12-04
## Issues encountered during site creation and access troubleshooting

---

## Issue 1: Site Returns "404 - Site Does Not Exist" After Creation

### Symptoms:
- Site was successfully created with `bench new-site`
- Database had 717 tables (fully populated)
- Site directory existed at `sites/frappe.walerie.download/`
- Site config files were correct
- HTTP requests returned "404 Not Found - frappe.walerie.download does not exist"

### Root Cause:
The site was created WITHOUT the critical `--mariadb-user-host-login-scope=%` flag. This caused the database user to be restricted to a specific container IP address instead of allowing connections from any host (`%`).

**Database user was created with host restriction:**
```sql
User: _53fdd08ac846ef39
Host: 10.89.0.6  -- Only this specific IP!
```

When the backend container (which has a different IP) tried to connect, it couldn't access the database, causing Frappe to think the site didn't exist.

### Solution:
When creating a site, ALWAYS use the `--mariadb-user-host-login-scope=%` flag:

```bash
podman exec -it frappe_docker_backend_1 \
  bench new-site frappe.walerie.download \
  --mariadb-user-host-login-scope='%' \
  --db-root-password "Onset-Available3-Paver-Footman-Backdrop-Unloving" \
  --admin-password "AdminPass2025!" \
  --install-app erpnext \
  --install-app airplane_mode
```

This creates the database user with `Host: %` allowing connections from any container on the network.

### Manual Fix (if site already created):
If you forgot the flag, you can manually grant access:
```bash
podman exec frappe_docker_db_1 mariadb -uroot -p"${DB_PASSWORD}" -e \
  "GRANT ALL PRIVILEGES ON \`_database_name\`.* TO '_database_user'@'%' IDENTIFIED BY 'user_password'; FLUSH PRIVILEGES;"
```

---

## Issue 2: Missing db_host in site_config.json

### Symptoms:
- Site exists but returns 404
- Database has proper user permissions
- Site directory structure is complete

### Root Cause:
When creating a site with the configurator or in certain conditions, the `site_config.json` may not include the `db_host` parameter, only containing:
```json
{
 "db_name": "_53fdd08ac846ef39",
 "db_password": "UD7baxJPzktNWyKe",
 "db_type": "mariadb"
}
```

Without `db_host`, Frappe defaults to `localhost` which doesn't work in a containerized environment.

### Solution:
Add the `db_host` to the site configuration:

```bash
podman exec frappe_docker_backend_1 \
  bench --site frappe.walerie.download set-config db_host frappe_docker_db_1
```

Or manually edit the file to include:
```json
{
 "db_host": "frappe_docker_db_1",
 "db_name": "_53fdd08ac846ef39",
 "db_password": "UD7baxJPzktNWyKe",
 "db_type": "mariadb"
}
```

---

## Issue 3: Containers Created But Not Started by podman-compose

### Symptoms:
- Running `podman-compose up -d` appears to succeed
- Only database services (MariaDB, Redis) are actually running
- Application containers show status "Created" instead of "Up"
- Command seems to hang or complete without starting all services

### Root Cause:
podman-compose has issues with complex dependency chains. It creates the containers successfully but fails to start them due to dependency resolution problems, particularly with services that have `depends_on` conditions like `service_healthy` or `service_completed_successfully`.

### Verification:
```bash
podman ps -a | grep frappe
# Shows containers in "Created" status instead of "Up"
```

### Solution:
After podman-compose creates the containers, manually start them in the correct order:

```bash
# Start configurator first (one-time setup)
podman start frappe_docker_configurator_1

# Wait a few seconds for it to complete
sleep 5

# Start all application services
podman start frappe_docker_backend_1 \
             frappe_docker_websocket_1 \
             frappe_docker_scheduler_1 \
             frappe_docker_queue-short_1 \
             frappe_docker_queue-long_1 \
             frappe_docker_frontend_1
```

### Why This Works:
- podman-compose properly sets up networking and environment variables
- Manual starting bypasses the broken dependency resolution
- Services can now find each other on the network

---

## Issue 4: Port 8080 Not Accessible from Internet

### Symptoms:
- Site works when accessing http://localhost:8080 from the server
- DNS resolves correctly to server IP
- Cannot access http://frappe.walerie.download:8080 from external networks
- Connection times out or is refused

### Root Cause:
Fedora Server firewall (firewalld) does not allow incoming connections on port 8080 by default. Only SSH, Cockpit, and DHCPv6 client are allowed.

### Verification:
```bash
sudo firewall-cmd --list-all
# Shows port 8080 is NOT in the ports list
```

### Solution:
Open port 8080 in the firewall permanently:

```bash
# Add port 8080 permanently
sudo firewall-cmd --permanent --add-port=8080/tcp

# Reload firewall to apply changes
sudo firewall-cmd --reload

# Verify port is now open
sudo firewall-cmd --list-ports
# Should show: 8080/tcp
```

### Important Notes:
- Changes must be made `--permanent` to survive reboots
- Always `--reload` after making changes
- If using a cloud provider (Hetzner, AWS, etc.), also check their security groups/firewall settings

### Testing External Access:
```bash
# From the server, test if port is open to the world
curl -I http://YOUR_PUBLIC_IP:8080

# Check if DNS resolves
nslookup frappe.walerie.download 8.8.8.8
```

---

## Issue 5: Environment Variables Not Passed to Containers

### Symptoms:
- Containers start but site is not recognized
- Services can't find each other on the network
- Configuration seems correct but doesn't work

### Root Cause:
When manually creating containers with `podman run`, environment variables from `.env.production` are not automatically loaded. The `SITES`, `FRAPPE_SITE_NAME_HEADER`, and other variables must be explicitly passed.

### Solution:
Always source the environment file before starting containers:

```bash
source .env.production

podman run -d --name frappe_docker_backend_1 \
  --network frappe_docker_default \
  -v frappe_docker_sites:/home/frappe/frappe-bench/sites \
  -e DB_HOST=frappe_docker_db_1 \
  -e DB_PORT=3306 \
  -e REDIS_CACHE=frappe_docker_redis-cache_1:6379 \
  -e REDIS_QUEUE=frappe_docker_redis-queue_1:6379 \
  -e MYSQL_ROOT_PASSWORD="${DB_PASSWORD}" \
  -e FRAPPE_SITE_NAME_HEADER="${FRAPPE_SITE_NAME_HEADER}" \
  -e SITES="${SITES}" \
  --restart unless-stopped \
  ghcr.io/weavermarquez/frappe_docker-airplane:prod-server \
  [command...]
```

### Why Use podman-compose Instead:
podman-compose automatically reads `.env` files and passes environment variables to containers. Even though it has dependency issues, it's still useful for:
1. Creating containers with proper environment variables
2. Setting up networking correctly
3. Managing volume mounts

Just start the containers manually after podman-compose creates them.

---

## Complete Working Deployment Sequence

### 1. Prepare Environment
```bash
cd /var/home/core/frappe_docker
cp .env.production .env
```

### 2. Start Services with podman-compose (creates containers)
```bash
podman-compose -f docker-compose.yml -f docker-compose.override.yml up -d
```

### 3. Wait for Database Services
```bash
# Check database is running
podman ps | grep db

# Wait ~10 seconds for MariaDB to initialize
sleep 10
```

### 4. Manually Start Application Containers
```bash
# Start configurator
podman start frappe_docker_configurator_1
sleep 5

# Start all application services
podman start frappe_docker_backend_1 \
             frappe_docker_websocket_1 \
             frappe_docker_scheduler_1 \
             frappe_docker_queue-short_1 \
             frappe_docker_queue-long_1 \
             frappe_docker_frontend_1
```

### 5. Create Site with Proper Flags
```bash
podman exec -it frappe_docker_backend_1 \
  bench new-site frappe.walerie.download \
  --mariadb-user-host-login-scope='%' \
  --db-root-password "Onset-Available3-Paver-Footman-Backdrop-Unloving" \
  --admin-password "AdminPass2025!" \
  --install-app erpnext \
  --install-app airplane_mode
```

### 6. Verify Site Configuration
```bash
# Check db_host is set
podman exec frappe_docker_backend_1 \
  cat sites/frappe.walerie.download/site_config.json

# Should include db_host field
# If missing, add it:
podman exec frappe_docker_backend_1 \
  bench --site frappe.walerie.download set-config db_host frappe_docker_db_1
```

### 7. Open Firewall Port
```bash
sudo firewall-cmd --permanent --add-port=8080/tcp
sudo firewall-cmd --reload
```

### 8. Verify Everything is Running
```bash
# Check all containers
podman ps --format "table {{.Names}}\t{{.Status}}"

# Test local access
curl -I http://localhost:8080

# Test with domain
curl -I -H "Host: frappe.walerie.download" http://localhost:8080
```

### 9. Access the Site
- URL: http://frappe.walerie.download:8080
- Username: Administrator
- Password: AdminPass2025!

---

## Key Takeaways

1. **Always use `--mariadb-user-host-login-scope=%`** when creating sites in containerized environments
2. **Verify `db_host` is set** in site_config.json
3. **podman-compose creates but may not start** - be prepared to start containers manually
4. **Firewall rules are critical** - port 8080 must be explicitly opened
5. **Environment variables matter** - ensure they're passed to containers
6. **DNS and firewall are separate** - both must be configured correctly for external access

---

## Useful Diagnostic Commands

```bash
# Check container status
podman ps -a | grep frappe

# Check firewall
sudo firewall-cmd --list-all

# Check DNS resolution
nslookup frappe.walerie.download 8.8.8.8

# Check database user permissions
podman exec frappe_docker_db_1 mariadb -uroot -p"${DB_PASSWORD}" \
  -e "SELECT User, Host FROM mysql.user WHERE User LIKE '%53fdd%';"

# Check site configuration
podman exec frappe_docker_backend_1 \
  cat sites/frappe.walerie.download/site_config.json

# Check if port is listening
ss -tlnp | grep 8080

# Test database connection from backend
podman exec frappe_docker_backend_1 \
  /home/frappe/frappe-bench/env/bin/python -c "
import pymysql
conn = pymysql.connect(
    host='frappe_docker_db_1',
    user='_database_user',
    password='user_password',
    database='_database_name'
)
print('Connected successfully!')
conn.close()
"

# Reset admin password if needed
podman exec -it frappe_docker_backend_1 \
  bench --site frappe.walerie.download set-admin-password "NewPassword123!"
```

---

## Prevention Checklist

Before creating a new site, verify:
- [ ] All containers are running (`podman ps`)
- [ ] Database is healthy (wait ~10 seconds after starting)
- [ ] Network exists (`podman network ls | grep frappe`)
- [ ] Volumes exist (`podman volume ls | grep frappe`)
- [ ] Environment variables are loaded (`echo $SITES`)
- [ ] Firewall port is open (`sudo firewall-cmd --list-ports`)

When creating site, always include:
- [ ] `--mariadb-user-host-login-scope='%'`
- [ ] `--db-root-password` with correct password
- [ ] `--admin-password` for Administrator account
- [ ] `--install-app` for each app needed

After creating site, verify:
- [ ] Site directory exists (`ls sites/`)
- [ ] Database has tables (`podman exec frappe_docker_db_1 mariadb ...`)
- [ ] site_config.json has `db_host` field
- [ ] Site accessible via curl with Host header
- [ ] Site accessible from external network

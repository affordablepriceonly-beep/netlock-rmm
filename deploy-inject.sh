#!/bin/bash
# deploy-inject.sh - Run on VPS or workstation with podman/docker

set -e

# Config
VPS_HOST="your-vps-host"      # Change this
VPS_USER="root"               # Change this
REMOTE_PATH="/home/netlock"

echo "=== Deploying NetLock Web Console Injection Layer ==="

# 1. Copy injection files to VPS
echo "Copying web-console-inject/ to VPS..."
scp -r current-deployment/web-console-inject/ ${VPS_USER}@${VPS_HOST}:${REMOTE_PATH}/

# 2. Update docker-compose.yml on VPS with correct paths
echo "Updating docker-compose.yml on VPS..."
ssh ${VPS_USER}@${VPS_HOST} << 'ENDSSH'
cd /home/netlock

# Backup original
cp docker-compose.yml docker-compose.yml.bak

# Replace web-console-inject section with correct paths
cat > /tmp/inject-patch.yml << 'EOF'
  web-console-inject:
    image: nginx:alpine
    container_name: netlock-web-console-inject
    volumes:
      - '/home/netlock/web-console-inject/nginx.conf:/etc/nginx/conf.d/default.conf:ro'
      - '/home/netlock/web-console-inject/netlock-custom.css:/usr/share/nginx/custom/netlock-custom.css:ro'
      - '/home/netlock/web-console-inject/netlock-custom.js:/usr/share/nginx/custom/netlock-custom.js:ro'
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    cap_add:
      - CHOWN
      - SETUID
      - SETGID
      - DAC_OVERRIDE
      - NET_BIND_SERVICE
    labels:
      - 'traefik.enable=true'
      - 'traefik.http.routers.webconsole.rule=Host(`remote.careersupportdesks.com`)'
      - 'traefik.http.routers.webconsole.entrypoints=websecure'
      - 'traefik.http.routers.webconsole.tls.certresolver=myresolver'
      - 'traefik.http.services.webconsole.loadbalancer.server.port=80'
      - 'traefik.http.routers.webconsole.priority=1'
    networks:
      netlock-network:
        ipv4_address: 172.18.0.7
    restart: always
    depends_on:
      - netlock-rmm-web-console
EOF

# Remove old inject section and insert new one
sed -i '/^  web-console-inject:/,/^  [a-z-]*:/ { /^  [a-z-]*:/!d; }' docker-compose.yml
sed -i '/^  netlock-rmm-web-console:/r /tmp/inject-patch.yml' docker-compose.yml
# Fix: remove duplicate netlock-rmm-web-console that got inserted before
sed -i '0,/^  netlock-rmm-web-console:/ { /^  netlock-rmm-web-console:/d; }' docker-compose.yml

echo "docker-compose.yml updated"
ENDSSH

# 3. Deploy on VPS
echo "Deploying on VPS..."
ssh ${VPS_USER}@${VPS_HOST} "cd /home/netlock && podman-compose up -d"

echo "=== Done! ==="
echo "Check: podman-compose logs -f web-console-inject"
echo "Custom CSS/JS served at: https://remote.careersupportdesks.com/custom/"
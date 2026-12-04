#!/bin/bash
# deploy-inject.sh - Run on VPS or workstation with podman/docker

set -e

# Config
VPS_HOST="your-vps-host"      # Change this
VPS_USER="root"               # Change this
REMOTE_PATH="/home/netlock"

echo "=== Deploying Dragon RMM Web Console Injection Layer ==="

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
    container_name: dragon-web-console-inject
    volumes:
      - '/home/netlock/web-console-inject/nginx.conf:/etc/nginx/conf.d/default.conf:ro'
      - '/home/netlock/web-console-inject/dragon-custom.css:/usr/share/nginx/custom/dragon-custom.css:ro'
      - '/home/netlock/web-console-inject/dragon-custom.js:/usr/share/nginx/custom/dragon-custom.js:ro'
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
      - 'traefik.http.routers.dragonconsole.rule=Host(`remote.careersupportdesks.com`)'
      - 'traefik.http.routers.dragonconsole.entrypoints=websecure'
      - 'traefik.http.routers.dragonconsole.tls.certresolver=myresolver'
      - 'traefik.http.services.dragonconsole.loadbalancer.server.port=80'
      - 'traefik.http.routers.dragonconsole.priority=1'
    networks:
      dragon-network:
        ipv4_address: 172.18.0.7
    restart: always
    depends_on:
      - dragon-rmm-web-console
EOF

# Remove old inject section and insert new one
sed -i '/^  web-console-inject:/,/^  [a-z-]*:/ { /^  [a-z-]*:/!d; }' docker-compose.yml
sed -i '/^  dragon-rmm-web-console:/r /tmp/inject-patch.yml' docker-compose.yml
# Fix: remove duplicate dragon-rmm-web-console that got inserted before
sed -i '0,/^  dragon-rmm-web-console:/ { /^  dragon-rmm-web-console:/d; }' docker-compose.yml

echo "docker-compose.yml updated"
ENDSSH

# 3. Deploy on VPS
echo "Deploying on VPS..."
ssh ${VPS_USER}@${VPS_HOST} "cd /home/netlock && podman-compose up -d"

echo "=== Done! ==="
echo "Check: podman-compose logs -f web-console-inject"
echo "Custom CSS/JS served at: https://remote.careersupportdesks.com/custom/"
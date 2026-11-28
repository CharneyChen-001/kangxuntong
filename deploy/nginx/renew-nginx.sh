#!/bin/sh
# 仅在 Nginx 运行时重载，避免回退到 Caddy 后抢占端口。
# Reload only a running Nginx service; do not start it after a rollback to Caddy.
set -eu
if /usr/bin/systemctl is-active --quiet nginx; then
    /usr/sbin/nginx -t
    /usr/bin/systemctl reload nginx
fi

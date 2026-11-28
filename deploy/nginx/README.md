# 康讯通官网部署与恢复 / Deployment and recovery

## 当前运行方式

- 主域名：`https://cavityfilter.com`。
- `www.cavityfilter.com`、`cavityfilters.com`、`www.cavityfilters.com` 的 HTTPS，以及四个域名的 HTTP，均以 301 跳到主域名 HTTPS，保留路径与查询参数。
- HTTP 的 `/.well-known/acme-challenge/` 是证书验证例外，不跳转。
- 当前源站公网 IPv4：`198.44.6.82`；IP 的 HTTP 保留网站预览。
- 网站目录：`/home/ubuntu/CodeSpace/Kangxuntong/website`；只将此目录作为公开根目录。
- 服务：Ubuntu 24.04、Nginx、Certbot webroot。Cloudflare 提供代理与缓存，SSL/TLS 使用“完全（严格）”。
- Nginx 与 Certbot 定时器开机启用；Caddy 停止且不随开机启动，暂时保留供回退。
- 测试站点 `test.fwqabc.com` 已移除，不应从历史配置恢复。

**网站内容与部署配置分别恢复。** `website/` 已于 2026-11-28 从当前新服务器同步，共 675 个文件；同步时逐文件核对了源站 SHA-256。恢复时使用经确认发布的完整提交或经校验的网站备份，并按本文重新配置服务器。后续若线上再次单独更新，应先核对版本再部署。

本次同步另修复了阿拉伯语、西班牙语、葡萄牙语和俄语 `products/vhf-uhf-duplexers.html` 中共 8 处 PDF 相对路径；这 4 个页面是相对于下载时源站快照的额外改动。

| 文件 | 用途 |
| --- | --- |
| `kangxuntong-domains.conf` | 正式 HTTPS、主域名、301 和证书验证路径 |
| `kangxuntong-ip.conf` | 当前公网 IP 的 HTTP 预览 |
| `kangxuntong-bootstrap.conf` | 尚无证书的新服务器首次签发使用 |
| `renew-nginx.sh` | 证书续期成功后检查配置并重载 Nginx |

以下命令在目标 Ubuntu 服务器的 Bash 中执行，需要 sudo。新机恢复与已有 Caddy 的切换是两条流程，不能直接在占用端口的 Caddy 上启动 Nginx。

## 一、新服务器恢复 / Fresh server

### 1. 准备目录与网站

确认云防火墙及服务器允许 TCP 80、443。先将本部署目录复制到新机的 `/home/ubuntu/CodeSpace/Kangxuntong/deploy/nginx`，并准备可信的网站备份。

```bash
id ubuntu >/dev/null 2>&1 || sudo adduser --disabled-password --gecos "" ubuntu
sudo install -d -o ubuntu -g ubuntu -m 0755 /home/ubuntu/CodeSpace
sudo install -d -o ubuntu -g ubuntu -m 0755 /home/ubuntu/CodeSpace/Kangxuntong
sudo chmod o+x /home/ubuntu

# 使用包含 website/ 顶层目录的可信备份 / Use a trusted archive containing website/.
read -rp '网站备份绝对路径：' site_backup
sudo tar -tzf "$site_backup" | head
# 确认归档内容后恢复；目标机已有网站时先另行备份。
sudo tar -xzf "$site_backup" -C /home/ubuntu/CodeSpace/Kangxuntong
sudo chown -R ubuntu:ubuntu /home/ubuntu/CodeSpace/Kangxuntong/website
sudo find /home/ubuntu/CodeSpace/Kangxuntong/website -type d -exec chmod 0755 {} +
sudo find /home/ubuntu/CodeSpace/Kangxuntong/website -type f -exec chmod 0644 {} +
test -r /home/ubuntu/CodeSpace/Kangxuntong/website/zh/index.html
```

### 2. 安装并启动证书引导配置

以下步骤只用于没有其他网站服务占用端口的新机。不要在其他业务服务器上覆盖已有站点。

```bash
sudo apt-get update
sudo apt-get install -y nginx certbot
cd /home/ubuntu/CodeSpace/Kangxuntong/deploy/nginx
sudo install -d -m 0755 /var/lib/letsencrypt/.well-known/acme-challenge

read -rp '目标服务器公网 IPv4：' site_ip
site_ip=$(python3 -c 'import ipaddress,sys; print(ipaddress.IPv4Address(sys.argv[1]))' "$site_ip") || exit 1
sed "s/server_name 198[.]44[.]6[.]82;/server_name $site_ip;/" kangxuntong-ip.conf |
    sudo tee /etc/nginx/sites-available/kangxuntong-ip.conf >/dev/null
sudo install -m 0644 kangxuntong-bootstrap.conf /etc/nginx/sites-available/kangxuntong-domains.conf

# 新机的默认站点链接移到备份目录，不删除配置 / Preserve the default site.
restore_backup="/var/backups/kangxuntong-restore-$(date -u +%Y%m%dT%H%M%SZ)"
sudo install -d -m 0700 "$restore_backup"
if [ -L /etc/nginx/sites-enabled/default ]; then
    sudo mv /etc/nginx/sites-enabled/default "$restore_backup/default-enabled"
fi
sudo ln -sfn /etc/nginx/sites-available/kangxuntong-ip.conf /etc/nginx/sites-enabled/kangxuntong-ip.conf
sudo ln -sfn /etc/nginx/sites-available/kangxuntong-domains.conf /etc/nginx/sites-enabled/kangxuntong-domains.conf
sudo nginx -t && sudo systemctl enable --now nginx
sudo systemctl reload nginx
```

引导配置的普通域名请求暂时返回 503，只提供 HTTP 验证文件。正式配置需要先有证书，不能提前启用。

### 3. DNS、Cloudflare 和证书签发

两个域名区域各有 `@`、`www` 两条记录，均指向目标公网 IPv4。橙云代理可以保持开启；不要保留指向旧源站的 DNS-only AAAA 记录。Cloudflare 公布的边缘 IPv6 地址不是旧源站地址，无需删除。

- SSL/TLS 保持“完全（严格）”；首次建站无证书期间 HTTPS 尚不能正常访问，先完成 HTTP 验证和签发。
- “始终使用 HTTPS”保持关闭，让源站处理到主域名的一次跳转。
- 不要对 `/.well-known/acme-challenge/` 设置缓存、访问挑战或阻断规则。
- 主域名现有缓存规则保留：GET/HEAD、空查询参数、排除证书验证路径；符合缓存条件，边缘 TTL 优先使用源站头，浏览器 TTL 接受源服务器 TTL。
- 先通过公网确认四个域名的验证文件可读取，再申请证书。

```bash
printf 'kangxuntong-acme-ready\n' | sudo tee /var/lib/letsencrypt/.well-known/acme-challenge/kangxuntong-nginx-check >/dev/null
for host in cavityfilter.com www.cavityfilter.com cavityfilters.com www.cavityfilters.com; do
    curl --fail --silent --show-error "http://$host/.well-known/acme-challenge/kangxuntong-nginx-check"
done

sudo certbot certonly --webroot -w /var/lib/letsencrypt \
    --cert-name kangxuntong \
    -d cavityfilter.com -d www.cavityfilter.com \
    -d cavityfilters.com -d www.cavityfilters.com \
    --non-interactive --agree-tos --register-unsafely-without-email
```

命令会同意 ACME 服务条款并创建无邮件联系人的账户；如需要通知，可改为使用由维护人确认的 `--email` 参数。私钥由新机自行生成，保存在 `/etc/letsencrypt/`，不要从仓库恢复私钥。

### 4. 正式配置和自动续期

```bash
sudo install -m 0644 kangxuntong-domains.conf /etc/nginx/sites-available/kangxuntong-domains.conf
sudo install -d -m 0755 /etc/letsencrypt/renewal-hooks/deploy
sudo install -m 0755 renew-nginx.sh /etc/letsencrypt/renewal-hooks/deploy/renew-nginx.sh
sudo nginx -t && sudo systemctl reload nginx
sudo systemctl enable --now certbot.timer
sudo certbot renew --cert-name kangxuntong --dry-run --run-deploy-hooks --non-interactive --no-random-sleep-on-renew
sudo systemctl list-timers certbot.timer --no-pager
```

只有续期成功才执行部署钩子。钩子只重载正在运行的 Nginx，不会在回退到 Caddy 后自行启动 Nginx。续期使用同一个 webroot，HTTP 验证路径必须一直可访问。

## 二、已有 Caddy 时切换 / Migration from Caddy

当前生产已完成此流程，以下供重建或再次迁移时参考。

1. 备份当前 Caddy 配置和完整网站，并逐文件校验归档；记录服务启动状态。
2. 在安装前 `sudo systemctl mask nginx.service`，防止安装过程抢占端口。然后安装 Nginx、Certbot；此时 Caddy 继续运行。
3. 在 Caddy 四个域名的 HTTP 配置内增加如下处理，只在普通请求上做 301；验证路径使用专用 webroot：

```caddyfile
handle /.well-known/acme-challenge/* {
    root * /var/lib/letsencrypt
    file_server
}
handle {
    redir https://cavityfilter.com{uri} 301
}
```

4. `caddy validate` 通过后重载；完成四个公网验证路径检查，再运行第一节的 `certbot certonly --webroot`。
5. 安装正式 Nginx 配置和续期钩子，检查 `nginx -t`、证书 SAN 四个域名及 www-data 读取权限。
6. 执行 `sudo systemctl unmask nginx.service`，再停止 Caddy、启动 Nginx。两者不能同时监听 80、443；出现关键失败立即按下节回退。
7. 源站与公网验收通过后启用 Nginx 开机启动、禁用 Caddy 开机启动，并完成续期演练。暂时保留 Caddy 程序、配置和它自己的证书数据用于回退，不将其复制入库。

## 三、验证 / Verification

先检查运行状态和源站证书，再检查公网。Cloudflare 缓存命中不能证明源站正常，必须包含查询参数及直连源站测试。

```bash
sudo nginx -t
systemctl is-active nginx
systemctl is-enabled nginx
systemctl is-active caddy
systemctl is-enabled caddy
sudo openssl x509 -in /etc/letsencrypt/live/kangxuntong/fullchain.pem -noout -dates -ext subjectAltName

# 将变量设为本次目标公网 IP / Set the current origin IP.
site_ip=198.44.6.82
path="/zh/products/kxt-bf-703748.html?verify=$(date +%s)&ref=A%2FB"
for host in cavityfilter.com www.cavityfilter.com cavityfilters.com www.cavityfilters.com; do
    for scheme in http https; do
        curl -sS -o /dev/null -w "$scheme://$host %{http_code} %{redirect_url}\n" "$scheme://$host$path"
    done
    curl --noproxy '*' --resolve "$host:443:$site_ip" -sSI "https://$host$path"
done
curl --fail --silent --show-error "http://$site_ip/zh/" >/dev/null
for path in / /zh/ /ru/ /es/ /pt/ /ar/ /css/site.css /js/site.js /assets/hero.jpg /assets/fonts/NotoSans-Regular.woff2 /datasheets/KXT-BF-703748.pdf; do
    curl -sS -o /dev/null -w "$path %{http_code}\n" "https://cavityfilter.com$path"
done
```

预期：主域名 HTTPS 返回 200；其余域名及所有域名的普通 HTTP 请求返回 301，Location 完整保留路径和查询参数。证书验证路径返回文件内容，丢失的验证文件返回 404。Cloudflare 缓存允许首次 MISS，重复访问可观察 HIT；带查询参数的页面用于检查实时回源。资源下载只读验证，不实际提交询盘表单。

当前配置监听源站 IPv4。Cloudflare 可以向访客提供 IPv6；若以后改为 DNS-only IPv6，需要另行配置源站 IPv6 地址和 Nginx IPv6 监听。

## 四、回退与历史备份 / Rollback and backups

本次切换备份位于新服务器：
`/var/backups/kangxuntong-nginx-20261128T041754Z`（目录时间为 UTC，对应纽约日期 2026-11-27）。

其中 `website.tar.gz` 和 `website-sha256.json` 保存并校验 675 个网站文件，`Caddyfile.original` 为切换前配置，`Caddyfile.acme` 为增加 HTTP 验证路径后的配置，`nginx-before/` 为安装后、部署前的 Nginx 配置。证书私钥不在这些项目备份中。备份仍在该服务器，整机损坏恢复前须另行将网站和非敏感配置备份保存到独立位置。

若在当前服务器回退到 Caddy：

```bash
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile || exit 1
sudo systemctl stop nginx
if sudo systemctl start caddy; then
    sudo systemctl enable caddy
    sudo systemctl disable nginx
else
    sudo systemctl start nginx
    exit 1
fi
```

回退后重复四域名验收。当前保留的 Caddy 配置包含 ACME webroot 路径，所以 Certbot 定时器仍可验证；Nginx 重载钩子在 Nginx 未运行时跳过。不要恢复包含已删除测试站点 import 的更早 Caddy 配置。

旧服务器 `104.153.100.215` 的康讯通站点已停用，整台服务器未关闭。旧代码保留在 `/CodeSpace/Kangxuntong/website`，旧备份在 `/var/backups/kangxuntong/disabled-20261127T114823Z`，原 Nginx 配置保留在 sites-available，启用链接保存在备份的 `enabled-links/`。只有明确决定回迁时才恢复这些链接，并重新检查证书有效期、DNS 和 Cloudflare 回源；不要将旧目录模板用于当前源站。

## 五、入库边界与参考 / Repository scope and references

只提交站点配置、续期脚本和部署说明。禁止提交证书、私钥、密码、令牌、ACME 账户、内网地址、服务器备份和 Caddy 运行数据；`.gitignore` 提供对应排除规则。公网 IP、域名和证书路径可以记录，路径不是私钥内容。

- [Certbot 官方文档：webroot、续期及钩子](https://eff-certbot.readthedocs.io/en/stable/using.html)
- [Nginx 官方文档：location 与静态文件](https://nginx.org/en/docs/http/ngx_http_core_module.html#location)

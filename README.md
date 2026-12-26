# GitHub Actions → GHCR：aria2+AriaNg 自动发布，主机只拉取

这套方案把“维护镜像”和“使用镜像”分开：

```text
GitHub 仓库（本目录内容，建议 public、默认分支 main）
  ├── images/aria2-ariang/                    自建镜像的唯一源码
  └── .github/workflows/publish-aria2-ariang.yml
             │
             │ push(main) / 每天定时 / 手动 Run workflow
             ▼
GitHub-hosted runner
  ├── Alpine 3.23 最新补丁 + 仓库当前 aria2/Caddy
  ├── AriaNg 官方 GitHub 最新正式 Release + 官方 SHA-256 校验
  ├── docker build --pull --no-cache --platform linux/amd64
  └── 对比“源码指纹 + 镜像内实际安装包版本”，无变化不推送
             │ 成功才推送
             ▼
ghcr.io/<小写 owner>/aria2-ariang:latest
ghcr.io/<小写 owner>/aria2-ariang:build-YYYYMMDD-<run_number>   # 不可变回退标签
             │
             ▼
Dockge 主机 deploy/aria2-rclone/compose.yaml
  ├── aria2-ariang：image 指向 GHCR latest，不再有 build:
  └── rclone：继续直接使用官方 rclone/rclone:latest（Docker Hub）
```

**主机不需要 timer、不需要构建工具链、不需要 Docker socket 给应用容器。**
平时在 Dockge 点 **Update/更新**，Compose 会分别检查 GHCR 与 Docker Hub；
哪个上游镜像 digest 变了才重建哪个容器。

## 仓库文件

```text
aria2-rclone-ghcr/
├── .github/workflows/publish-aria2-ariang.yml
├── images/aria2-ariang/
│   ├── Dockerfile
│   ├── entrypoint.sh
│   ├── aria2.conf.template
│   ├── Caddyfile
│   └── .dockerignore
├── deploy/aria2-rclone/                  # 只有这部分复制到 Dockge 主机
│   ├── compose.yaml
│   ├── .env.example
│   ├── .gitignore
│   └── secrets/.gitkeep
└── README.md
```

仓库本身不保存真实 `.env`、RPC 密钥、rclone 密码、OpenList 账号或任何 PAT。

## 工作流行为

- **触发**：每天北京时间约 02:17（UTC `17 18 * * *`）；push 到 `main` 且改动
  `images/aria2-ariang/**` 或该 workflow；或在 Actions 页面手动 Run workflow。
- **权限**：顶层仅 `contents: write`（记录构建状态/心跳）和 `packages: write`；
  使用 GitHub 自动注入、运行后失效的 `GITHUB_TOKEN`，无需个人 PAT。
  `actions/checkout` 固定到 v7.0.1 的完整提交
  `3d3c42e5aac5ba805825da76410c181273ba90b1`；其他步骤用 runner 自带 Docker/Bash/JQ。
- **取最新稳定内容**：每次构建 `alpine:3.23` 拉当前补丁，`apk add` 取当前稳定
  仓库包；AriaNg 查询 `releases/latest`，只接受 `x.y.z` 正式版、名为
  `AriaNg-<版本>.zip` 的官方资产，要求 Release API 带 `sha256:` digest，
  下载后 `sha256sum -c` 通过才继续。不追 Alpine edge、AriaNg 预发布、rclone beta。
- **GitHub API 认证**：查询 AriaNg Release 时通过 BuildKit secret 使用本次 run 的临时
  `GITHUB_TOKEN`（只挂载在构建阶段，不写入镜像层），避免公共 runner 未认证 API
  被共享 IP 限流触发 403。本地手动构建需要
  `--secret id=github_token,env=GITHUB_TOKEN`；GitHub Actions 自动提供。
- **只有真实变化才推 `latest`**：镜像嵌入源码指纹 label；CI 再对镜像内
  `/etc/ariang-version` 与 `apk info --no-network -v` 的已安装包版本清单计算
  运行时指纹。和远端 `latest` 的“源码指纹 + 运行时指纹”相同就跳过 push，
  Dockge 不会每天看到无意义更新。Alpine 安全回移导致包版本变化时会检测到。
- **安全失败**：AriaNg 校验/下载失败、Alpine 或仓库不可达、构建失败等都不会
  推进 `latest`；GHCR 上旧镜像保留。只有成功后才先推不可变 `build-…` 标签，
  再推 `latest`。
- **状态与活跃心跳**：成功发布或首次运行会更新
  `.github/build-state/aria2-ariang.json` 并提交回当前分支；没有变化时至少每
  14 天刷新一次 `last_checked_at`。该文件不在 workflow 的 push 触发路径中，
  不会造成构建循环；提交活动也让公开仓定时任务不会因 60 天无活动被停用。
  若分支保护阻止 bot 推送，构建仍成功但日志会显示 warning；此时需允许
  GitHub Actions 写入或定期手动触发。GitHub 可能随策略调整停用长期空闲仓的
  schedule，保留手动 `workflow_dispatch` 兜底。

## GitHub 侧一次性操作

1. 在 GitHub 建一个空仓库，建议 **Public**、默认分支 `main`（名称任意，
   镜像名固定用 `aria2-ariang`）。公开仓库的官方 runner 标准额度足够这类
   小型定时构建；工作流不包含任何秘密。
2. 将本目录内容放到仓库根，提交推送到 `main`：

   ```sh
   git init -b main
   git add .
   git commit -m "Add aria2-ariang image publisher and Dockge deployment"
   git remote add origin git@github.com:<owner>/<repo>.git
   git push -u origin main
   ```

3. 打开仓库 **Actions → Publish aria2-ariang image**，首次 push 会自动运行；
   也可点 **Run workflow**。成功日志末尾会显示 `Result: published`、版本指纹。
   首次运行后仓库里会出现 bot 的 `chore: update aria2-ariang image build state` 提交。
4. 打开 GitHub 右上角头像 → **Packages → aria2-ariang → Package settings →
   Change visibility → Public**。首次发布 GHCR 包默认是 Private；不改 Public
   而保持 Private 的话，主机需用只含 `read:packages` 的 PAT 登录 `ghcr.io`，
   不要把这个 PAT 写进 Compose/仓库。
5. 记下小写 `owner`。GHCR 镜像是
   `ghcr.io/<owner>/aria2-ariang:latest`，回退标签是
   `ghcr.io/<owner>/aria2-ariang:build-YYYYMMDD-<run_number>`。

## Dockge 主机部署

只把 `deploy/aria2-rclone/` 复制到主机的
`/usr/local/dockers/dockge/stacks/aria2-rclone/`。该主机实际是 Debian 12
bookworm（SSH 别名 `debian11`），已有 `bridge-my`、OpenList、`/mnt/sync` CIFS。
主机侧**没有** timer、没有 Dockerfile、没有 build。

```sh
STACK=/usr/local/dockers/dockge/stacks/aria2-rclone

# 本版容器默认 root：配置目录归 root 即可。
install -d -m 700 /usr/local/dockers/aria2-ariang/config \
  /usr/local/dockers/rclone/config
install -d -o 1000 -g 1000 -m 755 \
  /mnt/sync/Download/Aria2 /mnt/sync/Download/Rclone

cp -n "$STACK/.env.example" "$STACK/.env"
# 编辑 .env：GHCR_OWNER 改成小写 GitHub 用户名/组织名；LAN_IP 默认 192.168.31.18。
GUI_PASS="$(openssl rand -hex 24)"
sed -i "s/^RCLONE_GUI_PASS=.*/RCLONE_GUI_PASS=${GUI_PASS}/" "$STACK/.env"
unset GUI_PASS
chmod 600 "$STACK/.env"

openssl rand -hex 32 > "$STACK/secrets/aria2_rpc_secret"
chown root:root "$STACK/secrets/aria2_rpc_secret"
chmod 400 "$STACK/secrets/aria2_rpc_secret"
```

检查变量及拉取（只验证，不启动）：包若私有，先
`docker login ghcr.io -u <github用户名>`，用 read-only PAT。

```sh
cd "$STACK"
docker compose config --quiet
docker compose pull
```

然后在浏览器 `http://192.168.31.18:5001` 的 Dockge 中部署新栈 `aria2-rclone`。
后续日常更新直接点该栈的 Update/Deploy；Compose 的 `pull_policy: always`
让两个服务都检查远端镜像，未变化则保留原容器。

沿用上一版的运行参数：

- `aria2-ariang`：GHCR 自建镜像，容器默认 root，只读根，Caddy 已在镜像内，
  **不需要 nginx**。页面 `http://192.168.31.18:6800/`，首次在 AriaNg
  **设置 → RPC** 填秘密文件里的密钥。容器内 aria2 RPC 仅回环；下载写到
  `/data/Download/Aria2`（宿主 `/mnt/sync/Download/Aria2`）。
- `rclone`：官方 `rclone/rclone:latest`，容器默认 root、只读根，官方 Web GUI
  在 `:5522`、已认证 RC API `:5533`，两者只绑 LAN_IP。配置持久化在
  `/usr/local/dockers/rclone/config/rclone.conf`。在 GUI 建 WebDAV remote：
  URL `http://openlist:5244/dav`、Vendor `other`、填 OpenList 账号。
- 复制命令（目标为 Rclone 叶子目录）：

  ```sh
  docker exec -it rclone rclone copy openlist:/ /data/Download/Rclone \
    --create-empty-src-dirs --transfers 4 --checkers 8 \
    --retries 5 --low-level-retries 10 --stats 30s --stats-one-line -P
  ```

- **挂载隔离**：Compose 只把两个叶子目录分别挂进容器，不再悬挂载整个 `/mnt/sync`：
  - `aria2-ariang`：`/mnt/sync/Download/Aria2` → `/data/Download/Aria2`
  - `rclone`：`/mnt/sync/Download/Rclone` → `/data/Download/Rclone`

  两个容器只能读写各自输出目录，彼此看不到对方目录，也看不到 `/mnt/sync` 根下的 `Backup`、`Share`、`Sync`、`Temp`。两个叶子目录必须保持可写（不要加 `:ro`，否则下载/复制会失败）；容器内 `/data/Download/Aria2` 路径不变，aria2 配置和 rclone remote 无需改动；rclone 复制目标使用 `/data/Download/Rclone`。

查看当前实际版本：

```sh
docker exec aria2-ariang sh -c 'printf "AriaNg "; cat /etc/ariang-version; aria2c --version | head -1; caddy version'
docker exec rclone rclone version | head -2
docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$(docker inspect -f '{{.Image}}' aria2-ariang)"
```

## 更新、回退与边界

- 上游出现新版本 → Actions 下次构建检测到指纹变化 → 推新 `latest` 和不可变
  `build-…` → 你下次在 Dockge 点更新时拉取。不点更新，运行中的容器不会自己换。
- 回退 aria：把 `compose.yaml` 中 aria 镜像从 `:latest` 改为上一成功的
  `:build-YYYYMMDD-<run_number>`，在 Dockge 重新部署；确认后改回 `:latest`。
  GHCR 上不要删除要保留的回退标签。回退 rclone 可临时把 `image` 改为上一个
  核对过的官方版本标签（例如 `rclone/rclone:1.76.1`），再改回 `latest`。
- GitHub-hosted 构建每天无缓存重装当前稳定包，不用维护本地补丁列表；
  `alpine:3.23` 是受支持稳定分支，当前支持到 2027-11-01，到期前把
  `images/aria2-ariang/Dockerfile` 的 `ALPINE_VERSION` 改到下一稳定版本并
  看 CI 成功即可。这是基础发行版生命周期切换，约一年一次。
- 更新自动跟随上游正式版，CI 只验证构建/哈希/页面可运行，不等于逐版人工
  审查所有上游变更。保留不可变标签，新版本有功能回归时可回退。
- 两个入口仍只绑定 LAN_IP，不暴露公网；Rclone RC 是无认证等同容器内命令
  执行级别能力，`.env`、rclone.conf、RPC 密钥按敏感信息保护。

## 本次验证范围

2026-12-26 已实际校验：

- workflow YAML 可解析；抽出的 Bash 脚本经 `bash -n`；生产拉取 Compose
  `docker compose config --quiet` 通过，确认 `build` 段不存在、默认 root、
  `pull_policy: always`。
- 用本目录最终 Dockerfile 在 `debian11` 临时构建（未推送任何 registry）：
  `--pull --no-cache` 成功，动态解析到 AriaNg **1.3.15** 官方 SHA-256 校验通过；
  镜像内实测 aria2 **1.37.0-r1**、Caddy **2.11.4-r0**；源码指纹 label 可读，
  运行时包版本指纹两次一致。测试容器、镜像、临时文件已清理。
- 运行时指纹命令最初在断网探针发现 `apk info -v` 会尝试联网；已改成
  `apk info --no-network -v 2>/dev/null` 并实测 rc=0、版本清单稳定。
- **没有真的创建 GitHub 仓库、登录 GHCR 或执行远端 push**（当前没有 repo/owner
  和凭据），因此 GitHub 服务端上的 schedule、私有/公开可见性设置需按上面
  步骤完成。生产 Dockge 栈、主机 timer、现有容器、SMB 挂载均未改动。

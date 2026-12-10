# Mine Skin · 私域 Minecraft 皮肤站

Go 实现的 Minecraft 皮肤站（标准库 `net/http` + `modernc.org/sqlite`）：贴图的浏览 / 收藏 / 上传与实时 3D 预览，外加 Yggdrasil（authlib-injector 兼容）认证。前后端经 `go:embed` 编成一个静态二进制，运行时不依赖外部文件，界面与接口文案支持中英两档。

参考了项目 [Blessing Skin Server](https://github.com/bs-community/blessing-skin-server)。3D 预览用 [skinview3d](https://github.com/bs-community/skinview3d)（npm 依赖），界面是 [Vue 3](https://vuejs.org/) 单文件组件 + TypeScript，由 Vite 打包（源码在 `frontend/`）。

相关库均内嵌，不请求 CDN。

许可 GPL-3.0，见 [LICENSE](LICENSE)。

## 1. 页面

- `/` 皮肤库主页：点卡片选中并预览（琥珀色线框），按「保存更改」才真正装备（绿色线框），按「撤销」丢弃未保存的选择

![皮肤库](docs/screenshot-library.png)
![上传皮肤](docs/screenshot-upload.png)

- `/auth` 登录，不开放注册

![登录页](docs/screenshot-auth.png)

- `/maintain` 管理员维护：账号的增删改（UUID、账号名、密码、游戏内名称、身份组）

![用户管理](docs/screenshot-maintain.png)

## 2. 快速开始

需要 Go 1.27.5、Node 26.15.0、pnpm 12.28.0。

```bash
# 前端产物（go:embed 需要）
pnpm --dir frontend install --frozen-lockfile
pnpm --dir frontend build

# 以仓库根的 .data 为 DATA_DIR 启动；首次启动建号 admin，密码随机生成后打在启动日志里
DATA_DIR=./.data go run .
```

Windows PowerShell 把赋值写成 `$env:DATA_DIR = './.data'; go run .`（其余环境变量同理）。打开 <http://127.0.0.1:8080>，未登录会跳转 `/auth`；前台运行时 Ctrl+C 停止服务。

```bash
INIT_PASSWORD='dev_pass_123' DATA_DIR=./.data go run .      # 覆盖开发密码（仅首次建号时生效；只收字母 / 数字 / 下划线）
DATA_DIR=./.data_temp PORT=10080 go run .                   # 换数据目录与端口另起一份
```

构建产物在 `dist/`（不入库），前端产物在 `frontend/dist/`（编译时才被 `go:embed` 嵌进二进制）：

```bash
CGO_ENABLED=0 GOOS=linux   GOARCH=amd64 go build -ldflags="-w -s" -trimpath -o dist/app-linux-amd64 .
CGO_ENABLED=0 GOOS=linux   GOARCH=arm64 go build -ldflags="-w -s" -trimpath -o dist/app-linux-arm64 .
CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -ldflags="-w -s" -trimpath -o dist/app-windows-amd64.exe .
CGO_ENABLED=0 GOOS=windows GOARCH=arm64 go build -ldflags="-w -s" -trimpath -o dist/app-windows-arm64.exe .
```

改前端也可以 `pnpm --dir frontend dev`：Vite dev server 自己出页面（地址是 `/auth.html` 这种），`/api`、`/livez`、`/readyz` 反代到 127.0.0.1:8080。

容器：`docker build -t mine-skin .`

首次启动会生成初始数据并创建一个管理员账号。不设 `INIT_PASSWORD` 时会随机生成一个并把明文写进启动日志（仅此一次）：

```json
{"level":"WARN","msg":"first start: generated admin account","username":"admin","password":"…"}
```

环境变量见 [DESIGN.md 1.1](DESIGN.md#11-环境变量)。

## 3. 发版

版本号格式 `vYYYY.MM.DD-x`，`x` 是当日第 x 次发版。发版就是打 tag 并推送：

```bash
git tag -a v2026.12.11-3 -m "release v2026.12.11-3"
git push origin v2026.12.11-3
git push local v2026.12.11-3
```

CI 依次跑测试 → 构建 4 个二进制（linux / windows × amd64 / arm64）与镜像（`vYYYY.MM.DD-x` + `latest`，推 GHCR 与 ACR）→ 创建 GitHub Release 并附上二进制。补发用「手动运行 Release 工作流 + 填版本号」，已存在的 Release 只覆盖同名资产。二进制文件名、镜像 tag 与内嵌版本号统一用 `vYYYY.MM.DD-x`，启动日志与根元数据的 `implementationVersion` 可见。

日常 push 到 main 只跑 CI（测试），不构建二进制与镜像；只有发版 tag 才进入构建与发布。

## 4. 测试

```bash
go test ./... -count=1
go vet ./...
gofmt -l .                 # 无输出即通过
pnpm --dir frontend typecheck
pnpm --dir frontend lint
pnpm --dir frontend format:check
```

项目以 Linux 为运行目标：依赖 POSIX 权限位、`chmod` 失败注入与大小写敏感文件系统的用例只在非 Windows 平台执行，Windows 本机会自动跳过，仅用于本地编译与试跑。

覆盖率（`go test ./... -cover` 实测）：`i18n` 95.3%、`httpx` 95.2%、`core` 93.4%、`api/yggdrasil` 93.5%、`api` 86.5%、`db` 85.8%、`app` 70.0%、站点外壳与接线（根包）58.0%；账号校验受恒定 1 秒约束，登录相关用例本身较慢。

## 5. 语言与文案

中文是源语言（默认值），英文是另一栏；**键是点号分层的符号名，前后端同一套策略**：语言文件是 JSON，后端在 `i18n/zh-cn.lang` 与 `i18n/en-us.lang`，前端在 `frontend/i18n/`，都随构建进包。模板里写 `{{ t("library.search-placeholder") }}`，带变量时按位置传 `t("library.stats", skins, capes, favorites)`，文案里写 `{0}`、`{1}`…；业务层只抛键与参数，渲染成哪种语言由 HTTP 层按 `Accept-Language` 决定（见 [DESIGN.md 2.4](DESIGN.md#24-语言)）。键写错不静默：查不到就原样返回键名（后端 `T()` 与前端 `t()` 一致），漏配由 `go test ./i18n/` 与前端加载时的键集比对各自守住。Yggdrasil 的错误文案由规范固定为英文，不翻译。

![皮肤库（英文）](docs/screenshot-library-en.png)

## 6. 目录结构

```
main.go  web.go            # 入口（环境变量 → 应用容器 → 路由 → 监听）；web.go 是站点外壳：页面路由表 + go:embed frontend/dist
Dockerfile                 # 三段容器构建（前端 → Go → 运行时）
mine-skin.container      # systemd Quadlet 单元：镜像、数据卷、只读根、丢全部 capability、/livez 健康检查；Secret 从 ~/.env.mine-skin 读
api/                       # HTTP 层：中间件（日志 / 并发 / 安全头 / 语言 / 体积上限）、探针、/api/assets/* 的贴图字节、站点 API、yggdrasil/（规范接口）；页面与静态资源不在这里
app/                       # 应用容器：库 + 令牌表 + 会话 + 密钥 + 审计 + Argon2 闸门，及启动时的权限收紧
core/                      # 纯逻辑：Argon2id、站点 token、内存会话、RSA、审计、文件权限、离线 UUID、校验
db/                        # SQLite：打开 / 建表 / 就绪、账号、贴图与内置资源、收藏
httpx/ i18n/ builtin/      # JSON 响应与客户端 IP、后端文案表、官方默认皮肤（编入二进制）
internal/testenv/          # 测试脚手架：独立临时实例 + 复用的 RSA 密钥
internal/testsupport/      # 平台辅助：Windows 上跳过依赖 POSIX 语义的用例
frontend/                  # 前端源码：pnpm + Vite + Vue 3 SFC + TypeScript；三个入口 index/auth/maintain.html，src/ 下 store、viewer（3D 封装）、组件与页面组件，全局样式在 src/style.css（设计变量与跨组件原语），组件自己的样式写在各自的 <style scoped> 里，产物 dist/ 不入库
tools/                     # fetch_builtin.py（抓官方皮肤，一次性脚本）
```

测试文件与源码同目录（`*_test.go`、`internal/testenv/`），不单列，站点外壳的用例在根目录 `web_test.go`。3D 预览对 skinview3d 做了哪些封装（限帧 / 可见性暂停 / 光照 / 平移与重置）写在 `frontend/src/viewer.ts` 顶部注释，逐条附实测数字。

## 7. 调试

浏览器控制台：`window.__skin = { store, select, viewer }` —— `store.state` 是全部页面状态，`store` 上挂着全部动作（如 `store.setTab("upload")`、`store.setPendingFile(file)`），`viewer` 是 3D 预览封装（`viewer.viewer` 才是 skinview3d 实例），`select` 等价于点击卡片。例如 `window.__skin.viewer.viewer.autoRotate = false`、`window.__skin.store.state.items.length`。维护页对应 `window.__maintain`；`store.canUpload` / `store.canWrite` / `store.canDeletePending` 就是当前身份组与当前选中条目的界面权限。

## 8. 详细设计

见 [DESIGN.md](DESIGN.md)

| 想查什么                              | 去哪                                                                |
| ------------------------------------- | ------------------------------------------------------------------- |
| 环境变量 / 反向代理 / 文件权限 / 日志 | [DESIGN.md 1](DESIGN.md#1-部署), [docs/nginx.conf](docs/nginx.conf) |
| 页面与语言协商                        | [DESIGN.md 2](DESIGN.md#2-页面)                                     |
| 全部接口（站点与 Yggdrasil）          | [DESIGN.md 3](DESIGN.md#3-api)                                      |
| 数据表与字段约束                      | [DESIGN.md 4](DESIGN.md#4-数据库)                                   |
| 安全模型、身份组、审计、设计取舍      | [DESIGN.md 5](DESIGN.md#5-安全模型)                                 |

## 9. 参考

1. [Yggdrasil 服务端技术规范](https://yushijinhun.github.io/authlib-injector/zh/Yggdrasil-服务端技术规范.html)
2. [Blessing Skin Server](https://github.com/bs-community/blessing-skin-server) —— 参考版本 [`52f6fef`](https://github.com/bs-community/blessing-skin-server/tree/52f6fef)
3. [skinview3d](https://github.com/bs-community/skinview3d) —— 参考版本 [`84906e9`](https://github.com/bs-community/skinview3d/tree/84906e9)

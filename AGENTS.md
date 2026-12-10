# AGENTS.md

本文件是 mine-skin 的项目级约定。与通用规范冲突时，优先级为 `DESIGN.md` > 本文件 > 通用技能规范
（`create-lite-go-web-app`）；通用规范里没被 `DESIGN.md` 覆盖的部分仍然有效。

## 1. 与通用技能规范的有意差异

以下取舍已写进 `DESIGN.md`，是本项目的既定设计，不要按通用规范「纠正」：

- 认证是 Argon2id + 恒定 1 秒校验；账号只由管理员创建，不开放注册。
- Yggdrasil 接口按 authlib-injector 规范实现（根元数据、authserver、sessionserver），错误文案由规范固定为英文。
- `TZ` 不预定，默认空（容器里就是 UTC）；需要本地时间由部署方自己设，名字写错在启动时报错。
- `INIT_PASSWORD` 留空时随机生成，明文只打在首次启动的日志里。
- 贴图内容寻址、只收默认尺寸、无归属字段（见 `DESIGN.md` 5.7 设计取舍）。
- 部署用 Quadlet 单容器 `mine-skin.container`，健康检查只打 `/livez`，不查 `/readyz`。

## 2. 工程约定

- 提交前 gofmt 检查 + `go vet` + `go test` + 前端 `pnpm typecheck` / `pnpm lint` / `pnpm format:check` 必须全绿；改到二进制时再交叉编译（linux/amd64 + linux/arm64 静态链接）。项目以 Linux 为运行目标，Windows 本机只做编译与试跑，`go test` 会跳过依赖 POSIX 权限位与大小写敏感文件系统的用例。
- 行为变更要同步 `DESIGN.md` 与 `README.md`；界面变更后用无头 Chromium 重拍 `docs/screenshot-*.png`，并确认控制台无错误。
- 提交信息一行一个正交改动，只写做了什么，不写细节与原因。
- 推送同时覆盖两个远端：`git push origin main` 与 `git push local main`。
- 仓库里不提交真实凭据：`mine-skin.container` 与示例环境变量一律用占位值。

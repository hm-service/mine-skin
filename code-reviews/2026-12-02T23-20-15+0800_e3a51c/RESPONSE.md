# 修复记录（第二轮）

| 项         | 值                                                                 |
| ---------- | ------------------------------------------------------------------ |
| 对应评审   | [REVIEW.md](REVIEW.md)（评审目录 `code-reviews/2026-12-02T23-20-15+0800_e3a51c/`） |
| 被审提交   | `e3a51ce4aade53febecbe77c3dad6df2541f057f`                         |
| 响应时间   | `2026-12-03T00:12:00+0800`（Asia/Shanghai）                        |
| 处理结果   | F1、F3、F4、F5、F6 已修；F2 按用户要求本轮暂缓（见下）             |

## 1. 逐条处理

### [P2][F1] 保存装备期间再点一张卡，新的待保存选择被静默清掉 —— 已修

- 位置：[frontend/src/store.ts:458](../../../frontend/src/store.ts#L458)（`saveEquip`）。
- 修法：保存循环里每成功一笔就只清掉「这次确实存进去、且保存期间没被改选」的那个槽（`if (state.staged[item.category]?.id === item.id) state.staged[item.category] = null`），不再在循环结束后无条件清空整个 `staged`。失败分支同样只把已经写进服务器的槽位清掉，未成功的留着重试（顺带回应评审「待确认 4」）。
- 验证：
  - 新增 [scripts/verify-f1-save-race.sh](scripts/verify-f1-save-race.sh)：在页面里 `saveEquip()` 后立刻改选另一张，断言 `savedFirst=true`、`stagedKept=true`、`saveDisabled=false`、琥珀框数量为 1。实跑结果 `race: {'firstId': 'acb80789', 'secondId': '921124c9', 'savedFirst': True, 'stagedKept': True, 'saveEnabled': True, 'stagedFrames': 1}` / `PASS`。
  - 复核方自带的 `scripts/probe-browser-equip.sh` 复跑，`raceSaveWhileSelecting.silentLost` 从修复前的 `true` 变为 `false`，同一场景 `equippedFrames=1、stagedFrames=1、saveDisabled=false`。

### [P2][F2] Quadlet 与反代模型对不上 —— 本轮未修（用户决定暂缓）

- 用户在本轮明确要求「这一项先放着，先改其他的」，因此没有改动单元文件、`TRUSTED_PROXIES`、`docs/nginx.conf` 与 DESIGN 1.4/5.5。
- 补充一条本轮实测到的证据，供下一轮定夺：rootless podman 下用 `-p 127.0.0.1:18131:8080` 发布端口后，容器内看到的对端是**容器自己在 `apps` 网段上的 IP**（实测 `10.89.1.2`），不是 `127.0.0.1`；因此即使改成「宿主 nginx + 发布端口」，`TRUSTED_PROXIES` 仍要包含 `apps` 网段，「端口发布 + 只信 loopback」这一组合依然不成立。
- 下一轮请对「发布端口 + 宿主反代」与「`apps` 内反代容器 + 网段信任」二选一并给出结论；选后者时需同步 `docs/nginx.conf` 上游与 `~/.env.scoped-skin` 的 `TRUSTED_PROXIES`。

### [P3][F3] 容器日志/审计时间戳是 UTC —— 已修

- 位置：[main.go:141](../../../main.go#L141)（`checkTimezone` → `applyTimezone`）、[main.go:175](../../../main.go#L175)（`main` 开头调用）。
- 修法：`applyTimezone` 在 `TZ` 未设时取约定的默认值 `Asia/Shanghai`，校验通过后写入 `time.Local`；调用点挪到 `initLogger()` 之后、任何一条日志之前（上一版在读完凭据后才调用，第一条 `SESSION_SIGNING_KEY` 警告仍会落成 UTC，这是复核容器日志时发现的）。
- 验证：用当前源码 `podman build` 后按单元参数起容器（不设 `TZ`），四条启动日志的时间戳全部为 `+08:00`（含第一条警告），`/livez`、`/readyz` 均 200。`TestCheckTimezone` 改名为 `TestApplyTimezone`，断言默认值、显式值与两种非法值。

### [P3][F4] README 仍称 `vue-tsc` 会拦下前端键名漏配 —— 已修

- 位置：[README.md:58](../../../README.md#L58)。
- 修法：注释改为「缺依赖会按锁文件装一次；文案键集由前端加载时比对，调用点漏配不在检查内」，与 DESIGN 2.4 及 `frontend/src/i18n.ts` 的实现一致。

### [P3][F5] README 的皮肤库截图是旧交互 —— 已修

- 位置：`docs/screenshot-*.png`（5 张全部重新生成，1400×900，与旧图同尺寸同命名）。
- 修法：用当前构建起临时实例（管理员、9 个内置皮肤、预置一张已装备皮肤），中文库页选中另一张以同时展示绿色/琥珀色两种线框；英文库页、登录页、维护页、上传页同样重拍。README 引用路径未变。
- 验证：逐张目视核对（已装备绿框、待保存琥珀框、`撤销/保存更改` 按钮、中英文案、上传面板），无 toast / 悬浮面板等临时状态入镜。

### [P3][F6] 404 / 405 的 `code` 与 `detail` 硬编码英文 —— 已修

- 位置：[api/router.go:70](../../../api/router.go#L70)（405）、[api/router.go:127](../../../api/router.go#L127)（404）、`i18n/zh-cn.lang` 与 `i18n/en-us.lang` 各加两条 `request.method-not-allowed` / `request.not-found`。
- 修法：改走 `fail(w, r, status, key)`，`detail` 按 `Accept-Language` 渲染，`code` 照旧由文案键派生。**接口语义变化**：这两条的 `code` 从 `NOT_FOUND` / `METHOD_NOT_ALLOWED` 变为 `REQUEST_NOT_FOUND` / `REQUEST_METHOD_NOT_ALLOWED`（键派生的结果）；前端不依赖这两个码，仓库内无其它调用方。
- 验证：`curl` 实测 404/405 在 `zh-CN` 与 `en` 下分别返回 `接口不存在` / `Not found`、`该接口不支持这个请求方法` / `Method not allowed`，`Content-Language` 同步；`TestRoutingErrorsAndNegotiationHeaders` 补了 `code` 断言与英文 `detail` 用例。

## 2. 对评审「待确认」项的回应

1. **再次点击同一张卡片不取消待保存**：保持现状。取消的出口是「撤销」或点回已装备项；把「再点一次」当 toggle 会让「当前选中」与「待保存」两个概念分叉（预览还停在刚点的那张，但已不算待保存），与现有 `mark` 语义冲突。
2. **上传成功后只进入待保存**：有意为之，DESIGN 2.1 已补一句「上传成功后新条目同样只进入待保存，需要再点保存」，与点卡片同一套规则。
3. **`READYZ_TOKEN` / `SESSION_SIGNING_KEY` 上限从 128 收到 64**：已在 DESIGN 1.1 的两行用途里写明 `16-64` / `32-64` 位字母 / 数字 / 下划线；升级影响属部署方改一次配置，未加迁移逻辑（本项目不留旧数据/旧配置兜底）。
4. **`saveEquip` 部分失败语义**：随 F1 一起修掉 —— 失败时已成功写库的槽位立刻不算待保存，只留没成功的槽。
5. **i18n 占位符没有自动校验**：后端补了 `TestCatalogPlaceholdersMatch`，逐个键比较中英占位符序列（顺序与数量），改文案漏 `{0}` 会在这里报。前端没有加同款：`empty.no-match` / `empty.no-match-tail` 这组是中英各用一半的拼接，按「两边序列必须相同」的规则会误报，故保持现状（前端仍只比对键集）。

## 3. 构建与测试

| 项 | 结果 |
| --- | --- |
| `just check` | exit 0：`go vet ./...` 干净；`go test ./... -count=1` 全部 ok；`pnpm install --frozen-lockfile`（pnpm 12.25.1）与 `vue-tsc -b` 无输出 |
| `just build` | exit 0；amd64 12,988,576 B、arm64 12,320,928 B |
| `go test -race . ./i18n/ ./api/ -count=1` | 全部 ok（根包 3.9s、i18n 1.0s、api 37.4s） |
| 测试函数 | 172 个（`TestCheckTimezone` 改名并扩为 `TestApplyTimezone`；新增 `TestCatalogPlaceholdersMatch`；404/405 用例补了 `code` 与英文断言） |
| 浏览器回归 | 复核方的 `scripts/probe-browser-equip.sh` 复跑 exit 0：initial / 选中 / 撤销 / 保存 / 皮肤+披风同存 / 删除待保存 / 删除已装备 / guest / en 全部通过，`silentLost=false`，console 只有 WebGL 软件回退警告 |
| 容器 | 当前源码 `podman build` 成功；按单元参数起容器 `/livez`、`/readyz` 200，日志时间戳全为 `+08:00` |

## 4. 未自动验证 / 说明

- F2 的部署模型（见第 1 节）未改，宿主 nginx 端到端仍未验证，理由同上（用户暂缓）。
- F5 的截图是逐张目视核对，没有像素基线；维护页截图里只有 1 个账号（临时库的真实状态）。
- 未做真实慢网络下的保存竞态压测：F1 的复现/验证都在同一事件循环里制造在途请求，真实网络只会放大窗口。
- 404/405 的 `code` 值变化已在第 1 节标注；如果后续要固定码表，需要把码从「键派生」改成显式常量。

# 代码评审记录

| 项             | 值                                                         |
| -------------- | ---------------------------------------------------------- |
| 被审提交       | `e3a51ce4aade53febecbe77c3dad6df2541f057f`（短 SHA `e3a51ce`） |
| 分支           | `main`                                                     |
| 评审时间       | `2026-12-02T23:20:15+0800`（Asia/Shanghai）                |
| 评审范围       | 全项目：`DESIGN.md`、`README.md`、全部 Go 代码与测试、`frontend/` 源码、`Dockerfile`、`scoped-skin.container`、`docs/nginx.conf`、`.github/workflows`、`justfile`；重点核对 `8017315..e3a51ce` 的部署资产切换（k8s → Quadlet）、`ADMIN_*` → `INIT_*`、`{"code","detail"}` 错误体、i18n 迁到 `.lang`、版本号、显式保存装备 |
| 评审开始时工作区 | `git status --porcelain` 无输出（干净）                     |
| 上一轮评审     | `code-reviews/2026-11-13T20-58-21+0800_9a924b/`（被审 `9a924bc`，修复提交 `8017315`） |

评审期间没有修改生产代码、测试代码或文档；工作区唯一的新增是本目录 `code-reviews/2026-12-02T23-20-15+0800_e3a51c/`（未跟踪）。构建产生的 `frontend/dist/`、`.dist/` 均在忽略规则内，未被跟踪。

## 1. 结论

严重度分布：**P0 × 0、P1 × 0、P2 × 2、P3 × 4**（共 6 条 finding）。

本轮改动的主干是成立的：`just check` / `just build` / `go test -race` 全绿；错误体的 `code` 由文案键派生，所有业务错误路径都写对了（404/405 路由兜底除外，见 F6）；i18n 两份 `.lang` 的键集一致、每个调用点的实参数量与对应文案的占位符匹配（`empty.no-match` / `empty.no-match-tail` 这组中英不对称的拼接除外）；`INIT_*` 改名后旧 `ADMIN_*` 确实不再生效；装备显式保存的正常路径（点卡片→琥珀框→保存→绿框、撤销、皮肤+披风同时保存、删除待保存/已装备条目、guest 只读）都在真实浏览器里验证通过。

但有两个地方不能算「完成」：

1. **显式保存存在一个时序缺口**：保存请求在途时卡片仍可点击，保存成功后的 `state.staged = {skin:null,cape:null}` 会把这段时间里用户新选的那一项静默清掉（F1，浏览器探针可稳定复现）；
2. **新的 Quadlet 部署资产和仓库里唯一的反代样例对不上**：单元不发布端口且 `TRUSTED_PROXIES` 只信 loopback，而 `docs/nginx.conf` 是宿主 nginx 指向 `127.0.0.1:8080`；按文档部署要么连不上，要么把 `X-Forwarded-*` 全部丢掉（F2）。

其余是部署时区、文档与错误体本地化类的 P3。上一轮 8 条 finding 逐条复核均通过，`RESPONSE.md` 里「未修 / 拒绝 / 反驳」的项也逐条给出了接受结论（见第 3 节）。

## 2. Findings

### [P2][F1] 保存装备期间再点一张卡，新的待保存选择被静默清掉

- 位置：[frontend/src/store.ts:458](frontend/src/store.ts#L458)（`saveEquip`）、[frontend/src/store.ts:472](frontend/src/store.ts#L472)（成功后无条件 `state.staged = { skin: null, cape: null }`）、[frontend/src/store.ts:454](frontend/src/store.ts#L454)（`select` 写入 `staged`）、[frontend/src/App.vue:180](frontend/src/App.vue#L180)（保存按钮）、[frontend/src/components/SkinCard.vue:55](frontend/src/components/SkinCard.vue#L55)（卡片点击在保存期间没有禁用）。
- 触发条件：先点卡片 C 使 `staged.skin = C`，点「保存更改」；在 `/api/me/equip` 返回前再点卡片 D。网络越慢、或皮肤与披风两个槽同时待保存（两次串行请求）时窗口越大。
- 实际结果：`select(D)` 把 `staged.skin` 写成 D，随后 `saveEquip` 的循环结束执行第 472 行，把整个 `staged` 清空。结果是：服务器装备的是 C，预览显示的是 D，D 既没有琥珀色线框、也没有「保存更改」可点（`hasStagedChanges` 已为 false），且没有报错——用户会以为 D 已经保存。浏览器探针（`scripts/probe-browser-equip.sh`）在同一 tick 先 `saveEquip()` 再点 D，实测：

  ```json
  {"equippedSkin":"1eb1…","previewSkin":"acb8…","stagedSkin":null,"stagedCape":null,"silentLost":true}
  ```

  其中 `previewSkin` 是 D、`equippedSkin` 是 C，`stagedSkin` 为 `null`。
- 修复建议：只清掉「本次确实保存成功、且期间没有被覆盖」的槽位（保存前记下两份 id，成功回填时 `if (state.staged.skin?.id === savedSkinId) state.staged.skin = null`），或更简单地在 `savingEquip` 为真时让 `select` 直接忽略/给列表加 `pointer-events: none`（并让按钮的禁用状态也覆盖卡片点击）。修复后把「保存中点另一张卡」写进 `scripts/probe-browser-equip.sh` 的回归步骤。

### [P2][F2] Quadlet 不发布端口，而 `docs/nginx.conf` 指向 `127.0.0.1:8080`；`Network=apps` 下 `TRUSTED_PROXIES` 只信 loopback，反代头会被忽略

- 位置：[scoped-skin.container:6-21](scoped-skin.container#L6-L21)（没有 `PublishPort`）、[scoped-skin.container:8](scoped-skin.container#L8)（`Network=apps`）、[scoped-skin.container:13](scoped-skin.container#L13)（`TRUSTED_PROXIES=127.0.0.1/32,::1/128`）、[docs/nginx.conf:60](docs/nginx.conf#L60) 与 [docs/nginx.conf:87](docs/nginx.conf#L87)（宿主 nginx 的 `proxy_pass http://127.0.0.1:8080`）、[docs/nginx.conf:4](docs/nginx.conf#L4)（注释「上游地址」需改，但没说什么模型）、[DESIGN.md:29](DESIGN.md#L29)（称只写偏离默认值的那几项）、[DESIGN.md:192](DESIGN.md#L192) 与 [DESIGN.md:404](DESIGN.md#L404)（材质 URL 与 `client_ip` 依赖可信反代头）。
- 触发条件：按 README/DESIGN 部署 `scoped-skin.container`，并按仓库唯一的反代样例 `docs/nginx.conf` 配宿主 nginx。
- 实际结果：
  - 单元文件没有 `PublishPort`，生成的服务里也没有 `--publish`（`/usr/libexec/podman/quadlet -dryrun -user` 实测）；rootless podman 下宿主无法直接访问容器网络 IP：在 `apps` 网络起当前 HEAD 的镜像后，容器内 `wget http://127.0.0.1:8080/livez` 为 200，而宿主 `curl http://10.89.1.2:8080/livez` 超时；因此宿主 nginx 的 `proxy_pass http://127.0.0.1:8080` 到不了本应用（本机 8080 恰好被别的进程占用时，甚至会打到那个无关服务）。
  - 若反代改成 `apps` 网络里的容器（这是不发布端口时唯一可达的方式），应用看到的对端是反代容器的 bridge IP，`httpx.Proxies.PeerTrusted` 为假（[httpx/httpx.go:84](httpx/httpx.go#L84)、[httpx/httpx.go:106](httpx/httpx.go#L106)）：`X-Forwarded-For` / `X-Real-IP` 被忽略，审计与访问日志里的 `client_ip` 全是反代 IP；`X-Forwarded-Proto` 也被忽略，[api/yggdrasil/yggdrasil.go:90](api/yggdrasil/yggdrasil.go#L90) 会把材质 URL 拼成 `http://`（公网 HTTPS 站点上这会让启动器拿到的纹理地址是 http）。`TRUSTED_PROXIES=127.0.0.1/32` 这条只有在反代与进程同网络命名空间时才成立。
- 修复建议：明确一种部署模型并同步三处资产（单元、DESIGN 1.4/5.5、`docs/nginx.conf`）：
  - (a) **宿主 nginx**：给单元加 `PublishPort=127.0.0.1:8080:8080`；发布后再确认容器看到的对端地址确实落在 `TRUSTED_PROXIES` 里（rootless 网络的地址转换与后端有关，必要时把对端网段加进去），否则 `X-Forwarded-*` 仍会被丢掉；
  - (b) **`apps` 网络内的反代容器**：不发布端口，但把 `TRUSTED_PROXIES` 改成 `podman network inspect apps` 得到的网段，并把样例的上游改成 `http://scoped-skin:8080`（或容器名）。
  当前的组合（不发布端口 + 只信 loopback + 宿主样例）无论按哪种都至少有一处不成立。

### [P3][F3] Quadlet 未设 `TZ`，容器日志/审计时间戳实际是 UTC，与 DESIGN 1.1/1.3/5.4 的 `Asia/Shanghai` 默认不符

- 位置：[scoped-skin.container:5-21](scoped-skin.container#L5-L21)（没有 `Environment=TZ=…`，也没把 TZ 写进 `EnvironmentFile` 的说明）、[main.go:141-152](main.go#L141-L152)（`checkTimezone` 只校验、不设默认）、[DESIGN.md:16](DESIGN.md#L16)（TZ 默认 `Asia/Shanghai`）、[DESIGN.md:29](DESIGN.md#L29)（「`TZ` 取默认值」）、[DESIGN.md:389](DESIGN.md#L389)（审计时间戳时区取 TZ）。
- 触发条件：按单元文件启动容器（不额外设 TZ），首次启动即触发。
- 实际结果：用当前 HEAD 的 `podman build` 产物按单元的参数（`--read-only`、数据卷、不发布端口）起容器，日志为 `"timestamp":"2026-12-02T15:41:50Z"`，而宿主时间是 `23:41 +0800`；容器内 `date` 为 `Wed Dec  2 15:41:53 UTC 2026`，`/etc/localtime` 不存在（镜像只装了 `tzdata`，没有设 localtime 或 TZ）。审计记录同样走这个进程时区，因此部署后的审计时间比文档声明的时区早 8 小时。旧 k8s 的 ConfigMap 里是显式 `TZ: "Asia/Shanghai"`，换成 Quadlet 后这条被丢掉了。
- 修复建议：在单元里加 `Environment=TZ=Asia/Shanghai`（或把 `TZ` 列入 `~/.env.scoped-skin` 并在 DESIGN 1.1 写明）；若确实想让容器走 UTC，则把 DESIGN 1.1/1.3/5.4 的「默认 Asia/Shanghai」改成 UTC。

### [P3][F4] README 仍称 `vue-tsc` 能拦下前端键名写错 / 漏配，迁到 `.lang` 后不再成立

- 位置：[README.md:58](README.md#L58)（`just check` 的注释「键名写错 / 漏配文案都在这里拦下」）、[frontend/src/i18n.ts:83](frontend/src/i18n.ts#L83)（`t(key: string, …)` 的 key 是 `string`，不再是 catalog 的键联合类型）、[frontend/src/i18n.ts:34-41](frontend/src/i18n.ts#L34-L41)（键集比对只在浏览器加载模块时执行）、[README.md:66](README.md#L66)（同页另一处已正确地说「前端加载时的键集比对」）。
- 触发条件：在模板里写 `t("library.search-placholder")`（或少写一条两份 `.lang` 都没有的键），跑 `just check`。
- 实际结果：由 [frontend/src/i18n.ts:83](frontend/src/i18n.ts#L83) 的签名可直接判定——`t(key: string, …)` 的 `key` 是任意字符串，`vue-tsc` 不会对键名做任何检查；该键会在运行时原样显示（`t()` 的「查不到就回键」设计），没有任何构建期报错。`just check` 实际只做：`go vet` + `go test ./...`（其中 `i18n` 包只检查后端目录）+ `vue-tsc`；前端的键集比对只保证 zh/en 两份文件彼此一致，且要页面加载时才执行，不检查调用点。因此 README 这条注释是旧机制（`locales/*.ts` 的键联合类型）的残留；同页第 66 行的说法才是现在的行为。为避免误报，评审没有改工作区去跑一次错键构建；结论由类型签名与 `just check` 的组成直接得出。
- 修复建议：把第 58 行的注释改成「vue-tsc 类型检查（前端键集由 `frontend/src/i18n.ts` 加载时比对，调用点漏配不在 `just check` 内）」；如果仍希望构建期拦下，加一个扫描 `t("…")` 与两份 `.lang` 键集的脚本并挂进 `just check`。

### [P3][F5] README 的皮肤库截图仍是旧交互（没有「撤销 / 保存更改」按钮）

- 位置：[README.md:15](README.md#L15)（`![皮肤库](docs/screenshot-library.png)`）、`docs/screenshot-library.png`（最后一次提交是 `7e3765b`，2026-10-12）、与 [README.md:13](README.md#L13) / [DESIGN.md:73](DESIGN.md#L73) 的新交互描述对照。
- 触发条件：阅读 README 或按截图理解交互。
- 实际结果：截图的标题行只有「上传新皮肤」，没有「撤销 / 保存更改」；卡片上的绿色边框是旧 `.card.on`（预览选中）的样式，不是新的「已装备」线框；琥珀色待保存状态也不存在。截图和本轮刚改的 README 第 1 节 / DESIGN 2.1 描述互相矛盾，其余截图（upload / maintain / library-en）同为 2026-10-12 生成，可能同样过期。
- 修复建议：用当前构建重新生成 `docs/screenshot-*.png`（至少 library 与 library-en），或先在 README 注明截图是旧版交互。

### [P3][F6] 404 / 405 的 `code` 与 `detail` 是硬编码英文，与 3.6 的「code 由文案键派生、detail 按 Accept-Language 本地化」不符

- 位置：[api/router.go:70](api/router.go#L70)（405：`"METHOD_NOT_ALLOWED", "Method Not Allowed"`）、[api/router.go:127](api/router.go#L127)（404：`"NOT_FOUND", "Not Found"`）、[DESIGN.md:200](DESIGN.md#L200)（错误体约定）。
- 触发条件：带 `Accept-Language: zh` 请求未知 `/api/*` 路径，或用错方法（例如 `DELETE /api/auth`）。
- 实际结果（`scripts/probe-runtime.sh` 实测）：

  ```
  GET /api/nope        {"code":"NOT_FOUND","detail":"Not Found"}
  DELETE /api/auth     {"code":"METHOD_NOT_ALLOWED","detail":"Method Not Allowed"}
  ```

  两个响应都带 `Content-Language: zh-Hans`，但 `detail` 是英文，且 `code` 不是任何文案键的派生值（其它错误如 `AUTH_REQUIRED`、`LIBRARY_CATEGORY`、`VALID_USERNAME_EMPTY` 都是）。前端 `api()` 会把 `detail` 直接弹给用户，所以中文界面下会看到英文「Not Found」。这不影响业务，但违反 3.6 自己对错误体的描述。
- 修复建议：在 `i18n/*.lang` 加 `request.not-found` / `request.method-not-allowed` 两条，用 `fail(w, r, status, …)` 走同一套派生与本地化；或在 `DESIGN.md` 3.6 明确「404/405 是路由层兜底，不本地化」并同时说明 `code` 的两个例外。

## 3. 上一轮复核（`8017315` 对 `9a924bc`）

### 3.1 八条 finding 的结论

| 编号 | 结论 | 复核依据 |
| ---- | ---- | -------- |
| F1 登录限流 location | **接受，已修复** | [docs/nginx.conf:18-23](docs/nginx.conf#L18-L23) 的 `map $request_method $login_key` + [docs/nginx.conf:58](docs/nginx.conf#L58) 的 `location = /api/auth`。用真实 nginx 按仓库配置起服务（只改端口/上游），实测 `POST /api/auth` 6 次为 `401 401 401 503 503 503`，`GET /api/auth` 8 次为 `200 × 8`，再打 3 次 POST 仍是 `503`；空 key 不被 nginx 计数这一前提成立。 |
| F2 审计字段 `asset_id` | **接受，已修复** | [api/site_library.go:239](api/site_library.go#L239) 与 [:324](api/site_library.go#L324) 已回到 `asset_id`；[DESIGN.md:400](DESIGN.md#L400) 写明了审计字段用 snake_case；`TestAssetChangesAreAudited` 断言 `asset_id` 且不存在 `assetId`。`user.create` / `user.update` 的 `player_name` / `was_uuid` 未动，命名统一了。 |
| F3 CI pnpm 版本 | **接受，已修复** | [.github/workflows/build-and-push-docker-image.yml:58](.github/workflows/build-and-push-docker-image.yml#L58) 与 [Dockerfile:7](Dockerfile#L7) 都是 `12.25.1`，本机 `pnpm --version` 也是 12.25.1；`just check` 的 `pnpm install --frozen-lockfile` 用 12.25.1 通过。 |
| F4 卡片标签单行 | **接受，已修复** | [frontend/src/components/SkinCard.vue:28](frontend/src/components/SkinCard.vue#L28) 最多两个 chip、[:129](frontend/src/components/SkinCard.vue#L129) `.tags` 高 22px、[:94](frontend/src/components/SkinCard.vue#L94) `contain-intrinsic-size` 188、[frontend/src/App.vue:456](frontend/src/App.vue#L456) `--grid-row: 188px`、[frontend/src/components/TagCapsule.vue:17](frontend/src/components/TagCapsule.vue#L17) `max-width: 46%`。浏览器量测：4 个标签的条目 chips=2、tagRowHeight=22、cardHeight=188、`hasPlusN=false`、无裁切。 |
| F5 删除未使用的 `api.Limits` | **接受，已修复** | [api/router.go](api/router.go) 已无 `type Limits`；全仓库 grep 无 `api.Limits` 引用，`main.go:43-64` 的 `concurrencyLimits` 是唯一在用的形状。 |
| F6 审计 username 截断 | **接受，已修复** | [core/audit.go:14-24](core/audit.go#L14-L24) 的 `AuditNameLimit=64` + `Clip` 已用于 [api/site_auth.go:108](api/site_auth.go#L108)、[api/yggdrasil/authserver.go:82](api/yggdrasil/authserver.go#L82) 与 [:199](api/yggdrasil/authserver.go#L199)；`TestClipKeepsShortValuesAndMarksTruncation` 与 `TestFailedLoginAuditClipsUsername` 覆盖边界，`go test` 通过。 |
| F7 localStorage 缓存键 | **接受，已修复** | [frontend/src/auth.ts:11](frontend/src/auth.ts#L11) 改为 `sms.player.v1`；`getUser()` 只读这个键（[frontend/src/auth.ts:30](frontend/src/auth.ts#L30)），旧 `sms.user` 不再被读。用一次性 Chrome 检查预置旧 `sms.user`（`player_name` 形状）后打开 `/`：`hasUndefined=false`，顶栏为 `admin · admin Admin`，localStorage 里 `sms.player.v1` 由 `/api/me` 回填、旧 `sms.user` 保留但无人读取。 |
| F8 三处文档/配置 | **接受，已修复** | [DESIGN.md:198](DESIGN.md#L198) 已改为「`POST /api/auth` 是唯一不需要 Bearer 的接口」；[DESIGN.md:211](DESIGN.md#L211) 的 users 响应改为 `{"users": [{uuid, playerName, slot}]}`；README 与 `frontend/vite.config.ts:27-29` 已无 `/asset` 反代。 |

### 3.2 `RESPONSE.md` 中「未修 / 拒绝 / 反驳」项的结论

| 项 | 结论 | 理由 |
| -- | ---- | ---- |
| 不加 `frontend/package.json` 的 `packageManager` | **接受** | 版本由模板生成流程注入 Dockerfile / CI / 文档三处，本轮三处已对齐到 12.25.1；加 `packageManager` 会变成第四个维护点，而 Dockerfile 用的是 `npm install -g pnpm@…` 而不是 corepack。这是可维护性取舍，不是缺陷。 |
| `+N` 标签改为直接去掉 | **接受** | 上一轮 F4 给了「压窄 chip」与「接受两行」两条路，去掉 `+N` 是第三种：卡片只显示两个 chip、悬浮面板仍列全部标签；量测确认单行且不裁切，目标（单行、固定 188 高）达成。 |
| `db.Store.AdminCount` 是否真的未使用 | **接受反驳** | 它确实被 `db/regress_test.go:25`、`:45`、`:54`、`:61` 和 `db/store_test.go:254` 使用；上一轮 REVIEW「连测试都没用」的说法与代码不符。`core.Sessions.Count`、`i18n.Supported` 仅测试使用属于项目的既有取舍，不构成缺陷。 |
| `synchronous(FULL)` 的取舍 | **接受** | [DESIGN.md:252](DESIGN.md#L252) 已写明掉电耐久优先与写入频率；本轮不再作为待确认项。 |
| `/api/precheck` 与 `GET /api/auth` 不单独限流 | **接受** | 属于反代策略而非应用缺陷；F1 修复后的 `map` 方案已能按需给其它端点开 zone，DESIGN 5.3 也写清了这一分工。 |
| 前端缩略图缓存不设上限 | **接受** | 已知取舍：缓存规模与「见过的条目数」同阶，库本身有容量约束；加 LRU 属于提前优化。 |

## 4. 待确认

以下不是能从代码直接判定为缺陷的事项，留给作者选择：

1. **再次点击同一张卡片不能取消待保存**：`select` 只在「点到的恰好是已装备项」时清空 `staged`（[frontend/src/store.ts:453-454](frontend/src/store.ts#L453-L454)）；点了 B 再点 B 仍是 B。只有「撤销」或点已装备项能取消。是否有意？（若要 toggle，需要区分「当前选中」与「当前 staged」。）
2. **上传成功后的自动选中现在只进「待保存」**：`submitUpload` 末尾的 `select(item)` 现在只把新条目置为 staged（[frontend/src/store.ts:829](frontend/src/store.ts#L829)），旧行为是自动装备；DESIGN 2.1 只描述了点卡片，没有写上传路径。是否符合预期？
3. **`SESSION_SIGNING_KEY` / `READYZ_TOKEN` 的长度上限从 128 收紧到 64**（[main.go:127-131](main.go#L127-L131)），DESIGN/README 没有写这条约束。实测 65 字符会启动失败、64 字符可以启动；如果已有部署使用 65–128 字符的密钥，升级会直接起不来。是否要写进 DESIGN 1.1 或加一条升级说明？
4. **`saveEquip` 的部分失败语义**：皮肤请求成功、披风请求失败时，`state.equipped` 已被第一笔响应更新，而 `staged` 仍保留两项；这时第一槽的卡片显示绿色（已装备）却仍算「待保存」。重试会重发一次幂等的 equip，不会损坏数据，但界面语义有点绕。是否要按槽位记录结果、失败时只保留未成功的槽？
5. **i18n 占位符没有自动校验**：除 `empty.no-match` / `empty.no-match-tail` 这组有意不对称的拼接之外，两份 `.lang` 目前占位符一致（脚本已按最大序号核对全部调用点），但加载期只比对键集；以后改文案漏一个 `{0}` 不会被发现。是否要加一条占位符数量/序号校验？

## 5. 实际执行的验证

环境：Go 1.27.4、Node v26.14.0、pnpm 12.25.1（`/opt/workbench/app/pnpm/pnpm`）、nginx（系统包）、podman 5.7.0。按约定把 pnpm 目录放在 `PATH` 最前，`XDG_RUNTIME_DIR=$PWD/.shots/run`。

### 5.1 `just check`（通过，exit 0；节选）

```
$ PATH=/opt/workbench/app/pnpm:$PATH XDG_RUNTIME_DIR=$PWD/.shots/run just check
go vet ./...
go test ./... -count=1
ok  	scoped-skin	4.032s
ok  	scoped-skin/api	25.088s
ok  	scoped-skin/api/yggdrasil	23.585s
ok  	scoped-skin/app	9.374s
?   	scoped-skin/builtin	[no test files]
ok  	scoped-skin/core	8.713s
ok  	scoped-skin/db	3.855s
ok  	scoped-skin/httpx	0.010s
ok  	scoped-skin/i18n	0.009s
?   	scoped-skin/internal/testenv	[no test files]
cd frontend && pnpm install --frozen-lockfile
Done in 36ms using pnpm v12.25.1
cd frontend && pnpm typecheck
$ vue-tsc -b
```

### 5.2 `just build`（通过，exit 0；节选）

```
$ PATH=/opt/workbench/app/pnpm:$PATH XDG_RUNTIME_DIR=$PWD/.shots/run just build
✓ built in 616ms
(!) Some chunks are larger than 500 kB after minification. …（只有警告）
  linux/amd64         ok
  linux/arm64         ok
-rwxr-xr-x 12988576 … .dist/app-linux-amd64
-rwxr-xr-x 12320928 … .dist/app-linux-arm64
```

### 5.3 `go test -race ./... -count=1`（通过，无数据竞争）

```
ok  	scoped-skin	5.405s
ok  	scoped-skin/api	44.255s
ok  	scoped-skin/api/yggdrasil	28.249s
ok  	scoped-skin/app	13.902s
ok  	scoped-skin/core	10.047s
ok  	scoped-skin/db	9.848s
ok  	scoped-skin/httpx	1.023s
ok  	scoped-skin/i18n	1.023s
exit=0
```

### 5.4 `go test ./... -cover -count=1`（与 README 第 62 行的覆盖率一致）

```
scoped-skin          58.0%
scoped-skin/api      86.5%
scoped-skin/api/yggdrasil 93.5%
scoped-skin/app      70.0%
scoped-skin/core     93.4%
scoped-skin/db       85.8%
scoped-skin/httpx    95.2%
scoped-skin/i18n     95.3%
```

### 5.5 `scripts/probe-runtime.sh`（exit 0）

用当前源码编译、独立临时 `DATA_DIR`、端口 18124 起服务，实测（节选）：

```
401 无 token            AUTH_REQUIRED | 未登录      Content-Language: zh-Hans  Vary: Accept-Language  WWW-Authenticate: Bearer
401 无 token + en       AUTH_REQUIRED | Not signed in
GET /api/nope           {"code":"NOT_FOUND","detail":"Not Found"}
DELETE /api/auth        {"code":"METHOD_NOT_ALLOWED","detail":"Method Not Allowed"}
登录错密码              {"code":"AUTH_LOGIN_FAILED","detail":"用户名或密码不正确"}
坏 JSON                 {"code":"REQUEST_JSON","detail":"请求体不是合法的 JSON"}
1.2MB 请求体            {"code":"REQUEST_TOO_BIG","detail":"请求体不能超过 1 MB"}
library?category=nope   {"code":"LIBRARY_CATEGORY","detail":"category 只能是 skin 或 cape"}（en 下为英文）
admin 空账号名          {"code":"VALID_USERNAME_EMPTY","detail":"账号名不能为空"}
meta.implementationVersion = 2026.12.02-1
Yggdrasil authenticate   {"error":"ForbiddenOperationException","errorMessage":"Invalid credentials. Invalid username or password."}（无 code）
旧 ADMIN_* 实例          ADMIN_USERNAME 登录 401；admin + ADMIN_PASSWORD 登录 401；admin + 随机生成密码 200
SESSION_SIGNING_KEY     64 字符可启动；65 字符启动即失败（退出码 1）
```

### 5.6 `scripts/probe-nginx-login-limit.sh`（exit 0）

把 `docs/nginx.conf` 原样（只改 TLS / 端口 / 上游）起真实 nginx：

```
POST /api/auth 错误密码，串行 6 次: 401 401 401 503 503 503
GET  /api/auth 带 token，串行 8 次: 200 200 200 200 200 200 200 200
POST /api/auth 再打 3 次:            503 503 503
GET  /api/library 带 token，串行 3 次: 200 200 200
```

### 5.7 `scripts/probe-browser-equip.sh`（exit 0，Chrome headless 1400×900）

管理员、guest、英文三种页面加载均通过；关键量测（节选）：

```
initial:      equippedFrames=1, stagedFrames=0, saveDisabled=true, undoDisabled=true
tags:         tagCount=4, chips=2, tagRowHeight=22, cardHeight=188, hasPlusN=false, clipped=false
afterClick:   stagedSkin=B, stagedFrames=1, saveDisabled=false, undoDisabled=false
afterUndo:    stagedSkin=null, previewSkin=equipped, stagedFrames=0
afterSave:    equippedSkin=B, stagedSkin=null, equippedFrames=1, toast="Changes saved"（headless 默认 en）
race:         equippedSkin=C, previewSkin=D, stagedSkin=null, silentLost=true     ← F1
both:         before stagedSkin=S/stagedCape=C；after equippedSkin=S/equippedCape=C，toast="Changes saved"
deleteStaged: removed=true, stagedSkin=null
deleteEquipped: removed=true, equippedSkin=null, equippedFrames=0
guest:        equipActions=false, role=guest
en:           html lang=en, undo="Undo", save="Save changes", bodyHasUndefined=false
console:      只有 WebGL 软件回退警告，无 page error
```

### 5.8 容器 / Quadlet（exit 0）

- `podman build -t scoped-skin-review:round2 .`：成功（三段构建；`pnpm@12.25.1`、`node:26.14.0`、`golang:1.27.4`）。
- 按单元的运行时参数（`--read-only`、`--cap-drop all`、数据卷、不发布端口）启动当前 HEAD 镜像：

  ```
  容器内 wget /livez  -> HTTP/1.1 200 OK
  容器内 wget /readyz -> HTTP/1.1 200 OK
  meta.implementationVersion -> 2026.12.02-1
  容器内 date -> Wed Dec  2 15:41:53 UTC 2026；/etc/localtime 不存在
  ```

- 对运行时镜像执行 `podman run --rm … sh -c 'command -v wget; command -v curl'`：`/usr/bin/wget`（BusyBox v1.37.0），无 `curl`；`HealthCmd` 可用。
- `/usr/libexec/podman/quadlet -dryrun -user` 生成 `scoped-skin.service`：`ExecStart` 里有 `--network apps`、`--env-file ~/.env.scoped-skin`、`--health-cmd "wget … /livez"`，**没有 `--publish`**；`%N` 按 systemd `%N`（去类型后缀的单元名）展开为 `scoped-skin`。
- 在自定义 `apps` 网络起容器（无 `PublishPort`）：容器内 `/livez` 200，宿主 `curl http://10.89.1.2:8080/livez` 超时（F2 证据）。

### 5.9 i18n 静态核对（脚本，非仓库产物）

- 后端 `i18n/zh-cn.lang` 56 键、`i18n/en-us.lang` 56 键，键集相同；与迁移前 `i18n/i18n.go` 的 56 条逐条比对（`%d/%s` → `{0}`），文本无差异。
- 前端两份各 168 键，键集相同；与迁移前 `locales/app.ts` + `admin.ts` 的 166 条逐条比对，除有意删除的 `toast.equipped` 与新增的 `equip.save` / `equip.undo` / `toast.saved` 外文本无差异。
- 扫描所有 `t("…")` 调用点（含单双引号）：无缺失键；按占位符最大序号核对每个调用的实参数量：无一条不匹配（`empty.no-match` / `empty.no-match-tail` 的中英不对称是有意的拼接）。
- 扫描 Go 侧 `fail` / `unauthorized` / `i18n.T` / `core.ValidationError{Key:…}` / `ConflictError{Key:…}`：无缺失键；`db/user.go:338` 的 `"field."+column` 只会得到 `field.uuid` / `field.player_name` / `field.username`，三者都在。

### 5.10 工作区

```
$ git status --porcelain
?? code-reviews/2026-12-02T23-20-15+0800_e3a51c/
```

评审开始时的 `git status --porcelain` 为空；结束时只有本评审目录，无被跟踪文件的修改。`git rev-parse HEAD` = `e3a51ce4aade53febecbe77c3dad6df2541f057f`，分支 `main`。

## 6. 未验证项

- **未做真实慢网络下的保存竞态压测**：F1 是在同一 tick 里 `saveEquip()` 后立刻点下一张卡复现的；真实网络延迟只会把窗口放大，但没有在节流网络/两槽同时保存的慢请求下重复测。
- **未实际用 `systemctl --user` 启动 Quadlet**：只做了 `quadlet -dryrun` + 等价的 `podman run`；没有验证 `apps` 网络、`~/.env.scoped-skin`、systemd 重启策略的组合。
- **未做宿主 nginx 的完整 F2 复现**：宿主上 8080 已被无关进程占用，只验证了「无发布端口的容器 IP 从宿主不可达」与「容器内 /livez 200」；没有起一份发布端口后的宿主 nginx 端到端验证。
- **未做多架构镜像构建**：只构建了本机 `linux/amd64`；`linux/arm64` 的 Dockerfile 阶段没有在 QEMU 下跑。
- **未做 TLS / HTTP2 / `limit_conn` / 大流量验证**：nginx 探针只覆盖 `location` 匹配与 `limit_req`（F1）。
- **未做高并发闸门压测**：`just check` 与 `-race` 通过，但没有在 32 auth / 128 api 满载下看内存与排队。
- **未测 `synchronous=FULL` 的吞吐 / 掉电耐久**：只确认 DSN 被 modernc sqlite 接受，全部测试通过。
- **中文界面未单独截图**：headless Chrome 默认 `navigator.language=en-US`，浏览器只跑了 en；zh 文案是用脚本与迁移前 catalog 逐条比对验证的，没有对 zh 页面做 DOM 截图。
- **未跑跨浏览器**：只有本机 Chrome headless，没有 Firefox/Safari；3D 预览、虚拟列表滚动、悬浮面板的视觉结论来自 DOM 量测（chips/height/帧数）而非像素基线。

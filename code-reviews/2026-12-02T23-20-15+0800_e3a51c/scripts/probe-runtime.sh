#!/usr/bin/env bash
# 运行时探针：错误体的 code/detail、Accept-Language、版本号、INIT_* 改名、Yggdrasil 错误体未变。
# 用当前源码编译，独立临时 DATA_DIR，端口 18124。
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
work="$(mktemp -d)"
port=18124

cleanup() {
  [[ -n "${pid:-}" ]] && kill "$pid" 2>/dev/null || true
  wait 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

cd "$repo"
go build -o "$work/app" .

DATA_DIR="$work/data" PORT="$port" HOST=127.0.0.1 TZ=Asia/Shanghai \
  INIT_USERNAME=probe_admin INIT_PASSWORD=probe_pass_123 \
  SESSION_SIGNING_KEY=probe_session_signing_key_123456 \
  "$work/app" >"$work/app.log" 2>&1 &
pid=$!
for _ in $(seq 100); do
  curl -fsS -o /dev/null "http://127.0.0.1:$port/livez" && break
  sleep 0.1
done

base="http://127.0.0.1:$port"
show() { # show <label> <curl args...>
  local label=$1; shift
  local out
  out="$(curl -sS -D "$work/headers" -o "$work/body" "$@"; cat "$work/body")"
  printf '%-42s %s\n' "$label" "$out"
}
code_of() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("code"), "|", d.get("detail"))' "$work/body"; }

echo "== 1. 401（无 token）zh / en =="
curl -sS -D "$work/h" -o "$work/body" "$base/api/me"
printf 'zh   status=%s  %s\n' "$(head -1 "$work/h" | awk '{print $2}')" "$(code_of)"
grep -i '^content-language\|^www-authenticate\|^vary' "$work/h" | tr -d '\r' | sed 's/^/     /'
curl -sS -D "$work/h" -o "$work/body" -H 'Accept-Language: en-US,en;q=0.9' "$base/api/me"
printf 'en   status=%s  %s\n' "$(head -1 "$work/h" | awk '{print $2}')" "$(code_of)"
grep -i '^content-language' "$work/h" | tr -d '\r' | sed 's/^/     /'

echo "== 2. 404 / 405 =="
show "GET /api/nope" "$base/api/nope"
show "DELETE /api/auth" -X DELETE "$base/api/auth"

echo "== 3. 登录失败 / JSON 坏 / 请求体超大 =="
show "POST /api/auth 错密码" -X POST -H 'Content-Type: application/json' \
  -d '{"username":"probe_admin","password":"wrong_password_1"}' "$base/api/auth"
show "POST /api/auth 坏 JSON" -X POST -H 'Content-Type: application/json' -d '{' "$base/api/auth"
python3 -c 'print("{\"username\":\"" + "a"*1200000 + "\"}")' >"$work/big.json"
show "POST /api/auth 1.2MB 体" -X POST -H 'Content-Type: application/json' --data-binary @"$work/big.json" "$base/api/auth"

echo "== 4. 登录成功 + 业务/校验错误 =="
token="$(curl -fsS -X POST -H 'Content-Type: application/json' \
  -d '{"username":"probe_admin","password":"probe_pass_123"}' "$base/api/auth" |
  python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')"
echo "     token 长度 ${#token}"
show "GET /api/library?category=nope" -H "Authorization: Bearer $token" "$base/api/library?category=nope"
curl -sS -D "$work/h" -o "$work/body" -H "Authorization: Bearer $token" \
  -H 'Accept-Language: en' "$base/api/library?category=nope"
printf 'en   %s\n' "$(code_of)"
show "POST /api/admin/users 空账号名" -X POST -H "Authorization: Bearer $token" \
  -H 'Content-Type: application/json' -d '{"username":"","playerName":"steve","role":"normal","password":"password_1234"}' \
  "$base/api/admin/users"

echo "== 5. 版本号（Yggdrasil 根元数据） =="
curl -fsS "$base/api/yggdrasil/" | python3 -c \
  'import json,sys; d=json.load(sys.stdin)["meta"]; print("meta.implementationName =", d["implementationName"], "| meta.implementationVersion =", d["implementationVersion"])'

echo "== 6. Yggdrasil 错误体（应仍是 error/errorMessage，没有 code） =="
show "POST authenticate 错凭据" -X POST -H 'Content-Type: application/json' \
  -d '{"username":"probe_admin","password":"wrong_password_1"}' \
  "$base/api/yggdrasil/authserver/authenticate"

echo "== 7. 旧 ADMIN_* 变量已不生效（只认 INIT_*） =="
kill "$pid" 2>/dev/null || true; wait 2>/dev/null || true
DATA_DIR="$work/data2" PORT=$((port + 1)) HOST=127.0.0.1 TZ=Asia/Shanghai \
  ADMIN_USERNAME=legacy_admin ADMIN_PASSWORD=legacy_pass_123 \
  SESSION_SIGNING_KEY=probe_session_signing_key_123456 \
  "$work/app" >"$work/app2.log" 2>&1 &
pid=$!
for _ in $(seq 100); do
  curl -fsS -o /dev/null "http://127.0.0.1:$((port + 1))/livez" && break
  sleep 0.1
done
echo "     首建日志：$(grep -o '"msg":"first start[^}]*' "$work/app2.log" | head -1)"
generated="$(grep -o '"password":"[^"]*"' "$work/app2.log" | head -1 | cut -d'"' -f4)"
echo "     ADMIN_USERNAME 登录：$(curl -sS -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' \
  -d '{"username":"legacy_admin","password":"legacy_pass_123"}' "http://127.0.0.1:$((port + 1))/api/auth")"
echo "     默认 admin + ADMIN_PASSWORD 登录：$(curl -sS -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' \
  -d '{"username":"admin","password":"legacy_pass_123"}' "http://127.0.0.1:$((port + 1))/api/auth")"
echo "     admin + 随机生成密码登录：$(curl -sS -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' \
  -d "{\"username\":\"admin\",\"password\":\"$generated\"}" "http://127.0.0.1:$((port + 1))/api/auth")"

echo "== 8. 凭据长度上限 64 =="
for value in "$(printf 'a%.0s' $(seq 64))" "$(printf 'a%.0s' $(seq 65))"; do
  set +e
  # 64 位会真的起服务，用 timeout 让它停；65 位应当启动即失败
  out="$(DATA_DIR="$work/data3" PORT=$((port + 2)) HOST=127.0.0.1 TZ=Asia/Shanghai \
    SESSION_SIGNING_KEY="$value" timeout 3 "$work/app" 2>&1 >/dev/null)"
  rc=$?
  set -e
  printf '     长度 %s -> 退出码 %s  %s\n' "${#value}" "$rc" "$(echo "$out" | grep -o 'SESSION_SIGNING_KEY[^"]*' | head -1)"
done

echo "== 9. localStorage key 迁移（源码层） =="
grep -rn 'sms\.user\|sms\.player\.v1' "$repo/frontend/src" || true

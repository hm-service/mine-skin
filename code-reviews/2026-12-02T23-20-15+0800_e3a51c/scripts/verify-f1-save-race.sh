#!/usr/bin/env bash
# F1 修复验证：保存请求在途时再选一张卡，新的待保存选择不能被「保存成功后清空 staged」顺手抹掉。
# 复用已起好的实例（默认 http://127.0.0.1:18141），用 shot.mjs 的 --eval 在页面里直接驱动 store。
# 用法：bash verify-f1-save-race.sh   （可用 BASE / USER_NAME / USER_PASS 覆盖）
set -euo pipefail

base="${BASE:-http://127.0.0.1:18141}"
user="${USER_NAME:-admin}"
pass="${USER_PASS:-fix_pass_123}"
shot=/home/user/.dsh/skills/create-lite-go-web-app/scripts/shot.mjs
export CHROME_PATH=/opt/workbench/app/chrome/chrome-headless-shell

token=$(curl -fsS -X POST -H 'Content-Type: application/json' \
  -d "{\"username\":\"$user\",\"password\":\"$pass\"}" "$base/api/auth" |
  python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')

read -r -d '' js <<'JS' || true
(async () => {
  const s = __skin.store;
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const skins = s.state.items.filter((item) => item.category === "skin");
  const equipped = s.state.equipped.skin?.id ?? null;
  const first = skins.find((item) => item.id !== equipped);
  const second = skins.find((item) => item.id !== equipped && item.id !== first.id);
  s.select(first);
  await sleep(50);
  const saving = s.saveEquip();
  s.select(second); // 保存请求在途时改选另一张
  await saving;
  await sleep(250);
  return JSON.stringify({
    firstId: first.id.slice(0, 8),
    secondId: second.id.slice(0, 8),
    savedFirst: s.state.equipped.skin?.id === first.id,
    stagedKept: s.state.staged.skin?.id === second.id,
    saveEnabled: s.hasStagedChanges,
    stagedFrames: document.querySelectorAll(".card.staged").length,
  });
})()
JS

output=$(node "$shot" --url "$base/" --out /tmp/f1-race.png \
  --pre-eval "localStorage.setItem('sms.token','$token')" \
  --wait 1500 --eval "$js" 2>&1)

python3 - "$output" <<'PY'
import json, re, sys

text = sys.argv[1]
matches = re.findall(r'=> (".*?")\s*$', text, re.M | re.S)
if not matches:
    raise SystemExit(f"没找到 eval 结果:\n{text[-800:]}")

payload = json.loads(json.loads(matches[-1]))
print("race:", payload)
assert payload["savedFirst"], f"第一张没有保存成功: {payload}"
assert payload["stagedKept"], f"保存期间的新选择被清掉了: {payload}"
assert payload["saveEnabled"] and payload["stagedFrames"] == 1, f"待保存状态没保持: {payload}"
print("PASS: 保存期间的新选择仍在待保存里")
PY

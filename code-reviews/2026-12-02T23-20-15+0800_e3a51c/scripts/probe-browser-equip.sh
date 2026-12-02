#!/usr/bin/env bash
# 浏览器探针：装备显式保存（staged / saveEquip / undoEquip / 线框）、标签单行、i18n 两档、guest 只读。
# 用当前源码编译并起独立实例（端口 18128、临时 DATA_DIR），Chrome 由 shot.mjs 驱动。
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
work="$(mktemp -d)"
port=18128
shot=/home/user/.dsh/skills/create-lite-go-web-app/scripts/shot.mjs
export CHROME_PATH=/opt/workbench/app/chrome/chrome-headless-shell

cleanup() {
  [[ -n "${pid:-}" ]] && kill "$pid" 2>/dev/null || true
  wait 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

cd "$repo"
go build -o "$work/app" .

DATA_DIR="$work/data" PORT="$port" HOST=127.0.0.1 TZ=Asia/Shanghai \
  INIT_PASSWORD=probe_pass_123 SESSION_SIGNING_KEY=probe_session_signing_key_123456 \
  "$work/app" >"$work/app.log" 2>&1 &
pid=$!
for _ in $(seq 100); do
  curl -fsS -o /dev/null "http://127.0.0.1:$port/livez" && break
  sleep 0.1
done
base="http://127.0.0.1:$port"

login() {
  curl -fsS -X POST -H 'Content-Type: application/json' \
    -d "{\"username\":\"$1\",\"password\":\"$2\"}" "$base/api/auth" |
    python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])'
}

token="$(login admin probe_pass_123)"

# 上传一张带 4 个标签的皮肤，检查卡片标签只占一行、没有 +N
curl -fsS -X POST -H "Authorization: Bearer $token" \
  -F "file=@.data_sample/skins/7cca159ca8de8aaa.png" -F "kind=skin.steve" \
  -F "tags=alpha" -F "tags=beta" -F "tags=gamma" -F "tags=delta" \
  "$base/api/skins" >"$work/upload.json"
curl -fsS -X POST -H "Authorization: Bearer $token" \
  -F "file=@.data_sample/skins/5febe83d6c871e90.png" -F "kind=skin.steve" \
  -F "tags=second" \
  "$base/api/skins" >"$work/upload2.json"
curl -fsS -X POST -H "Authorization: Bearer $token" \
  -F "file=@.data_sample/capes/SkinMC-Cape-21613.png" -F "kind=cape" \
  -F "tags=capelet" \
  "$base/api/skins" >"$work/upload-cape.json"

# 先装备一张内置皮肤，作为「服务器上正在用」的基准
skin_id="$(curl -fsS -H "Authorization: Bearer $token" "$base/api/library?category=skin&tab=all" |
  python3 -c 'import json,sys; items=json.load(sys.stdin)["items"]; print(next(i["id"] for i in items if i["readonly"]))')"
curl -fsS -o /dev/null -X POST -H "Authorization: Bearer $token" -H 'Content-Type: application/json' \
  -d "{\"assetId\":\"$skin_id\"}" "$base/api/me/equip"

# guest 账号
curl -fsS -X POST -H "Authorization: Bearer $token" -H 'Content-Type: application/json' \
  -d '{"username":"guest_user","playerName":"guesty","role":"guest","password":"guest_pass_123"}' \
  "$base/api/admin/users" >"$work/guest.json"
guest_token="$(login guest_user guest_pass_123)"

cat >"$work/actions.js" <<'JS'
window.__probe = async () => {
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const store = window.__skin.store;
  const cardOf = (id) => document.querySelector(`.card[data-id="${id}"]`);
  const byCat = (c) => store.state.items.filter((i) => i.category === c);
  const saveBtn = () => document.querySelector(".equip-actions .primary-btn");
  const undoBtn = () => document.querySelector(".equip-actions .ghost-btn");
  const toastText = () => document.querySelector(".toast")?.textContent.trim() ?? null;
  const snap = () => ({
    items: store.state.items.length,
    equippedSkin: store.state.equipped.skin?.id ?? null,
    equippedCape: store.state.equipped.cape?.id ?? null,
    stagedSkin: store.state.staged.skin?.id ?? null,
    stagedCape: store.state.staged.cape?.id ?? null,
    previewSkin: store.state.skin?.id ?? null,
    equippedFrames: document.querySelectorAll(".card.equipped").length,
    stagedFrames: document.querySelectorAll(".card.staged").length,
    saveDisabled: saveBtn()?.disabled ?? "no-button",
    undoDisabled: undoBtn()?.disabled ?? "no-button",
    saving: store.savingEquip,
  });
  const out = {};
  const step = async (name, fn) => {
    try {
      out[name] = await fn();
    } catch (error) {
      out[name] = { error: String(error) };
    }
  };
  await sleep(400);

  await step("initial", async () => snap());

  await step("tags", async () => {
    const tagged = store.state.items.find((i) => (i.tags ?? []).length >= 3);
    if (!tagged) return { error: "no tagged item in list" };
    const row = document.querySelector(`.card[data-id="${tagged.id}"] .tags`);
    const card = cardOf(tagged.id);
    return {
      tagCount: tagged.tags.length,
      chips: row?.querySelectorAll(".tag").length ?? null,
      tagRowHeight: Math.round(row?.getBoundingClientRect().height ?? -1),
      cardHeight: Math.round(card?.getBoundingClientRect().height ?? -1),
      text: row?.textContent.trim() ?? null,
      hasPlusN: /\+/.test(row?.textContent ?? ""),
      clipped: (row?.scrollHeight ?? 0) > (row?.clientHeight ?? 0) + 1,
    };
  });

  const B = byCat("skin").find((i) => !i.readonly);
  const equipped = store.state.equipped.skin;

  await step("afterClickStaged", async () => {
    cardOf(B.id)?.click();
    await sleep(150);
    return snap();
  });

  await step("afterUndo", async () => {
    undoBtn()?.click();
    await sleep(150);
    return snap();
  });

  await step("afterSave", async () => {
    cardOf(B.id)?.click();
    await sleep(100);
    saveBtn()?.click();
    for (let i = 0; i < 100 && store.savingEquip; i++) await sleep(30);
    await sleep(250);
    return { ...snap(), toast: toastText() };
  });

  // 保存途中再点一张卡：新选择是否被保存流程静默清掉
  await step("raceSaveWhileSelecting", async () => {
    const skins = byCat("skin").filter((i) => i.id !== store.state.equipped.skin?.id);
    const C = skins[0];
    const D = skins[1];
    cardOf(C.id)?.click();
    await sleep(100);
    const pending = store.saveEquip();
    cardOf(D.id)?.click(); // 保存未完成时的下一次选择
    await pending;
    await sleep(250);
    return {
      ...snap(),
      savingWhich: C.id,
      selectedWhileSaving: D.id,
      silentLost: store.state.staged.skin === null,
    };
  });

  // 皮肤与披风同时待保存：两次 /api/me/equip
  await step("both", async () => {
    await store.setCategory("cape");
    await sleep(300);
    const cape = byCat("cape").find((i) => i.id !== store.state.equipped.cape?.id) ?? byCat("cape")[0];
    if (!cape) return { error: "no cape" };
    store.select(cape);
    await sleep(80);
    await store.setCategory("skin");
    await sleep(300);
    const skin = byCat("skin").find((i) => i.id !== store.state.equipped.skin?.id);
    store.select(skin);
    await sleep(80);
    const before = snap();
    saveBtn()?.click();
    for (let i = 0; i < 100 && store.savingEquip; i++) await sleep(30);
    await sleep(250);
    return { before, after: snap(), toast: toastText() };
  });

  // 删除「待保存」的条目：staged 必须一并清掉
  await step("deleteStaged", async () => {
    const target = byCat("skin").find((i) => !i.readonly && i.id !== store.state.equipped.skin?.id);
    if (!target) return { error: "no non-readonly skin" };
    store.select(target);
    await sleep(100);
    const before = { staged: store.state.staged.skin?.id ?? null };
    window.confirm = () => true;
    const ok = await store.remove(target);
    await sleep(300);
    return { before, removed: ok, after: snap() };
  });

  // 删除「已装备」的条目：equipped 必须清掉
  await step("deleteEquipped", async () => {
    const target = byCat("skin").find((i) => !i.readonly);
    if (!target) return { error: "no non-readonly skin left" };
    store.select(target);
    await sleep(120);
    await store.saveEquip();
    await sleep(250);
    const equippedBefore = store.state.equipped.skin?.id ?? null;
    window.confirm = () => true;
    const ok = await store.remove(target);
    await sleep(300);
    return { equippedBefore, removed: ok, after: snap() };
  });

  return out;
};
JS

run_admin() {
  node "$shot" --quiet --url "$base/" --out "$work/admin.png" --w 1400 --h 900 --wait 700 \
    --pre-eval "localStorage.setItem('sms.token', '$token'); localStorage.removeItem('sms.player.v1'); localStorage.setItem('sms.user', JSON.stringify({player_name:'legacy'}));" \
    --wait-for "window.__skin && window.__skin.store.state.items.length > 0" \
    --pre-eval "$(cat "$work/actions.js")" --eval "window.__probe()" 2>"$work/admin.err" |
    sed -n 's/^\[eval\] window.__probe() => //p' >"$work/admin.json"
}

run_guest() {
  node "$shot" --quiet --url "$base/" --out "$work/guest.png" --w 1400 --h 900 --wait 700 \
    --pre-eval "localStorage.setItem('sms.token', '$guest_token'); localStorage.removeItem('sms.player.v1');" \
    --wait-for "window.__skin && window.__skin.store.state.items.length > 0" \
    --eval "({ equipActions: !!document.querySelector('.equip-actions'), cards: document.querySelectorAll('.card').length, role: window.__skin.store.role })" \
    2>"$work/guest.err" |
    sed -n 's/^\[eval\] .* => //p' >"$work/guest.json"
}

run_en() {
  node "$shot" --quiet --url "$base/" --out "$work/en.png" --w 1400 --h 900 --wait 700 \
    --pre-eval "localStorage.setItem('sms.token', '$token'); localStorage.setItem('sms.locale', 'en');" \
    --wait-for "window.__skin && window.__skin.store.state.items.length > 0" \
    --eval "({ lang: document.documentElement.lang, title: document.title, undo: document.querySelector('.equip-actions .ghost-btn')?.textContent.trim(), save: document.querySelector('.equip-actions .primary-btn')?.textContent.trim(), bodyHasUndefined: document.body.innerText.includes('undefined') })" \
    2>"$work/en.err" |
    sed -n 's/^\[eval\] .* => //p' >"$work/en.json"
}

run_admin
run_guest
run_en

echo "== admin 交互 =="
python3 -m json.tool "$work/admin.json"
echo "== guest 只读 =="
cat "$work/guest.json"
echo "== en 语言文件 =="
cat "$work/en.json"
echo "== 页面 console/error（应为空） =="
grep -h "\[page-" "$work/admin.err" "$work/guest.err" "$work/en.err" || true

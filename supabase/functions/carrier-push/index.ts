// 載具條碼伺服器定時推送 (2026-12-30)
// actions:
//   register  App 註冊/更新 push-to-start token 與開關
//   ack       App 回報卡片已在鎖定畫面
//   send-due  pg_cron 每 10 分鐘呼叫:推到期裝置,失敗 10 分鐘後重推
//
// 需要的 Edge Function secrets(缺了 send-due 回 503,裝置保持到期
// 狀態,金鑰補上後下一個排程自動重推,不會漏):
//   APNS_KEY_P8        Apple Developer 後台建立的 APNs Auth Key 內容
//   APNS_KEY_ID        該金鑰的 Key ID
//   APNS_TEAM_ID       Apple Developer Team ID
// 排程密鑰只存 Vault carrier_cron_secret,RPC 比對。
// SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY 由平台自動注入。

const BUNDLE_ID = "tw.naicha.noahark";
const PUSH_INTERVAL_MS = 3 * 60 * 60 * 1000; // 卡片最多 4 小時,3 小時推一次
const RETRY_MS = 10 * 60 * 1000;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(text),
  );
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, "0")).join("");
}

function supabaseHeaders(): Record<string, string> {
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  return {
    apikey: key,
    Authorization: `Bearer ${key}`,
    "Content-Type": "application/json",
  };
}

function rest(path: string): string {
  return `${Deno.env.get("SUPABASE_URL")}/rest/v1/${path}`;
}

async function getDevice(deviceID: string) {
  const res = await fetch(
    rest(`carrier_push_devices?device_id=eq.${
      encodeURIComponent(deviceID)
    }&select=*`),
    { headers: supabaseHeaders() },
  );
  if (!res.ok) return null;
  const rows = await res.json();
  return rows[0] ?? null;
}

async function upsertDevice(row: Record<string, unknown>) {
  return fetch(rest("carrier_push_devices"), {
    method: "POST",
    headers: {
      ...supabaseHeaders(),
      Prefer: "resolution=merge-duplicates,return=minimal",
    },
    body: JSON.stringify(row),
  });
}

async function patchDevice(deviceID: string, row: Record<string, unknown>) {
  return fetch(
    rest(`carrier_push_devices?device_id=eq.${encodeURIComponent(deviceID)}`),
    {
      method: "PATCH",
      headers: { ...supabaseHeaders(), Prefer: "return=minimal" },
      body: JSON.stringify(row),
    },
  );
}

// APNs provider token (ES256 JWT),50 分鐘內重用。
let cachedJWT: { token: string; issuedAt: number } | null = null;
async function apnsJWT(): Promise<string | null> {
  const p8 = Deno.env.get("APNS_KEY_P8");
  const keyID = Deno.env.get("APNS_KEY_ID");
  const teamID = Deno.env.get("APNS_TEAM_ID");
  if (!p8 || !keyID || !teamID) return null;
  const now = Math.floor(Date.now() / 1000);
  if (cachedJWT && now - cachedJWT.issuedAt < 50 * 60) {
    return cachedJWT.token;
  }
  const b64url = (data: Uint8Array | string) => {
    const bytes = typeof data === "string"
      ? new TextEncoder().encode(data)
      : data;
    return btoa(String.fromCharCode(...bytes))
      .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  };
  const header = b64url(JSON.stringify({ alg: "ES256", kid: keyID }));
  const claims = b64url(JSON.stringify({ iss: teamID, iat: now }));
  const pemBody = p8.replace(/-----[^-]+-----/g, "").replace(/\s/g, "");
  const keyBytes = Uint8Array.from(atob(pemBody), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    keyBytes,
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(`${header}.${claims}`),
  );
  const token = `${header}.${claims}.${b64url(new Uint8Array(signature))}`;
  cachedJWT = { token, issuedAt: now };
  return token;
}

async function sendPushToStart(token: string): Promise<{
  ok: boolean;
  error?: string;
}> {
  const jwt = await apnsJWT();
  if (!jwt) return { ok: false, error: "missing APNs secrets" };
  const now = Math.floor(Date.now() / 1000);
  const payload = {
    aps: {
      timestamp: now,
      event: "start",
      "attributes-type": "LockImageAttributes",
      attributes: { title: "鎖屏圖片" },
      "content-state": { updatedAt: now },
      "dismissal-date": now + 4 * 60 * 60,
      "stale-date": now + 4 * 60 * 60,
      // push-to-start 依 Apple 規定必須帶 alert,會亮螢幕/展開動態島
      alert: { title: "諾雅方舟", body: "載具條碼已顯示在鎖定畫面" },
    },
  };
  const res = await fetch(`https://api.push.apple.com/3/device/${token}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${jwt}`,
      "apns-push-type": "liveactivity",
      "apns-topic": `${BUNDLE_ID}.push-type.liveactivity`,
      "apns-priority": "10",
      // 裝置離線時 APNs 保留 3 小時,連網後送達
      "apns-expiration": String(now + 3 * 60 * 60),
    },
    body: JSON.stringify(payload),
  });
  if (res.ok) return { ok: true };
  return { ok: false, error: `APNs ${res.status} ${await res.text()}` };
}

async function sendDue(): Promise<Response> {
  if (!Deno.env.get("APNS_KEY_P8")) {
    return json({ ok: false, error: "missing APNs secrets" }, 503);
  }
  const res = await fetch(
    rest(
      "carrier_push_devices?enabled=eq.true" +
        "&push_to_start_token=not.is.null" +
        `&next_due_at=lte.${new Date().toISOString()}&select=*`,
    ),
    { headers: supabaseHeaders() },
  );
  if (!res.ok) return json({ ok: false, error: "db read failed" }, 500);
  const devices = await res.json();
  let sent = 0;
  let failed = 0;
  for (const device of devices) {
    const result = await sendPushToStart(device.push_to_start_token);
    if (result.ok) {
      sent++;
      await patchDevice(device.device_id, {
        last_sent_at: new Date().toISOString(),
        next_due_at: new Date(Date.now() + PUSH_INTERVAL_MS).toISOString(),
        attempts: 0,
        last_error: null,
        updated_at: new Date().toISOString(),
      });
    } else {
      failed++;
      // 失敗 10 分鐘後重推,直到成功;token 失效(410)停用該裝置
      const dead = (result.error ?? "").includes("410");
      await patchDevice(device.device_id, {
        next_due_at: new Date(Date.now() + RETRY_MS).toISOString(),
        attempts: (device.attempts ?? 0) + 1,
        last_error: result.error,
        enabled: !dead,
        updated_at: new Date().toISOString(),
      });
    }
  }
  return json({ ok: true, sent, failed });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ ok: false }, 405);
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ ok: false, error: "bad json" }, 400);
  }
  const action = body.action as string;

  if (action === "send-due") {
    // 排程密鑰存 Vault,透過 security definer RPC 比對
    // (Management API 權杖沒有 edge_functions_secrets_write)
    const given = req.headers.get("x-carrier-cron-secret") ?? "";
    const check = await fetch(rest("rpc/carrier_cron_secret_ok"), {
      method: "POST",
      headers: supabaseHeaders(),
      body: JSON.stringify({ given }),
    });
    if (!check.ok || (await check.json()) !== true) {
      return json({ ok: false, error: "unauthorized" }, 401);
    }
    return sendDue();
  }

  const deviceID = body.deviceID as string;
  const deviceSecret = body.deviceSecret as string;
  if (!deviceID || !deviceSecret) {
    return json({ ok: false, error: "missing device" }, 400);
  }
  const secretHash = await sha256Hex(deviceSecret);
  const existing = await getDevice(deviceID);
  if (existing && existing.device_secret_hash !== secretHash) {
    return json({ ok: false, error: "device secret mismatch" }, 403);
  }

  if (action === "register") {
    const token = body.pushToStartToken as string | undefined;
    const enabled = body.enabled !== false;
    const row: Record<string, unknown> = {
      device_id: deviceID,
      device_secret_hash: secretHash,
      enabled,
      updated_at: new Date().toISOString(),
    };
    if (token) row.push_to_start_token = token;
    // 重新註冊(重開機/連網恢復)時把到期時間拉到現在,
    // 讓下一個排程點立刻推送,不等原本的 3 小時間隔。
    if (enabled && token) row.next_due_at = new Date().toISOString();
    const res = await upsertDevice(row);
    return res.ok ? json({ ok: true }) : json({ ok: false }, 500);
  }

  if (action === "ack") {
    if (!existing) return json({ ok: true });
    await patchDevice(deviceID, {
      last_ack_at: new Date().toISOString(),
      updated_at: new Date().toISOString(),
    });
    return json({ ok: true });
  }

  return json({ ok: false, error: "unknown action" }, 400);
});

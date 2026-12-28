// LINE 官方帳號 webhook：接收訊息寫入諾雅方舟同步資料。
// Secrets（在 Supabase Edge Function secrets 設定，不要寫進程式）：
//   LINE_CHANNEL_SECRET        Messaging API channel secret（驗簽章）
//   LINE_CHANNEL_ACCESS_TOKEN  Messaging API channel access token（回覆訊息）
// SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY 由 Supabase 自動提供。
// Webhook URL: https://<project-ref>.supabase.co/functions/v1/line-webhook

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const LINE_SECRET = Deno.env.get("LINE_CHANNEL_SECRET") ?? "";
const LINE_TOKEN = Deno.env.get("LINE_CHANNEL_ACCESS_TOKEN") ?? "";

async function rest(path: string, method: string, body?: unknown): Promise<any> {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/${path}`, {
    method,
    headers: {
      apikey: SERVICE_KEY,
      Authorization: `Bearer ${SERVICE_KEY}`,
      "Content-Type": "application/json",
      Prefer: "resolution=merge-duplicates,return=representation",
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  return text ? JSON.parse(text) : null;
}

async function verifySignature(body: string, signature: string): Promise<boolean> {
  if (!LINE_SECRET || !signature) return false;
  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(LINE_SECRET),
    { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(body));
  const expected = btoa(String.fromCharCode(...new Uint8Array(mac)));
  return expected === signature;
}

async function reply(replyToken: string, text: string) {
  if (!LINE_TOKEN || !replyToken) return;
  await fetch("https://api.line.me/v2/bot/message/reply", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${LINE_TOKEN}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ replyToken, messages: [{ type: "text", text }] }),
  });
}

// sync_records.content.data 是 App 本機 JSON 的 base64；讀出陣列、修改、寫回。
async function mutateFeature(userId: string, feature: string,
                             mutate: (items: any[]) => any[]): Promise<void> {
  const rows = await rest(
    `sync_records?user_id=eq.${userId}&feature=eq.${feature}&record_id=eq.main&select=content,version`,
    "GET");
  let items: any[] = [];
  let version = 0;
  if (rows?.length) {
    version = rows[0].version ?? 0;
    try {
      items = JSON.parse(atob(rows[0].content?.data ?? "W10="));
    } catch { items = []; }
  }
  items = mutate(items);
  await rest("sync_records?on_conflict=user_id,feature,record_id", "POST", {
    user_id: userId, feature, record_id: "main",
    content: { data: btoa(unescape(encodeURIComponent(JSON.stringify(items)))) },
    version: version + 1, deleted: false,
    updated_at: new Date().toISOString(),
  });
}

// Swift Codable Date 是 2001-01-01 起算秒數
const swiftDate = () => Date.now() / 1000 - 978307200;
const taipeiToday = () =>
  new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Taipei" }).format(new Date());

async function handleText(userId: string, text: string): Promise<string> {
  const trimmed = text.trim();
  // 記帳：「午餐 120」
  const expense = trimmed.match(/^(.+?)\s+(\d+(?:\.\d+)?)$/);
  if (expense) {
    await mutateFeature(userId, "expenses", (items) => [...items, {
      id: crypto.randomUUID(), amount: Number(expense[2]), isIncome: false,
      category: "其他", note: expense[1], date: swiftDate(),
    }]);
    return `已記帳：${expense[1]} ${expense[2]} 元`;
  }
  // 購物：「買牛奶」
  if (trimmed.startsWith("買") && trimmed.length > 1) {
    const name = trimmed.slice(1);
    await mutateFeature(userId, "shopping", (items) => [...items, {
      id: crypto.randomUUID(), name, quantity: "", category: "消耗品",
      repeatFrequency: "不重複", isBought: false, createdAt: swiftDate(),
    }]);
    return `已加入購物清單：${name}`;
  }
  // 習慣打卡：「喝水」或「打卡 喝水」
  const habitName = trimmed.startsWith("打卡") ? trimmed.slice(2).trim() : trimmed;
  let checked = "";
  await mutateFeature(userId, "habits", (items) => {
    const habit = items.find((h) => h.name === habitName) ??
      items.find((h) => habitName.includes(h.name) || h.name.includes(habitName));
    if (habit) {
      const today = taipeiToday();
      if (!habit.checkIns.includes(today)) habit.checkIns.push(today);
      habit.checkIns.sort();
      checked = habit.name;
    }
    return items;
  });
  if (checked) return `已打卡：${checked}`;
  // 其他進手帳記事
  await mutateFeature(userId, "notes", (items) => [...items, {
    id: crypto.randomUUID(), title: trimmed, body: "",
    updatedAt: swiftDate(), imageFiles: [], liveVideoFiles: {}, linkURLs: [],
  }]);
  return "已記到時光手帳";
}

Deno.serve(async (req) => {
  const body = await req.text();
  const signature = req.headers.get("x-line-signature") ?? "";
  if (!(await verifySignature(body, signature))) {
    return new Response("invalid signature", { status: 401 });
  }
  const payload = JSON.parse(body);
  for (const event of payload.events ?? []) {
    if (event.type !== "message" || event.message?.type !== "text") continue;
    const lineUserId = event.source?.userId;
    const text: string = event.message.text ?? "";
    if (!lineUserId) continue;

    // 綁定：「綁定 123456」
    const bind = text.trim().match(/^綁定\s*(\d{6})$/);
    if (bind) {
      const codes = await rest(
        `line_link_codes?code=eq.${bind[1]}&select=user_id,expires_at`, "GET");
      if (codes?.length && new Date(codes[0].expires_at) > new Date()) {
        await rest("line_bindings?on_conflict=user_id", "POST", {
          user_id: codes[0].user_id, line_user_id: lineUserId,
        });
        await rest(`line_link_codes?code=eq.${bind[1]}`, "DELETE");
        await reply(event.replyToken, "綁定完成！之後傳「午餐 120」記帳、「買牛奶」加購物清單、傳習慣名稱打卡。");
      } else {
        await reply(event.replyToken, "綁定碼不對或已過期，請回 App 重新產生。");
      }
      continue;
    }

    const bindings = await rest(
      `line_bindings?line_user_id=eq.${lineUserId}&select=user_id`, "GET");
    if (!bindings?.length) {
      await reply(event.replyToken, "還沒綁定諾雅方舟帳號。請在 App 設定「LINE 記錄」產生綁定碼，再傳「綁定 123456」給我。");
      continue;
    }
    const userId = bindings[0].user_id;

    // 群組模式：personal 自動記錄；shared（預設）要 @ 官方帳號才記錄
    if (event.source?.type === "group") {
      const modes = await rest(
        `line_group_modes?group_id=eq.${event.source.groupId}&user_id=eq.${userId}&select=mode`,
        "GET");
      const mode = modes?.[0]?.mode ?? "shared";
      const mentioned = (event.message.mention?.mentees ?? [])
        .some((m: any) => m.isSelf);
      if (mode === "shared" && !mentioned) continue;
    }

    const result = await handleText(userId, text);
    await reply(event.replyToken, result);
  }
  return new Response("ok");
});

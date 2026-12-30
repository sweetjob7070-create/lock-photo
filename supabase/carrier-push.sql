-- 載具條碼伺服器定時推送 (2026-12-30)
-- 表只給 Edge Function 用 service role 存取;RLS 開、無 policy,
-- publishable/anon 讀不到任何 token。
create table if not exists public.carrier_push_devices (
  device_id text primary key,
  device_secret_hash text not null,
  push_to_start_token text,
  enabled boolean not null default true,
  last_sent_at timestamptz,
  last_ack_at timestamptz,
  next_due_at timestamptz not null default now(),
  attempts int not null default 0,
  last_error text,
  updated_at timestamptz not null default now()
);
alter table public.carrier_push_devices enable row level security;

-- 每 10 分鐘叫 Edge Function 檢查到期裝置:每台每 3 小時推一次,
-- 失敗的 next_due_at 會被函數排到 10 分鐘後,重推到成功。
-- 需要 pg_cron + pg_net;cron 密鑰存在 Vault 名稱 carrier_cron_secret,
-- Edge Function 透過下面的 RPC 比對,不需要另外放 secret。
create or replace function public.carrier_cron_secret_ok(given text)
returns boolean language sql security definer set search_path = public, vault as $$
  select exists (select 1 from vault.decrypted_secrets
                 where name = 'carrier_cron_secret'
                   and decrypted_secret = given);
$$;
revoke all on function public.carrier_cron_secret_ok(text) from public, anon, authenticated;
grant execute on function public.carrier_cron_secret_ok(text) to service_role;

create extension if not exists pg_cron;
create extension if not exists pg_net;

select cron.unschedule('carrier-push-due')
where exists (select 1 from cron.job where jobname = 'carrier-push-due');

select cron.schedule(
  'carrier-push-due',
  '*/10 * * * *',
  $$
  select net.http_post(
    url := 'https://bvfdsyxnwsngcfzyiqqq.supabase.co/functions/v1/carrier-push',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-carrier-cron-secret',
      (select decrypted_secret from vault.decrypted_secrets
       where name = 'carrier_cron_secret')
    ),
    body := jsonb_build_object('action', 'send-due')
  );
  $$
);

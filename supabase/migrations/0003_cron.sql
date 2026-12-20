-- Schedules the fetch-gyms Edge Function every 5 minutes.
-- The shared secret lives in Vault as 'cron_secret' (created out-of-band, never in git)
-- and must match the function secret CRON_SECRET.
create extension if not exists pg_cron;
create extension if not exists pg_net;

select cron.schedule(
  'fetch-gyms',
  '*/5 * * * *',
  $$
  select net.http_post(
    url := 'https://sawcljqtensnpuincmxy.supabase.co/functions/v1/fetch-gyms',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 15000
  );
  $$
);

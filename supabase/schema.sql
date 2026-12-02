-- FloodSense: predictions published by the laptop, read by the app.
-- Run once in Supabase: Dashboard -> SQL Editor -> New query -> paste -> Run.
--
-- Security model
--   * The laptop inserts with the service_role key (kept in model/.env only;
--     service_role bypasses row level security).
--   * The app reads with the anon (public) key. Row level security allows
--     anon to SELECT only - it can never insert, change or delete.

create table if not exists public.predictions (
  id               bigint generated always as identity primary key,
  station_id       text        not null,          -- JPS id, e.g. _TKTG0002
  station_name     text        not null,
  model_version    text        not null,
  issued_at        timestamptz not null,          -- when the laptop ran
  based_on         timestamptz not null,          -- last observed hour used
  observed_level_m real        not null,          -- level at based_on (m)
  observed_stage   text        not null,          -- normal/alert/warning/danger
  peak_level_m     real        not null,          -- highest forecast in 12 h
  peak_time        timestamptz not null,
  peak_stage       text        not null,
  forecast         jsonb       not null,          -- [{time, level_m, stage}] x 12
  recent           jsonb       not null,          -- [{time, level_m}] last 24 h
  thresholds       jsonb       not null,          -- {normal, alert, warning, danger}
  test_rmse_m      jsonb,                         -- model accuracy, e.g. {"6h": 0.096}
  created_at       timestamptz not null default now()
);

create index if not exists predictions_station_issued_idx
  on public.predictions (station_id, issued_at desc);

alter table public.predictions enable row level security;

drop policy if exists "Public can read predictions" on public.predictions;
create policy "Public can read predictions"
  on public.predictions for select
  to anon, authenticated
  using (true);

-- Optional housekeeping: keep 30 days of history (run manually, or schedule
-- with pg_cron if you enable it).
-- delete from public.predictions where issued_at < now() - interval '30 days';

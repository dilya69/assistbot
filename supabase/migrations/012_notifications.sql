-- Уведомления бота: переключатели и время для каждого вида.
alter table public.user_settings
  add column if not exists digest_on          boolean not null default true,
  add column if not exists digest_time        time    not null default '08:00',
  add column if not exists reminders_on       boolean not null default true,
  add column if not exists habits_on          boolean not null default true,
  add column if not exists habits_evening_on  boolean not null default true,
  add column if not exists habits_evening_time time   not null default '20:30',
  add column if not exists absence_on         boolean not null default true,
  add column if not exists absence_time       time    not null default '19:00',
  add column if not exists cycle_remind_on    boolean not null default true,
  add column if not exists cycle_remind_time  time    not null default '10:00';

-- тихие часы по умолчанию 22:00–07:00 (свои значения не трогаем)
alter table public.users alter column quiet_from set default '22:00';
alter table public.users alter column quiet_to set default '07:00';
update public.users set quiet_from = '22:00', quiet_to = '07:00'
 where quiet_from = '23:00' and quiet_to = '08:00';

create or replace function public.tick_data(p_secret text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when public.tick_secret_ok(p_secret) then jsonb_build_object(
    'users', coalesce((
      select jsonb_agg(u) from (
        select id, tg_id, timezone, quiet_on, quiet_from, quiet_to, quiet_strict_shifts, paused_until
          from public.users where not bot_blocked
      ) u), '[]'::jsonb),
    'settings', coalesce((
      select jsonb_agg(s) from (
        select user_id, shift_evening_on, shift_evening_time, shift_before_on, shift_before_hours,
               digest_on, digest_time, reminders_on, habits_on, habits_evening_on, habits_evening_time,
               absence_on, absence_time, cycle_remind_on, cycle_remind_time, cycle_remind_days,
               cycle_neutral_text, cycle_typical_length
          from public.user_settings
      ) s), '[]'::jsonb),
    'reminders', coalesce((
      select jsonb_agg(r) from (
        select id, user_id, text, remind_at, advance_minutes, repeat, repeat_until, done_at, sent_at
          from public.reminders
         where remind_at <= now() + interval '8 days'
           and case when repeat = 'none'
                 then done_at is null and sent_at is null and remind_at >= now() - interval '8 days'
                 else repeat_until is null or repeat_until >= current_date - 1
               end
      ) r), '[]'::jsonb),
    'habits', coalesce((
      select jsonb_agg(h) from (
        select id, user_id, name, kind, days, start_date, remind_time, shift_mode, evening_time
          from public.habits where archived_at is null
      ) h), '[]'::jsonb),
    'marks', coalesce((
      select jsonb_agg(m) from (
        select habit_id, user_id, log_date, status
          from public.habit_logs where log_date between current_date - 1 and current_date + 1
      ) m), '[]'::jsonb),
    'shifts', coalesce((
      select jsonb_agg(sh) from (
        select id, user_id, shift_date, type_name, start_at, end_at, comment, evening_sent_at, before_sent_at
          from public.shifts
         where shift_date between current_date - 3 and current_date + 3
            or (start_at <= now() and end_at > now())
      ) sh), '[]'::jsonb),
    'absences', coalesce((
      select jsonb_agg(a) from (
        select user_id, kind, start_date, end_date from public.absences
         where end_date >= current_date - 1 and start_date <= current_date + 2
      ) a), '[]'::jsonb),
    'cycles', coalesce((
      select jsonb_agg(c) from (
        select user_id, start_date from public.cycles where start_date >= current_date - 400
      ) c), '[]'::jsonb),
    'sent', coalesce((
      select jsonb_agg(kind || ':' || ref_id)
        from public.sent_log where sent_at >= now() - interval '3 days'), '[]'::jsonb)
  ) end;
$$;

revoke all on function public.tick_data(text) from public, anon, authenticated;
grant execute on function public.tick_data(text) to service_role;

-- 드라이런 전용: M3 직후, 가짜 봇전(dry_run_fake_bot_battle.sql)과 그 자식이 전부 사라졌는지 본다.
-- 결과는 NOTICE 한 줄(`DRYRUN M3 CHECK ok=...`)이다. 실패해도 예외를 던지지 않는다 — 뒤이은 흐름 스모크까지
-- 돌게 하고, 트랜잭션은 그 스모크 끝의 예외가 되돌린다. 단독으로 돌리지 않는다.
do $$
declare
  v_row record;
  v_left text;
begin
  select * into v_row from dryrun_fake_bot limit 1;
  if not found then
    raise notice 'DRYRUN M3 CHECK skipped (가짜 봇전을 넣지 않은 상태)';
    return;
  end if;

  select concat_ws('/',
    (select count(*) from public.battles where id = v_row.battle_id),
    (select count(*) from public.battle_participants where battle_id = v_row.battle_id),
    (select count(*) from public.battle_submissions where battle_id = v_row.battle_id),
    (select count(*) from public.battle_judgments where battle_id = v_row.battle_id),
    (select count(*) from public.notification_outbox where id = v_row.outbox_id),
    (select count(*) from public.notification_dismissals where notification_id = v_row.outbox_id),
    (select count(*) from public.ai_judgment_jobs where battle_id = v_row.battle_id),
    (select count(*) from public.criteria_checks where battle_id = v_row.battle_id),
    (select count(*) from public.profiles where id = '00000000-0000-0000-0000-00000000b07b'))
  into v_left;

  -- 남은 행이 하나도 없어야 하고(0×9), 그 사용자의 계정·점수 행은 남아 있어야 한다.
  raise notice 'DRYRUN M3 CHECK ok=% left=% (battles/participants/submissions/judgments/outbox/dismissals/jobs/checks/bot_profile) user_stats=%',
    v_left = '0/0/0/0/0/0/0/0/0',
    v_left,
    (select count(*) from public.player_stats where user_id = v_row.user_id);
end $$;

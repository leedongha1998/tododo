// deno test supabase/functions/_shared/
// 오류 코드 매핑 테스트. DB 함수가 hint로 알려 준 코드가 그대로 응답 코드가 되는지 본다.

import { assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import { codeFromHint, statusFor } from './errors.ts';

Deno.test('혼자 도전 오류 코드는 hint에서 그대로 읽히고 정해진 상태 코드를 갖는다 (bot-redefine)', () => {
  const expected: Record<string, number> = {
    SOLO_DAILY_LIMIT: 429,
    SOLO_DURATION_INVALID: 400,
    SOLO_REPLAY_INVALID: 409,
    START_WINDOW_CLOSED: 422,
    START_ALREADY_PROVEN: 422,
    SOLO_JUDGING: 409,
    SOLO_NO_ATTEMPTS_LEFT: 422,
    SOLO_START_PHOTO_REUSED: 400,
    SOLO_WRONG_PATH: 400,
    SOLO_ALREADY_SETTLED: 409,
  };
  for (const [code, status] of Object.entries(expected)) {
    const parsed = codeFromHint(code);
    assertEquals(parsed, code);
    assertEquals(statusFor(parsed!), status);
  }
});

Deno.test('모르는 hint는 코드가 되지 않는다 (서버 메시지를 그대로 내보내지 않는다)', () => {
  assertEquals(codeFromHint('BOT_DAILY_LIMIT'), null);
  assertEquals(codeFromHint(undefined), null);
  assertEquals(codeFromHint(42), null);
});

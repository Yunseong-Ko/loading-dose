# 서버(`omogi/server/schema.sql`) 보안 검토 (8번)

**결론**: 큰 구멍은 찾지 못했습니다.
- 테이블은 모두 RLS를 켜고 직접 접근 권한을 거뒀습니다. 앱은 함수만 부를 수 있고, 함수는 모두 `auth.uid()`로 부른 사람을 확인합니다.
- 남의 편지·콕·상태를 읽거나 지우는 경로는 없습니다.
- 차단을 우회하는 경로도 찾지 못했습니다. 상대가 나를 차단한 줄은 `remove_friend`가 건드리지 않고, 차단 사실도 `no_such_code`로 숨깁니다.

아래는 **작은 개선 제안**입니다. **실행하지 않았습니다.** 적용하려면 SQL Editor에서 윤성 님이 직접 돌리셔야 합니다.

## 1. 친구 요청 스팸 (중간)
- **문제**: 아이디(handle)는 3~16자라 추측하기 쉽습니다. 계정을 여러 개 만들면 한 사람에게 친구 요청을 무한히 보낼 수 있습니다. 지금 한도는 "내가 보낸 대기 요청 20개"뿐입니다.
- **제안**: 받는 쪽에도 상한을 둡니다(대기 중인 받은 요청 50개).
```sql
-- omogi.request_friend 안, insert 바로 앞에 추가
if (select count(*) from omogi.friendships where b = v_them.id and status = 'pending') >= 50 then
  raise exception 'omogi:too_many_requests';
end if;
```

## 2. 이름에 보이지 않는 글자 (낮음)
- **문제**: `name`은 길이만 검사합니다. 줄바꿈이나 오른쪽→왼쪽 표시 문자 같은 제어 문자를 넣어 다른 사람인 척할 수 있습니다.
- **제안**:
```sql
alter table omogi.profiles drop constraint if exists profiles_name_printable;
alter table omogi.profiles add constraint profiles_name_printable
  check (name !~ '[[:cntrl:]]' and name !~ '[\u200B-\u200F\u202A-\u202E\u2066-\u2069]') not valid;
```
`not valid`를 붙이면 기존 이름은 검사하지 않고, 새로 저장하는 값만 막습니다.

## 3. 하루 한도 경합 (낮음)
- **문제**: `send_letter`와 `poke`는 "세고 나서 넣기"라서, 동시에 여러 번 부르면 한도(편지 5통, 콕 10번)를 조금 넘길 수 있습니다.
- **제안**: 같은 보낸 사람·받는 사람 쌍에 짧은 잠금을 겁니다.
```sql
-- 두 함수의 begin 바로 다음 줄에
perform pg_advisory_xact_lock(hashtext(v_me::text || ':' || p_to::text));
```

## 4. 친구를 끊은 뒤 도착하는 편지 (설계 결정)
- 차단 없이 친구만 끊으면, 이미 보낸 편지는 그대로 도착합니다.
- 의도라면 그대로 두면 됩니다. 아니라면 `remove_friend`에서 `p_block`과 상관없이 아직 안 온 편지를 지우면 됩니다.

## 5. 상태 올리기 빈도 (참고)
- `set_status`에는 서버 쪽 빈도 제한이 없습니다.
- 앱은 공부 중일 때 4분마다 올리므로 평소에는 문제없습니다. 다만 고친 앱이 1초마다 부르면 DB 쓰기가 늘어납니다.
- Supabase 무료 한도 안에서 문제가 되면 그때 `updated_at > now() - interval '10 seconds'`이면 무시하는 줄을 넣으면 됩니다.

## 확인한 것 (문제 없음)
- `public.omogi_*`는 실행 권한이 `authenticated`에만 있습니다(`anon`·`public`은 거둠).
- `omogi` 스키마는 API로 드러나지 않는다는 전제입니다. Supabase 설정의 Exposed schemas에 `omogi`가 **없는지** 한 번 확인해 주세요.
- 편지 내용은 받는 사람의 공개 키로 앱에서 잠근 것이라 서버는 읽을 수 없습니다. 공개 키는 서로 친구가 된 뒤에만 내줍니다.
- 콕·편지는 서로 수락한 친구에게만 보낼 수 있습니다.
- 계정 지우기는 `auth.users`를 지워 관련 행이 연쇄 삭제됩니다.

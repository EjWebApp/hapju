# hapju (합주) — 구 countin

유튜브 영상에 카운트인을 넣어 재생하고, 여러 사람이 같은 곡을 함께 연주·녹음해 한 곡으로 합치는 웹앱.
Vite + TypeScript, 프레임워크 없이 DOM을 직접 다룹니다. 백엔드는 Supabase(Postgres · Auth · Storage · Realtime).

## 개발

Node.js 20.19 이상이 필요합니다.

```sh
npm install
cp .env.example .env.local   # Supabase 값 채우기 (비워 두면 클라우드·합주방 없이 동작)
npm run dev                  # http://localhost:8000
```

| 명령              | 하는 일                                      |
| ----------------- | -------------------------------------------- |
| `npm run dev`     | 개발 서버 (저장하면 바로 반영)               |
| `npm run build`   | 배포용 빌드 → `dist/`                        |
| `npm run preview` | 빌드 결과를 로컬에서 확인                    |
| `npm run check`   | 포맷 · 린트 · 타입 검사 · 테스트 (CI와 같음) |
| `npm test`        | 단위 테스트 (Vitest)                         |
| `npm run format`  | Prettier로 정리                              |

> Windows에서 `npm test`가 모든 파일에서 `Cannot read properties of undefined (reading 'config')`로 실패하면,
> 터미널 경로의 드라이브 문자가 소문자(`d:\`)라서입니다. 대문자 경로(`cd D:\dev\...`)에서 실행하세요.

### 구조

```
index.html              마크업
src/
  main.ts               진입점 — 각 기능 초기화 (순서가 중요)
  config.ts             환경 변수 (Supabase URL / anon key)
  state.ts              여러 기능이 함께 보는 상태 (지금 곡 · 유튜브 플레이어 · 카운트인)
  types.ts              데이터 모양 (내 노래 · 악보 · DB 행)
  lib/                  순수 유틸 (시간 파싱 · 유튜브 링크 · WAV · 압축 · 이벤트 버스 · DOM)
  ui/status.ts          상태 표시 · 재생 로그
  player/               유튜브 플레이어 · 카운트인 · 클릭음 · 설정 칸 · 단축키
  library/              내 노래 (이 기기 저장 · 클라우드 동기화 · 화면)
  score/                악보 링크 · 악보 파일(MusicXML) → 한 마디씩 · IndexedDB · 클라우드
  cloud/                Supabase 클라이언트 상태 · 공용 헬퍼
  auth/                 Google 로그인 · 사용자 전환
  session/              합주방 (방 · 서버 시계 · 테이크 · 녹음 · 마이크 · 트랙 믹서)
    align.ts            녹음을 영상 시간에 맞추는 계산 (테스트 있음)
    recorder.worklet.js 녹음용 오디오 워클릿
  rtc/talk.ts           테이크 사이 음성 대화 (WebRTC)
  rtc/live.ts           실시간 합주 — 연주 중에도 서로 듣기 (저지연 WebRTC · 지연 측정 · 연주 순서)
  rtc/latency.ts        실시간 합주의 지연 계산 (테스트 있음)
  styles/               CSS (영역별)
tests/                  단위 테스트
supabase/migrations/    DB 스키마 (마이그레이션)
public/                 그대로 복사되는 파일 (예전 주소 countin-player.html → 새 주소로 넘김)
```

아래층 모듈(player, library …)이 화면을 다시 그려야 할 때는 직접 부르지 않고 `lib/bus.ts`의 이벤트(`emit('lib:render')` 등)로 알립니다.

### 혼자 합주방 시험하기 — 테스트 봇

`npm run dev` 로 띄운 앱에서 방에 들어가면 **[🤖 테스트 봇]** 버튼이 보입니다 (개발 서버에서만). 누르면 새 창(`bot.html?room=코드`)에 가짜 참여자가 뜹니다.

- 처음 한 번: Supabase 대시보드 → Authentication → Sign In / Providers → **Allow anonymous sign-ins** 켜기 (봇은 익명 계정으로 들어옵니다)
- 봇 창에서 [봇 들여보내기] → 참여자 목록에 `테스트 봇` 이 나타나고, 실시간 합주를 켜면 연결됩니다
- [모두 함께 시작]을 누르면 봇이 카운트 뒤 박자마다 "뚱" 소리를 연주하고, 정지하면 그 소리를 트랙으로 올립니다 → 동시 시작 · 실시간 지연 · 믹서 싱크 확인
- `늦게 시작` / `박자 밀림` 으로 연주 순서 보정과 믹서의 싱크(ms) 조절을 시험할 수 있고, `bot.html?room=코드&n=2` 로 봇을 더 띄울 수 있습니다
- 코드는 `src/bot/bot.ts` — 배포 빌드(`dist/`)에는 들어가지 않습니다

## 배포

`npm run build` 로 만든 `dist/` 폴더를 정적 호스팅(Vercel · Netlify · Cloudflare Pages · GitHub Pages 등)에 올리면 됩니다.
상대 경로로 빌드되므로 하위 폴더에 올려도 됩니다.

- 빌드 명령 `npm run build`, 출력 폴더 `dist`
- 호스팅 서비스의 환경 변수에 `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY` 를 넣으세요 (빌드할 때 코드에 들어갑니다).
- 예전 주소 `/countin-player.html` 로 오는 방문 · 초대 링크는 새 주소(`/`)로 자동으로 넘어갑니다.

## 클라우드 저장 · 합주방 (Supabase)

Google 계정으로 로그인하면 **내 노래(폴더·곡·설정)와 악보 파일**이 Supabase(Postgres)에 사용자별로 저장되고,
같은 계정의 다른 기기에도 바로 반영돼요. 설정하지 않으면 브라우저에만 저장됩니다.

### 설정 (한 번만)

1. [Supabase](https://supabase.com)에서 프로젝트 만들기 (무료 요금제로 시작 가능)
2. DB 스키마 적용 — 둘 중 하나
   - Supabase CLI: `npx supabase link --project-ref <프로젝트 ID>` → `npx supabase db push`
   - 대시보드 **SQL Editor**에 [`supabase/migrations/`](supabase/migrations/)의 파일을 순서대로 붙여 넣고 **Run**

   (테이블·보안 규칙(RLS)·녹음 버킷·실시간 알림까지 만들어져요. 여러 번 실행해도 안전)

3. **Authentication → Sign In / Providers → Google** 켜기
   - Google Cloud Console에서 OAuth 클라이언트(웹)를 만들고 Client ID / Secret 입력
   - Google 쪽 **승인된 리디렉션 URI**에는 Supabase 화면에 나오는 `https://<프로젝트>.supabase.co/auth/v1/callback` 추가
4. **Authentication → URL Configuration**
   - Site URL: 페이지 주소 (예: `https://내도메인/`)
   - Redirect URLs: `https://내도메인/**` (초대 링크 `?room=코드` 로 돌아오기 위해), 로컬 개발은 `http://localhost:8000/**`
5. **Project Settings → API**의 Project URL / anon key 를 `.env.local`(로컬)과 호스팅 서비스의 환경 변수(배포)에 넣기
   ```sh
   VITE_SUPABASE_URL=https://abcdefgh.supabase.co
   VITE_SUPABASE_ANON_KEY=eyJhbGciOi...
   ```
   anon key는 공개돼도 되는 키예요. 데이터 보호는 RLS 정책이 합니다 (각자 자기 노래만, 합주방은 멤버만).

- 마이크 녹음은 **https**(또는 localhost)에서만 돼요.
- 로그인 전에 저장해 둔 노래/악보는 처음 로그인할 때 그 계정으로 옮겨져요.
- 로그아웃하면 이 기기에 남은 그 사용자의 사본은 지워져요 (공용 PC 대비, 원본은 클라우드에 있음).
- 악보 파일은 압축 후 약 3MB까지 클라우드에 올라가요. 그보다 크면 그 기기에만 저장돼요.
- Firebase에서 옮겨 오는 경우: 예전 버전에서 [백업 내보내기] → 새 버전에서 로그인 후 [백업 가져오기].

### 합주방 — 한 곡을 여러 사람이 동시에 연주·녹음해서 합치기

**메트로놈으로 합주하기 (유튜브 영상 없이)**: 링크 입력 칸 옆 **[메트로놈]**을 켜면 영상 대신 메트로놈만 울려요.
BPM과 박 수(= 한 마디 박 수)를 정하고 **[메트로놈으로 방 만들기]** → 테이크를 시작하면 모두 같은 순간에 카운트인 뒤 메트로놈이 계속 울리고, 방장이 **[모두 정지]**를 누를 때까지 녹음돼요.
녹음에는 마이크 소리만 담기므로(헤드폰 사용 시) 합친 파일에 메트로놈·유튜브 소리가 겹치지 않아요. 템포를 바꾸려면 방장이 BPM을 고친 뒤 [지금 곡·설정을 방 전체에 적용]을 누르세요.
메트로놈 방을 쓰려면 DB에 `supabase/migrations/20261212000000_metronome_rooms.sql` 을 적용해야 해요.

1. 곡을 불러오고 **[지금 곡으로 방 만들기]** → **[초대 링크 복사]**로 함께할 사람에게 보내기 (또는 방 코드 6자리)
2. 각자 **헤드폰**을 끼고 **[마이크 켜기]**, 내 파트 이름 입력
3. 방장이 **[모두 함께 시작 · 녹음]** → 서버 시계 기준 4초 뒤에 **모든 사람이 같은 순간에** 카운트인 → 영상 재생, 각자 자기 연주가 녹음돼요
4. 방장이 **[모두 정지]**(또는 영상이 끝나면) → 각자의 녹음이 자동으로 올라가고, 녹음이 영상의 몇 초 지점과 맞는지 함께 저장돼요
5. **트랙 믹서**에서 [영상 재생할 때 트랙 함께 듣기]를 켜고 평소처럼 재생 → 모든 트랙이 영상에 맞춰 같이 들려요
   - 트랙마다 볼륨 · M(음소거) · S(솔로) · 싱크(ms) — 볼륨/음소거/싱크는 방 전체에 저장돼서 모두 같은 믹스를 들어요
   - 같은 방에서 테이크를 여러 번 녹음할 수 있어요 (T1, T2 …)

남의 소리를 들으며 연주하기

- **쌓아 올리기**: 트랙이 하나라도 있으면 [재생·녹음할 때 트랙 함께 듣기]가 자동으로 켜져서, 다음 녹음부터는 먼저 녹음된 연주를 헤드폰으로 들으며 연주해요. (예: 드럼 먼저 → 나머지가 드럼을 들으며 녹음)
- **[혼자 쌓기 녹음]**: 다른 사람을 기다리지 않고, 기존 트랙을 들으며 내 트랙만 한 번 더 녹음해요.
- **[💬 대화 켜기]**: 테이크 사이에 서로 말하고 들을 수 있어요(음성 채팅). 카운트·녹음 중에는 자동으로 잠시 꺼졌다가 끝나면 다시 켜져요.
  회사망 등 일부 네트워크에서는 연결이 안 될 수 있어요 (그럴 땐 TURN 서버가 필요).

알아 둘 점

- 인터넷 지연(보통 50~200ms) 때문에 **지금 연주 중인 서로의 소리**는 실시간으로 들을 수 없어요. 대신 먼저 녹음된 트랙을 들으며 연주합니다.
- 내 녹음이 전체적으로 늦게/빠르게 들리면 **녹음 보정 ms**(다음 녹음부터)나 믹서의 **싱크 ms**(이미 녹음한 트랙)로 맞추세요.
- 녹음은 WAV(모노 16bit)로 올라가요 — 1분에 약 5~6MB, 파일 하나 최대 50MB(약 8분). 무료 요금제 저장 공간은 1GB.
- 유튜브 원음은 약관·기술상 녹음 파일에 섞을 수 없어요. 믹서는 유튜브 영상과 녹음 트랙을 함께 재생해 들려줘요.
- **[하나로 합쳐 저장]**: 믹서에서 지금 들리는 트랙(볼륨·음소거·솔로·싱크 반영)을 WAV 한 파일로 내려받아요. 각 트랙은 마이크 소리만 담고 있어서 유튜브 소리는 들어가지 않아요 — 단, 스피커로 들으며 녹음하면 그 소리가 마이크로 새어 들어가 사람 수만큼 겹치니 꼭 헤드폰을 쓰세요.
- 합주 중에는 재생 속도가 1배로 맞춰져요.

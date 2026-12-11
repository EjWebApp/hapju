# hapju (합주) — 구 countin

유튜브 영상에 카운트인을 넣어 재생하고, 여러 사람이 같은 곡을 함께 연주·녹음해 한 곡으로 합치는 웹앱.
파일 하나(`countin-player.html`)라서 웹 호스팅에 그대로 올리면 됩니다.

## 클라우드 저장 · 합주방 (Supabase)

Google 계정으로 로그인하면 **내 노래(폴더·곡·설정)와 악보 파일**이 Supabase(Postgres)에 사용자별로 저장되고,
같은 계정의 다른 기기에도 바로 반영돼요. 설정하지 않으면 지금처럼 브라우저에만 저장됩니다.

### 설정 (한 번만)

1. [Supabase](https://supabase.com)에서 프로젝트 만들기 (무료 요금제로 시작 가능)
2. **SQL Editor**에 [`supabase/schema.sql`](supabase/schema.sql) 전체를 붙여 넣고 **Run**
   (테이블·보안 규칙(RLS)·녹음 버킷·실시간 알림까지 한 번에 만들어져요. 여러 번 실행해도 안전)
3. **Authentication → Sign In / Providers → Google** 켜기
   - Google Cloud Console에서 OAuth 클라이언트(웹)를 만들고 Client ID / Secret 입력
   - Google 쪽 **승인된 리디렉션 URI**에는 Supabase 화면에 나오는 `https://<프로젝트>.supabase.co/auth/v1/callback` 추가
4. **Authentication → URL Configuration**
   - Site URL: 페이지 주소 (예: `https://내도메인/countin-player.html`)
   - Redirect URLs: 같은 주소와 `https://내도메인/**` (초대 링크 `?room=코드` 로 돌아오기 위해), 로컬 테스트면 `http://localhost:8000/**`
5. **Project Settings → API**의 Project URL / anon key 를 `countin-player.html` 맨 아래 `<script>` 시작 부분에 넣기
   ```js
   const SUPABASE_URL = 'https://abcdefgh.supabase.co';
   const SUPABASE_ANON_KEY = 'eyJhbGciOi...';
   ```
   anon key는 공개돼도 되는 키예요. 데이터 보호는 RLS 정책이 합니다 (각자 자기 노래만, 합주방은 멤버만).

- `file://`로 열면 로그인이 안 돼요. `python -m http.server 8000` 등 웹 서버로 여세요. 마이크 녹음은 **https**(또는 localhost)에서만 돼요.
- 로그인 전에 저장해 둔 노래/악보는 처음 로그인할 때 그 계정으로 옮겨져요.
- 로그아웃하면 이 기기에 남은 그 사용자의 사본은 지워져요 (공용 PC 대비, 원본은 클라우드에 있음).
- 악보 파일은 압축 후 약 3MB까지 클라우드에 올라가요. 그보다 크면 그 기기에만 저장돼요.
- Firebase에서 옮겨 오는 경우: 예전 버전에서 [백업 내보내기] → 새 버전에서 로그인 후 [백업 가져오기].

### 합주방 — 한 곡을 여러 사람이 동시에 연주·녹음해서 합치기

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
- 합주 중에는 재생 속도가 1배로 맞춰져요.

## PDF 악보 → MusicXML 변환 (`tools/`)

PDF(또는 악보 이미지)를 [Audiveris](https://github.com/Audiveris/audiveris)로 인식해서 `.mxl`(MusicXML)을 만들어요.
만들어진 파일은 `countin-player.html`의 **악보 파일 → 파일 선택**에서 열면 돼요.

- 준비: Audiveris 설치 ([releases](https://github.com/Audiveris/audiveris/releases)), Python 3
- 사용:
  - `tools/pdf2musicxml.bat` 위로 PDF를 끌어다 놓기 → 같은 폴더에 `.mxl` 생성
  - `python tools/pdf2musicxml.py 악보.pdf [더많은.pdf | 폴더] [-o 결과폴더] [--keep]`
- Audiveris를 못 찾으면 환경변수 `AUDIVERIS`에 `Audiveris.exe` 경로를 지정하세요.
- 인식은 100% 정확하지 않아요. 깨끗한 출판 악보일수록 잘 되고, 틀린 곳은 MuseScore 등에서 고치세요.

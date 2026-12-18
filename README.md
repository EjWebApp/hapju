# Hapju (Flutter)

밴드 합주와 개인 연습을 위한 박자 앱. 디자인은 캔버스의 C안(박자가 화면 전체)을 따른다.
기획 내용은 "Hapju 앱 기획서" 문서를 본다.

## 처음 한 번

Flutter 3.41 이상이 필요하다 (확인한 버전: 3.50.1).

1. `env.example.json` 을 `env.json` 으로 복사하고 Supabase 주소와 공개 키를 채운다. `env.json` 은 git 에 올라가지 않는다.
2. `flutter pub get`
3. 아래 [서버 설정](#서버-설정-supabase)을 한다.

## 명령어

프로젝트 폴더의 터미널에서 실행한다.

### 개발: 폰에 바로 실행

```
flutter run --dart-define-from-file=env.json
```

빌드, 설치, 실행을 한 번에 한다. VS Code 에서는 F5 가 같은 역할을 한다.

- 켜져 있는 동안 `r`: 고친 코드 바로 반영, `R`: 앱 재시작, `q`: 종료
- 폰과 에뮬레이터가 같이 켜져 있으면 `flutter devices` 로 기기 id 를 보고 `-d <기기 id>` 를 붙인다.

### 개발: 폰 없이 에뮬레이터에서 실행

```
flutter emulators --launch hapju_test
flutter run --dart-define-from-file=env.json
```

1. 첫 줄은 PC 안의 가상 안드로이드 폰(`hapju_test`)을 켠다. 앱은 아직 실행되지 않는다. 이미 켜져 있으면 건너뛴다.
2. 홈 화면이 뜰 때까지 기다린 뒤 둘째 줄을 실행한다. `env.json` 의 Supabase 주소와 키를 넣어 앱을 빌드하고, 켜진 가상 폰에 설치해서 실행한다.

- `hapju_test` 는 PC 마다 따로 만들어야 한다. `flutter emulators` 목록에 없으면 Android Studio 의 Device Manager 에서 같은 이름으로 만든다 (확인한 구성: Pixel 7, Android 16 / API 36, Google Play 이미지).
- 부팅 직후 "System UI isn't responding" 이 뜨면 Wait 를 누른다. 에뮬레이터가 느려서 나오는 것으로, 앱 오류가 아니다.
- 로그인할 때 Chrome 첫 실행 화면이 나오면 Use without an account 를 누르고 이어서 구글 로그인을 한다.

### 설치 파일(APK) 만들기

```
flutter build apk --release --dart-define-from-file=env.json
```

- 결과: `build\app\outputs\flutter-apk\app-release.apk`
- `--release` 는 배포용, `--debug` 는 개발용 (`app-debug.apk`)
- 지금은 임시(디버그) 서명이다. Play 스토어에 올리려면 서명 설정과 앱 id(`com.example.hapju`) 변경이 필요하다.

### 만든 APK 를 연결된 폰에 설치

```
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

`adb` 를 찾을 수 없으면 `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe` 로 실행한다.

### 점검: 개발 환경과 코드

```
flutter doctor
flutter test
```

- `flutter doctor`: **PC** 를 점검한다. Flutter, Android SDK, Visual Studio 등 개발 도구가 제대로 설치됐는지 보여 준다. `[√]` 는 정상, `[!]` 는 일부 부족, `[X]` 는 없음. 새 PC 를 준비하거나 빌드가 안 될 때 먼저 실행한다.
  - 안드로이드만 쓸 때 Chrome 항목의 `[X]` 는 무시해도 된다.
- `flutter test`: **앱 코드** 를 점검한다. `test/` 의 자동 테스트를 폰이나 에뮬레이터 없이 PC 에서 돌린다. 합주 초대와 재생 맞춤, 박자 계산, 로그아웃 처리 등을 가짜 서버로 확인하므로 `env.json` 도 필요 없다. 코드를 고친 뒤 실행하고, `All tests passed!` 가 나오면 통과다.
  - Windows 에서는 오디오 엔진을 컴파일하므로 Visual Studio 의 "C++를 사용한 데스크톱 개발" 워크로드가 필요하다. 없으면 `Building native assets failed` 로 멈춘다. 앱을 안드로이드에서 실행하는 데는 없어도 된다.

### 그 밖에

| 명령 | 언제 |
| --- | --- |
| `flutter pub get` | 패키지가 바뀌었을 때 |
| `flutter analyze` | 코드 검사 |
| `flutter clean` | 빌드가 꼬였을 때 (다음 빌드가 오래 걸린다) |

> `--dart-define-from-file=env.json` 을 빠뜨리면 Supabase 주소가 없는 앱이 되어 로그인할 수 없다.

첫 빌드는 오디오 엔진을 컴파일하느라 10분 넘게 걸릴 수 있다. 다음부터는 빨라진다.

## 서버 설정 (Supabase)

기존 웹(hapju.vercel.app)과 같은 프로젝트를 써서 계정과 '내 노래'가 이어진다. 대시보드에서 한 번만 하면 된다.

1. **로그인 복귀 주소**: Authentication → URL Configuration → Redirect URLs 에 `hapju://login-callback` 추가.
   빠뜨리면 로그인 뒤 앱이 아니라 웹으로 간다.
2. **밴드 기능**: SQL Editor 에 `supabase/migrations/20261217000000_bands.sql` 전체를 붙여 넣고 Run.
   하기 전에는 개인 연습만 되고 연습 기록도 저장되지 않는다. 기존 웹의 테이블은 바꾸지 않는다.

3. **녹음**: 기존 웹의 DB 설정(`web/hapju/supabase/migrations/` 의 파일 두 개)이 되어 있으면 따로 할 일이 없다.
   웹과 같은 테이블(`sessions`, `tracks`)과 `recordings` 저장소를 쓴다.

## 녹음

기존 웹의 합주방 녹음과 같은 방식이고, 녹음도 함께 쓴다. 앱에서 만든 녹음을 웹에서, 웹에서 만든 녹음을 앱에서 들을 수 있다.

- **혼자**: 개인 연습 화면의 [녹음] → 카운트 뒤에 시작한다. 이미 있는 트랙을 들으며 한 겹씩 더 쌓을 수 있다.
- **합주**: 리더가 합주 화면에서 [녹음]을 켜면 멤버 화면에 [내 연주 녹음]이 나온다. 각자 켠 사람만 다음 [모두 재생]부터 녹음되고, 멈추면 저절로 올라간다.
- **듣기**: 홈의 [녹음]. 트랙마다 볼륨 · M(음소거) · S(솔로) · 싱크(ms)를 맞춘다. 솔로를 뺀 값은 방 전체에 저장된다.
- **내보내기**: 녹음 화면 오른쪽 위 메뉴의 [하나로 합쳐 공유]. 들리는 트랙만 WAV 한 파일로 합친다. 유튜브와 메트로놈 소리는 들어가지 않는다.

알아 둘 점

- 꼭 이어폰을 쓴다. 스피커로 들으면 반주가 마이크로 들어가 트랙마다 겹친다. 블루투스 이어폰은 소리가 늦으므로 유선이 좋다.
- 내 녹음이 늦게 들리면 [녹음 보정]을 올린다. 기기마다 다르며 처음 값 100ms 는 어림값이다.
- 트랙 하나는 최대 50MB(약 8분 40초)이고, 넘는 부분은 저장되지 않는다.
- 올리지 못한 녹음은 [다시 올리기]로 다시 보낸다. 그 전에 앱을 끄면 사라진다.
- 녹음하는 동안에는 템포를 바꿀 수 없고, 구간반복은 한 번만 재생하고 멈춘다.

## 구조

```
lib/
  main.dart                 앱 시작, 라우트, 로그인 연결, 초대장 띄우기
  config.dart               Supabase 접속 값, 로그인 복귀 주소
  auth/auth_service.dart    구글 로그인, 로그인한 계정
  audio/
    beat_engine.dart        카운트·메트로놈 (오디오 시계에 클릭을 예약)
    click_sounds.dart       우드블록·비프·하이햇 소리 만들기
    mic_recorder.dart       마이크 녹음 (첫 샘플이 들어온 시각까지)
    track_player.dart       녹음 트랙들을 오디오 시계에 맞춰 함께 재생
    wav.dart                WAV 읽기·쓰기, 트랙 합치기, 녹음과 곡의 시간 맞추기
  backend/
    backend.dart            서버 기능 인터페이스 (테스트에서 가짜로 바꿔 끼움)
    supabase_backend.dart   Supabase 구현: 밴드, 내 노래, 연습 기록, 실시간 채널
  models/models.dart        Band, Member, Song, SessionSettings, HostSession 등
  models/recording.dart     RecRoom(녹음 방), Track(녹음 트랙)
  state/app_state.dart      앱 상태: 밴드, 접속, 초대, 합주 조종, 개인 연습
  state/recording_store.dart 녹음하기와 올리기
  theme/hapju_theme.dart    색 토큰, 서체
  widgets/
    beat_field.dart         화면을 채우는 박자 막대 + 큰 숫자
    session_stage.dart      합주 중 영상과 박자 (리더·멤버 공용)
    video_panel.dart        유튜브 플레이어
    song_picker.dart        곡 고르기 (링크, 내 노래)
    record_row.dart         합주 화면의 녹음 줄
    track_tile.dart         녹음 트랙 한 줄 (볼륨, 음소거, 솔로, 싱크)
    pulse_rings.dart        퍼지는 원 (홈, 초대장)
    common.dart             버튼, 템포 조절, 카운트 선택, 설정 줄 등
  screens/                  로그인, 홈, 밴드, 합주 설정·준비, 초대장, 리더·멤버 합주, 개인 연습, 녹음 목록·녹음 방
supabase/migrations/        DB 설정 (SQL)
test/widget_test.dart       앱 두 대를 가짜 서버에 붙인 합주 흐름 테스트 등
test/recording_test.dart    녹음 테스트 (소리 계산, 올리기, 합주 녹음)
test/fakes.dart             테스트용 가짜 서버
```

## 합주가 맞춰지는 방법

- 합주는 DB 에 남기지 않고 밴드 실시간 채널(`band:<밴드 id>`)로만 주고받는다.
- 리더가 [모두 재생]을 누르면 "서버 시각 기준 2초 뒤"를 보내고, 각 기기가 그 순간에 카운트를 시작한다.
- 기기마다 남는 차이는 멤버 화면의 싱크 보정(ms)으로 맞춘다.
- 유튜브 곡은 카운트만 소리 나고, 메트로놈 합주는 계속 울린다.

## 아직 없는 것

- 푸시 알림: 초대장은 앱을 켜 둔 멤버에게만 뜬다. 미접속 멤버는 [메시지로 부르기]로 직접 알린다.
- 앱에서 내 노래 저장·편집, 악보 보기 (웹에서 저장한 노래를 불러오는 것은 된다)
- 앱 아이콘, 스토어 출시용 서명

## 나중에 할 일

- **녹음 보정에 소리 출력 지연 자동 반영**: 블루투스 이어폰은 소리가 약 0.24초 늦게 들려서,
  그 소리에 맞춰 친 연주도 그만큼 늦게 녹음된다. 지금은 녹음 화면의 '녹음 보정'(기본 100ms)을
  손으로 올려야 맞는다. 화면 박자는 이미 이 지연만큼 늦춰 보여 주므로
  (`BeatEngine.heardDelay`), 같은 값을 녹음 보정에 더하면 된다.
- **소리 출력 지연 값 확인**: 지연은 안드로이드의 공개되지 않은 기능
  (`AudioManager.getOutputLatency`)으로 묻는다. 갤럭시에서 실제 값이 오는지 확인하고,
  안 오면 사용자가 직접 맞추는 '화면 보정' 설정을 넣는다.

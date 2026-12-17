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

### 그 밖에

| 명령 | 언제 |
| --- | --- |
| `flutter pub get` | 패키지가 바뀌었을 때 |
| `flutter test` | 테스트 실행 |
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

## 구조

```
lib/
  main.dart                 앱 시작, 라우트, 로그인 연결, 초대장 띄우기
  config.dart               Supabase 접속 값, 로그인 복귀 주소
  auth/auth_service.dart    구글 로그인, 로그인한 계정
  audio/
    beat_engine.dart        카운트·메트로놈 (오디오 시계에 클릭을 예약)
    click_sounds.dart       우드블록·비프·하이햇 소리 만들기
  backend/
    backend.dart            서버 기능 인터페이스 (테스트에서 가짜로 바꿔 끼움)
    supabase_backend.dart   Supabase 구현: 밴드, 내 노래, 연습 기록, 실시간 채널
  models/models.dart        Band, Member, Song, SessionSettings, HostSession 등
  state/app_state.dart      앱 상태: 밴드, 접속, 초대, 합주 조종, 개인 연습
  theme/hapju_theme.dart    색 토큰, 서체
  widgets/
    beat_field.dart         화면을 채우는 박자 막대 + 큰 숫자
    session_stage.dart      합주 중 영상과 박자 (리더·멤버 공용)
    video_panel.dart        유튜브 플레이어
    song_picker.dart        곡 고르기 (링크, 내 노래)
    pulse_rings.dart        퍼지는 원 (홈, 초대장)
    common.dart             버튼, 템포 조절, 카운트 선택, 설정 줄 등
  screens/                  로그인, 홈, 밴드, 합주 설정·준비, 초대장, 리더·멤버 합주, 개인 연습
supabase/migrations/        DB 설정 (SQL)
test/widget_test.dart       앱 두 대를 가짜 서버에 붙인 합주 흐름 테스트 등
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

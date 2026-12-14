// 진입점: 각 기능을 초기화합니다. 순서가 중요합니다 (설정 복원 → 화면 → 마지막 곡 → 클라우드).
import './styles/index.css';
import { initAuth } from './auth/auth';
import { initStore } from './library/store';
import { initLibrary, openLast, renderLib } from './library/view';
import { initBeats } from './player/beats';
import { initControls, initKeyboard } from './player/controls';
import { initMetro } from './player/metro';
import { initSections } from './player/sections';
import { initSettings } from './player/settings';
import { initYouTube } from './player/youtube';
import { initLive } from './rtc/live';
import { initTalk } from './rtc/talk';
import { initScoreLink } from './score/link';
import { initSheet } from './score/sheet';
import { initSessionControls } from './session/controls';
import { initMixer } from './session/mixer';
import { initRecorder } from './session/recorder';
import { initSessionView } from './session/view';
import { initStatus } from './ui/status';

initStatus();
initSettings();
initSections();
initBeats();
initStore();
initYouTube();
initControls();
initScoreLink();
initSheet();
initLibrary();
renderLib();
openLast();
initKeyboard();
initMetro();

initSessionView();
initRecorder();
initMixer();
initTalk();
initLive();
initSessionControls();

initAuth();

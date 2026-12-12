// 여러 기능이 함께 보는 화면 상태. (기능별 상태는 각 폴더의 state 에 있습니다)

/** 지금 불러온 곡 / 내 노래 목록 화면 상태 */
export const app = {
  curVid: null as string | null,
  curSongId: null as string | null,
  curTitle: '',
  /** 메트로놈 모드: 유튜브 영상 없이 클릭만 들으며 재생·합주 */
  metro: false,
  /** 'all' | 'none' | 폴더 id */
  selFolder: 'all',
  /** 마지막에 재생한 곡을 자동으로 띄운 상태 */
  landing: false,
  /** 두 번 눌러 삭제 확인 */
  armed: null as string | null,
};

/** 유튜브 플레이어 */
export const yt = {
  player: null as YT.Player | null,
  apiReady: false,
  pendingLoad: null as { id: string; start: number } | null,
  ready: false,
  priming: false,
  primeTimer: 0,
  // 재생을 시작한 직후 영상이 스스로 멈추면 몇 번 다시 재생을 시도합니다.
  expectPlay: false,
  playT: 0,
  retries: 0,
};

/** 카운트인 */
export const cnt = {
  counting: false,
  timers: [] as number[],
  oscs: [] as OscillatorNode[],
};

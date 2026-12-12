// 아래층 모듈이 위층(화면)에 "바뀌었다"고 알릴 때 쓰는 작은 이벤트 버스.
// 호출은 동기식이라 emit() 이 끝나면 듣는 쪽 처리도 끝나 있습니다.
export interface Events {
  /** 설정 칸(BPM·시작 위치 등)이 바뀜 */
  'settings:change': [];
  /** 내 노래 목록을 다시 그려야 함 */
  'lib:render': [];
  /** 카운트인을 시작함 */
  'count:start': [];
  /** 카운트인을 취소함 */
  'count:cancel': [];
  /** 유튜브 플레이어 상태가 바뀜 (YT.PlayerState 값). 메트로놈 모드에서는 메트로놈이 1(재생)·2(멈춤)을 알림 */
  'video:state': [state: number];
  /** 영상을 불러오기 시작함 */
  'video:load': [vid: string, changed: boolean];
  /** 영상 준비 완료 (제목을 알게 됨) */
  'video:ready': [];
  /** 이 기기의 악보 파일 목록이 바뀜 (바뀐 영상 ID) */
  'scores:changed': [vids: string[]];
  /** 합주방 화면 전체 / 참여자 / 최근 방 목록을 다시 그려야 함 */
  'sess:render': [];
  'sess:members': [];
  'sess:rooms': [];
}

type Handler<K extends keyof Events> = (...args: Events[K]) => void;
const handlers: { [K in keyof Events]?: Handler<K>[] } = {};

export function on<K extends keyof Events>(name: K, fn: Handler<K>): void {
  ((handlers[name] ??= []) as Handler<K>[]).push(fn);
}
export function emit<K extends keyof Events>(name: K, ...args: Events[K]): void {
  (handlers[name] as Handler<K>[] | undefined)?.forEach((fn) => fn(...args));
}

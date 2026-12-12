// ----- 합주방 버튼 -----
import { q } from '../cloud/client';
import { cloud, sb } from '../cloud/state';
import { $, $input } from '../lib/dom';
import { errText } from '../lib/util';
import { audio } from '../player/audio';
import { getBar, getBeats, getBpm, getStart } from '../player/settings';
import { setMetro } from '../player/metro';
import { talkOff, talkOn } from '../rtc/talk';
import { app } from '../state';
import type { SessionRow } from '../types';
import { listMics, micOff, micOn } from './mic';
import { createRoom, inviteLink, joinByCode, leaveRoom, loadRooms, roomCodeFromUrl } from './room';
import { presenceTrack, R, S, sessMsg, T } from './state';
import { hostOrSelfStop, hostStart, soloTake } from './take';
import { sessRender } from './view';

const LAT_KEY = 'countin-rec-latency';
const micErr = (e: unknown) => (e && (e as { name?: string }).name === 'NotAllowedError' ? '브라우저에서 마이크 권한을 허용하세요' : errText(e));

/** 로그인 상태가 바뀌었을 때 */
export async function sessOnAuth(user: { id: string } | null): Promise<void> {
  if (!user) {
    if (S.sid) await leaveRoom(true);
    talkOff();
    if (R.node) micOff();
    S.rooms = [];
    S.wantCode = roomCodeFromUrl();
    sessRender();
    return;
  }
  loadRooms();
  const code = S.wantCode || roomCodeFromUrl();
  S.wantCode = '';
  sessRender();
  if (code && !S.sid) joinByCode(code);
}

export function initSessionControls(): void {
  $('talkBtn').addEventListener('click', function (this: HTMLButtonElement) {
    if (T.on) {
      talkOff();
      sessRender();
      return;
    }
    this.disabled = true;
    talkOn()
      .then(() => sessMsg('대화 켬 — 테이크 사이에 서로 말할 수 있어요. 연주 중에는 자동으로 꺼집니다.'))
      .catch((e) => {
        talkOff();
        sessMsg('대화를 켜지 못했습니다: ' + micErr(e));
      })
      .finally(() => {
        this.disabled = false;
        sessRender();
      });
  });
  $('metroBtn').addEventListener('click', () => {
    if (S.sid && !S.isHost) return sessMsg('방 안에서는 방장이 곡·메트로놈을 정해요.');
    setMetro(!app.metro);
    if (S.sid) sessMsg('바꾼 뒤 [지금 곡·설정을 방 전체에 적용]을 눌러야 모두에게 반영돼요.');
  });
  $('soloRec').addEventListener('click', soloTake);
  $('sessCreate').addEventListener('click', () => {
    createRoom();
  });
  $('sessJoinForm').addEventListener('submit', (ev) => {
    ev.preventDefault();
    audio();
    joinByCode($input('sessJoinCode').value);
  });
  // 혼자 시험할 수 있게 가짜 참여자(bot.html)를 새 창으로 띄움.
  // 개발 서버에서는 항상, 배포한 사이트에서는 주소에 ?bot 을 붙여 한 번 열면 이 브라우저에서 계속 보임 (?bot=0 으로 끔)
  let botOn = import.meta.env.DEV;
  try {
    const flag = new URLSearchParams(location.search).get('bot');
    if (flag != null) localStorage.setItem('hapju-bot-btn', flag === '0' ? '' : '1');
    botOn = botOn || localStorage.getItem('hapju-bot-btn') === '1';
  } catch {}
  if (botOn) {
    $('sessBot').hidden = false;
    $('sessBot').addEventListener('click', () => {
      if (S.row) window.open('bot.html?room=' + S.row.code, 'hapju-bot', 'width=700,height=720');
    });
  }
  $('sessCopy').addEventListener('click', function () {
    if (!S.row) return;
    const link = inviteLink(),
      code = S.row.code;
    (navigator.clipboard ? navigator.clipboard.writeText(link) : Promise.reject()).then(
      () => sessMsg('초대 링크를 복사했어요: ' + link),
      () => sessMsg('초대 링크: ' + link + ' (방 코드 ' + code + ')'),
    );
  });
  $('sessStart').addEventListener('click', hostStart);
  $('sessStop').addEventListener('click', hostOrSelfStop);
  $('sessApply').addEventListener('click', function () {
    if (!S.isHost || !(app.metro || app.curVid)) return;
    q<SessionRow>(
      sb()
        .from('sessions')
        .update({
          vid: app.metro ? null : app.curVid,
          title: app.metro ? '' : app.curTitle || '',
          bpm: getBpm(),
          beats: getBeats(),
          start_sec: getStart(),
          bar: getBar(),
        })
        .eq('id', S.sid)
        .select()
        .single(),
    )
      .then((r) => {
        S.row = r;
        sessRender();
        sessMsg('지금 곡·설정을 방 전체에 적용했어요.');
      })
      .catch((e) => sessMsg('적용 실패: ' + errText(e)));
  });
  $('sessLeave').addEventListener('click', () => {
    leaveRoom();
  });
  $('sessDelete').addEventListener('click', function () {
    if (!S.isHost) return;
    if (S.armed !== 'room') {
      S.armed = 'room';
      this.textContent = '한 번 더 누르면 방과 녹음 모두 삭제';
      return;
    }
    S.armed = null;
    this.textContent = '방 삭제';
    const sid = S.sid,
      paths = S.tracks.map((t) => t.path);
    (paths.length ? q(sb().storage.from('recordings').remove(paths)).catch(() => {}) : Promise.resolve())
      .then(() => q(sb().from('sessions').delete().eq('id', sid)))
      .then(() => leaveRoom())
      .then(() => sessMsg('방을 삭제했습니다.'))
      .catch((e) => sessMsg('방 삭제 실패: ' + errText(e)));
  });
  $('micBtn').addEventListener('click', function (this: HTMLButtonElement) {
    if (R.node) {
      micOff();
      return;
    }
    this.disabled = true;
    micOn()
      .then(() => sessMsg('마이크 켬 — 헤드폰을 쓰세요 (스피커 소리가 녹음에 섞여요).'))
      .catch((e) => sessMsg('마이크를 켜지 못했습니다: ' + micErr(e)))
      .finally(() => {
        this.disabled = false;
        sessRender();
      });
  });
  $('micSel').addEventListener('change', () => {
    if (R.node && !R.rec) {
      micOff();
      micOn()
        .catch((e) => sessMsg(errText(e)))
        .finally(sessRender);
    }
  });
  $('sessInst').addEventListener('change', function (this: HTMLInputElement) {
    presenceTrack();
    if (S.sid && cloud.user)
      q(sb().from('session_members').update({ instrument: this.value.trim() }).eq('session_id', S.sid).eq('user_id', cloud.user.id)).catch(() => {});
  });

  const lat = $input('sessLat');
  try {
    lat.value = localStorage.getItem(LAT_KEY) || '0';
  } catch {
    lat.value = '0';
  }
  lat.addEventListener('change', function () {
    try {
      localStorage.setItem(LAT_KEY, this.value);
    } catch {}
  });

  S.wantCode = roomCodeFromUrl();
  listMics();
  sessRender();
}

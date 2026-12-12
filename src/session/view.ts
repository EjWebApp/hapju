// ----- 합주방 화면 -----
import { cloud } from '../cloud/state';
import { on } from '../lib/bus';
import { $, $button, $input } from '../lib/dom';
import { audio } from '../player/audio';
import { app } from '../state';
import type { SessionRow } from '../types';
import { renderTracks } from './mixer';
import { joinByCode, kickMember } from './room';
import { R, S, T } from './state';

/** 방 이름: 곡 제목, 메트로놈 방이면 템포 */
const roomTitle = (r: SessionRow): string => {
  if (r.title || r.vid) return r.title || r.vid!;
  const bpm = Math.round(Number(r.bpm));
  return Number.isFinite(bpm) && bpm > 0 ? '메트로놈 ' + bpm + ' BPM' : '메트로놈';
};

export function sessRender(): void {
  const inRoom = !!S.sid;
  document.body.classList.toggle('guest', inRoom && !S.isHost);
  $('sessCreate').textContent = app.metro ? '메트로놈으로 방 만들기' : '지금 곡으로 방 만들기';
  $('vidVolRow').hidden = app.metro;
  $('sessOut').hidden = inRoom;
  $('sessIn').hidden = !inRoom;
  $('sessCode').textContent = inRoom ? 'Room · ' + S.row!.code : 'Session';
  const loggedIn = !!cloud.user;
  $button('sessCreate').disabled = !loggedIn;
  $input('sessJoinCode').disabled = $button('sessJoinBtn').disabled = !loggedIn;
  if (!inRoom) {
    $('sessNote').textContent = !cloud.sb
      ? '합주방은 Supabase 설정 후 쓸 수 있어요 (README).'
      : !loggedIn && S.wantCode
        ? '로그인하면 방 ' + S.wantCode + ' 에 들어갑니다.'
        : '';
    renderRooms();
    return;
  }
  const row = S.row!;
  $('sessTitle').textContent = roomTitle(row);
  $('sessStart').hidden = !S.isHost;
  $('sessApply').hidden = !S.isHost;
  $('sessDelete').hidden = !S.isHost;
  $('sessStop').textContent = S.isHost ? '모두 정지' : '내 녹음 정지';
  $('sessClock').textContent = S.clockRtt < 0 ? '시계 맞추는 중…' : '시계 오차 ±' + Math.max(1, Math.round(S.clockRtt / 2)) + 'ms';
  $('micBtn').textContent = R.node ? '마이크 끄기' : '마이크 켜기';
  $('retryUp').hidden = !S.pendingUpload;
  $('talkBtn').textContent = T.on ? '💬 대화 끄기' : '💬 대화 켜기';
  renderMembers();
  renderTracks(false);
}

function renderRooms(): void {
  const ul = $('sessList');
  ul.textContent = '';
  $('sessListBox').hidden = !S.rooms.length;
  S.rooms.forEach((r) => {
    const li = document.createElement('li');
    li.className = 'room';
    const b = document.createElement('button');
    b.type = 'button';
    const t = document.createElement('span');
    t.className = 't';
    t.textContent = roomTitle(r);
    const m = document.createElement('span');
    m.className = 'm';
    m.textContent = r.code + (r.host_id === (cloud.user && cloud.user.id) ? ' · 방장' : '') + (r.take ? ' · 테이크 ' + r.take : '');
    b.append(t, m);
    b.addEventListener('click', () => {
      audio();
      joinByCode(r.code);
    });
    li.appendChild(b);
    ul.appendChild(li);
  });
}

function renderMembers(): void {
  if (!S.row) return;
  const row = S.row;
  const ul = $('sessMembers');
  ul.textContent = '';
  const me = cloud.user && cloud.user.id;
  const list = S.members.slice().sort((a, b) => +(b.user_id === row.host_id) - +(a.user_id === row.host_id));
  list.forEach((m) => {
    const p = (S.online[m.user_id] || [])[0];
    const li = document.createElement('li');
    li.className = 'mem' + (p ? ' on' : '');
    const dot = document.createElement('i');
    dot.className = 'dot';
    const nm = document.createElement('b');
    nm.textContent = (p && p.name) || m.name || '참여자';
    const sub = document.createElement('span');
    const inst = (p && p.inst != null ? p.inst : m.instrument) || '';
    sub.textContent = [m.user_id === row.host_id ? '방장' : '', inst, p ? (p.talk ? '💬 ' : '') + (p.mic ? '🎙 ' : '') + (p.status || '') : '오프라인']
      .filter(Boolean)
      .join(' · ');
    li.append(dot, nm, sub);
    if (m.user_id === me) li.classList.add('me');
    else if (S.isHost) {
      // 방장만: 내보내기 (두 번 눌러 확인)
      const key = 'kick:' + m.user_id;
      const kb = document.createElement('button');
      kb.type = 'button';
      kb.className = 'del kick';
      kb.textContent = S.armed === key ? '내보내기 확인' : '내보내기';
      kb.title = nm.textContent + ' 님을 방에서 내보내기';
      kb.addEventListener('click', () => {
        if (S.armed !== key) {
          S.armed = key;
          renderMembers();
          return;
        }
        S.armed = null;
        kb.disabled = true;
        kickMember(m.user_id);
      });
      li.appendChild(kb);
    }
    ul.appendChild(li);
  });
}

export function initSessionView(): void {
  on('sess:render', sessRender);
  on('sess:members', renderMembers);
  on('sess:rooms', renderRooms);
}

// ---------- 악보 보기 (새 탭) ----------
import { $, el } from '../lib/dom';
import { onSettings } from '../player/settings';
import { setStatus } from '../ui/status';

function openScore(): void {
  const raw = el.scoreUrl.value.trim();
  if (!raw) {
    setStatus('악보 링크를 먼저 입력하세요.');
    el.scoreUrl.focus();
    return;
  }
  let u: URL | null;
  try {
    u = new URL(/^https?:\/\//i.test(raw) ? raw : 'https://' + raw);
  } catch {
    u = null;
  }
  if (!u || !/^https?:$/.test(u.protocol) || !u.hostname.includes('.')) {
    setStatus('악보 링크가 올바르지 않습니다.');
    el.scoreUrl.focus();
    return;
  }
  const a = document.createElement('a');
  a.href = u.href;
  a.target = '_blank';
  a.rel = 'noopener noreferrer';
  document.body.appendChild(a);
  a.click();
  a.remove();
  onSettings();
  setStatus('악보를 새 탭에서 열었습니다.');
}

export function initScoreLink(): void {
  $('scoreBtn').addEventListener('click', openScore);
  el.scoreUrl.addEventListener('keydown', function (e) {
    if (e.key === 'Enter') {
      e.preventDefault();
      openScore();
    }
  });
}

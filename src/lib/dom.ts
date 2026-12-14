export function $<T extends HTMLElement = HTMLElement>(id: string): T {
  return document.getElementById(id) as T;
}
export const $input = (id: string) => $<HTMLInputElement>(id);
export const $button = (id: string) => $<HTMLButtonElement>(id);
export const $select = (id: string) => $<HTMLSelectElement>(id);

/** 자주 쓰는 요소 */
export const el = {
  url: $input('url'),
  form: $<HTMLFormElement>('loadForm'),
  go: $button('go'),
  pause: $button('pause'),
  bpm: $input('bpm'),
  beatsN: $input('beatsN'),
  start: $input('start'),
  end: $input('end'),
  loop: $input('loop'),
  useNowEnd: $button('useNowEnd'),
  offset: $input('offset'),
  vol: $input('vol'),
  scoreUrl: $input('scoreUrl'),
  tap: $button('tap'),
  useNow: $button('useNow'),
  status: $('status'),
  beats: $('beats'),
  overlay: $('overlay'),
  count: $('count'),
  placeholder: $('placeholder'),
  bar: $input('bar'),
};

export function btn(text: string, cls: string, fn: () => void): HTMLButtonElement {
  const b = document.createElement('button');
  b.type = 'button';
  b.textContent = text;
  if (cls) b.className = cls;
  b.addEventListener('click', fn);
  return b;
}

/** 글자를 입력하는 칸인지 (단축키를 가로채지 않으려고) */
export function isTextField(t: EventTarget | null): boolean {
  const e = t as HTMLInputElement | null,
    tag = ((e && e.tagName) || '').toLowerCase();
  return tag === 'textarea' || (tag === 'input' && e!.type === 'text');
}

/** 파일로 내려받게 함 */
export function downloadBlob(blob: Blob, name: string): void {
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = name;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 5000);
}

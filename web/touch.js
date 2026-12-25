// 휴대폰/태블릿에서만 켜지는 화면 버튼. 버튼을 누르면 키보드를 누른 것과 똑같은 신호를 게임에 보낸다.
window.TEO_TOUCH = matchMedia('(pointer: coarse)').matches;
window.doggy = {
  playing() {},
  hud() {},
  // 1스테이지부터 트로피까지 걸린 시간(1000분의 1초)을 홈페이지에 알린다
  clear(ms) { dispatchEvent(new CustomEvent('teogames:score', { detail: { board: 'clear', value: ms } })); },
};
if (window.TEO_TOUCH) {
  document.body.classList.add('touch');
  const box = document.getElementById('touch'), canvas = document.getElementById('canvas');
  const KEYS = { ArrowLeft: 'ArrowLeft', ArrowRight: 'ArrowRight', KeyR: 'r', ShiftLeft: 'Shift', KeyZ: 'z', Space: ' ', KeyQ: 'q', Digit1: '1', Digit2: '2', Digit3: '3' };
  const send = (type, code) => canvas.dispatchEvent(new KeyboardEvent(type, { code, key: KEYS[code], bubbles: true, cancelable: true }));
  const release = btn => {
    if (!btn.classList.contains('on')) return;
    btn.classList.remove('on');
    send('keyup', btn.held);
  };
  let active = 0;
  const buttons = [...box.querySelectorAll('button')];
  const slots = buttons.filter(b => b.dataset.slot);
  for (const btn of buttons) {
    btn.addEventListener('pointerdown', e => {
      e.preventDefault();
      if (btn.classList.contains('on')) return;
      btn.setPointerCapture(e.pointerId);
      // 이미 고른 무기를 또 누르면 같은 종류의 다른 무기로 바꾼다
      btn.held = btn.dataset.key || (+btn.dataset.slot === active ? 'KeyQ' : 'Digit' + (+btn.dataset.slot + 1));
      btn.classList.add('on');
      send('keydown', btn.held);
    });
    for (const t of ['pointerup', 'pointercancel', 'lostpointercapture']) btn.addEventListener(t, () => release(btn));
  }
  // 이동 버튼은 손가락을 떼지 않고 밀어서 방향을 바꿀 수 있다
  const [left, right] = box.querySelectorAll('.pad button');
  for (const [a, b] of [[left, right], [right, left]]) a.addEventListener('pointermove', e => {
    if (!a.hasPointerCapture(e.pointerId)) return;
    const r = b.getBoundingClientRect();
    if (e.clientX < r.left || e.clientX > r.right) return;
    release(a);
    b.setPointerCapture(e.pointerId);
    b.held = b.dataset.key;
    b.classList.add('on');
    send('keydown', b.held);
  });
  const releaseAll = () => buttons.forEach(release);
  addEventListener('blur', releaseAll);
  document.addEventListener('visibilitychange', () => { if (document.hidden) releaseAll(); });
  addEventListener('contextmenu', e => e.preventDefault());

  window.doggy.playing = on => { if (!on) releaseAll(); box.hidden = !on; };
  window.doggy.hud = h => {
    active = h.active;
    slots.forEach((btn, i) => {
      btn.classList.toggle('active', i === active);
      btn.style.setProperty('--c', h.colors[i]);
      const name = document.createElement('b'), count = document.createElement('small');
      name.textContent = h.names[i];
      count.textContent = h.counts[i];
      btn.replaceChildren(name, count);
    });
  };
}

// Godot 로 만든 게임(doggy.*)을 불러와서 실행한다. doggy.* 파일은 export_web.sh 가 만든다.
const canvas = document.getElementById('canvas'), loading = document.getElementById('loading');

// 화면에 맞는 가장 큰 16:9 크기로 그린다
function resize() {
  const w = Math.min(innerWidth, innerHeight * 16 / 9), scale = Math.min(devicePixelRatio || 1, 1920 / w);
  canvas.style.width = `${w}px`;
  canvas.style.height = `${w * 9 / 16}px`;
  canvas.width = Math.round(w * scale);
  canvas.height = Math.round(w * scale * 9 / 16);
}
addEventListener('resize', resize);
resize();

// 압축해 둔 큰 파일을 받으면서 바로 푼다
const realFetch = window.fetch;
window.fetch = async (url, options) => {
  const type = /doggy\.(wasm|pck)$/.exec(String(url))?.[1];
  if (!type) return realFetch(url, options);
  const res = await realFetch(`doggy.${type}.bin`, options);
  if (!res.ok) return res;
  return new Response(res.body.pipeThrough(new DecompressionStream('gzip')), {
    headers: { 'Content-Type': type === 'wasm' ? 'application/wasm' : 'application/octet-stream' },
  });
};

function fail(text) {
  document.getElementById('message').textContent = text;
  document.getElementById('progress').hidden = true;
  loading.hidden = false;
}
if (!window.DecompressionStream || Engine.getMissingFeatures({ threads: false }).length) {
  fail('이 브라우저에서는 실행할 수 없어요. 브라우저를 최신으로 업데이트해 주세요.');
} else {
  const SIZE = 45e6; // 압축을 푼 전체 크기(어림값). 진행 막대에만 쓴다
  new Engine({ canvas, executable: 'doggy', args: [], canvasResizePolicy: 0, focusCanvas: true, gdextensionLibs: [] }).startGame({
    onProgress: now => { document.getElementById('progress').value = Math.min(1, now / SIZE); },
  }).then(() => { loading.hidden = true; }, err => {
    console.error(err);
    fail('게임을 불러오지 못했어요. 새로고침해 주세요.');
  });
}

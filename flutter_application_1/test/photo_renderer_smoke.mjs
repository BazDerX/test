// Run from the Flutter project root with Node and an installed Edge browser.
// Serves the same modules and assets used by the editor, only on loopback.
import { createServer } from 'node:http';
import { spawn } from 'node:child_process';
import { readFileSync, createReadStream, existsSync, mkdirSync } from 'node:fs';
import { resolve } from 'node:path';

async function exercise() {
  const outputs = [];
  const check = (condition, label) => { if (!condition) throw Error(label); };
  const canvas = document.querySelector('canvas');
  // Inspect the submitted scene without adding a test API to the renderer.
  const THREE = await import('three');
  let submitted;
  THREE.Scene.prototype.onBeforeRender = function () { submitted = this; };
  const scene = await window.sanaaPlacement.create(canvas);
  const angle = Math.PI / 15;
  const c = Math.cos(angle), s = Math.sin(angle);
  const camera = {
    aspect: 1.4, focal: .5 / Math.tan(33 * Math.PI / 180),
    eye: [0, 1.45, 3.45], right: [1, 0, 0], up: [0, c, -s], back: [0, s, c]
  };
  const draw = placements => scene.draw(JSON.stringify({ camera, placements }), 700, 500);
  const sample = document.createElement('canvas');
  sample.width = 700;
  sample.height = 500;
  const ctx = sample.getContext('2d', { willReadFrequently: true });
  function bounds() {
    ctx.clearRect(0, 0, 700, 500);
    ctx.drawImage(canvas, 0, 0, 700, 500);
    const data = ctx.getImageData(0, 0, 700, 500).data;
    let min = 500, max = -1, pick;
    for (let i = 0; i < data.length; i += 4) {
      if (data[i + 3] < 180) continue; // exclude the soft shadow
      const y = Math.floor(i / 2800);
      min = Math.min(min, y);
      max = Math.max(max, y);
      if (i % 2800 === 1400 && !pick) pick = [.5, (y + 2) / 500];
    }
    return { height: Math.max(0, max - min + 1), pick };
  }
  let chair;
  for (const [name, axis, metres] of [
    ['woo_balance_chair', 0, .64], ['woo_lake_s_160', 2, 2.38],
    ['woo_root', 1, .74], ['sofa4_terra', 0, 3.2]
  ]) {
    const path = 'assets/models/' + name + '.glb';
    const raw = JSON.parse(await scene.load(path));
    const model_scale = metres / raw[axis];
    const p = { instance_id: name, path, model_scale, scale: 1, rotation: 0, world_m: [0, 0, .2] };
    if (!chair) chair = p;
    draw([p]);
    const group = submitted.children.find(node => node.name === name);
    const box = new THREE.Box3().setFromObject(group.children[0], true);
    check(Math.abs(box.min.y) < .00001, name + ' above or below floor');
    const physical = box.getSize(new THREE.Vector3());
    check(Math.abs(physical.toArray()[axis] - metres) < .0001, name + ' metric scale');
    const near = bounds();
    check(near.height > 40, name + ' missing pixels');
    check(near.pick && scene.pick(...near.pick) === name, name + ' mesh pick');
    draw([{ ...p, photo_offset_y: -.2 }]);
    check(scene.pick(near.pick[0], near.pick[1] - .2) === name, name + ' shifted pick');
    const shifted = bounds();
    check(Math.abs(shifted.height - near.height) <= 2, name + ' shift changed size');
    draw([{ ...p, world_m: [0, 0, -1.6] }]);
    const after = new THREE.Box3().setFromObject(group.children[0], true);
    check(after.getSize(new THREE.Vector3()).distanceTo(physical) < .0001, name + ' resized on move');
    const far = bounds();
    check(far.height > 10 && far.height < near.height, name + ' depth');
    outputs.push({ name, raw, scaled: raw.map(v => model_scale * v), near: near.height, far: far.height });
  }
  await scene.load(chair.path);
  const other = { ...chair, instance_id: 'second', world_m: [-.85, 0, .2], rotation: 1.2 };
  draw([chair, other]);
  const chairs = submitted.children.filter(node => node.name === chair.instance_id || node.name === other.instance_id);
  check(chairs.length === 2 && chairs[1].rotation.y === 1.2, 'instance rotation');
  const center = bounds().pick;
  check(scene.pick(...center) === chair.instance_id, 'first chair missing');
  const left = [.5 - camera.focal * .85 / (c * 3.25 + s * 1.1), .59];
  const findLeft = () => {
    for (let i = 0; i < 25; i++) {
      if (scene.pick(left[0], left[1] + i / 200) === 'second') return true;
    }
    return false;
  };
  check(findLeft(), 'rotated second chair missing');
  const photo = new Uint8Array(await (await fetch('/room-photo')).arrayBuffer());
  const preview = await scene.preview(photo);
  check(preview.length > 1000 && preview[0] === 255, 'preview');
  await sanaaPlacement.writeImage('check', preview);
  check((await sanaaPlacement.readImage('check')).length === preview.length, 'stored preview');
  await sanaaPlacement.deleteImage('check');
  draw([other]);
  check(chairs[1].rotation.y === 1.2 && chairs[1].position.x === -.85, 'other pose changed');
  check(!scene.pick(...center) && findLeft(), 'delete changed other instance');
  draw([]);
  check(bounds().height === 0, 'stale pixels after delete');
  scene.dispose();
  canvas.replaceWith(document.createElement('canvas'));

  // Exercise Android's actual JS entry point with the WebView callbacks mocked.
  await new Promise((resolve, reject) => {
    window.PhotoPlacement = { ready: resolve, failed: reject };
    const script = document.createElement('script');
    script.src = '/placement_android.js';
    document.head.appendChild(script);
  });
  const size = await new Promise((resolve, reject) => {
    Object.assign(PhotoPlacement, { loaded: resolve, loadFailed: reject });
    sanaaAndroid.load(chair.path);
  });
  check(size === JSON.stringify(outputs[0].raw), 'different Android bounds');
  sanaaAndroid.draw(JSON.stringify({ camera, placements: [chair] }), 700, 500);
  check(sanaaAndroid.pick(...center) === chair.instance_id, 'Android pick');
  const png = await new Promise((resolve, reject) => {
    Object.assign(PhotoPlacement, { previewReady: resolve, previewFailed: reject });
    sanaaAndroid.preview();
  });
  check(png.startsWith('iVBOR'), 'Android PNG preview');
  return { outputs, previewBytes: preview.length, androidJs: true };
}

const html = readFileSync('web/placement_android.html', 'utf8').replace(
  '<script defer src="placement_android.js"></script>',
  '<script src="/placement_bridge.js"></script><script>(' + exercise.toString() +
  ')().catch(error => ({error:String(error), stack:error.stack})).then(value => ' +
  'fetch("/result",{method:"POST",body:JSON.stringify(value)}))</script>'
);
const server = createServer(async (req, res) => {
  if (req.url === '/') return res.writeHead(200, {'Content-Type':'text/html'}).end(html);
  if (req.url === '/result' && req.method === 'POST') {
    let data = '';
    for await (const chunk of req) data += chunk;
    res.end('ok');
    finish(JSON.parse(data));
    return;
  }
  const url = req.url;
  let file, mime;
  if (/^\/(placement_(renderer|bridge|android)|vendor\/three\/[\w.]+)\.js$/.test(url)) {
    file = 'web' + url;
    mime = 'text/javascript';
  } else if (/^\/assets\/assets\/models\/[\w-]+\.glb$/.test(url)) {
    file = url.slice('/assets/'.length);
    mime = 'model/gltf-binary';
  } else if (url === '/room-photo') {
    file = 'assets/images/room_input.png';
    mime = 'image/png';
  }
  if (!file || !existsSync(file)) return res.writeHead(404).end();
  res.setHeader('Content-Type', mime);
  createReadStream(file).pipe(res);
});
let browser, timer;
function finish(result) {
  clearTimeout(timer);
  console.log(JSON.stringify(result));
  if (result.error) process.exitCode = 1;
  server.close();
  server.closeAllConnections();
  browser?.kill();
}
server.listen(0, '127.0.0.1', () => {
  const profile = resolve('build/photo-edge-profile');
  mkdirSync(profile, { recursive: true });
  browser = spawn(process.env.EDGE_BIN || 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe', [
    '--headless=new', '--no-first-run', '--no-default-browser-check', '--disable-background-networking',
    '--user-data-dir=' + profile, '--use-angle=swiftshader',
    'http://127.0.0.1:' + server.address().port + '/'
  ], { windowsHide: true, stdio: ['ignore', 'ignore', 'inherit'] });
  browser.on('error', error => finish({ error: String(error) }));
  timer = setTimeout(() => finish({ error: 'Edge timed out' }), 90000);
});

import * as THREE from 'three';
import { GLTFLoader } from './vendor/three/GLTFLoader.js';

export async function create(canvas) {
  Object.assign(canvas.style, { width: '100%', height: '100%', pointerEvents: 'none' });
  const renderer = new THREE.WebGLRenderer({
    canvas, alpha: true, antialias: true, preserveDrawingBuffer: true
  });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  renderer.setClearColor(0x000000, 0);
  renderer.autoClear = false;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  const camera = new THREE.PerspectiveCamera(50, 1, .03, 150);
  const lighting = new THREE.Scene();
  lighting.add(new THREE.HemisphereLight(0xffffff, 0xaaa098, 2.5));
  const keyLight = new THREE.DirectionalLight(0xfff3e4, 3);
  keyLight.position.set(-3, 5, 4);
  lighting.add(keyLight);
  const loader = new GLTFLoader();
  const models = new Map();
  const raycaster = new THREE.Raycaster();
  let rendered = new Map();
  let width = 0;
  let height = 0;
  let disposed = false;

  // A soft contact patch on the floor, depth tested with the actual meshes.
  const mask = document.createElement('canvas');
  mask.width = mask.height = 128;
  const ctx = mask.getContext('2d');
  const gradient = ctx.createRadialGradient(64,64,0,64,64,64);
  gradient.addColorStop(0, 'rgba(0,0,0,.36)');
  gradient.addColorStop(.6, 'rgba(0,0,0,.19)');
  gradient.addColorStop(1, 'rgba(0,0,0,0)');
  ctx.fillStyle = gradient;
  ctx.fillRect(0,0,128,128);
  const shadowTexture = new THREE.CanvasTexture(mask);
  const shadowMaterial = new THREE.MeshBasicMaterial({
    map: shadowTexture, transparent: true, depthWrite: false, toneMapped: false
  });
  const plane = new THREE.PlaneGeometry(1,1).rotateX(-Math.PI / 2);

  function release(root) {
    const resources = new Set();
    root.traverse(node => {
      if (node.geometry) resources.add(node.geometry);
      for (const m of [node.material].flat()) {
        if (!m) continue;
        resources.add(m);
        for (const value of Object.values(m)) if (value?.isTexture) resources.add(value);
      }
    });
    resources.forEach(resource => {
      resource.dispose();
      resource.image?.close?.();
    });
  }

  async function load(path) {
    if (!/^assets\/models\/[A-Za-z0-9_-]+\.glb$/.test(path)) throw new Error('Invalid GLB path');
    if (!models.has(path)) {
      const url = new URL('assets/' + path, document.baseURI);
      const { scene } = await loader.loadAsync(url.href);
      if (disposed) { release(scene); throw new Error('Scene closed'); }
      // Precise transformed vertices account for root rotations and nested scales.
      const box = new THREE.Box3().setFromObject(scene, true);
      const size = box.getSize(new THREE.Vector3());
      if (!size.toArray().every(v => Number.isFinite(v) && v > 0)) {
        release(scene);
        throw new Error('Invalid model bounds');
      }
      const center = box.getCenter(new THREE.Vector3());
      const pivot = new THREE.Group();
      pivot.position.set(-center.x, -box.min.y, -center.z);
      pivot.add(scene);
      models.set(path, { pivot, size });
    }
    return JSON.stringify(models.get(path).size.toArray());
  }

  function dispose() {
    if (disposed) return;
    disposed = true;
    models.forEach(({pivot}) => release(pivot));
    models.clear();
    rendered.clear();
    plane.dispose();
    shadowMaterial.dispose();
    shadowTexture.dispose();
    renderer.dispose();
    renderer.forceContextLoss();
  }

  return {
    load,
    draw(json, nextWidth, nextHeight) {
      const { camera: pose, placements } = JSON.parse(json);
      if (width !== nextWidth || height !== nextHeight) {
        width = nextWidth;
        height = nextHeight;
        renderer.setSize(width, height, false);
      }
      camera.aspect = pose.aspect;
      camera.fov = THREE.MathUtils.radToDeg(2 * Math.atan(.5 / (pose.focal * pose.aspect)));
      camera.position.fromArray(pose.eye);
      camera.quaternion.setFromRotationMatrix(new THREE.Matrix4().makeBasis(
        ...[pose.right, pose.up, pose.back].map(axis => new THREE.Vector3(...axis))));
      camera.updateProjectionMatrix();
      camera.updateMatrixWorld();
      const next = new Map();
      for (const p of placements) {
        const def = models.get(p.path);
        if (!def) throw new Error('Model not loaded: ' + p.path);
        let object = rendered.get(p.instance_id);
        if (!object) {
          object = new THREE.Group();
          object.name = p.instance_id;
          const shadow = new THREE.Mesh(plane, shadowMaterial);
          shadow.scale.set(def.size.x * 1.28, 1, def.size.z * 1.28);
          shadow.raycast = () => {};
          object.add(def.pivot.clone(), shadow);
          lighting.add(object);
        }
        object.userData.photoOffset = p.photo_offset_y || 0;
        object.position.fromArray(p.world_m);
        object.rotation.y = p.rotation;
        object.scale.setScalar(p.model_scale * p.scale);
        next.set(p.instance_id, object);
      }
      const active = new Set(placements.map(p => p.path));
      for (const [id, object] of rendered) {
        if (!next.has(id)) lighting.remove(object);
      }
      // Also release a loaded model if it couldn't fit the measured room.
      for (const [path, def] of models) {
        if (!active.has(path)) {
          release(def.pivot);
          models.delete(path);
        }
      }
      rendered = next;
      renderer.clear();
      // A shifted frustum translates the entire projected mesh without
      // lifting it above the eye. Keep one shared depth buffer for occlusion.
      const shifts = new Set();
      for (const object of rendered.values()) shifts.add(object.userData.photoOffset);
      for (const shift of shifts) {
        if (shift) camera.setViewOffset(pose.aspect, 1, 0, -shift, pose.aspect, 1);
        for (const object of rendered.values()) {
          object.visible = object.userData.photoOffset === shift;
        }
        renderer.render(lighting, camera);
        if (shift) camera.clearViewOffset();
      }
      for (const object of rendered.values()) object.visible = true;
    },
    pick(x, y) {

      const forward = camera.getWorldDirection(new THREE.Vector3());
      let closest = Infinity, selected = null;
      for (const [id, object] of rendered) {
        const localY = y - object.userData.photoOffset;
        raycaster.setFromCamera(new THREE.Vector2(2 * x - 1, 1 - 2 * localY), camera);
        const hit = raycaster.intersectObject(object, true)[0];
        if (!hit) continue;
        const depth = -hit.distance * raycaster.ray.direction.dot(forward);
        if (depth < closest) { closest = depth; selected = id; }
      }
      return selected;
    },
    async preview(bytes, mimeType = 'image/jpeg') {
      const image = await createImageBitmap(new Blob([bytes]));
      const preview = document.createElement('canvas');
      preview.width = Math.min(image.width, 1440);
      preview.height = Math.max(1, Math.round(image.height * preview.width / image.width));
      const context = preview.getContext('2d');
      context.drawImage(image, 0, 0, preview.width, preview.height);
      image.close();
      context.drawImage(canvas, 0, 0, preview.width, preview.height);
      const blob = await new Promise(resolve => preview.toBlob(resolve, mimeType, .9));
      if (!blob) throw new Error('Could not encode placement preview');
      return new Uint8Array(await blob.arrayBuffer());
    },
    dispose
  };
}

import * as THREE from 'three';
import { GLTFLoader } from './vendor/three/GLTFLoader.js';

const modelFiles = {
  chair: 'woo_balance_chair.glb',
  sofa: 'sofa4_terra.glb',
  bed: 'woo_lake_s_160.glb',
  table: 'woo_cover_round.glb',
};

export async function create(canvas) {
  Object.assign(canvas.style, { width: '100%', height: '100%', pointerEvents: 'none' });
  const renderer = new THREE.WebGLRenderer({
    canvas, alpha: true, antialias: true, preserveDrawingBuffer: true
  });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  renderer.setClearColor(0x000000, 0);
  renderer.autoClear = false;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  const camera = new THREE.OrthographicCamera(-4, 4, 3, -3, .1, 100);
  camera.position.set(0, 5, 10);
  camera.lookAt(0, 0, 0);
  camera.updateMatrixWorld();
  const lighting = new THREE.Scene();
  lighting.add(new THREE.HemisphereLight(0xffffff, 0xaaa098, 2.5));
  const keyLight = new THREE.DirectionalLight(0xfff3e4, 3);
  keyLight.position.set(-3, 5, 4);
  lighting.add(keyLight);
  const loader = new GLTFLoader();
  const models = new Map();
  const geometries = new Set();
  const materials = new Set();
  const textures = new Set();
  const raycaster = new THREE.Raycaster();
  let rendered = [];
  let width = 0;
  let height = 0;

  function dispose() {
    geometries.forEach(geometry => geometry.dispose());
    materials.forEach(material => material.dispose());
    textures.forEach(texture => {
      texture.dispose();
      texture.image?.close?.();
    });
    renderer.dispose();
    renderer.forceContextLoss();
  }

  const results = await Promise.allSettled(Object.entries(modelFiles).map(async ([id, file]) => {
    const url = new URL(`assets/assets/models/${file}`, document.baseURI);
    const { scene } = await loader.loadAsync(url.href);
    scene.traverse(object => {
      if (!object.isMesh) return;
      geometries.add(object.geometry);
      for (const material of [object.material].flat()) {
        materials.add(material);
        for (const value of Object.values(material)) if (value?.isTexture) textures.add(value);
      }
    });
    const box = new THREE.Box3().setFromObject(scene);
    const size = box.getSize(new THREE.Vector3());
    if (![size.x, size.y, size.z].every(value => Number.isFinite(value) && value > 0)) {
      throw new Error(`Invalid dimensions for ${id}`);
    }
    const center = box.getCenter(new THREE.Vector3());
    scene.position.sub(new THREE.Vector3(center.x, box.min.y, center.z));
    const model = new THREE.Group();
    model.add(scene);
    models.set(id, { model, width: size.x, length: size.z, height: size.y });
  }));
  if (results.some(result => result.status === 'rejected')) {
    dispose();
    throw results.find(result => result.status === 'rejected').reason;
  }

  return {
    dimensions: () => JSON.stringify(Object.fromEntries([...models].map(
      ([id, { width, length, height }]) => [id, { width, length, height }]
    ))),
    draw(json, nextWidth, nextHeight) {
      if (width !== nextWidth || height !== nextHeight) {
        width = nextWidth;
        height = nextHeight;
        renderer.setSize(width, height, false);
        const halfHeight = 4 * height / width;
        camera.top = halfHeight;
        camera.bottom = -halfHeight;
        camera.updateProjectionMatrix();
      }
      const existing = new Map(rendered.map(({ id, object }) => [id, object]));
      rendered = JSON.parse(json).flatMap(place => {
        const definition = models.get(place.furniture_id.slice(4));
        if (!definition) return [];
        const object = existing.get(place.instance_id) ?? definition.model.clone();
        object.position.set(2 * place.x - 1, 1 - 2 * place.y, 0).unproject(camera);
        object.rotation.y = place.rotation;
        object.scale.setScalar(place.scale);
        return [{ id: place.instance_id, object }];
      });
      renderer.clear();
      for (const { object } of rendered) {
        renderer.clearDepth();
        lighting.add(object);
        renderer.render(lighting, camera);
        lighting.remove(object);
      }
    },
    pick(x, y) {
      raycaster.setFromCamera(new THREE.Vector2(2 * x - 1, 1 - 2 * y), camera);
      for (let i = rendered.length - 1; i >= 0; i--) {
        if (raycaster.intersectObject(rendered[i].object, true).length) return rendered[i].id;
      }
      return null;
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

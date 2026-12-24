async function startPlacement() {
  try {
    const { create } = await import('./placement_renderer.js');
    const scene = await create(document.querySelector('canvas'));
    window.sanaaAndroid = {
      async load(path) {
        try { PhotoPlacement.loaded(await scene.load(path)); }
        catch (error) { PhotoPlacement.loadFailed(String(error)); }
      },
      draw: (placements, width, height) => scene.draw(placements, width, height),
      pick: (x, y) => scene.pick(x, y),
      async preview() {
        try {
          const response = await fetch('./room-photo');
          if (!response.ok) throw new Error('Room photo could not be read');
          const bytes = await scene.preview(new Uint8Array(await response.arrayBuffer()), 'image/png');
          const reader = new FileReader();
          reader.onload = () => PhotoPlacement.previewReady(reader.result.split(',')[1]);
          reader.onerror = () => PhotoPlacement.previewFailed('Could not encode preview');
          reader.readAsDataURL(new Blob([bytes], { type: 'image/png' }));
        } catch (error) {
          PhotoPlacement.previewFailed(String(error));
        }
      }
    };
    window.addEventListener('pagehide', () => scene.dispose(), { once: true });
    PhotoPlacement.ready();
  } catch (error) {
    PhotoPlacement.failed(String(error));
  }
}

startPlacement();

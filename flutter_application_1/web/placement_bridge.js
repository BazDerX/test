(() => {
  let database;
  function openImages() {
    database ??= new Promise((resolve, reject) => {
      const request = indexedDB.open('sanaa-placement', 1);
      request.onupgradeneeded = () => request.result.createObjectStore('images');
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    }).catch(error => {
      database = undefined;
      throw error;
    });
    return database;
  }

  async function useImages(mode, operation) {
    const db = await openImages();
    return new Promise((resolve, reject) => {
      const transaction = db.transaction('images', mode);
      const request = operation(transaction.objectStore('images'));
      transaction.oncomplete = () => resolve(request.result ?? null);
      transaction.onabort = () => reject(transaction.error);
    });
  }

  window.sanaaPlacement = {
    create: async canvas => (await import('./placement_renderer.js')).create(canvas),
    writeImage: (key, bytes) => useImages('readwrite', store => store.put(bytes, key)),
    readImage: key => useImages('readonly', store => store.get(key)),
    deleteImage: key => useImages('readwrite', store => store.delete(key))
  };
})();

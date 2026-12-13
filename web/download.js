fetch('/downloads/jaga.apk', { method: 'HEAD', cache: 'no-store' })
  .then(response => {
    if (!response.ok) return;
    document.getElementById('download').hidden = false;
    document.getElementById('download-status').textContent =
      'APK versi 0.5.0+1 untuk latihan, ditandatangani dengan kunci debug.';
  })
  .catch(() => {
    document.getElementById('download-status').textContent =
      'Status unduhan belum dapat diperiksa. Coba lagi nanti.';
  });

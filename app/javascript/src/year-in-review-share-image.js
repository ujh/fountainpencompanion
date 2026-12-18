const PNG = "image/png";

export function pngFile(blob, filename) {
  return new File([blob], filename, { type: PNG });
}

export function canShareFiles() {
  if (typeof navigator.share !== "function" || typeof navigator.canShare !== "function") {
    return false;
  }
  try {
    return navigator.canShare({ files: [pngFile(new Blob([], { type: PNG }), "fpc.png")] });
  } catch {
    return false;
  }
}

export async function fetchPng(src) {
  const response = await fetch(src, { credentials: "same-origin" });
  if (!response.ok) throw new Error(`Could not load ${src}`);
  return response.blob();
}

function download(src, filename) {
  const link = document.createElement("a");
  link.href = src;
  link.download = filename;
  link.hidden = true;
  document.body.append(link);
  link.click();
  link.remove();
}

function setupImages(container) {
  if (!canShareFiles()) return;

  const status = container.querySelector("[data-share-image-status]");
  const pngs = new Map();

  const pngFor = (src) => {
    if (!pngs.has(src)) {
      const png = fetchPng(src);
      png.catch(() => pngs.delete(src));
      pngs.set(src, png);
    }
    return pngs.get(src);
  };

  const share = async (button) => {
    const { src, filename } = button.dataset;
    status.textContent = "";
    button.disabled = true;
    try {
      const data = {
        files: [pngFile(await pngFor(src), filename)],
        text: container.dataset.shareText,
        url: container.dataset.shareUrl
      };
      if (navigator.canShare(data)) {
        await navigator.share(data);
      } else {
        download(src, filename);
      }
    } catch (error) {
      if (error?.name !== "AbortError") {
        status.textContent = "The image could not be shared. Please try again.";
      }
    } finally {
      button.disabled = false;
    }
  };

  container.querySelectorAll("[data-share-image='share']").forEach((button) => {
    button.hidden = false;
    // Sharing must start while the click still counts as a user action, so load early.
    pngFor(button.dataset.src);
    button.addEventListener("click", () => share(button));
  });
}

export function setupShareImages(root = document) {
  root.querySelectorAll("[data-share='images']").forEach(setupImages);
}

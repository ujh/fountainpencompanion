const PNG = "image/png";

export function loadImage(src) {
  return new Promise((resolve, reject) => {
    const image = new Image();
    image.onload = () => resolve(image);
    image.onerror = () => reject(new Error(`Could not load ${src}`));
    image.src = src;
  });
}

export async function renderPng({ src, width, height }) {
  const image = await loadImage(src);
  const canvas = document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  canvas.getContext("2d").drawImage(image, 0, 0, width, height);
  return new Promise((resolve, reject) => {
    canvas.toBlob((blob) => {
      if (blob) resolve(blob);
      else reject(new Error("Could not export the image"));
    }, PNG);
  });
}

export function pngFile(blob, filename) {
  return new File([blob], filename, { type: PNG });
}

export function downloadPng(blob, filename) {
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  link.hidden = true;
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10_000);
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

function setupImages(container) {
  const status = container.querySelector("[data-share-image-status]");
  const shareable = canShareFiles();
  const pngs = new Map();

  const pngFor = ({ dataset }) => {
    if (!pngs.has(dataset.src)) {
      const png = renderPng({
        src: dataset.src,
        width: Number(dataset.width),
        height: Number(dataset.height)
      });
      png.catch(() => pngs.delete(dataset.src));
      pngs.set(dataset.src, png);
    }
    return pngs.get(dataset.src);
  };

  const share = async (blob, filename) => {
    const data = {
      files: [pngFile(blob, filename)],
      text: container.dataset.shareText,
      url: container.dataset.shareUrl
    };
    if (navigator.canShare(data)) {
      await navigator.share(data);
    } else {
      downloadPng(blob, filename);
    }
  };

  const handleClick = async (button) => {
    const { shareImage: action, filename } = button.dataset;
    status.textContent = "";
    button.disabled = true;
    try {
      const blob = await pngFor(button);
      if (action === "share") {
        await share(blob, filename);
      } else {
        downloadPng(blob, filename);
      }
    } catch (error) {
      if (error?.name !== "AbortError") {
        status.textContent =
          action === "share"
            ? "The image could not be shared. Please try again."
            : "The image could not be created. Please try again.";
      }
    } finally {
      button.disabled = false;
    }
  };

  container.querySelectorAll("[data-share-image]").forEach((button) => {
    if (button.dataset.shareImage === "share") {
      button.hidden = !shareable;
      // Sharing must start while the click still counts as a user action, so render early.
      if (shareable) pngFor(button);
    }
    button.addEventListener("click", () => handleClick(button));
  });
  container.hidden = false;
}

export function setupShareImages(root = document) {
  root.querySelectorAll("[data-share='images']").forEach(setupImages);
}

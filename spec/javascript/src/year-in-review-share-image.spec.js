import {
  canShareFiles,
  downloadPng,
  renderPng,
  setupShareImages
} from "year-in-review-share-image";

const LANDSCAPE = "/y/token.svg?v=1";
const STORY = "/y/token.svg?size=story&v=1";

let loadedImages;
let failingSources;
let canvases;
let blobFor;
let clickedLinks;
const originalToBlob = HTMLCanvasElement.prototype.toBlob;

class FakeImage {
  set src(value) {
    this.source = value;
    loadedImages.push(value);
    setTimeout(() => (failingSources.has(value) ? this.onerror() : this.onload()));
  }

  get src() {
    return this.source;
  }
}

function stubNavigator(properties) {
  for (const [name, value] of Object.entries(properties)) {
    Object.defineProperty(navigator, name, { value, configurable: true, writable: true });
  }
}

function markup() {
  return `
    <div data-share="images" data-share-text="My 2026 in ink" data-share-url="https://fpc.ink/y/token" hidden>
      <button type="button" data-share-image="download" data-src="${LANDSCAPE}" data-width="1200" data-height="630" data-filename="fpc-2026.png">Download image</button>
      <button type="button" data-share-image="share" data-src="${LANDSCAPE}" data-width="1200" data-height="630" data-filename="fpc-2026.png" hidden>Share image</button>
      <button type="button" data-share-image="download" data-src="${STORY}" data-width="1080" data-height="1920" data-filename="fpc-2026-story.png">Download story image</button>
      <button type="button" data-share-image="share" data-src="${STORY}" data-width="1080" data-height="1920" data-filename="fpc-2026-story.png" hidden>Share story image</button>
      <p data-share-image-status></p>
    </div>
  `;
}

const container = () => document.querySelector("[data-share='images']");
const button = (action, src = LANDSCAPE) =>
  document.querySelector(`[data-share-image="${action}"][data-src="${src}"]`);
const status = () => document.querySelector("[data-share-image-status]").textContent;

beforeEach(() => {
  loadedImages = [];
  failingSources = new Set();
  canvases = [];
  clickedLinks = [];
  blobFor = (canvas) => new Blob([`png ${canvas.width}x${canvas.height}`], { type: "image/png" });

  vi.stubGlobal("Image", FakeImage);
  vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(function () {
    const canvas = this;
    return {
      drawImage: (image, x, y, width, height) =>
        canvases.push({ canvas, src: image.src, x, y, width, height })
    };
  });
  HTMLCanvasElement.prototype.toBlob = function (callback, type) {
    setTimeout(() => callback(type === "image/png" ? blobFor(this) : null));
  };
  URL.createObjectURL = vi.fn(() => "blob:http://fpc.invalid/png");
  URL.revokeObjectURL = vi.fn();
  vi.spyOn(HTMLAnchorElement.prototype, "click").mockImplementation(function () {
    clickedLinks.push({
      href: this.getAttribute("href"),
      download: this.download,
      inDocument: document.body.contains(this)
    });
  });
  stubNavigator({ share: undefined, canShare: undefined });
  document.body.innerHTML = markup();
});

const nextTask = () => new Promise((resolve) => setTimeout(resolve));

afterEach(async () => {
  vi.useRealTimers();
  for (let task = 0; task < 3; task += 1) await nextTask();
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
  HTMLCanvasElement.prototype.toBlob = originalToBlob;
  delete navigator.share;
  delete navigator.canShare;
});

describe("renderPng", () => {
  it("draws the image at the given size and exports it as PNG", async () => {
    const blob = await renderPng({ src: STORY, width: 1080, height: 1920 });

    expect(loadedImages).toEqual([STORY]);
    expect(canvases).toHaveLength(1);
    expect(canvases[0]).toMatchObject({ src: STORY, x: 0, y: 0, width: 1080, height: 1920 });
    expect(canvases[0].canvas.width).toBe(1080);
    expect(canvases[0].canvas.height).toBe(1920);
    expect(blob.type).toBe("image/png");
    expect(await blob.text()).toBe("png 1080x1920");
  });

  it("fails when the image does not load", async () => {
    failingSources.add(LANDSCAPE);

    await expect(renderPng({ src: LANDSCAPE, width: 1200, height: 630 })).rejects.toThrow(
      "Could not load"
    );
    expect(canvases).toEqual([]);
  });

  it("fails when the canvas cannot export", async () => {
    blobFor = () => null;

    await expect(renderPng({ src: LANDSCAPE, width: 1200, height: 630 })).rejects.toThrow(
      "Could not export"
    );
  });
});

describe("downloadPng", () => {
  it("downloads the PNG through a temporary link and frees its URL later", () => {
    vi.useFakeTimers();
    const blob = new Blob(["png"], { type: "image/png" });

    downloadPng(blob, "fpc-2026.png");

    expect(URL.createObjectURL).toHaveBeenCalledWith(blob);
    expect(clickedLinks).toEqual([
      { href: "blob:http://fpc.invalid/png", download: "fpc-2026.png", inDocument: true }
    ]);
    expect(document.querySelector("a")).toBeNull();
    expect(URL.revokeObjectURL).not.toHaveBeenCalled();

    vi.advanceTimersByTime(10_000);

    expect(URL.revokeObjectURL).toHaveBeenCalledWith("blob:http://fpc.invalid/png");
  });
});

describe("canShareFiles", () => {
  it("is false without the Web Share API", () => {
    expect(canShareFiles()).toBe(false);
  });

  it("is false when the browser cannot share files", () => {
    stubNavigator({ share: vi.fn(), canShare: vi.fn(() => false) });

    expect(canShareFiles()).toBe(false);
  });

  it("is false when asking throws", () => {
    stubNavigator({
      share: vi.fn(),
      canShare: vi.fn(() => {
        throw new TypeError("no files");
      })
    });

    expect(canShareFiles()).toBe(false);
  });

  it("is true when the browser can share a PNG file", () => {
    const canShare = vi.fn(() => true);
    stubNavigator({ share: vi.fn(), canShare });

    expect(canShareFiles()).toBe(true);
    const [file] = canShare.mock.calls[0][0].files;
    expect(file).toBeInstanceOf(File);
    expect(file.type).toBe("image/png");
  });
});

describe("setupShareImages", () => {
  describe("without file sharing", () => {
    beforeEach(() => setupShareImages());

    it("shows the download buttons and keeps the share buttons hidden", () => {
      expect(container().hidden).toBe(false);
      expect(button("download").hidden).toBe(false);
      expect(button("download", STORY).hidden).toBe(false);
      expect(button("share").hidden).toBe(true);
      expect(button("share", STORY).hidden).toBe(true);
    });

    it("loads no image before a click", () => {
      expect(loadedImages).toEqual([]);
    });

    it("downloads the landscape image as a PNG", async () => {
      button("download").click();

      await vi.waitFor(() => expect(clickedLinks).toHaveLength(1));
      expect(loadedImages).toEqual([LANDSCAPE]);
      expect(clickedLinks[0].download).toBe("fpc-2026.png");
      const blob = URL.createObjectURL.mock.calls[0][0];
      expect(await blob.text()).toBe("png 1200x630");
      expect(button("download").disabled).toBe(false);
    });

    it("downloads the story image at its own size", async () => {
      button("download", STORY).click();

      await vi.waitFor(() => expect(clickedLinks).toHaveLength(1));
      expect(loadedImages).toEqual([STORY]);
      expect(clickedLinks[0].download).toBe("fpc-2026-story.png");
      expect(await URL.createObjectURL.mock.calls[0][0].text()).toBe("png 1080x1920");
    });

    it("renders each image once for repeated downloads", async () => {
      button("download").click();
      await vi.waitFor(() => expect(clickedLinks).toHaveLength(1));
      button("download").click();
      await vi.waitFor(() => expect(clickedLinks).toHaveLength(2));

      expect(loadedImages).toEqual([LANDSCAPE]);
    });

    it("says so when the image cannot be created and tries again on the next click", async () => {
      failingSources.add(LANDSCAPE);
      button("download").click();

      await vi.waitFor(() =>
        expect(status()).toBe("The image could not be created. Please try again.")
      );
      expect(clickedLinks).toEqual([]);
      expect(button("download").disabled).toBe(false);

      failingSources.clear();
      button("download").click();

      await vi.waitFor(() => expect(clickedLinks).toHaveLength(1));
      expect(status()).toBe("");
      expect(loadedImages).toEqual([LANDSCAPE, LANDSCAPE]);
    });
  });

  describe("with file sharing", () => {
    let share;
    let canShare;

    beforeEach(() => {
      share = vi.fn(() => Promise.resolve());
      canShare = vi.fn(() => true);
      stubNavigator({ share, canShare });
      setupShareImages();
    });

    it("shows the share buttons next to the download buttons", () => {
      expect(button("share").hidden).toBe(false);
      expect(button("share", STORY).hidden).toBe(false);
      expect(button("download").hidden).toBe(false);
    });

    it("renders both images before a click, so sharing starts right away", async () => {
      expect(loadedImages).toEqual([LANDSCAPE, STORY]);
      await vi.waitFor(() => expect(canvases).toHaveLength(2));
    });

    it("shares the PNG file with the text and the link", async () => {
      button("share", STORY).click();

      await vi.waitFor(() => expect(share).toHaveBeenCalledTimes(1));
      const data = share.mock.calls[0][0];
      expect(data.text).toBe("My 2026 in ink");
      expect(data.url).toBe("https://fpc.ink/y/token");
      expect(data.files).toHaveLength(1);
      expect(data.files[0]).toBeInstanceOf(File);
      expect(data.files[0].name).toBe("fpc-2026-story.png");
      expect(data.files[0].type).toBe("image/png");
      expect(await data.files[0].text()).toBe("png 1080x1920");
      expect(canShare).toHaveBeenLastCalledWith(data);
      expect(loadedImages).toEqual([LANDSCAPE, STORY]);
      expect(clickedLinks).toEqual([]);
    });

    it("says nothing when the member cancels the share sheet", async () => {
      share.mockRejectedValue(new DOMException("Share canceled", "AbortError"));
      button("share").click();

      await vi.waitFor(() => expect(share).toHaveBeenCalled());
      await vi.waitFor(() => expect(button("share").disabled).toBe(false));
      expect(status()).toBe("");
    });

    it("says so when sharing fails", async () => {
      share.mockRejectedValue(new DOMException("Not allowed", "NotAllowedError"));
      button("share").click();

      await vi.waitFor(() =>
        expect(status()).toBe("The image could not be shared. Please try again.")
      );
    });

    it("downloads the image when the browser cannot share this file", async () => {
      canShare.mockImplementation((data) => !data.url);
      button("share").click();

      await vi.waitFor(() => expect(clickedLinks).toHaveLength(1));
      expect(clickedLinks[0].download).toBe("fpc-2026.png");
      expect(share).not.toHaveBeenCalled();
    });

    it("downloads without sharing from the download button", async () => {
      button("download").click();

      await vi.waitFor(() => expect(clickedLinks).toHaveLength(1));
      expect(share).not.toHaveBeenCalled();
    });
  });

  it("does nothing on pages without a share step", () => {
    document.body.innerHTML = "<p>Dashboard</p>";

    expect(() => setupShareImages()).not.toThrow();
    expect(loadedImages).toEqual([]);
  });
});

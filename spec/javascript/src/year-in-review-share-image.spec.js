import { canShareFiles, fetchPng, pngFile, setupShareImages } from "year-in-review-share-image";

const LANDSCAPE = "/y/token.png";
const STORY = "/y/token.png?size=story";

let requests;
let failingSources;
let clickedLinks;

function stubNavigator(properties) {
  for (const [name, value] of Object.entries(properties)) {
    Object.defineProperty(navigator, name, { value, configurable: true, writable: true });
  }
}

function markup() {
  return `
    <div data-share="images" data-share-text="My 2026 in ink" data-share-url="https://fpc.ink/y/token">
      <a href="${LANDSCAPE}" download="fpc-2026.png" data-share-image="download">Download image</a>
      <button type="button" data-share-image="share" data-src="${LANDSCAPE}" data-filename="fpc-2026.png" hidden>Share image</button>
      <a href="${STORY}" download="fpc-2026-story.png" data-share-image="download">Download story image</a>
      <button type="button" data-share-image="share" data-src="${STORY}" data-filename="fpc-2026-story.png" hidden>Share story image</button>
      <p data-share-image-status></p>
    </div>
  `;
}

const button = (src = LANDSCAPE) =>
  document.querySelector(`[data-share-image="share"][data-src="${src}"]`);
const status = () => document.querySelector("[data-share-image-status]").textContent;

beforeEach(() => {
  requests = [];
  failingSources = new Set();
  clickedLinks = [];
  vi.stubGlobal(
    "fetch",
    vi.fn(async (src, options) => {
      requests.push({ src, options });
      if (failingSources.has(src)) return { ok: false, status: 404 };
      return { ok: true, blob: async () => new Blob([`png ${src}`], { type: "image/png" }) };
    })
  );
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
  for (let task = 0; task < 3; task += 1) await nextTask();
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
  delete navigator.share;
  delete navigator.canShare;
});

describe("fetchPng", () => {
  it("loads the stored PNG from the app with the member's cookies", async () => {
    const blob = await fetchPng(STORY);

    expect(requests).toEqual([{ src: STORY, options: { credentials: "same-origin" } }]);
    expect(await blob.text()).toBe(`png ${STORY}`);
  });

  it("fails when the app does not answer with the image", async () => {
    failingSources.add(STORY);

    await expect(fetchPng(STORY)).rejects.toThrow("Could not load");
  });
});

describe("pngFile", () => {
  it("names the PNG", () => {
    const file = pngFile(new Blob(["png"]), "fpc-2026.png");

    expect(file).toBeInstanceOf(File);
    expect(file.name).toBe("fpc-2026.png");
    expect(file.type).toBe("image/png");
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

    it("keeps the share buttons hidden and leaves the download links alone", () => {
      expect(button().hidden).toBe(true);
      expect(button(STORY).hidden).toBe(true);
      expect(document.querySelectorAll("a[download]")).toHaveLength(2);
    });

    it("loads no image", () => {
      expect(requests).toEqual([]);
    });
  });

  describe("with file sharing", () => {
    let share;
    let canShare;

    beforeEach(() => {
      share = vi.fn(() => Promise.resolve());
      canShare = vi.fn(() => true);
      stubNavigator({ share, canShare });
    });

    it("shows the share buttons", () => {
      setupShareImages();

      expect(button().hidden).toBe(false);
      expect(button(STORY).hidden).toBe(false);
    });

    it("loads both images before a click, so sharing starts right away", () => {
      setupShareImages();

      expect(requests.map(({ src }) => src)).toEqual([LANDSCAPE, STORY]);
    });

    it("shares the PNG file with the text and the link", async () => {
      setupShareImages();
      button(STORY).click();

      await vi.waitFor(() => expect(share).toHaveBeenCalledTimes(1));
      const data = share.mock.calls[0][0];
      expect(data.text).toBe("My 2026 in ink");
      expect(data.url).toBe("https://fpc.ink/y/token");
      expect(data.files).toHaveLength(1);
      expect(data.files[0]).toBeInstanceOf(File);
      expect(data.files[0].name).toBe("fpc-2026-story.png");
      expect(data.files[0].type).toBe("image/png");
      expect(await data.files[0].text()).toBe(`png ${STORY}`);
      expect(canShare).toHaveBeenLastCalledWith(data);
      expect(requests).toHaveLength(2);
      expect(clickedLinks).toEqual([]);
      expect(button(STORY).disabled).toBe(false);
    });

    it("says nothing when the member cancels the share sheet", async () => {
      share.mockRejectedValue(new DOMException("Share canceled", "AbortError"));
      setupShareImages();
      button().click();

      await vi.waitFor(() => expect(share).toHaveBeenCalled());
      await vi.waitFor(() => expect(button().disabled).toBe(false));
      expect(status()).toBe("");
    });

    it("says so when sharing fails", async () => {
      share.mockRejectedValue(new DOMException("Not allowed", "NotAllowedError"));
      setupShareImages();
      button().click();

      await vi.waitFor(() =>
        expect(status()).toBe("The image could not be shared. Please try again.")
      );
    });

    it("says so when the image cannot be loaded and loads it again on the next click", async () => {
      failingSources.add(LANDSCAPE);
      setupShareImages();
      button().click();

      await vi.waitFor(() =>
        expect(status()).toBe("The image could not be shared. Please try again.")
      );
      expect(share).not.toHaveBeenCalled();

      failingSources.clear();
      button().click();

      await vi.waitFor(() => expect(share).toHaveBeenCalledTimes(1));
      expect(status()).toBe("");
      expect(requests.map(({ src }) => src).filter((src) => src === LANDSCAPE)).toHaveLength(2);
    });

    it("downloads the image from the app when the browser cannot share this file", async () => {
      canShare.mockImplementation((data) => !data.url);
      setupShareImages();
      button().click();

      await vi.waitFor(() => expect(clickedLinks).toHaveLength(1));
      expect(clickedLinks[0]).toEqual({
        href: LANDSCAPE,
        download: "fpc-2026.png",
        inDocument: true
      });
      expect(document.querySelectorAll("a[hidden]")).toHaveLength(0);
      expect(share).not.toHaveBeenCalled();
    });
  });

  it("does nothing on pages without a share step", () => {
    document.body.innerHTML = "<p>Dashboard</p>";
    stubNavigator({ share: vi.fn(), canShare: vi.fn(() => true) });

    expect(() => setupShareImages()).not.toThrow();
    expect(requests).toEqual([]);
  });
});

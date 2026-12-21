import { JSDOM, VirtualConsole } from "jsdom";
import { readFileSync } from "node:fs";
import path from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";

const bundlePath = path.resolve(import.meta.dirname, "../../tmp/bundle-test/application.js");

const page = `<!DOCTYPE html>
<html>
  <body>
    <div id="new-public-inks"></div>
  </body>
</html>`;

let dom;

afterEach(() => dom?.window.close());

function loadBundle() {
  const errors = [];
  const virtualConsole = new VirtualConsole();
  virtualConsole.on("jsdomError", (error) => errors.push(error));
  dom = new JSDOM(page, {
    url: "http://fpc.invalid/users/1",
    runScripts: "outside-only",
    pretendToBeVisual: true,
    virtualConsole
  });
  dom.window.fetch = () => new Promise(() => {});
  dom.window.eval(readFileSync(bundlePath, "utf8"));
  return { document: dom.window.document, errors };
}

describe("the production bundle", () => {
  it("mounts a React component without errors", async () => {
    const { document, errors } = loadBundle();

    await vi.waitFor(() =>
      expect(document.getElementById("new-public-inks").children.length).toBeGreaterThan(0)
    );
    expect(errors).toEqual([]);
  });
});

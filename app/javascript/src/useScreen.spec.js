import { act, renderHook } from "@testing-library/react";
import { useScreen } from "./useScreen";

const SMALL = "(max-width: 768px)";
const LARGE = "(min-width: 993px)";

const stubMatchMedia = (matchingQuery) => {
  const lists = {};
  vi.spyOn(window, "matchMedia").mockImplementation((query) => {
    lists[query] ??= {
      matches: query === matchingQuery,
      listeners: new Set(),
      addEventListener: vi.fn((_type, listener) => lists[query].listeners.add(listener)),
      removeEventListener: vi.fn((_type, listener) => lists[query].listeners.delete(listener))
    };
    return lists[query];
  });
  return lists;
};

describe("useScreen", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("reports the size whose media query matches", () => {
    stubMatchMedia(SMALL);

    const { result } = renderHook(() => useScreen());

    expect(result.current).toEqual({ isSmall: true, isMedium: false, isLarge: false });
  });

  it("switches size when another media query starts matching", () => {
    vi.spyOn(window, "requestAnimationFrame").mockImplementation((callback) => {
      callback(0);
      return 0;
    });
    const lists = stubMatchMedia(SMALL);
    const { result } = renderHook(() => useScreen());

    act(() => {
      lists[LARGE].listeners.forEach((listener) => listener({ matches: true }));
    });

    expect(result.current).toEqual({ isSmall: false, isMedium: false, isLarge: true });
  });

  it("removes its change listeners on unmount", () => {
    const lists = stubMatchMedia(SMALL);
    const { unmount } = renderHook(() => useScreen());

    unmount();

    Object.values(lists).forEach((list) => {
      expect(list.removeEventListener).toHaveBeenCalledTimes(1);
      expect(list.listeners.size).toBe(0);
    });
    expect(Object.keys(lists)).toHaveLength(3);
  });
});

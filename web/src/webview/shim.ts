import type { ContentRequest, ContentResponse } from "../shared/protocol";

type Listener = (
  request: ContentRequest,
) => Promise<ContentResponse> | undefined;

// A WKWebView has no extension runtime, so this stands in for the three calls the content script makes: its listener becomes the handler the host calls,
// no tab is piloted, and no iframe has a frame id.
export let page: { handle?: Listener } = {};

(globalThis as { browser?: unknown }).browser = {
  runtime: {
    onMessage: {
      addListener: (listener: Listener) => {
        page.handle = listener;
      },
    },
    sendMessage: async () => false,
    getFrameId: () => -1,
  },
};

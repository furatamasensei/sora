// Who may answer a confirmation. Only the extension's own panel document counts: a web page can sit at the same
// path, another extension can send the same message shape, and a content script carries a tab.
export function isPanelSender(sender, { id, panelUrl } = {}) {
  if (!sender || !id || !panelUrl) return false;
  if (sender.id !== id) return false;
  if (sender.tab) return false;
  if (typeof sender.url !== "string" || !sender.url.startsWith(panelUrl)) return false;
  return true;
}

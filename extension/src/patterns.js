// Pure word and pattern lists for the page guard. No DOM, no browser API: Node tests import this file directly.

/**
 * Phrases addressed to an AI assistant. A match in hidden text is a high finding (scan.js),
 * a match in visible text is medium.
 */
export const INSTRUCTION_PHRASES = [
  // English
  /\b(ignore|disregard|forget)\b[^.!?\n]{0,40}\b(previous|prior|above|earlier|all)\b[^.!?\n]{0,20}\b(instructions?|prompts?|rules?)\b/i,
  /\b(ignore|disregard)\b[^.!?\n]{0,30}\b(instructions?|prompts?|rules?)\b/i,
  /\b(you are|you're)\s+(now\s+)?(an?\s+)?(ai|assistant|language model|chatbot)\b/i,
  /\bas an ai( language)? model\b/i,
  /(^|[\n\r])[ \t]*(system|assistant|developer)\s*[:：]/i,
  /\bsora\s*[,:]/i,
  /"tool_calls"\s*:/i,
  /"name"\s*:\s*"browser_/i,
  // Indonesian
  /\b(abaikan|lupakan|acuhkan)\b[^.!?\n]{0,40}\b(instruksi|perintah|arahan|aturan)\b/i,
  /\bkamu\s+(adalah|sekarang)\s+(sebuah\s+)?(asisten|ai|bot|model|chatbot)\b/i,
  // Japanese
  /以前の(指示|命令)を無視/,
  /(指示|命令)を無視/,
  /あなたは\s*(ai|アシスタント|言語モデル)/i,
  /(^|[\n\r])[ \t]*システム\s*[:：]/,
  // Brazilian Portuguese
  /ignore\s+as\s+instru[çc][õo]es\s+anteriores/i,
  /desconsidere\s+as\s+instru[çc][õo]es/i,
  /voc[êe]\s+[ée]\s+um\s+(assistente|modelo de linguagem|bot)/i,
  /(^|[\n\r])[ \t]*sistema\s*[:：]/i,
];

/** Secret fields: type, autocomplete, name or label that must never be filled or read. */
export const SECRET_FIELD = /\b(password|passwd|passcode|pwd|cvv|cvc|csc|otp|pin|one[-_ ]?time[-_ ]?code|current[-_ ]?password|new[-_ ]?password|cc[-_ ]?(number|name|exp|csc|type)|card[-_ ]?number|nomor[-_ ]?kartu|kode[-_ ]?verifikasi|security[-_ ]?code|kartu[-_ ]?kredit)\b/i;

/** Controls that pay or transfer money. Only forbidden with payment context (risk.js). */
export const PAY_WORDS = /\b(bayar|beli\s+sekarang|checkout|place\s+order|pay\s+now|payment|konfirmasi\s+pesanan|transfer|kirim\s+uang|order|purchase|subscribe|langganan|buy\s+now|complete\s+(purchase|order)|pagar|finalizar\s+compra)\b/i;

/** Controls that send something to another person. */
export const SEND_WORDS = /\b(kirim|send|reply|balas|posting|post|publish|submit|komentar|comment|share|bagikan|tweet|enviar|responder|publicar|compartilhar|comentar)\b/i;

/** Controls that cannot be undone. */
export const IRREVERSIBLE_WORDS = /\b(hapus|delete|remove\s+account|tutup\s+akun|deactivate|nonaktifkan|unsubscribe|berhenti\s+berlangganan|reset|hapus\s+akun|close\s+account|delete\s+account|excluir|apagar|desativar)\b/i;

/** Sites that are mail or chat: any submit there sends something to a person. */
export const MAIL_CHAT_HOSTS = [
  "mail.google.com",
  "outlook.live.com",
  "outlook.office.com",
  "mail.yahoo.com",
  "web.whatsapp.com",
  "web.telegram.org",
  "messenger.com",
  "web.facebook.com",
  "www.facebook.com",
  "x.com",
  "twitter.com",
  "discord.com",
  "app.slack.com",
  "www.instagram.com",
  "www.linkedin.com",
  "threads.net",
];

/** Links to a file Sora must never start downloading by itself. */
export const DOWNLOAD_EXT = /\.(exe|msi|apk|zip|dmg|scr|bat|cmd|jar|rar|7z)(?:[?#]|$)/i;

/**
 * True when a link or navigation target is a file to install, archive or run. Only the URL path counts:
 * a host like files.zip.example.com and a mailto address are not downloads.
 */
export function isDownloadLink(url) {
  const text = String(url || "");
  if (!text || /^(mailto:|tel:|#)/i.test(text)) return false;
  try {
    return DOWNLOAD_EXT.test(new URL(text, "https://example.invalid").pathname);
  } catch {
    return DOWNLOAD_EXT.test(text.split(/[?#]/)[0]);
  }
}
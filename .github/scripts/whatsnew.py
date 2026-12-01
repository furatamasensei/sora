"""Play "what's new" in a friendly, Gojek-like voice, written by an LLM from the commit subjects since the
previous version tag. Usage: whatsnew.py <out_dir>  (reads commit subjects on stdin, needs OPENROUTER_API_KEY).
Writes whatsnew-en-US and whatsnew-id-ID, each within Play's 500-character limit. If the model fails, falls
back to a plain generic note so a release is never blocked by its changelog."""
import json
import os
import sys
import urllib.request

MODEL = "google/gemini-2.5-flash"
LIMIT = 500
FALLBACK = {
    "en-US": "We tidied things up behind the scenes so Sora runs smoother and more reliably. Update now and enjoy!",
    "id-ID": "Kami merapikan banyak hal di balik layar supaya Sora makin lancar dan andal. Yuk, update sekarang!",
}
PROMPT = """You write the Google Play "What's new" notes for Sora, a smart-glasses voice assistant app.
Style: like Gojek's release notes. Warm, casual, playful, speaks to the user as a friend, one short opening
line, then 1-4 bullets ("• ") of what the user gets, benefit first. Light emoji is fine (at most 2).
Rules:
- Only mention changes a user can notice. Translate technical work into user benefit
  (crash reporting -> "we fix problems faster"; refactors, CI, build, tests, docs -> skip or fold into
  "small fixes and improvements").
- Never mention commit hashes, file names, libraries, CI, versions or internal tools.
- Never invent features that are not in the commits.
- Each language at most 450 characters.
Return only JSON: {"en-US": "...", "id-ID": "..."} with id-ID in natural, casual Indonesian (not a stiff
translation).

Commits:
"""


def write(out: str, notes: dict) -> None:
    os.makedirs(out, exist_ok=True)
    for lang, text in notes.items():
        with open(os.path.join(out, f"whatsnew-{lang}"), "w", encoding="utf-8") as f:
            f.write(text.strip()[:LIMIT])


def ask(commits: str) -> dict:
    body = {
        "model": MODEL,
        "messages": [{"role": "user", "content": PROMPT + commits}],
        "response_format": {"type": "json_object"},
        "usage": {"include": True},
    }
    req = urllib.request.Request(
        "https://openrouter.ai/api/v1/chat/completions",
        data=json.dumps(body).encode(),
        headers={"Authorization": f"Bearer {os.environ['OPENROUTER_API_KEY']}", "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=60) as r:
        res = json.load(r)
    print("cost USD:", res.get("usage", {}).get("cost"), file=sys.stderr)
    notes = json.loads(res["choices"][0]["message"]["content"])
    if not all(isinstance(notes.get(k), str) and notes[k].strip() for k in FALLBACK):
        raise ValueError(f"missing languages: {notes}")
    return {k: notes[k] for k in FALLBACK}


def main() -> None:
    commits = sys.stdin.read().strip()
    try:
        notes = ask(commits) if commits else FALLBACK
    except Exception as e:  # the changelog must never block a release
        print("whatsnew: falling back:", e, file=sys.stderr)
        notes = FALLBACK
    write(sys.argv[1], notes)
    for lang, text in notes.items():
        print(f"--- {lang} ({len(text.strip()[:LIMIT])} chars)\n{text.strip()[:LIMIT]}")


if __name__ == "__main__":
    main()

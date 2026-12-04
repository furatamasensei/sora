"""Play "what's new" in a friendly, Gojek-like voice, written by an LLM from the commit subjects since the
previous version tag. Usage: whatsnew.py <out_dir> <version> [previous_notes.json]
Reads commit subjects on stdin, needs OPENROUTER_API_KEY. previous_notes.json is a JSON list of earlier
release notes (the GitHub Releases' bodies): every opening line must differ from all of them.
Writes whatsnew-en-US, whatsnew-id-ID and release.md (the GitHub Release body, the next run's history).
If the model fails, falls back to a generic note carrying the version, so a release is never blocked."""
import json
import os
import re
import sys
import urllib.request

MODEL = "google/gemini-2.5-flash"
LIMIT = 500
LANGS = ("en-US", "id-ID")
TRIES = 3
PROMPT = """You write the Google Play "What's new" notes for Sora, a voice assistant app for phones and computers.
Style: like Gojek's release notes. Warm, casual, playful, speaks to the user as a friend, one short opening
line, then 1-4 bullets ("• ") of what the user gets, benefit first. Light emoji is fine (at most 2).
Rules:
- Only mention changes a user can notice. Translate technical work into user benefit
  (crash reporting -> "we fix problems faster"; refactors, CI, build, tests, docs -> skip or fold into
  "small fixes and improvements").
- Never mention commit hashes, file names, libraries, CI, versions or internal tools.
- Never invent features that are not in the commits.
- Each language at most 450 characters.
- The opening line must be fresh: a different greeting, angle and wording from every earlier opening below.
Return only JSON: {"en-US": "...", "id-ID": "..."} with id-ID in natural, casual Indonesian (not a stiff
translation).
"""


def fallback(version: str) -> dict:
    return {
        "en-US": f"Sora {version} has landed! 🚀\n• Small fixes and improvements so Sora runs smoother.",
        "id-ID": f"Sora {version} sudah mendarat! 🚀\n• Perbaikan kecil biar Sora makin lancar.",
    }


def norm(line: str) -> str:
    return re.sub(r"[^\w]+", " ", line.lower()).strip()


def opening(text: str) -> str:
    return next((l for l in text.strip().splitlines() if l.strip()), "")


def earlier_openings(previous: list) -> list:
    """The line after each `## <lang>` header of the earlier release.md bodies."""
    return [m.strip() for body in previous for m in re.findall(r"^## [\w-]+\r?\n(.+)$", body, re.M)]


def repeats(notes: dict, used: set) -> list:
    return [opening(notes[k]) for k in LANGS if norm(opening(notes[k])) in used]


def ask(commits: str, earlier: list, avoid: list) -> dict:
    content = PROMPT + "\nEarlier openings (never reuse):\n" + "\n".join(f"- {o}" for o in earlier or ["(none yet)"])
    if avoid:
        content += "\nYour last try reused these, write new ones:\n" + "\n".join(f"- {o}" for o in avoid)
    content += "\n\nCommits:\n" + commits
    body = {
        "model": MODEL,
        "messages": [{"role": "user", "content": content}],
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
    if not all(isinstance(notes.get(k), str) and notes[k].strip() for k in LANGS):
        raise ValueError(f"missing languages: {notes}")
    return {k: notes[k].strip()[:LIMIT] for k in LANGS}


def notes_for(commits: str, version: str, previous: list) -> dict:
    earlier = earlier_openings(previous)
    used = {norm(o) for o in earlier}
    avoid: list = []
    for _ in range(TRIES if commits else 0):
        try:
            notes = ask(commits, earlier, avoid)
        except Exception as e:  # the changelog must never block a release
            print("whatsnew: model failed:", e, file=sys.stderr)
            break
        avoid = repeats(notes, used)
        if not avoid:
            return notes
        print("whatsnew: repeated opening, retrying:", avoid, file=sys.stderr)
    return fallback(version)


def main() -> None:
    out, version = sys.argv[1], sys.argv[2]
    previous = json.load(open(sys.argv[3], encoding="utf-8")) if len(sys.argv) > 3 else []
    notes = notes_for(sys.stdin.read().strip(), version, [b for b in previous if b])
    os.makedirs(out, exist_ok=True)
    for lang, text in notes.items():
        with open(os.path.join(out, f"whatsnew-{lang}"), "w", encoding="utf-8") as f:
            f.write(text)
        print(f"--- {lang} ({len(text)} chars)\n{text}")
    with open(os.path.join(out, "release.md"), "w", encoding="utf-8") as f:
        f.write("\n\n".join(f"## {lang}\n{notes[lang]}" for lang in LANGS) + "\n")


if __name__ == "__main__":
    main()

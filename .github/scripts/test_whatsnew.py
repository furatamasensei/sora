"""Offline self-check for whatsnew.py: python .github/scripts/test_whatsnew.py"""
import whatsnew as w

body = "## en-US\nHey there! New stuff ✨\n• a\n\n## id-ID\nHai hai! Ada update ✨\n• b\n"
assert w.earlier_openings([body]) == ["Hey there! New stuff ✨", "Hai hai! Ada update ✨"]

used = {w.norm(o) for o in w.earlier_openings([body])}
# same words, different punctuation/case/emoji still counts as a repeat
assert w.repeats({"en-US": "hey there, new STUFF!\n• x", "id-ID": "Halo!\n• y"}, used) == ["hey there, new STUFF!"]
assert w.repeats({"en-US": "Fresh drop!\n• x", "id-ID": "Halo!\n• y"}, used) == []

# no commits: the fallback, whose opening carries the version so it is unique too
notes = w.notes_for("", "1.0.3", [body])
assert notes["en-US"].startswith("Sora 1.0.3 ") and notes["id-ID"].startswith("Sora 1.0.3 ")
print("ok")

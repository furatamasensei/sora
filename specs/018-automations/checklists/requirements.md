# Requirements checklist — 018-automations

- [x] A schedule exists for daily, weekly (several weekdays) and monthly (day N), in the owner's time zone.
- [x] The run happens on the server with no device online, at most once per slot.
- [x] The run is charged its real cost to the account's quota; a used-up quota or a lapsed subscription skips it and
      records why.
- [x] The tool set is read-only plus "add to-do" and "add note"; nothing sends, deletes or calls Google.
- [x] An ok run lands in `/sessions` (device "Automation", title = name) and in the run inbox.
- [x] Every run is in the inbox with id, time, status and summary.
- [x] At most 10 automations per account.
- [x] Runs time out after 2 minutes.
- [x] The app page lists, toggles, creates, edits, deletes (with confirmation) and runs now.
- [x] The page draws from cache first (no loading flash) and refreshes.
- [x] Four languages for every new string.
- [x] The run inbox is exposed for the parallel notifications page; no notifications page is built here.
- [x] No new dependency, no new secret, no email or personal data in provider requests.

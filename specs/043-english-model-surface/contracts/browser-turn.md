# Contract: `/browser/turn` (web extension, specs/031)

- Request body gains `"contract": 2`. With it, the server offers the English browser tools (`browser_view`, `browser_click {number}`, `browser_type {number, text, submit}`, `browser_scroll {direction: up|down}`, `browser_back`, `browser_open {url}`) and an English system prompt.
- Without `contract` (an extension built before 043), the server offers the old Indonesian names and parameters (`browser_lihat`, `browser_klik {nomor}`, `browser_ketik {nomor, teks, kirim}`, `browser_gulir {arah: atas|bawah}`, `browser_kembali`, `browser_buka {url}`), so the old extension's name map still matches. The prompt is English in both cases.
- The page fence (`<page_data>`), verdict gating and the refusal reply are unchanged.

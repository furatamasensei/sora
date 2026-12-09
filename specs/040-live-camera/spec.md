# Feature Specification: Live Camera

**Feature Branch**: `040-live-camera`
**Created**: 2026-12-09
**Status**: Approved

## User Stories

### US1: Entry Points on Mobile
As a mobile user (Android/iOS), I can toggle Live Camera from Card Mode, Chat, and Voice Mode. Desktop/Web do not show the mobile live-camera button.

### US2: Live Voice & Vision Query
As a user in Live Camera mode, I see a full-screen live preview. When I speak (or type) a question, Sora captures a sharp JPEG frame (≤ 1.5 MB base64) and sends it with my question to `POST /chat`, replying with speech-synced text, Markdown, and OpenUI.

### US3: Camera Controls & Barge-in
As a user, I can flip between back/front cameras, toggle flash/torch on the back camera, switch to typing if needed, and interrupt Sora mid-reply (barge-in).

### US4: Privacy & Permissions
Camera permission is requested on demand; if denied, a plain Indonesian explanation with Open Settings / Retry is shown. Camera hardware is released immediately when leaving Live Camera or backgrounding the app.

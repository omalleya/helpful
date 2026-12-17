---
name: desktop-demo
description: Use for every product demo, walkthrough, before/after recording and PR video. Capture the real mobile or web app on a local server and switch windows to relevant database rows or Temporal runs. Also use for narration, voice memo sync and demo revisions.
---

# Desktop demo

Deliver a playable local MP4, not just a storyboard. Work through setup, capture and editing without asking for approval between scenes. Ask only when missing access, an external recipient, or a consequential action needs the user's decision. Use the project's own demo-video workflow for app startup, test data, recording and voice generation if available; this skill specifies the presentation and evidence standard.

### 1. Prove the story before recording

- Start or verify the local server and required workers for the revision being demonstrated. Confirm the app targets that server and the database and workflow namespace belong to the same environment. Use another environment only on explicit user instruction. If blocked, report the missing prerequisite rather than silently changing the demo.
- Record the interaction in the actual product: a phone or native phone simulator for mobile, a browser for web, both if both are affected. Desktop describes the presentation, not the device. Never replace the product with a transcript, eval dashboard, reconstructed screen or API response.
- For a fix, capture the same action before and after on the base and candidate revisions with matching synthetic data, settings and framing. Identify each revision. If one side is unavailable, say which and why.

- Extract a few frames from any reference video: match its aspect ratio, window placement, typography and pacing. Use the supplied script and voice memo; copy temporary input files into a private scratch folder immediately. Keep recordings, account data and profiles out of version control.
- Choose one synthetic record and a visible before/after. Confirm the environment, permissions, and exact recipient before any external send. Capture the initial state before triggering an irreversible visual change. Run the real workflow once, verify the saved change, and follow the same record through the run detail and final result. Reuse that evidence instead of sending a second message for the camera.
- If the narration says an email arrived, show the actual opened message in the authorized mailbox. A submitted status, reconstructed email or mock inbox is not delivery. If blocked, identify exactly what is verified; never pass off a mock as the real app. Crop out unrelated messages, browser profiles, notifications and secrets. Pause any temporary schedule after the test.

When a database change or Temporal workflow is important or helps explain the result, include it in the cue sheet. Start with the product action, bring each relevant window forward as the effect happens, and return to the visible result. Use a read-only database view filtered to the affected rows and show the relevant fields before and after. In Temporal UI open the exact workflow run and show the event or outcome that matters. Match the record and run to the captured action; a completed workflow alone does not prove a write. Skip windows that add no evidence.

### 2. Cut pictures to the spoken words

If a voice memo exists, treat it as the master timeline: transcribe locally with word timestamps, listen around transitions, and move the **picture**, not the speaker. Otherwise use **Kokoro v1.0 (ONNX), voice `af_heart`**, for both scratch and final narration. When the project has the `demo-video` skill, use its `scripts/voice.sh <demoDir> af_heart` and time the scenes to the generated WAVs. Else use a local Kokoro ONNX runner with the same voice. Never substitute macOS `say` or another system voice. If Kokoro is unavailable, deliver a silent cut and timecoded script and identify the missing prerequisite.

Write a cue sheet before editing. Use actual phrases, not evenly spaced scene lengths:

| When the speaker says… | Bring forward… |
|---|---|
| “This rule runs every hour” | Definition page with schedule and execution identity visible |
| “This record…” | The actual record, identifier and relevant field |
| “The run checked…” | Run history and the specific run, not a dashboard |
| “It moved back” | The changed field on the record |
| “I received…” | The real delivered message with sender and subject legible |

Use a short title card for the premise. For a refresher, show the actual dropdown open and the selected option. Hold one closing card through the final thought rather than adding slides to fill time.

### 3. Build the desktop

Use real app captures on one consistent canvas (e.g. 1440×850). Keep a quiet desktop background and offset the windows so their title bars or edges remain visible. Give each a recognizable title. Bring a window forward **when the cursor clicks it**, rather than cutting between full-screen tabs. Keep the content readable at normal playback size.

Capture native windows or compose genuine screenshots/video clips in a local HTML scene: place each capture in an absolutely positioned window, animate a high-contrast pointer toward the target, show a brief click ring, then change the stacking order. Use actual footage for interactions; a composed window switch must not imply a product action that never happened. For small details, use a short arrow caption pointing precisely to the value without covering it. Hold it long enough to read.

### 4. Verify, hand off, revise

- Export H.264 MP4, `yuv420p`, AAC for narrated cuts, `+faststart`. Keep an editable scene sequence and separate audio until sign-off. For a narrow revision replace only the affected shot or overlay; preserve approved audio and other timings.
- Check the streams and duration with `ffprobe`; decode with `ffmpeg -v error -i final.mp4 -f null -`. Inspect frames at the spoken cues, particularly dropdowns, click targets, arrows, sender identity and transitions. Listen to the last line to check it isn't cut off.
- When publishing to a PR overview, embed the demo with one short caption describing the action and visible result. Replace outdated evidence rather than appending a history. Keep commit IDs and recording or verification history in local notes. Check the demo against the final behavior and recapture affected scenes if it changed.
- Lead with the final video path and a timestamp to review. For voiceover handoff include the silent MP4 and matching script. Never publish by default. On requested cleanup, verify the final first; move only identified demo drafts to Trash and preserve original recordings, references and active profiles.

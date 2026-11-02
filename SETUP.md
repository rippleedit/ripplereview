# RippleReview setup

Done once. About 15 minutes. Do the steps in order.

## 1. Database (Supabase)

1. Supabase → **SQL Editor** → **New query**. Paste all of `supabase/schema.sql`, click **Run**.
2. **Authentication → Sign In / Providers**: turn **off** "Allow new users to sign up".
3. **Authentication → Users → Add user → Create new user**: your own email and a password, tick **Auto Confirm**.
   The first login ever created becomes the admin, so create yours before any client's.

## 2. Dropbox app

1. [dropbox.com/developers/apps](https://www.dropbox.com/developers/apps) → **Create app**:
   **Scoped access** → **App folder** → name it `RippleReview`.
   (It must be "App folder". The app then only ever sees `Dropbox/Apps/RippleReview`.)
2. **Permissions** tab: tick `files.metadata.read`, `files.content.read`, `files.content.write`,
   `sharing.read`, `sharing.write` → **Submit**. (The sharing two power "Copy Dropbox Link".)
3. **Settings** tab: copy the **App key**.
4. In a terminal, in this folder, run:

   ```bash
   node setup/dropbox-token.mjs
   ```

   Paste the App key, click **Allow** in Dropbox, and paste the code back. It prints two secrets.

## 3. Server function (Supabase)

1. **Edge Functions → Secrets**: add the two secrets the script printed:
   `DROPBOX_APP_KEY` and `DROPBOX_REFRESH_TOKEN`.
2. **Edge Functions → Deploy a new function → Via Editor**. Name it `dropbox`.
   Replace the sample code with all of `supabase/functions/dropbox/index.ts` → **Deploy**.
3. Open the function's settings and turn **off** "Enforce JWT verification" (the function checks logins itself).

**Optional, RippleLab ideas:** add `RIPPLELAB_URL` (RippleLab's address) and `RIPPLELAB_KEY` (the key RippleLab
calls `REVIEW_API_KEY`). Without them nothing changes; with them, projects linked in RippleLab show a
"Title & thumbnail ideas" card.

## 4. Connect the website

In Supabase → **Project Settings → API**, copy the **Project URL** and the **publishable** key
(or "anon" key, never the "secret" one) into `js/config.js`.

## 5. Domain

At your domain provider (STRATO), for `review.ripple-edit.com`:
set the subdomain's **CNAME** record to `rippleedit.github.io` (this replaces its A record).

## Daily use

- **New client:** Clients page → "Add a client login" → copy the login message and send it to them.
- **Someone on a client's team** (e.g. `sim-thumbnails`): Clients page → that client's card →
  the person-plus icon. They only see approved cuts, to watch them and download the master.
- **New video (RippleDrop app):** export as usual, named like `SIM-20_Title_LF_v1.mp4`, then drag
  the export from your Exports folder onto RippleDrop (in Applications, or its Dock icon).
  It reads the job code: an existing project gets the new version straight away; a job code
  that isn't in Dropbox yet asks you to confirm the client and project folder name first.
  Two bars show the review copy being made and the upload; then "Uploaded" with a button
  to open it in RippleReview. The review copy (`_PREVIEW_…`) and the master (into the
  project's hidden `_MASTERS`) go straight from the drive to Dropbox; nothing big lands on
  the Mac, and the export itself is never moved. Drop several at once and they queue.
  The first time macOS may ask to let RippleDrop use files on the drive: click Allow.
  Rebuild after code changes with `desktop/RippleDrop/build.sh --install`.
- **The old Proxy Watcher** (`! Start Proxies` in `ERF_WORK2/RippleDrop`) still works but is retired.
- **By hand instead:** export H.264 .mp4, 1080p, ~4–6 Mbps, keyframe every second,
  AAC 256 kbps, and drop it into `Dropbox/Apps/RippleReview/<Client>/<Project>/`.
- **New version:** same folder, same title plus `v2`, `v3`: `Midnight Drive v2.mp4`.
- **Notes into your edit:** Export → "Resolve markers" → in Resolve: Timelines → Import → Timeline Markers from EDL.
- **Try it without any setup:** open the site with `?demo` at the end of the address.

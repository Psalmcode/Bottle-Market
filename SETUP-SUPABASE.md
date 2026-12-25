# Turn on the live backend (about 15 minutes)

Until you do this, the app runs in demo mode: sample data, saved only on each phone. After this, every visitor sees the same board, new posts appear without a refresh, and star ratings are shared.

## Steps

1. Go to supabase.com. Sign up (free). Tap New project. Name it bottle-market. Choose a database password and save it somewhere safe. Pick a region close to Lagos, such as London or Cape Town. Wait about 2 minutes.
2. In the project, open Authentication, then Sign In / Providers. Switch on "Allow anonymous sign-ins". Save.
3. Open SQL Editor, then New query. Paste everything from the file schema.sql. Tap Run. You should see "Success".
4. Open Project Settings, then API Keys. Copy the Project URL. Copy the anon key (or the publishable key).
5. In your GitHub repository, open config.js. Paste the URL and the key between the quotes. Commit. Also upload the new files: index.html, supabase.js, schema.sql, SETUP-SUPABASE.md. Vercel redeploys in about a minute.
6. Test with two phones. Post on the first. The second shows "1 new listing" within seconds. Tap Message on WhatsApp on the second, then rate the first.

Never paste the service_role key or the secret key into config.js. Only the anon or publishable key belongs there.

## What the backend does

- Each visitor gets a private account with no password. It is made the first time they post, rate or message someone.
- Anyone can read the board. Only the owner can delete their own post.
- A price outside ₦100 to 800 per kg is held as Pending review. Only the poster sees it until you approve it.
- WhatsApp numbers are not public. A number is released only when someone taps Message on WhatsApp. Each person can open 30 numbers an hour.
- You can rate someone only after you tapped Message on WhatsApp on one of their listings. One rating each, which you can change.
- Three different people reporting a listing hides it until you check it.
- Limits: 8 posts a day and 15 active listings per person. Listings expire after 14 days. Photos are limited to 300 KB.

## Your admin jobs (SQL Editor)

- See what is waiting: `select id, role, area, qty_kg, rate_kg, status from public.listings where status <> 'live';`
- Approve: `update public.listings set status = 'live' where id = '...';`
- Hide: `update public.listings set status = 'hidden' where id = '...';`
- Remove a bad user and their posts: `delete from auth.users where id = '...';`

## Before real launch

- Supabase limits anonymous sign-ins to 30 an hour for each IP address. Many phones on one mobile network can share an IP address, so raise this under Authentication, Rate Limits.
- Do not turn on CAPTCHA yet. The app does not send the check, so sign-in would stop working. Adding it is the next step before a big launch. Supabase recommends it for anonymous sign-ins.
- If someone clears their browser data they get a new account. Their old posts stay but they cannot manage them. Phone number login is the fix.
- Ratings are not proof of a finished trade. They prove the rater messaged that person.
- Check the current free plan limits on supabase.com. Inactive free projects can be paused.
- This was tested against a local database and a simulated server, not against your project. If any step fails on your project, send me the message you see.

# Bottle Market (prototype)

A working mobile web prototype: calculator, board, post (seller and buyer), seller and buyer profiles with star reviews, and area prices. No build step. It is plain HTML, so Vercel serves it as a static site.

## What is real and what is not

- Every button and field works, and was tested in a browser.
- The listings you see are sample data. Things a visitor posts, reviews, or saves are kept only in that visitor's own browser. Other people do not see them.
- A shared live board needs a backend, for example Supabase or Firebase. That is the next build step.

## Deploy on Vercel

Option A: GitHub (works from a phone)
1. Make a new GitHub repository and upload these four files: index.html, logo.png, favicon.png, README.md.
2. Go to vercel.com/new and import the repository.
3. Framework preset: Other. Leave the build command and output directory empty. Click Deploy.

Option B: Vercel CLI (needs Node on a computer)
1. Unzip this folder and open a terminal in it.
2. Run `npx vercel --prod` and follow the prompts.

No Git? Netlify Drop (app.netlify.com/drop) lets you drag this folder onto the page and gives you a link.

## Add a domain

In the Vercel project, open Settings, then Domains, and add your name. Check that the name is free and that the trademark is clear before you pay. A .ng or .com.ng name comes from a Nigerian registrar.

## Files

- index.html: the whole app
- logo.png: the Bottle Market logo
- favicon.png: browser tab icon, cropped from the logo

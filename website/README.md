# Website

Online at https://selancar.akalstack.com. Plain files, without tracking or anything from another server. What we count is described on the privacy page and done by `counter/`, outside this folder. Open `index.html`, or run `python3 -m http.server -d website 8130`.

- **Host:** Cloudflare, as static files without a Worker script. `wrangler.jsonc` holds the address, `_headers` the headers, and `.assetsignore` what is not served.
- **Deploy,** with [wrangler](https://developers.cloudflare.com/workers/wrangler/) installed and signed in. A push to GitHub does not deploy.

  ```sh
  cd website
  WRANGLER_SEND_METRICS=false wrangler deploy --dry-run   # only checks
  WRANGLER_SEND_METRICS=false wrangler deploy
  ```

- **The words have to be true.** When the app changes, check the list of what does not work yet and every connection on the privacy page, then deploy. The privacy page has to name every connection of the app.
- **Pictures** come from the real app with `scripts/site-pictures.sh`. Take new ones when the interface changes. Nothing in them is drawn; some are cut to a part of the window. The pages in them are made up, in `Tools/demo`.
- **Movement** follows the scrolling and is CSS. Only the sea needs `page.js`, which draws the waves and lets the window float on them. Where a browser cannot do that, with reduced motion and on a small window, everything stands still and is complete. Look at both after a change.
- **Colors** are those of the app. The font is Plus Jakarta Sans under the [SIL Open Font License](fonts/PlusJakartaSans-OFL.txt).
- **The download** is not linked until the owner has published it, see [releasing.md](../docs/releasing.md).

## The download

When the disk image is online, change these places and deploy:

1. In `index.html`, both buttons `Follow it on GitHub` become

   ```html
   <a class="button" href="https://selancar-downloads.akalstack.com/Selancar-0.1.0-arm64.dmg">Download 0.1.0 for Mac</a>
   ```

2. The sentences that say it is not out: below both buttons, under "What does not work yet", and at the top of `privacy.html`.
3. Under "What does not work yet", what is true by then about notifications of websites.

Open the address once before, it has to answer with the file:

```sh
curl -sI https://selancar-downloads.akalstack.com/Selancar-0.1.0-arm64.dmg | head -1
```

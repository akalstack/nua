# Selancar in the terminal

`selancar` takes a page from the web without opening a window: as Markdown, text, HTML, a list of links, a picture or a PDF, or only the values you name. It uses Selancar's own Chromium, so pages that are made by scripts work as well.

## Install it

Settings > General > **Selancar in the Terminal** > **Install**. It puts a link into `~/.local/bin`, which needs no password. If your terminal does not look there, the same place has a line for `.zshrc` to copy. **Remove** takes the link away.

## Use it

```sh
selancar markdown example.com                          # the main text, with tables and links
selancar text example.com -o page.txt                  # into a file
selancar links example.com --json
selancar screenshot example.com --full-page -o page.png
selancar pdf example.com -o page.pdf
selancar html example.com --wait-for "main h1"         # after its scripts ran
```

`selancar --help` lists every option. The text goes to stdout and remarks go to stderr, so it can stand in a pipe.

Markdown and text hold the main text of an article, as AI in Selancar reads it, and a remark says how much was left out. `--whole` gives everything.

## Take only the values you need

```sh
selancar extract example.com --spec '{"title": "h1", "picture": "img@src"}'
selancar extract shop.example --csv --spec '{"rows": ".product", "name": "h3", "price": ".price", "link": "a@href"}'
```

Each name has a CSS selector. `@` takes an attribute instead of the words. With `rows` it is a list, one for each place that fits, and the other selectors are looked for inside of it. In CSV, a value that a spreadsheet would run as a formula is written as text.

In a chat, AI has the same as the tool `take_rows`: the list becomes a table with **Save as CSV**, and AI does not write it out.

## Many pages

```sh
selancar markdown --list addresses.txt -o pages       # one file for each page
selancar text --list addresses.txt > pages.jsonl      # or one JSON object in a line
```

One address in each line, and `-` instead of a file takes them from the program before. Up to four sites are loaded at once, but only one page of a site at a time, with a pause of a second between them (`--pause`), or longer when the site asks for it.

It leaves alone what a site's `robots.txt` asks programs to leave alone, for `Selancar` or for everybody, and says so with 8. `--no-robots` turns that off, for sites where you may. When a site has trouble giving out that file, its pages are left alone too. The command ends with the number of the first page that did not go well.

## Playwright and Puppeteer

```sh
selancar serve                 # prints ws://127.0.0.1:<port>/<secret>
selancar serve --port 9000
```

```js
import { chromium } from 'playwright-core'
const browser = await chromium.connectOverCDP(address)

import puppeteer from 'puppeteer-core'
const browser = await puppeteer.connect({ browserWSEndpoint: address })
```

- **Each connection gets a browser of its own,** unseen and with an empty profile, and both are gone when it ends. Up to six at once. It never touches your Selancar or your profile, and there is no option for that.
- **Whoever has the address controls that browser,** and through it can also read files of your Mac with `file:` addresses, as every program of yours can. It works only on this Mac, only while the command runs, and the secret is new each time. A website cannot connect, also not with the secret: a connection that names a website or another host is refused.
- Chromium itself opens no port. It speaks through a pipe to `selancar serve`, which checks everybody.

Tried on 2026-12-30 with Playwright 1.66.1 and Puppeteer 26.3.0: pages, contexts, clicks, typing, menus, frames, popups, dialogs, downloads, uploads, permissions, location, changed answers, cookies, pictures, PDF, video, HAR and traces work.

**What does not work**
- `chromium.connect`, which needs Playwright's own server, and `launch` with Selancar as `executablePath`. Use `connectOverCDP`.
- An `http://` address instead of `ws://`. The question for `/json/version` is refused like every other one.
- Protected video (Widevine), and what a site refuses to a browser that says it is controlled. The browser calls itself HeadlessChrome and `navigator.webdriver` is true. That stays so.
- Playwright's test runner starts its own browsers. Connect to this one in a fixture.

## How it ends

| Number | Meaning |
| --- | --- |
| 0 | All went well |
| 1 | It failed |
| 2 | A mistake in the command |
| 3 | The page did not load |
| 4 | The site answered with an error, such as 404. What it sent is still written |
| 5 | It took longer than `--timeout` |
| 6 | The site tests whether a person is there |
| 7 | Selancar warns of this site |
| 8 | It was not allowed |
| 130 | Control-C |

## What it does not do

- **It is nobody.** Each time it begins with an empty profile in a temporary folder and deletes it afterwards. The next one also cleans up after one that crashed.
- **Your sign-ins only with your yes.** `--my-profile` asks the Selancar that is open. It shows which program wants this, and you choose. A yes stays until you remove it in the same place in Settings. The program gets what the page shows. It gets no cookies and no passwords, and it cannot click. Allow `node`, `python` or your terminal only if you mean everything that runs in it.
- **No way around a test for people.** It says so and ends with 6.
- **Nothing in your home network,** also not when a site leads there, unless you add `--local`.
- **Only websites.** `file:`, `chrome:` and `selancar:` addresses are refused.
- The sandbox stays on. Google's list of dangerous sites takes minutes to load, so it uses a copy of the one Selancar already has. Without one it cannot warn.

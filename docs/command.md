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

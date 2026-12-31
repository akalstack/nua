/// A page as Markdown or plain text. What is seen, what is hidden and what the main text is, is decided as for `read`.
extension PageScript {
    static let writingTools = #"""
        // MARK: Writing it out

        /// - Returns: The blocks in order. Those with `around` lie outside of the main text, and `tight` ones follow without an
        ///   empty line. A link that only runs a script stays as its words.
        const write = (isMarkdown, isWhole) => {
          remember();
          const blocks = [], main = isWhole ? null : mainOf();
          let words = '', around = '', size = 0, before = '', isTight = false;
          // What stands before the next words of a list.
          let item = null, isInline = 0;
          const isFull = () => size > 400000;
          const isInlineBox = node => inline.has(windowOf(node).getComputedStyle(node).display);
          const flush = () => {
            const text = hide(words.replace(/[ \t\r\n\f]+/g, ' ').replace(/ ?\u0000 ?/g, isMarkdown ? '  \n' : '\n').trim());
            words = '';
            if (text) add(text);
          };
          const add = text => {
            const lead = before + (item ?? '');
            blocks.push({ text: lead + text.split('\n').join('\n' + before + ' '.repeat((item ?? '').length)), around, tight: isTight });
            size += text.length;
            isTight = false; item = null;
          };
          const plain = text => isMarkdown ? text.replace(/([\\`*_\[\]])/g, '\\$1').replace(/<(?=[a-z!/])/gi, '\\<') : text;
          const addressOf = (e, name) => { const url = e[name]; return typeof url === 'string' && /^(https?|mailto|tel):/.test(url) ? hideIn(url).replace(/[()\s]/g, encodeURIComponent).replace(/\(/g, '%28').replace(/\)/g, '%29') : ''; };
          /// The words of an element in one line.
          const lineOf = node => {
            const kept = words;
            words = '';
            isInline++;
            for (const child of (node.shadowRoot || node).childNodes) walk(child);
            isInline--;
            const text = words.replace(/[ \t\r\n\f\u0000]+/g, ' ').trim();
            words = kept;
            return text;
          };
          const mark = (node, sign) => { const text = lineOf(node); if (text) words += isMarkdown ? sign + text + sign : text; };
          const cells = row => [...row.children].filter(c => /^T[DH]$/.test(c.tagName) && isShown(c)).flatMap(c =>
            [lineOf(c).replace(/\|/g, isMarkdown ? '\\|' : '|'), ...Array(Math.min(20, Math.max(1, c.colSpan) - 1)).fill('')]);
          const table = node => {
            const all = [...node.rows].filter(isShown).map(cells).filter(r => r.some(Boolean));
            const width = Math.max(0, ...all.map(r => r.length));
            if (node.caption) { words += lineOf(node.caption); flush(); }
            if (!all.length) return;
            const line = row => '| ' + [...row, ...Array(width - row.length).fill('')].join(' | ') + ' |';
            const text = isMarkdown ? [line(all[0]), '|' + ' --- |'.repeat(width), ...all.slice(1).map(line)].join('\n') : all.map(r => r.join('\t')).join('\n');
            add(hide(text));
          };
          const isData = node => !node.querySelector('table') && node.getAttribute('role') !== 'presentation' && [...node.rows].some(r => r.cells.length > 1);
          const placed = placing(main, kind => { if (!isInline) flush(); around = kind; });
          const walk = node => { if (!isFull()) placed(node, look); };
          const inside = node => {
            for (const child of (node.shadowRoot || node).childNodes) walk(child);
            if (node.tagName === 'SLOT') for (const child of node.assignedNodes?.() || []) walk(child);
          };
          const look = node => {
            if (node.nodeType === 3) { words += plain(node.data); return; }
            if (node.nodeType !== 1 || skipped.has(node.tagName)) return;
            const tag = node.tagName;
            if (tag === 'IFRAME' || tag === 'FRAME') {
              if (!isShown(node) || !hasBox(node)) return;
              let page = null;
              try { page = node.contentDocument; } catch {}
              if (page?.body) { flush(); walk(page.body); flush(); }
              return;
            }
            if (!isHTML(node)) { const title = node.querySelector?.('title'); if (title) words += ` ${plain(title.textContent)} `; return; }
            if (!isShown(node)) return;
            if (tag === 'BR') { words += isInline ? ' ' : '\u0000'; return; }
            if (tag === 'IMG') {
              const url = addressOf(node, 'src'), name = plain(clean(node.alt, 200));
              if (name && hasBox(node)) words += isMarkdown && url ? ` ![${name}](${url}) ` : ` (${name}) `;
              return;
            }
            if (tag === 'A' && node.href) {
              const text = lineOf(node), url = addressOf(node, 'href');
              if (text) words += isMarkdown && url ? `[${text}](${url})` : text;
              if (!isInline && !isInlineBox(node)) flush();
              return;
            }
            // Buttons and fields do nothing in a text. One that unfolds something is the title of it.
            if (isField(node) || node.matches('select, textarea, input')) return;
            if (node.matches('button, [role=button], [role=menuitem], [role=switch]') && !(node.hasAttribute('aria-expanded') && (isInline || !node.closest('li')))) return;
            if (isMarkdown || isInline) {
              if (tag === 'STRONG' || tag === 'B') return mark(node, '**');
              if (tag === 'EM' || tag === 'I') return mark(node, '*');
            }
            if (/^(CODE|KBD|SAMP|TT)$/.test(tag) && !node.querySelector('pre')) {
              const text = (node.innerText || '').replace(/\s+/g, ' ').trim(), sign = text.includes('`') ? '``' : '`';
              if (text) words += isMarkdown ? sign + text + sign : text;
              return;
            }
            if (isInline) return inside(node);
            const level = /^H[1-6]$/.test(tag) ? Number(tag[1]) : 0;
            if (level) { flush(); const text = lineOf(node); if (text) add(hide((isMarkdown ? '#'.repeat(level) + ' ' : '') + text)); return; }
            if (tag === 'PRE') {
              flush();
              const text = hide(node.innerText.replace(/\s+$/, ''));
              const kind = `${node.className} ${node.firstElementChild?.className ?? ''}`.match(/(?:language|lang|highlight-source)-([\w+#-]+)/)?.[1] ?? '';
              const fence = text.includes('```') ? '````' : '```';
              if (text) add(isMarkdown ? `${fence}${kind}\n${text}\n${fence}` : text);
              return;
            }
            if (tag === 'TABLE' && isData(node)) { flush(); return table(node); }
            if (tag === 'HR') { flush(); if (isMarkdown) add('---'); return; }
            if (tag === 'BLOCKQUOTE' && isMarkdown) { flush(); const old = before; before += '> '; inside(node); flush(); before = old; return; }
            if (tag === 'LI') {
              flush();
              const list = node.parentElement, old = before;
              const number = list?.tagName === 'OL' ? `${[...list.children].filter(c => c.tagName === 'LI').indexOf(node) + (list.start || 1)}. ` : isMarkdown ? '- ' : '• ';
              item = number; isTight = !!node.previousElementSibling || !!list?.parentElement?.closest('li');
              inside(node);
              flush();
              if (item !== null) item = null;
              before = old;
              return;
            }
            if (/^[UO]L$/.test(tag) && node.parentElement?.closest('li')) {
              flush();
              const old = before; before += '  ';
              inside(node); flush();
              before = old;
              return;
            }
            const shows = !isInlineBox(node);
            if (shows) flush();
            inside(node);
            if (shows) flush();
          };
          if (document.body) walk(document.body);
          flush();
          return { url: hideIn(location.href), title: hide(document.title), blocks, isCut: isFull() };
        };

        /// What the server and the scripts made of the page, without what was typed or kept in its fields.
        const html = () => {
          const copy = document.documentElement.cloneNode(true);
          for (const field of copy.querySelectorAll('input[type=password], input[type=hidden]')) field.removeAttribute('value');
          return (document.doctype ? '<!doctype html>\n' : '') + hide(copy.outerHTML);
        };

        const links = () => {
          const found = new Map();
          for (const a of document.querySelectorAll('a[href]')) {
            const url = hideIn(a.href);
            if (!/^(https?|mailto|tel):/.test(url) || !isShown(a)) continue;
            const text = nameOf(a);
            if (!found.get(url)) found.set(url, text);
          }
          return [...found].map(([url, text]) => ({ url, text }));
        };

        /// Words or attributes by CSS selectors, see `PullSpec`. Passwords and hidden values are never among them.
        const pull = spec => {
          const value = (root, { selector, attribute }) => {
            const e = selector === '' || selector === '.' ? root : root.querySelector(selector);
            if (!e || e.matches?.('input[type=password], input[type=hidden]')) return '';
            if (!attribute) return hide((e.nodeType === 9 ? e.body?.innerText : e.innerText ?? e.textContent ?? '').replace(/[ \t\u00a0]+/g, ' ').replace(/\s*\n\s*/g, '\n').trim());
            return hideIn(['href', 'src', 'action'].includes(attribute) && typeof e[attribute] === 'string' ? e[attribute] : (e.getAttribute?.(attribute) ?? ''));
          };
          const roots = spec.rows ? [...document.querySelectorAll(spec.rows)].slice(0, 5000) : [document];
          const rows = roots.map(root => spec.columns.map(c => value(root, c)));
          return { url: hideIn(location.href), title: hide(document.title), rows };
        };

        /// Which lists the page has, for an AI that never sees its HTML: how each row is found, how many there are, and what is
        /// in the first one.
        const lists = () => {
          remember();
          const name = e => {
            const classes = [...e.classList].filter(c => /^[a-z][\w-]{1,40}$/i.test(c) && !/\d{3}|active|selected|current|first|last|odd|even/i.test(c)).slice(0, 2);
            return e.localName + classes.map(c => '.' + CSS.escape(c)).join('');
          };
          const short = text => hide((text || '').replace(/\s+/g, ' ').trim()).slice(0, 60);
          const found = new Map();
          for (const parent of [...document.querySelectorAll('ul, ol, dl, table > tbody, div, section, main, article')].slice(0, 6000)) {
            const kinds = new Map();
            for (const child of parent.children) if (!/^(SCRIPT|STYLE|BR|HR|P|H\d)$/.test(child.tagName)) kinds.set(name(child), [...kinds.get(name(child)) || [], child]);
            for (const [kind, all] of kinds) {
              if (all.length < 3 || found.size > 400) continue;
              const own = parent.id && /^[a-z][\w-]*$/i.test(parent.id) ? '#' + parent.id : name(parent);
              const selector = kind.includes('.') ? kind : own + ' > ' + kind;
              if (found.has(selector)) continue;
              const rows = [...document.querySelectorAll(selector)].filter(isShown);
              if (rows.length < 3) continue;
              found.set(selector, { rows, size: Math.min(rows.length, 50) * Math.min(400, (rows[1].textContent || '').trim().length) });
            }
          }
          const inside = row => {
            const said = new Map();
            for (const e of row.querySelectorAll('*')) {
              if (said.size >= 10) break;
              const cell = /^T[DH]$/.test(e.tagName) ? e.localName + ':nth-child(' + (e.cellIndex + 1) + ')' : name(e);
              const holder = e.closest('h1,h2,h3,h4,h5,h6'), way = holder && holder !== e && row.contains(holder) ? holder.localName + ' ' + cell : cell;
              const has = [...e.childNodes].some(n => n.nodeType === 3 && n.data.trim()) || /^T[DH]$/.test(e.tagName);
              if (has && isShown(e) && row.querySelector(way) === e && short(e.innerText)) said.set(way, short(e.innerText));
              if (e.localName === 'a' && e.href && row.querySelector(way) === e) said.set(way + '@href', hideIn(e.href).slice(0, 90));
              if (e.title && row.querySelector(way) === e) said.set(way + '@title', short(e.title));
            }
            return [...said].map(([way, text]) => '  ' + way + ' = ' + text).join('\n');
          };
          return [...found].sort((a, b) => b[1].size - a[1].size).slice(0, 6)
            .map(([selector, { rows }]) => rows.length + ' × ' + selector + '\n' + inside(rows[Math.min(1, rows.length - 1)])).join('\n');
        };

        /// What a person would mean by "this video": the one that plays, or else the largest. For AirPlay, which needs an address.
        const films = root => [...root.querySelectorAll('*')].flatMap(e => /^(VIDEO|AUDIO)$/.test(e.tagName) ? [e] : e.shadowRoot ? films(e.shadowRoot) : e.tagName === 'IFRAME' && e.contentDocument ? films(e.contentDocument) : []);
        const film = pauses => {
          const size = e => { const box = e.getBoundingClientRect(); return box.width * box.height; };
          const rank = e => (e.paused ? 0 : 1e9) + (e.muted ? 0 : 1e8) + size(e);
          const e = films(document).filter(e => e.currentSrc || e.srcObject).sort((a, b) => rank(b) - rank(a))[0];
          if (!e) return { kind: 'none' };
          if (e.mediaKeys || e.disableRemotePlayback) return { kind: 'locked' };
          if (e.srcObject || !/^https?:/.test(e.currentSrc)) return { kind: 'pieces', url: '', time: e.currentTime || 0, isPlaying: !e.paused };
          const now = { kind: 'address', url: e.currentSrc, time: e.currentTime, isPlaying: !e.paused };
          if (pauses) e.pause();
          return now;
        };
        const filmGoesOn = (url, time) => { const e = films(document).find(e => e.currentSrc === url); if (e) e.currentTime = time; };

        /// A bar beside the page is none of the page.
        const hideBars = () => { const style = document.createElement('style'); style.textContent = ':root { scrollbar-width: none !important }'; document.documentElement.append(style); };

        const has = selector => [...document.querySelectorAll(selector)].some(e => isShown(e) && hasBox(e));
        """#
}

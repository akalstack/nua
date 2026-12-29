/// Which part of a page is its main text. What lies around it is marked and never dropped here: the core tells AI what was
/// left out, and the whole page is one call away. In doubt there is no main text, and AI gets everything.
extension PageScript {
    static let mainTools = #"""
        // MARK: The main text

        const listAddress = /(^|[/?&._-])(search|suche|cari|results?|s|q|query|cart|checkout|basket|keranjang)([/?&=._-]|$)/i;
        const buyLabel = /\b(buy|add to (cart|basket|bag)|order now|checkout|pre-?order|subscribe now|in den (warenkorb|einkaufswagen)|kaufen|bestellen|beli|(tambah|masukkan) ke(ranjang)?)\b|購入|购买|カートに入れる|구매/i;
        const isLandmark = (e, tags, roles) => tags.includes(e.tagName) || roles.includes(e.getAttribute('role'));

        /// The element with the main text, or nothing when it is not clear.
        const mainOf = () => {
          const body = document.body;
          if (!body || isInFrame || body.isContentEditable) return null;
          if (listAddress.test(location.pathname) || /[?&](q|query|search|keyword|k|s)=/i.test(location.search)) return null;
          // How many letters each element holds, without those of links and buttons, and in links alone.
          const plain = new Map(), linked = new Map(), seen = new Map();
          const isSeen = e => {
            if (!seen.has(e)) seen.set(e, !skipped.has(e.tagName) && (e === body || isShown(e) && isSeen(e.parentElement || body)));
            return seen.get(e);
          };
          const letters = document.createTreeWalker(body, NodeFilter.SHOW_TEXT);
          let count = 0;
          for (let node = letters.nextNode(); node; node = letters.nextNode()) {
            if (++count > 60000) return null;
            const size = node.data.trim().length, own = node.parentElement;
            if (!size || !own || !isSeen(own)) continue;
            const sums = own.closest('a[href], button, [role=button], select, textarea') ? linked : plain;
            for (let up = own; up; up = up.parentElement) sums.set(up, (sums.get(up) || 0) + size);
          }
          const of = e => plain.get(e) || 0, all = of(body);
          if (all < 1200) return null;

          const mains = [...document.querySelectorAll('main, [role=main]')].filter(e => of(e) > 0);
          let main = mains.length === 1 ? mains[0] : null;
          if (main && of(main) < all * 0.6) return null;
          const root = main || body;
          const articles = [...root.querySelectorAll('article, [role=article], [itemprop=articleBody]')].filter(e => of(e) > 0);
          const article = articles.find(e => of(e) >= of(root) * 0.85 && !e.parentElement.closest('article'));
          if (article) main = article;
          // Many of the same size are a list, and nobody knows which one matters.
          else if (articles.filter(e => !e.parentElement.closest('article')).length > 3) return null;
          if (!main) {
            main = body;
            for (let next = main; next;) {
              next = [...main.children].find(e => of(e) >= all * 0.85);
              if (next) main = next;
            }
          }
          if (main === body || of(main) < 1200) return null;
          // A list of links, a form or an app.
          if ((linked.get(main) || 0) > of(main)) return null;
          const fields = [...main.querySelectorAll('input, textarea, select, [contenteditable]')].filter(e => isField(e) && isShown(e) && roleOf(e) !== 'searchField');
          if (fields.length > 2 || document.querySelector('[role=application], [role=grid], [role=treegrid]')) return null;
          // Prices and terms belong to what can be bought, wherever they stand.
          if ([...document.querySelectorAll('button, [role=button], input[type=submit], a[href]')].some(e => (e.textContent || e.value || '').length < 60 && buyLabel.test(e.textContent || e.value || '') && isShown(e))) return null;
          return main;
        };

        const aDate = /\b\d{1,2}[.\/-]\d{1,2}[.\/-](19|20)?\d\d\b|\b(19|20)\d\d-\d\d-\d\d\b|\p{L}{3,}\.? \d{1,2}(st|nd|rd|th)?,? (19|20)\d\d|\b\d{1,2}\.? \p{L}{3,}\.? (19|20)\d\d/u;
        /// Outside of the main text, and still something AI has to know: the title, when and by whom it was written, warnings,
        /// questions, and what asks to sign in.
        const isKept = e => {
          if (e.tagName === 'H1' || e.tagName === 'TIME') return true;
          const short = e.textContent.length < 240 ? e.textContent.replace(/\s+/g, ' ').trim() : '';
          if (/^H[2-3]$/.test(e.tagName) && short.length > 5 && document.title.includes(short)) return true;
          if (short && aDate.test(short) && !e.closest('footer, [role=contentinfo], nav, [role=navigation], aside, [role=complementary]')) return true;
          if (e.matches('dialog, [role=dialog], [role=alertdialog], [role=alert], [role=status], [aria-modal=true]')) return true;
          const names = `${e.id} ${typeof e.className === 'string' ? e.className : ''}`;
          if (/cookie|consent|gdpr|paywall|warning|(^|[\s_-])(alert|notice|error)s?($|[\s_-])/i.test(names) && !isLandmark(e, ['NAV'], ['navigation'])) return true;
          if (e.matches('form') && e.querySelector('input[type=password], input[type=email], [autocomplete~=username]')) return true;
          // What lies over the page, unless it is its menu.
          return ['fixed', 'sticky'].includes(windowOf(e).getComputedStyle(e).position) &&
            !isLandmark(e, ['HEADER', 'NAV', 'ASIDE'], ['banner', 'navigation', 'complementary']) && !e.querySelector('nav, [role=navigation], [role=search]') &&
            !!e.querySelector('button, [role=button]') && textOf(e).length > 40;
        };

        /// Says where the main text begins and ends while a page is walked through.
        /// - `say`: Gets the kind of what lies around, or nothing when the main text comes again.
        const placing = (main, say) => {
          const above = new Set();
          for (let up = main; up; up = up.parentElement || up.getRootNode().host) above.add(up);
          // 'above' holds the main text and what lies around it.
          let place = main ? 'above' : 'main';
          return (node, look) => {
            if (!main || place === 'main' || node.nodeType !== 1 || skipped.has(node.tagName)) return look(node);
            const before = place, isAround = place.startsWith('around');
            place = node === main ? 'main' : above.has(node) ? 'above' : isShown(node) && isKept(node) ? 'main' : isAround ? place : 'around ' + kindAround(node);
            const isNew = isAround !== place.startsWith('around');
            if (isNew) say(isAround ? '' : place.slice(7));
            look(node);
            place = before;
            if (isNew) say(isAround ? before.slice(7) : '');
          };
        };

        const kindAround = e =>
          isLandmark(e, ['NAV'], ['navigation']) ? 'menu' : isLandmark(e, ['HEADER'], ['banner']) ? 'header'
            : isLandmark(e, ['FOOTER'], ['contentinfo']) ? 'footer' : isLandmark(e, ['ASIDE'], ['complementary']) ? 'side' : 'other';
        """#
}

// Every page of the old address leads to the same page of the new one. The name of the parts for cards is an address here
// that AI programs know (docs/a2ui.md), and the new website has the same file at the same place.
export default {
  fetch(request) {
    const { pathname, search } = new URL(request.url)
    // For good, but asked again after an hour, so that it can still be taken back.
    return new Response(null, {
      status: 301,
      headers: {
        Location: 'https://nua.akalstack.com' + pathname + search,
        'Cache-Control': 'public, max-age=3600',
        'Referrer-Policy': 'no-referrer',
      },
    })
  },
}

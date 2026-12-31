// Stands in front of the disk image and the update list, and nothing else. It counts that one was asked for: what kind,
// which version, and when. Never who. See docs/releasing.md, "How many people use it".
//
// The file always comes first. Whatever goes wrong with counting, the answer of the server is passed on as it is.

export default {
  async fetch(request, env, context) {
    // When this throws after all, Cloudflare asks the server as if nothing stood here.
    context.passThroughOnException()
    const response = await fetch(request)
    try {
      const what = counted(request, response.status)
      // Returns at once. Cloudflare writes it after the answer is on its way.
      if (what) env.COUNTS.writeDataPoint(what)
    } catch {}
    return response
  },
}

const VERSION = /^\d{1,4}(?:\.\d{1,4}){1,3}(?:-(?:alpha|beta|rc)(?:\.\d{1,3})?)?$/

/** What is written down for a request, or null. These two words are all of it. Cloudflare adds the time. */
export function counted(request, status) {
  const url = new URL(request.url)
  // Our own checks after a release add "?check".
  if (request.method !== 'GET' || url.searchParams.has('check')) return null
  const [, app] = /^(?:Nua|Selancar)\/(\S+) Sparkle\//.exec(request.headers.get('User-Agent') ?? '') ?? []
  const entry = (kind, version) => ({ indexes: [kind], blobs: [kind, VERSION.test(version ?? '') ? version : 'unknown'] })

  if (url.pathname === '/appcast.xml') {
    // 304: it has the newest list already, and asked all the same. A browser or a robot is no update check.
    return app && (status === 200 || status === 304) ? entry('check', app) : null
  }
  const [, version] = /^\/(?:Nua|Selancar)-(.+)-(?:arm64|x64)\.dmg$/.exec(url.pathname) ?? []
  if (!version || !VERSION.test(version) || !isBeginning(request, status)) return null
  // The app itself loads it for people who have an older version.
  return entry(app ? 'update' : 'download', version)
}

/** One download can be many requests: a program that loads several pieces at once, or one that goes on after a break. */
function isBeginning(request, status) {
  if (status === 200) return true
  return status === 206 && /^bytes=0-(?:\d{4,})?$/.test(request.headers.get('Range')?.trim() ?? '')
}

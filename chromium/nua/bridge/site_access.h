// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_SITE_ACCESS_H_
#define NUA_BRIDGE_SITE_ACCESS_H_

#include "nua/public/nua_bridge.h"

namespace content {
class BrowserContext;
class WebContents;
}  // namespace content

namespace extensions {
class Extension;
}

namespace nua {

// What an extension may do on the site in view. Reading and "only when clicked" are Chromium's own. "Off" is ours:
// Chromium can keep an extension away from hosts, as companies do, and there a click changes nothing.
class SiteAccess {
 public:
  struct Now {
    NuaSiteAccess access = NUA_SITE_NONE;
    bool can_change = false;
  };
  // `contents` can be null.
  static Now Of(const extensions::Extension& extension, content::WebContents* contents);
  static void Set(const extensions::Extension& extension, content::WebContents* contents, NuaSiteAccess access);
  // Chromium forgets the sites that are off when an extension is loaded again.
  static void Loaded(content::BrowserContext* context, const extensions::Extension& extension);
};

}  // namespace nua

#endif  // NUA_BRIDGE_SITE_ACCESS_H_

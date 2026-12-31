// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_DRIVERS_H_
#define NUA_BRIDGE_DRIVERS_H_

#include <string>

#include "base/functional/callback_forward.h"
#include "base/functional/callback_helpers.h"
#include "nua/public/nua_bridge.h"

namespace content {
class WebContents;
}

namespace nua {

// Extensions that control a page through Chromium's debugger. Chromium has checked that the extension may read this
// address in this profile. Here is what Nua adds: only pages in a tab, where a line says so, one driver for each,
// none where AI works, and none after Stop until the person allows it again.
class Drivers {
 public:
  // For nua::Hooks. `contents` can be null.
  static bool May(content::WebContents* contents, const std::string& extension, const std::string& name);
  // `stop` ends the connection. The result is run when it has ended, however that came.
  static base::ScopedClosureRunner Began(content::WebContents* contents,
                                         const std::string& extension,
                                         const std::string& name,
                                         base::OnceClosure stop);

  static bool IsDriven(NuaPageID page);
  // The person ends it. The extension may connect to no page of the profile until it is allowed again.
  static void Stop(NuaPageID page, const char* extension);
  static void Allow(NuaPageID page, const char* extension);
  // The page is gone, or goes on in another place.
  static void Forget(NuaPageID page);
};

}  // namespace nua

#endif  // NUA_BRIDGE_DRIVERS_H_

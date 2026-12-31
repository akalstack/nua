// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_PASSKEYS_H_
#define NUA_BRIDGE_PASSKEYS_H_

#include <string>

#include "device/fido/public/fido_constants.h"
#include "nua/public/nua_bridge.h"

class Profile;

namespace content {
class RenderFrameHost;
}

namespace url {
class Origin;
}

namespace nua {

// The passkeys that Chromium keeps in the Keychain of this Mac, each profile its own. Chromium makes them and signs.
class Passkeys {
 public:
  // For nua::Hooks. Chromium has decided already that `caller` may ask for `rp_id`. Without this it would also say yes
  // to a page that AI works in, to an extension that names a site, and to a private window that wants a new one.
  static bool MayUse(content::RenderFrameHost* frame,
                     const url::Origin& caller,
                     const std::string& rp_id,
                     device::FidoRequestType type);

  static void List(Profile* profile, NuaTextDone done, void* context);
  static void Rename(Profile* profile,
                     const std::string& id,
                     const std::string& name,
                     NuaTextDone done,
                     void* context);
  static void Delete(Profile* profile, const std::string& id, NuaTextDone done, void* context);
  // Also those that no list shows, because the site did not want them to be found without a name.
  static void DeleteAll(Profile* profile, NuaTextDone done, void* context);
};

}  // namespace nua

#endif  // NUA_BRIDGE_PASSKEYS_H_

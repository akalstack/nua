// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_CAST_H_
#define SELANCAR_BRIDGE_CAST_H_

#include <memory>

#include "selancar/public/selancar_bridge.h"

class Profile;

namespace content {
class WebContents;
}

namespace media_router {
class StartPresentationContext;
}

namespace selancar {

// Google Cast. Devices are looked for from the moment the list opens until it is closed and nothing is cast. Private windows
// have none of it, see MediaRouterEnabled.
class Cast {
 public:
  // The list, for this tab. Again while it is open: nothing.
  static void Open(content::WebContents* contents);
  // For selancar::Hooks. The button of a site.
  static void FromPage(content::WebContents* contents,
                       std::unique_ptr<media_router::StartPresentationContext> context);
  static void Stop(Profile* profile, const char* route);
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_CAST_H_

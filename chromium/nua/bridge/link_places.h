// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_LINK_PLACES_H_
#define NUA_BRIDGE_LINK_PLACES_H_

#include <string>

class GURL;
class Profile;

namespace content {
class RenderFrameHost;
}

namespace nua {

// Sites that open links which are no web pages, such as a webmail for "mailto:". The interface asks the person and keeps the
// answer. Chromium only follows it.

// The hook for a site that offers itself. True when Chromium has nothing more to do, which is always.
bool OffersLinks(content::RenderFrameHost* frame, const std::string& scheme, const GURL& url);

// See link_places_set in nua_bridge.h.
void SetLinkPlaces(Profile* profile, const std::string& json);

}  // namespace nua

#endif  // NUA_BRIDGE_LINK_PLACES_H_

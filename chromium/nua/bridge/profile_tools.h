// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_PROFILE_TOOLS_H_
#define NUA_BRIDGE_PROFILE_TOOLS_H_

#include "nua/public/nua_bridge.h"

class Profile;

namespace nua {

// Turns off what sends something to Google and has no place in the interface. Safe Browsing and certificates stay.
void KeepToItself(Profile* profile);

void Choose(Profile* profile, NuaChoice choice, int value);

// See energy_saver_set and cookies_allow_sites in nua_bridge.h.
void SetEnergySaver(NuaEnergySaver level);
void AllowOtherSites(Profile* profile, const char* sites);

}  // namespace nua

#endif  // NUA_BRIDGE_PROFILE_TOOLS_H_

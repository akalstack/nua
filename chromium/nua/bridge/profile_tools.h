// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_PROFILE_TOOLS_H_
#define SELANCAR_BRIDGE_PROFILE_TOOLS_H_

#include "selancar/public/selancar_bridge.h"

class Profile;

namespace selancar {

// Turns off what sends something to Google and has no place in the interface. Safe Browsing and certificates stay.
void KeepToItself(Profile* profile);

void Choose(Profile* profile, SelancarChoice choice, int value);

// See energy_saver_set and cookies_allow_sites in selancar_bridge.h.
void SetEnergySaver(SelancarEnergySaver level);
void AllowOtherSites(Profile* profile, const char* sites);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_PROFILE_TOOLS_H_

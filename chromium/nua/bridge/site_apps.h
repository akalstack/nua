// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_SITE_APPS_H_
#define NUA_BRIDGE_SITE_APPS_H_

#include "nua/public/nua_bridge.h"

class Profile;

namespace content {
class WebContents;
}

namespace nua {

// Sites as apps, in Chromium's own way: a small app in the person's Applications folder with a window and a Dock icon of its
// own, that uses the sign-ins of the profile it was made in. See the functions with these names in the bridge.
void InstallApp(content::WebContents* contents, NuaTextDone done, void* context);
void ListApps(Profile* profile, NuaTextDone done, void* context);
void OpenApp(Profile* profile, const char* app);
void RemoveApp(Profile* profile, const char* app, NuaTextDone done, void* context);

}  // namespace nua

#endif  // NUA_BRIDGE_SITE_APPS_H_

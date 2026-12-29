// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_SITE_APPS_H_
#define SELANCAR_BRIDGE_SITE_APPS_H_

#include "selancar/public/selancar_bridge.h"

class Profile;

namespace content {
class WebContents;
}

namespace selancar {

// Sites as apps, in Chromium's own way: a small app in the person's Applications folder with a window and a Dock icon of its
// own, that uses the sign-ins of the profile it was made in. See the functions with these names in the bridge.
void InstallApp(content::WebContents* contents, SelancarTextDone done, void* context);
void ListApps(Profile* profile, SelancarTextDone done, void* context);
void OpenApp(Profile* profile, const char* app);
void RemoveApp(Profile* profile, const char* app, SelancarTextDone done, void* context);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_SITE_APPS_H_

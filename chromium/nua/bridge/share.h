// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_SHARE_H_
#define NUA_BRIDGE_SHARE_H_

#include <memory>
#include <string>

#include "nua/public/nua_bridge.h"

class DesktopMediaPicker;
class MediaStreamUI;

namespace content {
struct DesktopMediaID;
class WebContents;
}

namespace nua {

// A site wants to see a tab, a window or a screen. Chromium finds and draws the windows and screens, and the interface
// asks the person. Nothing is ever chosen here.
std::unique_ptr<DesktopMediaPicker> CreateSharePicker();
// Instead of Chromium's bars and small windows while something is shared.
std::unique_ptr<MediaStreamUI> CreateShareMark(content::WebContents* contents, const content::DesktopMediaID& shared);

// See the functions with these names in the bridge.
void ListForShare(uint64_t question, NuaShareKind kind);
void AnswerShare(uint64_t question, const char* source, bool with_sound);
void StopShare(uint64_t share);

}  // namespace nua

#endif  // NUA_BRIDGE_SHARE_H_

// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_WHOLE_PICTURE_H_
#define NUA_BRIDGE_WHOLE_PICTURE_H_

#include "nua/public/nua_bridge.h"

namespace content {
class WebContents;
}

namespace nua {

// The page from its top to its end, also what is not in view, as a PNG in base64. At most 16,000 pixels high.
void TakeWholePicture(content::WebContents* contents, NuaTextDone done, void* context);

// The page as it would be printed, as a PDF in base64.
void MakePDF(content::WebContents* contents, NuaTextDone done, void* context);

}  // namespace nua

#endif  // NUA_BRIDGE_WHOLE_PICTURE_H_

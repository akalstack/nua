// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_PAGE_MENU_H_
#define SELANCAR_BRIDGE_PAGE_MENU_H_

#include "selancar/public/selancar_bridge.h"

class GURL;

namespace content {
struct ContextMenuParams;
class RenderFrameHost;
}  // namespace content

namespace ui {
class SimpleMenuModel;
}

namespace selancar {

// Hides what only works with a Google account or in Chrome's own window, and lets the interface add its items.
void MenuOpens(content::RenderFrameHost* frame,
               const content::ContextMenuParams& params,
               ui::SimpleMenuModel* model,
               void* menu);

// The picture the last menu of this page was opened on, as large as it is.
void TakeMenuPicture(content::RenderFrameHost* frame, const GURL& address, SelancarImageDone done, void* context);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_PAGE_MENU_H_

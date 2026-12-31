// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_PERMISSION_HOOK_H_
#define NUA_PERMISSION_HOOK_H_

#include <memory>

#include "components/permissions/permission_prompt.h"

// Apart from hooks.h, because it needs Chromium's own types.
namespace nua {

// Returns null for Chromium's own prompt, whose bubbles need Chromium's own address bar.
inline std::unique_ptr<permissions::PermissionPrompt> (*create_permission_prompt)(
    content::WebContents* contents,
    permissions::PermissionPrompt::Delegate* delegate) = nullptr;

}  // namespace nua

#endif  // NUA_PERMISSION_HOOK_H_

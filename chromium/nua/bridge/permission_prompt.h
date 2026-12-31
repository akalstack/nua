// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_PERMISSION_PROMPT_H_
#define NUA_BRIDGE_PERMISSION_PROMPT_H_

#include <memory>

#include "components/permissions/permission_prompt.h"

namespace nua {

// For nua::Hooks. A question of a site, such as for the camera, that the interface shows. Null for
// contents that are not one of our tabs.
std::unique_ptr<permissions::PermissionPrompt> CreatePermissionPrompt(
    content::WebContents* contents,
    permissions::PermissionPrompt::Delegate* delegate);

}  // namespace nua

#endif  // NUA_BRIDGE_PERMISSION_PROMPT_H_

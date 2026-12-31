// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "nua/hooks.h"

namespace nua {

Hooks& GetHooks() {
  // Constant data, so it is ready before any other code runs.
  static constinit Hooks hooks;
  return hooks;
}

}  // namespace nua

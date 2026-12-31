// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_IMAGE_H_
#define NUA_BRIDGE_IMAGE_H_

#include "nua/public/nua_bridge.h"
#include "third_party/skia/include/core/SkBitmap.h"

namespace nua {

// Owns pixels in the format of NuaImage while a callback reads them.
class SharedImage {
 public:
  explicit SharedImage(const SkBitmap& bitmap);
  ~SharedImage();

  // Null when there is nothing to show.
  const NuaImage* get() const { return image_.pixels ? &image_ : nullptr; }

 private:
  SkBitmap bitmap_;
  NuaImage image_{};
};

}  // namespace nua

#endif  // NUA_BRIDGE_IMAGE_H_

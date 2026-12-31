// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_FLOATING_H_
#define SELANCAR_BRIDGE_FLOATING_H_

#include <memory>

#include "content/public/browser/overlay_window.h"
#include "selancar/public/selancar_bridge.h"

namespace content {
class VideoPictureInPictureWindowController;
}

namespace selancar::floating {

// Stands in for Chromium's window of a floating video. The interface gets a view with the video in it, drawn by the
// graphics process as everywhere else, and makes its own window around it. Null for a page the interface does not know.
std::unique_ptr<content::VideoOverlayWindow> Create(content::VideoPictureInPictureWindowController* controller);

void Do(SelancarPageID page, SelancarFloatingAction action);
void Moves(SelancarPageID page, bool moves);

// The graphics process goes away. Views that somebody still holds show nothing from here on.
void Stop();

}  // namespace selancar::floating

#endif  // SELANCAR_BRIDGE_FLOATING_H_

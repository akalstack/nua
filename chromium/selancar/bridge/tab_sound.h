// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_TAB_SOUND_H_
#define SELANCAR_BRIDGE_TAB_SOUND_H_

#include <memory>
#include <vector>

#include "base/memory/scoped_refptr.h"
#include "base/memory/weak_ptr.h"
#include "media/base/audio_capturer_source.h"
#include "selancar/public/selancar_bridge.h"

namespace content {
class WebContents;
}

namespace selancar {

// What one page plays, for its captions. Chromium's audio service gives a copy of it, as for casting a tab. So macOS needs
// not to be asked for the sound of the whole Mac, and nothing of other pages or apps is in it.
class TabSound : public media::AudioCapturerSource::CaptureCallback {
 public:
  TabSound(SelancarPageID id, content::WebContents* contents);
  ~TabSound() override;

 private:
  // media::AudioCapturerSource::CaptureCallback, on a thread of its own:
  void Capture(const media::AudioBus* bus,
               base::TimeTicks time,
               const media::AudioGlitchInfo& glitches,
               double volume) override;
  // And on the main one:
  void OnCaptureError(media::AudioCapturerSource::ErrorCode code, const std::string& message) override;
  void OnCaptureMuted(bool is_muted) override {}

  void Send(std::vector<float> samples);

  const SelancarPageID id_;
  scoped_refptr<base::SequencedTaskRunner> main_;
  scoped_refptr<media::AudioCapturerSource> source_;
  // Only on the thread of the sound.
  std::vector<float> waiting_;
  // Made on the main thread, because Capture runs elsewhere.
  base::WeakPtr<TabSound> weak_;
  base::WeakPtrFactory<TabSound> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_TAB_SOUND_H_

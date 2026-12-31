// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/tab_sound.h"

#include <utility>

#include "base/containers/extend.h"
#include "base/functional/bind.h"
#include "base/memory/raw_ptr.h"
#include "base/task/sequenced_task_runner.h"
#include "base/unguessable_token.h"
#include "content/public/browser/audio_service.h"
#include "content/public/browser/web_contents.h"
#include "media/audio/audio_input_device.h"
#include "media/audio/audio_input_ipc.h"
#include "media/base/audio_bus.h"
#include "media/base/audio_parameters.h"
#include "media/mojo/common/input_error_code_converter.h"
#include "media/mojo/mojom/audio_data_pipe.mojom.h"
#include "media/mojo/mojom/audio_input_stream.mojom.h"
#include "media/mojo/mojom/audio_stream_factory.mojom.h"
#include "mojo/public/cpp/bindings/receiver.h"
#include "mojo/public/cpp/bindings/remote.h"
#include "mojo/public/cpp/bindings/self_owned_receiver.h"
#include "selancar/bridge/engine.h"
#include "services/audio/public/mojom/audio_service.mojom.h"

namespace selancar {

namespace {

// What speech recognition takes.
constexpr int kRate = 16000;
constexpr size_t kAtOnce = kRate / 10;

// The audio service ends a stream nobody watches.
class Watcher : public media::mojom::AudioInputStreamObserver {
  void DidStartRecording() override {}
};

// Asks for the copy of the sound of one page.
class LoopbackIPC : public media::AudioInputIPC, public media::mojom::AudioInputStreamClient {
 public:
  explicit LoopbackIPC(const base::UnguessableToken& group) : group_(group) {}

  // media::AudioInputIPC:
  void CreateStream(media::AudioInputIPCDelegate* delegate,
                    const media::AudioParameters& params,
                    bool automatic_gain_control,
                    uint32_t total_segments) override {
    delegate_ = delegate;
    content::GetAudioService().BindStreamFactory(factory_.BindNewPipeAndPassReceiver());
    mojo::PendingRemote<media::mojom::AudioInputStreamObserver> observer;
    mojo::MakeSelfOwnedReceiver(std::make_unique<Watcher>(), observer.InitWithNewPipeAndPassReceiver());
    auto client = client_.BindNewPipeAndPassRemote();
    // The receiver is ours.
    client_.set_disconnect_handler(base::BindOnce(&LoopbackIPC::OnError, base::Unretained(this),
                                                  media::mojom::InputStreamErrorCode::kUnknown));
    factory_->CreateLoopbackStream(stream_.BindNewPipeAndPassReceiver(), std::move(client), std::move(observer),
                                   params, total_segments, group_,
                                   base::BindOnce(&LoopbackIPC::Created, weak_factory_.GetWeakPtr()));
  }
  void RecordStream() override { stream_->Record(); }
  void SetVolume(double volume) override { stream_->SetVolume(volume); }
  void SetOutputDeviceForAec(const std::string&) override {}
  void CloseStream() override {
    delegate_ = nullptr;
    weak_factory_.InvalidateWeakPtrs();
    client_.reset();
    stream_.reset();
    factory_.reset();
  }

 private:
  // media::mojom::AudioInputStreamClient:
  void OnError(media::mojom::InputStreamErrorCode code) override {
    if (delegate_) {
      delegate_->OnError(media::ConvertToCaptureCallbackCode(code));
    }
  }
  void OnMutedStateChanged(bool is_muted) override {}

  void Created(media::mojom::ReadWriteAudioDataPipePtr pipe) {
    if (!delegate_) {
      return;
    }
    if (!pipe) {
      return OnError(media::mojom::InputStreamErrorCode::kUnknown);
    }
    delegate_->OnStreamCreated(std::move(pipe->shared_memory), pipe->socket.TakePlatformFile(), false);
  }

  const base::UnguessableToken group_;
  raw_ptr<media::AudioInputIPCDelegate> delegate_ = nullptr;
  mojo::Remote<media::mojom::AudioStreamFactory> factory_;
  mojo::Remote<media::mojom::AudioInputStream> stream_;
  mojo::Receiver<media::mojom::AudioInputStreamClient> client_{this};
  base::WeakPtrFactory<LoopbackIPC> weak_factory_{this};
};

}  // namespace

TabSound::TabSound(SelancarPageID id, content::WebContents* contents)
    : id_(id), main_(base::SequencedTaskRunner::GetCurrentDefault()) {
  weak_ = weak_factory_.GetWeakPtr();
  source_ = base::MakeRefCounted<media::AudioInputDevice>(
      std::make_unique<LoopbackIPC>(contents->GetAudioGroupId()), media::AudioInputDevice::Purpose::kLoopback,
      media::AudioInputDevice::DeadStreamDetection::kDisabled);
  source_->Initialize(media::AudioParameters(media::AudioParameters::AUDIO_PCM_LOW_LATENCY,
                                             media::ChannelLayoutConfig::Mono(), kRate, kRate / 100),
                      this);
  source_->Start();
}

TabSound::~TabSound() {
  // Nothing comes after this.
  source_->Stop();
}

void TabSound::Capture(const media::AudioBus* bus,
                       base::TimeTicks,
                       const media::AudioGlitchInfo&,
                       double) {
  base::Extend(waiting_, bus->channel(0));
  if (waiting_.size() < kAtOnce) {
    return;
  }
  main_->PostTask(FROM_HERE, base::BindOnce(&TabSound::Send, weak_, std::exchange(waiting_, {})));
}

void TabSound::OnCaptureError(media::AudioCapturerSource::ErrorCode, const std::string&) {
  const SelancarClient& client = Engine::Get().client();
  client.page_sound(client.context, id_, nullptr, 0, 0);
}

void TabSound::Send(std::vector<float> samples) {
  const SelancarClient& client = Engine::Get().client();
  client.page_sound(client.context, id_, samples.data(), samples.size(), kRate);
}

}  // namespace selancar

#include "agent_voice_plugin.h"

#include <windows.h>
#include <mmsystem.h>
#include <shellapi.h>

#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <deque>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace agent_voice {

namespace {

constexpr char kMethodChannelName[] = "com.hoangquoc.hub/agent_voice";
constexpr char kEventChannelName[] = "com.hoangquoc.hub/agent_voice_events";
constexpr UINT kVoiceEventMessage = WM_APP + 107;
constexpr wchar_t kMsgWindowClassName[] = L"AgentCommandVoiceDispatchWindow";

constexpr DWORD kSampleRate = 16000;
constexpr WORD kChannels = 1;
constexpr WORD kBitsPerSample = 16;
constexpr size_t kBufferDurationMs = 80;
constexpr size_t kBufferBytes =
    (kSampleRate * kChannels * (kBitsPerSample / 8) * kBufferDurationMs) / 1000;
constexpr size_t kNumBuffers = 4;
constexpr size_t kMaxDurationMs = 56000;
constexpr size_t kMaxPcmBytes =
    (kSampleRate * kChannels * (kBitsPerSample / 8) * kMaxDurationMs) / 1000;

std::vector<uint8_t> BuildWavPayload(const std::vector<uint8_t>& pcm_bytes) {
  const uint32_t data_size = static_cast<uint32_t>(pcm_bytes.size());
  const uint32_t riff_size = 36u + data_size;
  const uint32_t byte_rate = kSampleRate * kChannels * (kBitsPerSample / 8);
  const uint16_t block_align =
      static_cast<uint16_t>(kChannels * (kBitsPerSample / 8));

  std::vector<uint8_t> wav;
  wav.resize(44 + pcm_bytes.size());

  auto write_u32 = [&wav](size_t offset, uint32_t v) {
    wav[offset + 0] = static_cast<uint8_t>(v & 0xFF);
    wav[offset + 1] = static_cast<uint8_t>((v >> 8) & 0xFF);
    wav[offset + 2] = static_cast<uint8_t>((v >> 16) & 0xFF);
    wav[offset + 3] = static_cast<uint8_t>((v >> 24) & 0xFF);
  };
  auto write_u16 = [&wav](size_t offset, uint16_t v) {
    wav[offset + 0] = static_cast<uint8_t>(v & 0xFF);
    wav[offset + 1] = static_cast<uint8_t>((v >> 8) & 0xFF);
  };

  std::memcpy(wav.data() + 0, "RIFF", 4);
  write_u32(4, riff_size);
  std::memcpy(wav.data() + 8, "WAVE", 4);
  std::memcpy(wav.data() + 12, "fmt ", 4);
  write_u32(16, 16u);
  write_u16(20, 1u);  // PCM
  write_u16(22, kChannels);
  write_u32(24, kSampleRate);
  write_u32(28, byte_rate);
  write_u16(32, block_align);
  write_u16(34, kBitsPerSample);
  std::memcpy(wav.data() + 36, "data", 4);
  write_u32(40, data_size);
  if (!pcm_bytes.empty()) {
    std::memcpy(wav.data() + 44, pcm_bytes.data(), pcm_bytes.size());
  }
  return wav;
}

bool IsWindowsMicPrivacyDenied() {
  static const wchar_t* kPaths[] = {
      L"Software\\Microsoft\\Windows\\CurrentVersion\\CapabilityAccessManager\\ConsentStore\\microphone",
      L"Software\\Microsoft\\Windows\\CurrentVersion\\CapabilityAccessManager\\ConsentStore\\microphone\\NonPackaged",
  };
  for (const wchar_t* subkey : kPaths) {
    HKEY hkey = nullptr;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, subkey, 0, KEY_READ, &hkey) ==
        ERROR_SUCCESS) {
      wchar_t buf[64] = {0};
      DWORD size = sizeof(buf);
      DWORD type = 0;
      LONG rc = RegQueryValueExW(hkey, L"Value", nullptr, &type,
                                 reinterpret_cast<LPBYTE>(buf), &size);
      RegCloseKey(hkey);
      if (rc == ERROR_SUCCESS && type == REG_SZ) {
        if (_wcsicmp(buf, L"Deny") == 0) {
          return true;
        }
      }
    }
  }
  return false;
}

double ComputeNormalizedRms(const uint8_t* data, size_t byte_len) {
  const size_t sample_count = byte_len / 2;
  if (sample_count == 0) return 0.0;
  double sum_sq = 0.0;
  const int16_t* samples = reinterpret_cast<const int16_t*>(data);
  for (size_t i = 0; i < sample_count; ++i) {
    const double s = static_cast<double>(samples[i]) / 32768.0;
    sum_sq += s * s;
  }
  return std::sqrt(sum_sq / static_cast<double>(sample_count));
}

class AgentVoicePluginImpl {
 public:
  explicit AgentVoicePluginImpl(flutter::FlutterEngine* engine) {
    CreateMessageWindow();

    auto* messenger = engine->messenger();
    method_channel_ =
        std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
            messenger, kMethodChannelName,
            &flutter::StandardMethodCodec::GetInstance());

    method_channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                   result) { HandleMethodCall(call, std::move(result)); });

    event_channel_ =
        std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
            messenger, kEventChannelName,
            &flutter::StandardMethodCodec::GetInstance());

    auto handler =
        std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
            [this](const flutter::EncodableValue* /*arguments*/,
                   std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                       events) {
              std::lock_guard<std::mutex> lock(sink_mutex_);
              event_sink_ = std::move(events);
              return nullptr;
            },
            [this](const flutter::EncodableValue* /*arguments*/) {
              std::lock_guard<std::mutex> lock(sink_mutex_);
              event_sink_.reset();
              return nullptr;
            });

    event_channel_->SetStreamHandler(std::move(handler));
  }

  ~AgentVoicePluginImpl() {
    StopCaptureSync(true);
    if (msg_hwnd_ != nullptr) {
      DestroyWindow(msg_hwnd_);
      msg_hwnd_ = nullptr;
    }
  }

 private:
  static LRESULT CALLBACK MsgWndProc(HWND hwnd, UINT msg, WPARAM wp,
                                     LPARAM lp) {
    if (msg == WM_NCCREATE) {
      auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
      SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                        reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
      return TRUE;
    }
    auto* self = reinterpret_cast<AgentVoicePluginImpl*>(
        GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (self != nullptr && msg == kVoiceEventMessage) {
      self->DrainQueuedEventsOnUiThread();
      return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
  }

  void CreateMessageWindow() {
    WNDCLASSW wc = {};
    wc.lpfnWndProc = &AgentVoicePluginImpl::MsgWndProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = kMsgWindowClassName;
    RegisterClassW(&wc);

    msg_hwnd_ = CreateWindowExW(0, kMsgWindowClassName, L"", 0, 0, 0, 0, 0,
                                HWND_MESSAGE, nullptr, wc.hInstance, this);
  }

  void EnqueueEvent(flutter::EncodableMap event_map) {
    {
      std::lock_guard<std::mutex> lock(queue_mutex_);
      pending_events_.emplace_back(std::move(event_map));
    }
    if (msg_hwnd_ != nullptr) {
      PostMessageW(msg_hwnd_, kVoiceEventMessage, 0, 0);
    }
  }

  void DrainQueuedEventsOnUiThread() {
    std::deque<flutter::EncodableValue> batch;
    {
      std::lock_guard<std::mutex> lock(queue_mutex_);
      batch.swap(pending_events_);
    }
    std::lock_guard<std::mutex> lock(sink_mutex_);
    if (!event_sink_) return;
    for (const auto& ev : batch) {
      event_sink_->Success(ev);
    }
  }

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    const std::string& method = call.method_name();
    if (method == "startListening") {
      std::string locale = "vi-VN";
      if (const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments())) {
        auto it = args->find(flutter::EncodableValue("locale"));
        if (it != args->end()) {
          if (const auto* s = std::get_if<std::string>(&it->second)) {
            if (!s->empty()) locale = *s;
          }
        }
      }
      StartCapture(locale, std::move(result));
      return;
    }

    if (method == "stopListening") {
      RequestStop(false);
      flutter::EncodableMap resp;
      resp[flutter::EncodableValue("ok")] = flutter::EncodableValue(true);
      result->Success(flutter::EncodableValue(resp));
      return;
    }

    if (method == "cancelListening") {
      RequestStop(true);
      flutter::EncodableMap resp;
      resp[flutter::EncodableValue("ok")] = flutter::EncodableValue(true);
      result->Success(flutter::EncodableValue(resp));
      return;
    }

    if (method == "openSettings") {
      ShellExecuteW(nullptr, L"open", L"ms-settings:privacy-microphone",
                    nullptr, nullptr, SW_SHOWNORMAL);
      flutter::EncodableMap resp;
      resp[flutter::EncodableValue("ok")] = flutter::EncodableValue(true);
      result->Success(flutter::EncodableValue(resp));
      return;
    }

    result->NotImplemented();
  }

  void RequestStop(bool cancel) {
    if (cancel) {
      cancel_requested_.store(true);
    }
    stop_requested_.store(true);
    if (stop_event_ != nullptr) {
      SetEvent(stop_event_);
    }
  }

  void StopCaptureSync(bool cancel) {
    RequestStop(cancel);
    if (capture_thread_.joinable()) {
      capture_thread_.join();
    }
    if (stop_event_ != nullptr) {
      CloseHandle(stop_event_);
      stop_event_ = nullptr;
    }
  }

  void StartCapture(
      const std::string& locale,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    StopCaptureSync(true);

    if (IsWindowsMicPrivacyDenied()) {
      result->Error(
          "PERMISSION_DENIED_MIC",
          "Windows đang tắt quyền Micro cho ứng dụng Desktop. Hãy bấm 'Mở Cài đặt' và bật quyền truy cập Micro.");
      return;
    }

    if (waveInGetNumDevs() == 0) {
      result->Error(
          "PERMISSION_DENIED_MIC",
          "Không tìm thấy thiết bị Micro trên máy tính. Hãy kiểm tra kết nối Micro hoặc bật Micro trong Cài đặt Windows.");
      return;
    }

    WAVEFORMATEX fmt = {};
    fmt.wFormatTag = WAVE_FORMAT_PCM;
    fmt.nChannels = kChannels;
    fmt.nSamplesPerSec = kSampleRate;
    fmt.wBitsPerSample = kBitsPerSample;
    fmt.nBlockAlign = static_cast<WORD>(fmt.nChannels * (fmt.wBitsPerSample / 8));
    fmt.nAvgBytesPerSec = fmt.nSamplesPerSec * fmt.nBlockAlign;
    fmt.cbSize = 0;

    HANDLE wave_event = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    if (wave_event == nullptr) {
      result->Error("MIC_INIT_FAILED", "Không thể khởi tạo bộ đệm thu âm Windows.");
      return;
    }

    HWAVEIN hwave = nullptr;
    MMRESULT mm = waveInOpen(
        &hwave, WAVE_MAPPER, &fmt, reinterpret_cast<DWORD_PTR>(wave_event), 0,
        CALLBACK_EVENT);
    if (mm != MMSYSERR_NOERROR || hwave == nullptr) {
      CloseHandle(wave_event);
      if (mm == MMSYSERR_ALLOCATED) {
        result->Error(
            "MIC_BUSY",
            "Micro đang được ứng dụng khác chiếm dụng. Hãy đóng ứng dụng đó và thử lại.");
      } else {
        result->Error(
            "PERMISSION_DENIED_MIC",
            "Không thể mở Micro (mã lỗi Windows " + std::to_string(mm) +
                "). Hãy kiểm tra quyền Micro trong Cài đặt Windows.");
      }
      return;
    }

    stop_requested_.store(false);
    cancel_requested_.store(false);
    stop_event_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    const uint64_t session_id = ++session_counter_;

    capture_thread_ = std::thread(
        [this, hwave, wave_event, locale, session_id]() {
          RunCaptureLoop(hwave, wave_event, locale, session_id);
        });

    flutter::EncodableMap status_ev;
    status_ev[flutter::EncodableValue("type")] = flutter::EncodableValue("status");
    status_ev[flutter::EncodableValue("status")] = flutter::EncodableValue("listening");
    status_ev[flutter::EncodableValue("locale")] = flutter::EncodableValue(locale);
    EnqueueEvent(std::move(status_ev));

    flutter::EncodableMap resp;
    resp[flutter::EncodableValue("ok")] = flutter::EncodableValue(true);
    resp[flutter::EncodableValue("locale")] = flutter::EncodableValue(locale);
    resp[flutter::EncodableValue("mode")] = flutter::EncodableValue("capture");
    result->Success(flutter::EncodableValue(resp));
  }

  void RunCaptureLoop(HWAVEIN hwave, HANDLE wave_event, std::string locale,
                      uint64_t session_id) {
    std::vector<std::vector<uint8_t>> ring_buffers(
        kNumBuffers, std::vector<uint8_t>(kBufferBytes));
    std::vector<WAVEHDR> headers(kNumBuffers);

    for (size_t i = 0; i < kNumBuffers; ++i) {
      std::memset(&headers[i], 0, sizeof(WAVEHDR));
      headers[i].lpData = reinterpret_cast<LPSTR>(ring_buffers[i].data());
      headers[i].dwBufferLength = static_cast<DWORD>(kBufferBytes);
      waveInPrepareHeader(hwave, &headers[i], sizeof(WAVEHDR));
      waveInAddBuffer(hwave, &headers[i], sizeof(WAVEHDR));
    }

    std::vector<uint8_t> pcm_data;
    pcm_data.reserve(kSampleRate * 2 * 12);

    bool speech_detected = false;
    int speech_frames = 0;
    size_t silence_after_speech_ms = 0;
    size_t total_ms = 0;
    double noise_floor = 0.008;

    waveInStart(hwave);

    HANDLE waits[2] = {wave_event, stop_event_};
    while (!stop_requested_.load()) {
      DWORD wait_res = WaitForMultipleObjects(
          stop_event_ != nullptr ? 2u : 1u, waits, FALSE, 120);
      if (wait_res == WAIT_OBJECT_0 + 1) {
        break;
      }

      for (size_t i = 0; i < kNumBuffers; ++i) {
        if ((headers[i].dwFlags & WHDR_DONE) == 0) {
          continue;
        }
        const DWORD recorded = headers[i].dwBytesRecorded;
        if (recorded > 0) {
          const uint8_t* ptr = ring_buffers[i].data();
          const double rms = ComputeNormalizedRms(ptr, recorded);
          const double visual_level = std::clamp(rms * 5.2, 0.0, 1.0);

          flutter::EncodableMap lvl_ev;
          lvl_ev[flutter::EncodableValue("type")] =
              flutter::EncodableValue("level");
          lvl_ev[flutter::EncodableValue("level")] =
              flutter::EncodableValue(visual_level);
          EnqueueEvent(std::move(lvl_ev));

          // Adaptive background noise tracking during initial silence
          if (!speech_detected && total_ms < 2500) {
            noise_floor = noise_floor * 0.85 + std::min(rms, 0.03) * 0.15;
          }
          const double speech_thresh = std::max(0.016, noise_floor * 2.4);
          const double silence_thresh = std::max(0.011, noise_floor * 1.7);

          if (rms >= speech_thresh) {
            speech_frames += 1;
            if (speech_frames >= 2 || rms >= 0.035) {
              speech_detected = true;
            }
            silence_after_speech_ms = 0;
          } else if (speech_detected) {
            if (rms < silence_thresh) {
              silence_after_speech_ms += kBufferDurationMs;
            } else {
              silence_after_speech_ms = 0;
            }
          } else {
            speech_frames = 0;
          }

          if (pcm_data.size() + recorded <= kMaxPcmBytes) {
            pcm_data.insert(pcm_data.end(), ptr, ptr + recorded);
          }
          total_ms += kBufferDurationMs;
        }

        if (!stop_requested_.load()) {
          waveInAddBuffer(hwave, &headers[i], sizeof(WAVEHDR));
        }

        if ((speech_detected && silence_after_speech_ms >= 1450) ||
            total_ms >= kMaxDurationMs) {
          stop_requested_.store(true);
          break;
        }
      }
    }

    waveInStop(hwave);
    waveInReset(hwave);
    for (size_t i = 0; i < kNumBuffers; ++i) {
      if ((headers[i].dwFlags & WHDR_PREPARED) != 0) {
        waveInUnprepareHeader(hwave, &headers[i], sizeof(WAVEHDR));
      }
    }
    waveInClose(hwave);
    CloseHandle(wave_event);

    // Ignore stale thread if a newer session already started
    if (session_id != session_counter_.load()) {
      return;
    }

    const bool cancelled = cancel_requested_.load();
    if (!cancelled && pcm_data.size() >= 3200) {
      flutter::EncodableMap transcribing_ev;
      transcribing_ev[flutter::EncodableValue("type")] =
          flutter::EncodableValue("status");
      transcribing_ev[flutter::EncodableValue("status")] =
          flutter::EncodableValue("transcribing");
      EnqueueEvent(std::move(transcribing_ev));

      std::vector<uint8_t> wav = BuildWavPayload(pcm_data);
      flutter::EncodableMap audio_ev;
      audio_ev[flutter::EncodableValue("type")] =
          flutter::EncodableValue("audioRecorded");
      audio_ev[flutter::EncodableValue("locale")] =
          flutter::EncodableValue(locale);
      audio_ev[flutter::EncodableValue("bytes")] =
          flutter::EncodableValue(std::move(wav));
      EnqueueEvent(std::move(audio_ev));
    } else {
      flutter::EncodableMap done_ev;
      done_ev[flutter::EncodableValue("type")] =
          flutter::EncodableValue("status");
      done_ev[flutter::EncodableValue("status")] =
          flutter::EncodableValue(cancelled ? "cancelled" : "stopped");
      EnqueueEvent(std::move(done_ev));
    }
  }

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      method_channel_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
      event_channel_;
  std::mutex sink_mutex_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> event_sink_;

  std::mutex queue_mutex_;
  std::deque<flutter::EncodableValue> pending_events_;
  HWND msg_hwnd_ = nullptr;

  std::thread capture_thread_;
  HANDLE stop_event_ = nullptr;
  std::atomic<bool> stop_requested_{false};
  std::atomic<bool> cancel_requested_{false};
  std::atomic<uint64_t> session_counter_{0};
};

std::unique_ptr<AgentVoicePluginImpl> g_voice_plugin;

}  // namespace

void RegisterAgentVoicePlugin(flutter::FlutterEngine* engine) {
  if (engine == nullptr) return;
  g_voice_plugin = std::make_unique<AgentVoicePluginImpl>(engine);
}

void UnregisterAgentVoicePlugin() { g_voice_plugin.reset(); }

}  // namespace agent_voice

// Patched for Hub Augusto VTT: the original sent events to Flutter directly
// from Media Foundation worker threads (and from the detached SetSourceUrl
// thread). Flutter's Windows embedder only accepts messages on the platform
// thread, so that crashed flutter_windows.dll at random (0xc0000005), most
// often when tracks start, end or switch quickly (table music auto-play).
// Events are now queued and delivered on the platform thread through a
// window message.
#pragma once

#include <windows.h>

#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>

#include <functional>
#include <memory>
#include <mutex>
#include <queue>

using namespace flutter;

class PlatformDispatcher {
 public:
  static constexpr UINT kMessage = WM_APP + 0x1A7;

  static PlatformDispatcher& Get() {
    static PlatformDispatcher instance;
    return instance;
  }

  void Init(HWND window) {
    std::lock_guard<std::mutex> lock(mutex_);
    window_ = window;
    platform_thread_ = GetCurrentThreadId();
  }

  void Run(std::function<void()> task) {
    HWND window;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      window = window_;
      if (window == nullptr || GetCurrentThreadId() == platform_thread_) {
        window = nullptr;
      } else {
        tasks_.push(std::move(task));
      }
    }
    if (window == nullptr) {
      if (task) task();
      return;
    }
    // The Flutter view is only parented to the top-level window after plugins
    // are registered, so resolve the top-level window when posting.
    HWND root = GetAncestor(window, GA_ROOT);
    PostMessage(root ? root : window, kMessage, 0, 0);
  }

  void Drain() {
    std::queue<std::function<void()>> pending;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      std::swap(pending, tasks_);
    }
    while (!pending.empty()) {
      pending.front()();
      pending.pop();
    }
  }

 private:
  std::mutex mutex_;
  HWND window_ = nullptr;
  DWORD platform_thread_ = 0;
  std::queue<std::function<void()>> tasks_;
};

template <typename T = EncodableValue>
class EventStreamHandler : public StreamHandler<T> {
 public:
  EventStreamHandler() : state_(std::make_shared<State>()) {}

  virtual ~EventStreamHandler() {
    std::lock_guard<std::mutex> lock(state_->mutex);
    state_->sink.reset();
  }

  void Success(std::unique_ptr<T> _data) {
    std::shared_ptr<State> state = state_;
    std::shared_ptr<T> data(std::move(_data));
    PlatformDispatcher::Get().Run([state, data]() {
      std::lock_guard<std::mutex> lock(state->mutex);
      if (state->sink) state->sink->Success(*data);
    });
  }

  void Error(const std::string& error_code,
             const std::string& error_message,
             const T* error_details = nullptr) {
    std::shared_ptr<State> state = state_;
    std::shared_ptr<T> details =
        error_details ? std::make_shared<T>(*error_details) : nullptr;
    PlatformDispatcher::Get().Run([state, error_code, error_message, details]() {
      std::lock_guard<std::mutex> lock(state->mutex);
      if (!state->sink) return;
      if (details) {
        state->sink->Error(error_code, error_message, *details);
      } else {
        state->sink->Error(error_code, error_message);
      }
    });
  }

 protected:
  std::unique_ptr<StreamHandlerError<T>> OnListenInternal(
      const T* arguments,
      std::unique_ptr<EventSink<T>>&& events) override {
    std::lock_guard<std::mutex> lock(state_->mutex);
    state_->sink = std::move(events);
    return nullptr;
  }

  std::unique_ptr<StreamHandlerError<T>> OnCancelInternal(
      const T* arguments) override {
    std::lock_guard<std::mutex> lock(state_->mutex);
    state_->sink.reset();
    return nullptr;
  }

 private:
  struct State {
    std::mutex mutex;
    std::unique_ptr<EventSink<T>> sink;
  };
  std::shared_ptr<State> state_;
};

#ifndef RUNNER_AGENT_VOICE_PLUGIN_H_
#define RUNNER_AGENT_VOICE_PLUGIN_H_

#include <flutter/flutter_engine.h>

namespace agent_voice {

// Registers the native Windows microphone capture + VAD plugin on
// `com.hoangquoc.hub/agent_voice` (MethodChannel) and
// `com.hoangquoc.hub/agent_voice_events` (EventChannel).
void RegisterAgentVoicePlugin(flutter::FlutterEngine* engine);

// Releases active audio capture handles cleanly on window teardown.
void UnregisterAgentVoicePlugin();

}  // namespace agent_voice

#endif  // RUNNER_AGENT_VOICE_PLUGIN_H_

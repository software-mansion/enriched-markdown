#include "../parser/StreamingEffects.hpp"
#include "../parser/StreamingPacer.hpp"

#include <algorithm>
#include <cstdint>
#include <string_view>
#include <vector>

namespace {

constexpr size_t kLookFloats = 6;
int32_t g_animatedRange[2] = {0, 0};
std::vector<float> g_looks;

size_t nonNegative(int value) {
  return static_cast<size_t>(std::max(0, value));
}

std::u16string_view units(const char16_t *text, int length) {
  return text ? std::u16string_view(text, nonNegative(length)) : std::u16string_view();
}

Markdown::StreamingEffectType effectType(int type) {
  switch (type) {
    case 1:
      return Markdown::StreamingEffectType::Fade;
    case 2:
      return Markdown::StreamingEffectType::Gradient;
    default:
      return Markdown::StreamingEffectType::None;
  }
}

} // namespace

extern "C" {

Markdown::StreamingEffects *streamingEffectsCreate() {
  return new Markdown::StreamingEffects();
}

void streamingEffectsDestroy(Markdown::StreamingEffects *effects) {
  delete effects;
}

void streamingEffectsConfigure(Markdown::StreamingEffects *effects, int type, double duration, int length,
                               int hasStartColor, float startRed, float startGreen, float startBlue, float startAlpha,
                               int hasEndColor, float endRed, float endGreen, float endBlue, float endAlpha) {
  Markdown::StreamingEffectConfig config;
  config.type = effectType(type);
  config.duration = duration;
  config.length = nonNegative(length);
  if (hasStartColor != 0) {
    config.startColor = Markdown::EffectColor{startRed, startGreen, startBlue, startAlpha};
  }
  if (hasEndColor != 0) {
    config.endColor = Markdown::EffectColor{endRed, endGreen, endBlue, endAlpha};
  }
  effects->configure(config);
}

void streamingEffectsNoteArrival(Markdown::StreamingEffects *effects, int start, int end, double time,
                                 const char16_t *added, int addedLength, int previous) {
  effects->noteArrival(nonNegative(start), nonNegative(end), time, units(added, addedLength),
                       static_cast<char16_t>(previous));
}

void streamingEffectsFinish(Markdown::StreamingEffects *effects, double time) {
  effects->finish(time);
}

void streamingEffectsReset(Markdown::StreamingEffects *effects) {
  effects->reset();
}

int streamingEffectsChangesOverTime(Markdown::StreamingEffects *effects, double time) {
  return effects->changesOverTime(time) ? 1 : 0;
}

const int32_t *streamingEffectsAnimatedRange(Markdown::StreamingEffects *effects, double time) {
  auto range = effects->animatedRange(time);
  g_animatedRange[0] = range ? static_cast<int32_t>(range->start) : 0;
  g_animatedRange[1] = range ? static_cast<int32_t>(range->length) : 0;
  return g_animatedRange;
}

int streamingEffectsLookEnd(Markdown::StreamingEffects *effects, int index) {
  return static_cast<int>(effects->lookEnd(nonNegative(index)));
}

const float *streamingEffectsLooks(Markdown::StreamingEffects *effects, int start, int count, double time) {
  size_t first = nonNegative(start);
  size_t total = nonNegative(count);
  if (total > effects->textLength())
    return nullptr;
  g_looks.resize(std::max<size_t>(total, 1) * kLookFloats);
  for (size_t i = 0; i < total; i++) {
    Markdown::CharacterLook look = effects->lookAt(first + i, time);
    float *out = g_looks.data() + i * kLookFloats;
    out[0] = look.tint.r;
    out[1] = look.tint.g;
    out[2] = look.tint.b;
    out[3] = look.tint.a;
    out[4] = look.tintAmount;
    out[5] = look.opacity;
  }
  return g_looks.data();
}

Markdown::StreamingPacer *streamingPacerCreate() {
  return new Markdown::StreamingPacer();
}

void streamingPacerDestroy(Markdown::StreamingPacer *pacer) {
  delete pacer;
}

int streamingPacerUpdate(Markdown::StreamingPacer *pacer, const char16_t *text, int length, int streaming, int smooth,
                         double time) {
  return pacer->update(units(text, length), streaming != 0, smooth != 0, time) ? 1 : 0;
}

int streamingPacerDrained(Markdown::StreamingPacer *pacer, double time) {
  return pacer->drained(time) ? 1 : 0;
}

int streamingPacerRevealed(Markdown::StreamingPacer *pacer, double time) {
  return static_cast<int>(pacer->revealed(time));
}

int streamingPacerWaiting(Markdown::StreamingPacer *pacer, double time) {
  return pacer->waiting(time) ? 1 : 0;
}

} // extern "C"

// JNI entry points of the editable input's markdown import and export. Kept apart
// from jni-adapter.cpp because they need nothing but jni.h and the input core,
// which lets the unit tests build them as a host library (see build.gradle).
#include "MarkdownInput.hpp"
#include <algorithm>
#include <jni.h>
#include <string>
#include <vector>

#ifdef __ANDROID__
#include <android/log.h>
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "EnrichedMarkdownJNI", __VA_ARGS__)
#else
#include <cstdio>
#define LOGE(...) (std::fprintf(stderr, __VA_ARGS__), std::fputc('\n', stderr))
#endif

namespace {

// The input core (cpp/input) works on UTF-16 like Java strings, so text crosses as
// is. Ranges are packed as ints: (type, start, end) for formatting and
// (type, start, end, level, ordinal, checked) for blocks, with link and image URLs and image
// alt texts in arrays that run parallel to the formatting ranges (null where a range
// has none), and code block languages in an array that runs parallel to the blocks. A table
// row has its column alignments in that slot.
constexpr jsize kFormattingStride = 3;
constexpr jsize kBlockStride = 6;

std::u16string utf16String(JNIEnv *env, jstring string) {
  if (!string)
    return {};
  std::u16string utf16(static_cast<size_t>(env->GetStringLength(string)), u'\0');
  env->GetStringRegion(string, 0, static_cast<jsize>(utf16.size()), reinterpret_cast<jchar *>(utf16.data()));
  return utf16;
}

jstring javaUtf16String(JNIEnv *env, const std::u16string &utf16) {
  return env->NewString(reinterpret_cast<const jchar *>(utf16.data()), static_cast<jsize>(utf16.size()));
}

jintArray javaInts(JNIEnv *env, const std::vector<jint> &values) {
  jintArray array = env->NewIntArray(static_cast<jsize>(values.size()));
  if (array && !values.empty())
    env->SetIntArrayRegion(array, 0, static_cast<jsize>(values.size()), values.data());
  return array;
}

jint nonNegative(jint value) {
  return value < 0 ? 0 : value;
}

bool setString(JNIEnv *env, jobjectArray array, jsize index, const std::u16string &utf16) {
  jstring string = javaUtf16String(env, utf16);
  if (!string)
    return false;
  env->SetObjectArrayElement(array, index, string);
  env->DeleteLocalRef(string);
  return true;
}

std::u16string utf16Element(JNIEnv *env, jobjectArray array, jsize index) {
  jstring string = static_cast<jstring>(env->GetObjectArrayElement(array, index));
  std::u16string utf16 = utf16String(env, string);
  if (string)
    env->DeleteLocalRef(string);
  return utf16;
}

} // namespace

extern "C" {

// Markdown to plain text and ranges through the shared input core. Returns
// Object[] { String text, int[] formatting, int[] blocks, String[] urls, String[] alts,
// String[] languages }, or null when anything fails (the caller then keeps the markdown as plain text).
JNIEXPORT jobjectArray JNICALL Java_com_swmansion_enriched_markdown_input_formatting_InputParser_nativeParse(
    JNIEnv *env, jclass /* clazz */, jstring markdown) {
  if (!markdown)
    return nullptr;
  try {
    Markdown::Input::ParseOptions options;
    options.images = true;
    Markdown::Input::ParseResult parsed = Markdown::Input::parse(utf16String(env, markdown), options);

    std::vector<jint> formatting;
    formatting.reserve(parsed.formattingRanges.size() * kFormattingStride);
    for (const auto &range : parsed.formattingRanges) {
      formatting.push_back(static_cast<jint>(range.type));
      formatting.push_back(static_cast<jint>(range.start));
      formatting.push_back(static_cast<jint>(range.end));
    }
    std::vector<jint> blocks;
    blocks.reserve(parsed.blockRanges.size() * kBlockStride);
    for (const auto &block : parsed.blockRanges) {
      blocks.push_back(static_cast<jint>(block.type));
      blocks.push_back(static_cast<jint>(block.start));
      blocks.push_back(static_cast<jint>(block.end));
      blocks.push_back(static_cast<jint>(block.level));
      blocks.push_back(static_cast<jint>(block.ordinal));
      blocks.push_back(block.checked ? 1 : 0);
    }

    jclass objectClass = env->FindClass("java/lang/Object");
    jclass stringClass = env->FindClass("java/lang/String");
    if (!objectClass || !stringClass) {
      env->ExceptionClear();
      return nullptr;
    }
    jsize formattingCount = static_cast<jsize>(parsed.formattingRanges.size());
    jobjectArray result = env->NewObjectArray(6, objectClass, nullptr);
    jobjectArray urls = env->NewObjectArray(formattingCount, stringClass, nullptr);
    jobjectArray alts = env->NewObjectArray(formattingCount, stringClass, nullptr);
    jobjectArray languages = env->NewObjectArray(static_cast<jsize>(parsed.blockRanges.size()), stringClass, nullptr);
    jstring text = javaUtf16String(env, parsed.plainText);
    jintArray formattingArray = javaInts(env, formatting);
    jintArray blockArray = javaInts(env, blocks);
    if (!result || !urls || !alts || !languages || !text || !formattingArray || !blockArray || env->ExceptionCheck()) {
      env->ExceptionClear();
      return nullptr;
    }
    for (size_t i = 0; i < parsed.formattingRanges.size(); i++) {
      const Markdown::Input::FormattingRange &range = parsed.formattingRanges[i];
      bool isImage = range.type == Markdown::Input::StyleType::Image;
      if (!isImage && range.type != Markdown::Input::StyleType::Link)
        continue;
      if (!setString(env, urls, static_cast<jsize>(i), range.url) ||
          (isImage && !setString(env, alts, static_cast<jsize>(i), range.alt))) {
        env->ExceptionClear();
        return nullptr;
      }
    }
    for (size_t i = 0; i < parsed.blockRanges.size(); i++) {
      const Markdown::Input::BlockRange &block = parsed.blockRanges[i];
      const std::u16string &word =
          block.type == Markdown::Input::BlockType::TableRow ? block.alignments : block.language;
      if (!word.empty() && !setString(env, languages, static_cast<jsize>(i), word)) {
        env->ExceptionClear();
        return nullptr;
      }
    }
    env->SetObjectArrayElement(result, 0, text);
    env->SetObjectArrayElement(result, 1, formattingArray);
    env->SetObjectArrayElement(result, 2, blockArray);
    env->SetObjectArrayElement(result, 3, urls);
    env->SetObjectArrayElement(result, 4, alts);
    env->SetObjectArrayElement(result, 5, languages);
    return result;
  } catch (...) {
    LOGE("Exception during input parsing");
    env->ExceptionClear();
    return nullptr;
  }
}

// The reverse, through the same core. `formatting` and `blocks` are packed as
// above, `urls` and `alts` run parallel to `formatting` and `languages` to `blocks`.
// Returns null on any failure (the caller then keeps the plain text).
JNIEXPORT jstring JNICALL Java_com_swmansion_enriched_markdown_input_formatting_MarkdownSerializer_nativeSerialize(
    JNIEnv *env, jclass /* clazz */, jstring text, jintArray formatting, jobjectArray urls, jobjectArray alts,
    jintArray blocks, jobjectArray languages) {
  if (!text)
    return nullptr;
  try {
    std::vector<Markdown::Input::FormattingRange> formattingRanges;
    if (formatting) {
      jsize count = env->GetArrayLength(formatting) / kFormattingStride;
      std::vector<jint> data(static_cast<size_t>(count) * kFormattingStride);
      if (count > 0)
        env->GetIntArrayRegion(formatting, 0, count * kFormattingStride, data.data());
      jsize urlCount = urls ? env->GetArrayLength(urls) : 0;
      jsize altCount = alts ? env->GetArrayLength(alts) : 0;
      formattingRanges.reserve(static_cast<size_t>(count));
      for (jsize i = 0; i < count; i++) {
        jint type = data[i * kFormattingStride];
        if (type < static_cast<jint>(Markdown::Input::StyleType::Strong) ||
            type > static_cast<jint>(Markdown::Input::StyleType::Image))
          continue;
        Markdown::Input::FormattingRange range;
        range.type = static_cast<Markdown::Input::StyleType>(type);
        range.start = static_cast<uint32_t>(nonNegative(data[i * kFormattingStride + 1]));
        range.end = static_cast<uint32_t>(nonNegative(data[i * kFormattingStride + 2]));
        if (i < urlCount)
          range.url = utf16Element(env, urls, i);
        if (i < altCount)
          range.alt = utf16Element(env, alts, i);
        formattingRanges.push_back(std::move(range));
      }
    }

    std::vector<Markdown::Input::BlockRange> blockRanges;
    if (blocks) {
      jsize count = env->GetArrayLength(blocks) / kBlockStride;
      std::vector<jint> data(static_cast<size_t>(count) * kBlockStride);
      if (count > 0)
        env->GetIntArrayRegion(blocks, 0, count * kBlockStride, data.data());
      jsize languageCount = languages ? env->GetArrayLength(languages) : 0;
      blockRanges.reserve(static_cast<size_t>(count));
      for (jsize i = 0; i < count; i++) {
        jint type = data[i * kBlockStride];
        if (type < static_cast<jint>(Markdown::Input::BlockType::Paragraph) ||
            type > static_cast<jint>(Markdown::Input::BlockType::Admonition))
          continue;
        Markdown::Input::BlockRange block;
        block.type = static_cast<Markdown::Input::BlockType>(type);
        block.start = static_cast<uint32_t>(nonNegative(data[i * kBlockStride + 1]));
        block.end = static_cast<uint32_t>(nonNegative(data[i * kBlockStride + 2]));
        block.level = static_cast<uint8_t>(std::min<jint>(nonNegative(data[i * kBlockStride + 3]), 255));
        block.ordinal = static_cast<uint32_t>(nonNegative(data[i * kBlockStride + 4]));
        block.checked = data[i * kBlockStride + 5] != 0;
        if (i < languageCount)
          (block.type == Markdown::Input::BlockType::TableRow ? block.alignments : block.language) =
              utf16Element(env, languages, i);
        blockRanges.push_back(std::move(block));
      }
    }
    if (env->ExceptionCheck()) {
      env->ExceptionClear();
      return nullptr;
    }

    std::u16string markdown = Markdown::Input::serialize(utf16String(env, text), formattingRanges, blockRanges);
    return javaUtf16String(env, markdown);
  } catch (...) {
    LOGE("Exception during input serialization");
    env->ExceptionClear();
    return nullptr;
  }
}

} // extern "C"

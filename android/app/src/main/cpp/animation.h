#pragma once

#include <cstdint>
#include <memory>
#include <vector>

#include "gif.h"

struct WebPAnimDecoder;

/** Decodes the frames of a GIF or an animated WebP one after the other. */
class Animation {
public:
    Animation() = default;

    Animation(const Animation &) = delete;

    Animation &operator=(const Animation &) = delete;

    ~Animation();

    /** Returns false if it isn't one of them, or has no frames. */
    bool parse(std::vector<uint8_t> bytes);

    int width = 0, height = 0;

    /** How long each frame is shown, in milliseconds. */
    std::vector<int> durations;

    /** Returns the premultiplied RGBA pixels of the next frame, valid until the next call, or null after the last one. */
    const uint8_t *next();

private:
    Gif gif;
    std::vector<uint8_t> file;
    WebPAnimDecoder *decoder = nullptr;

    bool parseWebp();
};

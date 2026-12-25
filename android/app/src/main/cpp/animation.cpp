#include "animation.h"

#include <cstring>

#include "src/webp/demux.h"

Animation::~Animation() {
    if (decoder != nullptr) WebPAnimDecoderDelete(decoder);
}

bool Animation::parse(std::vector<uint8_t> bytes) {
    if (bytes.size() >= 12 && memcmp(bytes.data(), "RIFF", 4) == 0 && memcmp(bytes.data() + 8, "WEBP", 4) == 0) {
        file = std::move(bytes);
        return parseWebp();
    }
    if (!gif.parse(std::move(bytes))) return false;
    width = gif.width;
    height = gif.height;
    for (const auto &image: gif.images) durations.push_back(image.duration);
    return true;
}

bool Animation::parseWebp() {
    const WebPData data = {file.data(), file.size()};
    WebPDemuxer *demuxer = WebPDemux(&data);
    if (demuxer == nullptr) return false;
    WebPIterator frame;
    if (WebPDemuxGetFrame(demuxer, 1, &frame)) {
        do {
            durations.push_back(frame.duration > 0 ? frame.duration : 100);
        } while (WebPDemuxNextFrame(&frame));
    }
    WebPDemuxReleaseIterator(&frame);
    WebPDemuxDelete(demuxer);

    WebPAnimDecoderOptions options;
    if (durations.empty() || !WebPAnimDecoderOptionsInit(&options)) return false;
    options.color_mode = MODE_rgbA; // Premultiplied
    decoder = WebPAnimDecoderNew(&data, &options);
    WebPAnimInfo info;
    if (decoder == nullptr || !WebPAnimDecoderGetInfo(decoder, &info)) return false;
    width = static_cast<int>(info.canvas_width);
    height = static_cast<int>(info.canvas_height);
    return width > 0 && height > 0;
}

const uint8_t *Animation::next() {
    if (decoder == nullptr) return gif.next();
    uint8_t *pixels;
    int end;
    return WebPAnimDecoderHasMoreFrames(decoder) && WebPAnimDecoderGetNext(decoder, &pixels, &end) ? pixels : nullptr;
}

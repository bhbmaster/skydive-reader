// SPDX-License-Identifier: GPL-3.0-or-later
// Private stdin / stdout protocol. The parent sets the model as the working directory.
// Input: two little-endian 32-bit words (speaker, byte count), then UTF-8.
// Output: one little-endian 32-bit byte count, then a PCM WAVE file.
#include "c-api.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

int main(void) {
    // Keep library diagnostics off the audio channel.
    FILE *out = fdopen(dup(STDOUT_FILENO), "wb");
    if (!out || !freopen("/dev/null", "w", stdout)) return 1;
    SherpaOnnxOfflineTtsConfig cfg = {0};
    cfg.model.kokoro.model = "model.int8.onnx";
    cfg.model.kokoro.tokens = "tokens.txt";
    cfg.model.kokoro.voices = "voices.bin";
    cfg.model.kokoro.data_dir = "espeak-ng-data";
    cfg.model.kokoro.lexicon = "lexicon-us-en.txt";
    cfg.model.kokoro.lang = "en-us";
    cfg.model.kokoro.length_scale = 1.0f;
    cfg.model.num_threads = 3;
    cfg.model.provider = "cpu";
    cfg.max_num_sentences = 1;
    cfg.silence_scale = 0.8f;
    const SherpaOnnxOfflineTts *engine = SherpaOnnxCreateOfflineTts(&cfg);
    if (!engine) return 2;
    uint32_t header[2];
    while (fread(header, sizeof header, 1, stdin) == 1) {
        char text[8193];
        uint32_t len = header[1];
        if (header[0] > 19 || !len || len >= sizeof text || fread(text, 1, len, stdin) != len) break;
        text[len] = 0;
        SherpaOnnxGenerationConfig args = {0};
        args.sid = header[0];
        args.speed = 1.0f;
        args.silence_scale = 0.8f;
        const SherpaOnnxGeneratedAudio *utterance =
            SherpaOnnxOfflineTtsGenerateWithConfig(engine, text, &args, NULL, NULL);
        uint32_t size = 0;
        char *wave = NULL;
        if (utterance && utterance->n > 0 && utterance->n < 24000 * 120) {
            size = (uint32_t)SherpaOnnxWaveFileSize(utterance->n);
            wave = malloc(size);
            if (!wave) return 3;
            SherpaOnnxWriteWaveToBuffer(utterance->samples, utterance->n, utterance->sample_rate, wave);
        }
        if (utterance) SherpaOnnxDestroyOfflineTtsGeneratedAudio(utterance);
        if (fwrite(&size, sizeof size, 1, out) != 1 ||
            (size && fwrite(wave, 1, size, out) != size) || fflush(out)) return 4;
        free(wave);
    }
    SherpaOnnxDestroyOfflineTts(engine);
    return 0;
}

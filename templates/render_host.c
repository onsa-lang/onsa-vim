/* onsa-vim の :Onsa render が使う C のホスト（SPEC.md §7.8.4）。
 *
 * プラグインが @@HEADER@@（生成されたヘッダ）、@@FN@@（関数の頭の名前）、@@MACRO@@（マクロの
 * 頭の名前）を置き換え、ONSA_VIM_HAS_INPUT・ONSA_VIM_HAS_SWEEP を -D で与えてコンパイルする。
 *
 * 使い方: host <処理後の WAV> <原音の WAV か -> <サンプルレート> <秒数> <余韻の秒数> <上限の秒数> <入力>
 *   <入力>: file:<32 ビット浮動小数の WAV>、noise、impulse、chirp、sine:<周波数>、none
 * 出力: 標準出力に rate=… ch=… frames=… peak=… clipped=… nan=… truncated=…
 *       panic したときは標準エラーに位置を出して終了コード 1。
 */
#include "@@HEADER@@"

#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

#ifndef ONSA_VIM_HAS_INPUT
#define ONSA_VIM_HAS_INPUT 0
#endif
#ifndef ONSA_VIM_HAS_SWEEP
#define ONSA_VIM_HAS_SWEEP 0
#endif

enum { MAXCH = 2, BLOCK = 256 };

#define ST_SIZE @@MACRO@@_SIZE
#define ST_BULK (@@MACRO@@_BULK_SIZE > 0 ? @@MACRO@@_BULK_SIZE : 1)
#define ST_ALIGN @@MACRO@@_ALIGN

static _Alignas(ST_ALIGN) uint8_t state_mem[MAXCH][ST_SIZE];
static _Alignas(16) uint8_t bulk_mem[MAXCH][ST_BULK];

static void put_u32(FILE* f, uint32_t v) {
  uint8_t b[4] = { (uint8_t)v, (uint8_t)(v >> 8), (uint8_t)(v >> 16), (uint8_t)(v >> 24) };
  fwrite(b, 1, 4, f);
}

static void put_u16(FILE* f, uint16_t v) {
  uint8_t b[2] = { (uint8_t)v, (uint8_t)(v >> 8) };
  fwrite(b, 1, 2, f);
}

static uint32_t rd32(const uint8_t* p) {
  return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

static uint16_t rd16(const uint8_t* p) { return (uint16_t)(p[0] | p[1] << 8); }

/* 16 ビット PCM の WAV のヘッダ */
static void wav_header(FILE* f, uint32_t rate, uint32_t ch, uint32_t frames) {
  fwrite("RIFF", 1, 4, f);
  put_u32(f, 36 + frames * 2 * ch);
  fwrite("WAVEfmt ", 1, 8, f);
  put_u32(f, 16);
  put_u16(f, 1);
  put_u16(f, (uint16_t)ch);
  put_u32(f, rate);
  put_u32(f, rate * 2 * ch);
  put_u16(f, (uint16_t)(2 * ch));
  put_u16(f, 16);
  fwrite("data", 1, 4, f);
  put_u32(f, frames * 2 * ch);
}

static void put_sample(FILE* f, float x) {
  if (x != x) x = 0.0f;
  if (x > 1.0f) x = 1.0f;
  if (x < -1.0f) x = -1.0f;
  put_u16(f, (uint16_t)(int16_t)(x * 32767.0f));
}

/* 入力 */
typedef struct {
  int kind;          /* 0: none, 1: file, 2: noise, 3: impulse, 4: chirp, 5: sine */
  const uint8_t* data; /* file: 32 ビット浮動小数の交互の並び */
  uint32_t ch;
  uint32_t frames;   /* 入力の長さ（余韻を含まない） */
  double freq;
  uint32_t rng;
} source;

static int read_wav(const char* path, uint8_t** buf, source* src, uint32_t* rate) {
  FILE* f = fopen(path, "rb");
  if (!f) { perror(path); return 1; }
  fseek(f, 0, SEEK_END);
  long len = ftell(f);
  fseek(f, 0, SEEK_SET);
  if (len < 12) { fclose(f); fprintf(stderr, "input: not a WAV file\n"); return 1; }
  *buf = (uint8_t*)malloc((size_t)len);
  if (!*buf || fread(*buf, 1, (size_t)len, f) != (size_t)len) { fclose(f); fprintf(stderr, "input: cannot read\n"); return 1; }
  fclose(f);
  const uint8_t* b = *buf;
  if (memcmp(b, "RIFF", 4) != 0 || memcmp(b + 8, "WAVE", 4) != 0) { fprintf(stderr, "input: not a WAV file\n"); return 1; }
  uint16_t fmt = 0, ch = 0, bits = 0;
  uint32_t r = 0, dlen = 0;
  const uint8_t* data = NULL;
  for (long p = 12; p + 8 <= len;) {
    uint32_t sz = rd32(b + p + 4);
    if (memcmp(b + p, "fmt ", 4) == 0 && p + 24 <= len) {
      fmt = rd16(b + p + 8);
      ch = rd16(b + p + 10);
      r = rd32(b + p + 12);
      bits = rd16(b + p + 22);
      if (fmt == 0xFFFE && p + 34 <= len) fmt = rd16(b + p + 32); /* WAVE_FORMAT_EXTENSIBLE */
    } else if (memcmp(b + p, "data", 4) == 0) {
      data = b + p + 8;
      dlen = sz;
      if ((long)(p + 8 + dlen) > len) dlen = (uint32_t)(len - p - 8);
    }
    p += 8 + (long)sz + (long)(sz & 1);
  }
  if (!data || fmt != 3 || bits != 32) { fprintf(stderr, "input: need a 32-bit float WAV (format %u, %u bits)\n", fmt, bits); return 1; }
  if (ch < 1 || ch > MAXCH) { fprintf(stderr, "input: %u channels (1 or 2 are supported)\n", ch); return 1; }
  src->data = data;
  src->ch = ch;
  src->frames = dlen / (4u * ch);
  *rate = r;
  return 0;
}

static float source_sample(source* s, uint32_t k, uint32_t c, uint32_t rate) {
  if (k >= s->frames) return 0.0f; /* 入力の後ろは無音（余韻） */
  switch (s->kind) {
    case 1: {
      float x;
      memcpy(&x, s->data + ((size_t)k * s->ch + c) * 4, 4);
      return x;
    }
    case 2: { /* xorshift32、種は固定 */
      uint32_t x = s->rng;
      x ^= x << 13;
      x ^= x >> 17;
      x ^= x << 5;
      s->rng = x;
      return (float)((double)x / 4294967295.0 - 0.5);
    }
    case 3:
      return k == 0 ? 1.0f : 0.0f;
    case 4: { /* 20 Hz → 20 kHz の指数掃引 */
      const double f0 = 20.0, f1 = 20000.0;
      const double T = (double)s->frames / rate, t = (double)k / rate;
      const double K = T / log(f1 / f0);
      return (float)(0.5 * sin(2.0 * M_PI * f0 * K * (exp(t / K) - 1.0)));
    }
    case 5:
      return (float)(0.5 * sin(2.0 * M_PI * s->freq * (double)k / rate));
    default:
      return 0.0f;
  }
}

int main(int argc, char** argv) {
  if (argc != 8) {
    fprintf(stderr, "usage: host <wet.wav> <dry.wav|-> <rate> <seconds> <tail> <max-seconds> <input>\n");
    return 2;
  }
  const char* wet_path = argv[1];
  const char* dry_path = strcmp(argv[2], "-") == 0 ? NULL : argv[2];
  uint32_t rate = (uint32_t)atoi(argv[3]);
  const double seconds = atof(argv[4]);
  const double tail = atof(argv[5]);
  const double max_seconds = atof(argv[6]);
  const char* in = argv[7];

  source src;
  memset(&src, 0, sizeof src);
  src.ch = 1;
  src.rng = 0x12345678u;
  uint8_t* filebuf = NULL;
  int truncated = 0;
  if (strncmp(in, "file:", 5) == 0) {
    src.kind = 1;
    if (read_wav(in + 5, &filebuf, &src, &rate) != 0) return 1;
    if (max_seconds > 0 && src.frames > (uint32_t)(max_seconds * rate)) {
      src.frames = (uint32_t)(max_seconds * rate);
      truncated = 1;
    }
  } else {
    if (strcmp(in, "none") == 0) src.kind = 0;
    else if (strcmp(in, "noise") == 0) src.kind = 2;
    else if (strcmp(in, "impulse") == 0) src.kind = 3;
    else if (strcmp(in, "chirp") == 0) src.kind = 4;
    else if (strncmp(in, "sine:", 5) == 0) { src.kind = 5; src.freq = atof(in + 5); }
    else { fprintf(stderr, "unknown input: %s\n", in); return 2; }
    src.frames = (uint32_t)(seconds * rate);
  }
  if (rate == 0) { fprintf(stderr, "bad sample rate\n"); return 2; }
  const uint32_t ch = src.ch;
  const uint32_t frames = src.frames + (src.kind == 0 ? 0u : (uint32_t)(tail * rate));
  for (uint32_t c = 0; c < ch; c++) {
    void* bulk = @@MACRO@@_BULK_SIZE > 0 ? (void*)bulk_mem[c] : NULL;
    if (@@FN@@_init((@@FN@@*)state_mem[c], bulk, (float)rate) != 0) {
      fprintf(stderr, "panic in init (channel %u)\n", c);
      return 1;
    }
  }
  @@FN@@_params params;
  @@FN@@_params_default(&params);

  FILE* wet = fopen(wet_path, "wb");
  if (!wet) { perror(wet_path); return 1; }
  wav_header(wet, rate, ch, frames);
  FILE* dry = NULL;
  if (dry_path && src.kind != 0) {
    dry = fopen(dry_path, "wb");
    if (!dry) { perror(dry_path); return 1; }
    wav_header(dry, rate, ch, frames);
  }

  static float inbuf[MAXCH][BLOCK];
  static float outbuf[MAXCH][BLOCK];
  float peak = 0.0f;
  uint32_t clipped = 0, nans = 0;
  for (uint32_t done = 0; done < frames; done += BLOCK) {
    const uint32_t n = frames - done < BLOCK ? frames - done : BLOCK;
#if ONSA_VIM_HAS_SWEEP
    params.sweep = frames > 0 ? (float)done / (float)frames : 0.0f;
#endif
    for (uint32_t i = 0; i < n; i++) {
      for (uint32_t c = 0; c < ch; c++) {
        inbuf[c][i] = c == 0 || src.kind == 1 ? source_sample(&src, done + i, c, rate) : inbuf[0][i];
      }
    }
    for (uint32_t c = 0; c < ch; c++) {
#if ONSA_VIM_HAS_INPUT
      int r = @@FN@@_process((@@FN@@*)state_mem[c], &params, inbuf[c], outbuf[c], n);
#else
      int r = @@FN@@_process((@@FN@@*)state_mem[c], &params, outbuf[c], n);
#endif
      if (r != 0) {
        fprintf(stderr, "panic in process at frame %u (channel %u)\n", done, c);
        return 1;
      }
    }
    for (uint32_t i = 0; i < n; i++) {
      for (uint32_t c = 0; c < ch; c++) {
        const float y = outbuf[c][i];
        if (y != y) nans++;
        else {
          const float a = fabsf(y);
          if (a > peak) peak = a;
          if (a > 1.0f) clipped++;
        }
        put_sample(wet, y);
        if (dry) put_sample(dry, inbuf[c][i]);
      }
    }
  }
  fclose(wet);
  if (dry) fclose(dry);
  free(filebuf);
  printf("rate=%u ch=%u frames=%u peak=%f clipped=%u nan=%u truncated=%d\n",
         rate, ch, frames, peak, clipped, nans, truncated);
  return 0;
}

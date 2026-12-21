import 'dart:typed_data';

/// Generates a real, valid multi-frame GIF89a animated byte stream in pure Dart
/// so Phase 0 benchmarks exercise Flutter's real native animated image codec
/// (`ui.instantiateImageCodec`) without network dependencies.
Uint8List generateAnimatedGif({
  int size = 28,
  int frames = 6,
  int delayCs = 8, // 80ms per frame
  List<int>? paletteRgb,
}) {
  final colors =
      paletteRgb ??
      const <int>[
        0x91, 0x46, 0xFF, // 0: Twitch purple
        0x53, 0xFC, 0x18, // 1: Kick green
        0xFF, 0xB7, 0x03, // 2: Gold
        0x4C, 0xC9, 0xF0, // 3: Cyan
      ];
  final out = BytesBuilder(copy: false);

  void writeU16(int v) {
    out.addByte(v & 0xFF);
    out.addByte((v >> 8) & 0xFF);
  }

  // Header: GIF89a
  out.add(<int>[0x47, 0x49, 0x46, 0x38, 0x39, 0x61]);

  // Logical Screen Descriptor: 4-color global color table (packed: 0x91 = GCT, 2-bit color)
  writeU16(size);
  writeU16(size);
  out.addByte(0x91); // GCT flag=1, color res=1, sort=0, size=1 (4 entries)
  out.addByte(0x00); // background color index
  out.addByte(0x00); // pixel aspect ratio

  // Global Color Table (4 entries * 3 bytes)
  for (var i = 0; i < 12; i++) {
    out.addByte(i < colors.length ? colors[i] : 0x00);
  }

  // NETSCAPE2.0 looping application extension (infinite loop)
  out.add(<int>[
    0x21, 0xFF, 0x0B,
    0x4E, 0x45, 0x54, 0x53, 0x43, 0x41, 0x50, 0x45, 0x32, 0x2E, 0x30,
    0x03, 0x01, 0x00, 0x00, 0x00,
  ]);

  // Uncompressed LZW min code size = 2 (clear=4, EOI=5; codes 0..3 are 3-bit symbols).
  // Emit a clear code every 2 pixels so code width stays fixed at 3 bits!
  List<int> encodeSolidAndStripeFrame(int frameIndex) {
    final pixels = Uint8List(size * size);
    final bg = frameIndex % 4;
    final fg = (frameIndex + 1) % 4;
    final stripeY = (frameIndex * (size ~/ frames)) % size;
    for (var y = 0; y < size; y++) {
      final isStripe = (y - stripeY).abs() <= 2;
      for (var x = 0; x < size; x++) {
        final border = x == 0 || y == 0 || x == size - 1 || y == size - 1;
        pixels[y * size + x] = border ? ((bg + 2) % 4) : (isStripe ? fg : bg);
      }
    }

    // Pack 3-bit codes into bytes (LSB first).
    final bytes = <int>[];
    var bitBuf = 0;
    var bitCount = 0;

    void emitCode(int code) {
      bitBuf |= code << bitCount;
      bitCount += 3;
      while (bitCount >= 8) {
        bytes.add(bitBuf & 0xFF);
        bitBuf >>= 8;
        bitCount -= 8;
      }
    }

    emitCode(4); // Clear code
    var sinceClear = 0;
    for (var i = 0; i < pixels.length; i++) {
      emitCode(pixels[i]);
      sinceClear++;
      if (sinceClear == 2) {
        emitCode(4); // Reset dictionary before bit width grows beyond 3 bits
        sinceClear = 0;
      }
    }
    emitCode(5); // EOI
    if (bitCount > 0) {
      bytes.add(bitBuf & 0xFF);
    }
    return bytes;
  }

  for (var f = 0; f < frames; f++) {
    // Graphic Control Extension
    out.add(<int>[0x21, 0xF9, 0x04, 0x04]);
    writeU16(delayCs);
    out.add(<int>[0x00, 0x00]);

    // Image Descriptor
    out.addByte(0x2C);
    writeU16(0);
    writeU16(0);
    writeU16(size);
    writeU16(size);
    out.addByte(0x00); // No local color table

    // Image Data: LZW minimum code size = 2
    out.addByte(0x02);
    final encoded = encodeSolidAndStripeFrame(f);
    var offset = 0;
    while (offset < encoded.length) {
      final chunk = (encoded.length - offset) > 255
          ? 255
          : (encoded.length - offset);
      out.addByte(chunk);
      out.add(encoded.sublist(offset, offset + chunk));
      offset += chunk;
    }
    out.addByte(0x00); // Block terminator
  }

  // GIF Trailer
  out.addByte(0x3B);
  return out.toBytes();
}

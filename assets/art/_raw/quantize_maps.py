"""Keep authored PNG samples, store them as 8-bit, and shrink GLBs that embed 16-bit maps."""
import json
import os
import struct
import zlib


def _read_chunks(path):
    with open(path, "rb") as handle:
        sig = handle.read(8)
        if sig != b"\x89PNG\r\n\x1a\n":
            raise RuntimeError("not png: %s" % path)
        chunks = []
        while True:
            header = handle.read(8)
            if len(header) < 8:
                break
            length, ctype = struct.unpack(">I4s", header)
            data = handle.read(length)
            handle.read(4)
            chunks.append((ctype, data))
            if ctype == b"IEND":
                break
    return chunks


def _paeth(a, b, c):
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _unfilter(raw, height, stride, bpp):
    rows = []
    prev = bytearray(stride)
    pos = 0
    for _ in range(height):
        ftype = raw[pos]
        pos += 1
        row = bytearray(raw[pos:pos + stride])
        pos += stride
        if ftype == 1:
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + left) & 255
        elif ftype == 2:
            for i in range(stride):
                row[i] = (row[i] + prev[i]) & 255
        elif ftype == 3:
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + ((left + prev[i]) // 2)) & 255
        elif ftype == 4:
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                up = prev[i]
                ul = prev[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + _paeth(left, up, ul)) & 255
        elif ftype != 0:
            raise RuntimeError("bad png filter %d" % ftype)
        rows.append(row)
        prev = row
    return rows


def png_bit_depth(data):
    if len(data) < 25 or data[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    return data[24]


def decode_png(data):
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise RuntimeError("not png")
    pos = 8
    ihdr = None
    idat = bytearray()
    keep = []
    while pos + 8 <= len(data):
        length, ctype = struct.unpack(">I4s", data[pos:pos + 8])
        pos += 8
        chunk = data[pos:pos + length]
        pos += length + 4
        if ctype == b"IHDR":
            ihdr = chunk
        elif ctype == b"IDAT":
            idat.extend(chunk)
        elif ctype in (b"sRGB", b"gAMA", b"cHRM", b"cICP", b"iCCP"):
            keep.append((ctype, chunk))
        elif ctype == b"IEND":
            break
    width, height, bit, color, comp, filt, inter = struct.unpack(">IIBBBBB", ihdr)
    if inter != 0:
        raise RuntimeError("interlaced png")
    channels = {0: 1, 2: 3, 4: 2, 6: 4}[color]
    bpp = channels * (bit // 8)
    stride = width * bpp
    rows = _unfilter(zlib.decompress(bytes(idat)), height, stride, bpp)
    return width, height, bit, color, channels, rows, keep


def _chunk(ctype, data):
    return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", zlib.crc32(ctype + data) & 0xFFFFFFFF)


def encode_png8(width, height, color, rows, keep):
    raw = bytearray()
    for row in rows:
        raw.append(0)
        raw.extend(row)
    out = bytearray(b"\x89PNG\r\n\x1a\n")
    out.extend(_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, color, 0, 0, 0)))
    for ctype, data in keep:
        out.extend(_chunk(ctype, data))
    out.extend(_chunk(b"IDAT", zlib.compress(bytes(raw), 9)))
    out.extend(_chunk(b"IEND", b""))
    return bytes(out)


def quantize_png_bytes(data):
    width, height, bit, color, channels, rows, keep = decode_png(data)
    if bit != 16:
        return data, False
    rows8 = []
    for row in rows:
        out = bytearray()
        for i in range(0, len(row), 2):
            sample = (row[i] << 8) | row[i + 1]
            out.append((sample + 128) // 257)
        rows8.append(out)
    return encode_png8(width, height, color, rows8, keep), True


def quantize_png16_file(path):
    with open(path, "rb") as handle:
        data = handle.read()
    if png_bit_depth(data) != 16:
        return False
    converted, changed = quantize_png_bytes(data)
    if not changed:
        return False
    tmp = path + ".8bit"
    with open(tmp, "wb") as handle:
        handle.write(converted)
    os.replace(tmp, path)
    print("quantized %s %d -> %d" % (path, len(data), len(converted)), flush=True)
    return True


def _align4(n):
    return (n + 3) & ~3


def quantize_glb_png16(path):
    with open(path, "rb") as handle:
        magic, version, length = struct.unpack("<4sII", handle.read(12))
        if magic != b"glTF":
            raise RuntimeError("not a glb: %s" % path)
        json_len, json_type = struct.unpack("<I4s", handle.read(8))
        doc = json.loads(handle.read(json_len).decode("utf-8"))
        bin_len, bin_type = struct.unpack("<I4s", handle.read(8))
        blob = handle.read(bin_len)

    views = doc.get("bufferViews", [])
    replacements = {}
    changed = 0
    saved = 0
    for image in doc.get("images", []):
        view_index = image.get("bufferView")
        if view_index is None:
            continue
        view = views[view_index]
        start = view.get("byteOffset", 0)
        data = blob[start:start + view["byteLength"]]
        if image.get("mimeType") != "image/png" or png_bit_depth(data) != 16:
            continue
        converted, did = quantize_png_bytes(data)
        if did:
            replacements[view_index] = converted
            changed += 1
            saved += len(data) - len(converted)
            print(
                "glb %s %s %d -> %d"
                % (os.path.basename(path), image.get("name", "image"), len(data), len(converted)),
                flush=True,
            )
    if not replacements:
        return False

    new_blob = bytearray()
    for index, view in enumerate(views):
        start = view.get("byteOffset", 0)
        old = blob[start:start + view["byteLength"]]
        data = replacements.get(index, old)
        pad = _align4(len(new_blob)) - len(new_blob)
        new_blob.extend(b"\x00" * pad)
        view["byteOffset"] = len(new_blob)
        view["byteLength"] = len(data)
        new_blob.extend(data)
    pad = _align4(len(new_blob)) - len(new_blob)
    new_blob.extend(b"\x00" * pad)
    if doc.get("buffers"):
        doc["buffers"][0]["byteLength"] = len(new_blob)

    json_bytes = json.dumps(doc, separators=(",", ":")).encode("utf-8")
    json_pad = _align4(len(json_bytes)) - len(json_bytes)
    json_bytes += b" " * json_pad
    total = 12 + 8 + len(json_bytes) + 8 + len(new_blob)
    tmp = path + ".8bit"
    with open(tmp, "wb") as handle:
        handle.write(struct.pack("<4sII", b"glTF", 2, total))
        handle.write(struct.pack("<I4s", len(json_bytes), b"JSON"))
        handle.write(json_bytes)
        handle.write(struct.pack("<I4s", len(new_blob), b"BIN\x00"))
        handle.write(new_blob)
    os.replace(tmp, path)
    print(
        "rewrote %s images %d saved %d new size %d"
        % (path, changed, saved, os.path.getsize(path)),
        flush=True,
    )
    return True

"""Convert Unity 2018.2 YAML mesh vertex channels (14) to the Unity 2017.4 layout (8 + m_CurrentChannels).

2018.2 order: vertex, normal, tangent, color, uv0..uv7
2017.4 order: vertex, normal, color, uv0, uv1, uv2, uv3, tangent
If uv4..uv7 carry data, those bytes are stripped from the vertex streams.
Usage: python -I convert_meshes_2017.py <AssetsDir> [--dry]
"""
import os
import re
import sys

FORMAT_SIZE = {0: 4, 1: 2, 2: 1, 3: 1, 4: 4}
CH_RE = re.compile(
    r"    - stream: (\d+)\n      offset: (\d+)\n      format: (\d+)\n      dimension: (\d+)\n")


def convert(text):
    m = re.search(r"  m_VertexData:\n(    serializedVersion: \d+\n)?    m_VertexCount: (\d+)\n    m_Channels:\n((?:    - stream: \d+\n      offset: \d+\n      format: \d+\n      dimension: \d+\n)+)    m_DataSize: (\d+)\n    _typelessdata: ?([0-9a-f]*)\n", text)
    if not m:
        return None, "nomatch"
    vcount = int(m.group(2))
    chans = [tuple(int(x) for x in c) for c in CH_RE.findall(m.group(3))]
    if len(chans) != 14:
        return None, "channels=%d" % len(chans)
    data = bytes.fromhex(m.group(5))
    datasize = int(m.group(4))

    def size(c):
        return FORMAT_SIZE.get(c[2], 4) * (c[3] & 0xF)

    # Stream strides from all used channels (2018 layout).
    streams = {}
    for c in chans:
        if size(c):
            streams[c[0]] = max(streams.get(c[0], 0), c[1] + size(c))
    extra = [c for c in chans[8:] if size(c)]
    note = ""
    skin = None
    if size(chans[12]) and size(chans[13]):
        # 2019-style skin channels: BlendWeight (float x4), BlendIndices (int32 x4).
        import struct
        starts = {}
        pos = 0
        for s in sorted(streams):
            starts[s] = pos
            pos += streams[s] * vcount
            pos = (pos + 15) & ~15
        w, ix = chans[12], chans[13]
        wd, idim = w[3] & 0xF, ix[3] & 0xF
        skin = []
        for v in range(vcount):
            wo = starts[w[0]] + v * streams[w[0]] + w[1]
            io = starts[ix[0]] + v * streams[ix[0]] + ix[1]
            ws = list(struct.unpack_from("<%df" % wd, data, wo)) + [0.0] * (4 - wd)
            fmt = "<%d%s" % (idim, "I" if ix[2] == 10 else ("i" if ix[2] == 11 else "B"))
            bs = list(struct.unpack_from(fmt, data, io)) + [0] * (4 - idim)
            skin.append((ws, bs))
        note = " skin=%d" % vcount
    if extra:
        # Strip uv4..uv7 bytes: rebuild each stream without those ranges.
        drop = {}
        for c in extra:
            drop.setdefault(c[0], []).append((c[1], c[1] + size(c)))
        # Stream data is laid out stream by stream, each 16-byte aligned (Unity convention).
        chunks = []
        pos = 0
        new_offsets = {}
        for s in sorted(streams):
            stride = streams[s]
            keep = [i for i in range(stride) if not any(a <= i < b for a, b in drop.get(s, []))]
            new_offsets[s] = {oldi: newi for newi, oldi in enumerate(keep)}
            chunk = data[pos:pos + stride * vcount]
            pos += stride * vcount
            pos = (pos + 15) & ~15
            if keep:
                body = bytearray()
                for v in range(vcount):
                    row = chunk[v * stride:(v + 1) * stride]
                    body.extend(bytes(row[i] for i in keep))
                chunks.append(bytes(body))
        out = bytearray()
        for k, ch in enumerate(chunks):
            out.extend(ch)
            if k != len(chunks) - 1:
                while len(out) % 16:
                    out.append(0)
        chans = [c if i >= 8 or not size(c) else (c[0], new_offsets[c[0]][c[1]], c[2], c[3])
                 for i, c in enumerate(chans)]
        data = bytes(out)
        datasize = len(data)
        note += " stripped"

    order = [0, 1, 3, 4, 5, 6, 7, 2]
    new = [chans[i] for i in order]
    mask = 0
    for i, c in enumerate(new):
        if size(c):
            mask |= 1 << i
    lines = []
    if skin is not None:
        if re.search(r"^  m_Skin:", text, re.M):
            return None, "has m_Skin already"
        lines.append("  m_Skin:\n")
        for ws, bs in skin:
            lines.append("  - weight[0]: %r\n    weight[1]: %r\n    weight[2]: %r\n    weight[3]: %r\n"
                         "    boneIndex[0]: %d\n    boneIndex[1]: %d\n    boneIndex[2]: %d\n    boneIndex[3]: %d\n"
                         % (ws[0], ws[1], ws[2], ws[3], bs[0], bs[1], bs[2], bs[3]))
    lines += ["  m_VertexData:\n", "    m_CurrentChannels: %d\n" % mask,
             "    m_VertexCount: %d\n" % vcount, "    m_Channels:\n"]
    for c in new:
        lines.append("    - stream: %d\n      offset: %d\n      format: %d\n      dimension: %d\n" % c)
    lines.append("    m_DataSize: %d\n" % datasize)
    lines.append("    _typelessdata: %s\n" % data.hex())
    return text[:m.start()] + "".join(lines) + text[m.end():], "ok" + note


def main():
    root = sys.argv[1]
    dry = "--dry" in sys.argv
    stats = {}
    for dp, _, fs in os.walk(root):
        for f in fs:
            if not f.endswith(".asset"):
                continue
            p = os.path.join(dp, f)
            with open(p, "r", encoding="utf-8", newline="") as fh:
                raw = fh.read()
            crlf = "\r\n" in raw
            t = raw.replace("\r\n", "\n")
            if "m_VertexData:" not in t:
                continue
            new, status = convert(t)
            stats[status] = stats.get(status, 0) + 1
            if status != "ok" or "--verbose" in sys.argv:
                print(status, p)
            if new and not dry:
                if crlf:
                    new = new.replace("\n", "\r\n")
                with open(p, "w", encoding="utf-8", newline="") as fh:
                    fh.write(new)
    print(stats)


if __name__ == "__main__":
    main()

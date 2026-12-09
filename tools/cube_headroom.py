#!/usr/bin/env python3
"""Rewrite a 3D .cube LUT into a flat/log delivery LUT.

A display-referred LUT has to put black at 0 and white at 1. When that LUT is
applied in an editor, the tone curve is already baked in, so a later exposure
pull has nowhere to go: the top and bottom of the curve are already at the
container's limits. This utility re-encodes the LUT's output into a log or
linear transfer and, with --headroom, leaves a margin at both ends. The result
is intentionally low-contrast: the edit supplies the contrast after grading.

This transforms an existing LUT. It does not sample the Fotufilm engine, and a
.cube is not a Lightroom .xmp profile; Lightroom has no native 3D-LUT slot.
"""

from __future__ import annotations

import argparse
import math
import os
import sys

# ARRI LogC4, from the published specification.
_A = (2.0**18 - 16.0) / 117.45
_B = (1023.0 - 95.0) / 1023.0
_C = 95.0 / 1023.0
_S = (7.0 * math.log(2.0) * 2.0 ** (7.0 - 14.0 * _C / _B)) / (_A * _B)
_T = (2.0 ** (14.0 * (-_C / _B) + 6.0) - 64.0) / _A


def srgb_to_linear(value: float) -> float:
    if value <= 0.04045:
        return value / 12.92
    return ((value + 0.055) / 1.055) ** 2.4


def linear_to_srgb(value: float) -> float:
    value = min(max(value, 0.0), 1.0)
    if value <= 0.0031308:
        return value * 12.92
    return 1.055 * value ** (1.0 / 2.4) - 0.055


def linear_to_logc4(value: float) -> float:
    if value < _T:
        return (value - _T) / _S
    return (math.log2(_A * value + 64.0) - 6.0) / 14.0 * _B + _C


def decode(value: float, encoding: str) -> float:
    if encoding == "srgb":
        return srgb_to_linear(value)
    if encoding == "linear":
        return value
    if encoding == "logc4":
        if value < 0.0:
            return value * _S + _T
        return (2.0 ** (14.0 * (value - _C) / _B + 6.0) - 64.0) / _A
    raise ValueError(f"unknown encoding {encoding}")


def encode(value: float, encoding: str) -> float:
    if encoding == "srgb":
        return linear_to_srgb(value)
    if encoding == "linear":
        return value
    if encoding == "logc4":
        return linear_to_logc4(value)
    if encoding == "flat":
        return value
    raise ValueError(f"unknown encoding {encoding}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", help="input .cube")
    parser.add_argument("output", help="output .cube")
    parser.add_argument("--source-encoding", choices=("srgb", "linear", "logc4"),
                        default="srgb", help="encoding of the source LUT's output")
    parser.add_argument("--target", choices=("srgb", "linear", "logc4", "flat"),
                        default="logc4", help="encoding of the rewritten output")
    parser.add_argument("--headroom", type=float, default=0.0,
                        help="map [0,1] output to [headroom, 1-headroom], e.g. 0.2")
    parser.add_argument("--title", help="TITLE line; defaults to the output file name")
    args = parser.parse_args()

    if not 0.0 <= args.headroom < 0.5:
        parser.error("--headroom must be in [0, 0.5)")

    size = None
    domain_min = (0.0, 0.0, 0.0)
    domain_max = (1.0, 1.0, 1.0)
    values: list[tuple[float, float, float]] = []
    with open(args.source, "r", encoding="utf-8") as handle:
        for line in handle:
            line = line.split("#", 1)[0].strip()
            if not line:
                continue
            if line.startswith("TITLE"):
                continue
            if line.startswith("LUT_3D_SIZE"):
                size = int(line.split()[-1])
                continue
            if line.startswith("LUT_1D_SIZE"):
                parser.error("1D LUTs have no three-channel output to re-encode")
            if line.startswith("DOMAIN_MIN"):
                domain_min = tuple(float(v) for v in line.split()[1:])
                continue
            if line.startswith("DOMAIN_MAX"):
                domain_max = tuple(float(v) for v in line.split()[1:])
                continue
            values.append(tuple(float(v) for v in line.split()))

    if size is None or size < 2:
        parser.error("missing or invalid LUT_3D_SIZE")
    if len(values) != size**3:
        parser.error(f"expected {size ** 3} entries, found {len(values)}")

    low, high = args.headroom, 1.0 - args.headroom
    if args.target == "flat":
        black, white = 0.0, 1.0
    else:
        black, white = encode(0.0, args.target), encode(1.0, args.target)
    rewritten = []
    for entry in values:
        rgb = []
        for component in entry:
            if args.target == "flat":
                normalized = component
            else:
                linear = decode(component, args.source_encoding)
                normalized = (encode(linear, args.target) - black) / (white - black)
            rgb.append(min(max(low + (high - low) * normalized, 0.0), 1.0))
        rewritten.append(tuple(rgb))

    title = args.title or os.path.basename(args.output)
    with open(args.output, "w", encoding="utf-8") as handle:
        handle.write(f'TITLE "{title}"\n')
        handle.write(f"LUT_3D_SIZE {size}\n")
        handle.write("DOMAIN_MIN {:.6f} {:.6f} {:.6f}\n".format(*domain_min))
        handle.write("DOMAIN_MAX {:.6f} {:.6f} {:.6f}\n".format(*domain_max))
        for r, g, b in rewritten:
            handle.write(f"{r:.6f} {g:.6f} {b:.6f}\n")

    print(f"{args.output}: {size}^3, {args.source_encoding} -> {args.target}, "
          f"headroom {args.headroom:.3f}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

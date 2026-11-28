#!/usr/bin/env python3
"""Render the production Ad icon and compare it with the user's reference.

The player tap/seek E2E cannot distinguish merged arrowhead barbs: both images
still swap and seek correctly. This focused artifact check compiles the actual
ImageFunctions.m against UIKit and inspects its PNGs, without copying its drawing.
Failure modes: an open/vertical head replaces the filled diagonal reference,
the curve or lettering changes, the image clips, or small sizes lose detail.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
DRIVER = r'''
#import <UIKit/UIKit.h>
#import "ImageFunctions.h"
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *directory = [NSString stringWithUTF8String:argv[1]];
        for (NSNumber *size in @[@24, @40.8, @80, @160]) {
            UIImage *glyph = ICSkipToNextChapterImage(size.doubleValue);
            NSString *name = [NSString stringWithFormat:@"ad-%@.png", size];
            if (![UIImagePNGRepresentation(glyph) writeToFile:[directory stringByAppendingPathComponent:name] atomically:YES]) return 1;
            {
                UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
                format.opaque = YES;
                UIImage *preview = [[[UIGraphicsImageRenderer alloc] initWithSize:glyph.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
                    [UIColor.whiteColor setFill];
                    UIRectFill((CGRect){CGPointZero, glyph.size});
                    [[glyph imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] drawAtPoint:CGPointZero];
                }];
                NSString *previewName = [NSString stringWithFormat:@"preview-%@.png", size];
                [UIImagePNGRepresentation(preview) writeToFile:[directory stringByAppendingPathComponent:previewName] atomically:YES];
            }
        }
    }
    return 0;
}
'''


def component_count(mask):
    pending = {(x, y) for y in range(mask.height) for x in range(mask.width) if mask.getpixel((x, y)) > 127}
    count = 0
    while pending:
        start = pending.pop()
        shape, stack = {start}, [start]
        while stack:
            x, y = stack.pop()
            for point in ((x-1, y), (x+1, y), (x, y-1), (x, y+1)):
                if point in pending:
                    pending.remove(point)
                    shape.add(point)
                    stack.append(point)
        if len(shape) > 4:
            count += 1
    return count


def inspect(path):
    image = Image.open(path).convert('RGBA')
    w, h = image.size
    alpha = image.getchannel('A')
    actual_box = alpha.point(lambda p: 255 if p > 127 else 0).getbbox()
    reference = Image.open(ROOT / 'Tools/fixtures/ad_skip_icon_reference.png').convert('L')
    actual = alpha.crop(actual_box)
    expected = reference.resize(actual.size, Image.Resampling.LANCZOS)
    pairs = list(zip(actual.getdata(), expected.getdata()))
    similarity = sum(min(a, b) for a, b in pairs) / sum(max(a, b) for a, b in pairs)
    actual_components, expected_components = component_count(actual), component_count(expected)
    checks = dict(
        reference_shape_separation=actual_components == expected_components and actual_components >= 2,
        matches_supplied_reference=similarity >= (.88 if w < 80 else .92 if w < 160 else .95),
        reference_aspect_ratio=abs(actual.width / actual.height - reference.width / reference.height) < .06,
        artwork_not_clipped=actual_box[0] > 0 and actual_box[1] > 0 and actual_box[2] < w and actual_box[3] < h,
    )
    return dict(checks=checks, pixels=[w, h], bounds=actual_box, referenceSimilarity=similarity,
                actualComponents=actual_components, referenceComponents=expected_components)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--evidence', required=True, type=Path)
    args = parser.parse_args()
    out = args.evidence.resolve()
    out.mkdir(parents=True, exist_ok=True)

    def run(command):
        result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        with (out / 'commands.log').open('a') as log:
            log.write(shlex.join(map(str, command)) + '\n' + result.stdout + '\n')
        if result.returncode:
            raise RuntimeError(result.stdout)
        return result.stdout.strip()

    sdk = run(['xcrun', '--sdk', 'macosx', '--show-sdk-path'])
    with tempfile.TemporaryDirectory(prefix='ad-icon-') as temporary:
        source, executable = Path(temporary) / 'Render.m', Path(temporary) / 'render'
        source.write_text(DRIVER)
        run(['xcrun', 'clang', '-fobjc-arc', '-target', 'arm64-apple-ios17.0-macabi', '-isysroot', sdk,
             '-iframework', sdk + '/System/iOSSupport/System/Library/Frameworks', '-include', 'UIKit/UIKit.h',
             '-Dmax=fmax', '-Dmin=fmin', '-I', str(ROOT / 'Classes'), '-framework', 'UIKit',
             '-framework', 'CoreText', '-framework', 'CoreGraphics', '-framework', 'Foundation',
             str(ROOT / 'Classes/ImageFunctions.m'), str(source), '-o', str(executable)])
        run([str(executable), str(out)])
    observed = {path.name: inspect(path) for path in sorted(out.glob('ad-*.png'))}
    (out / 'environment.json').write_text(json.dumps(dict(
        command=shlex.join([sys.executable, *sys.argv]), sdk=sdk,
        sourceSHA256={str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in [
            ROOT / 'Classes/ImageFunctions.m', ROOT / 'Classes/ICAdSkipIconPath.h', ROOT / 'Tools/fixtures/ad_skip_icon_reference.png']},
        inputs=[24, 40.8, 80, 160], expected='Faithful to the supplied reference: smooth curve, filled diagonal arrowhead and bold Ad; no clipping or touching shapes.',
        scope='Production UIKit drawing artifact; this is not a playback E2E test.'), indent=2))
    (out / 'checks.json').write_text(json.dumps(observed, indent=2))
    failures = [f'{name}: {key}' for name, state in observed.items() for key, passed in state['checks'].items() if not passed]
    print(json.dumps(dict(passed=not failures, failures=failures)), flush=True)
    return bool(failures)


if __name__ == '__main__':
    sys.exit(main())

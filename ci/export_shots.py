'''Copy named XCTest PNG attachments while keeping all other exported diagnostics.'''
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess

PAID = r'paid-\d{2}-[a-z-]+'
STORE = r'store-(?:zh-Hans|zh-Hant|en|ja)-\d{2}-[a-z-]+'
SHOT = re.compile(rf'^({STORE}|{PAID})(?=[_.]|$)')
ROOT = Path(__file__).resolve().parents[1]
LANGS = ('en', 'zh-Hans', 'zh-Hant', 'ja')
STORE_PAGES = ('01-home', '02-log', '03-shop', '04-resale', '05-records')
STATES = ('normal', 'today', 'overdue', 'clear', 'garage', 'manual', 'multi')


def expected_names():
    store = {f'store-{lang}-{page}' for lang in LANGS for page in STORE_PAGES}
    paid = {f'paid-{index:02}-state-{state}' for index, state in enumerate(STATES, 2)}
    return store | paid | {'paid-01-paywall'}


def export_named(folder):
    manifest_path = folder / 'manifest.json'
    if not manifest_path.is_file():
        return set()
    manifest = json.loads(manifest_path.read_text(encoding='utf-8'))
    names = set()
    for test in manifest:
        for attachment in test.get('attachments', []):
            match = SHOT.match(attachment.get('suggestedHumanReadableName', ''))
            source = folder / attachment['exportedFileName']
            if not match or source.suffix.lower() != '.png' or not source.is_file():
                continue
            name = match[1]
            target = folder / (name + '.png')
            if source.resolve() != target.resolve():
                shutil.copy2(source, target)
            names.add(name)
    return names


def stage_review(folder, store_metadata):
    source = folder / 'paid-01-paywall.png'
    manifest = store_metadata / 'listing.json'
    if not manifest.is_file() or not source.is_file():
        return
    listing = json.loads(manifest.read_text(encoding='utf-8'))
    target = (store_metadata / listing['iaps'][0]['reviewScreenshot']).resolve()
    if not target.is_relative_to(store_metadata.resolve()):
        raise ValueError('Invalid IAP review screenshot path')
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, target)


def main():
    arguments = argparse.ArgumentParser()
    arguments.add_argument('result')
    arguments.add_argument('output', type=Path)
    arguments.add_argument('--require-complete', action='store_true')
    opts = arguments.parse_args()
    folder = opts.output
    folder.mkdir(parents=True, exist_ok=True)
    subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', opts.result,
                    '--output-path', str(folder)], check=True)
    names = export_named(folder)
    missing = expected_names() - names
    if opts.require_complete and missing:
        raise SystemExit('Missing screenshots: ' + ', '.join(sorted(missing)))
    if not names:
        raise SystemExit('No named XCTest screenshots were exported')
    stage_review(folder, ROOT / '\u4e0a\u67b6\u8d44\u6599')
    print(f'Exported {len(names)} named screenshots to {folder}')


if __name__ == '__main__':
    main()

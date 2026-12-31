"""Refresh the checked-in catalog. Run with uv run --with pycountry python scripts/languages.py.
Only this maintainer tool needs the repository indices. The app uses pinned revisions.
"""
import json
import re
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

import pycountry

ASR = '0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239'
ENGINE = 'c2e03f26442ab2e4b9e14c3919a85eede2f86d84'
HUB = 'https://huggingface.co/'
FILES = {'config.json', 'model.bin', 'shared_vocabulary.json', 'source.spm', 'target.spm'}


def fetch(url, headers=None):
    flags = ['-D', str(headers)] if headers else []
    return subprocess.check_output(['curl', '-fsSL', '--retry', '3', *flags, url]).decode()


def translations():
    url = HUB + 'api/models?author=manancode&search=ctranslate2-android&limit=1000&full=true'
    with TemporaryDirectory() as directory:
        headers = Path(directory) / 'headers'
        while url:
            yield from json.loads(fetch(url, headers))
            link = re.search(r'^link: <(https://huggingface.co/[^>]+)>; rel="next"', headers.read_text(), re.I | re.M)
            url = link and link[1]


def language(code):
    return pycountry.languages.get(**{'alpha_2' if len(code) == 2 else 'alpha_3': code})


def display(code):
    names = {'or': 'Odia', 'zh': 'Chinese', 'el': 'Greek', 'ms': 'Malay', 'fa': 'Persian',
             'yue': 'Cantonese', 'az': 'Azerbaijani', 'ku': 'Kurdish', 'sr': 'Serbian',
             'no': 'Norwegian', 'sq': 'Albanian', 'hy': 'Armenian', 'ro': 'Romanian',
             'pa': 'Punjabi', 'zh-Hans': 'Chinese (Simplified)', 'zh-Hant': 'Chinese (Traditional)',
             'ar-Levantine': 'Arabic (Levantine)', 'ar-Gulf': 'Arabic (Gulf)',
             'sr_latn': 'Serbian (Latin)', 'uz-Latin-Russian': 'Uzbek (Mixed)',
             'ku-Kurmanji': 'Kurdish (Kurmanji)', 'ku-Sorani': 'Kurdish (Sorani)',
             'no-Bokmål': 'Norwegian Bokmål', 'no-Nynorsk': 'Norwegian Nynorsk'}
    names.update({'ia': 'Interlingua', 'ang': 'Old English', 'run': 'Rundi (run)', 'la-Latn': 'Latin',
                  'sa-Deva': 'Sanskrit (Devanagari)', 'sw': 'Swahili', 'ky': 'Kyrgyz'})
    if code in names:
        return names[code]
    if '-' in code:
        base, suffix = code.split('-', 1)
        if suffix in ('Hans', 'Hant'):
            return display(base) + (' (Simplified)' if suffix == 'Hans' else ' (Traditional)')
        variant = pycountry.countries.get(alpha_2=suffix) if len(suffix) == 2 else pycountry.scripts.get(alpha_4=suffix)
        return f'{display(base)} ({variant.name})'
    return language(code).name.split(',')[0]


def main():
    tiny = json.loads(fetch(HUB + 'api/models/TelegramMessenger/TinyASR/revision/' + ASR + '?blobs=true'))
    files = {item['rfilename']: item['lfs'] for item in tiny['siblings'] if item['rfilename'].endswith(('.tzf.gz', '.onnx.gz', '.bin.gz'))}
    web = fetch(f'https://raw.githubusercontent.com/dkaraush/tinyasr/{ENGINE}/web/index.html')
    packs, sources = {}, {}
    for pack, languages in re.findall(r'file: "([^.]+).tzf".*?langs: (\[.*?\])', web):
        meta = files['models/' + pack + '.tzf.gz']
        packs[pack] = [meta['size'], meta['sha256']]
        for code in json.loads(languages):
            sources[code] = [display(code), pack, re.split('[-_]', code)[0]]
    assert len(sources) == 94 and len(packs) == 37  # dedicated Persian and Bengali packs
    inputs = {item[2] for item in sources.values()}
    models, targets, tokens = {}, {}, {}
    for repo in translations():
        pair = repo['id'].removeprefix('manancode/opus-mt-').removesuffix('-ctranslate2-android')
        if not FILES <= {f['rfilename'] for f in repo['siblings']}:
            continue
        if pair not in ('mul-en', 'en-mul'):
            if not re.fullmatch('[a-z]{2,3}-[a-z]{2,3}', pair):
                continue
            src, dst = pair.split('-')
            if src not in inputs or src == dst or not language(dst):
                continue  # omit language families, which require a specific target token
            targets[dst] = display(dst)
        models[pair] = repo['sha']
    # Korean has a separate TC-Big conversion. The multilingual decoder lacks a Korean tag.
    models['en-ko'] = '575dfd05aac17dd9a3983b22cd7483a151ee11b1'
    targets['ko'] = 'Korean'
    vocab = json.loads(fetch(HUB + 'manancode/opus-mt-en-mul-ctranslate2-android/resolve/' +
                             models['en-mul'] + '/shared_vocabulary.json'))
    for token in vocab:
        if not token.startswith('>>') or not token.endswith('<<'):
            continue
        iso, _, script = token[2:-2].partition('_')
        lang = language(iso)
        code = getattr(lang, 'alpha_2', iso) + ('-' + script if script else '')
        code = {'pes': 'fa', 'zlm-Latn': 'ms-Latn'}.get(code, code)
        tokens[code] = token
        targets[code] = display(code)
    detectors = {}
    for name in ('silero_vad.onnx', 'tinylid.bin'):
        meta = files['models/' + name + '.gz']
        detectors[name] = [meta['size'], meta['sha256']]
    catalog = dict(asr=ASR, detectors=detectors, packs=packs, sources=sources, targets=targets, tokens=tokens, models=models)
    assert all(code in targets or any(t.startswith(code+"-") for t in targets) for code in inputs)
    print(len(sources), 'speech choices,', len(targets), 'targets,', len(models), 'OPUS packs')
    Path('assets/languages.json').write_text(json.dumps(catalog, ensure_ascii=False, sort_keys=True, indent=2)+'\n')


if __name__ == '__main__':
    main()

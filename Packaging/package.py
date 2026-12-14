#!/usr/bin/env python3
"""Build isolated Mac candidates, or prepare and release a tested notarized bundle.
No command writes to the running Development app or an Applications directory.
"""
from __future__ import annotations
import argparse
import hashlib
import html
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
APP_NAME = 'Clicktern.app'
BUNDLE_ID = 'dev.samuel.realitycoach'
PILOT_SCRIPTS = ROOT/'Packaging/PilotInstallerScripts'
PILOT_COURSE_DIR = ROOT/'CourseLab/workbuddy/explore'
PILOT_COURSES = (
    'workbuddy-basics',
    'workbuddy-assistants',
    'workbuddy-tools',
    'workbuddy-schedules-library',
    'workbuddy-discover',
)
SCRATCH = Path.home() / 'Library/Application Support/RealityCoach/Packaging'
CHECKS = ('freshInstallAndPermission', 'nineStepCourse', 'manualContinueAndResume',
          'windowMoveResizeMinimize', 'supportedOSAndDisplay', 'sameIdentityUpgrade', 'beginnerCanFinish')


def run(args, **kwargs):
    result = subprocess.run([str(v) for v in args], check=True, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, **kwargs)
    return result.stdout.strip()


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def bundle_digest(app):
    h = hashlib.sha256()
    for p in sorted(Path(app).rglob('*')):
        if p.is_file():
            h.update(p.relative_to(app).as_posix().encode()); h.update(b'\0')
            h.update(p.read_bytes()); h.update(b'\0')
    return h.hexdigest()


def source_digest(pilot=False):
    h = hashlib.sha256()
    files = [p for base in ('Sources', 'Courses', 'Packaging') for p in (ROOT/base).rglob('*')
             if p.is_file() and '__pycache__' not in p.parts and p.suffix != '.md']
    if pilot:
        files.extend(PILOT_COURSE_DIR/f'{name}.json' for name in PILOT_COURSES)
    for p in sorted(files):
        h.update(p.relative_to(ROOT).as_posix().encode()); h.update(p.read_bytes())
    return h.hexdigest()


def config(path=None):
    data = json.loads(Path(path or ROOT/'Packaging/product.json').read_text())
    if not re.fullmatch(r'\d+\.\d+\.\d+', data['version']) or not str(data['build']).isdigit():
        raise ValueError('版本号无效。')
    if data['architectures'] != ['arm64'] or data['courseIDs'] != ['workbuddy-first-task']:
        raise ValueError('本轮仅发行 Apple 芯片 Mac 的第一课。')
    if data['minimumMacOS'] != '14.0':
        raise ValueError('最低系统版本必须与编译目标一致。')
    for versions in (data['testedWorkBuddyVersions'], data.get('pilotWorkBuddyVersions', [])):
        if not isinstance(versions, list) or not all(isinstance(v, str) and v.strip() for v in versions):
            raise ValueError('WorkBuddy 实测版本记录应为版本号列表。')
    if data.get('supportURL'):
        link = urlsplit(data['supportURL'])
        if not ((link.scheme == 'https' and link.hostname) or (link.scheme == 'mailto' and '@' in link.path)):
            raise ValueError('项目反馈链接必须是有效 HTTPS 地址或 mailto 邮箱。')
    return data


def release_blockers(data, identity, profile):
    issues = []
    if not data.get('publisher', '').strip(): issues.append('缺少维护者名称')
    support = urlsplit(data.get('supportURL', ''))
    if not ((support.scheme == 'https' and support.hostname) or
            (support.scheme == 'mailto' and '@' in support.path)):
        issues.append('缺少有效的项目反馈邮箱或 HTTPS 链接')
    if not identity or not identity.startswith('Developer ID Application:'):
        issues.append('缺少 Developer ID Application 正式签名身份')
    if not profile: issues.append('缺少本机钥匙串中的 Apple 公证凭据名称')
    return issues


def acceptance_errors(record, app_hash):
    issues = []
    if record.get('appSHA256') != app_hash: issues.append('验收记录不属于这个应用包')
    if not record.get('testedBy', '').strip() or not record.get('testedAt', '').strip():
        issues.append('缺少测试人或测试日期')
    for name in CHECKS:
        if record.get('checks', {}).get(name) is not True: issues.append('尚未实测：'+name)
    return issues


def render_help(data, channel, target):
    target.mkdir(parents=True, exist_ok=True)
    support = data.get('supportURL', '')
    replacements = {
        '{{PRODUCT}}': html.escape(data['productName']), '{{VERSION}}': html.escape(data['version']),
        '{{TESTED_VERSIONS}}': html.escape('、'.join(data['testedWorkBuddyVersions']) or '暂无'),
        '{{PUBLISHER}}': html.escape(data.get('publisher') or 'Clicktern 开源社区'),
        '{{SUPPORT}}': ('<a href="'+html.escape(support, quote=True)+'">'+html.escape(support)+'</a>') if support else '<a href="https://github.com/Simon-byte-png/clicktern/issues">GitHub Issues</a>',
        '{{STATUS}}': '本包为 MIT 开源版本，免费提供，不含任何收费或订阅。' if channel == 'release' else '本地社区预览构建：尚未经过 Apple 公证，仅供本地构建与测试使用。'
    }
    for p in (ROOT/'Packaging/Help').glob('*.html'):
        override = ROOT/'Packaging/Pilot'/p.name
        text = (override if channel == 'pilot' and override.is_file() else p).read_text()
        for key, value in replacements.items(): text = text.replace(key, value)
        (target/p.name).write_text(text)


def build(data, channel, identity, *, scratch=SCRATCH):
    scratch.mkdir(parents=True, exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix='build-', dir=scratch))
    pilot = channel == 'pilot'
    app = folder/APP_NAME
    resources = app/'Contents/Resources'
    macos = app/'Contents/MacOS'
    macos.mkdir(parents=True); resources.mkdir()
    print('编译独立候选程序；现有安装不变。', flush=True)
    run(['xcrun', 'swiftc', '-swift-version', '5', '-O', '-parse-as-library', '-target', 'arm64-apple-macos14.0',
         *sorted((ROOT/'Sources').glob('*.swift')), '-o', macos/'LibreOfficeCoach',
         '-framework', 'AppKit', '-framework', 'SwiftUI', '-framework', 'ApplicationServices',
         '-framework', 'ScreenCaptureKit', '-framework', 'Vision'])
    courses = resources/'Courses'; courses.mkdir()
    source = PILOT_COURSE_DIR if pilot else ROOT/'Courses'
    for name in data['courseIDs']:
        shutil.copyfile(source/f'{name}.json', courses/f'{name}.json')
    product = dict(data, channel=channel)
    (resources/'Product.json').write_text(json.dumps(product, ensure_ascii=False, indent=2)+'\n')
    render_help(product, channel, resources/'Help')
    iconset = folder/'AppIcon.iconset'
    run(['xcrun', 'swift', ROOT/'Packaging/make-icon.swift', iconset])
    run(['iconutil', '-c', 'icns', iconset, '-o', resources/'AppIcon.icns'])
    info = dict(CFBundleIdentifier=BUNDLE_ID+'.pilot' if pilot else BUNDLE_ID,
                CFBundleName=app.stem, CFBundleDisplayName=app.stem,
                CFBundleExecutable='LibreOfficeCoach', CFBundlePackageType='APPL', CFBundleIconFile='AppIcon',
                CFBundleShortVersionString=data['version'], CFBundleVersion=data['build'],
                LSMinimumSystemVersion=data['minimumMacOS'], LSArchitecturePriority=['arm64'],
                LSRequiresNativeExecution=True, NSHighResolutionCapable=True, CoachAllowLocalCourses=False)
    with (app/'Contents/Info.plist').open('wb') as f: plistlib.dump(info, f)
    # Strip only FinderInfo generated by file providers, never quarantine or other protections.
    subprocess.run(['xattr', '-dr', 'com.apple.FinderInfo', str(app)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    cmd = ['codesign', '--force', '--options', 'runtime', '--sign', identity or '-']
    if identity: cmd.append('--timestamp')
    run([*cmd, app]); run(['codesign', '--verify', '--deep', '--strict', app])
    assert run(['lipo', '-archs', macos/'LibreOfficeCoach']) == 'arm64'
    print('已生成：'+str(app), flush=True)
    return app


def make_pilot(data, output):
    """Package the five WorkBuddy lessons without installing the app."""
    installer_output = output.parent/f'安装 Clicktern-{data["version"]}.pkg'
    handoff = [output, installer_output, output.with_suffix('.manifest.json'), output.with_suffix('.sha256')]
    if output.suffix != '.zip' or any(os.path.lexists(path) for path in handoff):
        raise ValueError('输出目录已有同名安装包或分享文件，请选择新目录。')
    # Version records for the earlier conversation courses do not certify these lessons.
    data = dict(data, channel='pilot', courseIDs=list(PILOT_COURSES), testedWorkBuddyVersions=[], pilotWorkBuddyVersions=[])
    source_hash = source_digest(pilot=True)
    output.parent.mkdir(parents=True, exist_ok=True)
    # Keep compiler and pkgbuild payloads outside the repository and remove each
    # duplicate .app as soon as this invocation finishes, including on failure.
    with tempfile.TemporaryDirectory(prefix='clicktern-package-') as scratch, tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        app = build(data, 'pilot', None, scratch=Path(scratch))
        folder = Path(tmp)
        installer = folder/'安装 Clicktern.pkg'
        make_pkg(app, data, 'pilot', installer, scratch=Path(scratch))
        readme = ROOT/'Packaging/Pilot/先读我.txt'
        archive = folder/'pilot.zip'
        with zipfile.ZipFile(archive, 'w', compression=zipfile.ZIP_DEFLATED) as zipped:
            for entry in (installer, readme):
                zipped.write(entry, entry.name)
        unpacked = folder/'unpacked'
        run(['ditto', '-x', '-k', archive, unpacked])
        if {p.name for p in unpacked.iterdir()} != {installer.name, readme.name}:
            raise ValueError('分享包应仅含安装向导和说明。')
        if digest(unpacked/installer.name) != digest(installer) or digest(unpacked/readme.name) != digest(readme):
            raise ValueError('解压内容与原件不一致。')
        installer_hash = digest(installer)
        if source_digest(pilot=True) != source_hash:
            raise ValueError('打包时源码或课程有更新，请用最新版本重新构建。')
        manifest = dict(product=data['productName'], version=data['version'], build=data['build'], format='zip',
                        channel='pilot', releaseReady=False, sha256=digest(archive), appSHA256=bundle_digest(app),
                        sourceSHA256=source_hash, installerSHA256=installer_hash, installer=installer_output.name,
                        app=APP_NAME, bundleID=BUNDLE_ID+'.pilot', packageID=BUNDLE_ID+'.pilot.course',
                        architectures=data['architectures'], courseIDs=data['courseIDs'])
        manifest_file = folder/'manifest.json'
        manifest_file.write_text(json.dumps(manifest, ensure_ascii=False, indent=2)+'\n')
        checksum_file = folder/'sha256'
        checksum_file.write_text(manifest['sha256']+'  '+output.name+'\n')
        # Stage complete files and use exclusive links. Leave existing artifacts alone on a concurrent retry.
        published = []
        try:
            for source, destination in ((installer, installer_output), (manifest_file, output.with_suffix('.manifest.json')),
                                        (checksum_file, output.with_suffix('.sha256')), (archive, output)):
                os.link(source, destination)
                published.append(destination)
        except OSError:
            for destination in published:
                destination.unlink()
            raise
    print('五课安装包已解压核对，尚未经过 Apple 公证：'+str(output))


def notarize(path, profile, log_dir):
    print('提交 Apple 安全检查：'+path.name, flush=True)
    report = json.loads(run(['xcrun', 'notarytool', 'submit', path, '--keychain-profile', profile,
                            '--wait', '--output-format', 'json']))
    (log_dir/(path.stem+'-notary.json')).write_text(json.dumps(report, indent=2))
    if report.get('status') != 'Accepted':
        raise ValueError('Apple 未接受此包；查看本机公证记录，不能发布。')
    return report['id']


def make_dmg(app, data, channel, output, identity=None):
    if output.exists(): raise ValueError('输出已存在，为避免覆盖请使用新的输出路径。')
    folder = Path(tempfile.mkdtemp(prefix='image-', dir=SCRATCH))
    stage = folder/'contents'; stage.mkdir()
    run(['ditto', app, stage/APP_NAME])
    (stage/'Applications').symlink_to('/Applications')
    for p in (app/'Contents/Resources/Help').glob('*.html'): shutil.copy2(p, stage)
    if channel != 'release':
        (stage/'社区构建说明.txt').write_text('此镜像为开源项目本地预览构建，尚未经过 Developer ID 签名与 Apple 公证。\n')
    output.parent.mkdir(parents=True, exist_ok=True)
    label = 'Clicktern WorkBuddy' if channel == 'release' else 'Clicktern 本地构建'
    run(['hdiutil', 'create', '-volname', label, '-srcfolder', stage, '-format', 'UDZO', output])
    run(['hdiutil', 'verify', output])
    if identity: run(['codesign', '--force', '--timestamp', '--sign', identity, output])
    # Inspect a read-only mount, without opening Finder or launching the app.
    mount = folder/'mount'; mount.mkdir()
    run(['hdiutil', 'attach', '-readonly', '-nobrowse', '-mountpoint', mount, output])
    try:
        mounted = mount/APP_NAME
        run(['codesign', '--verify', '--deep', '--strict', mounted])
        if bundle_digest(mounted) != bundle_digest(app): raise ValueError('镜像内应用与原包不一致。')
        if not (mount/'Applications').is_symlink(): raise ValueError('缺少拖拽安装入口。')
        if set(p.stem for p in (mounted/'Contents/Resources/Courses').glob('*.json')) != set(data['courseIDs']):
            raise ValueError('安装包课程清单不一致。')
    finally: run(['hdiutil', 'detach', mount])
    return output


def installer_blockers(identity):
    return [] if identity and identity.startswith('Developer ID Installer:') else ['缺少安装向导签名证书（Developer ID Installer）']


def make_pkg(app, data, channel, output, identity=None, *, scratch=SCRATCH):
    """Build an Installer wizard and inspect its contents without installing it."""
    if output.exists(): raise ValueError('输出已存在，为避免覆盖请使用新的输出路径。')
    scratch.mkdir(parents=True, exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix='installer-', dir=scratch))
    payload = folder/'payload'; payload.mkdir()
    pilot = channel == 'pilot'
    app_id = BUNDLE_ID+'.pilot' if pilot else BUNDLE_ID
    app_name = APP_NAME
    package_id = app_id+'.course'
    run(['ditto', app, payload/app_name])
    components = folder/'components.plist'
    run(['pkgbuild', '--analyze', '--root', payload, components])
    with components.open('rb') as f: bundles = plistlib.load(f)
    for bundle in bundles:
        bundle.update(BundleIsRelocatable=False, BundleIsVersionChecked=True,
                      BundleHasStrictIdentifier=True, BundleOverwriteAction='upgrade')
    with components.open('wb') as f: plistlib.dump(bundles, f)
    component = folder/'Course.pkg'
    run(['pkgbuild', '--root', payload, '--component-plist', components,
         '--identifier', package_id, '--version', data['version'],
         '--install-location', '/Applications', *(['--scripts', PILOT_SCRIPTS] if pilot else []), component])
    distribution = folder/'Distribution.xml'
    run(['productbuild', '--synthesize', '--package', component, distribution])
    tree = ET.parse(distribution); root = tree.getroot()
    ET.SubElement(root, 'title').text = f'Clicktern {data["version"]} · WorkBuddy 五门实操课（开源版）' if pilot else data['productName'] + (' · 本地构建' if channel != 'release' else '')
    options = root.find('options')
    if options is None: options=ET.SubElement(root, 'options')
    options.attrib.update(customize='never', hostArchitectures='arm64', **{'require-scripts':'false'})
    ET.SubElement(root, 'domains', enable_anywhere='false', enable_currentUserHome='false', enable_localSystem='true')
    volume=ET.SubElement(root, 'volume-check')
    versions=ET.SubElement(volume, 'allowed-os-versions')
    ET.SubElement(versions, 'os-version', min=data['minimumMacOS'])
    close=ET.SubElement(ET.SubElement(root, 'pkg-ref', id=package_id), 'must-close')
    ET.SubElement(close, 'app', id=app_id)
    resources=folder/'resources';resources.mkdir()
    name = Path(app_name).stem
    warning = '开源版本（MIT License），与腾讯、WorkBuddy 官方无隶属关系。此安装包尚未经 Apple 公证。' if pilot else ('此安装包尚未经 Apple 公证。' if channel != 'release' else '独立课程产品，非 WorkBuddy 官方出品。')
    intro = '内含五门课：基础操作、助理、专家与技能及连接器、定时任务与资料库、发现与应用。' if pilot else '内含会议纪要入门课。'
    style = '<html lang="zh-CN"><meta charset="utf-8"><body style="font:16px -apple-system;padding:16px">'
    (resources/'welcome.html').write_text(
        style+f'<h2>安装 {name}</h2><p>{intro}</p>'
        +f'<p>需要 Apple 芯片 Mac（macOS {data["minimumMacOS"]} 或以上）和自己的 WorkBuddy 账号。</p>'
        +f'<p>{warning}</p></body></html>')
    (resources/'conclusion.html').write_text(
        style+f'<h2>打开 {name}</h2><p>到“应用程序”打开“{name}”，按首页提示开启辅助功能，再选课开始。</p>'
        +'<p>练习进度保存在本机，新课程有各自的进度。</p></body></html>')
    ET.SubElement(root, 'welcome', file='welcome.html', **{'mime-type':'text/html'})
    ET.SubElement(root, 'conclusion', file='conclusion.html', **{'mime-type':'text/html'})
    tree.write(distribution, encoding='utf-8', xml_declaration=True)
    output.parent.mkdir(parents=True, exist_ok=True)
    cmd=['productbuild', '--distribution', distribution, '--resources', resources, '--package-path', folder]
    if identity: cmd += ['--sign', identity, '--timestamp']
    run([*cmd, output])
    expanded=folder/'expanded'
    run(['pkgutil', '--expand-full', output, expanded])
    apps=list(expanded.rglob('*.app'))
    if len(apps)!=1 or apps[0].name != app_name or bundle_digest(apps[0])!=bundle_digest(app):
        raise ValueError('安装包内容与已检查应用不一致。')
    script_dirs = list(expanded.rglob('Scripts'))
    if pilot:
        if (len(script_dirs) != 1 or {p.name for p in script_dirs[0].iterdir()} != {'preinstall'}
                or digest(script_dirs[0]/'preinstall') != digest(PILOT_SCRIPTS/'preinstall')):
            raise ValueError('五课包只应包含已核对的旧应用改名脚本。')
    elif script_dirs:
        raise ValueError('首课包不应包含安装脚本。')
    info=list(expanded.rglob('PackageInfo'))
    if len(info)!=1:
        raise ValueError('安装包应只含一个安装组件。')
    component_info = ET.parse(info[0]).getroot()
    if component_info.get('install-location') != '/Applications' or component_info.get('identifier') != package_id:
        raise ValueError('安装目录或升级使用的安装包标识不正确。')
    resources = apps[0]/'Contents/Resources'
    plist = plistlib.loads((apps[0]/'Contents/Info.plist').read_bytes())
    if (plist['CFBundleIdentifier'] != app_id or plist['CFBundleVersion'] != data['build']
            or plist['CFBundleShortVersionString'] != data['version']
            or plist['CFBundleDisplayName'] != Path(app_name).stem or plist['CFBundleName'] != Path(app_name).stem):
        raise ValueError('包内应用标识或版本号不一致。')
    courses = resources/'Courses'
    if json.loads((resources/'Product.json').read_text()) != dict(data, channel=channel):
        raise ValueError('包内商品清单不正确。')
    if {p.name for p in courses.iterdir()} != {f'{cid}.json' for cid in data['courseIDs']}:
        raise ValueError('包内课程清单不一致。')
    source = PILOT_COURSE_DIR if pilot else ROOT/'Courses'
    for cid in data['courseIDs']:
        if digest(courses/f'{cid}.json') != digest(source/f'{cid}.json'):
            raise ValueError(f'包内课程内容与源码不符：{cid}')
    run(['codesign', '--verify', '--deep', '--strict', apps[0]])
    if identity: run(['pkgutil', '--check-signature', output])
    return output


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('command', choices=['check', 'candidate', 'pilot', 'prepare', 'release'])
    p.add_argument('--config'); p.add_argument('--identity', default=os.getenv('COACH_SIGN_IDENTITY'))
    p.add_argument('--profile', default=os.getenv('COACH_NOTARY_PROFILE'))
    p.add_argument('--installer-identity', default=os.getenv('COACH_INSTALLER_IDENTITY'))
    p.add_argument('--format', choices=['dmg','pkg','zip'])
    p.add_argument('--prepared', type=Path); p.add_argument('--acceptance', type=Path)
    p.add_argument('--output', type=Path)
    args = p.parse_args(); data = config(args.config)
    if args.command == 'pilot':
        if args.format not in (None, 'zip'):
            raise ValueError('五课分享包使用 ZIP 格式。')
        target = args.output or ROOT/'dist'/f'Clicktern-{data["version"]}-WorkBuddy-五课-M芯片.zip'
        make_pilot(data, target.resolve())
        return 0
    if args.format == 'zip':
        raise ValueError('ZIP 格式仅用于五课分享包。')
    args.format = args.format or 'dmg'
    issues = release_blockers(data, args.identity, args.profile)
    if args.format == 'pkg': issues += installer_blockers(args.installer_identity)
    if args.command == 'check':
        if args.identity and args.identity not in run(['security', 'find-identity', '-v', '-p', 'codesigning']):
            issues.append('本机没有指定的有效签名身份')
        print(json.dumps({'releaseMetadataComplete':not issues, 'blockers':issues}, ensure_ascii=False, indent=2))
        return 2 if issues else 0
    if args.command in ('prepare', 'release'):
        if issues: raise ValueError('；'.join(issues))
        if args.identity not in run(['security', 'find-identity', '-v', '-p', 'codesigning']):
            raise ValueError('本机没有指定的有效签名身份。')
        if args.format == 'pkg' and args.installer_identity not in run(['security','find-identity','-v']):
            raise ValueError('本机没有指定的有效安装包签名身份。')
    if args.command in ('candidate', 'prepare'):
        channel = 'candidate' if args.command == 'candidate' else 'release'
        app = build(data, channel, None if channel == 'candidate' else args.identity)
        if args.command == 'prepare':
            archive = app.parent/'notarize.zip'
            run(['ditto', '-c', '-k', '--keepParent', app, archive])
            notarize(archive, args.profile, app.parent)
            run(['xcrun', 'stapler', 'staple', app]); run(['xcrun', 'stapler', 'validate', app])
            run(['spctl', '--assess', '--type', 'execute', '--verbose=2', app])
            prepared = dict(app=str(app), appSHA256=bundle_digest(app), sourceSHA256=source_digest(),
                            product=data, identity=args.identity)
            (app.parent/'prepared.json').write_text(json.dumps(prepared, ensure_ascii=False, indent=2))
            print('请从此签名包进行安装、课程和升级实测，再填写验收记录：'+str(app.parent/'prepared.json'))
            return 0
    else:
        if not args.prepared or not args.acceptance: raise ValueError('正式发布需要 prepared.json 和对应的真实验收记录。')
        prep = json.loads(args.prepared.read_text()); app = Path(prep['app']); channel = 'release'
        if prep['sourceSHA256'] != source_digest() or prep['product'] != data or prep['identity'] != args.identity:
            raise ValueError('源码、商品资料或签名身份已变化，必须重新准备并实测。')
        app_hash = bundle_digest(app)
        if prep['appSHA256'] != app_hash: raise ValueError('待发行应用已变化。')
        issues = acceptance_errors(json.loads(args.acceptance.read_text()), app_hash)
        if issues: raise ValueError('；'.join(issues))
        run(['codesign', '--verify', '--deep', '--strict', app])
        run(['xcrun', 'stapler', 'validate', app])
        run(['spctl', '--assess', '--type', 'execute', '--verbose=2', app])
    output = (args.output or ROOT/'dist'/f'Clicktern-WorkBuddy-第一课-{data["version"]}-Mac-Apple芯片-{channel}.{args.format}').resolve()
    if args.format=='pkg': make_pkg(app, data, channel, output, args.installer_identity if channel=='release' else None)
    else: make_dmg(app, data, channel, output, args.identity if channel == 'release' else None)
    if channel == 'release':
        notarize(output, args.profile, app.parent)
        run(['xcrun', 'stapler', 'staple', output]); run(['xcrun', 'stapler', 'validate', output])
        if args.format=='pkg': run(['spctl', '--assess', '--type', 'install', '--verbose=2', output])
        else: run(['spctl', '--assess', '--type', 'open', '--context', 'context:primary-signature', '--verbose=2', output])
    manifest = dict(product=data['productName'], version=data['version'], build=data['build'], format=args.format,
                    channel=channel, releaseReady=channel=='release', sha256=digest(output),
                    appSHA256=bundle_digest(app), sourceSHA256=source_digest(),
                    architectures=['arm64'], courseIDs=data['courseIDs'],
                    blockers=issues if channel != 'release' else [])
    output.with_suffix('.manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2)+'\n')
    output.with_suffix('.sha256').write_text(digest(output)+'  '+output.name+'\n')
    print('已生成安装镜像并验证包内内容：'+str(output))
    print('已完成正式签名与公证构建。' if channel == 'release' else '已完成本地预览构建（未签 Developer ID 证书、未公证）。')
    return 0


if __name__ == '__main__':
    try: sys.exit(main())
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as e:
        print('未完成：'+str(e), file=sys.stderr)
        if isinstance(e, subprocess.CalledProcessError): print(e.stderr, file=sys.stderr)
        sys.exit(2)

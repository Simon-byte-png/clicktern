import importlib.util
import json
import plistlib
import subprocess
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

path = Path(__file__).resolve().parents[1]/'Packaging/package.py'
spec = importlib.util.spec_from_file_location('packaging_script', path)
module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)


class ReleaseSafety(unittest.TestCase):
    def setUp(self):
        self.product = module.config()
        self.product.update(publisher='Test Publisher', supportURL='mailto:support@example.com')

    def test_ad_hoc_cannot_release(self):
        self.assertIn('缺少 Developer ID Application 正式签名身份', module.release_blockers(self.product, '-', 'test'))

    def test_no_seller_or_support_cannot_release(self):
        self.product.update(publisher='', supportURL='')
        self.assertEqual(len(module.release_blockers(self.product, '', '')), 4)

    def test_non_developer_id_certificate_cannot_release(self):
        self.assertTrue(module.release_blockers(self.product, 'Apple Development: Test', 'test'))

    def test_support_must_be_contactable(self):
        for url in ['javascript:alert(1)', 'https:', 'file:///tmp/help', 'mailto:no-address']:
            self.product['supportURL'] = url
            self.assertTrue(module.release_blockers(self.product, 'Developer ID Application: Test (TEAM)', 'test'))

    def test_complete_identity_metadata(self):
        self.assertEqual(module.release_blockers(self.product, 'Developer ID Application: Test (TEAM)', 'test'), [])

    def test_empty_acceptance_blocks_every_check(self):
        self.assertEqual(len(module.acceptance_errors({}, 'hash')), len(module.CHECKS)+2)

    def test_acceptance_binds_exact_bundle(self):
        rec = dict(appSHA256='before', testedBy='tester', testedAt='2026-11-23', checks={k:True for k in module.CHECKS})
        self.assertTrue(module.acceptance_errors(rec, 'after'))
        rec['appSHA256']='after'
        self.assertEqual(module.acceptance_errors(rec, 'after'), [])

    def test_text_true_is_not_verification(self):
        rec = dict(appSHA256='hash', testedBy='tester', testedAt='2026-11-23', checks={k:'true' for k in module.CHECKS})
        self.assertEqual(len(module.acceptance_errors(rec, 'hash')), len(module.CHECKS))

    def test_course_resource_change_invalidates_bundle(self):
        with tempfile.TemporaryDirectory() as temp:
            p = Path(temp)/'course.json'; p.write_text('before')
            before=module.bundle_digest(Path(temp)); p.write_text('after')
            self.assertNotEqual(before, module.bundle_digest(Path(temp)))

    def test_candidate_docs_are_explicit_and_escape_seller(self):
        with tempfile.TemporaryDirectory() as temp:
            self.product['publisher']='<script>test</script>'
            module.render_help(self.product, 'candidate', Path(temp))
            text=(Path(temp)/'课程范围与售后.html').read_text()
            self.assertIn('尚未经过 Apple 公证', text)
            self.assertNotIn('不可对外销售', text)
            self.assertIn('&lt;script&gt;', text)
            self.assertNotIn('<script>test', text)
            self.assertNotIn('{{', text)

    def test_adding_a_tested_workbuddy_version_requires_no_packaging_code_change(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)/'product.json'
            data = dict(self.product, testedWorkBuddyVersions=['5.11.3', '5.20.0'])
            path.write_text(json.dumps(data))
            self.assertEqual(module.config(path)['testedWorkBuddyVersions'], data['testedWorkBuddyVersions'])

    def test_pilot_keeps_default_offer_and_has_its_own_install_instructions(self):
        self.assertEqual(self.product['courseIDs'], ['workbuddy-first-task'])
        with tempfile.TemporaryDirectory() as temp:
            target = Path(temp)
            module.render_help(self.product, 'pilot', target)
            guide = (target/'开始使用.html').read_text()
            self.assertNotIn('体验版', guide)
            self.assertIn('安装 Clicktern.pkg', guide)
            self.assertIn('遇到问题', guide)
            self.assertNotIn('只含第一课', guide)
            self.assertEqual(len(list(target.glob('*.html'))), 3)
            for cid in module.PILOT_COURSES:
                self.assertEqual(json.loads((module.PILOT_COURSE_DIR/f'{cid}.json').read_text())['id'], cid)

    def test_pilot_zip_shares_only_the_verified_installer_and_guide(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            app = root/module.APP_NAME
            app.mkdir()
            data = b'installer contents verified by make_pkg'
            scratch_paths = []
            def fake_installer(checked_app, product, channel, destination, *, scratch):
                self.assertEqual(checked_app, app)
                self.assertEqual(product['courseIDs'], list(module.PILOT_COURSES))
                self.assertEqual(channel, 'pilot')
                self.assertNotEqual(scratch, module.SCRATCH)
                scratch_paths.append(scratch)
                destination.write_bytes(data)
            with patch.object(module, 'build', return_value=app), patch.object(module, 'make_pkg', side_effect=fake_installer):
                target = root/'pilot.zip'
                module.make_pilot(self.product, target)
            self.assertFalse(scratch_paths[0].exists())
            with zipfile.ZipFile(target) as archive:
                self.assertEqual(set(archive.namelist()), {'安装 Clicktern.pkg', '先读我.txt'})
                self.assertEqual(archive.read('安装 Clicktern.pkg'), data)
            report = json.loads(target.with_suffix('.manifest.json').read_text())
            self.assertEqual(report['sha256'], module.digest(target))
            self.assertFalse(report['releaseReady'])
            self.assertEqual((root/report['installer']).read_bytes(), data)
            self.assertEqual(report['installerSHA256'], module.digest(root/report['installer']))
            self.assertEqual(report['courseIDs'], list(module.PILOT_COURSES))
            self.assertEqual(report['bundleID'], 'dev.samuel.realitycoach.pilot')
            self.assertEqual(report['packageID'], 'dev.samuel.realitycoach.pilot.course')

    def test_pilot_refuses_an_existing_handoff_before_building(self):
        with tempfile.TemporaryDirectory() as temp:
            target = Path(temp)/'pilot.zip'
            target.write_bytes(b'existing')
            with self.assertRaises(ValueError):
                module.make_pilot(self.product, target)
            self.assertEqual(target.read_bytes(), b'existing')

    def test_failed_pilot_compile_leaves_no_duplicate_application(self):
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp)/'five.zip'
            scratch_paths = []
            def fail_build(product, channel, identity, *, scratch):
                scratch_paths.append(scratch)
                (scratch/module.APP_NAME).mkdir()
                raise RuntimeError('simulated compiler failure')
            with patch.object(module, 'build', side_effect=fail_build), self.assertRaisesRegex(RuntimeError, 'compiler failure'):
                module.make_pilot(self.product, output)
            self.assertFalse(scratch_paths[0].exists())
            self.assertEqual(list(output.parent.iterdir()), [])


class PilotUpgrade(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.volume = Path(temp.name)
        self.apps = self.volume/'Applications'
        self.apps.mkdir()
        self.old = self.apps/'Clicktern 体验版.app'
        self.new = self.apps/'Clicktern.app'

    def app(self, path, identifier='dev.samuel.realitycoach.pilot'):
        contents = path/'Contents'
        contents.mkdir(parents=True)
        (contents/'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier': identifier}))

    def preinstall(self):
        return subprocess.run([str(module.PILOT_SCRIPTS/'preinstall'), 'package', '/Applications', str(self.volume)],
                              capture_output=True).returncode

    def test_clean_install_and_same_identity_update(self):
        self.assertEqual(self.preinstall(), 0)
        self.assertEqual(list(self.apps.iterdir()), [])
        self.app(self.new)
        self.assertEqual(self.preinstall(), 0)

    def test_previous_four_course_app_is_renamed_intact(self):
        self.app(self.old)
        marker = self.old/'Contents'/'marker'
        marker.write_text('previous version')
        self.assertEqual(self.preinstall(), 0)
        self.assertFalse(self.old.exists())
        self.assertEqual((self.new/'Contents/marker').read_text(), 'previous version')
        self.assertEqual(self.preinstall(), 0)

    def test_unrelated_clicktern_and_duplicate_apps_are_preserved(self):
        self.app(self.new, module.BUNDLE_ID)
        self.app(self.old)
        self.assertNotEqual(self.preinstall(), 0)
        self.assertTrue(self.new.is_dir() and self.old.is_dir())
        plist = self.new/'Contents/Info.plist'
        plist.write_bytes((self.old/'Contents/Info.plist').read_bytes())
        self.assertNotEqual(self.preinstall(), 0)
        self.assertTrue(self.new.is_dir() and self.old.is_dir())

    def test_an_unrelated_old_app_is_untouched(self):
        self.app(self.old, 'other.vendor')
        self.assertNotEqual(self.preinstall(), 0)
        self.assertTrue(self.old.exists())
        self.assertFalse(self.new.exists())

    def test_untrusted_symlinks_and_files_are_rejected(self):
        self.new.symlink_to(self.volume/'missing')
        self.assertNotEqual(self.preinstall(), 0)
        self.assertTrue(self.new.is_symlink())
        self.new.unlink()
        self.old.write_text('unrelated')
        self.assertNotEqual(self.preinstall(), 0)
        self.assertEqual(self.old.read_text(), 'unrelated')


if __name__=='__main__': unittest.main()

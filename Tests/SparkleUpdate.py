"""Loopback-only Sparkle integration test. Never run the user's app or Finder plugin."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import shutil
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import threading
import time
import uuid

app, probe, signer, key = map(lambda value: Path(value).resolve(), sys.argv[1:])
def run(*args):
    return subprocess.check_output(args, text=True).strip()

class Feed(BaseHTTPRequestHandler):
    def do_GET(self):
        blob = self.server.files.get(self.path.split('?')[0])
        if blob is None:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header('Content-Length', str(len(blob)))
        self.send_header('Content-Type', 'application/xml' if '.xml' in self.path else 'application/octet-stream')
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(blob)

def test(root, server):
    uid = 'local.drop2read.sparkletest.' + uuid.uuid4().hex
    url = 'http://127.0.0.1:%d/' % server.server_port
    host = root / 'Probe.app'
    event = root / 'event'
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    assert info['SURequireSignedFeed'] and info['SUVerifyUpdateBeforeExtraction']
    # Without these declarations macOS falls back to English for Sparkle alerts.
    assert info['CFBundleDevelopmentRegion'] == 'en'
    assert {'en', 'ru'}.issubset(info['CFBundleLocalizations'])
    assert (app / 'Contents/Frameworks/Sparkle.framework/Resources/ru.lproj').is_dir()
    assert info['SUFeedURL'].startswith('https://')
    # No user-facing document types, URL handlers or Finder extensions.
    info = {k:v for k,v in info.items() if k.startswith('SU') or k in (
        'LSUIElement','CFBundlePackageType','LSMinimumSystemVersion')}
    info.update(CFBundleIdentifier=uid, CFBundleExecutable='Probe', CFBundleName='Probe',
                SUEnableAutomaticChecks=False, SUFeedURL=url+'appcast.xml')

    def make(path, version):
        contents = path / 'Contents'
        (contents / 'MacOS').mkdir(parents=True)
        run('ditto', app / 'Contents/Frameworks', contents / 'Frameworks')
        run('ditto', probe, contents / 'MacOS/Probe')
        info.update(CFBundleVersion=str(version), CFBundleShortVersionString='1.'+str(version))
        (contents / 'Info.plist').write_bytes(plistlib.dumps(info))
        run('codesign','--force','--sign','-',path)
        run('codesign','--verify','--deep','--strict',path)

    def check_permission():
        # Use the same first-launch configuration as the real Finder agent.
        assert info.pop('SUEnableAutomaticChecks') is False
        assert info['SUPromptUserOnFirstLaunch']
        make(host, 1)
        for args, result in [([], 'declined'), (['--allow'], 'allowed')]:
            event.unlink(missing_ok=True)
            subprocess.run([host / 'Contents/MacOS/Probe', '--deferred', *args], timeout=12, check=True)
            assert event.read_text() == result
            print('Sparkle: deferred prompt', result, flush=True)
        subprocess.run(['defaults','delete',uid],check=True)
        shutil.rmtree(host)
        info['SUEnableAutomaticChecks'] = False

    try:
        check_permission()
    finally:
        subprocess.run(['defaults','delete',uid],stderr=subprocess.DEVNULL)
    make(host, 1)
    image = root / 'Update.dmg'
    with tempfile.TemporaryDirectory(dir=root) as folder:
        make(Path(folder) / host.name, 2)
        run('hdiutil','create','-quiet','-format','UDZO','-volname','Drop2Read Test','-srcfolder',folder,image)
    payload = image.read_bytes()
    signature = run(signer,'--ed-key-file',key,'-p',image)
    feed = root / 'appcast.xml'

    def check(version, data, expected):
        feed.write_text(f'''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel><title>Test</title><item><title>1.{version}</title>
<sparkle:version>{version}</sparkle:version>
<enclosure url="{url}Update.dmg" sparkle:edSignature="{signature}" length="{len(data)}" type="application/octet-stream"/>
</item></channel></rss>''')
        run(signer,'--ed-key-file',key,feed)
        server.files = {'/appcast.xml': feed.read_bytes(), '/Update.dmg': data}
        event.unlink(missing_ok=True)
        args = ['--finder'] if expected == 'relaunch 2' else []
        subprocess.run([host / 'Contents/MacOS/Probe', *args], timeout=65, check=True)
        deadline = time.monotonic()+15
        while time.monotonic()<deadline:
            result = event.read_text() if event.exists() else ''
            if result.startswith(('current','error','relaunch','missing')): break
            time.sleep(.25)
        print('Sparkle:', result[:100], flush=True)
        assert result.startswith(expected), result
        if expected.startswith("error"):
            assert "Code=3002" in result and "EdDSA" in result, result[:250]
        actual = plistlib.loads((host / 'Contents/Info.plist').read_bytes())['CFBundleVersion']
        assert actual == ('2' if expected == 'relaunch 2' else '1')
        run('codesign','--verify','--deep','--strict',host)

    try:
        check(1, payload, 'current')
        check(2, bytes([payload[0] ^ 1])+payload[1:], 'error SUSparkleErrorDomain 4005')
        check(2, payload, 'relaunch 2')
    finally:
        subprocess.run(['defaults','delete',uid],stderr=subprocess.DEVNULL)
        shutil.rmtree(Path.home() / 'Library/Caches' / uid, ignore_errors=True)

with tempfile.TemporaryDirectory(prefix='Drop2ReadSparkle-',dir='/private/tmp') as folder, ThreadingHTTPServer(('127.0.0.1',0),Feed) as server:
    server.files = {}
    threading.Thread(target=server.serve_forever,daemon=True).start()
    try:
        test(Path(folder),server)
    finally:
        server.shutdown()

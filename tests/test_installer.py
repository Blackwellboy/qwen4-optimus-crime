"""Run the actual shell installer against disposable data and fake external commands."""
import hashlib
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
PIN = "8f001637e742ccd6643af192587ce64819c5442d36198d7652af4bcd4d1143d2"
DRAFT_PINS = ["62812584d0cb5a1824a8141d7996cd546a97df952fe785a8e6e0c07e96a0801f",
              "862df26e2887e8735b2265e4b9089f605e25e79730ec739a43aef92262df29d8"]


class Install(unittest.TestCase):
    def setUp(self):
        td = tempfile.TemporaryDirectory()
        self.addCleanup(td.cleanup)
        self.home = Path(td.name)
        self.bin = self.home / 'bin'
        self.oc = self.home / 'oc'
        self.start = self.oc / 'start.sh'
        self.unit = self.home / '.config/systemd/user/optimus-crime.service'
        self.model = self.home / 'weights'
        self.model.mkdir()
        self.bin.mkdir()
        self.start.parent.mkdir()
        self.start.write_text('previous launcher')
        (self.model / 'data').write_bytes(b'ok')
        manifest = hashlib.sha256(b'ok').hexdigest() + '  data\n'
        (self.model / 'SHA256SUMS').write_text(manifest)
        script = (ROOT / 'install.sh').read_text()
        self.assertEqual(script.count(PIN), 1)
        self.draft = self.home / 'draft'
        self.draft.mkdir()
        for name in ('config.json', 'model.safetensors'):
            (self.draft / name).write_bytes(b'ok')
        for pin in DRAFT_PINS:
            self.assertEqual(script.count(pin), 1)
            script = script.replace(pin, hashlib.sha256(b'ok').hexdigest())
        (self.home / 'install.sh').write_text(script.replace(PIN, hashlib.sha256(manifest.encode()).hexdigest()))
        with socket.socket() as s:
            s.bind(('127.0.0.1', 0))
            port = s.getsockname()[1]
        self.env = dict(HOME=str(self.home), PATH=f'{self.bin}:/usr/bin:/bin',
                        OC_DIR=str(self.oc), OC_PORT=str(port), OC_MODEL_DIR=str(self.model))
        self.mock('c++', 'exit 0')
        self.mock('df', 'printf "header\\nfs 0 0 999999999\\n"')
        # The standard build lives in qwengine, the coding profile in qwengine-coding-<patch>, each at its own commit.
        self.mock('git', 'case "$2" in */qwengine) echo c1a62a3a3608133bd67b91aabde4379273b08288;; '
                         '*/qwengine-coding-*) echo 9ebc60fed2468f26c6f17504699d852be572229b;; *) exit 1;; esac')
        self.mock('.venv/bin/python', 'exit 0', self.oc)
        self.mock('qwengine/build-install/apps/qwengine-serve', 'exit 0', self.oc)
        patch = (ROOT / 'patches/qwengine-9ebc60f-coding.patch').read_bytes()
        self.coding_dir = 'qwengine-coding-' + hashlib.sha256(patch).hexdigest()[:8]
        self.mock(self.coding_dir + '/build-install/apps/qwengine-serve', 'exit 0', self.oc)
        self.coding = dict(OC_PROFILE='coding', OC_DRAFT_DIR=str(self.draft))
        self.mock('nvidia-smi', """
case "$*" in
 *memory.total*) echo '0, Smaller, 8.9, 24000, 590'; echo '1, RTX 5090, 12.0, 32768, 590';;
 *uuid*) [[ "$2" == 1 ]] || exit 1; echo GPU-abcd;;
 *memory.free*) [[ "$2" == 1 ]] || exit 1; echo "${FREE:-32000}";;
 *) exit 1;;
esac""")
        self.mock('systemctl', """
echo "$*" >> "$HOME/calls"
case "$2" in
 is-active) [[ -f "$HOME/running" ]];;
 start) touch "$HOME/running";;
 disable) rm -f "$HOME/running";;
 enable) [[ -z "$FAIL_ENABLE" ]];;
esac""")
        self.mock('curl', """
case "$*" in
 */v1/models*) echo "${MODELS}";;
 */v1/chat/completions*) echo "${CHAT}";;
 *) exit 0;;
esac""")
        self.identity = dict(id='optimus-crime', owned_by='qwengine', max_model_len=524288)
        self.env.update(MODELS=json.dumps(dict(data=[self.identity])),
                        CHAT=json.dumps(dict(model='optimus-crime', choices=[dict(message=dict(content='ready'))])))

    def mock(self, name, body, root=None):
        f = (root or self.bin) / name
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text('#!/bin/bash\n' + body + '\n')
        f.chmod(0o755)

    def install(self, ok=False, **env):
        result = subprocess.run(['bash', 'install.sh'], cwd=self.home, env={**self.env, **env},
                                capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode == 0, ok, result.stdout + result.stderr)
        if not ok:
            self.assertEqual(self.start.read_text(), 'previous launcher')
        return result

    def test_success(self):
        self.install(True, OC_GPU='1')
        self.assertIn('CUDA_VISIBLE_DEVICES="GPU-abcd"', self.start.read_text())
        subprocess.run(['bash', '-n', self.start], check=True)
        self.assertTrue(self.unit.exists())
        self.assertIn('--user enable optimus-crime', (self.home / 'calls').read_text())

    def test_standard_is_unchanged(self):
        self.install(True, OC_DRY_RUN='1')
        text = self.start.read_text()
        self.assertIn('/qwengine/build-install/', text)
        self.assertIn('--ctx 524288 --kv k8v8 --spec auto --default-thinking-budget 16384 "$@"', text)
        for word in ('dflash', 'slots', 'QWENGINE_', 'coding'):
            self.assertNotIn(word, text)

    def test_coding(self):
        self.install(True, **self.coding)
        text = self.start.read_text()
        subprocess.run(['bash', '-n', self.start], check=True)
        self.assertIn(f'/{self.coding_dir}/build-install/', text)
        self.assertIn(f'--dflash-dir {self.draft} --slots 4 --max-active 4 --max-batch 4 --snapshots 16 --default-thinking-budget', text)
        for word in ('QWENGINE_FP8_A8_MIN_T=1000000000', 'QWENGINE_SPEC_CONF=0.5/1', 'QWENGINE_WIDE_COPY=128', 'QWENGINE_SNAPSHOT_SPREAD=4'):
            self.assertIn(word, text)

    def test_coding_patch(self):
        # The hash in install.sh is the shipped patch, and a different patch stops the build before anything is compiled.
        patch = (ROOT / 'patches/qwengine-9ebc60f-coding.patch').read_bytes()
        self.assertIn('CODING_PATCH_SHA=' + hashlib.sha256(patch).hexdigest(), (ROOT / 'install.sh').read_text())
        (self.oc / self.coding_dir / 'build-install/apps/qwengine-serve').unlink()
        self.mock('git', 'exit 0')
        self.mock('curl', 'while [[ $# -gt 0 ]]; do [[ "$1" != -o ]] || echo other > "$2"; shift; done')
        self.assertIn('Wrong patch file', self.install(**self.coding).stderr)

    def test_disk_when_weights_are_here(self):
        self.mock('df', 'printf "header\\nfs 0 0 12582912\\n"')
        self.install(OC_MODEL_DIR='')
        (self.oc / 'model').mkdir()
        (self.oc / 'model/.oc-revision').write_text('x')
        self.assertNotIn('GB free; this needs', self.install(OC_MODEL_DIR='').stderr)

    def test_switch_and_back(self):
        self.install(True, OC_DRY_RUN='1')
        before = self.start.read_text()
        self.install(True, OC_DRY_RUN='1', **{**self.coding, 'OC_USERS': '2'})
        self.assertIn('--slots 2 --max-active 2 --max-batch 2', self.start.read_text())
        self.install(True, OC_DRY_RUN='1')
        self.assertEqual(self.start.read_text(), before)

    def test_bad_build_options(self):
        for options in [dict(OC_PROFILE='fast'), dict(OC_USERS='2'), dict(OC_DRAFT_DIR=str(self.draft)),
                        *(dict(self.coding, OC_USERS=n) for n in ('0', '5', 'x')), dict(self.coding, FREE='30500')]:
            with self.subTest(options=options):
                self.install(**options)

    def test_bad_drafter(self):
        (self.draft / 'model.safetensors').write_bytes(b'bad')
        self.install(**self.coding)

    def test_dry(self):
        self.install(True, OC_DRY_RUN='1')
        self.assertFalse(self.unit.exists())
        self.assertNotIn('--user start', (self.home / 'calls').read_text())

    def test_bad_gpu(self):
        for gpu in ['0', '8']:
            self.install(OC_GPU=gpu)

    def test_busy(self):
        self.install(FREE='300')
        self.assertFalse(self.unit.exists())

    def test_active(self):
        (self.home / 'running').touch()
        self.install()
        self.assertTrue((self.home / 'running').exists())

    def test_occupied(self):
        with socket.socket() as sock:
            sock.bind(('127.0.0.1', 0))
            self.install(OC_PORT=str(sock.getsockname()[1]))

    def test_existing_unit(self):
        self.unit.parent.mkdir(parents=True)
        self.unit.write_text('existing')
        self.install()
        self.assertEqual(self.unit.read_text(), 'existing')

    def test_bad_hash(self):
        (self.model / 'data').write_bytes(b'bad')
        self.install()
        (self.model / 'SHA256SUMS').write_text(hashlib.sha256(b'bad').hexdigest() + '  data\n')
        self.install()

    def test_rollback(self):
        cases = [dict(MODELS=json.dumps(dict(data=[{**self.identity, k:v}])))
                 for k,v in [('owned_by','other'), ('id','other'), ('max_model_len',1)]]
        for changes in cases + [dict(CHAT='{}'), dict(CHAT=self.env['CHAT'].replace('ready','')),
                                dict(CHAT=self.env['CHAT'].replace('optimus-crime','other')), dict(FAIL_ENABLE='yes')]:
            with self.subTest(changes=changes):
                self.install(**changes)
                self.assertFalse(self.unit.exists())
                self.assertFalse((self.home / 'running').exists())
                self.assertIn('--user disable --now', (self.home / 'calls').read_text())

    def test_download(self):
        # Exercise the real download block without network, pip or GPU access.
        self.mock('.venv/bin/python', """
if [[ "$1" == - ]]; then exec python3 "$@"; fi
exit 0""", self.oc)
        package = self.home / 'huggingface_hub'
        package.mkdir()
        (package / 'errors.py').write_text('class EntryNotFoundError(Exception): pass\nclass GatedRepoError(Exception): pass\nclass RepositoryNotFoundError(Exception): pass\n')
        (package / '__init__.py').write_text("""
import os, shutil
from pathlib import Path
class HfApi:
    def list_repo_files(self, repo, revision):
        return [] if os.getenv('PARTIAL') else ['data']
def hf_hub_download(repo, name, revision):
    assert revision == '42ff13d20aff2ae1c0686f725fdc63edbe1c7ad2'
    return Path('weights') / name
def snapshot_download(repo, revision, local_dir, allow_patterns, max_workers=0):
    if 'DFlash2' in repo:
        assert revision != '42ff13d20aff2ae1c0686f725fdc63edbe1c7ad2'
        return shutil.copytree('draft', local_dir, dirs_exist_ok=True)
    assert allow_patterns == ['SHA256SUMS','data']
    assert revision == '42ff13d20aff2ae1c0686f725fdc63edbe1c7ad2'
    shutil.copytree('weights',local_dir,dirs_exist_ok=True)
""")
        args = dict(OC_MODEL_DIR='', OC_DRY_RUN='1')
        self.install(**args, OC_HF_REVISION='main')
        self.install(**args, OC_HF_REVISION='short')
        self.install(**args, PARTIAL="1")
        self.install(True, **args)
        self.assertFalse((self.oc/'drafter').exists())
        self.install(True, **args, OC_PROFILE='coding')
        self.assertTrue((self.oc/'drafter/model.safetensors').exists())
        self.assertEqual((self.oc/'model/.oc-revision').read_text().strip(), '42ff13d20aff2ae1c0686f725fdc63edbe1c7ad2')

    def test_background_real_http_rollback(self):
        # Only local loopback. Start a real disposable process group and force an identity mismatch.
        import time
        (self.bin / 'curl').unlink()
        (self.model / 'model.safetensors.index.json').write_text('{"weight_map":{}}')
        self.mock('qwengine/build-install/apps/qwengine-serve', """exec python3 - <<'SERVER'
import http.server, os
from pathlib import Path
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        Path('contact').write_text(os.environ['CUDA_VISIBLE_DEVICES'])
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'{"data":[]}')
http.server.HTTPServer(('127.0.0.1', int(os.environ['OC_PORT'])),Handler).serve_forever()
SERVER""", self.oc)
        self.install(OC_NO_SERVICE='1')
        self.assertEqual((self.home/'contact').read_text(), 'GPU-abcd')
        for _ in range(20):
            with socket.socket() as sock:
                if sock.connect_ex(('127.0.0.1', int(self.env['OC_PORT']))) != 0:
                    break
            time.sleep(.05)
        else:
            self.fail('background service still listening')

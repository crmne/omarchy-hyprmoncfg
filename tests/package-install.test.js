const test = require('node:test')
const assert = require('node:assert/strict')
const { fs } = require('./english')
const os = require('node:os')
const path = require('node:path')
const {spawnSync} = require('node:child_process')
const vm = require('node:vm')
const Model = require('./script')('Model.js')
const qml = fs.readFileSync(path.join(__dirname, '..', 'Panel.qml'), 'utf8')

test('package detection tells the official plenty package from AUR and local builds', () => {
  for (const [input, want] of [
    ['hyprmoncfg\n', 'hyprmoncfg'],
    ['hyprmoncfg\nplenty\n', 'plenty'],
    ['hyprmoncfg-bin\n', 'hyprmoncfg-bin'],
    ['hyprmoncfg-git\n', 'hyprmoncfg-git'],
    ['', ''],
    ['plenty\n', ''],
    ['hyprmoncfg-other', ''],
    ['hyprmoncfg\nhyprmoncfg-git', 'hyprmoncfg-git']
  ]) {
    assert.equal(Model.installedPackage(input), want)
  }
})

// Run the actual install command against fake programs, never the host
// package manager, keyring or network. state holds the installed package:
// "plenty" for the signed repository package, or an AUR or local build.
function install(t, current, extra = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'panel-package-test-'))
  t.after(() => fs.rmSync(dir, {recursive:true, force:true}))
  fs.writeFileSync(path.join(dir, 'state'), current)
  const installed = 'state=$(cat "$TEST_DIR/state"); name=$state; [[ $state == plenty ]] && name=hyprmoncfg'
  const scripts = {
    // Root runs the fakes too; tee never writes the host's pacman.conf.
    sudo: 'echo "sudo $1 $2" >> "$TEST_DIR/log"; if [[ $1 == tee ]]; then cat >/dev/null; else "$@"; fi',
    curl: 'echo "curl $*" >> "$TEST_DIR/log"; [[ "$FAKE_CURL_FAIL" == 1 ]] && exit 22; echo key',
    'pacman-key': 'cat >/dev/null; [[ $1 == --lsign-key && "$FAKE_KEY_FAIL" == 1 ]] && exit 1; true',
    'pacman-conf': 'printf "[options]\\nArchitecture = auto\\n[core]\\nInclude = x\\n"',
    pacman: installed + '; case "$1" in -Q) [[ -n $state && "$2" == "$name" ]] ;; -Qq) [[ -n $state ]] && echo "$name"; [[ -n $state ]] ;; -Qi) [[ $state == plenty ]] && echo "Validated By    : SHA-256 Sum  Signature"; [[ -n $state ]] ;; -Sl) echo "plenty hyprmoncfg 1.30.2-1" ;; -Sy) grep -q "^\\[plenty\\]" "$3" && ! grep -q "^\\[core\\]" "$3" ;; -S) [[ "$FAKE_DECLINE" == 1 ]] && exit 1; [[ "$FAKE_SKIP" == 1 ]] || printf plenty > "$TEST_DIR/state" ;; *) exit 1 ;; esac',
    systemctl: 'echo "systemctl $*" >> "$TEST_DIR/log"',
    setsid: 'echo "setsid $*" >> "$TEST_DIR/log"',
  }
  for (const [name, script] of Object.entries(scripts)) fs.writeFileSync(path.join(dir,name), '#!/bin/bash\n'+script+'\n', {mode:0o700})
  const result = spawnSync('/bin/bash', ['-c', Model.installCommand()], {env:{...process.env, PATH:dir+':/usr/bin', TEST_DIR:dir, XDG_RUNTIME_DIR:dir, ...extra}, encoding:'utf8'})
  return {status:result.status, state:fs.readFileSync(path.join(dir,'state'),'utf8'), log:fs.existsSync(path.join(dir,'log')) ? fs.readFileSync(path.join(dir,'log'),'utf8') : '', complete:fs.existsSync(path.join(dir,'hyprmoncfg-panel-install.complete')), failed:fs.existsSync(path.join(dir,'hyprmoncfg-panel-install.failed'))}
}

test('installs, updates and switches to the official package, then restarts and launches', t => {
  for (const current of ['', 'hyprmoncfg-bin', 'hyprmoncfg-git', 'hyprmoncfg', 'plenty']) {
    const got = install(t, current)
    assert.equal(got.status, 0, current)
    assert.equal(got.state, 'plenty', current)
    assert.equal(got.complete, true, current)
    assert.equal(got.failed, false, current)
    // The two ends of the key pipe log in either order.
    assert.match(got.log, /^(curl -fsSL https:\/\/pkgs\.plenty\.is\/arch\/plenty\.asc\nsudo pacman-key --add|sudo pacman-key --add\ncurl -fsSL https:\/\/pkgs\.plenty\.is\/arch\/plenty\.asc)\nsudo pacman-key --lsign-key\nsudo pacman -Sy\nsudo pacman -S\nsystemctl --user enable hyprmoncfgd.service\nsystemctl --user restart hyprmoncfgd.service\nsetsid/m, current)
  }
})

test('the command trusts only the pinned key, refreshes only plenty, and runs no downloaded script', () => {
  const command = Model.installCommand()
  assert.match(command, /sudo pacman-key --lsign-key B0B95BF2B3E883399AD408210F7B5D50F63E25E8/)
  assert.match(command, /sudo pacman -S plenty\/hyprmoncfg &&/)
  assert.doesNotMatch(command, /--noconfirm|--ask|yay|hyprmoncfg\.dev\/install|sh -c|\| *(ba)?sh\b|-Syu/)
})

test('a failed download, an untrusted key, a declined install or no switch never restarts', t => {
  for (const [current, extra] of [['hyprmoncfg-bin', {FAKE_CURL_FAIL:'1'}], ['', {FAKE_KEY_FAIL:'1'}], ['hyprmoncfg-bin', {FAKE_DECLINE:'1'}], ['hyprmoncfg', {FAKE_SKIP:'1'}]]) {
    const got = install(t, current, extra)
    assert.notEqual(got.status, 0)
    assert.equal(got.state, current)
    assert.equal(got.complete, false)
    assert.equal(got.failed, true)
    assert.doesNotMatch(got.log, /systemctl|setsid/)
  }
})

test('the switch row is offered for every install but the official package, and respects work in progress', () => {
  const expr = qml.match(/readonly property bool canSwitchToOfficial: ([\s\S]*?)\n  \/\//)[1]
  const root = {installedPackage:'hyprmoncfg'}
  const canSwitch = () => vm.runInNewContext(expr, {root})
  for (const name of ['hyprmoncfg', 'hyprmoncfg-bin', 'hyprmoncfg-git']) { root.installedPackage = name; assert.equal(canSwitch(), true, name) }
  for (const name of ['plenty', '']) { root.installedPackage = name; assert.equal(canSwitch(), false, name) }
  root.installedPackage = 'hyprmoncfg-bin'
  for (const field of ['installing','serviceActionPending','draftDirty','editPending','editorPreviewBlocked','daemonPreview']) {
    root[field] = true; assert.equal(canSwitch(),false); root[field] = false
  }
  const calls = []
  root.install = () => calls.push('install')
  const source = qml.match(/^  function switchToOfficial\([\s\S]*?^  }/m)[0]
  const activate = vm.runInNewContext('('+source+')',{root})
  root.canSwitchToOfficial = false; activate(); assert.deepEqual(calls,[])
  root.canSwitchToOfficial = true; activate(); assert.deepEqual(calls,['install'])
})

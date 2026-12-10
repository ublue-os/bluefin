# See https://github.com/kolunmi/bazaar/blob/main/docs/overview.md#hooks

import os
# subprocess only runs the fixed host commands built below
import subprocess  # nosec B404
import sys

unix_timestamp      = os.getenv('BAZAAR_HOOK_INITIATED_UNIX_STAMP')
unix_timestamp_usec = os.getenv('BAZAAR_HOOK_INITIATED_UNIX_STAMP_USEC')

hook_id            = os.getenv('BAZAAR_HOOK_ID')
hook_type          = os.getenv('BAZAAR_HOOK_TYPE')
was_aborted        = os.getenv('BAZAAR_HOOK_WAS_ABORTED')
dialog_id          = os.getenv('BAZAAR_HOOK_DIALOG_ID')
dialog_response_id = os.getenv('BAZAAR_HOOK_DIALOG_RESPONSE_ID')

non_transaction_appid = os.getenv('BAZAAR_APPID')
transaction_appid     = os.getenv('BAZAAR_TS_APPID')
transaction_type      = os.getenv('BAZAAR_TS_TYPE')

stage     = os.getenv('BAZAAR_HOOK_STAGE')
stage_idx = os.getenv('BAZAAR_HOOK_STAGE_IDX')

# ---

def spawn_and_detach(args):
    # args is always a fixed command list built in this file, never user input
    subprocess.Popen(args, start_new_session=True, stdout=subprocess.DEVNULL)  # nosec B603

def log_spawn_error(err):
    # stdout carries the hook response, so report failures on stderr
    print(f'hooks.py: could not start command: {err}', file=sys.stderr)

def spawn_ujust(recipe):
    spawn_and_detach(['flatpak-spawn', '--host', 'xdg-terminal-exec', '-x', 'ujust', recipe])

def spawn_brew(app):
    brew = '/home/linuxbrew/.linuxbrew/bin/brew'
    spawn_and_detach([
        'flatpak-spawn', '--host', 'xdg-terminal-exec', '-x',
        'bash', '-c',
        f'{brew} tap ublue-os/tap; {brew} trust ublue-os/tap; {brew} install --cask {app}'
    ])

def handle_jetbrains():

    def appid_is_jetbrains(appid):
        return appid.startswith('com.jetbrains.') or appid == ('com.google.AndroidStudio')

    match stage:
        case 'setup':
            if transaction_type == 'install' and appid_is_jetbrains(transaction_appid):
                return 'ok'
            else:
                return 'pass'

        case 'setup-dialog':
            return 'ok'

        case 'teardown-dialog':
            if dialog_response_id == 'run-ujust':
                return 'ok'
            else:
                return 'abort'

        case 'catch':
            return 'abort'

        case 'action':
            try:
                spawn_ujust('install-jetbrains-toolbox')
            except OSError as err:
                log_spawn_error(err)
            return ''

        case 'teardown':
            # always prevent installation of JetBrains flatpaks
            return 'deny'

def handle_code():

    def appid_is_code(appid):
        return appid == ('com.visualstudio.code') or appid == ('com.vscodium.codium')

    match stage:
        case 'setup':
            if transaction_type == 'install' and appid_is_code(transaction_appid):
                return 'ok'
            else:
                return 'pass'

        case 'setup-dialog':
            return 'ok'

        case 'teardown-dialog':
            if dialog_response_id == 'download':
                return 'ok'
            else:
                return 'abort'

        case 'catch':
            return 'abort'

        case 'action':
            try:
                if transaction_appid == ('com.vscodium.codium'):
                    spawn_brew('ublue-os/tap/vscodium-linux')
                else:
                    spawn_brew('ublue-os/tap/visual-studio-code-linux')
            except OSError as err:
                log_spawn_error(err)
            return ''

        case 'teardown':
            return 'deny'

def handle_zed():

    def appid_is_zed(appid):
        return appid == 'dev.zed.Zed'

    match stage:
        case 'setup':
            if transaction_type == 'install' and appid_is_zed(transaction_appid):
                return 'ok'
            else:
                return 'pass'

        case 'setup-dialog':
            return 'ok'

        case 'teardown-dialog':
            if dialog_response_id == 'download':
                return 'ok'
            else:
                return 'abort'

        case 'catch':
            return 'abort'

        case 'action':
            try:
                spawn_brew('ublue-os/tap/zed-linux')
            except OSError as err:
                log_spawn_error(err)
            return ''

        case 'teardown':
            return 'deny'


# ---

response = 'pass'
match hook_id:
    case 'jetbrains-toolbox':
        response = handle_jetbrains()
    case 'code':
        response = handle_code()
    case 'zed':
        response = handle_zed()

print(response)
sys.exit(0)

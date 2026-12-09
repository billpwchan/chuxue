# Registers chuxue as a static workload of the shared gateway in JChart's hosted settings, on the server.
# Backups first (~ubuntu/jchart-env-backups). Prints counts only, never values. Run with sudo.
import os
import pathlib
import pwd
import shutil
import sys
import time

ENV = pathlib.Path('/opt/jchart/app/deploy/.env.server')
NAME, SUFFIX, CAP = 'chuxue', 'CHUXUE', 24
ADD = {
    f'JCHART_GATEWAY_WORKLOAD_{SUFFIX}_STATIC_ROOT': '/srv/sites/chuxue',
    f'JCHART_GATEWAY_WORKLOAD_{SUFFIX}_PUBLIC_HEALTH_URL': 'https://chuxue.billpwchan.art/healthz',
}
KEY = 'JCHART_GATEWAY_REQUIRED_WORKLOADS'
user = pwd.getpwnam('ubuntu')
BK = pathlib.Path(user.pw_dir) / 'jchart-env-backups'
STAMP = time.strftime('%Y%m%dT%H%M%SZ', time.gmtime())

text = ENV.read_text()
lines = text.splitlines()
key_of = lambda l: l.split('=', 1)[0].strip()
at = [i for i, l in enumerate(lines) if key_of(l) == KEY]
if len(at) != 1:
    sys.exit(f'{KEY}: {len(at)} lines, expected 1; nothing changed')
raw = lines[at[0]].split('=', 1)[1].strip()
q = raw[0] if raw[:1] in ('"', "'") and len(raw) > 1 and raw[-1] == raw[0] else ''
val = raw[1:-1] if q else raw
names = [n.strip() for n in val.split(',') if n.strip()]
present = {key_of(l) for l in lines}
if NAME in names and all(k in present for k in ADD):
    print(f'already registered; {len(names)} workloads')
    sys.exit(0)
if NAME not in names:
    names.append(NAME)
if len(names) > CAP:
    sys.exit(f'would make {len(names)} workloads, over the cap of {CAP}; nothing changed')

BK.mkdir(mode=0o700, exist_ok=True)
os.chown(BK, user.pw_uid, user.pw_gid)
b = BK / f'{ENV.name}.pre-{NAME}-{STAMP}'
shutil.copy2(ENV, b)
os.chmod(b, 0o600)
os.chown(b, user.pw_uid, user.pw_gid)

lines[at[0]] = f'{KEY}={q}{",".join(names)}{q}'
lines = [l for l in lines if key_of(l) not in ADD] + [f'{k}={v}' for k, v in ADD.items()]
st = ENV.stat()
tmp = ENV.with_name(ENV.name + f'.tmp-{NAME}')
tmp.write_text('\n'.join(lines) + ('\n' if text.endswith('\n') else ''))
os.chown(tmp, st.st_uid, st.st_gid)
os.chmod(tmp, st.st_mode & 0o7777)
os.replace(tmp, ENV)
print(f'registered {NAME}; {len(names)} workloads; backup {b.name}')

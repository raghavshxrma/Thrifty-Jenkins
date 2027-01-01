"""Runs the service's own loop against a small copy of the price feed and tells it that the PC woke up. Windows only.
Usage: wake.py <ThriftyJenkinsService.exe>. Needs no administrator rights and does not touch an installed service."""
import json, pathlib, shutil, subprocess, sys, tempfile, threading, time
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

exe = pathlib.Path(sys.argv[1]).resolve()
KEY, DAY = 'us-2-114', 86400
FIELDS = ['ask', 'ask2', 'listed', 'vol24', 'value24', 'lo24', 'hi24', 'flowHours']
# Starts the service the way Windows does, and passes on what Windows would tell it.
DRIVER = r'''
$ErrorActionPreference='Stop'
$a=[Reflection.Assembly]::LoadFile('%s')
$a.GetType('ThriftyJenkins.Feed').GetField('Base').SetValue($null,'%s')
$a.GetType('ThriftyJenkins.Updater').GetField('Base').SetValue($null,'file:///%s')
$t=$a.GetType('ThriftyJenkins.MarketService')
$s=[Activator]::CreateInstance($t,[object[]]@('%s'))
$f=[Reflection.BindingFlags]'Instance,NonPublic'
if (!$s.CanHandlePowerEvent) {throw 'Windows would not tell the service that the PC woke up.'}
[void]$t.GetMethod('OnStart',$f).Invoke($s,[object[]]@(,[string[]]@()))
while (($line=[Console]::In.ReadLine()) -eq 'wake') {
    [void]$t.GetMethod('OnPowerEvent',$f).Invoke($s,[object[]]@([ServiceProcess.PowerBroadcastStatus]::ResumeAutomatic))
}
[void]$t.GetMethod('OnStop',$f).Invoke($s,$null)
'''


class Web(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def do_GET(self):
        w = self.server.world
        w.asked.append(self.path)
        if w.offline: return self.connection.close()  # no answer at all, like a network that is not up yet
        if w.stamp is None: w.stamp = int(time.time()) - DAY + 6
        t = w.stamp * 1000
        if self.path == '/markets': d = {'houses': [{'key': KEY, 'snapshot': t}]}
        elif self.path == f'/m/{KEY}':
            d = {'house': {'key': KEY}, 't': t, 'f': FIELDS,
                 'items': [{'id': i, 'name': f'Item {i}', 'q': 'RARE', 'nc': 1, 'o': [20000, 21000, 3, 0, 0, 0, 0, 24]} for i in range(1, 61)]}
        else:
            hours = [(w.stamp // 3600 - n) * 3600000 for n in range(3)]
            d = {'house': {'key': KEY}, 'item': {'id': int(self.path.rsplit('/', 1)[1])}, 'series': {'t': hours, 'ask': [20000] * 3}}
        body = json.dumps(d).encode()
        self.send_response(200)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def until(what, seconds):
    end = time.time() + seconds
    while time.time() < end:
        if what(): return True
        time.sleep(0.1)
    return False


class World:
    """An installation in a folder of its own, with its own feed, so that the scenarios can run side by side."""
    def __init__(self, scenario, backfill):
        self.name, self.lines = scenario.__name__, []
        self.stamp, self.offline, self.asked = None, False, []
        self.tmp = pathlib.Path(tempfile.mkdtemp(prefix='ThriftyJenkins-'))
        self.state, self.data = self.tmp / 'state', self.tmp / '_forever_' / 'Interface' / 'AddOns' / 'ThriftyJenkins' / 'Data'
        for d in (self.state, self.data): d.mkdir(parents=True)
        (self.state / 'config.ini').write_text(f'data={self.data}\nmarkets={KEY}\nbackfill={backfill}\n', encoding='utf-8')
        self.server = ThreadingHTTPServer(('127.0.0.1', 0), Web)
        self.server.world = self
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        script = self.tmp / 'driver.ps1'
        script.write_text(DRIVER % (exe, f'http://127.0.0.1:{self.server.server_port}', (self.tmp / 'none').as_posix(), self.state), encoding='utf-8')
        self.p = subprocess.Popen(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(script)],
                                  stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, text=True)

    def close(self):
        if self.p.poll() is None: self.p.kill(); self.p.wait()
        self.server.shutdown()
        self.server.server_close()
        shutil.rmtree(self.tmp, ignore_errors=True)

    def check(self, name, ok): self.lines.append((bool(ok), name, '' if ok else self.log()))

    def log(self):
        f = self.state / 'service.log'
        return f.read_text() if f.exists() else ''

    def saved(self, times, seconds):
        """The file is read only after the log says it is complete, because an open file cannot be replaced."""
        if not until(lambda: self.log().count('saved 60 items') >= times, seconds): return False
        return (self.data / f'{KEY}.lua').read_text().startswith(f'-- {self.stamp}\n')

    def tell(self, line):
        self.p.stdin.write(line + '\n')
        self.p.stdin.flush()


def downloading(w):
    # The first prices are soon over 24 hours old, as after a night and a day asleep.
    w.check('starts with the prices of the feed', w.saved(1, 30))
    until(lambda: '/item/' in w.asked[-1], 10)
    time.sleep(max(0, w.stamp + DAY + 2 - time.time()))
    w.stamp = int(time.time()) - 600
    w.tell('wake')
    w.check('waking up fetches new prices at once', w.saved(2, 5))
    w.check('without an error about old prices', 'over 24 hours old' not in w.log())
    before = len(w.asked)
    w.check('and history goes on', until(lambda: any('/item/' in a for a in w.asked[before:]), 10))


def waiting(w):
    w.check('starts with the prices of the feed', w.saved(1, 30))
    w.check('looks for updates after that', until(lambda: 'Updates:' in w.log(), 10) and w.log().index('saved 60') < w.log().index('Updates:'))
    w.stamp, w.offline = int(time.time()) - 600, True
    w.tell('wake')
    w.check('waking up ends the wait', until(lambda: 'Feed unavailable' in w.log(), 5))
    w.offline = False
    w.check('and without a network it tries again soon', w.saved(2, 20))


def play(scenario, backfill):
    w = World(scenario, backfill)
    try:
        scenario(w)
        w.tell('stop')
        w.check('the service stops', w.p.wait(30) == 0 and 'Service stopped' in w.log())
    except Exception as e: w.lines.append((False, 'runs', repr(e) + '\n' + w.log()))
    finally: w.close()
    return w


with ThreadPoolExecutor(2) as pool: worlds = list(pool.map(play, [downloading, waiting], [200, 0]))
failed = 0
for w in worlds:
    for ok, name, extra in w.lines:
        failed += not ok
        print(f"{'ok  ' if ok else 'FAIL'}  {w.name}: {name}" + ('' if ok else f'  got: {extra}'))
print(f'{failed} failed')
sys.exit(1 if failed else 0)

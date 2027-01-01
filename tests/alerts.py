"""Runs the service's phone alerts against a small copy of Blizzard's auction API and of ntfy. Windows only.
Usage: alerts.py <ThriftyJenkinsService.exe>. Needs no administrator rights and does not touch an installed service."""
import base64, json, pathlib, shutil, subprocess, sys, tempfile, threading, time
from concurrent.futures import ThreadPoolExecutor
from email.utils import formatdate
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

exe = pathlib.Path(sys.argv[1]).resolve()
NOW, DAY = int(time.time()), 86400
CLIENT, SECRET = 'c' * 32, 's' * 32
results = []


class Web(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def reply(self, code, body=b'', **headers):
        self.send_response(code)
        for k, v in headers.items(): self.send_header(k.replace('_', '-'), v)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        w = self.server.world
        body = self.rfile.read(int(self.headers['Content-Length']))
        if self.path == '/token':
            good = self.headers['Authorization'] == 'Basic ' + base64.b64encode(f'{CLIENT}:{SECRET}'.encode()).decode()
            good = good and body == b'grant_type=client_credentials'
            return self.reply(200, b'{"access_token":"T","token_type":"bearer","expires_in":86399}') if good else self.reply(401)
        if not w.push: return self.reply(500)
        w.sent.append(json.loads(body))
        self.reply(200, b'{}')

    def do_GET(self):
        w = self.server.world
        path, _, query = self.path.partition('?')
        w.asked.append(path)
        root = '/data/wow/ruleset/2/auctions/114'
        if w.down: return self.reply(503)
        if self.headers['Authorization'] != 'Bearer T' or 'namespace=dynamic-forever-us' not in query: return self.reply(403)
        if path not in (root, root + '/commodities'): return self.reply(404)
        rows = [{'id': i, 'item': {'id': 1000 + i, 'bonus_lists': [5], 'modifiers': [{'type': 9, 'value': 1}]}, 'quantity': 1, 'time_left': 'LONG'}
                for i in (w.house if path == root else w.goods)]
        # The tricky parts: other ids at the same depth, brackets and quotes inside texts, and the number at the end of a record.
        rows += [{'item': {'id': 555, 'name': 'a "}]{ \\'}, 'quantity': 1, 'id': 9000 + n} for n in range(40)]
        d = {'_links': {'self': {'href': 'x'}}, 'id': 777, 'other': [{'id': 888}], 'auctions': rows, 'connected': [{'id': 999}]}
        body = json.dumps(d).encode()
        self.reply(200, body[:len(body) // 2] if w.cut else body, Last_Modified=formatdate(w.at, usegmt=True))


class World:
    """An installation in a folder of its own, with its own Blizzard and ntfy, so that the scenarios can run side by side."""
    def __init__(self, name):
        self.name, self.lines = name, []
        self.sent, self.asked = [], []
        self.house, self.goods, self.at = [1, 2, 3], [4], NOW - 7200
        self.cut, self.down, self.push = False, False, True
        self.tmp = pathlib.Path(tempfile.mkdtemp(prefix='ThriftyJenkins-'))
        self.state, self.client = self.tmp / 'state', self.tmp / '_forever_'
        data = self.client / 'Interface' / 'AddOns' / 'ThriftyJenkins' / 'Data'
        for d in (self.state, data): d.mkdir(parents=True)
        (self.state / 'config.ini').write_text(f'data={data}\nmarkets=us-2-114\nupdates=off\n', encoding='utf-8')
        self.server = ThreadingHTTPServer(('127.0.0.1', 0), Web)
        self.server.world = self
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def close(self):
        self.server.shutdown()
        self.server.server_close()
        shutil.rmtree(self.tmp, ignore_errors=True)

    def set(self, **values): self.__dict__.update(values)

    def check(self, name, ok, extra=''): self.lines.append((bool(ok), name, extra))

    def save(self, *rows, **more):
        """What WoW saves for one game account. rows are number, seconds left, copies, price, profit and name.
        Messages are also sent while WoW is open, unless a scenario is about that, because the real one may be running."""
        d = {'on': True, 'open': True, 'topic': 'jenkins-test-channel', 'client': CLIENT, 'secret': SECRET, **more}
        lua = lambda v: str(v).lower() if isinstance(v, bool) else '"' + v.replace('\\', '\\\\').replace('"', '\\"') + '"'
        lines = ['', 'ThriftyJenkinsDB = {', '["chats"] = {', '["x"] = "[\\"alerts\\"] = {",', '},', '["alerts"] = {', '["list"] = {']
        lines += [lua('|'.join(str(x) for x in (r[0], NOW + r[1], *r[2:]))) + ',' for r in rows]
        lines += ['},'] + [f'["{k}"] = {lua(v)},' for k, v in d.items()] + ['},', '["settings"] = {', '["on"] = false,', '},', '}', '']
        folder = self.client / 'WTF' / 'Account' / 'ONE' / 'SavedVariables'
        folder.mkdir(parents=True, exist_ok=True)
        (folder / 'ThriftyJenkins.lua').write_text('\r\n'.join(lines), encoding='utf-8')

    def run(self):
        """One look by a service that was just started. Returns the messages it sent."""
        self.sent.clear(); self.asked.clear()
        url = f'http://127.0.0.1:{self.server.server_port}'
        subprocess.run([str(exe), '--alerts', '--home', str(self.state), '--blizzard', url, '--push', url], timeout=60, stdout=subprocess.DEVNULL)
        return [(m['title'], m['message']) for m in self.sent]

    def expect(self, name, *messages):
        got = self.run()
        self.check(name, got == list(messages), got)

    def playing(self):
        """A program from the game's folder means that WoW is open."""
        game = self.client / 'ThriftyFakeWow.exe'
        if not game.exists(): shutil.copy(shutil.which('ping'), game)
        return subprocess.Popen([str(game), '-n', '120', '127.0.0.1'], stdout=subprocess.DEVNULL)


AXE = (1, DAY, 1, 4900000, 800000, 'Quiet "Axe"')
BOOTS = (2, DAY, 1, 1234567, -50000, 'Swift Boots')
RING = (3, DAY, 1, 100, '', 'Ring')
CLOTH = (4, DAY, 20, 20000, '', 'Linen Cloth')
LATE = (5, DAY, 1, 100, '', 'Not on the list yet')
AXE_SOLD = ('Sold: Quiet "Axe"', '490g, profit 80g')


def off(w):
    w.save(AXE, on=False)
    w.check('sends nothing and asks nobody', w.run() == [] and not w.asked, w.asked)


def sales(w):
    w.save(AXE, BOOTS, RING, CLOTH, LATE)
    w.expect('the first message says that it works', ('Alerts are on', "Found 4 of your 5 listings in Blizzard's list. New ones can take an hour to appear."))
    w.check('to your channel', w.sent and w.sent[0]['topic'] == 'jenkins-test-channel')
    text = (w.state / 'alerts.txt').read_text() + (w.state / 'service.log').read_text()
    w.check('keys and channel are not in the log or state', SECRET not in text and CLIENT not in text and 'jenkins-test' not in text)
    w.expect('nothing sold, nothing sent')
    w.set(house=[2, 3], at=NOW - 3600)
    w.expect('one sale', AXE_SOLD)
    w.expect('is told once')
    w.set(house=[3], goods=[], at=NOW - 1800)
    w.expect('several in one message, also stacks', ('2 auctions sold', 'Swift Boots: 123g 45s 67c, loss 5g\nLinen Cloth x20: 2g'))
    w.set(house=[], at=NOW - 1000, push=False)
    w.expect('a message that fails')
    w.set(push=True)
    w.expect('is sent later', ('Sold: Ring', '1s'))


def known(w):
    w.save(AXE, BOOTS); w.run()
    w.set(house=[1], at=NOW - 1800); w.save(AXE)
    w.expect('what the addon knows about is not reported')


def ended(w):
    w.save((1, -1000, 1, 100, '', 'Old'), (2, DAY, 1, 100, '', 'New')); w.run()
    w.set(house=[], at=NOW - 900)
    w.expect('an auction that ran out is not a sale', ('Sold: New', '1s'))


def trouble(w):
    w.save(AXE); w.run()
    w.set(house=[2], cut=True, at=NOW - 1800)
    w.expect('half a download is not a sale')
    w.set(cut=False, down=True)
    w.expect('nor is an outage')
    w.set(down=False)
    w.expect('and the sale is found afterwards', AXE_SOLD)


def shrunk(w):
    w.set(house=list(range(1, 200))); w.save(AXE); w.run()
    w.set(house=[], at=NOW - 1800)
    w.expect('a list that is suddenly much shorter is not a sale')


def playing(w):
    w.save(AXE, open=False); w.run()
    w.set(house=[2], at=NOW - 1800)
    p = w.playing()
    try:
        w.expect('waits while WoW is open')
        w.save(AXE)
        w.expect('unless you want it then too', AXE_SOLD)
    finally: p.kill(); p.wait()


def closed(w):
    w.save(AXE, open=False); w.run()
    w.set(house=[2], at=NOW - 1800)
    p = w.playing()
    try: w.run()
    finally: p.kill(); p.wait()
    if real: return
    w.expect('tells you once WoW is closed', AXE_SOLD)


def key(w):
    w.save(AXE, secret='x' * 32)
    got = w.run()
    w.check('a wrong one is reported to the phone', len(got) == 1 and got[0][0] == 'Alerts are not working yet' and 'did not accept' in got[0][1], got)
    w.expect('once')
    w.save(AXE)
    got = w.run(); w.check('and works after it is fixed', len(got) == 1 and got[0][0] == 'Alerts are on', got)


def channel(w):
    w.save(AXE, topic='bad topic/../x')
    w.check('a broken one sends nothing', w.run() == [] and not w.asked)


def play(scenario):
    w = World(scenario.__name__)
    try: scenario(w)
    except Exception as e: w.check('runs', False, repr(e))
    finally: w.close()
    return w


real = 'wow.exe' in subprocess.run(['tasklist', '/fo', 'csv', '/nh'], capture_output=True, text=True).stdout.lower()
with ThreadPoolExecutor(4) as pool: worlds = list(pool.map(play, [off, sales, known, ended, trouble, shrunk, playing, closed, key, channel]))
failed = 0
for w in worlds:
    for ok, name, extra in w.lines:
        failed += not ok
        print(f"{'ok  ' if ok else 'FAIL'}  {w.name}: {name}" + ('' if ok else f'  got: {extra}'))
if real: print('SKIP  closed: tells you once WoW is closed. The real WoW is running.')
print(f'{failed} failed')
sys.exit(1 if failed else 0)

"""Runs tests/run.lua in Lua 5.1. Needs the lupa package. Usage: run.py [lupa-dir] [snapshot.lua or -] [chats.tsv] [history.tsv] [graph.tsv] [settings.tsv] [tidy.tsv] [deals.tsv] [market.tsv]
Add --shots DIR to write every page, in several themes, as DIR/<page>.tsv. Add --addon DIR to test another copy, such as a packaged one.
The .tsv files describe the Deals, Chats, History and Settings pages and the hover graph; draw.ps1 turns one into a picture."""
import pathlib, sys
shots, shot_dir = {}, None
if '--shots' in sys.argv:
    at = sys.argv.index('--shots')
    shot_dir = pathlib.Path(sys.argv[at + 1])
    del sys.argv[at:at + 2]
addon = pathlib.Path(__file__).resolve().parent.parent / 'addon' / 'ThriftyJenkins'
if '--addon' in sys.argv:
    at = sys.argv.index('--addon')
    addon = pathlib.Path(sys.argv[at + 1])
    del sys.argv[at:at + 2]
if len(sys.argv) > 1: sys.path.insert(0, sys.argv[1])
from lupa import lua51
here = pathlib.Path(__file__).resolve().parent
lua = lua51.LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
g.REPORT = print
g.READ = lambda p: pathlib.Path(p).read_text(encoding='utf-8')
g.ROOT = str(addon)
dump = []
if len(sys.argv) > 3: g.DUMP = dump.append
if len(sys.argv) > 2 and sys.argv[2] != '-': g.SNAPSHOT = pathlib.Path(sys.argv[2]).read_text(encoding='utf-8')
history = []
if len(sys.argv) > 4: g.DUMP_HISTORY = history.append
graph = []
if len(sys.argv) > 5: g.DUMP_GRAPH = graph.append
settings = []
if len(sys.argv) > 6: g.DUMP_SETTINGS = settings.append
tidy = []
if len(sys.argv) > 7: g.DUMP_TIDY = tidy.append
deals = []
if len(sys.argv) > 8: g.DUMP_DEALS = deals.append
market = []
if len(sys.argv) > 9: g.DUMP_MARKET = market.append
if shot_dir: g.SHOT = lambda name: shots.setdefault(name, []).append
failed = lua.execute((here / 'run.lua').read_text(encoding='utf-8'))
if shot_dir:
    shot_dir.mkdir(parents=True, exist_ok=True)
    for name, lines in shots.items(): (shot_dir / (name + '.tsv')).write_text('\n'.join(lines), encoding='utf-8')
if history: pathlib.Path(sys.argv[4]).write_text('\n'.join(history), encoding='utf-8')
if graph: pathlib.Path(sys.argv[5]).write_text('\n'.join(graph), encoding='utf-8')
if settings: pathlib.Path(sys.argv[6]).write_text('\n'.join(settings), encoding='utf-8')
if tidy: pathlib.Path(sys.argv[7]).write_text('\n'.join(tidy), encoding='utf-8')
if deals: pathlib.Path(sys.argv[8]).write_text('\n'.join(deals), encoding='utf-8')
if market: pathlib.Path(sys.argv[9]).write_text('\n'.join(market), encoding='utf-8')
if dump: pathlib.Path(sys.argv[3]).write_text('\n'.join(dump), encoding='utf-8')
sys.exit(1 if failed else 0)

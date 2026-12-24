#!/usr/bin/env python3
"""Writes atlas.html, a contact sheet of every picture in img/atlas.

    scripts/shots/atlas-html.py docs/design-review/2026-12

Pictures are named NAME-light.png and NAME-dark.png; a NAME with a
.log and no .png is listed as not captured.
"""
import html, pathlib, sys

GROUPS = [("dashboard", "Dashboard"), ("wf-", "Workflows"), ("mail-", "Mail window"),
          ("compose", "Writing"), ("task", "Tasks"), ("guide", "Writing guide"),
          ("facts", "Facts"), ("knows", "What Kaluta knows"), ("contact", "Contacts"),
          ("routine", "Routines"), ("cleanup", "Clean up"), ("agent", "Agents"),
          ("rules", "Rules server"), ("", "Other")]

root = pathlib.Path(sys.argv[1])
atlas = root / "img" / "atlas"
names = sorted({p.name.rsplit("-", 1)[0] for p in atlas.glob("*-light.png")} |
               {p.name.rsplit("-", 1)[0] for p in atlas.glob("*-dark.png")})
failed = sorted({p.name.rsplit("-", 1)[0] for p in atlas.glob("*.log")} - set(names))
by = {title: [] for _, title in GROUPS}
for n in names:
    by[next(t for p, t in GROUPS if n.startswith(p))].append(n)

out = ["""<!doctype html><html lang="en"><meta charset="utf-8"><title>Kaluta: every screen, 2026-12</title>
<style>
body{font:13px/1.4 -apple-system,sans-serif;margin:24px;background:#f4f2ec;color:#23211c}
:root[data-t=dark] body{background:#161512;color:#efeadc}
h1{font-size:20px}h2{font-size:15px;margin:28px 0 10px}
.g{display:grid;grid-template-columns:repeat(auto-fill,minmax(360px,1fr));gap:16px}
figure{margin:0}img{width:100%;border-radius:6px;border:1px solid #0002;display:block}
:root[data-t=dark] img.l,:root[data-t=light] img.d{display:none}
figcaption{margin-top:4px;opacity:.7}button{font:inherit;margin-right:6px}
</style><h1>Every screen, light and dark</h1>
<p>The demo mailbox with stand-in agents, at 1200 points wide, taken on the build Mac with
<code>scripts/remote-shots.sh</code>. Click a picture for full size.</p>
<p><button onclick="document.documentElement.dataset.t='light'">Light</button><button onclick="document.documentElement.dataset.t='dark'">Dark</button></p>
<script>document.documentElement.dataset.t='light'</script>"""]
for _, title in GROUPS:
    if not by[title]:
        continue
    out.append(f"<h2>{title} · {len(by[title])}</h2><div class=g>")
    for n in by[title]:
        imgs = "".join(
            f'<a href="img/atlas/{n}-{a}.png"><img class="{a[0]}" loading="lazy" src="img/atlas/{n}-{a}.png" alt="{html.escape(n)}, {a}"></a>'
            for a in ("light", "dark") if (atlas / f"{n}-{a}.png").exists())
        out.append(f"<figure>{imgs}<figcaption>{html.escape(n)}</figcaption></figure>")
    out.append("</div>")
if failed:
    out.append("<h2>Not captured</h2><p>" + ", ".join(map(html.escape, failed)) + "</p>")
(root / "atlas.html").write_text("\n".join(out) + "\n")
print(len(names), "screens;", len(failed), "not captured")

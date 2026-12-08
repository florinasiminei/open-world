"""Write the local Vidraru photo comparison and reference index."""

import json
import sys
from html import escape
from pathlib import Path
from urllib.parse import quote


def load(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def main(folder):
    catalog = load(folder / "commons.json")["photos"]
    street = load(folder / "inventory.json")["local_references"]
    views = load(folder / "after/views.json")["views"]
    results = {row["id"]: row for row in load(folder / "after/geometry.json")}
    contact = results["06-racord-apa"]["dam_contact"]
    if contact["samples"] == 0 or contact["wet_downstream"] != 0 or contact["wet_upstream"] != contact["samples"]:
        raise ValueError(f"Vidraru fails its water contact test: {contact}")
    baseline = {view["id"]: view for view in load(folder / "before/views.json")["views"]}
    sections = []
    for view in views:
        key = view["id"]
        after = f"after/frames/{key}.jpg"
        if key not in results or not (folder / after).is_file():
            raise FileNotFoundError(after)
        comparison = []
        photo = catalog.get(view.get("commons"), {})
        source = view.get("reference")
        if source:
            caption = f'<a href="{escape(source, quote=True)}">Fotografia de referință</a>'
            if view.get("local"):
                image = "../audit-materials/photos/" + view["local"]
                photo = next(row for row in street if row.get("photo_id") == Path(image).stem)
            else:
                image = photo.get("local")
            if photo:
                caption += f' · {escape(photo["artist"])} · <a href="{escape(photo["license_url"], quote=True)}">{escape(photo["license"])}</a>'
            comparison.append(figure(image, caption))
        if key in baseline and all(view.get(field) == baseline[key].get(field)
                                   for field in ("camera_gps", "target_gps", "fov_deg", "hour", "season")):
            comparison.append(figure(f"before/frames/{key}.jpg", "Înainte"))
        comparison.append(figure(after, f'<a href="{after}">Cadru final</a>'))
        sections.append(f'<section><h2>{escape(key)}</h2><p>{escape(view["pose"])}</p>'
                        f'<div class="frames">{"".join(comparison)}</div></section>')
    catalog_links = "".join(f'<li><a href="{escape(p["url"], quote=True)}">{escape(p["title"])}</a></li>'
                            for p in catalog.values())
    counts = f'{len(catalog)} imagini Commons, {sum(bool(p["local"]) for p in catalog.values())} disponibile local.'
    (folder / "index.html").write_text(f"""<!doctype html>
<html lang="ro"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Vidraru · comparații fotografice</title>
<style>
body{{background:#121b22;color:#eef3f6;font:16px system-ui;margin:2rem auto;max-width:100rem;padding:0 1rem}}
p,figcaption{{color:#bfced8}}a{{color:#98d3ff}}section{{border-top:1px solid #435260;padding-bottom:1.6rem}}
.frames{{display:flex;gap:.8rem;flex-wrap:wrap}}figure{{margin:0;flex:1 1 22rem}}
img{{width:100%;aspect-ratio:16/9;object-fit:contain;background:#0a1014}}
</style>
<h1>Vidraru · comparații fotografice</h1>
<p>{counts} Cele trei planșe cu miniaturi includ barajul, lacul și panoramele de la înălțime.
Un cadru larg compus din mai multe fotografii are o proiecție diferită de cea a camerei din joc.</p>
<p><a href="commons-index-1.jpg">Planșa 1</a> · <a href="commons-index-2.jpg">Planșa 2</a> ·
<a href="commons-index-3.jpg">Planșa 3</a> · <a href="inventory.json">Inventarul local georeferențiat</a></p>
<p>Racord la beton verificat în {contact['samples']} secțiuni. Ambele probe din fiecare secțiune
respectă separarea lacului de aval la cota de retenție a scenei.</p>
{"".join(sections)}
<details><summary>Toate referințele Commons din catalog</summary><ul>{catalog_links}</ul></details>
</html>""", encoding="utf-8")


def figure(image, caption):
    picture = f'<img src="{quote(image)}" alt="" loading="lazy">' if image else ""
    return f"<figure>{picture}<figcaption>{caption}</figcaption></figure>"


if __name__ == "__main__":
    main(Path(sys.argv[1]))

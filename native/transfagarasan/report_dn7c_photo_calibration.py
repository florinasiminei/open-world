"""Write an attributed three-column DN7C comparison from the audit outputs."""

import json
import os
import sys
from html import escape
from pathlib import Path
from urllib.parse import quote


def main(folder):
    shots = json.loads((folder / "after/views.json").read_text(encoding="utf-8-sig"))["views"]
    results = json.loads((folder / "after/geometry.json").read_text(encoding="utf-8"))
    baseline = json.loads((folder / "before/geometry.json").read_text(encoding="utf-8"))
    if results != baseline or len(results) != len(shots):
        raise ValueError("The paired captures need matching camera and solar inputs.")
    rows = []
    for photo, result in zip(shots, results, strict=True):
        key = photo["id"]
        if key != result["id"]:
            raise ValueError(f"{key} does not match the capture order.")
        sun = result["sun"]
        for variant in ("before", "after"):
            if not (folder / variant / "frames" / f"{key}.jpg").is_file():
                raise FileNotFoundError(f"{variant}/{key}.jpg")
        station = result["camera_station_m"] / 1000
        mapped = photo["station_m"] / 1000
        gps = "" if station == mapped else f" · Poziția GPS brută km {mapped:.3f}"
        basis = "UTC presupus" if sun["timestamp_basis"] == "assumed_utc" else "fus orar explicit"
        method = ("centrul estimat al strălucirii, disc indistinct" if sun["method"] == "image_glare_anchor"
                  else "poziție solară calculată din oră")
        ref = quote(Path(os.path.relpath(photo["reference"], folder)).as_posix())
        rows.append(f"""
<section>
  <h2>Km {station:.3f} · {escape(photo['name'])}</h2>
  <p>{escape(photo['captured_utc'])} · {basis}{gps}. Soare ({method}), azimut în grilă
  {sun['applied_grid_azimuth_deg']:.1f}°, elevație {sun['applied_elevation_deg']:.1f}°,
  diferență față de calculul din oră {sun['timestamp_delta_deg']:.1f}°.</p>
  <div class="views">
    <figure><img src="{ref}" alt="Fotografie de referință" loading="lazy">
    <figcaption><a href="{escape(photo['source'], quote=True)}">Referință KartaView</a> · {escape(photo['credit'])} ·
    <a href="{escape(photo['license_url'], quote=True)}">{escape(photo['license'])}</a></figcaption></figure>
    <figure><img src="before/frames/{key}.jpg" alt="Cadru inițial" loading="lazy"><figcaption>Înainte</figcaption></figure>
    <figure><img src="after/frames/{key}.jpg" alt="Cadru rafinat" loading="lazy"><figcaption>După</figcaption></figure>
  </div>
</section>""")
    (folder / "index.html").write_text("""<!doctype html>
<html lang="ro"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>OpenGlobe · Zece comparații pe DN7C</title>
<style>
body{background:#101820;color:#eef3f6;font:16px system-ui;margin:2rem auto;max-width:96rem;padding:0 1rem}
h2{margin-bottom:.4rem}p,figcaption{color:#c6d3db}a{color:#8ed5ff}
section{padding:1rem 0 2rem;border-top:1px solid #536775}
.views{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:.8rem}figure{margin:0}
img{width:100%;aspect-ratio:4/3;object-fit:contain;background:#0b0e11}
@media(max-width:700px){.views{grid-template-columns:1fr}}
</style>
<h1>Zece comparații pe DN7C</h1>
<p>Fiecare pereche din joc folosește aceeași cameră și aceeași lumină. Pozițiile și dimensiunile estimate
din fotografii rămân aproximative. Suprafața și luminozitatea fotografiei includ expunerea camerei.</p>
""" + "\n".join(rows) + "</html>\n", encoding="utf-8")


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())

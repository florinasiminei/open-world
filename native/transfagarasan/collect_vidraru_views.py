"""Catalog Vidraru's Commons dam and landscape photographs for photo audits."""

import json
import re
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from audit_dn7c_materials import key_for, local_photo
from audit_dn7c_visual import commons_query, reference


def main(output):
    cache, photos = output / "commons-cache", output / "commons"
    cache.mkdir(parents=True, exist_ok=True)
    photos.mkdir(parents=True, exist_ok=True)
    props = {"prop": "imageinfo|coordinates", "iiprop": "url|extmetadata", "iiurlwidth": 960,
             "iiextmetadatafilter": "Artist|LicenseShortName|LicenseUrl|GPSImgDirection"}
    catalog, errors = {}, []
    for category in ("Vidraru Dam", "Vidraru Lake"):
        try:
            pages = commons_query({**props, "generator": "categorymembers", "gcmtitle": f"Category:{category}",
                                   "gcmtype": "file", "gcmlimit": 100}, cache)
            for page in pages:
                if not re.search(r"\.jpe?g$", page["title"], re.I):
                    continue
                item = reference(page, category)
                if item:
                    catalog[key_for(item)] = item
        except (OSError, ValueError) as error:
            errors.append(f"{category}: {error}")
    with ThreadPoolExecutor(max_workers=4) as pool:
        for key, path, error in pool.map(lambda item: local_photo(item, photos, False), catalog.items()):
            catalog[key]["local"] = path.relative_to(output).as_posix() if path else None
            if error:
                catalog[key]["error"] = error
    (output / "commons.json").write_text(json.dumps({"photos": catalog, "errors": errors},
                                                   ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"{len(catalog)} Commons photographs; {sum(bool(v['local']) for v in catalog.values())} local; {errors}")


if __name__ == "__main__":
    main(Path(sys.argv[1]))

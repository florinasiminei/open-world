"""Publish complete regional bakes in an immutable input-addressed disk cache."""

import hashlib
import json
import shutil
import tempfile
from pathlib import Path

import numpy
import rasterio
import scipy

from region_recipe import load_region


def _file_digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def _complete(directory, digest):
    try:
        manifest = json.loads((directory / "manifest.json").read_text(encoding="utf-8"))
        outputs = manifest["outputs"]
        return (manifest["digest"] == digest and "sector.json" in outputs
                and all((directory / name).stat().st_size == size for name, size in outputs.items()))
    except (OSError, KeyError, ValueError):
        return False


def bake_cached(recipe, data_dir, cache_dir, generate, options):
    region = load_region(recipe)
    graph = recipe.parent / region["graph"]
    tiles = [data_dir / name for name in region["dem_tiles"]]
    if not tiles:
        raise ValueError("A region requires at least one DEM tile")
    modules = ("import_corridor", "import_sector", "corridor_mesh", "corridor_defects",
               "corridor_road", "terrain_refinement", "region_recipe", "region_cache",
               "corridor_features", "corridor_osm")
    inputs = {"recipe": recipe, "graph": graph}
    for i, tile in enumerate(tiles):
        inputs[f"dem/{i}/{tile.name}"] = tile
    for name in modules:
        inputs["code/" + name] = Path(__file__).with_name(name + ".py")
    if "dn7c_landmarks" in region:
        inputs["landmarks"] = recipe.parent / region["dn7c_landmarks"]
    if options.get("cover"):
        inputs["surface_cover"] = Path(options["cover"])
    for i, name in enumerate(region.get("osm_features", [])):
        inputs[f"osm_features/{i}"] = recipe.parent / name
    provenance = {
        "inputs_sha256": {name: _file_digest(path) for name, path in inputs.items()},
        "options": options,
        "libraries": {"numpy": numpy.__version__, "rasterio": rasterio.__version__, "scipy": scipy.__version__,
                      "gdal": rasterio.__gdal_version__, "proj": rasterio.__proj_version__},
    }
    digest = hashlib.sha256(json.dumps(provenance, sort_keys=True).encode()).hexdigest()
    parent = cache_dir / region["id"]
    directory = parent / digest
    if _complete(directory, digest):
        print(f"Cache hit: {directory}")
        return directory
    parent.mkdir(parents=True, exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix=".bake-", dir=parent))
    try:
        generate(graph, tiles, stage, region_path=recipe, **options)
        outputs = {path.name: path.stat().st_size for path in stage.iterdir() if path.is_file()}
        manifest = {"digest": digest, **provenance, "outputs": outputs}
        (stage / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
        try:
            stage.rename(directory)
        except OSError:
            # A second worker may have finished the identical bake first.
            if not directory.is_dir():
                raise
            if not _complete(directory, digest):
                # Restore an interrupted or truncated cache. Every source file
                # comes from a complete bake with the same digest.
                for name in (*outputs, "manifest.json"):
                    (stage / name).replace(directory / name)
    finally:
        if stage.exists():
            shutil.rmtree(stage)
    print(f"Regional bake: {directory}")
    return directory

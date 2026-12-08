"""Compare matching vehicle-matrix runs using Python's standard library."""

import argparse
import csv
import statistics
from pathlib import Path


KEY_FIELDS = ("vehicle", "surface", "grade", "payload_kg", "maneuver", "start_mps")


def cases(path):
    with path.open(newline="", encoding="utf-8-sig") as file:
        rows = list(csv.DictReader(file))
    result = {tuple(row[field] for field in KEY_FIELDS): row for row in rows}
    if len(result) != len(rows):
        raise ValueError(f"{path} contains duplicate scenario keys")
    return result


def compare(current, baseline, stream):
    now = cases(current)
    old = cases(baseline) if baseline else {}
    print(f"{len(now)} scenarios in {current}", file=stream)
    for key, row in now.items():
        if row["result"] != "ok":
            print(f"Review {' / '.join(key)} | {row['end_mps']} m/s, {row['peak_yaw_rad_s']} rad/s", file=stream)
    if not old:
        return
    shared = now.keys() & old.keys()
    print(f"{len(shared)} matching scenarios", file=stream)
    for vehicle in sorted({key[0] for key in shared}):
        for maneuver in sorted({key[4] for key in shared if key[0] == vehicle}):
            entries = sorted(key for key in shared if key[0] == vehicle and key[4] == maneuver)
            speed = [(float(now[key]["end_mps"]) - float(old[key]["end_mps"])) for key in entries]
            roll = [(float(now[key]["peak_roll_deg"]) - float(old[key]["peak_roll_deg"])) for key in entries]
            shift = sum(int(now[key]["shifts"]) - int(old[key]["shifts"]) for key in entries)
            print(f"{vehicle} | {maneuver} ({len(entries)}) | speed delta median {statistics.median(speed):+.2f} m/s "
                  f"[{min(speed):+.2f}, {max(speed):+.2f}] | roll delta median {statistics.median(roll):+.2f} deg "
                  f"| shift count delta {shift:+d}", file=stream)


if __name__ == "__main__":
    import sys

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("current", type=Path)
    parser.add_argument("--baseline", type=Path)
    args = parser.parse_args()
    compare(args.current, args.baseline, sys.stdout)

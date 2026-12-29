#!/usr/bin/env python3
"""How often Selancar was downloaded and asked for updates, from the counter in front of our downloads (counter/).

    scripts/counts.py             the last 30 days
    scripts/counts.py --days 90   up to 90, as long as Cloudflare keeps them
    scripts/counts.py --json      for keeping: one object in a line, with day, kind, version and count

Needs a token of Cloudflare that can only read numbers ("Account Analytics: Read") in ~/.ramu-signing/selancar/counts-token,
and the number of the account in SELANCAR_CLOUDFLARE_ACCOUNT. It only reads. See docs/releasing.md, "How many people use it".
"""
import argparse
import collections
import json
import os
import pathlib
import re
import sys
import urllib.error
import urllib.request

KINDS = {"download": "Downloads", "update": "Updates loaded by Selancar", "check": "Update checks"}


def question(days):
    # An entry can stand for several, when there are very many. Cloudflare says for how many.
    return (
        "SELECT toStartOfDay(timestamp) AS day, blob1 AS kind, blob2 AS version, SUM(_sample_interval) AS count "
        f"FROM selancar_counts WHERE timestamp > NOW() - INTERVAL '{int(days)}' DAY GROUP BY day, kind, version ORDER BY day FORMAT JSON"
    )


def rows_of(answer):
    """[(day, kind, version, count)]"""
    return [(str(r["day"])[:10], r["kind"], r["version"], int(float(r["count"]))) for r in json.loads(answer)["data"]]


def newest_first(versions):
    return sorted(versions, key=lambda v: [int(n) for n in re.findall(r"\d+", v)] or [-1], reverse=True)


def report(rows):
    lines = []
    for kind in ("download", "update"):
        versions = collections.Counter()
        for _, k, version, count in rows:
            if k == kind:
                versions[version] += count
        lines += [KINDS[kind]] + [f"  {v:<12}{versions[v]:>8}" for v in newest_first(versions)] + ["  none"] * (not versions) + [""]
    days = collections.defaultdict(collections.Counter)
    for day, kind, version, count in rows:
        if kind == "check":
            days[day][version] += count
    versions = newest_first({v for day in days.values() for v in day})
    lines.append(KINDS["check"])
    if days:
        lines.append("  " + "day".ljust(12) + "all".rjust(8) + "".join(v.rjust(12) for v in versions))
        lines += [f"  {day:<12}{sum(days[day].values()):>8}" + "".join(f"{days[day][v]:>12}" for v in versions) for day in sorted(days)]
    else:
        lines.append("  none")
    return "\n".join(lines) + "\n\nUpdate checks are not people: a Mac that stays on asks up to four times a day, and some never ask."


def ask(days):
    account = os.environ.get("SELANCAR_CLOUDFLARE_ACCOUNT", "")
    file = pathlib.Path(os.environ.get("SELANCAR_COUNTS_TOKEN_FILE", "~/.ramu-signing/selancar/counts-token")).expanduser()
    if not re.fullmatch(r"[0-9a-f]{32}", account):
        sys.exit("SELANCAR_CLOUDFLARE_ACCOUNT has to be the number of the account: 32 characters, on the first page of the dashboard.")
    if not file.is_file():
        sys.exit(f"There is no token in {file}. docs/releasing.md says how to make one.")
    request = urllib.request.Request(
        f"https://api.cloudflare.com/client/v4/accounts/{account}/analytics_engine/sql",
        data=question(days).encode(), headers={"Authorization": f"Bearer {file.read_text().strip()}"})
    try:
        with urllib.request.urlopen(request, timeout=30) as answer:
            return answer.read()
    except urllib.error.HTTPError as problem:
        sys.exit(f"Cloudflare said {problem.code}: {problem.read(500).decode(errors='replace')}")


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--days", type=int, default=30, choices=range(1, 91), metavar="1-90")
    options.add_argument("--json", action="store_true")
    options = options.parse_args()
    rows = rows_of(ask(options.days))
    if options.json:
        for row in rows:
            print(json.dumps(dict(zip(("day", "kind", "version", "count"), row))))
    else:
        print(report(rows))


if __name__ == "__main__":
    main()

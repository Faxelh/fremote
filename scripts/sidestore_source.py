#!/usr/bin/env python3
"""Fabrique la source SideStore / AltStore (source.json) de Fremote.

    python3 scripts/sidestore_source.py VERSION BUILD DATE TAILLE URL_IPA URL_ICONE > maj/source.json

La fiche de l'app est dans sidestore.json ; les nouveautés dans NOUVEAUTES.md.
"""
import json
import sys


def main():
    version, build, date, size, ipa_url, icon_url = sys.argv[1:7]
    with open("sidestore.json", encoding="utf-8") as handle:
        app = json.load(handle)
    try:
        with open("NOUVEAUTES.md", encoding="utf-8") as handle:
            whats_new = handle.read().strip()
    except OSError:
        whats_new = ""
    whats_new = whats_new or "Améliorations et corrections."

    source = {
        "name": app["name"],
        "identifier": app["bundleIdentifier"] + ".source",
        "subtitle": app["subtitle"],
        "description": app["description"],
        "iconURL": icon_url,
        "tintColor": app["tintColor"],
        "apps": [{
            "name": app["name"],
            "bundleIdentifier": app["bundleIdentifier"],
            "developerName": app["developerName"],
            "subtitle": app["subtitle"],
            "localizedDescription": app["description"],
            "iconURL": icon_url,
            "tintColor": app["tintColor"],
            "category": app.get("category", "utilities"),
            "versions": [{
                "version": version,
                "buildVersion": build,
                "date": date,
                "localizedDescription": whats_new,
                "downloadURL": ipa_url,
                "size": int(size),
                "minOSVersion": "15.0",
            }],
            # Ancien format, encore lu par certaines versions de SideStore / AltStore.
            "version": version,
            "versionDate": date,
            "versionDescription": whats_new,
            "downloadURL": ipa_url,
            "size": int(size),
        }],
        "news": [],
    }
    sys.stdout.reconfigure(encoding="utf-8")
    json.dump(source, sys.stdout, ensure_ascii=False, indent=2)


if __name__ == "__main__":
    main()

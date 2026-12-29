"""Writes the AltStore source that describes one released build."""
import datetime
import json
import os
import sys

ipa = sys.argv[1]
repo = os.environ["REPO"]
version = os.environ["VERSION"]
build = os.environ["BUILD"]
base = "https://github.com/" + repo
location = "Vieta reikalinga tam, kad tropo prognozė būtų skaičiuojama ten, kur dabar esi."
about = "Tropo prognozė FM DX klausymui žodžiais, pagal F5LEN duomenis. Asmeniniam naudojimui."

source = {
    "name": "FM DX",
    "subtitle": "Tropo prognozė žodžiais",
    "description": about,
    "identifier": "lt.fmdx.radar.source",
    "iconURL": "https://raw.githubusercontent.com/" + repo + "/main/icon.png",
    "website": base,
    "tintColor": "#0C1E40",
    "featuredApps": ["lt.fmdx.radar"],
    "apps": [
        {
            "name": "FM DX",
            "bundleIdentifier": "lt.fmdx.radar",
            "developerName": repo.split("/")[0],
            "subtitle": "Tropo prognozė žodžiais",
            "localizedDescription": about,
            "iconURL": "https://raw.githubusercontent.com/" + repo + "/main/icon.png",
            "tintColor": "#0C1E40",
            "category": "utilities",
            "screenshots": [],
            "versions": [
                {
                    "version": version,
                    "buildVersion": build,
                    "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                    "localizedDescription": "Automatinis kompiliavimas " + version + ".",
                    "downloadURL": base + "/releases/download/v" + version + "/FMDXRadar.ipa",
                    "size": os.path.getsize(ipa),
                    "minOSVersion": "16.0",
                }
            ],
            "appPermissions": {
                "entitlements": [],
                "privacy": {"NSLocationWhenInUseUsageDescription": location},
            },
        }
    ],
    "news": [],
}
json.dump(source, sys.stdout, ensure_ascii=False, indent=2)
